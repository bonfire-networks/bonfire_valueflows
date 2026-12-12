defmodule Valueflows.Agent.Person.GraphQLTest do
  use Bonfire.ValueFlows.DataCase, async: true

  import Bonfire.Common.Simulation, only: [some: 2]

  # import Bonfire.API.GraphQL.Test.GraphQLAssertions

  import Bonfire.Geolocate.Test.Faking

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  @debug false
  @schema Bonfire.API.GraphQL.Schema

  describe "person" do
    test "fetches an existing person by id (via HTTP)" do
      user = fake_agent!()

      q = person_query()
      conn = user_conn(user)

      assert_agent(grumble_post_key(q, conn, :person, %{id: user.id}, "test", @debug))
    end

    @tag :skip
    test "fetches an existing person by id (via Absinthe.run)" do
      user = fake_agent!()
      user2 = fake_agent!()

      # attach some data to the person...

      unit = maybe_fake_unit(user)

      _intent = fake_intent!(user, %{provider: user.id})

      rspec = fake_resource_specification!(user)

      from_resource =
        fake_economic_resource!(
          user2,
          %{name: "Previous Resource", conforms_to: rspec.id},
          unit
        )

      resource =
        fake_economic_resource!(
          user,
          %{
            primary_accountable: user.id,
            name: "Resulting Resource",
            conforms_to: rspec.id
          },
          unit
        )

      pspec = fake_process_specification!(user)
      _process = fake_process!(user, %{based_on: pspec.id})

      _event =
        fake_economic_event!(
          user,
          %{
            provider: user2.id,
            receiver: user.id,
            action: "transfer",
            input_of: fake_process!(user).id,
            output_of: fake_process!(user2).id,
            resource_conforms_to: fake_resource_specification!(user).id,
            resource_inventoried_as: from_resource.id,
            to_resource_inventoried_as: resource.id
          },
          unit
        )

      # IO.inspect(intent: intent)
      # IO.inspect(resource: resource)
      # IO.inspect(event: event)

      assert queried =
               Bonfire.API.GraphQL.QueryHelper.run_query_id(
                 user.id,
                 @schema,
                 :person,
                 3,
                 nil,
                 @debug
               )

      assert_agent(queried)
      # assert_optional(assert_url(queried["image"]))
      assert_intent(List.first(queried["intents"]))
      assert_process(List.first(queried["processes"]))
      assert_economic_event(List.first(queried["economicEvents"]))

      assert_economic_resource(List.first(queried["inventoriedEconomicResources"]))

      assert_geolocation(queried["primaryLocation"])
    end
  end

  describe "agent" do
    test "a user is a Person and a user with a shared user is an Organization" do
      user = fake_agent!()

      org =
        Bonfire.Me.Fake.fake_user!(Bonfire.Me.Fake.fake_account!(), %{},
          shared_user_label: "Some org",
          current_user: user
        )

      query = "query($id: ID!) { agent(id: $id) { __typename name } }"

      assert {:ok, %{data: %{"agent" => %{"__typename" => "Person"}}}} =
               Absinthe.run(query, @schema,
                 variables: %{"id" => user.id},
                 context: %{current_user: user}
               )

      assert {:ok, %{data: %{"agent" => %{"__typename" => "Organization"}}}} =
               Absinthe.run(query, @schema,
                 variables: %{"id" => org.id},
                 context: %{current_user: user}
               )
    end
  end

  describe "people and organizations connections" do
    defp fake_org!(user) do
      Bonfire.Me.Fake.fake_user!(Bonfire.Me.Fake.fake_account!(), %{},
        shared_user_label: "Some org",
        current_user: user
      )
    end

    test "people fetches all of them, with their canonicalUrl" do
      user = fake_agent!()
      others = some(3, fn -> fake_agent!() end)
      _org = fake_org!(user)

      connection =
        fetch_connection(
          user_conn(user),
          "people",
          %{first: 20},
          "__typename id name canonicalUrl"
        )

      assert Enum.sort(connection_node_ids(connection)) ==
               Enum.sort(Enum.map([user | others], & &1.id))

      assert Enum.all?(connection["edges"], &(&1["node"]["__typename"] == "Person"))

      assert Enum.all?(connection["edges"], &is_binary(&1["node"]["canonicalUrl"])),
             "the canonicalUrl of each listed person is resolved"
    end

    test "people pages with first, after and totalCount" do
      user = fake_agent!()
      others = some(4, fn -> fake_agent!() end)
      conn = user_conn(user)

      assert_connection_paging(conn, "people", Enum.map([user | others], & &1.id))
    end

    test "people leaves out the organizations, and organizations lists only them" do
      user = fake_agent!()
      org = fake_org!(user)
      conn = user_conn(user)

      people_ids = connection_node_ids(fetch_connection(conn, "people", %{first: 20}))
      org_ids = connection_node_ids(fetch_connection(conn, "organizations", %{first: 20}))

      assert user.id in people_ids, "control: the person is listed"
      assert org.id in org_ids, "control: the organization is listed"
      refute org.id in people_ids
      refute user.id in org_ids
      assert Enum.all?(org_ids, &(&1 == org.id))
    end

    test "organizations pages with first, after and totalCount" do
      user = fake_agent!()
      orgs = some(4, fn -> fake_org!(user) end)

      assert_connection_paging(user_conn(user), "organizations", Enum.map(orgs, & &1.id))
    end

    test "agents lists both people and organizations, each resolving its own type, with a canonicalUrl" do
      user = fake_agent!()
      org = fake_org!(user)

      connection =
        fetch_connection(
          user_conn(user),
          "agents",
          %{first: 20},
          "__typename id canonicalUrl"
        )

      types = Map.new(connection["edges"], &{&1["node"]["id"], &1["node"]["__typename"]})
      assert types[user.id] == "Person"
      assert types[org.id] == "Organization"

      assert Enum.all?(connection["edges"], &is_binary(&1["node"]["canonicalUrl"])),
             "the canonicalUrl of each listed agent is resolved"
    end

    test "agents pages with first, after and totalCount" do
      user = fake_agent!()
      people = some(3, fn -> fake_agent!() end)
      orgs = some(2, fn -> fake_org!(user) end)

      assert_connection_paging(
        user_conn(user),
        "agents",
        Enum.map([user | people] ++ orgs, & &1.id)
      )
    end

    test "the old agents list is gone: the field is a connection" do
      conn = user_conn(fake_agent!())

      assert %{"data" => %{"agents" => %{"edges" => _, "pageInfo" => _}}} =
               Bonfire.ValueFlows.Test.ConnHelpers.gql_post_200(conn, %{
                 query: "{ agents(first: 1) { edges { node { id } } pageInfo { hasNextPage } } }"
               })
    end

    test "the old peoplePages and organizationsPages fields are gone" do
      conn = user_conn(fake_agent!())
      assert_old_field_gone(conn, "people", "peoplePages")
      assert_old_field_gone(conn, "organizations", "organizationsPages")
    end
  end
end
