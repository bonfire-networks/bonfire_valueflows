defmodule ValueFlows.Claim.SettlesTest do
  # `settles` is a plain link from an economic event to a claim it settles, stored in `vf_settles`
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # the boundary check classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.Claim.Settles

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()

  test "an event is linked to claims, and each side lists the other" do
    user = fake_agent!()
    claim_a = fake_claim!(user)
    claim_b = fake_claim!(user)
    event_a = fake_economic_event!(user, %{has_point_in_time: nil})
    event_b = fake_economic_event!(user, %{has_point_in_time: nil})

    assert {:ok, _} = Settles.link(user, event_a, claim_a)
    assert {:ok, _} = Settles.link(user, event_a, claim_b)
    assert {:ok, _} = Settles.link(user, event_b, claim_a)

    assert ids(Settles.settles(event_a)) == ids([claim_a, claim_b])
    assert ids(Settles.settles(event_b)) == [claim_a.id]
    assert ids(Settles.settled_by(claim_a)) == ids([event_a, event_b])
    assert ids(Settles.settled_by(claim_b)) == [event_a.id]
  end

  test "the same link twice is stored once" do
    user = fake_agent!()
    claim = fake_claim!(user)
    event = fake_economic_event!(user, %{has_point_in_time: nil})

    assert {:ok, _} = Settles.link(user, event, claim)
    assert {:ok, _} = Settles.link(user, event, claim)

    assert 1 ==
             repo().one(
               from(l in "vf_settles",
                 where: l.claim_id == type(^claim.id, Needle.ULID),
                 select: count()
               )
             )
  end

  test "replace makes the given claims the only ones, nil leaves them, and an unknown claim is refused" do
    user = fake_agent!()
    claim_a = fake_claim!(user)
    claim_b = fake_claim!(user)
    event = fake_economic_event!(user, %{has_point_in_time: nil})
    assert {:ok, _} = Settles.link(user, event, claim_a)

    assert {:ok, _} = Settles.replace(user, event, [claim_b.id])
    assert ids(Settles.settles(event)) == [claim_b.id]

    assert {:ok, :unchanged} = Settles.replace(user, event, nil)
    assert ids(Settles.settles(event)) == [claim_b.id]

    assert {:error, :not_found} = Settles.replace(user, event, [Needle.UID.generate()])
    assert ids(Settles.settles(event)) == [claim_b.id]

    assert {:ok, _} = Settles.replace(user, event, [])
    assert [] = Settles.settles(event)
  end

  test "a user who may not update the event cannot link it" do
    creator = fake_agent!()
    stranger = fake_agent!()
    claim = fake_claim!(creator)
    event = fake_economic_event!(creator, %{has_point_in_time: nil, to_boundaries: "public"})

    assert {:error, _} = Settles.link(stranger, event, claim)
    assert [] = Settles.settles(event)

    # control
    assert {:ok, _} = Settles.link(creator, event, claim)
    assert ids(Settles.settles(event)) == [claim.id]
  end
end
