# SPDX-License-Identifier: AGPL-3.0-only
if Application.compile_env(:bonfire_api_graphql, :modularity) != :disabled do
  defmodule ValueFlows.Agent.GraphQL do
    alias Bonfire.API.GraphQL
    import Bonfire.Common.Config, only: [repo: 0]

    # use Absinthe.Schema.Notation
    # import_sdl path: "lib/value_flows/graphql/schemas/agent.gql"

    # fake data
    # def all_agents(_, _) do
    #   {:ok, long_list(&Simulate.agent/0)}
    # end

    # def agent(%{id: id}, info) do
    #   {:ok, Simulate.agent()}
    # end
    # proper resolvers

    @doc "Resolves the `people` Relay connection: the users that are not shared users, one query per page, plus a count only when `pageInfo.totalCount` is requested. Only the people the current user may see are listed and counted."
    def people_connection(args, info),
      do: agents_connection(&Bonfire.Me.Users.Queries.shared(&1, false), args, info)

    @doc "Resolves the `organizations` Relay connection: the users that are shared users, paged and counted like `people_connection/2`."
    def organizations_connection(args, info),
      do: agents_connection(&Bonfire.Me.Users.Queries.shared(&1, true), args, info)

    @doc "Resolves the `agents` Relay connection: the people and the organizations together, paged and counted like `people_connection/2`."
    def agents_connection(args, info), do: agents_connection(& &1, args, info)

    defp agents_connection(narrow_fun, args, info) do
      query =
        [current_user: GraphQL.current_user(info)]
        |> Bonfire.Me.Users.list_boundarised_query()
        |> narrow_fun.()

      with {:ok, %{edges: edges} = connection} <-
             GraphQL.Pagination.connection_paginate_with_count(query, args, info) do
        # the listed users are loaded as a page, so each of these is one query for all of them rather than one per user: `shared_user` tells a person from an organization, and `character.peered` is what the `canonicalUrl` edge needs
        users =
          edges
          |> Enum.map(& &1.node)
          |> repo().maybe_preload([:shared_user, character: [:peered]], label: __MODULE__)

        {:ok,
         %{
           connection
           | edges:
               Enum.zip_with(edges, users, fn edge, user ->
                 %{edge | node: ValueFlows.Agent.Agents.character_to_agent(user)}
               end)
         }}
      end
    end

    # TODO: removed with the `peoplePages` and `organizationsPages` fields, and the `people` and `organizations` lists, which the `people` and `organizations` connections replace
    # def people(page_opts, info) do
    #   people_pages =
    #     if users_resolver =
    #          Bonfire.Common.Extend.maybe_module(CommonsPub.Web.GraphQL.UsersResolver) do
    #       with {:ok, users_pages} <-
    #              users_resolver.users(page_opts, info) do
    #         people =
    #           Enum.map(
    #             users_pages.edges,
    #             &(&1
    #               |> ValueFlows.Agent.Agents.character_to_agent())
    #           )
    #
    #         %{users_pages | edges: people}
    #       end
    #     else
    #       people =
    #         ValueFlows.Agent.People.people(nil)
    #         |> Enum.map(
    #           &(&1
    #             |> ValueFlows.Agent.Agents.character_to_agent())
    #         )
    #
    #       %{
    #         edges: people,
    #         page_info: nil,
    #         total_count: length(people)
    #       }
    #     end
    #
    #   {:ok, people_pages}
    # end
    #
    # def all_people(%{}, info) do
    #   {:ok, ValueFlows.Agent.People.people(Bonfire.API.GraphQL.current_user(info))}
    # end

    def person(%{id: id}, info) do
      {:ok,
       ValueFlows.Agent.People.person(
         id,
         Bonfire.API.GraphQL.current_user(info)
       )}
    end

    # TODO: removed with the `organizationsPages` field and the `organizations` list, which the `organizations` connection replaces
    # def organizations(page_opts, info) do
    #   orgz_pages =
    #     if org_resolver = Bonfire.Common.Extend.maybe_module(Organisation.GraphQL.Resolver) do
    #       with {:ok, pages} <-
    #              org_resolver.organisations(page_opts, info) do
    #         orgz =
    #           Enum.map(
    #             pages.edges,
    #             &(&1
    #               |> ValueFlows.Agent.Agents.character_to_agent())
    #           )
    #
    #         %{pages | edges: orgz}
    #       end
    #     else
    #       %{}
    #     end
    #
    #   {:ok, orgz_pages}
    # end
    #
    # def all_organizations(%{}, info) do
    #   {:ok, ValueFlows.Agent.Organizations.organizations(Bonfire.API.GraphQL.current_user(info))}
    # end

    def organization(%{id: id}, info) do
      {:ok,
       ValueFlows.Agent.Organizations.organization(
         id,
         Bonfire.API.GraphQL.current_user(info)
       )}
    end

    # TODO: removed with the `agents` list, which the `agents` connection replaces
    # def all_agents(%{}, info) do
    #   {:ok, ValueFlows.Agent.Agents.agents(Bonfire.API.GraphQL.current_user(info))}
    # end

    def agent(%{id: id}, info) do
      {:ok, ValueFlows.Agent.Agents.agent(id, Bonfire.API.GraphQL.current_user(info))}
    end

    def agent(_, info) do
      my_agent(nil, info)
    end

    def my_agent(_, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info) do
        {:ok, ValueFlows.Agent.Agents.character_to_agent(user)}
      end
    end

    def mutate_person(_, _) do
      {:error, "Please use one of these instead: createUser, updateProfile, deleteSelf"}
    end

    def mutate_organization(_, _) do
      {:error,
       "Please use one of these instead (notice the spelling difference): createOrganisation, updateOrganisation, delete"}
    end
  end
end
