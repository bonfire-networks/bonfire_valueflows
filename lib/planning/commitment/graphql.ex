if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.Planning.Commitment.GraphQL do
    import Bonfire.Common.Config, only: [repo: 0]

    alias Bonfire.API.GraphQL
    alias Bonfire.API.GraphQL.ResolveField

    alias ValueFlows.Planning.Commitment
    alias ValueFlows.Planning.Commitment.Commitments
    alias ValueFlows.Planning.Commitment.Queries
    alias ValueFlows.Util.QueryFilters
    alias ValueFlows.Planning.Satisfies

    def commitment(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_commitment,
        context: id,
        info: info
      })
    end

    @doc "Resolves the `commitments` Relay connection, narrowed by vf-graphql's `filter` (`CommitmentFilterParams`): one query per page, plus a count only when `pageInfo.totalCount` is requested. Only commitments the user may see are listed and counted."
    def commitments_connection(args, info) do
      current_user = GraphQL.current_user(info)

      Queries.query(
        Commitment,
        [:default, user: current_user] ++
          QueryFilters.from_params(Map.get(args, :filter), current_user)
      )
      |> GraphQL.Pagination.connection_paginate_with_count(args, info)
    end

    @doc "The `commitmentsRequiringStage` edge of a process specification: the commitments whose `stage` it is, as a Relay connection with one query per page, plus a count only when `pageInfo.totalCount` is requested. Only commitments the user may see are listed and counted."
    def commitments_requiring_stage_edge(%{id: stage_id}, args, info) do
      Queries.query(Commitment, [:default, user: GraphQL.current_user(info), stage_id: stage_id])
      |> GraphQL.Pagination.connection_paginate_with_count(args, info)
    end

    @doc "The `commitments` edge of an agent, narrowed by `AgentCommitmentFilterParams`, in SQL with the user's boundaries."
    def agent_commitments(%{id: agent}, args, info) do
      current_user = GraphQL.current_user(info)

      Commitments.many(
        [:default, user: current_user, agent_id: agent] ++
          QueryFilters.from_params(Map.get(args, :filter), current_user)
      )
    end

    def agent_commitments(_, _args, _info), do: {:ok, nil}

    # TODO: unused since the `commitments(filter, start, limit)` list took vf-graphql's `CommitmentFilterParams` and became a connection, which applies every filter in SQL
    # def commitments_filtered(%{filter: filts} = args, info)
    #     when is_map(filts) do
    #   limit = Map.get(args, :limit, 10)
    #   offset = Map.get(args, :start, 0)
    #   filts = Enum.reduce(filts, [limit: limit, offset: offset], &filter/2)
    #   Commitments.many([:default, user: GraphQL.current_user(info)] ++ filts)
    # end
    #
    # def commitments_filtered(args, info) do
    #   Commitments.many([
    #     :default,
    #     user: GraphQL.current_user(info),
    #     limit: Map.get(args, :limit, 10),
    #     offset: Map.get(args, :start, 0)
    #   ])
    # end
    #
    # defp filter({:search_string, text}, acc) when is_binary(text),
    #   do: Keyword.put(acc, :search, text)
    #
    # defp filter({:action, id}, acc) when is_binary(id),
    #   do: Keyword.put(acc, :action_id, id)
    #
    # defp filter({:finished, finished?}, acc) when is_boolean(finished?),
    #   do: Keyword.put(acc, :status, (finished? && :closed) || :open)
    #
    # defp filter(_, acc),
    #   do: acc

    def fetch_commitment(info, id),
      do: Commitments.by_id(id, GraphQL.current_user(info))

    def fetch_resource_inventoried_as_edge(
          %{resource_inventoried_as_id: id} = comm,
          _,
          _
        )
        when is_binary(id) do
      comm = repo().preload(comm, :resource_inventoried_as)
      {:ok, comm.resource_inventoried_as}
    end

    def fetch_resource_inventoried_as_edge(_, _, _),
      do: {:ok, nil}

    def fetch_input_of_edge(%{input_of_id: id} = comm, _, _)
        when is_binary(id) do
      comm = repo().preload(comm, :input_of)
      {:ok, comm.input_of}
    end

    def fetch_input_of_edge(_, _, _),
      do: {:ok, nil}

    def fetch_output_of_edge(%{output_of_id: id} = comm, _, _)
        when is_binary(id) do
      comm = repo().preload(comm, :output_of)
      {:ok, comm.output_of}
    end

    def fetch_output_of_edge(_, _, _),
      do: {:ok, nil}

    # disabled: returned the raw millisecond integer, which the DateTime scalar cannot render. The `created` field now resolves with `ValueFlows.Util.GraphQL.fetch_created/3`
    # def fetch_created(%{id: id}, _, _) when is_binary(id),
    #   do: Needle.ULID.timestamp(id)
    #
    # def fetch_created(_, _, _),
    #   do: {:ok, nil}

    def create_commitment(%{commitment: attrs}, info) do
      {intent_ids, attrs} = Map.pop(attrs, :satisfies)

      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, comm} <- Commitments.create(user, attrs),
             {:ok, _} <- Satisfies.replace(user, comm, intent_ids) do
          {:ok, %{commitment: comm}}
        end
      end)
    end

    # in one transaction, so that a refused list of links leaves the other changes unsaved
    def update_commitment(%{commitment: %{id: id} = changes}, info) do
      {intent_ids, changes} = Map.pop(changes, :satisfies)

      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, comm} <- Commitments.update(user, id, changes),
             {:ok, _} <- Satisfies.replace(user, comm, intent_ids) do
          {:ok, %{commitment: comm}}
        end
      end)
    end

    def delete_commitment(%{id: id}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, _} <- Commitments.soft_delete(id, user) do
          {:ok, true}
        end
      end)
    end
  end
end
