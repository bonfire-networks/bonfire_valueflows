defmodule ValueFlows.EconomicResource.GraphQLTest do
  use Bonfire.ValueFlows.DataCase, async: true

  import Bonfire.Common.Simulation

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking
  # alias Grumble.PP
  alias ValueFlows.EconomicResource.EconomicResources

  import Bonfire.Geolocate.Simulate
  # import Bonfire.Geolocate.Test.Faking

  @debug false
  @schema Bonfire.API.GraphQL.Schema

  describe "EconomicResource" do
    test "fetches a basic economic resource by ID" do
      user = fake_agent!()
      resource = fake_economic_resource!(user)

      q = economic_resource_query()
      conn = user_conn(user)

      assert fetched = grumble_post_key(q, conn, :economic_resource, %{id: resource.id})

      assert_economic_resource(fetched)
    end

    @tag :skip
    test "fetches a full nested economic resource by ID (via Absinthe.run)" do
      user = fake_agent!()

      location = fake_geolocation!(user)
      owner = fake_agent!()
      unit = maybe_fake_unit(user)

      attrs = %{
        current_location: location.id,
        conforms_to: fake_resource_specification!(user).id,
        contained_in: fake_economic_resource!(user).id,
        primary_accountable: owner.id,
        accounting_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id}),
        onhand_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id}),
        unit_of_effort: maybe_fake_unit(user).id
      }

      assert {:ok, resource} = EconomicResources.create(user, economic_resource(attrs))

      assert_economic_resource(resource)

      # IO.inspect(created: resource)

      assert queried =
               Bonfire.API.GraphQL.QueryHelper.run_query_id(
                 resource.id,
                 @schema,
                 :economic_resource,
                 4,
                 nil,
                 @debug
               )

      assert_economic_resource(queried)
    end

    test "fail if has been deleted" do
      user = fake_agent!()
      resource = fake_economic_resource!(user)

      q = economic_resource_query()
      conn = user_conn(user)

      assert {:ok, _spec} = EconomicResources.soft_delete(resource)

      assert [
               %{
                 "code" => "not_found",
                 "path" => ["economicResource"],
                 "status" => 404
               }
             ] = grumble_post_errors(q, conn, %{id: resource.id})
    end
  end

  describe "economicResource.inScopeOf" do
    test "returns the scope of the resource" do
      user = fake_agent!()
      parent = fake_agent!()
      resource = fake_economic_resource!(user, %{in_scope_of: [parent.id]})

      q = economic_resource_query(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)
      assert fetched = grumble_post_key(q, conn, :economic_resource, %{id: resource.id})
      assert hd(fetched["inScopeOf"])["__typename"] == "Person"
    end

    test "returns a group scope as a Category" do
      user = fake_agent!()
      group = Bonfire.Classify.Simulate.fake_group!(user)
      resource = fake_economic_resource!(user, %{in_scope_of: [group.id]})

      q = economic_resource_query(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)
      assert fetched = grumble_post_key(q, conn, :economic_resource, %{id: resource.id})
      assert hd(fetched["inScopeOf"])["__typename"] == "Category"
    end

    test "is empty for an unscoped resource" do
      user = fake_agent!()
      resource = fake_economic_resource!(user)

      q = economic_resource_query(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)
      assert fetched = grumble_post_key(q, conn, :economic_resource, %{id: resource.id})
      assert fetched["inScopeOf"] in [nil, []]
    end

    test "a new resource made through an event's newInventoriedResource takes the given scope" do
      user = fake_agent!()
      parent = fake_agent!()

      q =
        create_economic_event_mutation([fields: [provider: [:id]]],
          fields: [:id, in_scope_of: [:__typename]]
        )

      vars = %{
        event: economic_event_input(%{"action" => "produce"}),
        newInventoriedResource: economic_resource_input(%{"inScopeOf" => [parent.id]})
      }

      assert response =
               grumble_post_key(q, user_conn(user), :create_economic_event, vars, "test", false)

      assert [scope] = response["economicResource"]["inScopeOf"]
      assert scope["__typename"] == "Person"
    end
  end

  describe "economicResource.imageList" do
    test "a new resource made through an event's newInventoriedResource reads its imageList in creation order" do
      user = fake_agent!()
      [first, second] = urls = unique_image_urls(2)

      q =
        create_economic_event_mutation([fields: [provider: [:id]]],
          fields: [:id, :image_list]
        )

      vars = %{
        event: economic_event_input(%{"action" => "produce"}),
        newInventoriedResource: economic_resource_input(%{"imageList" => urls})
      }

      assert response =
               grumble_post_key(q, user_conn(user), :create_economic_event, vars, "test", false)

      assert [^first, ^second] = response["economicResource"]["imageList"]
    end

    test "a resource with no imageList reads an empty list" do
      user = fake_agent!()
      resource = fake_economic_resource!(user)

      q = economic_resource_query(fields: [:image_list])

      assert fetched =
               grumble_post_key(q, user_conn(user), :economic_resource, %{id: resource.id})

      assert fetched["imageList"] == []
    end

    test "an update replaces the imageList, and leaves it when not given" do
      user = fake_agent!()
      conn = user_conn(user)
      resource = fake_economic_resource!(user)
      [first, second] = unique_image_urls(2)
      [third] = unique_image_urls(1)
      q = update_economic_resource_mutation(fields: [:image_list])

      update = fn attrs ->
        grumble_post_key(
          q,
          conn,
          :update_economic_resource,
          %{resource: Map.put(attrs, "id", resource.id)}
        )["economicResource"]
      end

      assert %{"imageList" => [^first, ^second]} = update.(%{"imageList" => [first, second]})
      assert %{"imageList" => [^third]} = update.(%{"imageList" => [third]})
      assert %{"imageList" => [^third]} = update.(%{"note" => "unchanged list"})
    end
  end

  describe "economicResources connection" do
    defp fake_resources_and_deleted!(user) do
      resources = some(5, fn -> fake_economic_resource!(user) end)
      # deleted
      some(2, fn ->
        resource = fake_economic_resource!(user)
        {:ok, resource} = EconomicResources.soft_delete(resource)
        resource
      end)

      resources
    end

    test "first: 2 gives 2 edges, hasNextPage and a string endCursor" do
      user = fake_agent!()
      _resources = fake_resources_and_deleted!(user)

      assert %{"edges" => [%{"cursor" => cursor}, _], "pageInfo" => page_info} =
               fetch_connection(user_conn(user), "economicResources", %{first: 2})

      assert is_binary(cursor)
      assert %{"hasNextPage" => true, "endCursor" => end_cursor} = page_info
      assert is_binary(end_cursor)
    end

    test "after: endCursor gives the following items, without the cursor's item, and not the deleted ones" do
      user = fake_agent!()
      resources = fake_resources_and_deleted!(user)
      conn = user_conn(user)

      all_ids = connection_node_ids(fetch_connection(conn, "economicResources", %{first: 10}))
      assert Enum.sort(all_ids) == resources |> Enum.map(& &1.id) |> Enum.sort()

      page1 = fetch_connection(conn, "economicResources", %{first: 2})
      assert connection_node_ids(page1) == Enum.take(all_ids, 2)

      page2 =
        fetch_connection(conn, "economicResources", %{
          first: 2,
          after: page1["pageInfo"]["endCursor"]
        })

      assert connection_node_ids(page2) == Enum.slice(all_ids, 2, 2)
      refute List.last(connection_node_ids(page1)) in connection_node_ids(page2)
      assert page2["pageInfo"]["hasPreviousPage"] == true
    end

    test "totalCount counts the resources that are not deleted" do
      user = fake_agent!()
      resources = fake_resources_and_deleted!(user)

      assert fetch_connection(user_conn(user), "economicResources", %{first: 1})["pageInfo"][
               "totalCount"
             ] == length(resources)
    end

    test "the old economicResourcesPages field is gone" do
      conn = user_conn(fake_agent!())
      field_names = root_query_field_names(conn)

      assert "economicResources" in field_names, "control: the connection field is there"
      assert "economicResource" in field_names, "control: other fields are listed"
      refute "economicResourcesPages" in field_names
    end

    test "the Bonfire-only economicResourcesFiltered field is gone" do
      field_names = root_query_field_names(user_conn(fake_agent!()))

      assert "economicResource" in field_names, "control: other fields are listed"
      refute "economicResourcesFiltered" in field_names
    end

    test "an agent's inventoriedEconomicResources edge takes AgentResourceFilterParams" do
      user = fake_agent!()
      conn = user_conn(user)

      seeds =
        fake_economic_resource!(user, %{name: "heirloom seeds", primary_accountable: user.id})

      _soil = fake_economic_resource!(user, %{name: "potting soil", primary_accountable: user.id})

      query = """
      query test($id: ID!, $filter: AgentResourceFilterParams) {
        person(id: $id) { inventoriedEconomicResources(filter: $filter) { id } }
      }
      """

      assert %{"data" => %{"person" => %{"inventoriedEconomicResources" => resources}}} =
               gql_post_200(conn, %{
                 query: query,
                 variables: %{id: user.id, filter: %{searchString: "seeds"}}
               })

      assert Enum.map(resources, & &1["id"]) == [seeds.id]
    end
  end
end
