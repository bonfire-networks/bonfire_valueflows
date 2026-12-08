defmodule ValueFlows.Knowledge.Action.ActionsTest do
  use Bonfire.ValueFlows.DataCase, async: true

  # import Bonfire.Common.Simulation

  # import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  alias ValueFlows.Knowledge.Action.Actions

  describe "action" do
    test "fetches an action" do
      assert {:ok, fetched} = Actions.action(:move)
      assert_action(fetched)
      assert {:ok, fetched} = Actions.action("move")
      assert_action(fetched)
    end

    test "the ids are the spec's camel case ones" do
      for id <- ~w(deliverService transferAllRights transferCustody) do
        assert {:ok, %{id: ^id}} = Actions.action(id)
      end

      for id <- ~w(deliver-service transfer-all-rights transfer-custody) do
        assert {:error, :not_found} = Actions.action(id)
      end
    end

    test "an action is also found by the label it shows" do
      assert {:ok, %{id: "transferCustody", label: "transfer custody"}} =
               Actions.action(%{label: "transfer custody"})
    end

    test "has the effects the spec gives it" do
      assert {:ok, transfer} = Actions.action("transfer")

      assert %{
               accounting_effect: "decrementIncrement",
               onhand_effect: "decrementIncrement",
               location_effect: "updateTo",
               contained_effect: "notApplicable",
               accountable_effect: "updateTo",
               stage_effect: "notApplicable",
               state_effect: "updateTo",
               input_output: "notApplicable",
               pairs_with: "notApplicable",
               event_quantity: "resource",
               create_resource: "optionalTo"
             } = transfer

      assert {:ok, %{input_output: "outputInput"}} = Actions.action("deliverService")

      assert {:ok,
              %{
                accounting_effect: "notApplicable",
                onhand_effect: "increment",
                location_effect: "update",
                stage_effect: "update",
                pairs_with: "pickup"
              }} = Actions.action("dropoff")
    end
  end
end
