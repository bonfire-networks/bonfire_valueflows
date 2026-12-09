# SPDX-License-Identifier: AGPL-3.0-only
if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.Knowledge.ResourceSpecification.GraphQL do
    import Bonfire.Common.Config, only: [repo: 0]

    alias Bonfire.API.GraphQL

    alias Bonfire.API.GraphQL.ResolveField
    alias Bonfire.API.GraphQL.ResolvePages
    # alias Bonfire.API.GraphQL.ResolveRootPage
    alias Bonfire.API.GraphQL.FetchPage
    alias Bonfire.API.GraphQL.Fields
    alias Bonfire.API.GraphQL.Page

    alias ValueFlows.Knowledge.ResourceSpecification
    alias ValueFlows.Knowledge.ResourceSpecification.ResourceSpecifications
    alias ValueFlows.Knowledge.ResourceSpecification.Queries

    def fields(group_fn, filters \\ [])
        when is_function(group_fn, 1) do
      {:ok, fields} = ResourceSpecifications.many(filters)
      {:ok, Fields.new(fields, group_fn)}
    end

    @doc """
    Retrieves an Page of resource_specs according to various filters

    Used by:
    * GraphQL resolver single-parent resolution
    """
    def page(
          cursor_fn,
          page_opts,
          base_filters \\ [],
          data_filters \\ [],
          count_filters \\ []
        )

    def page(
          cursor_fn,
          %{} = page_opts,
          base_filters,
          data_filters,
          count_filters
        ) do
      base_q = Queries.query(ResourceSpecification, base_filters)
      data_q = Queries.filter(base_q, data_filters)
      count_q = Queries.filter(base_q, count_filters)

      with {:ok, [data, counts]} <-
             repo().transact_many(all: data_q, count: count_q) do
        {:ok, Page.new(data, counts, cursor_fn, page_opts)}
      end
    end

    @doc """
    Retrieves an Pages of resource_specs according to various filters

    Used by:
    * GraphQL resolver bulk resolution
    """
    def pages(
          cursor_fn,
          group_fn,
          page_opts,
          base_filters \\ [],
          data_filters \\ [],
          count_filters \\ []
        )

    def pages(
          cursor_fn,
          group_fn,
          page_opts,
          base_filters,
          data_filters,
          count_filters
        ) do
      Bonfire.API.GraphQL.Pagination.pages(
        Queries,
        ResourceSpecification,
        cursor_fn,
        group_fn,
        page_opts,
        base_filters,
        data_filters,
        count_filters
      )
    end

    ## resolvers

    def simulate(%{id: _id}, _) do
      {:ok, ValueFlows.Simulate.resource_specification()}
    end

    def simulate(_, _) do
      {:ok,
       Bonfire.Common.Simulation.some(
         1..5,
         &ValueFlows.Simulate.resource_specification/0
       )}
    end

    def resource_spec(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_resource_spec,
        context: id,
        info: info
      })
    end

    # TODO: unused since the `resourceSpecificationsPages` field was replaced by the `resourceSpecifications` connection
    # def resource_specs(page_opts, info) do
    #   # IO.inspect(resource_specs: page_opts)
    #   ResolveRootPage.run(%ResolveRootPage{
    #     module: __MODULE__,
    #     fetcher: :fetch_resource_specs,
    #     page_opts: page_opts,
    #     info: info,
    #     # popularity
    #     cursor_validators: [
    #       &(is_integer(&1) and &1 >= 0),
    #       &Needle.UID.cast/1
    #     ]
    #   })
    # end

    # TODO: unused since the `resourceSpecifications(start, limit)` list was replaced by the `resourceSpecifications` connection
    # def all_resource_specs(_, _) do
    #   ResourceSpecifications.many([
    #     :default
    #   ])
    # end

    @doc "Resolves the `resourceSpecifications` Relay connection: one query per page, plus a count only when `pageInfo.totalCount` is requested. Resource specifications have no boundaries: the deleted and disabled ones, and the unpublished ones of other users, are left out."
    def resource_specs_connection(args, info) do
      Queries.query(ResourceSpecification, [
        :paginated_default,
        user: GraphQL.current_user(info)
      ])
      |> GraphQL.Pagination.connection_paginate_with_count(args, info)
    end

    def fetch_default_unit_of_effort_edge(
          %{default_unit_of_effort_id: id} = thing,
          _,
          _
        )
        when not is_nil(id) do
      thing = repo().preload(thing, :default_unit_of_effort)
      {:ok, Map.get(thing, :default_unit_of_effort)}
    end

    def fetch_default_unit_of_effort_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_default_unit_of_resource_edge(
          %{default_unit_of_resource_id: id} = thing,
          _,
          _
        )
        when not is_nil(id) do
      thing = repo().preload(thing, :default_unit_of_resource)
      {:ok, Map.get(thing, :default_unit_of_resource)}
    end

    def fetch_default_unit_of_resource_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_conforming_resources_edge(%{conforms_to: id}, page_opts, info)
        when not is_nil(id) do
      ValueFlows.EconomicResource.GraphQL.spec_conforms_to_resources(
        %{conforms_to: id},
        page_opts,
        info
      )
    end

    ## fetchers

    def fetch_resource_spec(info, id) do
      ResourceSpecifications.one([
        :default,
        user: GraphQL.current_user(info),
        id: id
      ])
    end

    def creator_resource_specs_edge(%{creator: creator}, %{} = page_opts, info) do
      ResolvePages.run(%ResolvePages{
        module: __MODULE__,
        fetcher: :fetch_creator_resource_specs_edge,
        context: creator,
        page_opts: page_opts,
        info: info
      })
    end

    def fetch_creator_resource_specs_edge(page_opts, info, ids) do
      list_resource_specs(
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

    def list_resource_specs(
          page_opts,
          base_filters,
          _data_filters,
          _cursor_type
        ) do
      FetchPage.run(%FetchPage{
        queries: Queries,
        query: ResourceSpecification,
        # cursor_fn: ResourceSpecifications.cursor(cursor_type),
        page_opts: page_opts,
        base_filters: base_filters

        # data_filters: data_filters
      })
    end

    # TODO: unused since the `resourceSpecificationsPages` field was replaced by the `resourceSpecifications` connection
    # def fetch_resource_specs(page_opts, info) do
    #   #  |> IO.inspect
    #   FetchPage.run(%FetchPage{
    #     queries: ValueFlows.Knowledge.ResourceSpecification.Queries,
    #     query: ValueFlows.Knowledge.ResourceSpecification,
    #     # preload: [:tags],
    #     # cursor_fn: ResourceSpecifications.cursor(:followers),
    #     page_opts: page_opts,
    #     base_filters: [
    #       :paginated_default,
    #       # preload: [:tags],
    #       user: GraphQL.current_user(info)
    #     ],
    #     data_filters:
    #       Bonfire.API.GraphQL.fetch_data_filters(
    #         [paginate_id: page_opts],
    #         info
    #       )
    #   })
    # end

    def create_resource_spec(
          %{resource_specification: resource_spec_attrs},
          info
        ) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, uploads} <-
               Bonfire.API.GraphQL.CommonResolver.maybe_upload(
                 user,
                 resource_spec_attrs,
                 info
               ),
             resource_spec_attrs = Map.merge(resource_spec_attrs, uploads),
             resource_spec_attrs = Map.merge(resource_spec_attrs, %{is_public: true}),
             {:ok, resource_spec} <-
               ResourceSpecifications.create(user, resource_spec_attrs) do
          {:ok, %{resource_specification: resource_spec}}
        end
      end)
    end

    def update_resource_spec(
          %{resource_specification: %{id: id} = changes},
          info
        ) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, resource_spec} <- resource_spec(%{id: id}, info),
           {:ok, resource_spec} <-
             ResourceSpecifications.update(resource_spec, changes,
               current_user: user,
               upload: &Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, &1, info)
             ) do
        {:ok, %{resource_specification: resource_spec}}
      end
    end

    def delete_resource_spec(%{id: id}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, resource_spec} <- resource_spec(%{id: id}, info),
             :ok <- ValueFlows.Util.can?(user, :delete, resource_spec),
             {:ok, _} <- ResourceSpecifications.soft_delete(resource_spec) do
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
