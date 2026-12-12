# SPDX-License-Identifier: AGPL-3.0-only
if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.Plan.GraphQL do
    import Bonfire.Common.Config, only: [repo: 0]

    alias Bonfire.API.GraphQL
    alias Bonfire.API.GraphQL.ResolveField
    alias Bonfire.API.GraphQL.Fields

    import Absinthe.Resolution.Helpers, only: [batch: 3]

    alias ValueFlows.Plans
    alias ValueFlows.Util.QueryFilters

    ## resolvers

    def plan(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_plan,
        context: id,
        info: info
      })
    end

    @doc "Resolves the `plans` Relay connection: one query per page, plus a count only when `pageInfo.totalCount` is requested. Only plans the user may see are listed and counted."
    def plans_connection(args, info) do
      query =
        ValueFlows.Plan.Queries.query(ValueFlows.Plan, [
          :default,
          user: GraphQL.current_user(info)
        ])

      Bonfire.API.GraphQL.Pagination.connection_paginate_with_count(query, args, info)
    end

    def create_plan(%{plan: attrs}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, plan} <- Plans.create(user, attrs) do
        {:ok, %{plan: plan}}
      end
    end

    def update_plan(%{plan: %{id: id} = changes}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, plan} <- plan(%{id: id}, info),
             {:ok, plan} <- Plans.update(plan, Map.delete(changes, :id), current_user: user) do
          {:ok, %{plan: plan}}
        end
      end)
    end

    def delete_plan(%{id: id}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, plan} <- plan(%{id: id}, info),
           {:ok, _} <- Plans.soft_delete(plan, user) do
        {:ok, true}
      end
    end

    @doc "The `plans` edge of an agent: the plans it created that the current user may read, narrowed by `AgentPlanFilterParams`, in SQL."
    def agent_plans(%{id: agent}, args, info) do
      current_user = GraphQL.current_user(info)

      Plans.many(
        [:default, user: current_user, creator_id: agent] ++
          QueryFilters.from_params(Map.get(args, :filter), current_user)
      )
    end

    def agent_plans(_, _, _), do: {:ok, nil}

    ## edges

    @doc "The plan a process, commitment or intent is `plannedWithin`, if the current user may read it. One query."
    def planned_within_edge(%{planned_within_id: id}, _, info) when is_binary(id),
      do: plan_edge(id, info)

    def planned_within_edge(_, _, _), do: {:ok, nil}

    @doc "The plan a commitment is the `independentDemandOf`, if the current user may read it. One query."
    def independent_demand_of_edge(%{independent_demand_of_id: id}, _, info) when is_binary(id),
      do: plan_edge(id, info)

    def independent_demand_of_edge(_, _, _), do: {:ok, nil}

    defp plan_edge(id, info) do
      case Plans.one(id: id, user: GraphQL.current_user(info)) do
        {:ok, plan} -> {:ok, plan}
        _ -> {:ok, nil}
      end
    end

    @doc "The processes planned within a plan that the current user may read, narrowed by `PlanProcessFilterParams`. Batched: one query for all the plans of a page."
    def processes_edge(%{id: id}, args, info),
      do: batched_edge(:processes, Map.get(args, :filter), id, info)

    @doc "The commitments planned within a plan that the current user may read. Batched: one query for all the plans of a page."
    def non_process_commitments_edge(%{id: id}, _, info),
      do: batched_edge(:non_process_commitments, nil, id, info)

    @doc "The intents planned within a plan that the current user may read. Batched: one query for all the plans of a page."
    def intents_edge(%{id: id}, _, info),
      do: batched_edge(:intents, nil, id, info)

    @doc "The commitments that are the independent demand of a plan that the current user may read. Batched: one query for all the plans of a page."
    def independent_demands_edge(%{id: id}, _, info),
      do: batched_edge(:independent_demands, nil, id, info)

    @doc "The processes, non-process commitments and intents planned within a plan that the current user may read. Batched: one query per kind for all the plans of a page."
    def plan_includes_edge(%{id: id}, _, info),
      do: batched_edge(:plan_includes, nil, id, info)

    # plans asking for the same edge with the same filter and user share one batch
    defp batched_edge(kind, filter, plan_id, info) do
      batch(
        {__MODULE__, :fetch_edge, {kind, filter, GraphQL.current_user(info)}},
        plan_id,
        Fields.getter(plan_id, [])
      )
    end

    ## fetchers

    @doc "Fetches an edge of several plans in one query, grouped by plan id."
    def fetch_edge({kind, filter, current_user}, plan_ids) do
      {:ok, fields} = fetch_edge_fields(kind, filter, current_user, plan_ids)
      fields
    end

    defp fetch_edge_fields(:plan_includes, _, current_user, plan_ids),
      do:
        {:ok,
         Fields.merge(
           for kind <- [:processes, :non_process_commitments, :intents] do
             {:ok, fields} = fetch_edge_fields(kind, nil, current_user, plan_ids)
             fields
           end
         )}

    defp fetch_edge_fields(:processes, filter, current_user, plan_ids),
      do:
        grouped(
          ValueFlows.Process.Processes,
          & &1.planned_within_id,
          [:default, user: current_user, planned_within_id: plan_ids] ++
            QueryFilters.from_params(filter, current_user)
        )

    defp fetch_edge_fields(:non_process_commitments, _, current_user, plan_ids),
      do:
        grouped(
          ValueFlows.Planning.Commitment.Commitments,
          & &1.planned_within_id,
          [:default, user: current_user, planned_within_id: plan_ids]
        )

    defp fetch_edge_fields(:intents, _, current_user, plan_ids),
      do:
        grouped(
          ValueFlows.Planning.Intent.Intents,
          & &1.planned_within_id,
          [:default, user: current_user, planned_within_id: plan_ids]
        )

    defp fetch_edge_fields(:independent_demands, _, current_user, plan_ids),
      do:
        grouped(
          ValueFlows.Planning.Commitment.Commitments,
          & &1.independent_demand_of_id,
          [:default, user: current_user, independent_demand_of_id: plan_ids]
        )

    # a plan has many of each, so they are grouped into lists
    defp grouped(context, group_fn, filters) do
      {:ok, items} = context.many(filters)
      {:ok, Fields.new_grouped(items, group_fn)}
    end

    def fetch_plan(info, id) do
      Plans.one(id: id, user: GraphQL.current_user(info))
    end
  end
end
