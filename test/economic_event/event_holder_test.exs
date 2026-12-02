defmodule ValueFlows.EconomicEvent.EventHolderTest do
  @moduledoc """
  Only the holder of a resource, or someone granted access to it, can record an event that takes from it, even when the event names the holder as its provider.
  """
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate

  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicResource.EconomicResources

  defp onhand(resource) do
    {:ok, resource} = EconomicResources.one(id: resource.id)
    {:ok, measure} = Bonfire.Quantify.Measures.one(id: resource.onhand_quantity_id)

    # an exact decimal; to_integer raises if the amount has a fraction, so the comparisons stay exact
    assert %Decimal{} = measure.has_numerical_value
    Decimal.to_integer(measure.has_numerical_value)
  end

  # `user` records a transfer of 1 from `from` to `to`, naming `provider` as provider and themselves as receiver
  defp transfer(user, provider, from, to, unit) do
    EconomicEvents.create(
      user,
      economic_event(%{
        action: "transfer",
        provider: provider.id,
        receiver: user.id,
        resource_inventoried_as: from.id,
        to_resource_inventoried_as: to.id,
        resource_quantity: %{unit_id: unit.id, has_numerical_value: 1}
      })
    )
  end

  test "someone else cannot take from a resource by naming its holder as provider" do
    alice = fake_agent!()
    bob = fake_agent!()
    unit = maybe_fake_unit(alice)
    from = fake_economic_resource_holding!(alice, unit, 10)
    to = fake_economic_resource_holding!(bob, unit, 0)

    assert {:error, _} = transfer(bob, alice, from, to, unit)
    assert onhand(from) == 10
    assert onhand(to) == 0
  end

  test "the holder can record the same transfer (control)" do
    alice = fake_agent!()
    bob = fake_agent!()
    unit = maybe_fake_unit(alice)
    from = fake_economic_resource_holding!(alice, unit, 10)
    to = fake_economic_resource_holding!(alice, unit, 0)

    assert {:ok, _} =
             EconomicEvents.create(
               alice,
               economic_event(%{
                 action: "transfer",
                 provider: alice.id,
                 receiver: bob.id,
                 resource_inventoried_as: from.id,
                 to_resource_inventoried_as: to.id,
                 resource_quantity: %{unit_id: unit.id, has_numerical_value: 1}
               })
             )

    assert onhand(from) == 9
  end

  describe "a transfer into a resource held by someone other than the receiver" do
    # alice transfers 1 from her resource to `to`, naming bob as receiver
    defp transfer_to_bob(alice, bob, from, to, unit) do
      EconomicEvents.create(
        alice,
        economic_event(%{
          action: "transfer",
          provider: alice.id,
          receiver: bob.id,
          resource_inventoried_as: from.id,
          to_resource_inventoried_as: to.id,
          resource_quantity: %{unit_id: unit.id, has_numerical_value: 1}
        })
      )
    end

    test "the creator may edit the resource: the transfer succeeds and the receiver becomes its holder (control)" do
      alice = fake_agent!()
      bob = fake_agent!()
      unit = maybe_fake_unit(alice)
      from = fake_economic_resource_holding!(alice, unit, 10)
      to = fake_economic_resource_holding!(alice, unit, 0)

      assert {:ok, _} = transfer_to_bob(alice, bob, from, to, unit)

      assert onhand(from) == 9
      assert onhand(to) == 1
      assert {:ok, to} = EconomicResources.one(id: to.id)
      assert to.primary_accountable_id == bob.id
    end

    test "the creator may not edit the resource: the transfer is refused and nothing moves" do
      alice = fake_agent!()
      bob = fake_agent!()
      carol = fake_agent!()
      unit = maybe_fake_unit(alice)
      from = fake_economic_resource_holding!(alice, unit, 10)
      to = fake_economic_resource_holding!(carol, unit, 0)

      assert {:error, _} = transfer_to_bob(alice, bob, from, to, unit)

      assert onhand(from) == 10
      assert onhand(to) == 0
      assert {:ok, to} = EconomicResources.one(id: to.id)
      assert to.primary_accountable_id == carol.id
    end
  end
end
