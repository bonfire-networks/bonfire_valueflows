defmodule ValueFlows.EconomicEvent.ActionEffectsTest do
  @moduledoc """
  An event applies its action's state, stage, location and accountable effects to its resources: `update` to the resource, `updateTo` to the receiving resource, `new` to a resource the event creates. An action with `notApplicable` leaves the resource as it was.
  """
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate

  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicResource.EconomicResources

  defp resource!(user, unit, attrs \\ %{}),
    do: fake_economic_resource!(user, Map.merge(%{state: "untested"}, attrs), unit)

  defp reload(resource) do
    {:ok, resource} = EconomicResources.one(id: resource.id)
    resource
  end

  defp create_event(user, unit, attrs) do
    EconomicEvents.create(
      user,
      economic_event(
        Map.merge(
          %{resource_quantity: %{unit_id: unit.id, has_numerical_value: 1}},
          attrs
        )
      )
    )
  end

  describe "stateEffect" do
    test "update (use) sets the state of the resource, not of the receiving one" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource = resource!(user, unit)
      other = resource!(user, unit)
      assert reload(resource).state_id == "untested", "control: the state it starts with"

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "use",
                 state: "pass",
                 resource_inventoried_as: resource.id,
                 to_resource_inventoried_as: other.id
               })

      assert reload(resource).state_id == "pass"
      assert reload(other).state_id == "untested"
    end

    test "update leaves the holder of the resource as it was" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource = resource!(user, unit)

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "use",
                 state: "pass",
                 resource_inventoried_as: resource.id
               })

      assert reload(resource).primary_accountable_id == resource.primary_accountable_id
    end

    test "update without a state in the event leaves the state as it was" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource = resource!(user, unit)

      assert {:ok, _} =
               create_event(user, unit, %{action: "use", resource_inventoried_as: resource.id})

      assert reload(resource).state_id == "untested"
    end

    test "updateTo (transfer) sets the state of the receiving resource, not of the first" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      from = resource!(user, unit)
      to = resource!(user, unit)

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "transfer",
                 state: "pass",
                 resource_inventoried_as: from.id,
                 to_resource_inventoried_as: to.id
               })

      assert reload(to).state_id == "pass"
      assert reload(from).state_id == "untested"
    end

    test "notApplicable (work) leaves the state as it was" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource = resource!(user, unit)

      assert {:ok, _} =
               EconomicEvents.create(
                 user,
                 economic_event(%{
                   action: "work",
                   state: "pass",
                   resource_inventoried_as: resource.id,
                   effort_quantity: %{unit_id: unit.id, has_numerical_value: 1}
                 })
               )

      assert reload(resource).state_id == "untested"
    end

    test "a resource the person may not update is refused, and left as it was" do
      owner = fake_agent!()
      other = fake_agent!()
      unit = maybe_fake_unit(owner)
      resource = resource!(owner, unit)
      refute ValueFlows.Util.can?(other, :edit, resource) == :ok, "control: they may not edit it"

      assert {:error, _} =
               create_event(other, unit, %{
                 action: "use",
                 state: "pass",
                 provider: owner.id,
                 receiver: other.id,
                 resource_inventoried_as: resource.id
               })

      assert reload(resource).state_id == "untested"
    end
  end

  describe "stageEffect" do
    test "update (modify) sets the stage to the specification the output process is based on" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource = resource!(user, unit)
      spec = fake_process_specification!(user)
      process = fake_process!(user, %{based_on: spec.id})
      assert is_nil(reload(resource).stage_id), "control: no stage yet"

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "modify",
                 output_of: process.id,
                 resource_inventoried_as: resource.id
               })

      assert reload(resource).stage_id == spec.id
    end

    test "update with an output process based on nothing leaves the stage as it was" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource = resource!(user, unit)
      process = fake_process!(user)

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "modify",
                 output_of: process.id,
                 resource_inventoried_as: resource.id
               })

      assert is_nil(reload(resource).stage_id)
    end

    test "notApplicable (pickup) leaves the stage as it was" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource = resource!(user, unit)
      spec = fake_process_specification!(user)
      process = fake_process!(user, %{based_on: spec.id})

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "pickup",
                 input_of: process.id,
                 resource_inventoried_as: resource.id
               })

      assert is_nil(reload(resource).stage_id)
    end
  end

  describe "locationEffect" do
    test "update (modify) sets the current location from the event's location" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource = resource!(user, unit)
      location_id = fake_geolocation_id()
      assert is_nil(reload(resource).current_location_id), "control: no location yet"

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "modify",
                 at_location: location_id,
                 resource_inventoried_as: resource.id
               })

      assert reload(resource).current_location_id == location_id
    end

    test "notApplicable (use) leaves the location as it was" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource = resource!(user, unit)

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "use",
                 at_location: fake_geolocation_id(),
                 resource_inventoried_as: resource.id
               })

      assert is_nil(reload(resource).current_location_id)
    end

    test "new (produce) puts the location on the resource the event creates" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      location_id = fake_geolocation_id()

      assert {:ok, %{economic_event: event}} =
               create_event(user, unit, %{action: "produce", at_location: location_id})

      assert reload(event.resource_inventoried_as).current_location_id == location_id
    end
  end

  describe "locationEffect updateTo" do
    for action <- ["move", "transfer", "transferCustody"] do
      test "#{action} sets the location of the receiving resource from the event's toLocation, not its atLocation" do
        user = fake_agent!()
        unit = maybe_fake_unit(user)
        from = resource!(user, unit)
        to = resource!(user, unit)
        at_id = fake_geolocation_id()
        to_id = fake_geolocation_id()

        assert {:ok, %{economic_event: event}} =
                 create_event(user, unit, %{
                   action: unquote(action),
                   at_location: at_id,
                   to_location: to_id,
                   resource_inventoried_as: from.id,
                   to_resource_inventoried_as: to.id
                 })

        assert event.to_location_id == to_id
        assert reload(to).current_location_id == to_id
        assert is_nil(reload(from).current_location_id)
      end
    end

    test "an event with no toLocation leaves the receiving resource's location as it was" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      from = resource!(user, unit)
      to = resource!(user, unit)

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "move",
                 at_location: fake_geolocation_id(),
                 resource_inventoried_as: from.id,
                 to_resource_inventoried_as: to.id
               })

      assert is_nil(reload(to).current_location_id)
    end

    test "notApplicable (modify) leaves the receiving resource's location as it was" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      from = resource!(user, unit)
      to = resource!(user, unit)

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "modify",
                 to_location: fake_geolocation_id(),
                 resource_inventoried_as: from.id,
                 to_resource_inventoried_as: to.id
               })

      assert is_nil(reload(to).current_location_id)
    end
  end

  describe "accountableEffect" do
    test "new (produce) makes the receiver accountable for the resource the event creates" do
      user = fake_agent!()
      receiver = fake_agent!()
      unit = maybe_fake_unit(user)

      assert {:ok, %{economic_event: event}} =
               create_event(user, unit, %{
                 action: "produce",
                 provider: user.id,
                 receiver: receiver.id
               })

      assert reload(event.resource_inventoried_as).primary_accountable_id == receiver.id
    end

    test "new (produce) hands back the receiver as the holder, in the event and the resource" do
      user = fake_agent!()
      receiver = fake_agent!()
      unit = maybe_fake_unit(user)

      assert {:ok, %{economic_event: event, economic_resource: resource}} =
               create_event(user, unit, %{
                 action: "produce",
                 provider: user.id,
                 receiver: receiver.id
               })

      assert resource.primary_accountable_id == receiver.id
      assert event.resource_inventoried_as.primary_accountable_id == receiver.id
    end

    test "new (produce) with no receiver named keeps the creator accountable" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      assert {:ok, %{economic_event: event}} = create_event(user, unit, %{action: "produce"})

      assert reload(event.resource_inventoried_as).primary_accountable_id == user.id
    end

    test "updateTo (transfer) makes the receiver accountable for the receiving resource" do
      user = fake_agent!()
      receiver = fake_agent!()
      unit = maybe_fake_unit(user)
      from = resource!(user, unit)
      to = resource!(user, unit)

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "transfer",
                 provider: user.id,
                 receiver: receiver.id,
                 resource_inventoried_as: from.id,
                 to_resource_inventoried_as: to.id
               })

      assert reload(to).primary_accountable_id == receiver.id
      assert reload(from).primary_accountable_id == user.id
    end

    test "notApplicable (transferCustody) leaves the holder as it was" do
      user = fake_agent!()
      receiver = fake_agent!()
      unit = maybe_fake_unit(user)
      from = resource!(user, unit)
      to = resource!(user, unit)

      assert {:ok, _} =
               create_event(user, unit, %{
                 action: "transferCustody",
                 provider: user.id,
                 receiver: receiver.id,
                 resource_inventoried_as: from.id,
                 to_resource_inventoried_as: to.id
               })

      assert reload(to).primary_accountable_id == user.id
    end
  end

  describe "toLocation in the API" do
    @schema Bonfire.API.GraphQL.Schema

    test "an event created with toLocation reads it back" do
      user = fake_agent!()
      location_id = fake_geolocation_id()

      q = ValueFlows.Test.Faking.create_economic_event_mutation(fields: [to_location: [:id]])

      assert event =
               grumble_post_key(
                 q,
                 user_conn(user),
                 :create_economic_event,
                 %{event: economic_event_input(%{"to_location" => location_id})}
               )["economicEvent"]

      assert event["toLocation"]["id"] == location_id
    end
  end

  describe "one event, several effects" do
    test "produce into a new resource sets state, stage and location" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      spec = fake_process_specification!(user)
      process = fake_process!(user, %{based_on: spec.id})
      location_id = fake_geolocation_id()

      assert {:ok, %{economic_event: event}} =
               create_event(user, unit, %{
                 action: "produce",
                 state: "pass",
                 output_of: process.id,
                 at_location: location_id
               })

      resource = reload(event.resource_inventoried_as)
      assert resource.state_id == "pass"
      assert resource.stage_id == spec.id
      assert resource.current_location_id == location_id
    end
  end
end
