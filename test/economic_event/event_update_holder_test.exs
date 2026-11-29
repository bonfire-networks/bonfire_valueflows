defmodule ValueFlows.EconomicEvent.EventUpdateHolderTest do
  @moduledoc """
  Updating a transfer event so that it names a new receiver changes the holder of the receiving resource, which the person updating must be allowed to do.
  """
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate

  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicResource.EconomicResources

  # alice transfers 1 from her resource into `to`, naming `receiver` as receiver: `to` is already held by the receiver, so its holder is not changed
  defp record_transfer(alice, receiver, unit, from, to) do
    {:ok, %{economic_event: event}} =
      EconomicEvents.create(
        alice,
        economic_event(%{
          action: "transfer",
          provider: alice.id,
          receiver: receiver.id,
          resource_inventoried_as: from.id,
          to_resource_inventoried_as: to.id,
          resource_quantity: %{unit_id: unit.id, has_numerical_value: 1}
        })
      )

    event
  end

  defp holder_of(resource) do
    {:ok, resource} = EconomicResources.one(id: resource.id)
    resource.primary_accountable_id
  end

  defp receiver_of(event) do
    {:ok, event} = EconomicEvents.one(id: event.id)
    event.receiver_id
  end

  test "the updater may edit the receiving resource: the update succeeds and the new receiver holds it (control)" do
    alice = fake_agent!()
    bob = fake_agent!()
    unit = maybe_fake_unit(alice)
    from = fake_economic_resource_holding!(alice, unit, 10)
    to = fake_economic_resource_holding!(alice, unit, 0)
    event = record_transfer(alice, alice, unit, from, to)

    assert {:ok, _} = EconomicEvents.update(alice, event, %{receiver: bob.id})

    assert receiver_of(event) == bob.id
    assert holder_of(to) == bob.id
  end

  test "the updater may not edit the receiving resource: the update fails and nothing changes" do
    alice = fake_agent!()
    bob = fake_agent!()
    carol = fake_agent!()
    unit = maybe_fake_unit(alice)
    from = fake_economic_resource_holding!(alice, unit, 10)
    to = fake_economic_resource_holding!(carol, unit, 0)
    event = record_transfer(alice, carol, unit, from, to)

    assert {:error, _} = EconomicEvents.update(alice, event, %{receiver: bob.id})

    assert receiver_of(event) == carol.id
    assert holder_of(to) == carol.id
  end
end
