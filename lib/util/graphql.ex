# SPDX-License-Identifier: AGPL-3.0-only
if Application.compile_env(:bonfire_api_graphql, :modularity) != :disabled do
  defmodule ValueFlows.Util.GraphQL do
    import Bonfire.Common.Config, only: [repo: 0]
    alias Bonfire.API.GraphQL
    use Bonfire.Common.Utils

    # the `created` field of a record without a created timestamp of its own: when its id was made, as the `DateTime` the scalar needs (the raw id timestamp is an integer of milliseconds)
    def fetch_created(%{id: id}, _, _) when is_binary(id),
      do: {:ok, Bonfire.Common.DatesTimes.date_from_pointer(id)}

    def fetch_created(_, _, _), do: {:ok, nil}

    def fetch_provider_edge(%{provider_id: id}, _, info) when not is_nil(id) do
      {:ok, ValueFlows.Agent.Agents.agent(id, GraphQL.current_user(info))}
    end

    def fetch_provider_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_receiver_edge(%{receiver_id: id}, _, info) when not is_nil(id) do
      {:ok, ValueFlows.Agent.Agents.agent(id, GraphQL.current_user(info))}
    end

    def fetch_receiver_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_classifications_edge(%{tags: _tags} = thing, _, _) do
      {:ok, ValueFlows.Util.classification_urls(thing)}
    end

    def fetch_classifications_edge(_, _, _) do
      {:ok, nil}
    end

    def fetch_resource_conforms_to_edge(
          %{resource_conforms_to_id: id} = thing,
          _,
          _
        )
        when is_binary(id) do
      thing = repo().preload(thing, :resource_conforms_to)
      {:ok, Map.get(thing, :resource_conforms_to)}
    end

    def fetch_resource_conforms_to_edge(_, _, _) do
      {:ok, nil}
    end

    # a process specification, for the types that have a `stage_id`
    def fetch_stage_edge(%{stage_id: id} = thing, _, _) when is_binary(id) do
      thing = repo().preload(thing, :stage)
      {:ok, Map.get(thing, :stage)}
    end

    def fetch_stage_edge(_, _, _), do: {:ok, nil}

    def available_quantity_edge(%{available_quantity_id: id} = thing, _, _)
        when not is_nil(id) do
      thing = repo().preload(thing, available_quantity: [:unit])
      {:ok, Map.get(thing, :available_quantity)}
    end

    def available_quantity_edge(_, _, _) do
      {:ok, nil}
    end

    def minimum_quantity_edge(%{minimum_quantity_id: id} = thing, _, _)
        when not is_nil(id) do
      thing = repo().preload(thing, minimum_quantity: [:unit])
      {:ok, Map.get(thing, :minimum_quantity)}
    end

    def minimum_quantity_edge(_, _, _) do
      {:ok, nil}
    end

    def resource_quantity_edge(%{resource_quantity_id: id} = thing, _, _)
        when not is_nil(id) do
      thing = repo().preload(thing, resource_quantity: [:unit])
      {:ok, Map.get(thing, :resource_quantity)}
    end

    def resource_quantity_edge(_, _, _) do
      {:ok, nil}
    end

    def effort_quantity_edge(%{effort_quantity_id: id} = thing, _, _)
        when not is_nil(id) do
      thing = repo().preload(thing, effort_quantity: [:unit])
      {:ok, Map.get(thing, :effort_quantity)}
    end

    def effort_quantity_edge(_, _, _) do
      {:ok, nil}
    end

    def accounting_quantity_edge(%{accounting_quantity_id: id} = thing, _, _)
        when not is_nil(id) do
      thing = repo().preload(thing, accounting_quantity: [:unit])
      {:ok, Map.get(thing, :accounting_quantity)}
    end

    def accounting_quantity_edge(_, _, _) do
      {:ok, nil}
    end

    def onhand_quantity_edge(%{onhand_quantity_id: id} = thing, _, _)
        when not is_nil(id) do
      thing = repo().preload(thing, onhand_quantity: [:unit])
      {:ok, Map.get(thing, :onhand_quantity)}
    end

    def onhand_quantity_edge(_, _, _), do: {:ok, nil}

    def image_content_url(%{image_id: id} = thing, _, _info)
        when not is_nil(id) do
      {:ok, ValueFlows.Util.image_url(thing)}
    end

    def image_content_url(_, _, _), do: {:ok, nil}

    @doc "The image URLs of a thing, batched: one query for all the things of a page."
    def image_list_urls(%{id: id}, _, _info) when is_binary(id) do
      Absinthe.Resolution.Helpers.batch(
        {__MODULE__, :fetch_image_list_urls, nil},
        id,
        fn urls_by_id -> {:ok, Map.get(urls_by_id, id, [])} end
      )
    end

    def image_list_urls(_, _, _), do: {:ok, []}

    def fetch_image_list_urls(_, ids), do: ValueFlows.Util.image_list_urls_by_id(ids)
  end
end
