defmodule ValueFlows.EconomicEvent.EventExactAmountsTest do
  @moduledoc """
  Amounts are exact decimals, not floats: three transfers of 0.1 out of a resource holding 0.3 leave exactly zero.
  """
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate

  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicResource.EconomicResources

  defp onhand(resource) do
    {:ok, resource} = EconomicResources.one(id: resource.id)
    {:ok, measure} = Bonfire.Quantify.Measures.one(id: resource.onhand_quantity_id)
    measure.has_numerical_value
  end

  defp move(alice, unit, from, to, amount) do
    EconomicEvents.create(
      alice,
      economic_event(%{
        action: "transfer",
        provider: alice.id,
        receiver: alice.id,
        resource_inventoried_as: from.id,
        to_resource_inventoried_as: to.id,
        resource_quantity: %{unit_id: unit.id, has_numerical_value: amount}
      })
    )
  end

  test "three transfers of 0.1 from a resource holding 0.3 leave exactly zero, and the receiver holds exactly 0.3" do
    alice = fake_agent!()
    unit = maybe_fake_unit(alice)
    from = fake_economic_resource_holding!(alice, unit, 0.3)
    to = fake_economic_resource_holding!(alice, unit, 0)

    for _ <- 1..3, do: assert({:ok, _} = move(alice, unit, from, to, 0.1))

    assert %Decimal{} = onhand(from)
    assert Decimal.equal?(onhand(from), 0)
    assert Decimal.equal?(onhand(to), Decimal.new("0.3"))
  end
end
