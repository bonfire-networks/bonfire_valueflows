# SPDX-License-Identifier: AGPL-3.0-only
if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.EconomicEvent.GraphQL do
    # default to 100 km radius
    @radius_default_distance 100_000

    import Bonfire.Common.Config, only: [repo: 0]

    alias Bonfire.API.GraphQL

    alias Bonfire.API.GraphQL.ResolveField
    alias Bonfire.API.GraphQL.ResolvePages
    # alias Bonfire.API.GraphQL.ResolveRootPage
    alias Bonfire.API.GraphQL.FetchPage

    alias ValueFlows.EconomicEvent
    alias ValueFlows.EconomicEvent.EconomicEvents
    alias ValueFlows.EconomicEvent.Queries
    alias ValueFlows.Util.QueryFilters

    ## resolvers

    def simulate(%{id: _id}, _) do
      {:ok, ValueFlows.Simulate.economic_event()}
    end

    def simulate(_, _) do
      {:ok,
       Bonfire.Common.Simulation.some(
         1..5,
         &ValueFlows.Simulate.economic_event/0
       )}
    end

    def event(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_event,
        context: id,
        info: info
      })
    end

    # TODO: unused since the `economicEventsPages` field was replaced by the `economicEvents` connection
    # def events(page_opts, info) do
    #   ResolveRootPage.run(%ResolveRootPage{
    #     module: __MODULE__,
    #     fetcher: :fetch_events,
    #     page_opts: page_opts,
    #     info: info,
    #     # popularity
    #     cursor_validators: [
    #       &(is_integer(&1) and &1 >= 0),
    #       &Needle.UID.cast/1
    #     ]
    #   })
    # end

    # TODO: unused since the `economicEvents(start, limit)` list was replaced by the `economicEvents` connection
    # def all_events(_, _) do
    #   EconomicEvents.many([:default])
    # end

    @doc "Resolves the `economicEvents` Relay connection, narrowed by vf-graphql's `filter` (`EconomicEventFilterParams`): one query per page, plus a count only when `pageInfo.totalCount` is requested. Only events the user may see are listed and counted."
    def events_connection(args, info) do
      current_user = GraphQL.current_user(info)

      Queries.query(
        EconomicEvent,
        [:default, user: current_user] ++
          QueryFilters.from_params(Map.get(args, :filter), current_user)
      )
      |> GraphQL.Pagination.connection_paginate_with_count(args, info)
    end

    # TODO: no GraphQL field uses this since `economicEventsFiltered` was dropped for `economicEvents(filter)`; its Bonfire-only params (`tag_ids`, `at_location`, `geolocation`) have no vf-graphql filter
    def events_filtered(page_opts, _ \\ nil) do
      events_filter(page_opts, [])
    end

    # TODO: support several filters combined, plus pagination on filtered queries

    defp events_filter(%{agent: id} = page_opts, filters_acc) do
      events_filter_next(:agent, [agent_id: id], page_opts, filters_acc)
    end

    defp events_filter(%{provider: id} = page_opts, filters_acc) do
      events_filter_next(:provider, [provider_id: id], page_opts, filters_acc)
    end

    defp events_filter(%{receiver: id} = page_opts, filters_acc) do
      events_filter_next(:receiver, [receiver_id: id], page_opts, filters_acc)
    end

    defp events_filter(%{action: id} = page_opts, filters_acc) do
      events_filter_next(:action, [action_id: id], page_opts, filters_acc)
    end

    defp events_filter(%{in_scope_of: context_id} = page_opts, filters_acc) do
      events_filter_next(
        :in_scope_of,
        [context_id: context_id],
        page_opts,
        filters_acc
      )
    end

    defp events_filter(%{tag_ids: tag_ids} = page_opts, filters_acc) do
      events_filter_next(:tag_ids, [tag_ids: tag_ids], page_opts, filters_acc)
    end

    defp events_filter(%{at_location: at_location_id} = page_opts, filters_acc) do
      events_filter_next(
        :at_location,
        [at_location_id: at_location_id],
        page_opts,
        filters_acc
      )
    end

    defp events_filter(
           %{
             geolocation: %{
               near_point: %{lat: lat, long: long},
               distance: %{meters: distance_meters}
             }
           } = page_opts,
           filters_acc
         ) do
      events_filter_next(
        :geolocation,
        {
          :near_point,
          %Geo.Point{coordinates: {lat, long}, srid: 4326},
          :distance_meters,
          distance_meters
        },
        page_opts,
        filters_acc
      )
    end

    defp events_filter(
           %{
             geolocation: %{near_address: address} = geolocation
           } = page_opts,
           filters_acc
         ) do
      with {:ok, coords} <- Geocoder.call(address) do
        events_filter(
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
          events_filter_next(
            :geolocation,
            [],
            page_opts,
            filters_acc
          )
      end
    end

    defp events_filter(
           %{
             geolocation: geolocation
           } = page_opts,
           filters_acc
         ) do
      events_filter(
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

    defp events_filter(
           _,
           filters_acc
         ) do
      # finally, if there's no more known params to acumulate, query with the filters
      EconomicEvents.many(filters_acc)
    end

    defp events_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when is_list(param_remove) and is_list(filter_add) do
      events_filter(
        Map.drop(page_opts, param_remove),
        filters_acc ++ filter_add
      )
    end

    defp events_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when not is_list(filter_add) do
      events_filter_next(param_remove, [filter_add], page_opts, filters_acc)
    end

    defp events_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when not is_list(param_remove) do
      events_filter_next([param_remove], filter_add, page_opts, filters_acc)
    end

    def track(event, _, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_track,
        context: event,
        info: info
      })
    end

    def trace(event, _, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_trace,
        context: event,
        info: info
      })
    end

    @doc "The processes and resources one step back from the event."
    def previous(event, _, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_previous,
        context: event,
        info: info
      })
    end

    @doc "The processes and resources one step forward from the event."
    def next(event, _, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_next,
        context: event,
        info: info
      })
    end

    ## fetchers

    # a recurse limit of 1 stops the engines after the first step
    def fetch_previous(_, event), do: EconomicEvents.trace(event, 1)

    def fetch_next(_, event), do: EconomicEvents.track(event, 1)

    def fetch_event(info, id) do
      EconomicEvents.one([
        :default,
        user: GraphQL.current_user(info),
        id: id

        # preload: :tags
      ])
    end

    @doc "The `economicEvents` edge of an agent, narrowed by `AgentEventFilterParams`, in SQL with the user's boundaries."
    def agent_events(%{id: agent}, args, info) do
      current_user = GraphQL.current_user(info)

      EconomicEvents.many(
        [:default, user: current_user, agent_id: agent] ++
          QueryFilters.from_params(Map.get(args, :filter), current_user)
      )
    end

    def agent_events(_, _page_opts, _info) do
      {:ok, nil}
    end

    def agent_events_edge(%{agent: agent}, %{} = page_opts, info) do
      ResolvePages.run(%ResolvePages{
        module: __MODULE__,
        fetcher: :fetch_agent_events_edge,
        context: agent,
        page_opts: page_opts,
        info: info
      })
    end

    def fetch_agent_events_edge(page_opts, info, ids) do
      list_events(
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

    def list_events(page_opts, base_filters, _data_filters, _cursor_type) do
      FetchPage.run(%FetchPage{
        queries: Queries,
        query: EconomicEvent,
        page_opts: page_opts,
        base_filters: base_filters
      })
    end

    # TODO: unused since the `economicEventsPages` field was replaced by the `economicEvents` connection
    # def fetch_events(page_opts, info) do
    #   FetchPage.run(%FetchPage{
    #     queries: ValueFlows.EconomicEvent.Queries,
    #     query: ValueFlows.EconomicEvent,
    #     page_opts: page_opts,
    #     cursor_fn: & &1.id,
    #     base_filters: [
    #       :default,
    #       user: GraphQL.current_user(info)
    #     ]
    #   })
    # end

    def fetch_resource_inventoried_as_edge(
          %{resource_inventoried_as: {:error, _} = error},
          _,
          _
        ),
        do: error

    def fetch_resource_inventoried_as_edge(
          %{resource_inventoried_as_id: id} = thing,
          _,
          _
        )
        when not is_nil(id) do
      thing = repo().preload(thing, :resource_inventoried_as)
      {:ok, Map.get(thing, :resource_inventoried_as)}
    end

    def fetch_resource_inventoried_as_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_to_resource_inventoried_as_edge(
          %{to_resource_inventoried_as: {:error, _} = error},
          _,
          _
        ),
        do: error

    def fetch_to_resource_inventoried_as_edge(
          %{to_resource_inventoried_as_id: id} = thing,
          _,
          _
        )
        when not is_nil(id) do
      thing = repo().preload(thing, :to_resource_inventoried_as)
      {:ok, Map.get(thing, :to_resource_inventoried_as)}
    end

    def fetch_to_resource_inventoried_as_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_output_of_edge(%{output_of_id: id} = thing, _, _)
        when is_binary(id) do
      thing = repo().preload(thing, :output_of)
      {:ok, Map.get(thing, :output_of)}
    end

    def fetch_output_of_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_input_of_edge(%{input_of_id: id} = thing, _, _)
        when is_binary(id) do
      thing = repo().preload(thing, :input_of)
      {:ok, Map.get(thing, :input_of)}
    end

    def fetch_input_of_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_to_location_edge(%{to_location_id: id} = thing, _, _) when not is_nil(id) do
      thing = repo().preload(thing, :to_location)

      if module = Bonfire.Common.Extend.maybe_module(Bonfire.Geolocate.Geolocations) do
        {:ok, module.populate_coordinates(Map.get(thing, :to_location))}
      else
        {:ok, Map.get(thing, :to_location)}
      end
    end

    def fetch_to_location_edge(_, _, _), do: {:ok, nil}

    # `triggeredBy` is on Claim only, not on events
    # def fetch_triggered_by_edge(%{triggered_by_id: id} = thing, _, _)
    #     when is_binary(id) do
    #   thing = repo().preload(thing, :triggered_by)
    #   {:ok, Map.get(thing, :triggered_by)}
    # end
    #
    # def fetch_triggered_by_edge(_, _, _) do
    #   {:ok, nil}
    # end

    def fetch_corrects_edge(%{corrects_id: id} = thing, _, _)
        when is_binary(id) do
      thing = repo().preload(thing, :corrects)
      {:ok, Map.get(thing, :corrects)}
    end

    def fetch_corrects_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_track(_, {event, attrs}) do
      EconomicEvents.track(event, Map.get(attrs, :recurse_limit))
    end

    def fetch_track(_, event) do
      EconomicEvents.track(event)
    end

    def fetch_trace(_, {event, attrs}) do
      EconomicEvents.trace(event, Map.get(attrs, :recurse_limit))
    end

    def fetch_trace(_, event) do
      EconomicEvents.trace(event)
    end

    # Mutations

    def create_event(%{event: event_attrs} = params, info) do
      {intent_ids, event_attrs} = Map.pop(event_attrs, :satisfies)
      {commitment_ids, event_attrs} = Map.pop(event_attrs, :fulfills)
      {claim_ids, event_attrs} = Map.pop(event_attrs, :settles)

      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, uploads} <-
               Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, event_attrs, info),
             event_attrs = Map.merge(event_attrs, uploads),
             event_attrs = Map.merge(event_attrs, %{is_public: true}),
             {:ok, %{economic_event: event} = created} <-
               EconomicEvents.create(user, event_attrs, params),
             {:ok, _} <- ValueFlows.Planning.Satisfies.replace(user, event, intent_ids),
             {:ok, _} <- ValueFlows.Planning.Fulfills.replace(user, event, commitment_ids),
             {:ok, _} <- ValueFlows.Claim.Settles.replace(user, event, claim_ids) do
          {:ok, created}
        end
      end)
    end

    # in one transaction, so that a refused list of links leaves the other changes unsaved
    def update_event(%{event: %{id: id} = changes}, info) do
      {intent_ids, changes} = Map.pop(changes, :satisfies)
      {commitment_ids, changes} = Map.pop(changes, :fulfills)
      {claim_ids, changes} = Map.pop(changes, :settles)

      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, event} <- event(%{id: id}, info),
             {:ok, event} <-
               EconomicEvents.update(user, event, changes,
                 upload: &Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, &1, info)
               ),
             {:ok, _} <- ValueFlows.Planning.Satisfies.replace(user, event, intent_ids),
             {:ok, _} <- ValueFlows.Planning.Fulfills.replace(user, event, commitment_ids),
             {:ok, _} <- ValueFlows.Claim.Settles.replace(user, event, claim_ids) do
          {:ok, %{economic_event: event}}
        end
      end)
    end

    def delete_event(%{id: id}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, event} <- event(%{id: id}, info),
             :ok <- ValueFlows.Util.can?(user, :delete, event),
             {:ok, _} <- EconomicEvents.soft_delete(event) do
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
