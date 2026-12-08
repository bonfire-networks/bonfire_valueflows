# SPDX-License-Identifier: AGPL-3.0-only
if Application.compile_env(:bonfire_api_graphql, :modularity) != :disabled do
  defmodule ValueFlows.EconomicResource.GraphQL do
    # default to 100 km radius
    @radius_default_distance 100_000

    import Bonfire.Common.Config, only: [repo: 0]

    alias Bonfire.API.GraphQL

    alias Bonfire.API.GraphQL.ResolveField
    # ResolvePage,
    alias Bonfire.API.GraphQL.ResolvePages
    # alias Bonfire.API.GraphQL.ResolveRootPage
    alias Bonfire.API.GraphQL.FetchPage

    # FetchPages,
    # CommonResolver
    alias ValueFlows.EconomicResource
    alias ValueFlows.EconomicResource.EconomicResources
    alias ValueFlows.EconomicResource.Queries

    # alias ValueFlows.Knowledge.Action.Actions
    # alias Bonfire.API.GraphQL.CommonResolver

    # SDL schema import
    # use Absinthe.Schema.Notation
    # import_sdl path: "lib/value_flows/graphql/schemas/planning.gql"
    ## resolvers

    def simulate(%{id: _id}, _) do
      {:ok, ValueFlows.Simulate.economic_resource()}
    end

    def simulate(_, _) do
      {:ok,
       Bonfire.Common.Simulation.some(
         1..5,
         &ValueFlows.Simulate.economic_resource/0
       )}
    end

    def resource(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_resource,
        context: id,
        info: info
      })
    end

    # TODO: unused since the `economicResourcesPages` field was replaced by the `economicResources` connection
    # def resources(page_opts, info) do
    #   ResolveRootPage.run(%ResolveRootPage{
    #     module: __MODULE__,
    #     fetcher: :fetch_resources,
    #     page_opts: page_opts,
    #     info: info,
    #     # popularity
    #     cursor_validators: [
    #       &(is_integer(&1) and &1 >= 0),
    #       &Needle.UID.cast/1
    #     ]
    #   })
    # end

    # TODO: unused since the `economicResources(start, limit)` list was replaced by the `economicResources` connection
    # def all_resources(_, _) do
    #   EconomicResources.many([:default])
    # end

    @doc "Resolves the `economicResources` Relay connection: one query per page, plus a count only when `pageInfo.totalCount` is requested. Only resources the user may see are listed and counted."
    def resources_connection(args, info) do
      Queries.query(EconomicResource, [:default, user: GraphQL.current_user(info)])
      |> GraphQL.Pagination.connection_paginate_with_count(args, info)
    end

    @doc "The `resourcesCurrentlyAtStage` edge of a process specification: the resources whose `stage` it is, as a Relay connection with one query per page, plus a count only when `pageInfo.totalCount` is requested. Only resources the user may see are listed and counted."
    def resources_at_stage_edge(%{id: stage_id}, args, info) do
      Queries.query(EconomicResource, [
        :default,
        user: GraphQL.current_user(info),
        stage_id: stage_id
      ])
      |> GraphQL.Pagination.connection_paginate_with_count(args, info)
    end

    def track(%{id: id} = _resource, attrs, info) do
      # IO.inspect(track: attrs)
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_track_resource,
        context: {id, attrs},
        info: info
      })
    end

    def track(_, _, _), do: {:ok, nil}

    def trace(%{id: id}, attrs, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_trace_resource,
        context: {id, attrs},
        info: info
      })
    end

    def trace(_, _, _), do: {:ok, nil}

    @doc "The economic events one step back from the resource."
    def previous(%{id: id}, _, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_previous_resource,
        context: id,
        info: info
      })
    end

    def previous(_, _, _), do: {:ok, nil}

    @doc "The economic events one step forward from the resource."
    def next(%{id: id}, _, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_next_resource,
        context: id,
        info: info
      })
    end

    def next(_, _, _), do: {:ok, nil}

    # TODO: no GraphQL field uses this since `economicResourcesFiltered` was dropped; vf-graphql has no filter params for resources
    def resources_filtered(page_opts, _ \\ nil) do
      # IO.inspect(resources_filtered: page_opts)
      resources_filter(page_opts, [])
    end

    # def resources_filtered(page_opts, _) do
    #   IO.inspect(unhandled_filtering: page_opts)
    #   all_resources(page_opts, nil)
    # end
    # TODO: support several filters combined, plus pagination on filtered queries

    defp resources_filter(%{primary_accountable: id} = page_opts, filters_acc) do
      resources_filter_next(
        :primary_accountable,
        [primary_accountable_id: id],
        page_opts,
        filters_acc
      )
    end

    defp resources_filter(%{agent: id} = page_opts, filters_acc) do
      resources_filter_next(:agent, [agent_id: id], page_opts, filters_acc)
    end

    defp resources_filter(%{state: id} = page_opts, filters_acc) do
      resources_filter_next(:state, [state_id: id], page_opts, filters_acc)
    end

    defp resources_filter(%{in_scope_of: context_id} = page_opts, filters_acc) do
      resources_filter_next(
        :in_scope_of,
        [context_id: context_id],
        page_opts,
        filters_acc
      )
    end

    defp resources_filter(
           %{tracking_identifier: tracking_identifier} = page_opts,
           filters_acc
         ) do
      resources_filter_next(
        :tracking_identifier,
        [tracking_identifier: tracking_identifier],
        page_opts,
        filters_acc
      )
    end

    defp resources_filter(%{tag_ids: tag_ids} = page_opts, filters_acc) do
      resources_filter_next(
        :tag_ids,
        [tag_ids: tag_ids],
        page_opts,
        filters_acc
      )
    end

    defp resources_filter(
           %{current_location: current_location_id} = page_opts,
           filters_acc
         ) do
      resources_filter_next(
        :current_location,
        [current_location_id: current_location_id],
        page_opts,
        filters_acc
      )
    end

    defp resources_filter(
           %{
             geolocation: %{
               near_point: %{lat: lat, long: long},
               distance: %{meters: distance_meters}
             }
           } = page_opts,
           filters_acc
         ) do
      # IO.inspect(geo_with_point: page_opts)

      resources_filter_next(
        :geolocation,
        {
          :near_point,
          # the API's `lat` and `long` are `Decimal`, the stored points are floats
          %Geo.Point{coordinates: {coordinate(lat), coordinate(long)}, srid: 4326},
          :distance_meters,
          distance_meters
        },
        page_opts,
        filters_acc
      )
    end

    defp resources_filter(
           %{
             geolocation: %{near_address: address} = geolocation
           } = page_opts,
           filters_acc
         ) do
      # IO.inspect(geo_with_address: page_opts)

      with {:ok, coords} <- Geocoder.call(address) do
        # IO.inspect(coords)

        resources_filter(
          Map.merge(
            page_opts,
            %{
              geolocation:
                Map.merge(geolocation, %{
                  near_point: %{lat: coords.lat, long: coords.lon},
                  distance:
                    Map.get(geolocation, :distance, %{
                      meters: @radius_default_distance
                    })
                })
            }
          ),
          filters_acc
        )
      else
        _ ->
          resources_filter_next(
            :geolocation,
            [],
            page_opts,
            filters_acc
          )
      end
    end

    defp resources_filter(
           %{
             geolocation: geolocation
           } = page_opts,
           filters_acc
         ) do
      # IO.inspect(geo_without_distance: page_opts)

      resources_filter(
        Map.merge(
          page_opts,
          %{
            geolocation:
              Map.merge(geolocation, %{
                # default to 100 km radius
                distance: %{meters: @radius_default_distance}
              })
          }
        ),
        filters_acc
      )
    end

    defp resources_filter(
           _,
           filters_acc
         ) do
      # IO.inspect(filters_query: filters_acc)

      # finally, if there's no more known params to acumulate, query with the filters
      EconomicResources.many(filters_acc)
    end

    defp resources_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when is_list(param_remove) and is_list(filter_add) do
      # IO.inspect(resources_filter_next: param_remove)
      # IO.inspect(resources_filter_add: filter_add)

      resources_filter(
        Map.drop(page_opts, param_remove),
        filters_acc ++ filter_add
      )
    end

    defp resources_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when not is_list(filter_add) do
      resources_filter_next(param_remove, [filter_add], page_opts, filters_acc)
    end

    defp resources_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when not is_list(param_remove) do
      resources_filter_next([param_remove], filter_add, page_opts, filters_acc)
    end

    # a `Decimal` from the API (or a float from the geocoder) as the float a `Geo.Point` holds
    defp coordinate(%Decimal{} = value), do: Decimal.to_float(value)
    defp coordinate(value), do: value

    ## fetchers

    def fetch_resource(info, id) do
      EconomicResources.one([
        :default,
        user: GraphQL.current_user(info),
        id: id

        # preload: :tags
      ])
    end

    @doc "The `inventoriedEconomicResources` edge of an agent, narrowed by `AgentResourceFilterParams` (`searchString` and `resourceClassification`), in SQL with the user's boundaries."
    def agent_resources(%{id: agent}, args, info) do
      current_user = GraphQL.current_user(info)

      EconomicResources.many(
        [:default, user: current_user, agent_id: agent] ++
          ValueFlows.Util.QueryFilters.from_params(Map.get(args, :filter), current_user)
      )
    end

    def agent_resources(_, _page_opts, _info) do
      {:ok, nil}
    end

    def agent_resources_edge(%{agent: agent}, %{} = page_opts, info) do
      ResolvePages.run(%ResolvePages{
        module: __MODULE__,
        fetcher: :fetch_agent_resources_edge,
        context: agent,
        page_opts: page_opts,
        info: info
      })
    end

    def fetch_agent_resources_edge(page_opts, info, ids) do
      list_resources(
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

    def spec_conforms_to_resources(
          %{conforms_to: spec_id},
          %{} = _page_opts,
          _info
        ) do
      EconomicResources.many(conforms_to: spec_id)
    end

    def spec_conforms_to_resources_edge(
          %{conforms_to: spec_id},
          %{} = page_opts,
          info
        ) do
      ResolvePages.run(%ResolvePages{
        module: __MODULE__,
        fetcher: :fetch_spec_conforms_to_resources_edge,
        context: spec_id,
        page_opts: page_opts,
        info: info
      })
    end

    def fetch_spec_conforms_to_resources_edge(page_opts, info, ids) do
      list_resources(
        page_opts,
        [
          :default,
          conforms_to: ids,
          user: GraphQL.current_user(info)
        ],
        nil,
        nil
      )
    end

    def list_resources(page_opts, base_filters, _data_filters, _cursor_type) do
      FetchPage.run(%FetchPage{
        queries: Queries,
        query: EconomicResource,
        # cursor_fn: EconomicResources.cursor(cursor_type),
        page_opts: page_opts,
        base_filters: base_filters

        # data_filters: data_filters
      })
    end

    # TODO: unused since the `economicResourcesPages` field was replaced by the `economicResources` connection
    # def fetch_resources(page_opts, info) do
    #   FetchPage.run(%FetchPage{
    #     queries: ValueFlows.EconomicResource.Queries,
    #     query: ValueFlows.EconomicResource,
    #     # preload: [:primary_accountable, :receiver, :tags],
    #     cursor_fn: & &1.id,
    #     page_opts: page_opts,
    #     base_filters: [
    #       :default,
    #       # preload: [:primary_accountable, :receiver, :tags],
    #       user: GraphQL.current_user(info)
    #     ]
    #
    #     # data_filters: [page: [desc: [followers: page_opts]]],
    #   })
    # end

    def fetch_primary_accountable_edge(%{primary_accountable_id: id}, _, info)
        when not is_nil(id) do
      # CommonResolver.context_edge(%{context_id: id}, nil, info)
      {:ok, ValueFlows.Agent.Agents.agent(id, GraphQL.current_user(info))}
    end

    def fetch_primary_accountable_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_unit_of_effort_edge(%{unit_of_effort_id: id} = thing, _, _info)
        when is_binary(id) do
      thing = repo().preload(thing, :unit_of_effort)
      {:ok, Map.get(thing, :unit_of_effort)}
    end

    def fetch_unit_of_effort_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_contained_in_edge(%{contained_in_id: id} = thing, _, _info)
        when is_binary(id) do
      thing = repo().preload(thing, :contained_in)
      {:ok, Map.get(thing, :contained_in)}
    end

    def fetch_contained_in_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_conforms_to_edge(%{conforms_to_id: id} = thing, _, _)
        when is_binary(id) do
      thing = repo().preload(thing, :conforms_to)
      {:ok, Map.get(thing, :conforms_to)}
    end

    def fetch_conforms_to_edge(_, _, _), do: {:ok, nil}

    def fetch_track_resource(_, id) when is_binary(id) do
      EconomicResources.track(id)
    end

    def fetch_track_resource(_, {id, attrs}) when is_binary(id) do
      EconomicResources.track(id, Map.get(attrs, :recurse_limit))
    end

    def fetch_trace_resource(_, id) when is_binary(id) do
      EconomicResources.trace(id)
    end

    def fetch_trace_resource(_, {id, attrs}) when is_binary(id) do
      EconomicResources.trace(id, Map.get(attrs, :recurse_limit))
    end

    # a recurse limit of 1 stops the engines after the first step
    def fetch_previous_resource(_, id) when is_binary(id), do: EconomicResources.trace(id, 1)

    def fetch_next_resource(_, id) when is_binary(id), do: EconomicResources.track(id, 1)

    def fetch_state_edge(%{state_id: id}, _, _) when is_binary(id), do: {:ok, id}

    def fetch_state_edge(_, _, _), do: {:ok, nil}

    def create_resource(%{new_inventoried_resource: resource_attrs}, info) do
      with {:ok, resource} <-
             create_resource(%{economic_resource: resource_attrs}, info) do
        {:ok, Map.get(resource, :economic_resource)}
      end
    end

    def create_resource(%{economic_resource: resource_attrs}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, uploads} <-
               Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, resource_attrs, info),
             resource_attrs = Map.merge(resource_attrs, uploads),
             resource_attrs = Map.merge(resource_attrs, %{is_public: true}),
             {:ok, resource} <- EconomicResources.create(user, resource_attrs) do
          {:ok, %{economic_resource: resource}}
        end
      end)
    end

    def update_resource(%{resource: changes}, info) do
      repo().transact_with(fn ->
        do_update(changes, info, fn resource, changes, user ->
          EconomicResources.update(resource, changes,
            current_user: user,
            upload: &Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, &1, info)
          )
        end)
      end)
    end

    defp do_update(%{id: id} = changes, info, update_fn) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, resource} <- resource(%{id: id}, info),
           {:ok, resource} <- update_fn.(resource, changes, user) do
        {:ok, %{economic_resource: resource}}
      end
    end

    def delete_resource(%{id: id}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, resource} <- resource(%{id: id}, info),
             :ok <- ValueFlows.Util.can?(user, :delete, resource),
             {:ok, _} <- EconomicResources.soft_delete(resource) do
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
