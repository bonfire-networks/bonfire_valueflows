defmodule ValueFlows.EconomicEvent.EventEmptyResourceTest do
  @moduledoc """
  A resource with no quantity yet is treated as holding zero: an event that adds to it works, one that takes from it is refused unless the resource may go negative (`allow_negative`).
  """
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate

  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicResource.EconomicResources

  # a resource that has no quantities at all
  defp empty_resource(user, overrides \\ %{}) do
    {:ok, resource} = EconomicResources.create(user, economic_resource(overrides))
    assert is_nil(resource.onhand_quantity_id)
    assert is_nil(resource.accounting_quantity_id)
    resource
  end

  defp quantities(resource) do
    {:ok, resource} = EconomicResources.one(id: resource.id)

    value = fn id ->
      # an exact decimal; to_integer raises if the amount has a fraction, so the comparisons stay exact
      id &&
        elem(Bonfire.Quantify.Measures.one(id: id), 1).has_numerical_value
        |> then(fn %Decimal{} = value -> Decimal.to_integer(value) end)
    end

    {value.(resource.onhand_quantity_id), value.(resource.accounting_quantity_id)}
  end

  defp record(user, action, resource, unit, amount) do
    EconomicEvents.create(
      user,
      economic_event(%{
        action: action,
        provider: user.id,
        receiver: user.id,
        resource_inventoried_as: resource.id,
        resource_quantity: %{unit_id: unit.id, has_numerical_value: amount}
      })
    )
  end

  test "an increment on an empty resource sets its quantity to the amount (control)" do
    alice = fake_agent!()
    unit = maybe_fake_unit(alice)
    resource = empty_resource(alice)

    assert {:ok, _} = record(alice, "raise", resource, unit, 3)

    assert quantities(resource) == {3, 3}
  end

  test "a decrement on an empty resource is refused, and the resource stays empty" do
    alice = fake_agent!()
    unit = maybe_fake_unit(alice)
    resource = empty_resource(alice)

    assert {:error, _} = record(alice, "consume", resource, unit, 3)

    assert quantities(resource) == {nil, nil}
  end

  test "a decrement on an empty resource that may go negative starts its quantity at minus the amount" do
    alice = fake_agent!()
    unit = maybe_fake_unit(alice)
    resource = empty_resource(alice, %{allow_negative: true})

    assert {:ok, _} = record(alice, "consume", resource, unit, 3)

    assert quantities(resource) == {-3, -3}
  end
end
