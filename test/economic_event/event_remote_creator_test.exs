defmodule ValueFlows.EconomicEvent.EventRemoteCreatorTest do
  @moduledoc """
  An event created by a remote actor (as `EconomicEvents.ap_receive_activity/3` does with the actor of an incoming activity) is stored and shown, but does not move the quantities of resources on this instance: only the instance of the remote actor can say what its balances are.
  """
  use Bonfire.ValueFlows.DataCase, async: false
  @moduletag :federation

  import Tesla.Mock
  import ValueFlows.Simulate

  alias ValueFlows.EconomicEvent
  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicResource.EconomicResources

  setup do
    # `fake_remote_user` fetches the mocked actor over (mocked) HTTP
    mock_global(fn env -> ActivityPub.Test.HttpRequestMock.request(env) end)
    :ok
  end

  defp onhand(resource) do
    {:ok, resource} = EconomicResources.one(id: resource.id)
    {:ok, measure} = Bonfire.Quantify.Measures.one(id: resource.onhand_quantity_id)

    # an exact decimal; to_integer raises if the amount has a fraction, so the comparisons stay exact
    assert %Decimal{} = measure.has_numerical_value
    Decimal.to_integer(measure.has_numerical_value)
  end

  defp consume_one(user, resource, unit) do
    EconomicEvents.create(
      user,
      economic_event(%{
        action: "consume",
        provider: user.id,
        receiver: user.id,
        resource_inventoried_as: resource.id,
        resource_quantity: %{unit_id: unit.id, has_numerical_value: 1}
      })
    )
  end

  test "an event by a remote actor is stored, and leaves the quantity of their resource here as it was" do
    {:ok, remote} = Bonfire.Federate.ActivityPub.Simulate.fake_remote_user()
    unit = maybe_fake_unit(fake_agent!())
    # the copy here of the remote actor's resource
    resource = fake_economic_resource_holding!(remote, unit, 10)

    assert {:ok, %{economic_event: event}} = consume_one(remote, resource, unit)

    assert {:ok, _} = EconomicEvents.one(id: event.id)
    assert onhand(resource) == 10
  end

  test "the same event by a local actor lowers the quantity (control)" do
    alice = fake_agent!()
    unit = maybe_fake_unit(alice)
    resource = fake_economic_resource_holding!(alice, unit, 10)

    assert {:ok, %{economic_event: event}} = consume_one(alice, resource, unit)

    assert {:ok, _} = EconomicEvents.one(id: event.id)
    assert onhand(resource) == 9
  end
end
