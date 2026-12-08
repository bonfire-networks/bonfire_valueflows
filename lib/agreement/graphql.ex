# SPDX-License-Identifier: AGPL-3.0-only
if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.Agreement.GraphQL do
    alias Bonfire.API.GraphQL
    alias Bonfire.API.GraphQL.ResolveField

    alias ValueFlows.Agreements

    ## resolvers

    def agreement(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_agreement,
        context: id,
        info: info
      })
    end

    @doc "Resolves the `agreements` Relay connection: one query per page, plus a count only when `pageInfo.totalCount` is requested. Only agreements the user may see are listed and counted."
    def agreements_connection(args, info) do
      query =
        ValueFlows.Agreement.Queries.query(ValueFlows.Agreement, [
          :default,
          user: GraphQL.current_user(info)
        ])

      Bonfire.API.GraphQL.Pagination.connection_paginate_with_count(query, args, info)
    end

    def create_agreement(%{agreement: attrs}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, agreement} <- Agreements.create(user, prepare_attrs(attrs)) do
        {:ok, %{agreement: agreement}}
      end
    end

    # `inScopeOf` is a list in the API, an agreement has one scope
    defp prepare_attrs(attrs),
      do: Map.put(attrs, :context_id, attrs |> Map.get(:in_scope_of, []) |> List.first())

    ## edges

    @doc "The commitments that are a primary clause of the agreement, those the current user may read."
    def stipulates_edge(agreement, _, info),
      do: {:ok, Agreements.stipulates(agreement, GraphQL.current_user(info))}

    @doc "The commitments that are a reciprocal clause of the agreement, those the current user may read."
    def stipulates_reciprocal_edge(agreement, _, info),
      do: {:ok, Agreements.stipulates_reciprocal(agreement, GraphQL.current_user(info))}

    @doc "The economic events that realize the agreement, those the current user may read."
    def realizes_edge(agreement, _, info),
      do: {:ok, Agreements.realizes(agreement, GraphQL.current_user(info))}

    @doc "The economic events that realize the agreement as reciprocal ones, those the current user may read."
    def realizes_reciprocal_edge(agreement, _, info),
      do: {:ok, Agreements.realizes_reciprocal(agreement, GraphQL.current_user(info))}

    @doc "The agreement a commitment or an economic event links to under `key` (such as `:clause_of_id`), if the current user may read it."
    def linked_agreement_edge(key, parent, info) do
      case Map.get(parent, key) do
        nil ->
          {:ok, nil}

        id ->
          case Agreements.one(id: id, user: GraphQL.current_user(info)) do
            {:ok, agreement} -> {:ok, agreement}
            _ -> {:ok, nil}
          end
      end
    end

    def clause_of_edge(parent, _, info), do: linked_agreement_edge(:clause_of_id, parent, info)

    def reciprocal_clause_of_edge(parent, _, info),
      do: linked_agreement_edge(:reciprocal_clause_of_id, parent, info)

    def realization_of_edge(parent, _, info),
      do: linked_agreement_edge(:realization_of_id, parent, info)

    def reciprocal_realization_of_edge(parent, _, info),
      do: linked_agreement_edge(:reciprocal_realization_of_id, parent, info)

    ## fetchers

    def fetch_agreement(info, id) do
      Agreements.one(id: id, user: GraphQL.current_user(info))
    end
  end
end
