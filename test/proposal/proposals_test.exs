# SPDX-License-Identifier: AGPL-3.0-only#
defmodule ValueFlows.Proposal.ProposalsTest do
  use Bonfire.ValueFlows.DataCase, async: true

  alias Bonfire.Common.Utils
  import Bonfire.Common.Simulation
  import Bonfire.Geolocate.Simulate
  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  alias ValueFlows.Proposal.Proposals
  alias ValueFlows.Proposal.Publishes

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()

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

  describe "publishes and reciprocal" do
    test "a proposal lists the intents it publishes and its reciprocal ones apart, and an intent lists its proposals" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      seat = fake_intent!(user)
      price = fake_intent!(user)

      assert {:ok, _} = Publishes.link(user, proposal, seat, false)
      assert {:ok, _} = Publishes.link(user, proposal, price, true)

      assert ids(Publishes.publishes(proposal)) == [seat.id]
      assert ids(Publishes.reciprocal(proposal)) == [price.id]
      assert ids(Publishes.published_in(seat)) == [proposal.id]
      assert ids(Publishes.published_in(price)) == [proposal.id]
    end

    test "the same link twice is stored once" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      intent = fake_intent!(user)

      assert {:ok, _} = Publishes.link(user, proposal, intent, false)
      assert {:ok, _} = Publishes.link(user, proposal, intent, false)

      assert [_] = Publishes.publishes(proposal)
    end

    test "replace makes the given intents the only ones of its side, and nil leaves them" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      other_proposal = fake_proposal!(user)
      a = fake_intent!(user)
      b = fake_intent!(user)
      price = fake_intent!(user)

      assert {:ok, _} = Publishes.link(user, proposal, price, true)
      assert {:ok, _} = Publishes.link(user, other_proposal, a, false)

      assert {:ok, _} = Publishes.replace(user, proposal, [a.id, b.id, b.id], false)
      assert ids(Publishes.publishes(proposal)) == ids([a, b])

      assert {:ok, _} = Publishes.replace(user, proposal, [b.id], false)
      assert ids(Publishes.publishes(proposal)) == [b.id]
      assert ids(Publishes.reciprocal(proposal)) == [price.id], "the other side is not touched"
      assert ids(Publishes.publishes(other_proposal)) == [a.id], "another proposal is not touched"

      assert {:ok, _} = Publishes.replace(user, proposal, nil, false)
      assert ids(Publishes.publishes(proposal)) == [b.id]

      assert {:ok, _} = Publishes.replace(user, proposal, [], false)
      assert [] = Publishes.publishes(proposal)
    end

    test "linking is refused for a user who may not edit the proposal, and for an unknown intent" do
      creator = fake_agent!()
      other = fake_agent!()
      proposal = fake_proposal!(creator)
      a = fake_intent!(creator)
      b = fake_intent!(creator)
      assert {:ok, _} = Publishes.link(creator, proposal, a, false)

      assert {:error, :not_permitted} = Publishes.link(other, proposal, b, false)
      assert {:error, :not_permitted} = Publishes.replace(other, proposal, [b.id], false)
      assert ids(Publishes.publishes(proposal)) == [a.id]

      assert {:error, :not_found} =
               Publishes.replace(creator, proposal, [b.id, Needle.UID.generate()], false)

      assert ids(Publishes.publishes(proposal)) == [a.id]

      # control
      assert {:ok, _} = Publishes.replace(creator, proposal, [b.id], false)
      assert ids(Publishes.publishes(proposal)) == [b.id]
    end

    test "the data step copies each existing proposed intent row to the list its reciprocal flag names" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      seat = fake_intent!(user)
      price = fake_intent!(user)
      unflagged = fake_intent!(user)
      removed = fake_intent!(user)

      # a temporary table in the old shape, as the real one is dropped once the data step has run: it shadows the real one for this test's connection and goes with the sandbox transaction
      repo().query!("""
      CREATE TEMPORARY TABLE vf_proposed_intent (
        id uuid, reciprocal boolean, deleted_at timestamptz, publishes_id uuid, published_in_id uuid
      )
      """)

      for {intent, reciprocal, deleted_at} <- [
            {seat, false, nil},
            {price, true, nil},
            {unflagged, nil, nil},
            {removed, false, DateTime.utc_now()}
          ] do
        repo().query!(
          "INSERT INTO vf_proposed_intent (id, reciprocal, deleted_at, publishes_id, published_in_id) VALUES ($1, $2, $3, $4, $5)",
          [
            Ecto.UUID.bingenerate(),
            reciprocal,
            deleted_at,
            Needle.ULID.dump!(intent.id),
            Needle.ULID.dump!(proposal.id)
          ]
        )
      end

      assert [] = Publishes.publishes(proposal)

      ValueFlows.Proposal.Publishes.Migrations.copy_from_proposed_intent()
      # running it again changes nothing
      ValueFlows.Proposal.Publishes.Migrations.copy_from_proposed_intent()

      assert ids(Publishes.publishes(proposal)) == ids([seat, unflagged])
      assert ids(Publishes.reciprocal(proposal)) == [price.id]
    end
  end
end
