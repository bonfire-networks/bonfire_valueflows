# SPDX-License-Identifier: AGPL-3.0-only
if Application.compile_env(:bonfire_api_graphql, :modularity) != :disabled do
  defmodule ValueFlows.Process.GraphQL do
    import Bonfire.Common.Config, only: [repo: 0]
    # TODO: don't use this
    use Bonfire.Common.Utils
    alias Bonfire.API.GraphQL

    alias Bonfire.API.GraphQL.ResolveField
    alias Bonfire.API.GraphQL.Fields
    import Absinthe.Resolution.Helpers, only: [batch: 3]
    alias Bonfire.API.GraphQL.ResolvePages
    alias Bonfire.API.GraphQL.FetchPage

    alias ValueFlows.Process
    alias ValueFlows.Process.Processes
    alias ValueFlows.Process.Queries
    alias ValueFlows.Util.QueryFilters

    ## resolvers

    def simulate(%{id: _id}, _) do
      {:ok, ValueFlows.Simulate.process()}
    end

    def simulate(_, _) do
      {:ok, Bonfire.Common.Simulation.some(1..5, &ValueFlows.Simulate.process/0)}
    end

    def process(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_process,
        context: id,
        info: info
      })
    end

    # TODO: unused since the `processesPages` field was replaced by the `processes` connection
    # def processes(page_opts, info) do
    #   ResolveRootPage.run(%ResolveRootPage{
    #     module: __MODULE__,
    #     fetcher: :fetch_processes,
    #     page_opts: page_opts,
    #     info: info,
    #     # popularity
    #     cursor_validators: [
    #       &(is_integer(&1) and &1 >= 0),
    #       &Needle.UID.cast/1
    #     ]
    #   })
    # end

    # TODO: unused since the `processes(start, limit)` list was replaced by the `processes` connection
    # def all_processes(_, _) do
    #   Processes.many([:default])
    # end

    @doc "Resolves the `processes` Relay connection, narrowed by vf-graphql's `filter` (`ProcessFilterParams`): one query per page, plus a count only when `pageInfo.totalCount` is requested. Only processes the user may see are listed and counted."
    def processes_connection(args, info) do
      current_user = GraphQL.current_user(info)

      Queries.query(
        Process,
        [:default, user: current_user] ++
          QueryFilters.from_params(Map.get(args, :filter), current_user)
      )
      |> GraphQL.Pagination.connection_paginate_with_count(args, info)
    end

    # TODO: unused since vf-graphql's `previous` and `next` replaced `track` and `trace` on a process
    # def track(process, attrs, info) do
    #   ResolveField.run(%ResolveField{
    #     module: __MODULE__,
    #     fetcher: :fetch_track_process,
    #     context: {process, attrs},
    #     info: info
    #   })
    # end
    #
    # def trace(process, attrs, info) do
    #   ResolveField.run(%ResolveField{
    #     module: __MODULE__,
    #     fetcher: :fetch_trace_process,
    #     context: {process, attrs},
    #     info: info
    #   })
    # end

    @doc "The economic events that are inputs of the process (one step back)."
    def previous(process, _, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_previous_process,
        context: process,
        info: info
      })
    end

    @doc "The economic events that are outputs of the process (one step forward)."
    def next(process, _, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_next_process,
        context: process,
        info: info
      })
    end

    # TODO: no GraphQL field uses this since the `processes` edge of an agent filters in SQL with `AgentProcessFilterParams`; its Bonfire-only params (`tag_ids`) have no vf-graphql filter
    def processes_filtered(page_opts, _ \\ nil) do
      # IO.inspect(processes_filtered: page_opts)
      processes_filter(page_opts, [])
    end

    # def processes_filtered(page_opts, _) do
    #   IO.inspect(unhandled_filtering: page_opts)
    #   all_processes(page_opts, nil)
    # end
    # TODO: support several filters combined, plus pagination on filtered queries

    defp processes_filter(%{agent: id} = page_opts, filters_acc) do
      processes_filter_next(:agent, [agent_id: id], page_opts, filters_acc)
    end

    defp processes_filter(%{in_scope_of: context_id} = page_opts, filters_acc) do
      processes_filter_next(
        :in_scope_of,
        [context_id: context_id],
        page_opts,
        filters_acc
      )
    end

    defp processes_filter(%{tag_ids: tag_ids} = page_opts, filters_acc) do
      processes_filter_next(
        :tag_ids,
        [tag_ids: tag_ids],
        page_opts,
        filters_acc
      )
    end

    defp processes_filter(
           _,
           filters_acc
         ) do
      # IO.inspect(filters_query: filters_acc)

      # finally, if there's no more known params to acumulate, query with the filters
      Processes.many(filters_acc)
    end

    defp processes_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when is_list(param_remove) and is_list(filter_add) do
      # IO.inspect(processes_filter_next: param_remove)
      # IO.inspect(processes_filter_add: filter_add)

      processes_filter(
        Map.drop(page_opts, param_remove),
        filters_acc ++ filter_add
      )
    end

    defp processes_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when not is_list(filter_add) do
      processes_filter_next(param_remove, [filter_add], page_opts, filters_acc)
    end

    defp processes_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when not is_list(param_remove) do
      processes_filter_next([param_remove], filter_add, page_opts, filters_acc)
    end

    # TODO: unused since vf-graphql's `previous` and `next` replaced `track` and `trace` on a process
    # def fetch_track_process(_, {process, attrs}) do
    #   Processes.track(process, Map.get(attrs, :recurse_limit))
    # end
    #
    # def fetch_track_process(_, process) do
    #   Processes.track(process)
    # end
    #
    # def fetch_trace_process(_, {process, attrs}) do
    #   Processes.trace(process, Map.get(attrs, :recurse_limit))
    # end
    #
    # def fetch_trace_process(_, process) do
    #   Processes.trace(process)
    # end

    # a recurse limit of 1 stops the engines after the first step
    def fetch_previous_process(_, process), do: Processes.trace(process, 1)

    def fetch_next_process(_, process), do: Processes.track(process, 1)

    @doc "The intents that are inputs of the process, narrowed by `ProcessIntentFilterParams` in SQL with the user's boundaries."
    def intended_inputs(process, args, info),
      do: process_flows(ValueFlows.Planning.Intent.Intents, :input_of_id, process, args, info)

    def intended_outputs(process, args, info),
      do: process_flows(ValueFlows.Planning.Intent.Intents, :output_of_id, process, args, info)

    @doc "The commitments that are inputs of the process, narrowed by `ProcessCommitmentFilterParams`."
    def committed_inputs(process, args, info),
      do:
        process_flows(
          ValueFlows.Planning.Commitment.Commitments,
          :input_of_id,
          process,
          args,
          info
        )

    def committed_outputs(process, args, info),
      do:
        process_flows(
          ValueFlows.Planning.Commitment.Commitments,
          :output_of_id,
          process,
          args,
          info
        )

    @doc "The economic events that are inputs of the process, narrowed by `ProcessEventFilterParams`."
    def observed_inputs(process, args, info),
      do:
        process_flows(ValueFlows.EconomicEvent.EconomicEvents, :input_of_id, process, args, info)

    def observed_outputs(process, args, info),
      do:
        process_flows(ValueFlows.EconomicEvent.EconomicEvents, :output_of_id, process, args, info)

    @doc "The economic events that are inputs of the process and fulfill no commitment."
    def unplanned_inputs(process, args, info),
      do:
        process_flows(
          ValueFlows.EconomicEvent.EconomicEvents,
          :input_of_id,
          process,
          args,
          info,
          [:unplanned]
        )

    @doc "The economic events that are outputs of the process and fulfill no commitment."
    def unplanned_outputs(process, args, info),
      do:
        process_flows(
          ValueFlows.EconomicEvent.EconomicEvents,
          :output_of_id,
          process,
          args,
          info,
          [:unplanned]
        )

    @flow_contexts [
      ValueFlows.Planning.Intent.Intents,
      ValueFlows.Planning.Commitment.Commitments,
      ValueFlows.EconomicEvent.EconomicEvents
    ]

    @doc "The intents, commitments and economic events that are inputs of the process. Batched: one query per kind for all the processes of a page."
    def has_input(process, _, info), do: all_flows(:input_of_id, process, info)

    @doc "The intents, commitments and economic events that are outputs of the process. Batched: one query per kind for all the processes of a page."
    def has_output(process, _, info), do: all_flows(:output_of_id, process, info)

    defp all_flows(flow_filter, %{id: id}, info) do
      batch(
        {__MODULE__, :fetch_all_flows, {flow_filter, GraphQL.current_user(info)}},
        id,
        Fields.getter(id, [])
      )
    end

    # processes asking for the same flows with the same filter and user share one batch
    defp process_flows(context, flow_filter, %{id: id}, args, info, extra_filters \\ []) do
      batch(
        {__MODULE__, :fetch_flows,
         {context, flow_filter, Map.get(args, :filter), extra_filters, GraphQL.current_user(info)}},
        id,
        Fields.getter(id, [])
      )
    end

    @doc "Fetches the flows of one kind of several processes in one query, grouped by process id."
    def fetch_flows({context, flow_filter, filter, extra_filters, current_user}, process_ids) do
      {:ok, flows} =
        context.many(
          [:default, {:user, current_user}, {flow_filter, process_ids}] ++
            extra_filters ++ QueryFilters.from_params(filter, current_user)
        )

      Fields.new_grouped(flows, &Map.fetch!(&1, flow_filter))
    end

    @doc "Fetches the flows of every kind of several processes, grouped by process id."
    def fetch_all_flows({flow_filter, current_user}, process_ids),
      do:
        Fields.merge(
          for context <- @flow_contexts do
            fetch_flows({context, flow_filter, nil, [], current_user}, process_ids)
          end
        )

    # TODO: unused since vf-graphql's `observedInputs` and `observedOutputs` (with `filter`) replaced `inputs(action)` and `outputs(action)`; also `intendedInputs(action, filter: IntentSearchParams)` and its Bonfire-only params
    # def intended_inputs(process, %{filter: search_params}, _) do
    #   Processes.intended_inputs(process, parse_search_params(search_params))
    # end
    #
    # def intended_inputs(process, %{action: action_id}, _)
    #     when is_binary(action_id) do
    #   Processes.intended_inputs(process, action_id: action_id)
    # end
    #
    # def intended_inputs(process, %{}, _info) do
    #   Processes.intended_inputs(process)
    # end
    #
    # defp parse_search_params(search_params) do
    #   search_params
    #   |> Enums.map_key_replace_existing(:action, :action_id)
    #   |> Enums.map_key_replace_existing(:provider, :provider_id)
    #   |> Enums.map_key_replace_existing(:receiver, :receiver_id)
    #   |> Enums.map_key_replace_existing(:search_string, :search)
    #   |> Enums.map_key_replace_existing(
    #     :classified_as,
    #     :tag_ids,
    #     Util.maybe_classification_id(nil, Map.get(search_params, :classified_as))
    #   )
    #   |> Keyword.new()
    # end
    #
    # def inputs(process, %{action: action_id}, _) when is_binary(action_id) do
    #   Processes.inputs(process, action_id)
    # end
    #
    # def inputs(process, _, _) do
    #   Processes.inputs(process)
    # end
    #
    # def outputs(process, %{action: action_id}, _) when is_binary(action_id) do
    #   Processes.outputs(process, action_id)
    # end
    #
    # def outputs(process, _, _) do
    #   Processes.outputs(process)
    # end

    ## fetchers

    def fetch_process(info, id) do
      Processes.one([
        :default,
        user: GraphQL.current_user(info),
        id: id

        # preload: :tags
      ])
    end

    @doc "The `processes` edge of an agent, narrowed by `AgentProcessFilterParams`, in SQL with the user's boundaries."
    def creator_processes(%{id: creator}, args, info) do
      current_user = GraphQL.current_user(info)

      Processes.many(
        [:default, user: current_user, agent_id: creator] ++
          QueryFilters.from_params(Map.get(args, :filter), current_user)
      )
    end

    def creator_processes(_, _page_opts, _info) do
      {:ok, nil}
    end

    def creator_processes_edge(%{creator: creator}, %{} = page_opts, info) do
      ResolvePages.run(%ResolvePages{
        module: __MODULE__,
        fetcher: :fetch_creator_processes_edge,
        context: creator,
        page_opts: page_opts,
        info: info
      })
    end

    def fetch_creator_processes_edge(page_opts, info, ids) do
      list_processes(
        page_opts,
        [
          :default,
          agent_id: ids,
          user: GraphQL.current_user(info)
        ],
        nil,
        nil
      )
    end

    def fetch_based_on_edge(%{based_on_id: id} = thing, _, _)
        when is_binary(id) do
      thing = repo().preload(thing, :based_on)
      {:ok, Map.get(thing, :based_on)}
    end

    def fetch_based_on_edge(_, _, _) do
      {:ok, nil}
    end

    def list_processes(page_opts, base_filters, _data_filters, _cursor_type) do
      FetchPage.run(%FetchPage{
        queries: Queries,
        query: Process,
        # cursor_fn: Processes.cursor(cursor_type),
        page_opts: page_opts,
        base_filters: base_filters

        # data_filters: data_filters
      })
    end

    # TODO: unused since the `processesPages` field was replaced by the `processes` connection
    # def fetch_processes(page_opts, info) do
    #   FetchPage.run(%FetchPage{
    #     queries: ValueFlows.Process.Queries,
    #     query: ValueFlows.Process,
    #     # preload: [:provider, :receiver, :tags],
    #     # cursor_fn: Processes.cursor(:followers),
    #     page_opts: page_opts,
    #     cursor_fn: & &1.id,
    #     base_filters: [
    #       :default,
    #       # preload: [:provider, :receiver, :tags],
    #       user: GraphQL.current_user(info)
    #     ],
    #     data_filters:
    #       Bonfire.API.GraphQL.fetch_data_filters(
    #         [paginate_id: page_opts],
    #         info
    #       )
    #   })
    # end

    def create_process(%{process: process_attrs}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, uploads} <-
               Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, process_attrs, info),
             process_attrs = Map.merge(process_attrs, uploads),
             process_attrs = Map.merge(process_attrs, %{is_public: true}),
             {:ok, process} <- Processes.create(user, process_attrs) do
          {:ok, %{process: process}}
        end
      end)
    end

    def update_process(%{process: %{id: id} = changes}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, process} <- process(%{id: id}, info),
           {:ok, process} <-
             Processes.update(process, changes,
               current_user: user,
               upload: &Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, &1, info)
             ) do
        {:ok, %{process: process}}
      end
    end

    def delete_process(%{id: id}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, process} <- process(%{id: id}, info),
             :ok <- ValueFlows.Util.can?(user, :delete, process),
             {:ok, _} <- Processes.soft_delete(process) do
          {:ok, true}
        end
      end)
    end

    # defp validate_agent(pointer) do
    #   if Needle.Pointers.table!(pointer).schema in valid_contexts() do
    #     :ok
    #   else
    #     GraphQL.not_permitted()
    #   end
    # end

    # defp valid_contexts() do
    #   [User, Community, Organisation]
    #   # Keyword.fetch!(Bonfire.Common.Config.get(Threads), :valid_contexts)
    # end
  end
end
