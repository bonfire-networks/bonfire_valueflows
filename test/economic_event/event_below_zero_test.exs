defmodule ValueFlows.EconomicEvent.EventBelowZeroTest do
  @moduledoc """
  An event that would take a resource's quantity below zero is refused, unless the resource is marked as allowed to go negative (`allow_negative`, as a mutual credit account is).
  """
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate

  alias ValueFlows.EconomicEvent
  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicResource.EconomicResources

  defp onhand(resource) do
    {:ok, resource} = EconomicResources.one(id: resource.id)
    {:ok, measure} = Bonfire.Quantify.Measures.one(id: resource.onhand_quantity_id)

    # an exact decimal; to_integer raises if the amount has a fraction, so the comparisons stay exact
    assert %Decimal{} = measure.has_numerical_value
    Decimal.to_integer(measure.has_numerical_value)
  end

  defp events_count(resource) do
    from(e in EconomicEvent,
      where: e.resource_inventoried_as_id == ^resource.id,
      select: count(e.id)
    )
    |> repo().one()
  end

  # `alice` moves 1 from `from` to `to`
  defp move_one(alice, unit, from, to) do
    EconomicEvents.create(
      alice,
      economic_event(%{
        action: "transfer",
        provider: alice.id,
        receiver: alice.id,
        resource_inventoried_as: from.id,
        to_resource_inventoried_as: to.id,
        resource_quantity: %{unit_id: unit.id, has_numerical_value: 1}
      })
    )
  end

  defp setup_resources(from_overrides \\ %{}) do
    alice = fake_agent!()
    unit = maybe_fake_unit(alice)
    from = fake_economic_resource_holding!(alice, unit, 1, from_overrides)
    to = fake_economic_resource_holding!(alice, unit, 0)
    {alice, unit, from, to}
  end

  test "a second transfer of the last unit is refused, and the balance stays at zero" do
    {alice, unit, from, to} = setup_resources()

    assert {:ok, _} = move_one(alice, unit, from, to)
    assert {:error, _} = move_one(alice, unit, from, to)

    assert onhand(from) == 0
    assert onhand(to) == 1
    assert events_count(from) == 1
  end

  # Both tasks share the test's one sandbox connection, so their queries run one after the other, not in parallel: this proves the guard is part of the SQL update (the second update finds the balance already at zero), not that two real connections race safely
  test "two transfers of the last unit, started as two tasks on one sandbox connection: one succeeds, one is refused (proves the SQL guard, not true parallel runs)" do
    {alice, unit, from, to} = setup_resources()

    results =
      [
        Task.async(fn -> move_one(alice, unit, from, to) end),
        Task.async(fn -> move_one(alice, unit, from, to) end)
      ]
      |> Task.await_many()

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &match?({:error, _}, &1)) == 1
    assert onhand(from) == 0
    assert onhand(to) == 1
  end

  test "a resource allowed to go negative accepts both" do
    {alice, unit, from, to} = setup_resources(%{allow_negative: true})

    assert {:ok, _} = move_one(alice, unit, from, to)
    assert {:ok, _} = move_one(alice, unit, from, to)

    assert onhand(from) == -1
    assert onhand(to) == 2
  end

  test "adding to a resource that is already below zero is not refused" do
    {alice, unit, from, to} = setup_resources(%{allow_negative: true})

    assert {:ok, _} = move_one(alice, unit, from, to)
    assert {:ok, _} = move_one(alice, unit, from, to)
    assert onhand(from) == -1

    # `from` receives 1 back, going from -1 to 0
    assert {:ok, _} = move_one(alice, unit, to, from)
    assert onhand(from) == 0
  end
end
