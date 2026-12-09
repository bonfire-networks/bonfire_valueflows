defmodule ValueFlows.Claim.SettlesGraphQLTest do
  # `settles` as the spec's plain link in the GraphQL API: a list of claim ids on the create and update params of events, the claims on `EconomicEvent.settles`, and the events on `Claim.settledBy`
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # the boundary check classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.Claim.Settles

  @create_event """
  mutation ($event: EconomicEventCreateParams!) {
    createEconomicEvent(event: $event) { economicEvent { id settles { id } } }
  }
  """

  @update_event """
  mutation ($event: EconomicEventUpdateParams!) {
    updateEconomicEvent(event: $event) { economicEvent { id note settles { id } } }
  }
  """

  @settled_by """
  query ($id: ID!) {
    claim(id: $id) { settledBy { id } }
  }
  """

  defp run(user, query, variables),
    do: gql_post_data(user_conn(user), %{query: query, variables: variables})

  defp run_errors(user, query, variables) do
    assert %{"errors" => [_ | _] = errors} =
             gql_post_200(user_conn(user), %{query: query, variables: variables})

    errors
  end

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()
  defp gql_ids(objects), do: objects |> Enum.map(& &1["id"]) |> Enum.sort()

  test "creating an event with settles stores the links, and both edges list them" do
    user = fake_agent!()
    claim_a = fake_claim!(user)
    claim_b = fake_claim!(user)

    assert %{"createEconomicEvent" => %{"economicEvent" => event}} =
             run(user, @create_event, %{
               "event" => %{
                 "action" => "work",
                 "settles" => [claim_a.id, claim_b.id]
               }
             })

    assert gql_ids(event["settles"]) == ids([claim_a, claim_b])

    assert %{"claim" => %{"settledBy" => [%{"id" => event_id}]}} =
             run(user, @settled_by, %{"id" => claim_a.id})

    assert event_id == event["id"]
  end

  test "updating an event with a list replaces its links, with no list leaves them, and with an empty list clears them" do
    user = fake_agent!()
    claim_a = fake_claim!(user)
    claim_b = fake_claim!(user)
    event = fake_economic_event!(user, %{has_point_in_time: nil, note: "before"})
    assert {:ok, _} = Settles.link(user, event, claim_a)

    assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
             run(user, @update_event, %{
               "event" => %{"id" => event.id, "settles" => [claim_b.id]}
             })

    assert gql_ids(updated["settles"]) == [claim_b.id]

    assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
             run(user, @update_event, %{"event" => %{"id" => event.id, "note" => "after"}})

    assert updated["note"] == "after"
    assert gql_ids(updated["settles"]) == [claim_b.id]

    assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
             run(user, @update_event, %{"event" => %{"id" => event.id, "settles" => []}})

    assert updated["settles"] == []
  end

  test "a user who may not update the event cannot change its links, and an unknown claim is refused" do
    creator = fake_agent!()
    stranger = fake_agent!()
    claim = fake_claim!(creator)
    event = fake_economic_event!(creator, %{has_point_in_time: nil, to_boundaries: "public"})

    assert [_ | _] =
             run_errors(stranger, @update_event, %{
               "event" => %{"id" => event.id, "settles" => [claim.id]}
             })

    assert [] = Settles.settles(event)

    assert [_ | _] =
             run_errors(creator, @update_event, %{
               "event" => %{"id" => event.id, "settles" => [Needle.UID.generate()]}
             })

    # control
    assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
             run(creator, @update_event, %{
               "event" => %{"id" => event.id, "settles" => [claim.id]}
             })

    assert gql_ids(updated["settles"]) == [claim.id]
  end
end
