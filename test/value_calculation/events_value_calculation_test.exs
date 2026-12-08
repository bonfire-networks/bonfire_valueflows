# needs the optional `bonfire_valueflows_observe` extension
if Code.ensure_loaded?(ValueFlows.Observe.Simulate) do
  defmodule ValueFlows.EventsValueCalculationTest do
    use Bonfire.ValueFlows.DataCase, async: true

    import Bonfire.Quantify.Simulate, only: [fake_unit!: 1]
    import ValueFlows.Simulate
    import ValueFlows.Test.Faking
    import ValueFlows.Observe.Simulate

    alias ValueFlows.EconomicEvent.EconomicEvents
    alias ValueFlows.Knowledge.Action.Actions

    alias ValueFlows.Observe.Observations

    alias Decimal, as: D

    # a new observable property is filed under the root that observe seeds (with the grant for local users to create under it), as an instance has it once migrated, and creating one is `:not_found` without it
    setup do
      ValueFlows.Observe.Seeds.up(nil)
      :ok
    end

    describe "create a reciprocal event" do
      test "that has a matching action" do
        user = fake_agent!()
        action = action()

        calc =
          fake_value_calculation!(user, %{
            action: action.id,
            # a random value action of "work" or "use" would put the result in the effort quantity instead
            value_action: "raise",
            formula: "(+ 1 effortQuantity)"
          })

        event = fake_economic_event!(user, %{action: action.id})

        assert {:ok, reciprocal} = EconomicEvents.one(calculated_using_id: calc.id)

        assert reciprocal = EconomicEvents.preload_all(reciprocal)
        assert reciprocal.action_id == calc.value_action_id

        assert D.equal?(
                 reciprocal.resource_quantity.has_numerical_value,
                 D.add(1, reciprocal.effort_quantity.has_numerical_value)
               )
      end

      test "effort quantity if action is work or use" do
        user = fake_agent!()
        action = action()

        assert {:ok, value_action} =
                 ["use", "work"]
                 |> Faker.Util.pick()
                 |> Actions.action()

        calc =
          fake_value_calculation!(user, %{
            action: action.id,
            value_action: value_action.id,
            formula: "(+ 1 resourceQuantity)"
          })

        event = fake_economic_event!(user, %{action: action.id})

        assert {:ok, reciprocal} = EconomicEvents.one(calculated_using_id: calc.id)

        assert reciprocal = EconomicEvents.preload_all(reciprocal)

        assert D.equal?(
                 reciprocal.effort_quantity.has_numerical_value,
                 D.add(1, reciprocal.resource_quantity.has_numerical_value)
               )
      end

      test "use of quality" do
        user = fake_agent!()
        unit = fake_unit!(user)
        action = action()

        calc =
          fake_value_calculation!(user, %{
            action: action.id,
            # a random value action of "work" or "use" would put the result in the effort quantity instead
            value_action: "raise",
            formula: "(* quality resourceQuantity 2)"
          })

        resource = fake_economic_resource!(user, %{}, unit)

        phenon = fake_observable_phenomenon!(user)

        assert {:ok, observation} =
                 Observations.create(
                   user,
                   observation(
                     %{},
                     resource,
                     fake_observable_property!(user),
                     phenon
                   )
                 )

        event =
          fake_economic_event!(
            user,
            %{
              action: action.id,
              resource_inventoried_as: resource.id
            },
            unit
          )

        assert {:ok, reciprocal} = EconomicEvents.one(calculated_using_id: calc.id)

        assert reciprocal = EconomicEvents.preload_all(reciprocal)

        assert D.equal?(
                 reciprocal.resource_quantity.has_numerical_value,
                 D.mult(
                   D.from_float(phenon.formula_quantifier),
                   # the formula multiplies the quantity of the original event, not the one it produces
                   D.mult(
                     event.resource_quantity.has_numerical_value,
                     D.new(2)
                   )
                 )
               )
      end

      # TODO: no behaviour is defined for the side effects of a calculation's reciprocal event: it is created without the resource of the original event (`create_reciprocal_events/1` drops `resource_inventoried_as_id` and the quantity ids), so `EventSideEffects` has no resource to move on it. Write the assertions once that is specified.
      @tag :skip
      test "side effects are computed correctly" do
        user = fake_agent!()
        action = action()
        calc = fake_value_calculation!(user, %{formula: "(* 0.5 effortQuantity)"})
        event = fake_economic_event!(user, %{action: action.id})

        assert false = "TODO"
      end
    end
  end
end
