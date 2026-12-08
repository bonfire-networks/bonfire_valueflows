defmodule ValueFlows.Planning.FulfillsGraphQLTest do
  # `fulfills` as the spec's plain link in the GraphQL API: a list of commitment ids on the create and update params of events, the commitments on `EconomicEvent.fulfills`, the events on `Commitment.fulfilledBy`, and `Process.unplannedInputs` and `unplannedOutputs` for the events with no `fulfills`
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # the boundary check classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.Planning.Commitment.Commitments
  alias ValueFlows.Planning.Fulfills

  @create_event """
  mutation ($event: EconomicEventCreateParams!) {
    createEconomicEvent(event: $event) { economicEvent { id fulfills { id } } }
  }
  """

  @update_event """
  mutation ($event: EconomicEventUpdateParams!) {
    updateEconomicEvent(event: $event) { economicEvent { id note fulfills { id } } }
  }
  """

  @fulfilled_by """
  query ($id: ID!) {
    commitment(id: $id) { fulfilledBy { id } }
  }
  """

  @unplanned """
  query ($id: ID!) {
    process(id: $id) {
      observedInputs { id }
      observedOutputs { id }
      unplannedInputs { id }
      unplannedOutputs { id }
    }
  }
  """

  defp run(user, query, variables),
    do: gql_post_data(user_conn(user), %{query: query, variables: variables})

  defp run_errors(user, query, variables) do
    assert %{"errors" => [_ | _] = errors} =
             gql_post_200(user_conn(user), %{query: query, variables: variables})

    errors
  end

  defp create_commitment(user, attrs \\ %{}) do
    {:ok, commitment} =
      Commitments.create(user, Map.merge(%{action: "produce", has_point_in_time: nil}, attrs))

    commitment
  end

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()
  defp gql_ids(objects), do: objects |> Enum.map(& &1["id"]) |> Enum.sort()

  test "creating an event with fulfills stores the links, and both edges list them" do
    user = fake_agent!()
    other = fake_agent!()
    commitment_a = create_commitment(user)
    commitment_b = create_commitment(user)

    assert %{"createEconomicEvent" => %{"economicEvent" => event}} =
             run(user, @create_event, %{
               "event" => %{
                 "action" => "work",
                 "fulfills" => [commitment_a.id, commitment_b.id]
               }
             })

    assert gql_ids(event["fulfills"]) == ids([commitment_a, commitment_b])

    assert %{"commitment" => %{"fulfilledBy" => [%{"id" => event_id}]}} =
             run(user, @fulfilled_by, %{"id" => commitment_a.id})

    assert event_id == event["id"]

    # both are private by default, so another user sees neither
    assert [_ | _] = run_errors(other, @fulfilled_by, %{"id" => commitment_a.id})
  end

  test "updating an event with a list replaces its links, with no list leaves them, and with an empty list clears them" do
    user = fake_agent!()
    commitment_a = create_commitment(user)
    commitment_b = create_commitment(user)
    event = fake_economic_event!(user, %{has_point_in_time: nil, note: "before"})
    assert {:ok, _} = Fulfills.link(user, event, commitment_a)

    assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
             run(user, @update_event, %{
               "event" => %{"id" => event.id, "fulfills" => [commitment_b.id]}
             })

    assert gql_ids(updated["fulfills"]) == [commitment_b.id]

    assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
             run(user, @update_event, %{"event" => %{"id" => event.id, "note" => "after"}})

    assert updated["note"] == "after"
    assert gql_ids(updated["fulfills"]) == [commitment_b.id]

    assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
             run(user, @update_event, %{"event" => %{"id" => event.id, "fulfills" => []}})

    assert updated["fulfills"] == []
  end

  test "a user who may not update the event cannot change its links, and an unknown commitment is refused" do
    creator = fake_agent!()
    stranger = fake_agent!()
    commitment = create_commitment(creator)
    event = fake_economic_event!(creator, %{has_point_in_time: nil, to_boundaries: "public"})

    assert [_ | _] =
             run_errors(stranger, @update_event, %{
               "event" => %{"id" => event.id, "fulfills" => [commitment.id]}
             })

    assert [] = Fulfills.fulfills(event)

    assert [_ | _] =
             run_errors(creator, @update_event, %{
               "event" => %{"id" => event.id, "fulfills" => [Needle.UID.generate()]}
             })

    # control
    assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
             run(creator, @update_event, %{
               "event" => %{"id" => event.id, "fulfills" => [commitment.id]}
             })

    assert gql_ids(updated["fulfills"]) == [commitment.id]
  end

  test "the Fulfillment type, query and mutations are gone from the schema" do
    user = fake_agent!()

    assert %{"__schema" => schema} =
             run(
               user,
               "{ __schema { queryType { fields { name } } mutationType { fields { name } } types { name } } }",
               %{}
             )

    query_fields = Enum.map(schema["queryType"]["fields"], & &1["name"])
    mutation_fields = Enum.map(schema["mutationType"]["fields"], & &1["name"])
    type_names = Enum.map(schema["types"], & &1["name"])

    # the schema is read, and still has its neighbours
    assert "intents" in query_fields
    assert "createCommitment" in mutation_fields
    assert "EventOrCommitment" in type_names

    refute Enum.any?(query_fields, &String.starts_with?(&1, "fulfillment"))
    refute Enum.any?(mutation_fields, &String.ends_with?(&1, "Fulfillment"))
    refute Enum.any?(type_names, &String.starts_with?(&1, "Fulfillment"))
  end

  test "unplannedInputs and unplannedOutputs list the events of the process that fulfill no commitment" do
    user = fake_agent!()
    process = fake_process!(user)
    commitment = create_commitment(user)

    planned_in = fake_economic_event!(user, %{has_point_in_time: nil, input_of: process.id})
    unplanned_in = fake_economic_event!(user, %{has_point_in_time: nil, input_of: process.id})
    planned_out = fake_economic_event!(user, %{has_point_in_time: nil, output_of: process.id})
    unplanned_out = fake_economic_event!(user, %{has_point_in_time: nil, output_of: process.id})
    assert {:ok, _} = Fulfills.link(user, planned_in, commitment)
    assert {:ok, _} = Fulfills.link(user, planned_out, commitment)

    assert %{"process" => result} = run(user, @unplanned, %{"id" => process.id})

    assert gql_ids(result["observedInputs"]) == ids([planned_in, unplanned_in]),
           "control: the observed edge lists both"

    assert gql_ids(result["observedOutputs"]) == ids([planned_out, unplanned_out])
    assert gql_ids(result["unplannedInputs"]) == [unplanned_in.id]
    assert gql_ids(result["unplannedOutputs"]) == [unplanned_out.id]
  end
end
