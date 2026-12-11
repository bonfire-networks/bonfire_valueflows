defmodule ValueFlows.PrivateRecordsTest do
  # an economic event or a commitment created with the "private" boundary preset is readable by its creator only
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.Planning.Commitment.Commitments

  defp create_event(user, boundaries) do
    fake_economic_event!(user, %{has_point_in_time: nil, to_boundaries: boundaries})
  end

  defp create_commitment(user, boundaries) do
    {:ok, commitment} =
      Commitments.create(user, %{
        action: "produce",
        has_point_in_time: nil,
        to_boundaries: boundaries
      })

    commitment
  end

  defp read_event(id, user), do: EconomicEvents.one(id: id, user: user)
  defp read_commitment(id, user), do: Commitments.by_id(id, user)

  describe "economic event" do
    test "created with the public preset is readable by another user (control)" do
      creator = fake_agent!()
      other = fake_agent!()
      event = create_event(creator, "public")

      assert {:ok, _} = read_event(event.id, other)
    end

    test "created with no to_boundaries is not readable by another user" do
      creator = fake_agent!()
      other = fake_agent!()
      event = create_event(creator, nil)

      assert {:error, :not_found} = read_event(event.id, other)
    end

    test "created with no to_boundaries is readable by its creator" do
      creator = fake_agent!()
      event = create_event(creator, nil)

      assert {:ok, _} = read_event(event.id, creator)
    end

    test "its creator's own setting for events overrides the config's private default" do
      creator = fake_agent!()
      other = fake_agent!()

      {:ok, _} =
        Bonfire.Common.Settings.put(
          [ValueFlows.EconomicEvent, :default_boundary_preset],
          "public",
          current_user: creator,
          scope: :user
        )

      creator = repo().maybe_preload(creator, :settings, force: true)
      event = create_event(creator, nil)

      assert {:ok, _} = read_event(event.id, other)
    end

    test "the config entry for events decides the default" do
      Process.put(
        [:bonfire_valueflows, ValueFlows.EconomicEvent, :default_boundary_preset],
        "public"
      )

      creator = fake_agent!()
      other = fake_agent!()
      event = create_event(creator, nil)

      assert {:ok, _} = read_event(event.id, other)
    end

    test "created with the private preset is readable by its creator" do
      creator = fake_agent!()
      event = create_event(creator, "private")

      assert {:ok, _} = read_event(event.id, creator)
    end

    test "created with the private preset is not readable by another user" do
      creator = fake_agent!()
      other = fake_agent!()
      event = create_event(creator, "private")

      assert {:error, :not_found} = read_event(event.id, other)
    end

    # TODO: assert that a private event is not queued for federation, with the default preset as the control that it is queued. This waits on ValueFlows' outgoing federation being re-enabled: until then nothing is queued for either preset.
  end

  describe "commitment" do
    test "created with the public preset is readable by another user (control)" do
      creator = fake_agent!()
      other = fake_agent!()
      commitment = create_commitment(creator, "public")

      assert {:ok, _} = read_commitment(commitment.id, other)
    end

    test "created with no to_boundaries is not readable by another user" do
      creator = fake_agent!()
      other = fake_agent!()
      commitment = create_commitment(creator, nil)

      assert {:error, :not_found} = read_commitment(commitment.id, other)
    end

    test "created with the private preset is readable by its creator" do
      creator = fake_agent!()
      commitment = create_commitment(creator, "private")

      assert {:ok, _} = read_commitment(commitment.id, creator)
    end

    test "created with the private preset is not readable by another user" do
      creator = fake_agent!()
      other = fake_agent!()
      commitment = create_commitment(creator, "private")

      assert {:error, :not_found} = read_commitment(commitment.id, other)
    end

    # TODO: assert that a private commitment is not queued for federation, with the default preset as the control that it is queued. This waits on ValueFlows' outgoing federation being re-enabled.
  end

  describe "types that stay public by default" do
    test "a proposal created with no to_boundaries is readable by another user (control)" do
      creator = fake_agent!()
      other = fake_agent!()
      proposal = fake_proposal!(creator)

      assert {:ok, _} = ValueFlows.Proposal.Proposals.one(id: proposal.id, user: other)
    end

    # checked on the preset picked, not on who can read the result: `:local` and `:public` read the same for a local reader, and a non-public proposal cannot be created in a test yet (the feed fan-out classifies its author as local or remote from an object that has no `:peered` loaded)
    test "a proposal created with no to_boundaries ignores its creator's general default preset but follows their per-type setting" do
      creator = fake_agent!()
      proposal = fake_proposal!(creator)

      assert "public" ==
               ValueFlows.Util.prepare_opts_and_maybe_set_boundaries(creator, proposal,
                 editing: true
               )[:boundary]

      {:ok, _} =
        Bonfire.Common.Settings.put([:bonfire_boundaries, :default_boundary_preset], :local,
          current_user: creator,
          scope: :user
        )

      creator = repo().maybe_preload(creator, :settings, force: true)

      assert "public" ==
               ValueFlows.Util.prepare_opts_and_maybe_set_boundaries(creator, proposal,
                 editing: true
               )[:boundary]

      {:ok, _} =
        Bonfire.Common.Settings.put(
          [ValueFlows.Proposal, :default_boundary_preset],
          "local",
          current_user: creator,
          scope: :user
        )

      creator = repo().maybe_preload(creator, :settings, force: true)

      assert "local" ==
               ValueFlows.Util.prepare_opts_and_maybe_set_boundaries(creator, proposal,
                 editing: true
               )[:boundary]
    end

    test "an intent created with no to_boundaries is readable by another user (control)" do
      creator = fake_agent!()
      other = fake_agent!()
      intent = fake_intent!(creator)

      assert {:ok, _} = ValueFlows.Planning.Intent.Intents.by_id(intent.id, other)
    end
  end
end
