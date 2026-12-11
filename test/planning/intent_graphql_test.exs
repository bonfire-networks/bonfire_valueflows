defmodule ValueFlows.Planning.Intent.GraphQLTest do
  use Bonfire.ValueFlows.DataCase, async: true

  import Bonfire.Common.Simulation

  import Bonfire.Geolocate.Simulate
  import Bonfire.Geolocate.Test.Faking

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking
  alias ValueFlows.Planning.Intent.Intents

  @debug false
  @schema Bonfire.API.GraphQL.Schema

  describe "intent" do
    test "fetches an existing intent by ID (via Graphql/HTTP)" do
      user = fake_agent!()
      intent = fake_intent!(user)

      q = intent_query()
      conn = user_conn(user)
      assert_intent(grumble_post_key(q, conn, :intent, %{id: intent.id}))
    end

    @tag :skip
    test "fetches a full nested intent by ID (via Absinthe.run)" do
      user = fake_agent!()

      location = fake_geolocation!(user)

      unit = maybe_fake_unit(user)

      parent = fake_agent!()

      intent =
        fake_intent!(user, %{
          provider: user.id,
          at_location: location,
          resource_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id}),
          effort_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id}),
          available_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id}),
          in_scope_of: [parent.id]
        })

      # IO.inspect(intent: intent)

      proposal = fake_proposal!(user)

      fake_publishes!(user, proposal, intent)

      assert intent_queried =
               Bonfire.API.GraphQL.QueryHelper.run_query_id(
                 intent.id,
                 @schema,
                 :intent,
                 3,
                 nil,
                 @debug
               )

      assert_intent(intent_queried)
      assert_proposal(hd(intent_queried["publishedIn"]))
      assert_geolocation(intent_queried["atLocation"])
      assert_agent(intent_queried["provider"])

      Bonfire.Quantify.Test.Faking.assert_measure(intent_queried["resourceQuantity"])

      Bonfire.Quantify.Test.Faking.assert_measure(intent_queried["availableQuantity"])

      Bonfire.Quantify.Test.Faking.assert_measure(intent_queried["effortQuantity"])

      assert hd(intent_queried["inScopeOf"])["__typename"] == "Person"
    end

    test "fails for deleted intent" do
      user = fake_agent!()
      intent = fake_intent!(user)
      assert {:ok, intent} = Intents.soft_delete(intent)

      q = intent_query()
      conn = user_conn(user)

      assert [%{"status" => 404}] = grumble_post_errors(q, conn, %{id: intent.id})
    end
  end

  describe "intent.publishedIn" do
    test "lists the proposals an intent is published in, as a published or a reciprocal intent" do
      user = fake_agent!()
      intent = fake_intent!(user)

      published = some(4, fn -> fake_proposal!(user) end)
      reciprocal = fake_proposal!(user)
      Enum.each(published, &fake_publishes!(user, &1, intent))
      fake_publishes!(user, reciprocal, intent, true)

      q = intent_query(fields: [publishedIn: [:id]])
      conn = user_conn(user)
      assert intent = grumble_post_key(q, conn, :intent, %{id: intent.id})
      assert Enum.count(intent["publishedIn"]) == 5
    end
  end

  describe "intent.publishedIn.publishes" do
    test "lists the intents of a proposal the intent is published in" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      intent = fake_intent!(user)
      fake_publishes!(user, proposal, intent)

      q =
        intent_query(
          fields: [
            published_in: [:id, publishes: intent_fields()]
          ]
        )

      conn = user_conn(user)
      assert fetched = grumble_post_key(q, conn, :intent, %{id: intent.id})
      assert_intent(intent, hd(hd(fetched["publishedIn"])["publishes"]))
    end
  end

  describe "intent.inScopeOf" do
    test "returns the scope of the intent" do
      user = fake_agent!()
      parent = fake_agent!()
      intent = fake_intent!(user, %{in_scope_of: [parent.id]})

      q = intent_query(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)
      assert intent = grumble_post_key(q, conn, :intent, %{id: intent.id})
      assert hd(intent["inScopeOf"])["__typename"] == "Person"
    end

    test "returns a group scope as a Category" do
      user = fake_agent!()
      group = Bonfire.Classify.Simulate.fake_group!(user)
      %{id: intent_id} = fake_intent!(user, %{in_scope_of: [group.id]})

      q = intent_query(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)
      assert intent = grumble_post_key(q, conn, :intent, %{id: intent_id})
      assert hd(intent["inScopeOf"])["__typename"] == "Category"

      # a guest, who can read the intent but not see the group, gets no group scope
      assert {:ok, %{data: %{"intent" => %{"inScopeOf" => guest_scope}}}} =
               Absinthe.run(
                 "query($id: ID!) { intent(id: $id) { inScopeOf { __typename } } }",
                 @schema,
                 variables: %{"id" => intent_id},
                 context: %{}
               )

      assert guest_scope in [nil, []]
    end

    test "returns an organisation scope as an Organization" do
      user = fake_agent!()

      org =
        Bonfire.Me.Fake.fake_user!(Bonfire.Me.Fake.fake_account!(), %{},
          shared_user_label: "Some org",
          current_user: user
        )

      intent = fake_intent!(user, %{in_scope_of: [org.id]})

      q = intent_query(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)
      assert intent = grumble_post_key(q, conn, :intent, %{id: intent.id})
      assert hd(intent["inScopeOf"])["__typename"] == "Organization"
    end
  end

  describe "spatial thing inScopeOf" do
    test "returns the group the signed-in viewer can see as its scope" do
      user = fake_agent!()
      group = Bonfire.Classify.Simulate.fake_group!(user)
      geo = fake_geolocation!(user, group)

      q = Bonfire.Geolocate.Test.Faking.geolocation_query(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)
      assert resp = grumble_post_key(q, conn, :spatial_thing, %{id: geo.id})
      assert resp["inScopeOf"]["__typename"] == "Category"
    end
  end

  describe "intents connection" do
    @filter_arg {"filter", "IntentFilterParams"}
    @order_arg {"orderBy", "IntentsOrder"}

    defp fetch_filtered_intents(conn, filter),
      do: fn vars ->
        fetch_connection(conn, "intents", Map.put(vars, :filter, filter), "id", @filter_arg)
      end

    defp fetch_ordered_names(conn, order, vars \\ %{first: 20}) do
      "intents"
      |> then(&fetch_connection(conn, &1, Map.put(vars, :orderBy, order), "id name", @order_arg))
      |> Map.fetch!("edges")
      |> Enum.map(& &1["node"]["name"])
    end

    test "pages through the intents that are not deleted, and counts them" do
      user = fake_agent!()
      intents = some(5, fn -> fake_intent!(user) end)
      # deleted
      some(2, fn ->
        intent = fake_intent!(user)
        {:ok, intent} = Intents.soft_delete(intent)
        intent
      end)

      assert_connection_paging(user_conn(user), "intents", Enum.map(intents, & &1.id))
    end

    test "a page of intents asking imageList reads each one's images in order, in as many queries as one intent takes" do
      user = fake_agent!()
      conn = user_conn(user)

      by_id =
        Map.new(1..3, fn n ->
          urls = unique_image_urls(n)
          {fake_intent!(user, %{image_list: urls}).id, urls}
        end)

      {nodes, many} =
        Bonfire.Common.Testing.count_queries(fn ->
          fetch_connection(conn, "intents", %{first: 20}, "id imageList") |> Map.fetch!("edges")
        end)

      assert Map.new(nodes, &{&1["node"]["id"], &1["node"]["imageList"]}) == by_id

      {_, one} =
        Bonfire.Common.Testing.count_queries(fn ->
          fetch_connection(conn, "intents", %{first: 1}, "id imageList")
        end)

      assert many == one, "3 intents took #{many} queries, 1 intent took #{one}"
    end

    test "a filter narrows the connection, which still pages and counts" do
      user = fake_agent!()
      other = fake_agent!()
      mine = some(5, fn -> fake_intent!(user, %{provider: user, receiver: nil}) end)
      _others = some(3, fn -> fake_intent!(other, %{provider: other, receiver: nil}) end)

      conn = user_conn(user)

      assert length(connection_node_ids(fetch_connection(conn, "intents", %{first: 20}))) == 8,
             "control: without the filter all 8 are listed"

      assert_connection_paging(conn, "intents", Enum.map(mine, & &1.id),
        fetch: fetch_filtered_intents(conn, %{providerId: [user.id]})
      )
    end

    test "the vf-graphql filter params narrow the connection" do
      user = fake_agent!()
      conn = user_conn(user)
      open = fake_intent!(user, %{name: "wanted tomatoes", finished: false, action: "work"})
      _done = fake_intent!(user, %{name: "wanted onions", finished: true, action: "work"})
      _other = fake_intent!(user, %{name: "something else", finished: false, action: "use"})

      ids = fn filter ->
        connection_node_ids(fetch_filtered_intents(conn, filter).(%{first: 20}))
      end

      assert ids.(%{searchString: "tomatoes"}) == [open.id]
      assert ids.(%{finished: false, action: ["work"]}) == [open.id]
      assert length(ids.(%{action: ["work"]})) == 2
      assert ids.(%{receiverId: [fake_agent!().id]}) == []
    end

    test "orderBy sorts by name ascending or descending, and the cursors follow that order" do
      user = fake_agent!()
      conn = user_conn(user)
      Enum.each(["b intent", "a intent", "c intent"], &fake_intent!(user, %{name: &1}))

      assert fetch_ordered_names(conn, %{name: "asc"}) == ["a intent", "b intent", "c intent"]
      assert fetch_ordered_names(conn, %{name: "desc"}) == ["c intent", "b intent", "a intent"]

      first =
        fetch_connection(
          conn,
          "intents",
          %{first: 1, orderBy: %{name: "asc"}},
          "name",
          @order_arg
        )

      cursor = first["pageInfo"]["endCursor"]

      assert fetch_ordered_names(conn, %{name: "asc"}, %{first: 1, after: cursor}) == ["b intent"]
    end

    test "an agent's intents edge takes AgentIntentFilterParams" do
      user = fake_agent!()
      conn = user_conn(user)
      open = fake_intent!(user, %{provider: user, name: "needs seeds", finished: false})
      _done = fake_intent!(user, %{provider: user, name: "needs soil", finished: true})

      query = """
      query test($id: ID!, $filter: AgentIntentFilterParams) {
        person(id: $id) { intents(filter: $filter) { id } }
      }
      """

      assert %{"data" => %{"person" => %{"intents" => intents}}} =
               gql_post_200(conn, %{
                 query: query,
                 variables: %{id: user.id, filter: %{finished: false, searchString: "seeds"}}
               })

      assert Enum.map(intents, & &1["id"]) == [open.id]
    end

    test "the old intentsPages field is gone" do
      assert_old_field_gone(user_conn(fake_agent!()), "intents", "intentsPages")
    end
  end

  # the `offers` and `requests` connections return proposals now, and are tested in `proposal/proposal_purpose_test.exs`

  describe "create_intent" do
    test "creates a new intent given valid attributes" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      q =
        create_intent_mutation(
          fields: [
            available_quantity: [:has_numerical_value, has_unit: [:id, :label]]
          ]
        )

      conn = user_conn(user)

      vars = %{
        intent:
          intent_input(%{
            "availableQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{"hasNumericalValue" => "12.5"})
          })
      }

      assert intent = grumble_post_key(q, conn, :create_intent, vars)["intent"]
      assert_intent(intent)

      assert intent["availableQuantity"]["hasNumericalValue"] == "12.5"
    end

    test "creates a new intent with a minimum quantity" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      q =
        create_intent_mutation(
          fields: [
            minimum_quantity: [:has_numerical_value, has_unit: [:id, :label]]
          ]
        )

      conn = user_conn(user)

      vars = %{
        intent:
          intent_input(%{
            "minimumQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{"hasNumericalValue" => "3.5"})
          })
      }

      assert intent = grumble_post_key(q, conn, :create_intent, vars)["intent"]
      assert_intent(intent)

      assert intent["minimumQuantity"]["hasNumericalValue"] == "3.5"
      assert intent["minimumQuantity"]["hasUnit"]["id"] == unit.id

      assert fetched =
               grumble_post_key(
                 intent_query(
                   fields: [minimum_quantity: [:has_numerical_value, has_unit: [:id]]]
                 ),
                 conn,
                 :intent,
                 %{id: intent["id"]}
               )

      assert fetched["minimumQuantity"]["hasNumericalValue"] == "3.5"
    end

    test "creates a new offer given valid attributes" do
      user = fake_agent!()
      q = create_offer_mutation(fields: [provider: [:id]])
      conn = user_conn(user)
      vars = %{intent: intent_input()}
      assert intent = grumble_post_key(q, conn, :create_offer, vars)["intent"]
      assert_intent(intent)
      assert intent["provider"]["id"] == user.id
    end

    test "create a new need given valid attributes" do
      user = fake_agent!()
      q = create_need_mutation(fields: [receiver: [:id]])
      conn = user_conn(user)
      vars = %{intent: intent_input()}
      assert intent = grumble_post_key(q, conn, :create_need, vars)["intent"]
      assert_intent(intent)
      assert intent["receiver"]["id"] == user.id
    end

    test "creates a new intent given a scope" do
      user = fake_agent!()
      another_user = fake_agent!()

      q = create_intent_mutation(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)
      vars = %{intent: intent_input(%{"inScopeOf" => [another_user.id]})}
      assert intent = grumble_post_key(q, conn, :create_intent, vars)["intent"]
      assert_intent(intent)
      assert [context] = intent["inScopeOf"]
      assert context["__typename"] == "Person"
    end

    test "creates a new intent with a location" do
      user = fake_agent!()
      geo = fake_geolocation!(user)

      q = create_intent_mutation(fields: [at_location: [:id]])
      conn = user_conn(user)
      vars = %{intent: intent_input(%{"atLocation" => geo.id})}
      assert intent = grumble_post_key(q, conn, :create_intent, vars)["intent"]
      assert_intent(intent)
      assert intent["atLocation"]["id"] == geo.id
    end

    test "creates a new intent with an action" do
      user = fake_agent!()
      action = action()

      q = create_intent_mutation(fields: [action: [:id]])
      conn = user_conn(user)
      vars = %{intent: intent_input(%{"action" => action.id})}
      assert intent = grumble_post_key(q, conn, :create_intent, vars)["intent"]
      assert_intent(intent)
      assert intent["action"]["id"] == action.id
    end

    test "creates a new intent with a provider" do
      user = fake_agent!()
      provider = fake_agent!()

      q = create_intent_mutation(fields: [provider: [:id]])
      conn = user_conn(user)
      vars = %{intent: intent_input(%{"provider" => provider.id})}
      assert intent = grumble_post_key(q, conn, :create_intent, vars)["intent"]
      assert_intent(intent)
      assert intent["provider"]["id"] == provider.id
    end

    test "creates a new intent with a receiver" do
      user = fake_agent!()
      receiver = fake_agent!()

      q = create_intent_mutation(fields: [receiver: [:id]])
      conn = user_conn(user)
      vars = %{intent: intent_input(%{"receiver" => receiver.id})}
      assert intent = grumble_post_key(q, conn, :create_intent, vars)["intent"]
      assert_intent(intent)
      assert intent["receiver"]["id"] == receiver.id
    end

    test "creates a new intent with a provider and a receiver" do
      user = fake_agent!()
      provider = fake_agent!()
      receiver = fake_agent!()

      q = create_intent_mutation(fields: [receiver: [:id], provider: [:id]])
      conn = user_conn(user)

      vars = %{
        intent: intent_input(%{"receiver" => receiver.id, "provider" => provider.id})
      }

      assert intent = grumble_post_key(q, conn, :create_intent, vars)["intent"]
      assert_intent(intent)
      assert intent["receiver"]["id"] == receiver.id
      assert intent["provider"]["id"] == provider.id
    end

    test "creates a new intent with a url image" do
      user = fake_agent!()

      q = create_intent_mutation(fields: [:image])
      conn = user_conn(user)

      vars = %{
        intent: intent_input(%{"image" => "https://via.placeholder.com/150.png"})
      }

      assert intent = grumble_post_key(q, conn, :create_intent, vars)["intent"]
      assert_intent(intent)
      assert intent["image"] |> String.split_at(-4) |> elem(1) == ".png"
    end

    test "creates a new intent with an imageList, read back in creation order" do
      user = fake_agent!()
      [first, second] = urls = unique_image_urls(2)

      q = create_intent_mutation(fields: [:image_list])
      vars = %{intent: intent_input(%{"imageList" => urls})}

      assert intent = grumble_post_key(q, user_conn(user), :create_intent, vars)["intent"]
      assert [^first, ^second] = intent["imageList"]
    end

    test "an intent with no imageList reads an empty list" do
      user = fake_agent!()
      intent = fake_intent!(user)

      q = intent_query(fields: [:image_list])

      assert fetched = grumble_post_key(q, user_conn(user), :intent, %{id: intent.id})
      assert fetched["imageList"] == []
    end

    test "a classification URL that is a local object is tagged as that object" do
      user = fake_agent!()
      other = fake_agent!()
      category = Bonfire.Classify.Simulate.fake_category!(user)

      urls = [
        Bonfire.Common.URIs.canonical_url(other, preload_if_needed: true),
        Bonfire.Common.URIs.canonical_url(category, preload_if_needed: true)
      ]

      q = create_intent_mutation(fields: [:resource_classified_as])

      vars = %{intent: intent_input(%{"resourceClassifiedAs" => urls})}

      assert intent = grumble_post_key(q, user_conn(user), :create_intent, vars)["intent"]
      assert intent["resourceClassifiedAs"] == urls

      # they are tagged as the objects, so no link Media was made for them
      for url <- urls, do: assert({:error, :not_found} = Bonfire.Files.Media.get_by_path(url))
    end

    test "create an intent with categories/tags" do
      user = fake_agent!()

      tags = some_fake_categories(user)

      q = create_intent_mutation(fields: [tags: [:__typename]])
      conn = user_conn(user)

      vars = %{
        intent:
          intent_input(%{
            "tags" => tags
          })
      }

      assert intent = grumble_post_key(q, conn, :create_intent, vars)["intent"]

      assert_intent(intent)
      assert hd(intent["tags"])["__typename"] == "Category"
    end

    test "fail if given an invalid action" do
      user = fake_agent!()
      _action = action()

      q = create_intent_mutation(fields: [action: [:id]])
      conn = user_conn(user)
      vars = %{intent: intent_input(%{"action" => "reading"})}
      assert [%{"field" => "action_id"}] = grumble_post_errors(q, conn, vars)
    end
  end

  describe "update_intent classification" do
    # an intent classified by the URLs of two objects of this instance, and a third object's URL
    defp classified_intent(user) do
      urls =
        for object <- [
              fake_agent!(),
              Bonfire.Classify.Simulate.fake_category!(user),
              fake_agent!()
            ],
            do: Bonfire.Common.URIs.canonical_url(object, preload_if_needed: true)

      [first, second, third] = urls

      create = create_intent_mutation(fields: [:resource_classified_as])
      vars = %{intent: intent_input(%{"resourceClassifiedAs" => [first, second]})}
      assert intent = grumble_post_key(create, user_conn(user), :create_intent, vars)["intent"]

      {intent["id"], first, second, third}
    end

    defp update_classified_as(user, id, attrs) do
      q = update_intent_mutation(fields: [:resource_classified_as])
      vars = %{intent: intent_input(Map.put(attrs, "id", id))}
      assert grumble_post_key(q, user_conn(user), :update_intent, vars)["intent"]
    end

    defp read_classified_as(user, id) do
      q = intent_query(fields: [:resource_classified_as])
      grumble_post_key(q, user_conn(user), :intent, %{id: id})["resourceClassifiedAs"]
    end

    test "an update with a new resourceClassifiedAs list replaces the old one" do
      user = fake_agent!()
      {id, first, second, third} = classified_intent(user)
      assert Enum.sort(read_classified_as(user, id)) == Enum.sort([first, second])

      update_classified_as(user, id, %{"resourceClassifiedAs" => [third]})

      assert read_classified_as(user, id) == [third]
    end

    test "an update that omits resourceClassifiedAs keeps the classification" do
      user = fake_agent!()
      {id, first, second, _third} = classified_intent(user)

      update_classified_as(user, id, %{})

      assert Enum.sort(read_classified_as(user, id)) == Enum.sort([first, second])
    end

    test "an update with an empty resourceClassifiedAs clears the classification" do
      user = fake_agent!()
      {id, _first, _second, _third} = classified_intent(user)

      update_classified_as(user, id, %{"resourceClassifiedAs" => []})

      assert read_classified_as(user, id) == []
    end
  end

  describe "update_intent" do
    test "updates an existing intent" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      intent = fake_intent!(user)

      q = update_intent_mutation()
      conn = user_conn(user)

      vars = %{
        intent:
          intent_input(%{
            "id" => intent.id,
            "availableQuantity" => Bonfire.Quantify.Simulate.measure_input(unit)
          })
      }

      assert resp = grumble_post_key(q, conn, :update_intent, vars)["intent"]
      assert_intent(resp)

      assert {:ok, updated} = Intents.one(id: intent.id)
      assert updated != intent
      assert_intent(updated, resp)
      assert updated.available_quantity_id != intent.available_quantity_id
    end

    test "updates the minimum quantity of an intent" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      intent = fake_intent!(user)

      q =
        update_intent_mutation(
          fields: [minimum_quantity: [:has_numerical_value, has_unit: [:id]]]
        )

      conn = user_conn(user)

      vars = %{
        intent:
          intent_input(%{
            "id" => intent.id,
            "minimumQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{"hasNumericalValue" => "7.5"})
          })
      }

      assert resp = grumble_post_key(q, conn, :update_intent, vars)["intent"]
      assert resp["minimumQuantity"]["hasNumericalValue"] == "7.5"

      assert {:ok, updated} = Intents.one(id: intent.id)
      assert updated.minimum_quantity_id
    end

    test "updates an existing intent with a scope" do
      user = fake_agent!()
      another_user = fake_agent!()
      intent = fake_intent!(user)

      q = update_intent_mutation(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)

      vars = %{
        intent:
          intent_input(%{
            "id" => intent.id,
            "inScopeOf" => [another_user.id]
          })
      }

      assert resp = grumble_post_key(q, conn, :update_intent, vars)["intent"]
      assert [context] = resp["inScopeOf"]
      assert context["__typename"] == "Person"
    end

    test "updates an existing intent with a location" do
      user = fake_agent!()
      geo = fake_geolocation!(user)
      intent = fake_intent!(user)

      q = update_intent_mutation(fields: [atLocation: [:id]])
      conn = user_conn(user)

      vars = %{
        intent:
          intent_input(%{
            "id" => intent.id,
            "atLocation" => geo.id
          })
      }

      assert resp = grumble_post_key(q, conn, :update_intent, vars)["intent"]
      assert resp["atLocation"]["id"] == geo.id
    end

    test "updates an existing intent with a url image" do
      user = fake_agent!()
      intent = fake_intent!(user)
      q = update_intent_mutation(fields: [:image])
      conn = user_conn(user)

      vars = %{
        intent:
          intent_input(%{
            "id" => intent.id,
            "image" => "https://via.placeholder.com/250.png"
          })
      }

      assert resp = grumble_post_key(q, conn, :update_intent, vars)["intent"]
      assert resp["image"] |> String.split_at(-4) |> elem(1) == ".png"
    end

    test "an update replaces the imageList, and leaves it when not given" do
      user = fake_agent!()
      intent = fake_intent!(user)
      [first, second] = unique_image_urls(2)
      [third] = unique_image_urls(1)
      q = update_intent_mutation(fields: [:image_list])
      conn = user_conn(user)

      update = fn attrs ->
        grumble_post_key(
          q,
          conn,
          :update_intent,
          %{intent: intent_input(Map.put(attrs, "id", intent.id))}
        )["intent"]
      end

      assert %{"imageList" => [^first, ^second]} = update.(%{"imageList" => [first, second]})
      assert %{"imageList" => [^third]} = update.(%{"imageList" => [third]})
      assert %{"imageList" => [^third]} = update.(%{})
    end

    test "updates an existing intent with an action" do
      user = fake_agent!()
      intent = fake_intent!(user)

      q = update_intent_mutation(fields: [action: [:id]])
      conn = user_conn(user)

      action = action()

      vars = %{
        intent:
          intent_input(%{
            "id" => intent.id,
            "action" => action.id
          })
      }

      assert resp = grumble_post_key(q, conn, :update_intent, vars)["intent"]
      assert resp["action"]["id"] == action.id
    end

    @tag :skip
    test "fail if given an invalid action" do
      user = fake_agent!()
      intent = fake_intent!(user)
      _action = action()

      q = update_intent_mutation(fields: [action: [:id]])
      conn = user_conn(user)

      vars = %{
        intent:
          intent_input(%{
            "action" => "reading",
            "id" => intent.id
          })
      }

      assert [%{"status" => 404}] = grumble_post_errors(q, conn, vars)
    end
  end

  describe "delete_intent" do
    test "deletes an item that is not deleted" do
      user = fake_agent!()
      intent = fake_intent!(user)

      q = delete_intent_mutation()
      conn = user_conn(user)
      assert grumble_post_key(q, conn, :delete_intent, %{id: intent.id})
    end
  end
end
