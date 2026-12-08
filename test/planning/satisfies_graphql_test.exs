defmodule ValueFlows.Planning.SatisfiesGraphQLTest do
  # `satisfies` as the spec's plain link in the GraphQL API: a list of intent ids on the create and update params of commitments and events, the intents on their `satisfies` edge, and the commitments and events (`EventOrCommitment`) on `Intent.satisfiedBy`
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # the boundary check classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.Planning.Commitment.Commitments
  alias ValueFlows.Planning.Satisfies

  @create_commitment """
  mutation ($commitment: CommitmentCreateParams) {
    createCommitment(commitment: $commitment) { commitment { id satisfies { id } } }
  }
  """

  @update_commitment """
  mutation ($commitment: CommitmentUpdateParams) {
    updateCommitment(commitment: $commitment) { commitment { id note satisfies { id } } }
  }
  """

  @create_event """
  mutation ($event: EconomicEventCreateParams!) {
    createEconomicEvent(event: $event) { economicEvent { id satisfies { id } } }
  }
  """

  @update_event """
  mutation ($event: EconomicEventUpdateParams!) {
    updateEconomicEvent(event: $event) { economicEvent { id satisfies { id } } }
  }
  """

  @satisfied_by """
  query ($id: ID) {
    intent(id: $id) {
      satisfiedBy { __typename ... on Commitment { id } ... on EconomicEvent { id } }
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

  defp commitment_input(user, extra),
    do: Map.merge(%{"action" => "produce", "provider" => user.id, "receiver" => user.id}, extra)

  defp create_commitment(user, attrs \\ %{}) do
    {:ok, commitment} =
      Commitments.create(user, Map.merge(%{action: "produce", has_point_in_time: nil}, attrs))

    commitment
  end

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()
  defp gql_ids(objects), do: objects |> Enum.map(& &1["id"]) |> Enum.sort()

  test "creating a commitment and an event with satisfies stores the links, and the edges list them" do
    user = fake_agent!()
    other = fake_agent!()
    intent_a = fake_intent!(user)
    intent_b = fake_intent!(user)

    assert %{"createCommitment" => %{"commitment" => commitment}} =
             run(user, @create_commitment, %{
               "commitment" =>
                 commitment_input(user, %{"satisfies" => [intent_a.id, intent_b.id]})
             })

    assert gql_ids(commitment["satisfies"]) == ids([intent_a, intent_b])
    assert ids(Satisfies.satisfies(%{id: commitment["id"]})) == ids([intent_a, intent_b])

    assert %{"createEconomicEvent" => %{"economicEvent" => event}} =
             run(user, @create_event, %{
               "event" => %{"action" => "work", "satisfies" => [intent_a.id]}
             })

    assert gql_ids(event["satisfies"]) == [intent_a.id]

    # the intent side lists the commitment and the event, by their own types
    assert %{"intent" => %{"satisfiedBy" => satisfied_by}} =
             run(user, @satisfied_by, %{"id" => intent_a.id})

    assert Enum.sort_by(satisfied_by, & &1["id"]) ==
             Enum.sort_by(
               [
                 %{"__typename" => "Commitment", "id" => commitment["id"]},
                 %{"__typename" => "EconomicEvent", "id" => event["id"]}
               ],
               & &1["id"]
             )

    # both are private by default, so another user sees neither
    assert %{"intent" => %{"satisfiedBy" => []}} =
             run(other, @satisfied_by, %{"id" => intent_a.id})
  end

  test "updating a commitment with a list replaces its links, with no list leaves them, and with an empty list clears them" do
    user = fake_agent!()
    intent_a = fake_intent!(user)
    intent_b = fake_intent!(user)
    intent_c = fake_intent!(user)
    commitment = create_commitment(user, %{note: "before"})
    assert {:ok, _} = Satisfies.link(user, commitment, intent_a)
    assert {:ok, _} = Satisfies.link(user, commitment, intent_b)

    assert %{"updateCommitment" => %{"commitment" => updated}} =
             run(user, @update_commitment, %{
               "commitment" => %{"id" => commitment.id, "satisfies" => [intent_c.id]}
             })

    assert gql_ids(updated["satisfies"]) == [intent_c.id]
    assert ids(Satisfies.satisfies(commitment)) == [intent_c.id]

    assert %{"updateCommitment" => %{"commitment" => updated}} =
             run(user, @update_commitment, %{
               "commitment" => %{"id" => commitment.id, "note" => "after"}
             })

    assert updated["note"] == "after"
    assert gql_ids(updated["satisfies"]) == [intent_c.id]

    assert %{"updateCommitment" => %{"commitment" => updated}} =
             run(user, @update_commitment, %{
               "commitment" => %{"id" => commitment.id, "satisfies" => []}
             })

    assert updated["satisfies"] == []
    assert [] = Satisfies.satisfies(commitment)
  end

  test "a user who may not edit the commitment cannot change its links, and nothing else of the update is kept" do
    creator = fake_agent!()
    other = fake_agent!()
    intent_a = fake_intent!(creator)
    intent_b = fake_intent!(creator)
    # public, so that the other user can read it
    commitment = create_commitment(creator, %{note: "before", to_boundaries: "public"})
    assert {:ok, _} = Satisfies.link(creator, commitment, intent_a)

    # control
    assert %{"updateCommitment" => %{"commitment" => updated}} =
             run(creator, @update_commitment, %{
               "commitment" => %{"id" => commitment.id, "satisfies" => [intent_b.id]}
             })

    assert gql_ids(updated["satisfies"]) == [intent_b.id]

    assert [_ | _] =
             run_errors(other, @update_commitment, %{
               "commitment" => %{
                 "id" => commitment.id,
                 "note" => "taken over",
                 "satisfies" => [intent_a.id]
               }
             })

    assert ids(Satisfies.satisfies(commitment)) == [intent_b.id]
    assert {:ok, %{note: "before"}} = Commitments.by_id(commitment.id, creator)
  end

  test "a user who can read a commitment but did not create it cannot update it by id, and the creator can" do
    creator = fake_agent!()
    other = fake_agent!()
    commitment = create_commitment(creator, %{note: "before", to_boundaries: "public"})

    assert [_ | _] =
             run_errors(other, @update_commitment, %{
               "commitment" => %{"id" => commitment.id, "note" => "taken over"}
             })

    assert {:ok, %{note: "before"}} = Commitments.by_id(commitment.id, creator)

    # control
    assert %{"updateCommitment" => %{"commitment" => %{"note" => "after"}}} =
             run(creator, @update_commitment, %{
               "commitment" => %{"id" => commitment.id, "note" => "after"}
             })

    assert {:ok, %{note: "after"}} = Commitments.by_id(commitment.id, creator)
  end

  test "the provider or the receiver of an event, with no right to edit it, can set its links, and an unrelated user cannot" do
    creator = fake_agent!()
    provider = fake_agent!()
    receiver = fake_agent!()
    stranger = fake_agent!()
    intent_a = fake_intent!(creator)
    intent_b = fake_intent!(creator)

    for {involved, attrs} <- [
          {receiver, %{provider: creator.id, receiver: receiver.id}},
          {provider, %{provider: provider.id, receiver: creator.id}}
        ] do
      event = fake_economic_event!(creator, Map.put(attrs, :has_point_in_time, nil))
      # no boundary grants them `:edit` (`ValueFlows.Util.can?/3` alone would pass a provider)
      refute Bonfire.Boundaries.can?(involved, :edit, event)

      assert [_ | _] =
               run_errors(stranger, @update_event, %{
                 "event" => %{"id" => event.id, "satisfies" => [intent_a.id]}
               })

      assert [] = Satisfies.satisfies(event)

      assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
               run(involved, @update_event, %{
                 "event" => %{"id" => event.id, "satisfies" => [intent_a.id, intent_b.id]}
               })

      assert gql_ids(updated["satisfies"]) == ids([intent_a, intent_b])
      assert ids(Satisfies.satisfies(event)) == ids([intent_a, intent_b])
    end
  end

  test "updating an event with a list replaces its links" do
    user = fake_agent!()
    intent_a = fake_intent!(user)
    intent_b = fake_intent!(user)
    event = fake_economic_event!(user, %{has_point_in_time: nil})
    assert {:ok, _} = Satisfies.link(user, event, intent_a)

    assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
             run(user, @update_event, %{
               "event" => %{"id" => event.id, "satisfies" => [intent_b.id]}
             })

    assert gql_ids(updated["satisfies"]) == [intent_b.id]
    assert ids(Satisfies.satisfies(event)) == [intent_b.id]
  end

  test "the satisfaction queries and mutations, and their types, are gone from the schema" do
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
    assert "economicEvent" in query_fields
    assert "createCommitment" in mutation_fields
    assert "EventOrCommitment" in type_names

    refute Enum.any?(query_fields, &String.starts_with?(&1, "satisfaction"))
    refute Enum.any?(mutation_fields, &String.ends_with?(&1, "Satisfaction"))
    refute Enum.any?(type_names, &String.starts_with?(&1, "Satisfaction"))
  end

  test "a commitment created through the API has `created` set from the timestamp of its id" do
    user = fake_agent!()

    assert %{"createCommitment" => %{"commitment" => %{"id" => id, "created" => created}}} =
             run(
               user,
               """
               mutation ($commitment: CommitmentCreateParams) {
                 createCommitment(commitment: $commitment) { commitment { id created } }
               }
               """,
               %{"commitment" => commitment_input(user, %{})}
             )

    assert {:ok, millis} = Needle.UID.timestamp(id)
    assert {:ok, expected} = DateTime.from_unix(millis, :millisecond)
    assert {:ok, parsed, _} = DateTime.from_iso8601(created)
    assert DateTime.compare(parsed, expected) == :eq
  end
end
