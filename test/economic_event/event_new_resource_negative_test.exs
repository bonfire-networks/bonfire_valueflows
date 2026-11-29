defmodule ValueFlows.EconomicEvent.EventNewResourceNegativeTest do
  @moduledoc """
  A resource made by an event (the target of a transfer that names none) does not inherit `allow_negative` from the resource it is made from: it has it only when the event's attrs set it.
  """
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate

  alias ValueFlows.EconomicEvent.EconomicEvents

  # alice transfers 1 from a resource that may go negative, with no target resource, so one is made
  defp transfer_into_new_resource(extra_attrs) do
    alice = fake_agent!()
    unit = maybe_fake_unit(alice)
    from = fake_economic_resource_holding!(alice, unit, 5, %{allow_negative: true})
    assert from.allow_negative == true

    assert {:ok, %{economic_resource: new}} =
             EconomicEvents.create(
               alice,
               economic_event(
                 Map.merge(
                   %{
                     action: "transfer",
                     provider: alice.id,
                     receiver: alice.id,
                     resource_inventoried_as: from.id,
                     resource_quantity: %{unit_id: unit.id, has_numerical_value: 1}
                   },
                   extra_attrs
                 )
               )
             )

    new
  end

  test "the new resource is not allowed to go negative, though its source is" do
    new = transfer_into_new_resource(%{})

    assert new.allow_negative == false
  end

  test "the new resource is allowed to go negative when the event's attrs say so" do
    new = transfer_into_new_resource(%{allow_negative: true})

    assert new.allow_negative == true
  end
end
