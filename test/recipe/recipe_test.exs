defmodule ValueFlows.RecipeTest do
  # recipes, recipe processes, recipe flows and recipe exchanges through their contexts: created, read, updated and deleted under the boundaries, and linked to each other
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  alias ValueFlows.Recipes
  alias ValueFlows.RecipeProcesses
  alias ValueFlows.RecipeFlows
  alias ValueFlows.RecipeExchanges

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  defp create_process(user, attrs \\ %{}) do
    spec = fake_process_specification!(user)

    {:ok, process} =
      RecipeProcesses.create(
        user,
        Map.merge(%{name: "Bake", process_conforms_to: spec.id}, attrs)
      )

    process
  end

  defp create_flow(user, attrs \\ %{}) do
    {:ok, flow} = RecipeFlows.create(user, Map.merge(%{action: "consume"}, attrs))
    flow
  end

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()

  describe "Recipes" do
    test "creates a recipe with a name, a note, a primary output and the processes it includes, and reads them back" do
      user = fake_agent!()
      output = fake_resource_specification!(user)
      first = create_process(user, %{name: "Mix"})
      second = create_process(user, %{name: "Bake"})

      assert {:ok, recipe} =
               Recipes.create(user, %{
                 name: "Bread",
                 note: "Sourdough",
                 primary_output: output.id,
                 recipe_includes: [first.id, second.id]
               })

      assert {:ok, read} = Recipes.one(id: recipe.id, user: user)
      assert read.name == "Bread"
      assert read.note == "Sourdough"
      assert read.primary_output_id == output.id
      assert read.creator_id == user.id

      assert {:ok, included} = Recipes.includes(read, user: user)
      assert ids(included) == ids([first, second])
    end

    test "a recipe without a name is refused" do
      assert {:error, %Ecto.Changeset{}} = Recipes.create(fake_agent!(), %{note: "No name"})
    end

    test "a user who may edit a recipe updates it and replaces the processes it includes, another doesn't" do
      user = fake_agent!()
      other = fake_agent!()
      first = create_process(user, %{name: "Mix"})
      second = create_process(user, %{name: "Bake"})
      {:ok, recipe} = Recipes.create(user, %{name: "Bread", recipe_includes: [first.id]})

      assert {:ok, updated} =
               Recipes.update(recipe, %{name: "Rye bread", recipe_includes: [second.id]},
                 current_user: user
               )

      assert updated.name == "Rye bread"
      assert {:ok, [included]} = Recipes.includes(updated, user: user)
      assert included.id == second.id

      assert {:error, :not_permitted} =
               Recipes.update(recipe, %{name: "Mine now"}, current_user: other)

      assert {:ok, %{name: "Rye bread"}} = Recipes.one(id: recipe.id, user: user)
    end

    test "an update without recipe_includes leaves the included processes as they are" do
      user = fake_agent!()
      process = create_process(user)
      {:ok, recipe} = Recipes.create(user, %{name: "Bread", recipe_includes: [process.id]})

      assert {:ok, _} = Recipes.update(recipe, %{note: "Changed"}, current_user: user)
      assert {:ok, [included]} = Recipes.includes(recipe, user: user)
      assert included.id == process.id
    end

    test "a user who may delete a recipe deletes it, another doesn't" do
      user = fake_agent!()
      other = fake_agent!()
      {:ok, recipe} = Recipes.create(user, %{name: "Bread"})

      assert {:error, :not_permitted} = Recipes.soft_delete(recipe, other)
      assert {:ok, _} = Recipes.soft_delete(recipe, user)
      assert {:error, :not_found} = Recipes.one(id: recipe.id, user: user)
    end

    test "lists the recipes the user may read" do
      user = fake_agent!()
      other = fake_agent!()
      {:ok, mine} = Recipes.create(user, %{name: "Bread", to_boundaries: "public"})
      {:ok, hidden} = Recipes.create(other, %{name: "Secret", to_boundaries: "private"})

      assert {:ok, listed} = Recipes.many([:default, user: user])
      assert mine.id in ids(listed)
      refute hidden.id in ids(listed)
    end
  end

  describe "RecipeProcesses" do
    test "creates a recipe process with a duration, a specification and a note, and reads them back" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      spec = fake_process_specification!(user)

      assert {:ok, process} =
               RecipeProcesses.create(user, %{
                 name: "Bake",
                 note: "Hot oven",
                 process_conforms_to: spec.id,
                 has_duration: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id})
               })

      assert {:ok, read} = RecipeProcesses.one(id: process.id, user: user)
      read = repo().preload(read, has_duration: :unit)

      assert read.name == "Bake"
      assert read.note == "Hot oven"
      assert read.process_conforms_to_id == spec.id
      assert read.has_duration_id
      assert read.has_duration.unit.id == unit.id
    end

    test "updates and deletes, for a user who may and not for another" do
      user = fake_agent!()
      other = fake_agent!()
      process = create_process(user)

      assert {:ok, %{name: "Roast"}} =
               RecipeProcesses.update(process, %{name: "Roast"}, current_user: user)

      assert {:error, :not_permitted} =
               RecipeProcesses.update(process, %{name: "Mine"}, current_user: other)

      assert {:error, :not_permitted} = RecipeProcesses.soft_delete(process, other)
      assert {:ok, _} = RecipeProcesses.soft_delete(process, user)
      assert {:error, :not_found} = RecipeProcesses.one(id: process.id, user: user)
    end

    test "a deleted process is no longer included in a recipe" do
      user = fake_agent!()
      process = create_process(user)
      {:ok, recipe} = Recipes.create(user, %{name: "Bread", recipe_includes: [process.id]})

      assert {:ok, _} = RecipeProcesses.soft_delete(process, user)
      assert {:ok, []} = Recipes.includes(recipe, user: user)
    end
  end

  describe "RecipeFlows" do
    test "creates a recipe flow with an action, quantities, a resource specification, a stage and a state, and reads them back" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource_spec = fake_resource_specification!(user)
      stage = fake_process_specification!(user)

      assert {:ok, flow} =
               RecipeFlows.create(user, %{
                 action: "consume",
                 note: "Flour",
                 state: "pass",
                 stage: stage.id,
                 resource_conforms_to: resource_spec.id,
                 resource_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id}),
                 effort_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id})
               })

      assert {:ok, read} = RecipeFlows.one(id: flow.id, user: user)
      read = repo().preload(read, resource_quantity: :unit, effort_quantity: :unit)

      assert read.action_id == "consume"
      assert read.note == "Flour"
      assert read.state == "pass"
      assert read.stage_id == stage.id
      assert read.resource_conforms_to_id == resource_spec.id
      assert read.resource_quantity.unit.id == unit.id
      assert read.effort_quantity.unit.id == unit.id
    end

    test "a flow without an action is refused" do
      assert {:error, %Ecto.Changeset{}} = RecipeFlows.create(fake_agent!(), %{note: "No action"})
    end

    test "a flow is the input of one recipe process and the output of another, read back both ways" do
      user = fake_agent!()
      mix = create_process(user, %{name: "Mix"})
      bake = create_process(user, %{name: "Bake"})

      dough =
        create_flow(user, %{action: "produce", recipe_output_of: mix.id, recipe_input_of: bake.id})

      flour = create_flow(user, %{recipe_input_of: mix.id})
      loaf = create_flow(user, %{action: "produce", recipe_output_of: bake.id})

      assert dough.recipe_input_of_id == bake.id
      assert dough.recipe_output_of_id == mix.id

      assert {:ok, mix_inputs} =
               RecipeFlows.many([:default, user: user, recipe_input_of_id: mix.id])

      assert ids(mix_inputs) == [flour.id]

      assert {:ok, bake_inputs} =
               RecipeFlows.many([:default, user: user, recipe_input_of_id: bake.id])

      assert ids(bake_inputs) == [dough.id]

      assert {:ok, mix_outputs} =
               RecipeFlows.many([:default, user: user, recipe_output_of_id: mix.id])

      assert ids(mix_outputs) == [dough.id]

      assert {:ok, bake_outputs} =
               RecipeFlows.many([:default, user: user, recipe_output_of_id: bake.id])

      assert ids(bake_outputs) == [loaf.id]
    end

    test "a flow is the clause and another the reciprocal clause of a recipe exchange" do
      user = fake_agent!()
      {:ok, exchange} = RecipeExchanges.create(user, %{name: "Sale"})
      goods = create_flow(user, %{action: "transfer", recipe_clause_of: exchange.id})
      payment = create_flow(user, %{action: "transfer", recipe_reciprocal_clause_of: exchange.id})

      assert goods.recipe_clause_of_id == exchange.id
      assert payment.recipe_reciprocal_clause_of_id == exchange.id

      assert {:ok, [clause]} =
               RecipeFlows.many([:default, user: user, recipe_clause_of_id: exchange.id])

      assert clause.id == goods.id

      assert {:ok, [reciprocal]} =
               RecipeFlows.many([
                 :default,
                 user: user,
                 recipe_reciprocal_clause_of_id: exchange.id
               ])

      assert reciprocal.id == payment.id
    end

    test "updates and deletes, for a user who may and not for another" do
      user = fake_agent!()
      other = fake_agent!()
      flow = create_flow(user)

      assert {:ok, %{state: "fail"}} =
               RecipeFlows.update(flow, %{state: "fail"}, current_user: user)

      assert {:error, :not_permitted} =
               RecipeFlows.update(flow, %{state: "pass"}, current_user: other)

      assert {:error, :not_permitted} = RecipeFlows.soft_delete(flow, other)
      assert {:ok, _} = RecipeFlows.soft_delete(flow, user)
      assert {:error, :not_found} = RecipeFlows.one(id: flow.id, user: user)
    end
  end

  describe "RecipeExchanges" do
    test "creates, reads, updates and deletes a recipe exchange" do
      user = fake_agent!()
      other = fake_agent!()

      assert {:ok, exchange} =
               RecipeExchanges.create(user, %{name: "Sale", note: "Goods for money"})

      assert {:ok, %{name: "Sale", note: "Goods for money"}} =
               RecipeExchanges.one(id: exchange.id, user: user)

      assert {:ok, %{name: "Swap"}} =
               RecipeExchanges.update(exchange, %{name: "Swap"}, current_user: user)

      assert {:error, :not_permitted} =
               RecipeExchanges.update(exchange, %{name: "Mine"}, current_user: other)

      assert {:error, :not_permitted} = RecipeExchanges.soft_delete(exchange, other)
      assert {:ok, _} = RecipeExchanges.soft_delete(exchange, user)
      assert {:error, :not_found} = RecipeExchanges.one(id: exchange.id, user: user)
    end

    test "a recipe exchange without a name is refused" do
      assert {:error, %Ecto.Changeset{}} =
               RecipeExchanges.create(fake_agent!(), %{note: "No name"})
    end
  end
end
