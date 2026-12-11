defmodule ValueFlows.RecipeGraphQLTest do
  # recipes, recipe processes, recipe flows and recipe exchanges through the GraphQL API: created, read back, updated and deleted under the boundaries, linked to each other, listed as Relay connections
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import Bonfire.Common.Simulation
  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]
  import ValueFlows.Test.Faking

  alias ValueFlows.Recipes
  alias ValueFlows.RecipeProcesses
  alias ValueFlows.RecipeFlows
  alias ValueFlows.RecipeExchanges

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  defp create_process(user, attrs \\ %{}) do
    {:ok, process} = RecipeProcesses.create(user, Map.merge(%{name: "Bake"}, attrs))
    process
  end

  defp create_flow(user, attrs \\ %{}) do
    {:ok, flow} = RecipeFlows.create(user, Map.merge(%{action: "consume"}, attrs))
    flow
  end

  defp create_exchange(user, attrs \\ %{}) do
    {:ok, exchange} = RecipeExchanges.create(user, Map.merge(%{name: "Sale"}, attrs))
    exchange
  end

  defp create_recipe(user, attrs \\ %{}) do
    {:ok, recipe} = Recipes.create(user, Map.merge(%{name: "Bread"}, attrs))
    recipe
  end

  defp gql_ids(objects), do: objects |> Enum.map(& &1["id"]) |> Enum.sort()

  defp post(user, query, variables \\ %{}),
    do: gql_post_200(user_conn(user), %{query: query, variables: variables})

  describe "Recipe" do
    @create """
    mutation test($recipe: RecipeCreateParams!) {
      createRecipe(recipe: $recipe) { recipe { id name note primaryOutput { id } recipeIncludes { id } } }
    }
    """

    @update """
    mutation test($recipe: RecipeUpdateParams!) {
      updateRecipe(recipe: $recipe) { recipe { id name recipeIncludes { id } } }
    }
    """

    @read """
    query test($id: ID) {
      recipe(id: $id) { id name note primaryOutput { id } recipeIncludes { id } }
    }
    """

    test "creates a recipe with a primary output and the processes it includes, and reads them back" do
      user = fake_agent!()
      output = fake_resource_specification!(user)
      first = create_process(user, %{name: "Mix"})
      second = create_process(user, %{name: "Bake"})

      assert %{"data" => %{"createRecipe" => %{"recipe" => created}}} =
               post(user, @create, %{
                 recipe: %{
                   name: "Bread",
                   note: "Sourdough",
                   primaryOutput: output.id,
                   recipeIncludes: [first.id, second.id]
                 }
               })

      assert %{"id" => id, "name" => "Bread", "note" => "Sourdough"} = created
      assert created["primaryOutput"]["id"] == output.id
      assert gql_ids(created["recipeIncludes"]) == Enum.sort([first.id, second.id])

      assert %{"data" => %{"recipe" => read}} = post(user, @read, %{id: id})
      assert read["id"] == id
      assert read["primaryOutput"]["id"] == output.id
      assert gql_ids(read["recipeIncludes"]) == Enum.sort([first.id, second.id])
    end

    test "updates a recipe and replaces what it includes, only for a user who may edit it" do
      user = fake_agent!()
      other = fake_agent!()
      first = create_process(user, %{name: "Mix"})
      second = create_process(user, %{name: "Bake"})
      recipe = create_recipe(user, %{recipe_includes: [first.id]})

      assert %{"data" => %{"updateRecipe" => %{"recipe" => updated}}} =
               post(user, @update, %{
                 recipe: %{id: recipe.id, name: "Rye bread", recipeIncludes: [second.id]}
               })

      assert updated["name"] == "Rye bread"
      assert gql_ids(updated["recipeIncludes"]) == [second.id]

      assert %{"errors" => [_ | _]} =
               post(other, @update, %{recipe: %{id: recipe.id, name: "Mine now"}})

      assert {:ok, %{name: "Rye bread"}} = Recipes.one(id: recipe.id, user: user)
    end

    test "deletes a recipe, only for a user who may delete it" do
      user = fake_agent!()
      other = fake_agent!()
      recipe = create_recipe(user)
      delete = "mutation test($id: ID!) { deleteRecipe(id: $id) }"

      assert %{"errors" => [_ | _]} = post(other, delete, %{id: recipe.id})
      assert {:ok, _} = Recipes.one(id: recipe.id, user: user)
      assert %{"data" => %{"deleteRecipe" => true}} = post(user, delete, %{id: recipe.id})
      assert {:error, :not_found} = Recipes.one(id: recipe.id, user: user)
    end

    test "pages through the user's recipes and counts them, and another user's private recipe is neither listed nor counted" do
      user = fake_agent!()
      other = fake_agent!()
      mine = some(5, fn -> create_recipe(user) end)
      hidden = create_recipe(other, %{to_boundaries: "private"})

      conn = user_conn(user)
      assert_connection_paging(conn, "recipes", Enum.map(mine, & &1.id))
      refute hidden.id in connection_node_ids(fetch_connection(conn, "recipes", %{first: 20}))
    end

    test "each recipe of a page lists its own processes, and the queries do not grow with the recipes" do
      user = fake_agent!()

      recipes =
        for _ <- 1..3 do
          process = create_process(user)
          {create_recipe(user, %{recipe_includes: [process.id]}), process}
        end

      query = """
      query test($first: Int) {
        recipes(first: $first) { edges { node { id recipeIncludes { id } } } }
      }
      """

      run = fn first ->
        assert %{"data" => %{"recipes" => %{"edges" => edges}}} =
                 post(user, query, %{first: first})

        Map.new(edges, fn %{"node" => node} -> {node["id"], node} end)
      end

      {nodes, many} = Bonfire.Common.Testing.count_queries(fn -> run.(3) end)

      for {recipe, process} <- recipes do
        assert gql_ids(nodes[recipe.id]["recipeIncludes"]) == [process.id]
      end

      {_, one} = Bonfire.Common.Testing.count_queries(fn -> run.(1) end)
      assert many == one, "3 recipes took #{many} queries, 1 recipe took #{one}"
    end
  end

  describe "RecipeProcess" do
    @create_process """
    mutation test($recipeProcess: RecipeProcessCreateParams) {
      createRecipeProcess(recipeProcess: $recipeProcess) {
        recipeProcess { id name note image hasDuration { hasNumericalValue hasUnit { id } } processConformsTo { id } }
      }
    }
    """

    @update_process """
    mutation test($recipeProcess: RecipeProcessUpdateParams) {
      updateRecipeProcess(recipeProcess: $recipeProcess) {
        recipeProcess { id name processConformsTo { id } }
      }
    }
    """

    test "creates a recipe process with a duration, a specification and an image URL, and reads them back" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      spec = fake_process_specification!(user)

      assert %{"data" => %{"createRecipeProcess" => %{"recipeProcess" => created}}} =
               post(user, @create_process, %{
                 recipeProcess: %{
                   name: "Bake",
                   note: "Hot oven",
                   processConformsTo: spec.id,
                   hasDuration: %{hasNumericalValue: 2, hasUnit: unit.id},
                   image: "https://via.placeholder.com/150.png"
                 }
               })

      assert %{"id" => id, "name" => "Bake", "note" => "Hot oven"} = created
      assert created["processConformsTo"]["id"] == spec.id
      # a Decimal is serialised as a string
      assert created["hasDuration"]["hasNumericalValue"] == "2"
      assert created["hasDuration"]["hasUnit"]["id"] == unit.id
      assert created["image"] |> String.split_at(-4) |> elem(1) == ".png"

      assert %{"data" => %{"recipeProcess" => %{"id" => ^id, "name" => "Bake"}}} =
               post(user, "query test($id: ID) { recipeProcess(id: $id) { id name } }", %{id: id})
    end

    test "creates a recipe process without a process specification" do
      user = fake_agent!()

      assert %{"data" => %{"createRecipeProcess" => %{"recipeProcess" => created}}} =
               post(user, @create_process, %{recipeProcess: %{name: "Bake"}})

      assert %{"id" => _, "name" => "Bake", "processConformsTo" => nil} = created
    end

    test "an update changes the name and leaves processConformsTo as it was, and another user can't update" do
      user = fake_agent!()
      other = fake_agent!()
      spec = fake_process_specification!(user)
      process = create_process(user, %{process_conforms_to: spec.id})

      assert %{"data" => %{"updateRecipeProcess" => %{"recipeProcess" => updated}}} =
               post(user, @update_process, %{recipeProcess: %{id: process.id, name: "Roast"}})

      assert updated["name"] == "Roast"
      assert updated["processConformsTo"]["id"] == spec.id

      assert %{"errors" => [_ | _]} =
               post(other, @update_process, %{recipeProcess: %{id: process.id, name: "Mine"}})
    end

    test "deletes a recipe process, only for a user who may delete it" do
      user = fake_agent!()
      other = fake_agent!()
      process = create_process(user)
      delete = "mutation test($id: ID!) { deleteRecipeProcess(id: $id) }"

      assert %{"errors" => [_ | _]} = post(other, delete, %{id: process.id})
      assert %{"data" => %{"deleteRecipeProcess" => true}} = post(user, delete, %{id: process.id})
      assert {:error, :not_found} = RecipeProcesses.one(id: process.id, user: user)
    end

    test "pages through the user's recipe processes and counts them" do
      user = fake_agent!()
      mine = some(5, fn -> create_process(user) end)
      assert_connection_paging(user_conn(user), "recipeProcesses", Enum.map(mine, & &1.id))
    end
  end

  describe "RecipeFlow" do
    @create_flow """
    mutation test($recipeFlow: RecipeFlowCreateParams) {
      createRecipeFlow(recipeFlow: $recipeFlow) {
        recipeFlow {
          id note state
          action { id }
          resourceQuantity { hasNumericalValue hasUnit { id } }
          effortQuantity { hasNumericalValue hasUnit { id } }
          resourceConformsTo { id }
          stage { id }
          recipeInputOf { id }
          recipeOutputOf { id }
          recipeClauseOf { id }
          recipeReciprocalClauseOf { id }
        }
      }
    }
    """

    test "creates a recipe flow with an action, measures, a resource specification, a stage and its links, and reads them back" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      resource_spec = fake_resource_specification!(user)
      stage = fake_process_specification!(user)
      process = create_process(user)
      exchange = create_exchange(user)

      assert %{"data" => %{"createRecipeFlow" => %{"recipeFlow" => flow}}} =
               post(user, @create_flow, %{
                 recipeFlow: %{
                   action: "consume",
                   note: "Flour",
                   state: "pass",
                   stage: stage.id,
                   resourceConformsTo: resource_spec.id,
                   resourceQuantity: %{hasNumericalValue: 3, hasUnit: unit.id},
                   effortQuantity: %{hasNumericalValue: 1, hasUnit: unit.id},
                   recipeInputOf: process.id,
                   recipeClauseOf: exchange.id,
                   recipeReciprocalClauseOf: exchange.id
                 }
               })

      assert %{"action" => %{"id" => "consume"}, "note" => "Flour", "state" => "pass"} = flow
      assert flow["resourceConformsTo"]["id"] == resource_spec.id
      assert flow["stage"]["id"] == stage.id
      # a Decimal is serialised as a string
      assert flow["resourceQuantity"]["hasNumericalValue"] == "3"
      assert flow["resourceQuantity"]["hasUnit"]["id"] == unit.id
      assert flow["effortQuantity"]["hasNumericalValue"] == "1"
      assert flow["recipeInputOf"]["id"] == process.id
      assert flow["recipeOutputOf"] == nil
      assert flow["recipeClauseOf"]["id"] == exchange.id
      assert flow["recipeReciprocalClauseOf"]["id"] == exchange.id
    end

    test "a flow that is the input of one recipe process and the output of another reads back both ways" do
      user = fake_agent!()
      mix = create_process(user, %{name: "Mix"})
      bake = create_process(user, %{name: "Bake"})
      flour = create_flow(user, %{recipe_input_of: mix.id})

      dough =
        create_flow(user, %{action: "produce", recipe_output_of: mix.id, recipe_input_of: bake.id})

      loaf = create_flow(user, %{action: "produce", recipe_output_of: bake.id})

      query = """
      query test($id: ID) {
        recipeProcess(id: $id) { hasRecipeInput { id } hasRecipeOutput { id } }
      }
      """

      assert %{"data" => %{"recipeProcess" => mixing}} = post(user, query, %{id: mix.id})
      assert gql_ids(mixing["hasRecipeInput"]) == [flour.id]
      assert gql_ids(mixing["hasRecipeOutput"]) == [dough.id]

      assert %{"data" => %{"recipeProcess" => baking}} = post(user, query, %{id: bake.id})
      assert gql_ids(baking["hasRecipeInput"]) == [dough.id]
      assert gql_ids(baking["hasRecipeOutput"]) == [loaf.id]

      assert %{"data" => %{"recipeFlow" => read}} =
               post(
                 user,
                 "query test($id: ID) { recipeFlow(id: $id) { recipeInputOf { id } recipeOutputOf { id } } }",
                 %{id: dough.id}
               )

      assert read["recipeInputOf"]["id"] == bake.id
      assert read["recipeOutputOf"]["id"] == mix.id
    end

    test "an update changes the state and the links, only for a user who may edit it" do
      user = fake_agent!()
      other = fake_agent!()
      process = create_process(user)
      flow = create_flow(user, %{state: "pass"})

      update = """
      mutation test($recipeFlow: RecipeFlowUpdateParams) {
        updateRecipeFlow(recipeFlow: $recipeFlow) { recipeFlow { id state recipeOutputOf { id } } }
      }
      """

      assert %{"data" => %{"updateRecipeFlow" => %{"recipeFlow" => updated}}} =
               post(user, update, %{
                 recipeFlow: %{id: flow.id, state: "fail", recipeOutputOf: process.id}
               })

      assert updated["state"] == "fail"
      assert updated["recipeOutputOf"]["id"] == process.id

      assert %{"errors" => [_ | _]} =
               post(other, update, %{recipeFlow: %{id: flow.id, state: "pass"}})
    end

    test "deletes a recipe flow, only for a user who may delete it" do
      user = fake_agent!()
      other = fake_agent!()
      flow = create_flow(user)
      delete = "mutation test($id: ID!) { deleteRecipeFlow(id: $id) }"

      assert %{"errors" => [_ | _]} = post(other, delete, %{id: flow.id})
      assert %{"data" => %{"deleteRecipeFlow" => true}} = post(user, delete, %{id: flow.id})
      assert {:error, :not_found} = RecipeFlows.one(id: flow.id, user: user)
    end

    test "pages through the user's recipe flows and counts them" do
      user = fake_agent!()
      mine = some(5, fn -> create_flow(user) end)
      assert_connection_paging(user_conn(user), "recipeFlows", Enum.map(mine, & &1.id))
    end

    test "each recipe flow of a page has its own process and exchange links, and the queries do not grow with the flows" do
      user = fake_agent!()

      flows =
        for _ <- 1..3 do
          input_of = create_process(user)
          output_of = create_process(user)
          clause_of = create_exchange(user)
          reciprocal_clause_of = create_exchange(user)

          flow =
            create_flow(user, %{
              recipe_input_of: input_of.id,
              recipe_output_of: output_of.id,
              recipe_clause_of: clause_of.id,
              recipe_reciprocal_clause_of: reciprocal_clause_of.id
            })

          {flow, input_of, output_of, clause_of, reciprocal_clause_of}
        end

      query = """
      query test($first: Int) {
        recipeFlows(first: $first) {
          edges {
            node {
              id
              recipeInputOf { id }
              recipeOutputOf { id }
              recipeClauseOf { id }
              recipeReciprocalClauseOf { id }
            }
          }
        }
      }
      """

      run = fn first ->
        assert %{"data" => %{"recipeFlows" => %{"edges" => edges}}} =
                 post(user, query, %{first: first})

        Map.new(edges, fn %{"node" => node} -> {node["id"], node} end)
      end

      {nodes, many} = Bonfire.Common.Testing.count_queries(fn -> run.(3) end)

      for {flow, input_of, output_of, clause_of, reciprocal_clause_of} <- flows do
        assert nodes[flow.id]["recipeInputOf"]["id"] == input_of.id
        assert nodes[flow.id]["recipeOutputOf"]["id"] == output_of.id
        assert nodes[flow.id]["recipeClauseOf"]["id"] == clause_of.id
        assert nodes[flow.id]["recipeReciprocalClauseOf"]["id"] == reciprocal_clause_of.id
      end

      {_, one} = Bonfire.Common.Testing.count_queries(fn -> run.(1) end)
      assert many == one, "3 flows took #{many} queries, 1 flow took #{one}"
    end

    test "each recipe process of a page lists its own flows, and the queries do not grow with the processes" do
      user = fake_agent!()

      processes =
        for _ <- 1..3 do
          process = create_process(user)

          {process, create_flow(user, %{recipe_input_of: process.id}),
           create_flow(user, %{action: "produce", recipe_output_of: process.id})}
        end

      query = """
      query test($first: Int) {
        recipeProcesses(first: $first) {
          edges { node { id hasRecipeInput { id } hasRecipeOutput { id } } }
        }
      }
      """

      run = fn first ->
        assert %{"data" => %{"recipeProcesses" => %{"edges" => edges}}} =
                 post(user, query, %{first: first})

        Map.new(edges, fn %{"node" => node} -> {node["id"], node} end)
      end

      {nodes, many} = Bonfire.Common.Testing.count_queries(fn -> run.(3) end)

      for {process, input, output} <- processes do
        assert gql_ids(nodes[process.id]["hasRecipeInput"]) == [input.id]
        assert gql_ids(nodes[process.id]["hasRecipeOutput"]) == [output.id]
      end

      {_, one} = Bonfire.Common.Testing.count_queries(fn -> run.(1) end)
      assert many == one, "3 processes took #{many} queries, 1 process took #{one}"
    end
  end

  describe "RecipeExchange" do
    test "creates, reads, updates and deletes a recipe exchange, only for a user who may" do
      user = fake_agent!()
      other = fake_agent!()

      create = """
      mutation test($recipeExchange: RecipeExchangeCreateParams) {
        createRecipeExchange(recipeExchange: $recipeExchange) { recipeExchange { id name note } }
      }
      """

      update = """
      mutation test($recipeExchange: RecipeExchangeUpdateParams) {
        updateRecipeExchange(recipeExchange: $recipeExchange) { recipeExchange { id name } }
      }
      """

      delete = "mutation test($id: ID!) { deleteRecipeExchange(id: $id) }"

      assert %{
               "data" => %{
                 "createRecipeExchange" => %{"recipeExchange" => %{"id" => id} = created}
               }
             } =
               post(user, create, %{recipeExchange: %{name: "Sale", note: "Goods for money"}})

      assert created["name"] == "Sale"

      assert %{"data" => %{"recipeExchange" => %{"note" => "Goods for money"}}} =
               post(user, "query test($id: ID) { recipeExchange(id: $id) { id note } }", %{id: id})

      assert %{"data" => %{"updateRecipeExchange" => %{"recipeExchange" => %{"name" => "Swap"}}}} =
               post(user, update, %{recipeExchange: %{id: id, name: "Swap"}})

      assert %{"errors" => [_ | _]} =
               post(other, update, %{recipeExchange: %{id: id, name: "Mine"}})

      assert %{"errors" => [_ | _]} = post(other, delete, %{id: id})
      assert %{"data" => %{"deleteRecipeExchange" => true}} = post(user, delete, %{id: id})
      assert {:error, :not_found} = RecipeExchanges.one(id: id, user: user)
    end

    test "the flows that are its clauses and reciprocal clauses read back" do
      user = fake_agent!()
      exchange = create_exchange(user)
      goods = create_flow(user, %{action: "transfer", recipe_clause_of: exchange.id})
      payment = create_flow(user, %{action: "transfer", recipe_reciprocal_clause_of: exchange.id})

      assert %{"data" => %{"recipeExchange" => read}} =
               post(
                 user,
                 """
                 query test($id: ID) {
                   recipeExchange(id: $id) { recipeStipulates { id } recipeStipulatesReciprocal { id } }
                 }
                 """,
                 %{id: exchange.id}
               )

      assert gql_ids(read["recipeStipulates"]) == [goods.id]
      assert gql_ids(read["recipeStipulatesReciprocal"]) == [payment.id]
    end

    test "pages through the user's recipe exchanges and counts them" do
      user = fake_agent!()
      mine = some(5, fn -> create_exchange(user) end)
      assert_connection_paging(user_conn(user), "recipeExchanges", Enum.map(mine, & &1.id))
    end
  end

  describe "RecipeResource" do
    test "is not in the schema: the recipe resource queries, mutations and the flow's recipeFlowResource are unknown" do
      user = fake_agent!()

      for query <- [
            "query test { recipeResource(id: \"x\") { id } }",
            "query test { recipeResources { id } }",
            "mutation test { deleteRecipeResource(id: \"x\") }",
            "query test { recipeFlows { edges { node { recipeFlowResource { id } } } } }"
          ] do
        assert %{"errors" => [_ | _]} = post(user, query)
      end
    end
  end
end
