defmodule ValueFlows.EconomicEvent.EventReverseTest do
  @moduledoc """
  `reverse/2` creates the opposite of an event, pointing to the first, and reversing an event again returns the reversal that exists.
  """
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate

  alias ValueFlows.EconomicEvent
  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicResource.EconomicResources

  # two resources of one person, the first holding 10
  defp setup_resources do
    alice = fake_agent!()
    unit = maybe_fake_unit(alice)
    from = fake_economic_resource_holding!(alice, unit, 10)
    to = fake_economic_resource_holding!(alice, unit, 0)
    %{alice: alice, unit: unit, from: from, to: to}
  end

  defp transfer(%{alice: alice, unit: unit, from: from, to: to}) do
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

  defp onhand(resource) do
    {:ok, resource} = EconomicResources.one(id: resource.id)
    {:ok, measure} = Bonfire.Quantify.Measures.one(id: resource.onhand_quantity_id)

    # an exact decimal; to_integer raises if the amount has a fraction, so the comparisons stay exact
    assert %Decimal{} = measure.has_numerical_value
    Decimal.to_integer(measure.has_numerical_value)
  end

  defp events_count(%{from: from, to: to}) do
    from(e in EconomicEvent,
      where: e.resource_inventoried_as_id in [^from.id, ^to.id],
      select: count(e.id)
    )
    |> repo().one()
  end

  describe "reverse" do
    test "gives both balances back, as a second event pointing to the first" do
      ctx = setup_resources()

      assert {:ok, %{economic_event: first}} = transfer(ctx)
      assert onhand(ctx.from) == 9
      assert onhand(ctx.to) == 1

      assert {:ok, %{economic_event: reversal}} = EconomicEvents.reverse(ctx.alice, first)

      assert reversal.triggered_by_id == first.id
      assert reversal.resource_inventoried_as_id == ctx.to.id
      assert reversal.to_resource_inventoried_as_id == ctx.from.id
      assert onhand(ctx.from) == 10
      assert onhand(ctx.to) == 0
      assert events_count(ctx) == 2
    end

    test "reversing twice changes nothing" do
      ctx = setup_resources()

      assert {:ok, %{economic_event: first}} = transfer(ctx)
      assert {:ok, %{economic_event: reversal}} = EconomicEvents.reverse(ctx.alice, first)
      assert {:ok, %{economic_event: again}} = EconomicEvents.reverse(ctx.alice, first)

      assert again.id == reversal.id
      assert onhand(ctx.from) == 10
      assert onhand(ctx.to) == 0
      assert events_count(ctx) == 2
    end
  end
end
