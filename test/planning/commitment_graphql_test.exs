defmodule ValueFlows.Planning.Commitment.GraphQLTest do
  use Bonfire.ValueFlows.DataCase, async: true

  import Bonfire.Common.Simulation

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  alias ValueFlows.Planning.Commitment.Commitments

  defp fake_commitment!(user, attrs) do
    {:ok, commitment} =
      Commitments.create(user, Map.merge(%{action: "work", has_point_in_time: nil}, attrs))

    commitment
  end

  describe "commitments connection" do
    @filter_arg {"filter", "CommitmentFilterParams"}

    test "pages through the commitments that are not deleted, and counts them" do
      user = fake_agent!()
      commitments = some(5, fn -> fake_commitment!(user, %{note: "plan"}) end)
      gone = fake_commitment!(user, %{note: "gone"})
      {:ok, _} = Commitments.soft_delete(gone, user)

      assert_connection_paging(user_conn(user), "commitments", Enum.map(commitments, & &1.id))
    end

    test "the vf-graphql filter params narrow the connection, which still pages and counts" do
      user = fake_agent!()
      conn = user_conn(user)
      mine = some(5, fn -> fake_commitment!(user, %{note: "dig the beds", provider: user.id}) end)
      _other = fake_commitment!(user, %{note: "dig the beds", provider: fake_agent!().id})
      _unrelated = fake_commitment!(user, %{note: "bake", provider: user.id})

      fetch = fn vars ->
        fetch_connection(
          conn,
          "commitments",
          Map.put(vars, :filter, %{searchString: "beds", providerId: [user.id]}),
          "id",
          @filter_arg
        )
      end

      assert_connection_paging(conn, "commitments", Enum.map(mine, & &1.id), fetch: fetch)
    end

    test "finished and action narrow the connection" do
      user = fake_agent!()
      conn = user_conn(user)
      open = fake_commitment!(user, %{note: "a", finished: false, action: "work"})
      _done = fake_commitment!(user, %{note: "b", finished: true, action: "work"})
      _use = fake_commitment!(user, %{note: "c", finished: false, action: "use"})

      ids =
        conn
        |> fetch_connection(
          "commitments",
          %{first: 20, filter: %{finished: false, action: ["work"]}},
          "id",
          @filter_arg
        )
        |> connection_node_ids()

      assert ids == [open.id]
    end

    test "an agent's commitments edge takes AgentCommitmentFilterParams" do
      user = fake_agent!()
      conn = user_conn(user)
      work = fake_commitment!(user, %{note: "w", provider: user.id, action: "work"})
      _use = fake_commitment!(user, %{note: "g", provider: user.id, action: "use"})

      query = """
      query test($id: ID!, $filter: AgentCommitmentFilterParams) {
        person(id: $id) { commitments(filter: $filter) { id } }
      }
      """

      assert %{"data" => %{"person" => %{"commitments" => commitments}}} =
               gql_post_200(conn, %{
                 query: query,
                 variables: %{id: user.id, filter: %{action: "work"}}
               })

      assert Enum.map(commitments, & &1["id"]) == [work.id]
    end

    test "the old start and limit arguments are gone" do
      user = fake_agent!()
      query = "query test { commitments(start: \"x\", limit: 1) { id } }"
      assert %{"errors" => [_ | _]} = gql_post_200(user_conn(user), %{query: query})
    end
  end

  describe "commitment location" do
    test "a commitment has no atLocation field, and its create and update params have no atLocation" do
      conn = user_conn(fake_agent!())

      # control: `note` is still there
      for {kind, type} <- [
            {"fields", "Commitment"},
            {"inputFields", "CommitmentCreateParams"},
            {"inputFields", "CommitmentUpdateParams"}
          ] do
        assert %{"data" => %{"__type" => %{^kind => members}}} =
                 gql_post_200(conn, %{
                   query: ~s|{ __type(name: "#{type}") { #{kind} { name } } }|
                 })

        names = Enum.map(members, & &1["name"])
        assert "note" in names
        refute "atLocation" in names
      end
    end
  end
end
