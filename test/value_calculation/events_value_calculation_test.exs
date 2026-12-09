# needs the optional `bonfire_valueflows_observe` extension
if Code.ensure_loaded?(ValueFlows.Observe.Simulate) do
  defmodule ValueFlows.EventsValueCalculationTest do
    use Bonfire.ValueFlows.DataCase, async: true

    import Bonfire.Quantify.Simulate, only: [fake_unit!: 1]
    import ValueFlows.Simulate
    import ValueFlows.Test.Faking
    import ValueFlows.Observe.Simulate

    alias ValueFlows.Claim
    alias ValueFlows.EconomicEvent.EconomicEvents
    alias ValueFlows.Knowledge.Action.Actions

    alias ValueFlows.Observe.Observations

    alias Decimal, as: D

    # a new observable property is filed under the root that observe seeds (with the grant for local users to create under it), as an instance has it once migrated, and creating one is `:not_found` without it
    setup do
      ValueFlows.Observe.Seeds.up(nil)
      :ok
    end

    # the claims a calculation made for an event
    defp claims_for(event) do
      from(c in Claim, where: c.triggered_by_id == ^event.id)
      |> repo().all()
      |> repo().preload([:resource_quantity, :effort_quantity])
    end

    describe "create a claim" do
      test "that has a matching action, owed by the receiver of the event to its provider" do
        user = fake_agent!()
        receiver = fake_agent!()
        action = action()

        calc =
          fake_value_calculation!(user, %{
            action: action.id,
            # a random value action of "work" or "use" would put the result in the effort quantity instead
            value_action: "raise",
            formula: "(+ 1 effortQuantity)"
          })

        event =
          fake_economic_event!(user, %{
            action: action.id,
            provider: user.id,
            receiver: receiver.id
          })

        assert [claim] = claims_for(event)
        assert claim.action_id == calc.value_action_id
        assert claim.action_id == "raise"
        assert claim.provider_id == receiver.id
        assert claim.receiver_id == user.id
        assert claim.triggered_by_id == event.id

        assert D.equal?(
                 claim.resource_quantity.has_numerical_value,
                 D.add(1, event.effort_quantity.has_numerical_value)
               )
      end

      test "and no reciprocal event" do
        user = fake_agent!()
        action = action()

        calc =
          fake_value_calculation!(user, %{
            action: action.id,
            value_action: "raise",
            formula: "(+ 1 effortQuantity)"
          })

        assert {:ok, %{economic_event: event, claims: claims}} =
                 EconomicEvents.create(
                   user,
                   economic_event(%{
                     action: action.id,
                     resource_quantity:
                       Bonfire.Quantify.Simulate.measure(%{unit_id: calc.value_unit_id}),
                     effort_quantity:
                       Bonfire.Quantify.Simulate.measure(%{unit_id: calc.value_unit_id})
                   })
                 )

        # control: the claim is made
        assert [%Claim{id: claim_id}] = claims
        assert [%Claim{id: ^claim_id}] = claims_for(event)

        assert {:error, :not_found} = EconomicEvents.one(calculated_using_id: calc.id)
        assert {:error, :not_found} = EconomicEvents.one(corrects_id: event.id)
      end

      test "effort quantity if action is work or use" do
        user = fake_agent!()
        action = action()

        assert {:ok, value_action} =
                 ["use", "work"]
                 |> Faker.Util.pick()
                 |> Actions.action()

        fake_value_calculation!(user, %{
          action: action.id,
          value_action: value_action.id,
          formula: "(+ 1 resourceQuantity)"
        })

        event = fake_economic_event!(user, %{action: action.id})

        assert [claim] = claims_for(event)
        assert claim.action_id == value_action.id

        assert D.equal?(
                 claim.effort_quantity.has_numerical_value,
                 D.add(1, event.resource_quantity.has_numerical_value)
               )
      end

      test "use of quality" do
        user = fake_agent!()
        unit = fake_unit!(user)
        action = action()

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

        assert [claim] = claims_for(event)

        assert D.equal?(
                 claim.resource_quantity.has_numerical_value,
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

      # TODO: no behaviour is defined for the side effects of a calculation's claim, which is made without the resource of the original event. Write the assertions once that is specified.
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
