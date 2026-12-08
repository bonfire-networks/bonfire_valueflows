defmodule ValueFlows.Agreement.GraphQLTest do
  # agreements through the GraphQL API: created with a scope, read back by id, listed as a Relay connection, all under the boundaries
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import Bonfire.Common.Simulation
  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]
  import ValueFlows.Test.Faking

  alias ValueFlows.Agreements

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  defp create_agreement(user, attrs \\ %{}) do
    {:ok, agreement} = Agreements.create(user, Map.merge(%{name: "Fair share"}, attrs))
    agreement
  end

  @create_mutation """
  mutation test($agreement: AgreementCreateParams) {
    createAgreement(agreement: $agreement) {
      agreement { id name note created }
    }
  }
  """

  @read_query """
  query test($id: ID) {
    agreement(id: $id) { id name note created }
  }
  """

  describe "createAgreement" do
    test "creates an agreement with a name, a note and a scope, and sets created from its id" do
      user = fake_agent!()
      scope = fake_agent!()

      assert %{"data" => %{"createAgreement" => %{"agreement" => agreement}}} =
               gql_post_200(user_conn(user), %{
                 query: @create_mutation,
                 variables: %{
                   agreement: %{
                     name: "Shared tools",
                     note: "Return them clean",
                     inScopeOf: [scope.id]
                   }
                 }
               })

      assert %{"id" => id, "name" => "Shared tools", "note" => "Return them clean"} = agreement
      assert {:ok, millis} = Needle.ULID.timestamp(id)
      assert {:ok, expected} = DateTime.from_unix(millis, :millisecond)
      assert {:ok, created, _} = DateTime.from_iso8601(agreement["created"])
      assert DateTime.compare(created, expected) == :eq

      assert {:ok, stored} = Agreements.one(id: id, user: user)
      assert stored.context_id == scope.id
      assert stored.creator_id == user.id
    end

    test "created has no input: a request that sets it is refused" do
      user = fake_agent!()

      assert %{"errors" => [_ | _]} =
               gql_post_200(user_conn(user), %{
                 query: @create_mutation,
                 variables: %{agreement: %{name: "Dated", created: "2020-01-01T00:00:00Z"}}
               })
    end
  end

  describe "agreement" do
    test "is read back by its creator, and not by another user (private by default)" do
      user = fake_agent!()
      other = fake_agent!()
      agreement = create_agreement(user, %{note: "Shared tools"})

      assert %{
               "data" => %{
                 "agreement" => %{"id" => id, "note" => "Shared tools", "created" => created}
               }
             } =
               gql_post_200(user_conn(user), %{query: @read_query, variables: %{id: agreement.id}})

      assert id == agreement.id
      assert is_binary(created)

      assert %{"data" => %{"agreement" => nil}} =
               gql_post_200(user_conn(other), %{
                 query: @read_query,
                 variables: %{id: agreement.id}
               })
    end

    test "one created public is read by another user (control)" do
      user = fake_agent!()
      other = fake_agent!()
      agreement = create_agreement(user, %{to_boundaries: "public"})

      assert %{"data" => %{"agreement" => %{"id" => id}}} =
               gql_post_200(user_conn(other), %{
                 query: @read_query,
                 variables: %{id: agreement.id}
               })

      assert id == agreement.id
    end
  end

  describe "agreements connection" do
    test "pages through the creator's agreements, and another user's private one is neither listed nor counted" do
      user = fake_agent!()
      other = fake_agent!()
      mine = some(5, fn -> create_agreement(user) end)
      hidden = create_agreement(other)

      conn = user_conn(user)
      assert_connection_paging(conn, "agreements", Enum.map(mine, & &1.id))

      refute hidden.id in connection_node_ids(fetch_connection(conn, "agreements", %{first: 20}))
    end

    test "the old agreements(start, limit) list is gone" do
      user = fake_agent!()
      conn = user_conn(user)

      assert %{"data" => %{"agreements" => %{"edges" => []}}} =
               gql_post_200(conn, %{query: connection_query("agreements")}),
             "control: the connection query is accepted"

      assert %{"errors" => [_ | _]} =
               gql_post_200(conn, %{
                 query: "query test { agreements(start: \"x\", limit: 1) { id } }"
               })
    end
  end
end
