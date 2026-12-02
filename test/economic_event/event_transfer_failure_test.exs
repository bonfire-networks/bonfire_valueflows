defmodule ValueFlows.EconomicEvent.EventTransferFailureTest do
  @moduledoc """
  An event whose effect on a resource fails is refused and leaves everything as it was: a transfer whose change of the receiving resource's holder fails, a quantity set on an empty resource in another unit than its other quantity, and a quantity update that cannot be applied.
  """
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate

  alias ValueFlows.EconomicEvent
  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicEvent.EventSideEffects
  alias ValueFlows.EconomicResource.EconomicResources

  defp measure_value(measure_id) do
    {:ok, measure} = Bonfire.Quantify.Measures.one(id: measure_id)

    # an exact decimal; to_integer raises if the amount has a fraction, so the comparisons stay exact
    assert %Decimal{} = measure.has_numerical_value
    Decimal.to_integer(measure.has_numerical_value)
  end

  defp onhand(resource) do
    {:ok, resource} = EconomicResources.one(id: resource.id)
    measure_value(resource.onhand_quantity_id)
  end

  defp events_count(resource) do
    from(e in EconomicEvent,
      where: e.resource_inventoried_as_id == ^resource.id,
      select: count(e.id)
    )
    |> repo().one()
  end

  describe "the change of the receiving resource's holder" do
    test "a transfer whose holder change fails is refused, and nothing moves" do
      alice = fake_agent!()
      bob = fake_agent!()
      carol = fake_agent!()
      unit = maybe_fake_unit(alice)
      from = fake_economic_resource_holding!(alice, unit, 10)
      # made by carol, so alice (accountable for it) may not update it, so cannot hand it to bob
      to = fake_economic_resource_holding!(carol, unit, 0, %{primary_accountable: alice.id})

      assert {:error, _} =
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

      assert events_count(from) == 0
      assert onhand(from) == 10
      assert onhand(to) == 0
    end

    test "the same transfer into a resource alice made succeeds (control)" do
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
      assert onhand(to) == 1
    end
  end

  describe "the first quantity of a resource" do
    # a resource with an accounting quantity of `unit` and no onhand quantity
    defp accounting_only!(user, unit) do
      {:ok, resource} =
        EconomicResources.create(
          user,
          economic_resource(%{accounting_quantity: %{unit_id: unit.id, has_numerical_value: 5}})
        )

      resource
    end

    test "transfer-custody into a resource with no onhand quantity and an accounting quantity in another unit is refused" do
      alice = fake_agent!()
      unit = maybe_fake_unit(alice)
      other_unit = maybe_fake_unit(alice)
      from = fake_economic_resource_holding!(alice, unit, 10)
      to = accounting_only!(alice, other_unit)

      assert {:error, _} =
               EconomicEvents.create(
                 alice,
                 economic_event(%{
                   action: "transfer-custody",
                   provider: alice.id,
                   receiver: alice.id,
                   resource_inventoried_as: from.id,
                   to_resource_inventoried_as: to.id,
                   resource_quantity: %{unit_id: unit.id, has_numerical_value: 1}
                 })
               )

      {:ok, to} = EconomicResources.one(id: to.id)
      assert is_nil(to.onhand_quantity_id)
      assert onhand(from) == 10
    end

    test "transfer-custody into a resource with no onhand quantity and an accounting quantity in the same unit sets it (control)" do
      alice = fake_agent!()
      unit = maybe_fake_unit(alice)
      from = fake_economic_resource_holding!(alice, unit, 10)
      to = accounting_only!(alice, unit)

      assert {:ok, _} =
               EconomicEvents.create(
                 alice,
                 economic_event(%{
                   action: "transfer-custody",
                   provider: alice.id,
                   receiver: alice.id,
                   resource_inventoried_as: from.id,
                   to_resource_inventoried_as: to.id,
                   resource_quantity: %{unit_id: unit.id, has_numerical_value: 1}
                 })
               )

      {:ok, to} = EconomicResources.one(id: to.id)
      assert measure_value(to.onhand_quantity_id) == 1
    end
  end

  describe "measurement_effect" do
    test "returns an error rather than raising when the measure cannot be updated" do
      missing = %{id: Needle.UID.generate()}

      assert {:error, _} = EventSideEffects.measurement_effect("increment", missing, 1)
      assert {:error, _} = EventSideEffects.measurement_effect("decrement", missing, 1)
    end
  end
end
