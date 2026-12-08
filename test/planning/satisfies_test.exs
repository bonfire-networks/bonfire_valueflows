defmodule ValueFlows.Planning.SatisfiesTest do
  # `satisfies` is a plain link from a commitment or an economic event to an intent, stored in `vf_satisfies`
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # the boundary check classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.Planning.Satisfies

  defp create_commitment(user) do
    {:ok, commitment} =
      ValueFlows.Planning.Commitment.Commitments.create(user, %{
        action: "produce",
        has_point_in_time: nil
      })

    commitment
  end

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()

  test "a commitment and an event are linked to intents, and each side lists the other" do
    user = fake_agent!()
    commitment = create_commitment(user)
    event = fake_economic_event!(user, %{has_point_in_time: nil})
    intent_a = fake_intent!(user)
    intent_b = fake_intent!(user)

    assert {:ok, _} = Satisfies.link(user, commitment, intent_a)
    assert {:ok, _} = Satisfies.link(user, commitment, intent_b)
    assert {:ok, _} = Satisfies.link(user, event, intent_a)

    assert ids(Satisfies.satisfies(commitment)) == ids([intent_a, intent_b])
    assert ids(Satisfies.satisfies(event)) == [intent_a.id]
    assert ids(Satisfies.satisfied_by(intent_a)) == ids([commitment, event])
    assert ids(Satisfies.satisfied_by(intent_b)) == [commitment.id]
  end

  test "the same link twice is stored once" do
    user = fake_agent!()
    commitment = create_commitment(user)
    intent = fake_intent!(user)

    assert {:ok, _} = Satisfies.link(user, commitment, intent)
    assert {:ok, _} = Satisfies.link(user, commitment, intent)

    assert [_] = Satisfies.satisfies(commitment)

    assert 1 ==
             repo().one(
               from(l in "vf_satisfies",
                 where: l.intent_id == type(^intent.id, Needle.ULID),
                 select: count()
               )
             )
  end

  test "a user who may not edit the commitment cannot link it" do
    creator = fake_agent!()
    other = fake_agent!()
    commitment = create_commitment(creator)
    intent = fake_intent!(creator)

    assert {:error, :not_permitted} = Satisfies.link(other, commitment, intent)
    assert [] = Satisfies.satisfies(commitment)

    # control
    assert {:ok, _} = Satisfies.link(creator, commitment, intent)
    assert [_] = Satisfies.satisfies(commitment)
  end

  test "the receiver of an event, with no right to edit it, can link it, and an unrelated user cannot" do
    creator = fake_agent!()
    receiver = fake_agent!()
    stranger = fake_agent!()

    event =
      fake_economic_event!(creator, %{
        provider: creator.id,
        receiver: receiver.id,
        has_point_in_time: nil
      })

    intent = fake_intent!(creator)
    refute Bonfire.Boundaries.can?(receiver, :edit, event)

    assert {:error, :not_permitted} = Satisfies.link(stranger, event, intent)
    assert [] = Satisfies.satisfies(event)

    assert {:ok, _} = Satisfies.link(receiver, event, intent)
    assert ids(Satisfies.satisfies(event)) == [intent.id]
  end

  test "replace swaps a satisfier's links for the given intents, and nil leaves them" do
    user = fake_agent!()
    commitment = create_commitment(user)
    intent_a = fake_intent!(user)
    intent_b = fake_intent!(user)
    other_commitment = create_commitment(user)

    assert {:ok, _} = Satisfies.link(user, commitment, intent_a)
    assert {:ok, _} = Satisfies.link(user, other_commitment, intent_a)

    assert {:ok, _} = Satisfies.replace(user, commitment, [intent_b.id])
    assert ids(Satisfies.satisfies(commitment)) == [intent_b.id]
    # another satisfier's links are not touched
    assert ids(Satisfies.satisfies(other_commitment)) == [intent_a.id]

    assert {:ok, _} = Satisfies.replace(user, commitment, [intent_a.id, intent_b.id, intent_b.id])
    assert ids(Satisfies.satisfies(commitment)) == ids([intent_a, intent_b])

    assert {:ok, _} = Satisfies.replace(user, commitment, nil)
    assert ids(Satisfies.satisfies(commitment)) == ids([intent_a, intent_b])

    assert {:ok, _} = Satisfies.replace(user, commitment, [])
    assert [] = Satisfies.satisfies(commitment)
  end

  test "replace is refused for a user who may not edit the satisfier, and for an unknown intent" do
    creator = fake_agent!()
    other = fake_agent!()
    commitment = create_commitment(creator)
    intent_a = fake_intent!(creator)
    intent_b = fake_intent!(creator)
    assert {:ok, _} = Satisfies.link(creator, commitment, intent_a)

    assert {:error, :not_permitted} = Satisfies.replace(other, commitment, [intent_b.id])
    assert ids(Satisfies.satisfies(commitment)) == [intent_a.id]

    assert {:error, :not_found} =
             Satisfies.replace(creator, commitment, [intent_b.id, Needle.UID.generate()])

    assert ids(Satisfies.satisfies(commitment)) == [intent_a.id]

    # control
    assert {:ok, _} = Satisfies.replace(creator, commitment, [intent_b.id])
    assert ids(Satisfies.satisfies(commitment)) == [intent_b.id]
  end

  test "satisfies and satisfiers list only what the viewer may read" do
    creator = fake_agent!()
    other = fake_agent!()
    # private by default
    commitment = create_commitment(creator)
    intent = fake_intent!(creator)
    assert {:ok, _} = Satisfies.link(creator, commitment, intent)

    assert ids(Satisfies.satisfiers(intent, creator)) == [commitment.id]
    assert [] = Satisfies.satisfiers(intent, other)
  end

  test "the data step moves the two ids of existing satisfaction rows into the new table" do
    user = fake_agent!()
    commitment = create_commitment(user)
    intent = fake_intent!(user)

    # a temporary table in the old shape, as the real one is dropped once the data step has run: it shadows the real one for this test's connection and goes with the sandbox transaction
    repo().query!(
      "CREATE TEMPORARY TABLE vf_satisfaction (id uuid, satisfies_id uuid, satisfied_by_id uuid)"
    )

    repo().query!(
      "INSERT INTO vf_satisfaction (id, satisfies_id, satisfied_by_id) VALUES ($1, $2, $3)",
      [
        Ecto.UUID.bingenerate(),
        Needle.ULID.dump!(intent.id),
        Needle.ULID.dump!(commitment.id)
      ]
    )

    assert [] = Satisfies.satisfies(commitment)

    ValueFlows.Planning.Satisfies.Migrations.copy_from_satisfaction()
    # running it again changes nothing
    ValueFlows.Planning.Satisfies.Migrations.copy_from_satisfaction()

    assert ids(Satisfies.satisfies(commitment)) == [intent.id]
    assert ids(Satisfies.satisfied_by(intent)) == [commitment.id]
  end
end
