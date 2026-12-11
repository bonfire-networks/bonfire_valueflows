defmodule ValueFlows.PlanTest do
  # a plan has a name, a note and a due date, groups processes, commitments and intents that are `plannedWithin` it and commitments that are the `independentDemandOf` it, and is private unless its creator chooses otherwise
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]
  import ValueFlows.Test.Faking

  alias ValueFlows.Plans
  alias ValueFlows.Planning.Commitment.Commitments
  alias ValueFlows.Planning.Intent.Intents
  alias ValueFlows.Process.Processes

  defp in_plan(context, plan, user) do
    {:ok, objects} = context.many([:default, user: user, planned_within_id: plan.id])
    objects
  end

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  defp create_plan(user, attrs \\ %{}) do
    {:ok, plan} = Plans.create(user, Map.merge(%{name: "Spring sowing"}, attrs))
    plan
  end

  defp fake_commitment!(user, attrs) do
    {:ok, commitment} =
      Commitments.create(user, Map.merge(%{action: "work", has_point_in_time: nil}, attrs))

    commitment
  end

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()

  describe "context" do
    test "creates a plan with a name, a note and a due date, and reads it back" do
      user = fake_agent!()
      due = DateTime.utc_now() |> DateTime.add(86_400) |> DateTime.truncate(:microsecond)

      assert {:ok, plan} = Plans.create(user, %{name: "Spring sowing", note: "Seeds", due: due})
      assert {:ok, read} = Plans.one(id: plan.id, user: user)
      assert read.name == "Spring sowing"
      assert read.note == "Seeds"
      assert DateTime.compare(read.due, due) == :eq
      assert read.creator_id == user.id
    end

    test "a plan without a name is refused" do
      assert {:error, %Ecto.Changeset{}} = Plans.create(fake_agent!(), %{note: "No name"})
    end

    test "is private by default, and public when its creator says so" do
      user = fake_agent!()
      other = fake_agent!()
      private = create_plan(user)
      public = create_plan(user, %{to_boundaries: "public"})

      assert {:ok, _} = Plans.one(id: private.id, user: user)
      assert {:error, :not_found} = Plans.one(id: private.id, user: other)
      assert {:ok, _} = Plans.one(id: public.id, user: other)
    end

    test "update changes the name, for a user who may edit it and not for another" do
      user = fake_agent!()
      other = fake_agent!()
      plan = create_plan(user)

      assert {:error, :not_permitted} =
               Plans.update(plan, %{name: "Mine now"}, current_user: other)

      assert {:ok, updated} = Plans.update(plan, %{name: "Autumn sowing"}, current_user: user)
      assert updated.name == "Autumn sowing"
      assert {:ok, %{name: "Autumn sowing"}} = Plans.one(id: plan.id, user: user)
    end

    test "delete removes the plan for a user who may delete it and not for another" do
      user = fake_agent!()
      other = fake_agent!()
      plan = create_plan(user)

      assert {:error, :not_permitted} = Plans.soft_delete(plan, other)
      assert {:ok, _} = Plans.one(id: plan.id, user: user)

      assert {:ok, _} = Plans.soft_delete(plan, user)
      assert {:error, :not_found} = Plans.one(id: plan.id, user: user)
    end

    test "a process, a commitment and an intent planned within the plan are listed by it, and read their plan back" do
      user = fake_agent!()
      plan = create_plan(user)
      other_plan = create_plan(user)

      process = fake_process!(user, %{planned_within: plan.id})
      elsewhere = fake_process!(user, %{planned_within: other_plan.id})
      unplanned = fake_process!(user)
      commitment = fake_commitment!(user, %{planned_within: plan.id})
      intent = fake_intent!(user, %{planned_within: plan.id})

      assert process.planned_within_id == plan.id
      assert commitment.planned_within_id == plan.id
      assert intent.planned_within_id == plan.id

      assert ids(in_plan(Processes, plan, user)) == [process.id]
      assert ids(in_plan(Commitments, plan, user)) == [commitment.id]
      assert ids(in_plan(Intents, plan, user)) == [intent.id]

      # control: the other plan and the unplanned process are not in this plan
      refute elsewhere.id in ids(in_plan(Processes, plan, user))
      refute unplanned.id in ids(in_plan(Processes, plan, user))
      assert ids(in_plan(Processes, other_plan, user)) == [elsewhere.id]
    end

    test "a commitment that is the independent demand of the plan is listed by it" do
      user = fake_agent!()
      plan = create_plan(user)
      demand = fake_commitment!(user, %{independent_demand_of: plan.id})
      _other = fake_commitment!(user, %{planned_within: plan.id})

      assert demand.independent_demand_of_id == plan.id

      assert {:ok, demands} =
               Commitments.many([:default, user: user, independent_demand_of_id: plan.id])

      assert ids(demands) == [demand.id]
    end

    test "an update moves a process to another plan" do
      user = fake_agent!()
      plan = create_plan(user)
      other_plan = create_plan(user)
      process = fake_process!(user, %{planned_within: plan.id})

      assert {:ok, moved} =
               ValueFlows.Process.Processes.update(process, %{planned_within: other_plan.id},
                 current_user: user
               )

      assert moved.planned_within_id == other_plan.id
      assert ids(in_plan(Processes, plan, user)) == []
      assert ids(in_plan(Processes, other_plan, user)) == [process.id]
    end

    test "lists the plans an agent created, narrowed by a search string" do
      user = fake_agent!()
      other = fake_agent!()
      sowing = create_plan(user, %{name: "Spring sowing"})
      harvest = create_plan(user, %{name: "Autumn harvest"})
      _theirs = create_plan(other)

      assert {:ok, mine} = Plans.many([:default, user: user, creator_id: user.id])
      assert ids(mine) == ids([sowing, harvest])

      assert {:ok, found} =
               Plans.many([:default, user: user, creator_id: user.id, search: "sowing"])

      assert ids(found) == [sowing.id]
    end
  end

  describe "linking to a plan needs the right to edit it" do
    # a public plan can be read by anyone, so a refusal is about editing, not reading
    defp plans_for(user) do
      %{
        mine: create_plan(user, %{to_boundaries: "public"}),
        mine_too: create_plan(user, %{to_boundaries: "public"}),
        private: create_plan(user)
      }
    end

    test "a process links to a plan on create and update for a user who may edit the plan, not for another" do
      user = fake_agent!()
      other = fake_agent!()
      %{mine: plan, mine_too: plan2, private: private} = plans_for(user)

      assert {:ok, process} = Processes.create(user, process(%{planned_within: plan.id}))
      assert process.planned_within_id == plan.id

      assert {:ok, moved} =
               Processes.update(process, %{planned_within: plan2.id}, current_user: user)

      assert moved.planned_within_id == plan2.id

      for target <- [plan, private] do
        assert {:error, _} = Processes.create(other, process(%{planned_within: target.id}))
      end

      theirs = fake_process!(other)

      for target <- [plan, private] do
        assert {:error, _} =
                 Processes.update(theirs, %{planned_within: target.id}, current_user: other)
      end

      # control: an update that leaves the link alone still works for the other user
      assert {:ok, %{planned_within_id: nil}} =
               Processes.update(theirs, %{name: "Renamed"}, current_user: other)
    end

    test "a commitment links to a plan on create and update for a user who may edit the plan, not for another" do
      user = fake_agent!()
      other = fake_agent!()
      %{mine: plan, mine_too: plan2, private: private} = plans_for(user)

      for key <- [:planned_within, :independent_demand_of] do
        assert {:ok, comm} =
                 Commitments.create(
                   user,
                   %{action: "work", has_point_in_time: nil} |> Map.put(key, plan.id)
                 )

        assert {:ok, moved} = Commitments.update(user, comm, Map.put(%{}, key, plan2.id))
        assert Map.fetch!(moved, :"#{key}_id") == plan2.id

        for target <- [plan, private] do
          assert {:error, _} =
                   Commitments.create(
                     other,
                     %{action: "work", has_point_in_time: nil} |> Map.put(key, target.id)
                   )
        end

        theirs = fake_commitment!(other, %{})

        for target <- [plan, private] do
          assert {:error, _} = Commitments.update(other, theirs, Map.put(%{}, key, target.id))
        end
      end
    end

    test "an intent links to a plan on create and update for a user who may edit the plan, not for another" do
      user = fake_agent!()
      other = fake_agent!()
      %{mine: plan, mine_too: plan2, private: private} = plans_for(user)

      assert {:ok, intent} = Intents.create(user, intent(%{planned_within: plan.id}))
      assert intent.planned_within_id == plan.id

      assert {:ok, moved} = Intents.update(user, intent, %{planned_within: plan2.id})
      assert moved.planned_within_id == plan2.id

      for target <- [plan, private] do
        assert {:error, _} = Intents.create(other, intent(%{planned_within: target.id}))
      end

      theirs = fake_intent!(other)

      for target <- [plan, private] do
        assert {:error, _} = Intents.update(other, theirs, %{planned_within: target.id})
      end
    end
  end
end
