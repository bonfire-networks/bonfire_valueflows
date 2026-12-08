defmodule ValueFlows.Proposal.ProposedIntentGraphQLTest do
  # the `ProposedIntent` class is replaced by `publishes` and `reciprocal` on the proposal, set through its create and update params
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  alias ValueFlows.Proposal.Publishes

  defp update_vars(proposal, changes),
    do: %{proposal: update_proposal_input(Map.put(changes, "id", proposal.id))}

  test "the proposeIntent and deleteProposedIntent mutations and the ProposedIntent type are gone" do
    user = fake_agent!()
    conn = user_conn(user)

    assert %{"errors" => [_ | _]} =
             gql_post_200(conn, %{
               query:
                 "mutation { proposeIntent(publishedIn: \"x\", publishes: \"y\") { proposedIntent { id } } }"
             })

    assert %{"errors" => [_ | _]} =
             gql_post_200(conn, %{query: "mutation { deleteProposedIntent(id: \"x\") }"})

    assert %{"data" => %{"__type" => nil}} =
             gql_post_200(conn, %{query: "{ __type(name: \"ProposedIntent\") { name } }"})

    # control: the type that replaces it is there
    assert %{"data" => %{"__type" => %{"name" => "Proposal"}}} =
             gql_post_200(conn, %{query: "{ __type(name: \"Proposal\") { name } }"})
  end

  test "an update with an empty list unlinks the intents of that side" do
    user = fake_agent!()
    proposal = fake_proposal!(user)
    fake_publishes!(user, proposal, fake_intent!(user))
    price = fake_publishes!(user, proposal, fake_intent!(user), true)

    q = update_proposal_mutation(fields: [publishes: [:id], reciprocal: [:id]])

    assert updated =
             grumble_post_key(
               q,
               user_conn(user),
               :update_proposal,
               update_vars(proposal, %{"publishes" => []})
             )[
               "proposal"
             ]

    assert updated["publishes"] == []
    assert Enum.map(updated["reciprocal"], & &1["id"]) == [price.intent_id]
  end

  test "a user who may not edit the proposal cannot change its links through an update" do
    creator = fake_agent!()
    other = fake_agent!()
    proposal = fake_proposal!(creator)
    seat = fake_intent!(creator)

    q = update_proposal_mutation(fields: [publishes: [:id]])

    assert [_ | _] =
             grumble_post_errors(
               q,
               user_conn(other),
               update_vars(proposal, %{"publishes" => [seat.id]})
             )

    assert [] = Publishes.publishes(proposal)

    # control
    assert grumble_post_key(
             q,
             user_conn(creator),
             :update_proposal,
             update_vars(proposal, %{"publishes" => [seat.id]})
           )

    assert [_] = Publishes.publishes(proposal)
  end
end
