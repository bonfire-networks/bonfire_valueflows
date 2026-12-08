# SPDX-License-Identifier: AGPL-3.0-only
if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.Proposal.GraphQL do
    # default to 100 km radius
    @radius_default_distance 100_000

    import Bonfire.Common.Config, only: [repo: 0]
    require Ecto.Query

    alias Bonfire.API.GraphQL

    alias Bonfire.API.GraphQL.ResolveField
    # alias Bonfire.API.GraphQL.ResolveRootPage
    # alias Bonfire.API.GraphQL.FetchPage

    alias ValueFlows.Proposal.Proposals

    ## resolvers

    def proposal(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_proposal,
        context: id,
        info: info
      })
    end

    # TODO: unused since the `proposalsPages` field was replaced by the `proposals` connection
    # def proposals(page_opts, info) do
    #   ResolveRootPage.run(%ResolveRootPage{
    #     module: __MODULE__,
    #     fetcher: :fetch_proposals,
    #     page_opts: page_opts,
    #     info: info,
    #     # popularity
    #     cursor_validators: [
    #       &(is_integer(&1) and &1 >= 0),
    #       &Needle.UID.cast/1
    #     ]
    #   })
    # end

    # TODO: unused since the `proposals(start, limit)` list was replaced by the `proposals` connection
    # def all_proposals(_page_opts, info) do
    #   Proposals.many(user: GraphQL.current_user(info))
    # end

    @doc "Resolves the `proposals` Relay connection: one query per page, plus a count only when `pageInfo.totalCount` is requested. Only proposals the user may see are listed and counted."
    def proposals_connection(args, info) do
      query =
        ValueFlows.Proposal.Queries.query(ValueFlows.Proposal, [
          :default,
          user: GraphQL.current_user(info)
        ])

      Bonfire.API.GraphQL.Pagination.connection_paginate_with_count(query, args, info)
    end

    def eligible_location_edge(%{eligible_location_id: id} = proposal, _, _)
        when not is_nil(id) do
      proposal = repo().preload(proposal, :eligible_location)

      location =
        proposal
        |> Map.get(:eligible_location, nil)
        |> Bonfire.Geolocate.Geolocations.populate_coordinates()

      {:ok, location}
    end

    def eligible_location_edge(_, _, _), do: {:ok, nil}

    def fetch_created(%{created_at: created_at}, _, _), do: {:ok, created_at}
    def fetch_created(_, _, _), do: {:ok, nil}

    ## fetchers

    def fetch_proposal(info, id) do
      Proposals.one([
        :default,
        user: GraphQL.current_user(info),
        id: id

        # preload: :tags
      ])
    end

    # TODO: unused since the `proposalsPages` field was replaced by the `proposals` connection
    # def fetch_proposals(page_opts, info) do
    #   FetchPage.run(%FetchPage{
    #     queries: ValueFlows.Proposal.Queries,
    #     query: ValueFlows.Proposal,
    #     page_opts: page_opts,
    #     cursor_fn: & &1.id,
    #     base_filters: [
    #       :default,
    #       # preload: [:provider, :receiver, :tags],
    #       user: GraphQL.current_user(info)
    #     ]
    #
    #     # data_filters: [page: [desc: [followers: page_opts]]],
    #   })
    # end

    def proposals_filtered(page_opts, info \\ nil) do
      # IO.inspect(proposals_filtered: page_opts)
      proposals_filter(page_opts, user: info && GraphQL.current_user(info))
    end

    # def proposals_filtered(page_opts, _) do
    #   IO.inspect(unhandled_filtering: page_opts)
    #   all_proposals(page_opts, nil)
    # end
    # TODO: support several filters combined, plus pagination on filtered queries

    defp proposals_filter(%{agent: id} = page_opts, filters_acc) do
      proposals_filter_next(:agent, [agent_id: id], page_opts, filters_acc)
    end

    defp proposals_filter(%{in_scope_of: context_id} = page_opts, filters_acc) do
      proposals_filter_next(
        :in_scope_of,
        [context_id: context_id],
        page_opts,
        filters_acc
      )
    end

    defp proposals_filter(
           %{at_location: at_location_id} = page_opts,
           filters_acc
         ) do
      proposals_filter_next(
        :at_location,
        [eligible_location_id: at_location_id],
        page_opts,
        filters_acc
      )
    end

    defp proposals_filter(
           %{
             geolocation: %{
               near_point: %{lat: lat, long: long},
               distance: %{meters: distance_meters}
             }
           } = page_opts,
           filters_acc
         ) do
      # IO.inspect(geo_with_point: page_opts)

      proposals_filter_next(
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

    defp proposals_filter(
           %{
             geolocation: %{near_address: address} = geolocation
           } = page_opts,
           filters_acc
         ) do
      # IO.inspect(geo_with_address: page_opts)

      with {:ok, coords} <- Geocoder.call(address) do
        # IO.inspect(coords)

        proposals_filter(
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
          proposals_filter_next(
            :geolocation,
            [],
            page_opts,
            filters_acc
          )
      end
    end

    defp proposals_filter(
           %{
             geolocation: geolocation
           } = page_opts,
           filters_acc
         ) do
      # IO.inspect(geo_without_distance: page_opts)

      proposals_filter(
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

    defp proposals_filter(
           _,
           filters_acc
         ) do
      # IO.inspect(filters_query: filters_acc)

      # finally, if there's no more known params to acumulate, query with the filters
      Proposals.many(filters_acc)
    end

    defp proposals_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when is_list(param_remove) and is_list(filter_add) do
      # IO.inspect(proposals_filter_next: param_remove)
      # IO.inspect(proposals_filter_add: filter_add)

      proposals_filter(
        Map.drop(page_opts, param_remove),
        filters_acc ++ filter_add
      )
    end

    defp proposals_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when not is_list(filter_add) do
      proposals_filter_next(param_remove, [filter_add], page_opts, filters_acc)
    end

    defp proposals_filter_next(param_remove, filter_add, page_opts, filters_acc)
         when not is_list(param_remove) do
      proposals_filter_next([param_remove], filter_add, page_opts, filters_acc)
    end

    def agent_proposals(%{id: agent}, %{} = _page_opts, info) do
      proposals_filtered(%{agent: agent}, info)
    end

    def agent_proposals(_, _page_opts, _info) do
      {:ok, nil}
    end

    def create_proposal(%{proposal: attrs}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           proposal_attrs = Map.merge(attrs, %{is_public: true}),
           {:ok, proposal} <- Proposals.create(user, proposal_attrs) do
        {:ok, %{proposal: proposal}}
      end
    end

    def update_proposal(%{proposal: %{id: id} = changes}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, proposal} <- proposal(%{id: id}, info),
           {:ok, proposal} <- Proposals.update(proposal, changes, current_user: user) do
        {:ok, %{proposal: proposal}}
      end
    end

    def delete_proposal(%{id: id}, info) do
      repo().transact_with(fn ->
        with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
             {:ok, proposal} <- proposal(%{id: id}, info),
             :ok <- ValueFlows.Util.can?(user, :delete, proposal),
             {:ok, _} <- Proposals.soft_delete(proposal) do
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
