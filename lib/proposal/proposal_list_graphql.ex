# SPDX-License-Identifier: AGPL-3.0-only
if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.ProposalList.GraphQL do
    import Bonfire.Common.Config, only: [repo: 0]

    alias Bonfire.API.GraphQL
    alias Bonfire.API.GraphQL.ResolveField

    alias ValueFlows.ProposalLists
    alias ValueFlows.Proposal.ProposedToAgents

    ## resolvers

    def proposal_list(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_proposal_list,
        context: id,
        info: info
      })
    end

    @doc "The proposals a list lists, those the current user may read. One query per list."
    def lists_edge(%{id: id} = list, _, info) when is_binary(id),
      do: {:ok, ProposalLists.lists(list, user: GraphQL.current_user(info))}

    def lists_edge(_, _, _), do: {:ok, nil}

    # `lists` and `proposedTo` are links, set in the same transaction so that a refused list leaves nothing saved
    @link_params ~w(lists proposed_to)a

    def create_proposal_list(%{proposal_list: attrs}, info) do
      {links, attrs} = Map.split(attrs, @link_params)

      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, list} <- ProposalLists.create(user, attrs),
             {:ok, _} <- replace_links(user, list, links) do
          {:ok, %{proposal_list: list}}
        end
      end)
    end

    def update_proposal_list(%{proposal_list: %{id: id} = changes}, info) do
      {links, changes} = Map.split(changes, @link_params)

      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, list} <- proposal_list(%{id: id}, info),
             {:ok, list} <- ProposalLists.update(list, changes, current_user: user),
             {:ok, _} <- replace_links(user, list, links) do
          {:ok, %{proposal_list: list}}
        end
      end)
    end

    defp replace_links(user, list, links) do
      with {:ok, _} <- ProposalLists.replace(user, list, links[:lists]) do
        ProposedToAgents.replace(user, list, links[:proposed_to])
      end
    end

    ## fetchers

    def fetch_proposal_list(info, id) do
      ProposalLists.one(id: id, user: GraphQL.current_user(info))
    end
  end
end
