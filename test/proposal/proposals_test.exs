# SPDX-License-Identifier: AGPL-3.0-only#
defmodule ValueFlows.Proposal.ProposalsTest do
  use Bonfire.ValueFlows.DataCase, async: true

  alias Bonfire.Common.Utils
  import Bonfire.Common.Simulation
  import Bonfire.Geolocate.Simulate
  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  alias ValueFlows.Proposal.Proposals

  describe "one" do
    test "fetches an existing proposal by ID" do
      user = fake_agent!()
      proposal = fake_proposal!(user)

      assert {:ok, fetched} = Proposals.one(id: proposal.id)
      assert_proposal_full(proposal, fetched)
      assert {:ok, fetched} = Proposals.one(user: user)
      assert_proposal_full(proposal, fetched)
      # TODO
      # assert {:ok, fetched} = Intents.one(context: comm)
    end
  end

  describe "create" do
    test "can create a proposal" do
      user = fake_agent!()
      attrs = proposal()

      assert {:ok, proposal} = Proposals.create(user, attrs)
      assert_proposal_full(proposal)
      assert proposal.unit_based == attrs[:unit_based]
    end

    test "can create a proposal with a scope" do
      user = fake_agent!()
      parent = fake_agent!()

      assert {:ok, proposal} = Proposals.create(user, proposal(%{in_scope_of: [parent.id]}))

      assert_proposal_full(proposal)
      assert proposal.context.id == parent.id
    end

    test "can create a proposal with an eligible location" do
      user = fake_agent!()
      location = fake_geolocation!(user)

      attrs = proposal(%{eligible_location_id: location.id})
      assert {:ok, proposal} = Proposals.create(user, attrs)
      assert proposal.eligible_location_id == location.id
    end
  end

  describe "update" do
    test "can update an existing proposal" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      new_attrs = proposal()

      assert {:ok, updated} = Proposals.update(proposal, new_attrs, current_user: user)
      assert_proposal_full(updated)
      assert updated.updated_at != proposal.updated_at
      assert updated.unit_based == new_attrs[:unit_based]
    end

    test "can update an existing proposal with a new context" do
      user = fake_agent!()
      context = fake_agent!()
      proposal = fake_proposal!(user, %{in_scope_of: [context.id]})

      new_context = fake_agent!()

      assert {:ok, updated} =
               Proposals.update(
                 proposal,
                 proposal(%{in_scope_of: [new_context.id]}),
                 current_user: user
               )

      assert_proposal_full(updated)
      assert updated.updated_at != proposal.updated_at
      assert updated.context_id == new_context.id
    end
  end

  describe "one_proposed_intent" do
    test "fetches an existing proposed intent" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      intent = fake_intent!(user)

      proposed_intent = fake_proposed_intent!(proposal, intent)

      assert {:ok, fetched} = ValueFlows.Proposal.ProposedIntents.one(id: proposed_intent.id)

      assert_proposed_intent(fetched)
      assert fetched.id == proposed_intent.id

      assert {:ok, fetched} = ValueFlows.Proposal.ProposedIntents.one(publishes_id: intent.id)

      assert fetched.publishes_id == intent.id

      assert {:ok, fetched} =
               ValueFlows.Proposal.ProposedIntents.one(published_in_id: proposal.id)

      assert fetched.published_in_id == proposal.id
    end

    test "default filter ignores removed items" do
      user = fake_agent!()

      proposed_intent =
        fake_proposed_intent!(
          fake_proposal!(user),
          fake_intent!(user)
        )

      assert {:ok, proposed_intent} = ValueFlows.Proposal.ProposedIntents.delete(proposed_intent)

      assert {:error, :not_found} =
               ValueFlows.Proposal.ProposedIntents.one([
                 :default,
                 id: proposed_intent.id
               ])
    end
  end

  describe "many_proposed_intent" do
    test "returns a list of items matching criteria" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      intent = fake_intent!(user)

      proposed_intents =
        some(5, fn ->
          fake_proposed_intent!(proposal, intent)
        end)

      assert {:ok, fetched} = ValueFlows.Proposal.ProposedIntents.many()
      assert Enum.count(fetched) == 5

      assert {:ok, fetched} =
               ValueFlows.Proposal.ProposedIntents.many(id: hd(proposed_intents).id)

      assert Enum.count(fetched) == 1
    end
  end

  describe "propose_intent" do
    test "creates a new proposed intent" do
      user = fake_agent!()
      intent = fake_intent!(user)
      proposal = fake_proposal!(user)

      assert {:ok, proposed_intent} =
               ValueFlows.Proposal.ProposedIntents.propose_intent(
                 proposal,
                 intent,
                 proposed_intent()
               )

      assert_proposed_intent(proposed_intent)
    end
  end

  describe "delete_proposed_intent" do
    test "deletes an existing proposed intent" do
      user = fake_agent!()
      intent = fake_intent!(user)
      proposal = fake_proposal!(user)
      proposed_intent = fake_proposed_intent!(proposal, intent)

      assert {:ok, proposed_intent} = ValueFlows.Proposal.ProposedIntents.delete(proposed_intent)

      assert proposed_intent.deleted_at
    end
  end

  describe "proposed intent associations" do
    test "a proposal preloads its proposed intents and intents, and an intent its proposals" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      intent = fake_intent!(user)
      proposed_intent = fake_proposed_intent!(proposal, intent)

      proposal = repo().preload(proposal, [:publishes, :publishes_intents])
      assert [%{id: proposed_intent_id}] = proposal.publishes
      assert proposed_intent_id == proposed_intent.id
      assert [%{id: intent_id}] = proposal.publishes_intents
      assert intent_id == intent.id

      intent = repo().preload(intent, [:published_in, :published_proposals])
      assert [%{id: ^proposed_intent_id}] = intent.published_in
      assert [%{id: proposal_id}] = intent.published_proposals
      assert proposal_id == proposal.id
    end
  end

  describe "proposed to association" do
    test "a proposal preloads the agents it was proposed to" do
      agent = fake_agent!()
      proposal = fake_proposal!(fake_agent!())
      fake_proposed_to!(agent, proposal)

      proposal = repo().preload(proposal, :proposed_to)

      assert [%{id: agent_id}] = proposal.proposed_to
      assert agent_id == agent.id
    end
  end

  describe "one_proposed_to" do
    test "fetches an existing item" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      agent = fake_agent!()
      proposed_to = fake_proposed_to!(agent, proposal)

      assert {:ok, fetched} = ValueFlows.Proposal.ProposedTos.one(id: proposed_to.id)

      assert_proposed_to(fetched)
      assert fetched.id == proposed_to.id

      assert {:ok, fetched} = ValueFlows.Proposal.ProposedTos.one(proposed_to_id: agent.id)

      assert_proposed_to(fetched)
      assert fetched.proposed_to_id == agent.id

      assert {:ok, fetched} = ValueFlows.Proposal.ProposedTos.one(proposed_id: proposal.id)

      assert_proposed_to(fetched)
      assert fetched.proposed_id == proposal.id
    end

    test "ignores deleted items when using :deleted filter" do
      user = fake_agent!()
      proposed_to = fake_proposed_to!(fake_agent!(), fake_proposal!(user))

      assert {:ok, proposed_to} = ValueFlows.Proposal.ProposedTos.delete(proposed_to)

      assert {:error, :not_found} =
               ValueFlows.Proposal.ProposedTos.one([
                 :deleted,
                 id: proposed_to.id
               ])
    end
  end

  describe "propose_to" do
    test "creates a new proposed to thing" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      agent = fake_agent!()

      assert {:ok, proposed_to} = ValueFlows.Proposal.ProposedTos.propose_to(agent, proposal)

      assert_proposed_to(proposed_to)
    end
  end

  describe "delete_proposed_to" do
    test "deletes an existing proposed to" do
      user = fake_agent!()
      proposed_to = fake_proposed_to!(fake_agent!(), fake_proposal!(user))

      refute proposed_to.deleted_at

      assert {:ok, proposed_to} = ValueFlows.Proposal.ProposedTos.delete(proposed_to)

      assert proposed_to.deleted_at
    end
  end
end
