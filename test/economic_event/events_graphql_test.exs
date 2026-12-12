defmodule ValueFlows.EconomicEvent.EventsGraphQLTest do
  use Bonfire.ValueFlows.DataCase, async: true

  import Bonfire.Common.Simulation

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  # alias Grumble.PP
  alias ValueFlows.EconomicEvent.EconomicEvents

  import Bonfire.Geolocate.Simulate
  # import Bonfire.Geolocate.Test.Faking

  @debug false
  @schema Bonfire.API.GraphQL.Schema

  describe "EconomicEvent" do
    test "fetches an economic event by ID (via HTTP)" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      provider = fake_agent_from_user!(user)
      receiver = fake_agent!()

      action = action()

      event =
        fake_economic_event!(
          user,
          %{
            provider: provider.id,
            receiver: receiver.id,
            action: action.id,
            input_of: fake_process!(user).id,
            output_of: fake_process!(user).id,
            resource_conforms_to: fake_resource_specification!(provider).id,
            resource_inventoried_as: fake_economic_resource!(provider, %{}, unit).id,
            to_resource_inventoried_as: fake_economic_resource!(receiver, %{}, unit).id
          },
          unit
        )

      q = economic_event_query()
      conn = user_conn(user)

      assert fetched = grumble_post_key(q, conn, :economic_event, %{id: event.id})

      assert_economic_event(fetched)
    end

    @tag :skip
    test "fetches a full nested economic event by ID (via Absinthe.run)" do
      user = fake_agent!()

      location = fake_geolocation!(user)

      unit = maybe_fake_unit(user)

      provider = fake_agent_from_user!(user)
      receiver = fake_agent!()
      action = action()

      event =
        fake_economic_event!(
          user,
          %{
            in_scope_of: [fake_agent!().id],
            provider: provider.id,
            receiver: receiver.id,
            action: action.id,
            input_of: fake_process!(user).id,
            output_of: fake_process!(user).id,
            resource_conforms_to: fake_resource_specification!(user).id,
            resource_inventoried_as: fake_economic_resource!(user, %{}, unit).id,
            to_resource_inventoried_as: fake_economic_resource!(receiver, %{}, unit).id,
            at_location: location.id
          },
          unit
        )

      # IO.inspect(created: event)

      assert queried =
               Bonfire.API.GraphQL.QueryHelper.run_query_id(
                 event.id,
                 @schema,
                 :economic_event,
                 3,
                 nil,
                 @debug
               )

      assert_economic_event(queried)
    end

    test "fails if has been deleted" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      event =
        fake_economic_event!(
          user,
          %{
            input_of: fake_process!(user).id,
            output_of: fake_process!(user).id,
            resource_conforms_to: fake_resource_specification!(user).id,
            to_resource_inventoried_as: fake_economic_resource!(user, %{}, unit).id,
            resource_inventoried_as: fake_economic_resource!(user, %{}, unit).id
          },
          unit
        )

      q = economic_event_query()
      conn = user_conn(user)

      assert {:ok, _spec} = EconomicEvents.soft_delete(event)

      assert [
               %{
                 "code" => "not_found",
                 "path" => ["economicEvent"],
                 "status" => 404
               }
             ] = grumble_post_errors(q, conn, %{id: event.id})
    end
  end

  describe "economicEvent.inScopeOf" do
    test "return the scope of the intent" do
      user = fake_agent!()

      parent = fake_agent!()

      event =
        fake_economic_event!(user, %{
          in_scope_of: [parent.id]
        })

      q = economic_event_query(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)

      assert fetched = grumble_post_key(q, conn, :economic_event, %{id: event.id})

      assert hd(fetched["inScopeOf"])["__typename"] == "Person"
    end
  end

  describe "economicEvents connection" do
    test "pages through the events that are not deleted, and counts them" do
      user = fake_agent!()

      events =
        some(5, fn ->
          fake_economic_event!(user)
        end)

      # deleted
      some(2, fn ->
        event = fake_economic_event!(user)

        {:ok, event} = EconomicEvents.soft_delete(event)
        event
      end)

      assert_connection_paging(user_conn(user), "economicEvents", Enum.map(events, & &1.id))
    end

    test "the vf-graphql filter params narrow the connection, which still pages and counts" do
      user = fake_agent!()
      other = fake_agent!()
      conn = user_conn(user)
      mine = some(5, fn -> fake_economic_event!(user, %{provider: user, action: "work"}) end)
      _others = some(2, fn -> fake_economic_event!(user, %{provider: other, action: "work"}) end)
      _consumed = fake_economic_event!(user, %{provider: user, action: "cite"})

      fetch = fn vars ->
        fetch_connection(
          conn,
          "economicEvents",
          Map.put(vars, :filter, %{providerId: [user.id], action: ["work"]}),
          "id",
          {"filter", "EconomicEventFilterParams"}
        )
      end

      assert_connection_paging(conn, "economicEvents", Enum.map(mine, & &1.id), fetch: fetch)
    end

    test "an agent's economicEvents edge takes AgentEventFilterParams" do
      user = fake_agent!()
      conn = user_conn(user)
      produced = fake_economic_event!(user, %{provider: user, action: "work"})
      _consumed = fake_economic_event!(user, %{provider: user, action: "cite"})

      query = """
      query test($id: ID!, $filter: AgentEventFilterParams) {
        person(id: $id) { economicEvents(filter: $filter) { id } }
      }
      """

      assert %{"data" => %{"person" => %{"economicEvents" => events}}} =
               gql_post_200(conn, %{
                 query: query,
                 variables: %{id: user.id, filter: %{action: "work"}}
               })

      assert Enum.map(events, & &1["id"]) == [produced.id]
    end

    test "the old economicEventsPages field is gone" do
      assert_old_field_gone(user_conn(fake_agent!()), "economicEvents", "economicEventsPages")
    end

    test "lists and counts only the events the user may see" do
      user = repo().preload(fake_agent!(), character: [:peered])
      other = repo().preload(fake_agent!(), character: [:peered])
      mine = fake_economic_event!(user, %{to_boundaries: "private"})
      hidden = fake_economic_event!(other, %{to_boundaries: "private"})

      listed = fetch_connection(user_conn(user), "economicEvents", %{first: 10})
      assert mine.id in connection_node_ids(listed)
      refute hidden.id in connection_node_ids(listed)
      assert listed["pageInfo"]["totalCount"] == 1
    end
  end

  describe "createEconomicEvent" do
    test "create a new economic event" do
      user = fake_agent!()

      q = create_economic_event_mutation()
      conn = user_conn(user)

      vars = %{
        event: economic_event_input()
      }

      assert event =
               grumble_post_key(q, conn, :create_economic_event, vars)[
                 "economicEvent"
               ]

      assert_economic_event(event)
    end

    test "creates a new economic event with a scope" do
      user = fake_agent!()

      parent = fake_agent!()

      q = create_economic_event_mutation(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "inScopeOf" => [parent.id]
          })
      }

      assert event =
               grumble_post_key(q, conn, :create_economic_event, vars)[
                 "economicEvent"
               ]

      assert_economic_event(event)
      assert hd(event["inScopeOf"])["__typename"] == "Person"
    end

    test "create an economic event with an input and an output" do
      user = fake_agent!()

      process = fake_process!(user)

      q = create_economic_event_mutation(fields: [input_of: [:id], output_of: [:id]])

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "inputOf" => process.id,
            "outputOf" => process.id
          })
      }

      assert event =
               grumble_post_key(q, conn, :create_economic_event, vars)[
                 "economicEvent"
               ]

      assert_economic_event(event)
      assert event["inputOf"]["id"] == process.id
      assert event["outputOf"]["id"] == process.id
    end

    test "create an economic event with a resourceInventoriedAs" do
      user = fake_agent!()

      resource_inventoried_as = fake_economic_resource!(user)

      q = create_economic_event_mutation(fields: [resource_inventoried_as: [:id]])

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "resourceInventoriedAs" => resource_inventoried_as.id
          })
      }

      assert event =
               grumble_post_key(q, conn, :create_economic_event, vars)[
                 "economicEvent"
               ]

      assert_economic_event(event)
      assert event["resourceInventoriedAs"]["id"] == resource_inventoried_as.id
    end

    test "create an economic event with toResourceInventoriedAs" do
      user = fake_agent!()

      resource_inventoried_as = fake_economic_resource!(user)

      q = create_economic_event_mutation(fields: [to_resource_inventoried_as: [:id]])

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "toResourceInventoriedAs" => resource_inventoried_as.id
          })
      }

      assert event =
               grumble_post_key(q, conn, :create_economic_event, vars)[
                 "economicEvent"
               ]

      assert_economic_event(event)

      assert event["toResourceInventoriedAs"]["id"] ==
               resource_inventoried_as.id
    end

    test "create an economic event with resource conforms to" do
      user = fake_agent!()

      resource_conforms_to = fake_resource_specification!(user)

      q = create_economic_event_mutation(fields: [resource_conforms_to: [:id]])
      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "resourceConformsTo" => resource_conforms_to.id
          })
      }

      assert event =
               grumble_post_key(q, conn, :create_economic_event, vars)[
                 "economicEvent"
               ]

      assert_economic_event(event)
      assert event["resourceConformsTo"]["id"] == resource_conforms_to.id
    end

    test "create an economic event with measurements" do
    end

    test "an economic event has no atLocation field, and its create params have no atLocation" do
      user = fake_agent!()
      conn = user_conn(user)

      # control: `toLocation` is still there
      assert %{"data" => %{"__type" => %{"fields" => fields}}} =
               gql_post_200(conn, %{
                 query: ~s|{ __type(name: "EconomicEvent") { fields { name } } }|
               })

      names = Enum.map(fields, & &1["name"])
      assert "toLocation" in names
      refute "atLocation" in names

      for {type, control} <- [
            {"EconomicEventCreateParams", "toLocation"},
            {"EconomicEventUpdateParams", "note"}
          ] do
        assert %{"data" => %{"__type" => %{"inputFields" => input_fields}}} =
                 gql_post_200(conn, %{
                   query: ~s|{ __type(name: "#{type}") { inputFields { name } } }|
                 })

        input_names = Enum.map(input_fields, & &1["name"])
        assert control in input_names
        refute "atLocation" in input_names
      end
    end

    test "an economic event has no triggeredBy field, and its create params have no triggeredBy" do
      user = fake_agent!()
      conn = user_conn(user)

      # control: `corrects` is still there
      assert %{"data" => %{"__type" => %{"fields" => fields}}} =
               gql_post_200(conn, %{
                 query: ~s|{ __type(name: "EconomicEvent") { fields { name } } }|
               })

      names = Enum.map(fields, & &1["name"])
      assert "corrects" in names
      refute "triggeredBy" in names

      assert %{"data" => %{"__type" => %{"inputFields" => create_fields}}} =
               gql_post_200(conn, %{
                 query: ~s|{ __type(name: "EconomicEventCreateParams") { inputFields { name } } }|
               })

      refute "triggeredBy" in Enum.map(create_fields, & &1["name"])

      assert %{"data" => %{"__type" => %{"inputFields" => update_fields}}} =
               gql_post_200(conn, %{
                 query: ~s|{ __type(name: "EconomicEventUpdateParams") { inputFields { name } } }|
               })

      refute "triggeredBy" in Enum.map(update_fields, & &1["name"])

      # control: Claim keeps its own
      assert %{"data" => %{"__type" => %{"fields" => claim_fields}}} =
               gql_post_200(conn, %{
                 query: ~s|{ __type(name: "Claim") { fields { name } } }|
               })

      assert "triggeredBy" in Enum.map(claim_fields, & &1["name"])
    end

    test "create an economic event that corrects another economic event" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      wrong = fake_economic_event!(user, %{}, unit)
      q = create_economic_event_mutation(fields: [corrects: [:id]])
      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "corrects" => wrong.id
          })
      }

      assert event =
               grumble_post_key(q, conn, :create_economic_event, vars)[
                 "economicEvent"
               ]

      assert_economic_event(event)
      assert event["corrects"]["id"] == wrong.id
    end

    test "an economic event has a created date, from its id" do
      user = fake_agent!()

      q = create_economic_event_mutation(fields: [:created])
      conn = user_conn(user)

      vars = %{event: economic_event_input()}

      assert event =
               grumble_post_key(q, conn, :create_economic_event, vars)[
                 "economicEvent"
               ]

      assert {:ok, created, _} = DateTime.from_iso8601(event["created"])
      assert DateTime.diff(DateTime.utc_now(), created) in -60..60
    end

    test "create an economic event with tags" do
      user = fake_agent!()

      tags = some_fake_categories(user)

      q = create_economic_event_mutation(fields: [tags: [:__typename]])
      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "tags" => tags
          })
      }

      assert event =
               grumble_post_key(q, conn, :create_economic_event, vars)[
                 "economicEvent"
               ]

      assert_economic_event(event)
      assert hd(event["tags"])["__typename"] == "Category"
    end
  end

  describe "updateEconomicEvent" do
    test "update an existing economic event" do
    end

    test "fails if it has previously been deleted" do
    end
  end

  describe "deleteEconomicEvent" do
    test "deletes an existing economic event" do
    end

    test "fails to delete an economic resource if the user does not have rights to delete it" do
    end
  end
end
