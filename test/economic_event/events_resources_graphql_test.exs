defmodule ValueFlows.EconomicEvent.EventsResourcesGraphQLTest do
  use Bonfire.ValueFlows.DataCase, async: true

  import Bonfire.Common.Simulation

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  # alias Grumble.PP
  # alias ValueFlows.EconomicEvent.EconomicEvents

  # import Bonfire.Geolocate.Simulate
  # import Bonfire.Geolocate.Test.Faking

  @debug false
  # @schema Bonfire.API.GraphQL.Schema

  describe "EconomicEventsResourcesMutations" do
    test "produce a new economic resource via an economic event, with specific user input about the resource" do
      user = fake_agent!()

      q =
        create_economic_event_mutation([fields: [provider: [:id]]],
          fields: [:id]
        )

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "produce"
          }),
        newInventoriedResource: economic_resource_input()
      }

      assert response =
               grumble_post_key(
                 q,
                 conn,
                 :create_economic_event,
                 vars,
                 "test",
                 false
               )

      assert event = response["economicEvent"]
      assert resource = response["economicResource"]
      assert_economic_event(event)
      assert_economic_resource(resource)
    end

    test "produce a new economic resource via an economic event, without specific user input about the resource" do
      user = fake_agent!()

      q =
        create_economic_event_mutation_without_new_inventoried_resource(
          [fields: [provider: [:id]]],
          fields: [:id]
        )

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "produce",
            "note" => "testing new resource"
          })
      }

      assert response =
               grumble_post_key(
                 q,
                 conn,
                 :create_economic_event,
                 vars,
                 "test",
                 false
               )

      assert event = response["economicEvent"]
      assert resource = response["economicResource"]
      assert_economic_event(event)
      assert_economic_resource(resource)
      # IO.inspect(resource: resource)
      assert resource["name"] =~ "testing new resource"
    end

    test "produce a new economic resource via an economic event, with a resource specification, but without specific user input about the resource" do
      user = fake_agent!()

      resource_conforms_to =
        fake_resource_specification!(user, %{name: "resource specified"})

      q =
        create_economic_event_mutation_without_new_inventoried_resource(
          [fields: [resource_conforms_to: [:id], provider: [:id]]],
          fields: [:id, conforms_to: [:id]]
        )

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "produce",
            "note" => "testing new resource",
            "resourceConformsTo" => resource_conforms_to.id
          })
      }

      assert response =
               grumble_post_key(
                 q,
                 conn,
                 :create_economic_event,
                 vars,
                 "test",
                 false
               )

      assert event = response["economicEvent"]
      assert resource = response["economicResource"]
      assert_economic_event(event)
      assert_economic_resource(resource)
      # IO.inspect(resource: resource)
      assert resource["name"] =~ "resource specified"
      assert event["resourceConformsTo"]["id"] == resource_conforms_to.id
      assert resource["conformsTo"]["id"] == resource_conforms_to.id
    end

    # an event sets the new resource's location (`atLocation`, `toLocation`) and its specification (`resourceConformsTo`) itself
    for field <- ["currentLocation", "conformsTo"] do
      test "newInventoriedResource refuses #{field}, which is not an input field" do
        user = fake_agent!()
        conn = user_conn(user)

        query = """
        mutation ($event: EconomicEventCreateParams!, $resource: EconomicResourceCreateParams) {
          createEconomicEvent(event: $event, newInventoriedResource: $resource) {
            economicResource { id }
          }
        }
        """

        vars = fn resource ->
          %{
            event: economic_event_input(%{"action" => "produce"}),
            resource: resource
          }
        end

        # control: the same mutation without the field creates the resource
        assert %{"data" => %{"createEconomicEvent" => %{"economicResource" => %{"id" => _}}}} =
                 gql_post_200(conn, %{query: query, variables: vars.(%{"name" => "a resource"})})

        assert %{"errors" => [_ | _] = errors} =
                 gql_post_200(conn, %{
                   query: query,
                   variables: vars.(%{"name" => "a resource", unquote(field) => "some-id"})
                 })

        assert Enum.any?(errors, &(&1["message"] =~ unquote(field)))
      end
    end

    test "increment an existing resource" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      resource_inventoried_as = fake_economic_resource!(user, %{}, unit)

      q =
        create_economic_event_mutation(
          fields: [
            :id,
            resource_quantity: [:has_numerical_value],
            resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value]
            ]
          ]
        )

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "raise",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 42
              }),
            "resourceInventoriedAs" => resource_inventoried_as.id
          })
      }

      assert response =
               grumble_post_key(
                 q,
                 conn,
                 :create_economic_event,
                 vars,
                 "test",
                 @debug
               )

      assert event = response["economicEvent"]
      assert_economic_event(event)

      assert event["resourceInventoriedAs"]["accountingQuantity"][
               "hasNumericalValue"
             ] ==
               resource_inventoried_as.accounting_quantity.has_numerical_value
               |> Decimal.add(42)
               |> Decimal.to_string()
    end

    test "a quantity given as a decimal string is read back exactly, with all its digits" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      resource_inventoried_as = fake_economic_resource!(user, %{}, unit)

      q =
        create_economic_event_mutation(
          fields: [
            :id,
            resource_quantity: [:has_numerical_value]
          ]
        )

      vars = %{
        event:
          economic_event_input(%{
            "action" => "raise",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => "12345678901234567.89"
              }),
            "resourceInventoriedAs" => resource_inventoried_as.id
          })
      }

      assert response =
               grumble_post_key(q, user_conn(user), :create_economic_event, vars, "test", @debug)

      assert response["economicEvent"]["resourceQuantity"]["hasNumericalValue"] ==
               "12345678901234567.89"
    end

    test "a quantity given as an integer is still accepted, and read back as a string" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      resource_inventoried_as = fake_economic_resource!(user, %{}, unit)

      q =
        create_economic_event_mutation(
          fields: [
            :id,
            resource_quantity: [:has_numerical_value]
          ]
        )

      vars = %{
        event:
          economic_event_input(%{
            "action" => "raise",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 7
              }),
            "resourceInventoriedAs" => resource_inventoried_as.id
          })
      }

      assert response =
               grumble_post_key(q, user_conn(user), :create_economic_event, vars, "test", @debug)

      assert response["economicEvent"]["resourceQuantity"]["hasNumericalValue"] == "7"
    end

    test "decrement an existing resource" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      resource_inventoried_as = fake_economic_resource!(user, %{}, unit)

      q =
        create_economic_event_mutation(
          fields: [
            :id,
            resource_quantity: [:has_numerical_value],
            resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value]
            ]
          ]
        )

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "lower",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 42
              }),
            "resourceInventoriedAs" => resource_inventoried_as.id
          })
      }

      assert response =
               grumble_post_key(
                 q,
                 conn,
                 :create_economic_event,
                 vars,
                 "test",
                 @debug
               )

      assert event = response["economicEvent"]
      assert_economic_event(event)

      assert event["resourceInventoriedAs"]["accountingQuantity"][
               "hasNumericalValue"
             ] ==
               resource_inventoried_as.accounting_quantity.has_numerical_value
               |> Decimal.sub(42)
               |> Decimal.to_string()
    end

    test "fails if trying to increment a resource with a different unit" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      resource_inventoried_as = fake_economic_resource!(user)

      q = create_economic_event_mutation(fields: [resource_inventoried_as: [:id]])

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "raise",
            "resourceQuantity" => Bonfire.Quantify.Simulate.measure_input(unit),
            "resourceInventoriedAs" => resource_inventoried_as.id
          })
      }

      assert {:additional_errors, _} =
               catch_throw(
                 grumble_post_key(
                   q,
                   conn,
                   :create_economic_event,
                   vars,
                   "test",
                   @debug
                 )
               )
    end

    test "transfer an existing economic resource" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource_inventoried_as = fake_economic_resource!(user, %{}, unit)
      to_resource_inventoried_as = fake_economic_resource!(user, %{}, unit)

      q =
        create_economic_event_mutation(
          fields: [
            :id,
            resource_quantity: [:has_numerical_value],
            resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value]
            ],
            to_resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value]
            ]
          ]
        )

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "transfer",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 42
              }),
            "resourceInventoriedAs" => resource_inventoried_as.id,
            "toResourceInventoriedAs" => to_resource_inventoried_as.id
            # "provider" => user.id,
            # "receiver" => user.id
          })
      }

      assert response =
               grumble_post_key(
                 q,
                 conn,
                 :create_economic_event,
                 vars,
                 "test",
                 @debug
               )

      assert event = response["economicEvent"]
      assert_economic_event(event)

      assert event["resourceInventoriedAs"]["accountingQuantity"][
               "hasNumericalValue"
             ] ==
               resource_inventoried_as.accounting_quantity.has_numerical_value
               |> Decimal.sub(42)
               |> Decimal.to_string()

      assert event["toResourceInventoriedAs"]["accountingQuantity"][
               "hasNumericalValue"
             ] ==
               to_resource_inventoried_as.accounting_quantity.has_numerical_value
               |> Decimal.add(42)
               |> Decimal.to_string()
    end

    test "create an economic resource produced by an economic event, and then transfer part of it" do
      alice = fake_agent!()
      bob = fake_agent!()

      unit = maybe_fake_unit(alice)

      event_fields = [
        fields: [
          :id,
          resource_quantity: [:has_numerical_value],
          provider: [:id],
          receiver: [:id],
          resource_inventoried_as: [
            :id,
            primary_accountable: [:id],
            onhand_quantity: [:id, :has_numerical_value],
            accounting_quantity: [:id, :has_numerical_value]
          ],
          to_resource_inventoried_as: [
            :id,
            primary_accountable: [:id],
            onhand_quantity: [:id, :has_numerical_value],
            accounting_quantity: [:id, :has_numerical_value]
          ]
        ]
      ]

      resource_fields = [
        fields: [
          :id,
          primary_accountable: [:id],
          onhand_quantity: [:has_numerical_value],
          accounting_quantity: [:has_numerical_value]
        ]
      ]

      q_a = create_economic_event_mutation(event_fields, resource_fields)

      conn_a = user_conn(alice)

      vars_a = %{
        event:
          economic_event_input(%{
            "action" => "produce",
            "provider" => alice.id,
            "receiver" => alice.id,
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 10
              })
          }),
        new_inventoried_resource: economic_resource_input(%{"name" => "resource A"})
      }

      assert response_a =
               grumble_post_key(
                 q_a,
                 conn_a,
                 :create_economic_event,
                 vars_a,
                 "test",
                 false
               )

      assert event_a = response_a["economicEvent"]
      assert_economic_event(event_a)

      resource_a = response_a["economicResource"]
      # assert_economic_resource(resource_a)

      resource_a_alt = event_a["resourceInventoriedAs"]
      # assert_economic_resource(resource_a_alt)

      from_resource_id = Map.get(resource_a || resource_a_alt, "id")
      assert from_resource_id

      # now transfer it
      q_b = create_economic_event_mutation(event_fields, resource_fields)

      # the provider (who may edit the resource) gives part of it to bob; bob can't take from alice's resource himself
      # conn_b = user_conn(bob)
      conn_b = user_conn(alice)

      vars_b = %{
        event:
          economic_event_input(%{
            "action" => "transfer",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 2
              }),
            "resourceInventoriedAs" => from_resource_id,
            "provider" => alice.id,
            "receiver" => bob.id
          }),
        new_inventoried_resource: economic_resource_input(%{"name" => "resource B"})
      }

      assert response_b =
               grumble_post_key(
                 q_b,
                 conn_b,
                 :create_economic_event,
                 vars_b,
                 "test",
                 @debug
               )

      assert event_b = response_b["economicEvent"]
      assert resource_a_updated = event_b["resourceInventoriedAs"]
      assert resource_b = event_b["toResourceInventoriedAs"]
      assert_economic_event(event_b)

      assert resource_a_updated["onhandQuantity"]["hasNumericalValue"] ==
               "8"

      assert resource_a_updated["accountingQuantity"]["hasNumericalValue"] ==
               "8"

      assert resource_b["onhandQuantity"]["hasNumericalValue"] ==
               "2"

      assert resource_b["accountingQuantity"]["hasNumericalValue"] ==
               "2"
    end

    test "create an economic event that consumes an existing resource" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      resource_inventoried_as = fake_economic_resource!(user, %{}, unit)

      q =
        create_economic_event_mutation(
          fields: [
            :id,
            resource_quantity: [:has_numerical_value],
            resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value]
            ]
          ]
        )

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "consume",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 42
              }),
            "resourceInventoriedAs" => resource_inventoried_as.id
          })
      }

      assert response =
               grumble_post_key(
                 q,
                 conn,
                 :create_economic_event,
                 vars,
                 "test",
                 @debug
               )

      assert event = response["economicEvent"]
      assert_economic_event(event)

      assert event["resourceInventoriedAs"]["accountingQuantity"][
               "hasNumericalValue"
             ] ==
               resource_inventoried_as.accounting_quantity.has_numerical_value
               |> Decimal.sub(42)
               |> Decimal.to_string()
    end

    test "fails if the economic event consumes an economic resource that does not exist" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      q =
        create_economic_event_mutation(
          fields: [
            :id,
            resource_quantity: [:has_numerical_value],
            resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value]
            ]
          ]
        )

      conn = user_conn(user)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "consume",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 42
              }),
            "resourceInventoriedAs" => uid()
          })
      }

      assert [%{"status" => 404}] = grumble_post_errors(q, conn, vars)
    end

    test "create an economic event that transfers an existing resource from a provider to a receiver" do
      alice = fake_agent!()
      bob = fake_agent!()

      unit = maybe_fake_unit(alice)

      resource_inventoried_as =
        fake_economic_resource!(alice, %{primary_accountable: alice.id}, unit)

      to_resource_inventoried_as = fake_economic_resource!(bob, %{}, unit)

      q =
        create_economic_event_mutation(
          fields: [
            :id,
            resource_quantity: [:has_numerical_value],
            resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value]
            ],
            to_resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value],
              primary_accountable: [:id]
            ]
          ]
        )

      conn = user_conn(alice)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "transfer",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 42
              }),
            "resourceInventoriedAs" => resource_inventoried_as.id,
            "toResourceInventoriedAs" => to_resource_inventoried_as.id,
            "provider" => alice.id,
            "receiver" => bob.id
          })
      }

      assert response =
               grumble_post_key(
                 q,
                 conn,
                 :create_economic_event,
                 vars,
                 "test",
                 @debug
               )

      assert event = response["economicEvent"]
      assert_economic_event(event)

      assert event["resourceInventoriedAs"]["accountingQuantity"][
               "hasNumericalValue"
             ] ==
               resource_inventoried_as.accounting_quantity.has_numerical_value
               |> Decimal.sub(42)
               |> Decimal.to_string()

      assert event["toResourceInventoriedAs"]["accountingQuantity"][
               "hasNumericalValue"
             ] ==
               to_resource_inventoried_as.accounting_quantity.has_numerical_value
               |> Decimal.add(42)
               |> Decimal.to_string()

      assert event["toResourceInventoriedAs"]["primaryAccountable"]["id"] ==
               bob.id
    end

    test "fails to transfer an economic resource if the provider does not have rights to transfer it" do
      alice = fake_agent!()
      unit = maybe_fake_unit(alice)
      bob = fake_agent!()

      resource_inventoried_as =
        fake_economic_resource!(alice, %{primary_accountable: bob.id}, unit)

      to_resource_inventoried_as = fake_economic_resource!(alice, %{}, unit)

      q =
        create_economic_event_mutation(
          fields: [
            :id,
            resource_quantity: [:has_numerical_value],
            resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value]
            ],
            to_resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value],
              primary_accountable: [:id]
            ]
          ]
        )

      conn = user_conn(alice)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "transfer",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 42
              }),
            "resourceInventoriedAs" => resource_inventoried_as.id,
            "toResourceInventoriedAs" => to_resource_inventoried_as.id,
            "provider" => alice.id,
            "receiver" => bob.id
          })
      }

      assert [%{"status" => 403}] = grumble_post_errors(q, conn, vars)
    end

    test "cannot transfer custody of an economic resource when the provider does not have rights on the target resource" do
      user_provider = fake_agent!()
      user_receiver = fake_agent!()
      user_resource_to = fake_agent!()

      unit = maybe_fake_unit(user_provider)

      resource_inventoried_as =
        fake_economic_resource!(
          user_provider,
          %{primary_accountable: user_provider.id},
          unit
        )

      to_resource_inventoried_as =
        fake_economic_resource!(
          user_provider,
          %{primary_accountable: user_resource_to.id},
          unit
        )

      q =
        create_economic_event_mutation(
          fields: [
            :id,
            resource_quantity: [:has_numerical_value],
            resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value]
            ],
            to_resource_inventoried_as: [
              :id,
              onhand_quantity: [:has_numerical_value],
              accounting_quantity: [:has_numerical_value],
              primary_accountable: [:id]
            ]
          ]
        )

      conn = user_conn(user_provider)

      vars = %{
        event:
          economic_event_input(%{
            "action" => "transferCustody",
            "resourceQuantity" =>
              Bonfire.Quantify.Simulate.measure_input(unit, %{
                "hasNumericalValue" => 42
              }),
            "resourceInventoriedAs" => resource_inventoried_as.id,
            "toResourceInventoriedAs" => to_resource_inventoried_as.id,
            "provider" => user_provider.id,
            "receiver" => user_receiver.id
          })
      }

      catch_throw(grumble_post_key(q, conn, :create_economic_event, vars, "test", @debug))

      # assert event = response["economicEvent"]
      # assert_economic_event(event)

      # assert event["resourceInventoriedAs"]["onhandQuantity"]["hasNumericalValue"] ==
      #          resource_inventoried_as.onhand_quantity.has_numerical_value - 42

      # assert event["toResourceInventoriedAs"]["onhandQuantity"]["hasNumericalValue"] ==
      #          to_resource_inventoried_as.onhand_quantity.has_numerical_value + 42

      # assert event["toResourceInventoriedAs"]["primaryAccountable"]["id"] == user_resource_to.id
    end
  end
end
