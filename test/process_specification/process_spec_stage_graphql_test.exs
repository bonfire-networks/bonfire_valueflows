defmodule ValueFlows.Knowledge.ProcessSpecification.StageGraphQLTest do
  # the inverse edges of `stage`: the resources currently at a stage and the commitments requiring it, as Relay connections
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import Bonfire.Common.Simulation, only: [some: 2]

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]
  import ValueFlows.Test.Faking

  alias ValueFlows.Planning.Commitment.Commitments

  # the boundary check classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  defp fake_commitment!(user, attrs) do
    {:ok, commitment} =
      Commitments.create(user, Map.merge(%{action: "work", has_point_in_time: nil}, attrs))

    commitment
  end

  # the edge's connection of the specification, as the root connections are fetched
  defp fetch_edge(conn, spec, edge, vars) do
    query = """
    query test($id: ID, $first: Int, $after: String, $last: Int, $before: String) {
      processSpecification(id: $id) {
        #{edge}(first: $first, after: $after, last: $last, before: $before) {
          edges { cursor node { id } }
          pageInfo { startCursor endCursor hasPreviousPage hasNextPage totalCount }
        }
      }
    }
    """

    assert %{"data" => %{"processSpecification" => %{^edge => connection}}} =
             Bonfire.ValueFlows.Test.ConnHelpers.gql_post_200(conn, %{
               query: query,
               variables: Map.put(vars, :id, spec.id)
             })

    connection
  end

  describe "resourcesCurrentlyAtStage" do
    test "pages through the resources at the stage, and counts them" do
      user = fake_agent!()
      conn = user_conn(user)
      spec = fake_process_specification!(user)
      other_spec = fake_process_specification!(user)

      at_stage = some(5, fn -> fake_economic_resource!(user, %{stage: spec.id}) end)
      _elsewhere = fake_economic_resource!(user, %{stage: other_spec.id})
      _no_stage = fake_economic_resource!(user)

      assert_connection_paging(conn, "resourcesCurrentlyAtStage", Enum.map(at_stage, & &1.id),
        fetch: &fetch_edge(conn, spec, "resourcesCurrentlyAtStage", &1)
      )
    end

    test "is empty for a specification no resource is at" do
      user = fake_agent!()
      spec = fake_process_specification!(user)

      assert %{"edges" => [], "pageInfo" => %{"totalCount" => 0}} =
               fetch_edge(user_conn(user), spec, "resourcesCurrentlyAtStage", %{first: 2})
    end
  end

  describe "commitmentsRequiringStage" do
    test "pages through the commitments requiring the stage, and counts them" do
      user = fake_agent!()
      conn = user_conn(user)
      spec = fake_process_specification!(user)
      other_spec = fake_process_specification!(user)

      requiring = some(5, fn -> fake_commitment!(user, %{stage: spec.id}) end)
      _elsewhere = fake_commitment!(user, %{stage: other_spec.id})
      _no_stage = fake_commitment!(user, %{})
      gone = fake_commitment!(user, %{stage: spec.id})
      {:ok, _} = Commitments.soft_delete(gone, user)

      assert_connection_paging(conn, "commitmentsRequiringStage", Enum.map(requiring, & &1.id),
        fetch: &fetch_edge(conn, spec, "commitmentsRequiringStage", &1)
      )
    end

    test "lists none for a user who may not see the commitments" do
      user = fake_agent!()
      spec = fake_process_specification!(user)
      _commitment = fake_commitment!(user, %{stage: spec.id})

      assert %{"edges" => [], "pageInfo" => %{"totalCount" => 0}} =
               fetch_edge(user_conn(fake_agent!()), spec, "commitmentsRequiringStage", %{first: 2})
    end
  end
end
