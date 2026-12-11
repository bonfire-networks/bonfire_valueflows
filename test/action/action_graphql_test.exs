defmodule Valueflows.Knowledge.Action.GraphQLTest do
  use Bonfire.ValueFlows.DataCase, async: true

  # import Bonfire.Common.Simulation

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  @debug false
  @schema Bonfire.API.GraphQL.Schema

  describe "action" do
    test "fetches an existing action by id (via HTTP)" do
      user = fake_agent!()
      action = action()

      q = action_query()
      conn = user_conn(user)
      assert_action(grumble_post_key(q, conn, :action, %{id: action.id}))
    end

    test "returns the accounting effect and the five other effects" do
      user = fake_agent!()

      assert %{
               "label" => "transfer custody",
               "accountingEffect" => "notApplicable",
               "onhandEffect" => "decrementIncrement",
               "locationEffect" => "updateTo",
               "containedEffect" => "notApplicable",
               "accountableEffect" => "notApplicable",
               "stageEffect" => "notApplicable",
               "stateEffect" => "updateTo"
             } =
               grumble_post_key(
                 action_query(),
                 user_conn(user),
                 :action,
                 %{id: "transferCustody"}
               )
    end

    test "fetches an existing action by id (via Absinthe.run)" do
      user = fake_agent!()
      action = action()

      # root queries need a login, and run_query_id passes no context
      q = Bonfire.API.GraphQL.QueryHelper.query_with_id(@schema, :action, 3)

      assert {:ok, %{data: %{"action" => queried}}} =
               Absinthe.run(q, @schema,
                 variables: %{"id" => action.id},
                 context: %{current_user: user}
               )

      assert queried

      assert_action(queried)
    end
  end

  describe "Action.note" do
    test "gives the note of the action, in the single query and the list" do
      conn = user_conn(fake_agent!())
      {:ok, %{note: note}} = ValueFlows.Knowledge.Action.Actions.action("transfer")
      assert is_binary(note)

      assert %{"data" => %{"action" => %{"id" => "transfer", "note" => ^note}}} =
               gql_post_200(conn, %{
                 query: ~s|{ action(id: "transfer") { id note } }|
               })

      assert %{"data" => %{"actions" => actions}} =
               gql_post_200(conn, %{query: "{ actions { id note } }"})

      assert %{"note" => ^note} = Enum.find(actions, &(&1["id"] == "transfer"))
    end
  end

  describe "actions" do
    test "fetches all actions" do
      user = fake_agent!()
      _actions = actions()
      q = actions_query()
      conn = user_conn(user)

      assert actions = grumble_post_key(q, conn, :actions, %{})
      assert Enum.count(actions) > 1
    end
  end
end
