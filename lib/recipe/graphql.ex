# SPDX-License-Identifier: AGPL-3.0-only
if Application.compile_env(:bonfire_api_graphql, :modularity) != :disabled do
  defmodule ValueFlows.Recipe.GraphQL do
    @moduledoc "The GraphQL resolvers of recipes, recipe processes, recipe flows and recipe exchanges. The lists a recipe, a recipe process or a recipe exchange has (what it includes, its inputs, outputs and clauses) are batched: one query for all the parents of a page."

    import Bonfire.Common.Config, only: [repo: 0]
    import Absinthe.Resolution.Helpers, only: [batch: 3]

    alias Bonfire.API.GraphQL
    alias Bonfire.API.GraphQL.Fields
    alias Bonfire.API.GraphQL.ResolveField

    alias ValueFlows.Recipes
    alias ValueFlows.RecipeProcesses
    alias ValueFlows.RecipeFlows
    alias ValueFlows.RecipeExchanges

    ## queries

    def recipe(%{id: id}, info), do: resolve(:fetch_recipe, id, info)
    def recipe_process(%{id: id}, info), do: resolve(:fetch_recipe_process, id, info)
    def recipe_flow(%{id: id}, info), do: resolve(:fetch_recipe_flow, id, info)
    def recipe_exchange(%{id: id}, info), do: resolve(:fetch_recipe_exchange, id, info)

    defp resolve(fetcher, id, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: fetcher,
        context: id,
        info: info
      })
    end

    @doc "Resolves the `recipes` Relay connection: one query per page, plus a count only when `pageInfo.totalCount` is requested. Only recipes the user may see are listed and counted."
    def recipes_connection(args, info),
      do: connection(ValueFlows.Recipe.Queries, ValueFlows.Recipe, args, info)

    @doc "Resolves the `recipeProcesses` Relay connection, as `recipes_connection/2`."
    def recipe_processes_connection(args, info),
      do: connection(ValueFlows.RecipeProcess.Queries, ValueFlows.RecipeProcess, args, info)

    @doc "Resolves the `recipeFlows` Relay connection, as `recipes_connection/2`."
    def recipe_flows_connection(args, info),
      do: connection(ValueFlows.RecipeFlow.Queries, ValueFlows.RecipeFlow, args, info)

    @doc "Resolves the `recipeExchanges` Relay connection, as `recipes_connection/2`."
    def recipe_exchanges_connection(args, info),
      do: connection(ValueFlows.RecipeExchange.Queries, ValueFlows.RecipeExchange, args, info)

    defp connection(queries, schema, args, info) do
      query = queries.query(schema, [:default, user: GraphQL.current_user(info)])
      Bonfire.API.GraphQL.Pagination.connection_paginate_with_count(query, args, info)
    end

    ## mutations

    def create_recipe(%{recipe: attrs}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, recipe} <- Recipes.create(user, attrs) do
        {:ok, %{recipe: recipe}}
      end
    end

    def update_recipe(%{recipe: %{id: id} = changes}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, recipe} <- recipe(%{id: id}, info),
             {:ok, recipe} <- Recipes.update(recipe, Map.delete(changes, :id), current_user: user) do
          {:ok, %{recipe: recipe}}
        end
      end)
    end

    def delete_recipe(%{id: id}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, recipe} <- recipe(%{id: id}, info),
           {:ok, _} <- Recipes.soft_delete(recipe, user) do
        {:ok, true}
      end
    end

    def create_recipe_process(%{recipe_process: attrs}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, uploads} <-
               Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, attrs, info),
             {:ok, process} <- RecipeProcesses.create(user, Map.merge(attrs, uploads)) do
          {:ok, %{recipe_process: process}}
        end
      end)
    end

    def update_recipe_process(%{recipe_process: %{id: id} = changes}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, process} <- recipe_process(%{id: id}, info),
             {:ok, process} <-
               RecipeProcesses.update(process, Map.delete(changes, :id),
                 current_user: user,
                 upload: &Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, &1, info)
               ) do
          {:ok, %{recipe_process: process}}
        end
      end)
    end

    def delete_recipe_process(%{id: id}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, process} <- recipe_process(%{id: id}, info),
           {:ok, _} <- RecipeProcesses.soft_delete(process, user) do
        {:ok, true}
      end
    end

    def create_recipe_flow(%{recipe_flow: attrs}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, flow} <- RecipeFlows.create(user, attrs) do
        {:ok, %{recipe_flow: flow}}
      end
    end

    def update_recipe_flow(%{recipe_flow: %{id: id} = changes}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, flow} <- recipe_flow(%{id: id}, info),
             {:ok, flow} <-
               RecipeFlows.update(flow, Map.delete(changes, :id), current_user: user) do
          {:ok, %{recipe_flow: flow}}
        end
      end)
    end

    def delete_recipe_flow(%{id: id}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, flow} <- recipe_flow(%{id: id}, info),
           {:ok, _} <- RecipeFlows.soft_delete(flow, user) do
        {:ok, true}
      end
    end

    def create_recipe_exchange(%{recipe_exchange: attrs}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, exchange} <- RecipeExchanges.create(user, attrs) do
        {:ok, %{recipe_exchange: exchange}}
      end
    end

    def update_recipe_exchange(%{recipe_exchange: %{id: id} = changes}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, exchange} <- recipe_exchange(%{id: id}, info),
             {:ok, exchange} <-
               RecipeExchanges.update(exchange, Map.delete(changes, :id), current_user: user) do
          {:ok, %{recipe_exchange: exchange}}
        end
      end)
    end

    def delete_recipe_exchange(%{id: id}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, exchange} <- recipe_exchange(%{id: id}, info),
           {:ok, _} <- RecipeExchanges.soft_delete(exchange, user) do
        {:ok, true}
      end
    end

    ## edges

    @doc "The resource specification a recipe makes."
    def primary_output_edge(%{primary_output_id: id} = recipe, _, _) when is_binary(id),
      do: {:ok, repo().preload(recipe, :primary_output).primary_output}

    def primary_output_edge(_, _, _), do: {:ok, nil}

    @doc "The process specification a recipe process conforms to."
    def process_conforms_to_edge(%{process_conforms_to_id: id} = process, _, _)
        when is_binary(id),
        do: {:ok, repo().preload(process, :process_conforms_to).process_conforms_to}

    def process_conforms_to_edge(_, _, _), do: {:ok, nil}

    @doc "The planned duration of a recipe process."
    def has_duration_edge(%{has_duration_id: id} = process, _, _) when is_binary(id),
      do: {:ok, repo().preload(process, has_duration: [:unit]).has_duration}

    def has_duration_edge(_, _, _), do: {:ok, nil}

    @doc "The recipe process a recipe flow is the input of, if the current user may read it. Batched with the other recipe process links: one query for all the recipe flows of a page."
    def recipe_input_of_edge(%{recipe_input_of_id: id}, _, info) when is_binary(id),
      do: batched_link(:recipe_process, id, info)

    def recipe_input_of_edge(_, _, _), do: {:ok, nil}

    @doc "The recipe process a recipe flow is the output of, if the current user may read it. Batched with the other recipe process links: one query for all the recipe flows of a page."
    def recipe_output_of_edge(%{recipe_output_of_id: id}, _, info) when is_binary(id),
      do: batched_link(:recipe_process, id, info)

    def recipe_output_of_edge(_, _, _), do: {:ok, nil}

    @doc "The recipe exchange a recipe flow is a clause of, if the current user may read it. Batched with the other recipe exchange links: one query for all the recipe flows of a page."
    def recipe_clause_of_edge(%{recipe_clause_of_id: id}, _, info) when is_binary(id),
      do: batched_link(:recipe_exchange, id, info)

    def recipe_clause_of_edge(_, _, _), do: {:ok, nil}

    @doc "The recipe exchange a recipe flow is a reciprocal clause of, if the current user may read it. Batched with the other recipe exchange links: one query for all the recipe flows of a page."
    def recipe_reciprocal_clause_of_edge(%{recipe_reciprocal_clause_of_id: id}, _, info)
        when is_binary(id),
        do: batched_link(:recipe_exchange, id, info)

    def recipe_reciprocal_clause_of_edge(_, _, _), do: {:ok, nil}

    # the links of a page to recipe processes (or to recipe exchanges) share one batch, whichever link they are; a link the user may not read is nil
    defp batched_link(kind, id, info) do
      batch(
        {__MODULE__, :fetch_edge, {kind, GraphQL.current_user(info)}},
        id,
        Fields.getter(id, nil)
      )
    end

    @doc "The recipe processes a recipe includes that the current user may read. Batched: one query for all the recipes of a page."
    def recipe_includes_edge(%{id: id}, _, info),
      do: batched_edge(:recipe_includes, id, info)

    @doc "The recipe flows that are inputs of a recipe process. Batched: one query for all the recipe processes of a page."
    def has_recipe_input_edge(%{id: id}, _, info),
      do: batched_edge(:has_recipe_input, id, info)

    @doc "The recipe flows that are outputs of a recipe process. Batched: one query for all the recipe processes of a page."
    def has_recipe_output_edge(%{id: id}, _, info),
      do: batched_edge(:has_recipe_output, id, info)

    @doc "The recipe flows that are clauses of a recipe exchange. Batched: one query for all the recipe exchanges of a page."
    def recipe_stipulates_edge(%{id: id}, _, info),
      do: batched_edge(:recipe_stipulates, id, info)

    @doc "The recipe flows that are reciprocal clauses of a recipe exchange. Batched: one query for all the recipe exchanges of a page."
    def recipe_stipulates_reciprocal_edge(%{id: id}, _, info),
      do: batched_edge(:recipe_stipulates_reciprocal, id, info)

    # parents asking for the same edge as the same user share one batch
    defp batched_edge(kind, id, info) do
      batch(
        {__MODULE__, :fetch_edge, {kind, GraphQL.current_user(info)}},
        id,
        Fields.getter(id, [])
      )
    end

    ## fetchers

    @doc "Fetches an edge of several parents in one query, grouped by the parent's id."
    def fetch_edge({kind, current_user}, ids), do: edge_fields(kind, current_user, ids)

    defp edge_fields(:recipe_includes, current_user, ids),
      do: %Fields{data: Recipes.includes_by_recipe(ids, user: current_user)}

    defp edge_fields(:recipe_process, current_user, ids),
      do: linked_fields(RecipeProcesses, current_user, ids)

    defp edge_fields(:recipe_exchange, current_user, ids),
      do: linked_fields(RecipeExchanges, current_user, ids)

    defp edge_fields(:has_recipe_input, current_user, ids),
      do: flow_fields(& &1.recipe_input_of_id, :recipe_input_of_id, current_user, ids)

    defp edge_fields(:has_recipe_output, current_user, ids),
      do: flow_fields(& &1.recipe_output_of_id, :recipe_output_of_id, current_user, ids)

    defp edge_fields(:recipe_stipulates, current_user, ids),
      do: flow_fields(& &1.recipe_clause_of_id, :recipe_clause_of_id, current_user, ids)

    defp edge_fields(:recipe_stipulates_reciprocal, current_user, ids),
      do:
        flow_fields(
          & &1.recipe_reciprocal_clause_of_id,
          :recipe_reciprocal_clause_of_id,
          current_user,
          ids
        )

    defp linked_fields(context, current_user, ids) do
      {:ok, found} = context.many([:default, {:user, current_user}, {:id, Enum.uniq(ids)}])
      Fields.new(found, & &1.id)
    end

    defp flow_fields(group_fn, link, current_user, ids) do
      {:ok, fields} = RecipeFlows.fields(group_fn, [:default, {:user, current_user}, {link, ids}])
      fields
    end

    def fetch_recipe(info, id), do: Recipes.one(id: id, user: GraphQL.current_user(info))

    def fetch_recipe_process(info, id),
      do: RecipeProcesses.one(id: id, user: GraphQL.current_user(info))

    def fetch_recipe_flow(info, id), do: RecipeFlows.one(id: id, user: GraphQL.current_user(info))

    def fetch_recipe_exchange(info, id),
      do: RecipeExchanges.one(id: id, user: GraphQL.current_user(info))
  end
end
