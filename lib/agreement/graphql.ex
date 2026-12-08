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

    ## fetchers

    def fetch_agreement(info, id) do
      Agreements.one(id: id, user: GraphQL.current_user(info))
    end
  end
end
