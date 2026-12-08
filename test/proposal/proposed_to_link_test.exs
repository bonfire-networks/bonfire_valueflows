defmodule ValueFlows.Proposal.ProposedToLinkTest do
  # `proposedTo` is a plain link from a proposal to the agents it is proposed to, stored in `vf_proposed_to_agent`, and set through the create and update params
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  alias ValueFlows.Proposal.ProposedToAgents

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()

  describe "context" do
    test "a proposal lists the agents it is proposed to" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      one = fake_agent!()
      two = fake_agent!()

      assert {:ok, _} = ProposedToAgents.link(user, proposal, one)
      assert {:ok, _} = ProposedToAgents.link(user, proposal, one)
      assert {:ok, _} = ProposedToAgents.link(user, proposal, two)

      assert ids(ProposedToAgents.agents(proposal)) == ids([one, two])
      assert [] = ProposedToAgents.agents(fake_proposal!(user))
    end

    test "replace makes the given agents the only ones, and nil leaves them" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      other_proposal = fake_proposal!(user)
      a = fake_agent!()
      b = fake_agent!()
      assert {:ok, _} = ProposedToAgents.link(user, other_proposal, a)

      assert {:ok, _} = ProposedToAgents.replace(user, proposal, [a.id, b.id, b.id])
      assert ids(ProposedToAgents.agents(proposal)) == ids([a, b])

      assert {:ok, _} = ProposedToAgents.replace(user, proposal, [b.id])
      assert ids(ProposedToAgents.agents(proposal)) == [b.id]

      assert ids(ProposedToAgents.agents(other_proposal)) == [a.id],
             "another proposal is not touched"

      assert {:ok, _} = ProposedToAgents.replace(user, proposal, nil)
      assert ids(ProposedToAgents.agents(proposal)) == [b.id]

      assert {:ok, _} = ProposedToAgents.replace(user, proposal, [])
      assert [] = ProposedToAgents.agents(proposal)
    end

    test "linking is refused for a user who may not edit the proposal, and for an unknown agent" do
      creator = fake_agent!()
      other = fake_agent!()
      proposal = fake_proposal!(creator)
      a = fake_agent!()
      b = fake_agent!()
      assert {:ok, _} = ProposedToAgents.link(creator, proposal, a)

      assert {:error, :not_permitted} = ProposedToAgents.link(other, proposal, b)
      assert {:error, :not_permitted} = ProposedToAgents.replace(other, proposal, [b.id])
      assert ids(ProposedToAgents.agents(proposal)) == [a.id]

      assert {:error, :not_found} =
               ProposedToAgents.replace(creator, proposal, [b.id, Needle.UID.generate()])

      assert ids(ProposedToAgents.agents(proposal)) == [a.id]

      # control
      assert {:ok, _} = ProposedToAgents.replace(creator, proposal, [b.id])
      assert ids(ProposedToAgents.agents(proposal)) == [b.id]
    end

    test "the data step copies each existing proposed to row that is not deleted" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      kept = fake_agent!()
      removed = fake_agent!()

      # a temporary table in the old shape, as the real one is dropped once the data step has run: it shadows the real one for this test's connection and goes with the sandbox transaction
      repo().query!("""
      CREATE TEMPORARY TABLE vf_proposed_to (
        id uuid, deleted_at timestamptz, proposed_to_id uuid, proposed_id uuid
      )
      """)

      for {agent, deleted_at} <- [{kept, nil}, {removed, DateTime.utc_now()}] do
        repo().query!(
          "INSERT INTO vf_proposed_to (id, deleted_at, proposed_to_id, proposed_id) VALUES ($1, $2, $3, $4)",
          [
            Ecto.UUID.bingenerate(),
            deleted_at,
            Needle.ULID.dump!(agent.id),
            Needle.ULID.dump!(proposal.id)
          ]
        )
      end

      assert [] = ProposedToAgents.agents(proposal)

      ValueFlows.Proposal.ProposedToAgents.Migrations.copy_from_proposed_to()
      # running it again changes nothing
      ValueFlows.Proposal.ProposedToAgents.Migrations.copy_from_proposed_to()

      assert ids(ProposedToAgents.agents(proposal)) == [kept.id]
    end
  end
end
