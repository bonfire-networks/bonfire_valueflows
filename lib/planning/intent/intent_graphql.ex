# SPDX-License-Identifier: AGPL-3.0-only
if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.Planning.Intent.GraphQL do
    # TODO: unused since the Bonfire-only intent filters (`geolocation`) were dropped for vf-graphql's `IntentFilterParams`
    # # default to 100 km radius
    # @radius_default_distance 100_000

    import Bonfire.Common.Config, only: [repo: 0]
    # alias ValueFlows.Util

    alias Bonfire.API.GraphQL

    alias Bonfire.API.GraphQL.ResolveField
    alias Bonfire.API.GraphQL.ResolvePages
    # alias Bonfire.API.GraphQL.ResolveRootPage
    alias Bonfire.API.GraphQL.FetchPage

    alias ValueFlows.Planning.Intent
    alias ValueFlows.Planning.Intent.Intents
    alias ValueFlows.Planning.Intent.Queries
    alias ValueFlows.Util.QueryFilters
    # alias Bonfire.Common
    # alias Common.Types

    ## resolvers

    def intent(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_intent,
        context: id,
        info: info
      })
    end

    # TODO: unused since the `intentsPages` field was replaced by the `intents` connection
    # def intents(page_opts, info) do
    #   ResolveRootPage.run(%ResolveRootPage{
    #     module: __MODULE__,
    #     fetcher: :fetch_intents,
    #     page_opts: page_opts,
    #     info: info,
    #     # popularity
    #     cursor_validators: [
    #       &(is_integer(&1) and &1 >= 0),
    #       &Needle.UID.cast/1
    #     ]
    #   })
    # end

    @doc "Resolves the `intents` Relay connection, narrowed by vf-graphql's `filter` (`IntentFilterParams`) and ordered by `orderBy` (`IntentsOrder`): one query per page, plus a count only when `pageInfo.totalCount` is requested. Only intents the user may see are listed and counted."
    def intents_connection(args, info) do
      current_user = GraphQL.current_user(info)

      filters =
        QueryFilters.from_params(Map.get(args, :filter), current_user) ++
          order_filters(Map.get(args, :order_by))

      paginate_intents([:default, user: current_user] ++ filters, args, info)
    end

    # the fields of `IntentsOrder`, in the order the SDL lists them, since a map of them has none
    @order_fields ~w(name resource_quantity effort_quantity available_quantity start_time end_time due)a

    defp order_filters(%{} = order_by) do
      orders = for key <- @order_fields, dir = Map.get(order_by, key), do: {key, dir}
      if orders == [], do: [], else: [order_by: orders]
    end

    defp order_filters(_), do: []

    # TODO: unused since the `offers` and `requests` connections return proposals filtered on `purpose` (`ValueFlows.Proposal.GraphQL`), as vf-graphql does
    # @doc "Resolves the `offers` Relay connection: the intents with no receiver."
    # def offers_connection(args, info),
    #   do: paginate_intents([:default, :offer, user: GraphQL.current_user(info)], args, info)
    #
    # @doc "Resolves the `requests` Relay connection: the intents with no provider."
    # def requests_connection(args, info),
    #   do: paginate_intents([:default, :need, user: GraphQL.current_user(info)], args, info)

    defp paginate_intents(filters, args, info) do
      Queries.query(Intent, filters)
      |> GraphQL.Pagination.connection_paginate_with_count(args, info)
    end

    # TODO: unused since the `intents(filter, start, limit)` list took vf-graphql's `IntentFilterParams` and became a connection; `QueryFilters` and the query filters replace this chain, which also took Bonfire-only params (`agent`, `status`, `tagIds`, `classifiedAs`, `atLocation`, `geolocation`, `provider`, `receiver`)
    # def intents_filtered(%{filter: filters} = args, info)
    #     when is_map(filters) and filters != %{} do
    #   current_user = GraphQL.current_user(info)
    #
    #   Intents.many(
    #     [:default, user: current_user] ++
    #       intents_filter_list(
    #         filters,
    #         [limit: Map.get(args, :limit, 10), offset: Map.get(args, :start, 0)],
    #         current_user
    #       )
    #   )
    # end
    #
    # def intents_filtered(args, info) do
    #   Intents.many([
    #     :default,
    #     user: GraphQL.current_user(info),
    #     limit: Map.get(args, :limit, 10),
    #     offset: Map.get(args, :start, 0)
    #   ])
    # end
    #
    # defp intents_filter_list(%{agent: id} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:agent, [agent_id: id_or_me(id, current_user)], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{provider: id} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:provider, [provider_id: id_or_me(id, current_user)], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{receiver: id} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:receiver, [receiver_id: id_or_me(id, current_user)], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{action: id} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:action, [action_id: id], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{status: status} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:status, [status: status], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{finished: true} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:finished, [status: :closed], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{finished: false} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:finished, [status: :open], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{in_scope_of: context_id} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:in_scope_of, [context_id: context_id], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{tag_ids: tag_ids} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:tag_ids, [tag_ids: tag_ids], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{classified_as: tags} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(
    #     :classified_as,
    #     [tag_ids: Util.maybe_classification_id(current_user, tags)],
    #     page_opts,
    #     filters_acc,
    #     current_user
    #   )
    # end
    #
    # defp intents_filter_list(%{at_location: at_location_id} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:at_location, [at_location_id: at_location_id], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{start_date: date} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:start_date, [start_date: date], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(%{end_date: date} = page_opts, filters_acc, current_user) do
    #   intents_filter_next(:end_date, [end_date: date], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_list(
    #        %{geolocation: %{near_point: %{lat: lat, long: long}, distance: %{meters: distance_meters}}} = page_opts,
    #        filters_acc,
    #        current_user
    #      ) do
    #   intents_filter_next(
    #     :geolocation,
    #     # TODO: `lat` and `long` are `Decimal` in the API, so convert them to floats here
    #     {:near_point, %Geo.Point{coordinates: {lat, long}, srid: 4326}, :distance_meters, distance_meters},
    #     page_opts,
    #     filters_acc,
    #     current_user
    #   )
    # end
    #
    # defp intents_filter_list(%{geolocation: %{near_address: address} = geolocation} = page_opts, filters_acc, current_user) do
    #   with {:ok, coords} <- Geocoder.call(address) do
    #     intents_filter_list(
    #       Map.merge(page_opts, %{
    #         geolocation:
    #           Map.merge(geolocation, %{
    #             near_point: %{lat: coords.lat, long: coords.lon},
    #             distance: Map.get(geolocation, :distance, %{meters: @radius_default_distance})
    #           })
    #       }),
    #       filters_acc,
    #       current_user
    #     )
    #   else
    #     _ -> intents_filter_next(:geolocation, [], page_opts, filters_acc, current_user)
    #   end
    # end
    #
    # defp intents_filter_list(%{geolocation: geolocation} = page_opts, filters_acc, current_user) do
    #   intents_filter_list(
    #     Map.merge(page_opts, %{
    #       geolocation: Map.merge(geolocation, %{distance: %{meters: @radius_default_distance}})
    #     }),
    #     filters_acc,
    #     current_user
    #   )
    # end
    #
    # defp intents_filter_list(%{search_string: text} = page_opts, filters_acc, current_user)
    #      when is_binary(text),
    #      do: intents_filter_next(:search_string, [search: text], page_opts, filters_acc, current_user)
    #
    # defp intents_filter_list(_, filters_acc, _current_user), do: filters_acc
    #
    # defp intents_filter_next(param_remove, filter_add, page_opts, filters_acc, current_user)
    #      when is_list(param_remove) and is_list(filter_add) do
    #   intents_filter_list(Map.drop(page_opts, param_remove), filters_acc ++ filter_add, current_user)
    # end
    #
    # defp intents_filter_next(param_remove, filter_add, page_opts, filters_acc, current_user)
    #      when not is_list(filter_add) do
    #   intents_filter_next(param_remove, [filter_add], page_opts, filters_acc, current_user)
    # end
    #
    # defp intents_filter_next(param_remove, filter_add, page_opts, filters_acc, current_user)
    #      when not is_list(param_remove) do
    #   intents_filter_next([param_remove], filter_add, page_opts, filters_acc, current_user)
    # end
    #
    # defp id_or_me(["me"], current_user),
    #   do: Types.uid(current_user) || raise(Bonfire.Fail.Auth, :needs_login)
    #
    # defp id_or_me(id, _), do: id

    # TODO: unused since the `offersPages` and `needsPages` fields were replaced by the `offers` and `needs` connections
    # def offers(page_opts, info) do
    #   ResolveRootPage.run(%ResolveRootPage{
    #     module: __MODULE__,
    #     fetcher: :fetch_offers,
    #     page_opts: page_opts,
    #     info: info,
    #     # popularity
    #     cursor_validators: [
    #       &(is_integer(&1) and &1 >= 0),
    #       &Needle.UID.cast/1
    #     ]
    #   })
    # end
    #
    # def needs(page_opts, info) do
    #   ResolveRootPage.run(%ResolveRootPage{
    #     module: __MODULE__,
    #     fetcher: :fetch_needs,
    #     page_opts: page_opts,
    #     info: info,
    #     # popularity
    #     cursor_validators: [
    #       &(is_integer(&1) and &1 >= 0),
    #       &Needle.UID.cast/1
    #     ]
    #   })
    # end

    ## fetchers

    def fetch_intent(info, id) do
      Intents.by_id(id, GraphQL.current_user(info))
    end

    @doc "The `intents` edge of an agent, narrowed by `AgentIntentFilterParams`, in SQL with the user's boundaries."
    def agent_intents(%{id: agent}, args, info) do
      agent_intents_list([agent_id: agent], args, info)
    end

    def agent_intents(_, _args, _info) do
      {:ok, nil}
    end

    def provider_intents(%{id: provider}, args, info) do
      agent_intents_list([provider_id: provider], args, info)
    end

    def provider_intents(_, _args, _info) do
      {:ok, nil}
    end

    defp agent_intents_list(base_filters, args, info) do
      current_user = GraphQL.current_user(info)

      Intents.many(
        [:default, user: current_user] ++
          base_filters ++ QueryFilters.from_params(Map.get(args, :filter), current_user)
      )
    end

    def agent_intents_edge(%{id: agent}, %{} = page_opts, info) do
      ResolvePages.run(%ResolvePages{
        module: __MODULE__,
        fetcher: :fetch_agent_intents_edge,
        context: agent,
        page_opts: page_opts,
        info: info
      })
    end

    def fetch_agent_intents_edge(page_opts, info, ids) do
      list_intents(
        page_opts,
        [
          :default,
          agent_id: ids,
          user: GraphQL.current_user(info)
        ]
      )
    end

    def provider_intents_edge(%{id: provider}, %{} = page_opts, info) do
      ResolvePages.run(%ResolvePages{
        module: __MODULE__,
        fetcher: :fetch_provider_intents_edge,
        context: provider,
        page_opts: page_opts,
        info: info
      })
    end

    def fetch_provider_intents_edge(page_opts, info, ids) do
      list_intents(
        page_opts,
        [
          :default,
          provider_id: ids,
          user: GraphQL.current_user(info)
        ]
      )
    end

    def fetch_resource_inventoried_as_edge(
          %{resource_inventoried_as_id: id} = thing,
          _,
          _
        )
        when is_binary(id) do
      thing = repo().preload(thing, :resource_inventoried_as)
      {:ok, Map.get(thing, :resource_inventoried_as)}
    end

    def fetch_resource_inventoried_as_edge(_, _, _) do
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

    def fetch_output_of_edge(%{output_of_id: id} = thing, _, _)
        when is_binary(id) do
      thing = repo().preload(thing, :output_of)
      {:ok, Map.get(thing, :output_of)}
    end

    def fetch_output_of_edge(_, _, _) do
      {:ok, nil}
    end

    def list_intents(page_opts, base_filters) do
      FetchPage.run(%FetchPage{
        queries: Queries,
        query: Intent,
        # cursor_fn: Intents.cursor(cursor_type),
        page_opts: page_opts,
        base_filters: base_filters

        # data_filters: data_filters
      })
    end

    # TODO: unused since the `intentsPages`, `offersPages` and `needsPages` fields were replaced by connections
    # def fetch_intents(page_opts, info) do
    #   list_intents(
    #     page_opts,
    #     [:default, user: GraphQL.current_user(info)]
    #   )
    # end
    #
    # def fetch_offers(page_opts, info) do
    #   list_intents(
    #     page_opts,
    #     [:default, :offer, user: GraphQL.current_user(info)]
    #   )
    # end
    #
    # def fetch_needs(page_opts, info) do
    #   list_intents(
    #     page_opts,
    #     [:default, :need, user: GraphQL.current_user(info)]
    #   )
    # end

    def create_offer(%{intent: intent_attrs}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info) do
        create_intent(
          %{intent: Map.put(intent_attrs, :provider, user.id)},
          info
        )
      end
    end

    def create_need(%{intent: intent_attrs}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info) do
        create_intent(
          %{intent: Map.put(intent_attrs, :receiver, user.id)},
          info
        )
      end
    end

    def create_intent(%{intent: intent_attrs}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, uploads} <-
               Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, intent_attrs, info),
             intent_attrs = Map.merge(intent_attrs, uploads),
             intent_attrs = Map.merge(intent_attrs, %{is_public: true}),
             {:ok, intent} <- Intents.create(user, intent_attrs) do
          {:ok, %{intent: intent}}
        end
      end)
    end

    def update_intent(%{intent: %{id: id} = changes}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, intent} <- Intents.by_id(id, user),
           {:ok, intent} <-
             Intents.update(user, intent, changes, :update,
               upload: &Bonfire.API.GraphQL.CommonResolver.maybe_upload(user, &1, info)
             ) do
        {:ok, %{intent: intent}}
      end
    end

    def delete_intent(%{id: id}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, _} <- Intents.soft_delete(id, user) do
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
