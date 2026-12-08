defmodule ValueFlows.Proposal.ProposedToGraphQLTest do
  # the `ProposedTo` class is replaced by `proposedTo` on the proposal, set through its create and update params
  use Bonfire.ValueFlows.DataCase, async: true

  import Bonfire.Common.Simulation
  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  alias ValueFlows.Proposal.ProposedToAgents

  test "createProposal sets proposedTo, and the proposal reads the agents back" do
    user = fake_agent!()
    agent = fake_agent!()

    q = create_proposal_mutation(fields: [proposed_to: [:id, :__typename]])
    vars = %{proposal: proposal_input(%{"proposedTo" => [agent.id]})}

    assert proposal = grumble_post_key(q, user_conn(user), :create_proposal, vars)["proposal"]
    assert [%{"id" => id, "__typename" => "Person"}] = proposal["proposedTo"]
    assert id == agent.id
  end

  test "a proposal linked to five agents lists them all" do
    user = fake_agent!()
    proposal = fake_proposal!(user)
    agents = some(5, fn -> fake_proposed_to!(user, proposal, fake_agent!()) end)

    q = proposal_query(fields: [proposed_to: [:id]])
    assert fetched = grumble_post_key(q, user_conn(user), :proposal, %{id: proposal.id})

    assert Enum.sort(Enum.map(fetched["proposedTo"], & &1["id"])) ==
             Enum.sort(Enum.map(agents, & &1.agent_id))
  end

  test "updateProposal replaces the agents, and leaves them when proposedTo is not given" do
    user = fake_agent!()
    proposal = fake_proposal!(user)
    old = fake_agent!()
    new = fake_agent!()
    assert {:ok, _} = ProposedToAgents.link(user, proposal, old)

    q = update_proposal_mutation(fields: [proposed_to: [:id]])
    conn = user_conn(user)

    assert untouched =
             grumble_post_key(
               q,
               conn,
               :update_proposal,
               %{proposal: update_proposal_input(%{"id" => proposal.id})}
             )["proposal"]

    assert Enum.map(untouched["proposedTo"], & &1["id"]) == [old.id]

    assert updated =
             grumble_post_key(
               q,
               conn,
               :update_proposal,
               %{
                 proposal: update_proposal_input(%{"id" => proposal.id, "proposedTo" => [new.id]})
               }
             )["proposal"]

    assert Enum.map(updated["proposedTo"], & &1["id"]) == [new.id]
  end

  test "an agent that does not exist is refused" do
    user = fake_agent!()
    q = create_proposal_mutation(fields: [proposed_to: [:id]])
    vars = %{proposal: proposal_input(%{"proposedTo" => [Needle.UID.generate()]})}

    assert [_ | _] = grumble_post_errors(q, user_conn(user), vars)
  end

  test "a user who may not edit the proposal cannot set proposedTo through an update" do
    creator = fake_agent!()
    other = fake_agent!()
    proposal = fake_proposal!(creator)
    agent = fake_agent!()

    q = update_proposal_mutation(fields: [proposed_to: [:id]])
    vars = %{proposal: update_proposal_input(%{"id" => proposal.id, "proposedTo" => [agent.id]})}

    assert [_ | _] = grumble_post_errors(q, user_conn(other), vars)
    assert [] = ProposedToAgents.agents(proposal)

    # control
    assert grumble_post_key(q, user_conn(creator), :update_proposal, vars)
    assert [_] = ProposedToAgents.agents(proposal)
  end

  test "the ProposedTo type and the proposeTo and deleteProposedTo mutations are gone" do
    conn = user_conn(fake_agent!())

    assert %{"errors" => [_ | _]} =
             gql_post_200(conn, %{
               query:
                 "mutation { proposeTo(proposed: \"x\", proposedTo: \"y\") { proposedTo { id } } }"
             })

    assert %{"errors" => [_ | _]} =
             gql_post_200(conn, %{query: "mutation { deleteProposedTo(id: \"x\") }"})

    assert %{"data" => %{"__type" => nil}} =
             gql_post_200(conn, %{query: "{ __type(name: \"ProposedTo\") { name } }"})

    assert %{"errors" => [_ | _]} =
             gql_post_200(conn, %{query: "{ proposal(id: \"x\") { publishedTo { id } } }"})
  end
end
