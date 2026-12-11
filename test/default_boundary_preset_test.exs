defmodule ValueFlows.DefaultBoundaryPresetTest do
  # the boundary preset a ValueFlows record gets when its creator picks none: private, unless the type opts in to public in config
  use Bonfire.ValueFlows.DataCase, async: true

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  # `editing: true` makes the function return the chosen preset without setting boundaries
  defp preset(creator, thing, opts \\ []) do
    ValueFlows.Util.prepare_opts_and_maybe_set_boundaries(
      creator,
      thing,
      [editing: true] ++ opts
    )[:boundary]
  end

  defp with_general_default(creator, preset) do
    {:ok, _} =
      Bonfire.Common.Settings.put([:bonfire_boundaries, :default_boundary_preset], preset,
        current_user: creator,
        scope: :user
      )

    repo().maybe_preload(creator, :settings, force: true)
  end

  describe "a type with no config entry" do
    test "is private, whatever the creator's general default preset is" do
      creator = fake_agent!() |> with_general_default(:public)

      assert "private" == preset(creator, %ValueFlows.EconomicResource{})
      assert "private" == preset(creator, %ValueFlows.Process{})
    end

    test "is private with the creator's general default preset set to local" do
      creator = fake_agent!() |> with_general_default(:local)

      assert "private" == preset(creator, %ValueFlows.EconomicResource{})
    end
  end

  describe "creating a private record" do
    test "works for a creator whose peered info is not loaded" do
      creator = Bonfire.Me.Fake.fake_user!()

      creator =
        put_in(creator.character.peered, %Bonfire.Data.Identity.Character{}.peered)

      refute Ecto.assoc_loaded?(creator.character.peered)

      assert {:ok, process} =
               ValueFlows.Process.Processes.create(creator, %{
                 name: "bare creator",
                 to_boundaries: "private"
               })

      assert process.id
    end
  end

  describe "a type that opts in to public" do
    test "is public, even when the creator's general default preset is local" do
      creator = fake_agent!() |> with_general_default(:local)

      for type <- [
            ValueFlows.Planning.Intent,
            ValueFlows.Proposal,
            ValueFlows.Knowledge.ResourceSpecification,
            ValueFlows.Knowledge.ProcessSpecification,
            ValueFlows.Recipe,
            ValueFlows.RecipeExchange,
            ValueFlows.RecipeFlow,
            ValueFlows.RecipeProcess
          ] do
        assert {type, "public"} == {type, preset(creator, struct(type))}
      end
    end
  end

  describe "a type that was private by config" do
    test "is still private" do
      creator = fake_agent!() |> with_general_default(:public)

      for type <- [
            ValueFlows.EconomicEvent,
            ValueFlows.Planning.Commitment,
            ValueFlows.Agreement,
            ValueFlows.ProposalList,
            ValueFlows.AgreementBundle,
            ValueFlows.Plan
          ] do
        assert {type, "private"} == {type, preset(creator, struct(type))}
      end
    end
  end

  describe "overrides" do
    test "the creator's own setting for the type wins over the private fallback" do
      creator = fake_agent!()

      {:ok, _} =
        Bonfire.Common.Settings.put(
          [ValueFlows.EconomicResource, :default_boundary_preset],
          "public",
          current_user: creator,
          scope: :user
        )

      creator = repo().maybe_preload(creator, :settings, force: true)

      assert "public" == preset(creator, %ValueFlows.EconomicResource{})
    end

    test "the creator's own setting for the type wins over the config's public opt-in" do
      creator = fake_agent!()

      {:ok, _} =
        Bonfire.Common.Settings.put(
          [ValueFlows.Planning.Intent, :default_boundary_preset],
          "private",
          current_user: creator,
          scope: :user
        )

      creator = repo().maybe_preload(creator, :settings, force: true)

      assert "private" == preset(creator, %ValueFlows.Planning.Intent{})
    end

    test "the caller's to_boundaries wins over a private type" do
      creator = fake_agent!()

      assert "public" ==
               preset(creator, %ValueFlows.EconomicResource{}, attrs: %{to_boundaries: "public"})
    end

    test "the caller's to_boundaries wins over a public type" do
      creator = fake_agent!()

      assert "private" ==
               preset(creator, %ValueFlows.Planning.Intent{}, attrs: %{to_boundaries: "private"})
    end
  end
end
