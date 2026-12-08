defmodule ValueFlows.Planning.FulfillsTest do
  # `fulfills` is a plain link from an economic event to a commitment it fulfills, stored in `vf_fulfills`
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # the boundary check classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.Planning.Fulfills

  defp create_commitment(user, attrs \\ %{}) do
    {:ok, commitment} =
      ValueFlows.Planning.Commitment.Commitments.create(
        user,
        Map.merge(%{action: "produce", has_point_in_time: nil}, attrs)
      )

    commitment
  end

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()

  test "an event is linked to commitments, and each side lists the other" do
    user = fake_agent!()
    commitment_a = create_commitment(user)
    commitment_b = create_commitment(user)
    event_a = fake_economic_event!(user, %{has_point_in_time: nil})
    event_b = fake_economic_event!(user, %{has_point_in_time: nil})

    assert {:ok, _} = Fulfills.link(user, event_a, commitment_a)
    assert {:ok, _} = Fulfills.link(user, event_a, commitment_b)
    assert {:ok, _} = Fulfills.link(user, event_b, commitment_a)

    assert ids(Fulfills.fulfills(event_a)) == ids([commitment_a, commitment_b])
    assert ids(Fulfills.fulfills(event_b)) == [commitment_a.id]
    assert ids(Fulfills.fulfilled_by(commitment_a)) == ids([event_a, event_b])
    assert ids(Fulfills.fulfilled_by(commitment_b)) == [event_a.id]
  end

  test "the same link twice is stored once" do
    user = fake_agent!()
    commitment = create_commitment(user)
    event = fake_economic_event!(user, %{has_point_in_time: nil})

    assert {:ok, _} = Fulfills.link(user, event, commitment)
    assert {:ok, _} = Fulfills.link(user, event, commitment)

    assert 1 ==
             repo().one(
               from(l in "vf_fulfills",
                 where: l.commitment_id == type(^commitment.id, Needle.ULID),
                 select: count()
               )
             )
  end

  test "replace makes the given commitments the only ones, nil leaves them, and an unknown commitment is refused" do
    user = fake_agent!()
    commitment_a = create_commitment(user)
    commitment_b = create_commitment(user)
    event = fake_economic_event!(user, %{has_point_in_time: nil})
    assert {:ok, _} = Fulfills.link(user, event, commitment_a)

    assert {:ok, _} = Fulfills.replace(user, event, [commitment_b.id])
    assert ids(Fulfills.fulfills(event)) == [commitment_b.id]

    assert {:ok, _} = Fulfills.replace(user, event, nil)
    assert ids(Fulfills.fulfills(event)) == [commitment_b.id]

    assert {:error, :not_found} = Fulfills.replace(user, event, [Needle.UID.generate()])
    assert ids(Fulfills.fulfills(event)) == [commitment_b.id]

    assert {:ok, _} = Fulfills.replace(user, event, [])
    assert [] = Fulfills.fulfills(event)
  end

  test "a user who may not update the event cannot link it, and the provider can" do
    creator = fake_agent!()
    provider = fake_agent!()
    stranger = fake_agent!()
    commitment = create_commitment(creator)
    event = fake_economic_event!(creator, %{provider: provider.id, has_point_in_time: nil})

    assert {:error, _} = Fulfills.link(stranger, event, commitment)
    assert [] = Fulfills.fulfills(event)

    assert {:ok, _} = Fulfills.link(provider, event, commitment)
    assert ids(Fulfills.fulfills(event)) == [commitment.id]
  end

  test "the user only gets the commitments they may read" do
    creator = fake_agent!()
    other = fake_agent!()
    # the commitment and the first event are private, the second event is public
    commitment = create_commitment(creator)
    private_event = fake_economic_event!(creator, %{has_point_in_time: nil})

    public_event =
      fake_economic_event!(creator, %{has_point_in_time: nil, to_boundaries: "public"})

    assert {:ok, _} = Fulfills.link(creator, private_event, commitment)
    assert {:ok, _} = Fulfills.link(creator, public_event, commitment)

    assert ids(Fulfills.fulfills(public_event, user: creator)) == [commitment.id]
    assert [] = Fulfills.fulfills(public_event, user: other)

    assert ids(Fulfills.fulfilled_by(commitment, user: creator)) ==
             ids([private_event, public_event])

    assert ids(Fulfills.fulfilled_by(commitment, user: other)) == [public_event.id]
  end
end
