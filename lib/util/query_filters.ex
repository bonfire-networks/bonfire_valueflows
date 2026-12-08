# SPDX-License-Identifier: AGPL-3.0-only
defmodule ValueFlows.Util.QueryFilters do
  @moduledoc """
  Turns the `filter` argument of vf-graphql's filtering modules (`IntentFilterParams`, `CommitmentFilterParams`, `EconomicEventFilterParams`, `ProcessFilterParams`, `ProposalFilterParams` and the agent and process edge ones) into the filters the `*.Queries` modules of each type apply in SQL, so the filtered list keeps its boundaries, paging and count.

  Every vf-graphql param maps to one query filter; a param that is not set adds nothing. Which params exist for which type is the SDL's business, so a type's `Queries` module only needs a clause for the filters its input has.
  """
  require Untangle

  alias ValueFlows.Util

  @doc "The query filters for the vf-graphql filter params `params` (a map with atom keys), as the user `current_user` may see them."
  def from_params(params, current_user \\ nil)

  def from_params(%{} = params, current_user) do
    Enum.flat_map(params, &to_filters(&1, current_user))
  end

  def from_params(_, _), do: []

  defp to_filters({:search_string, text}, _) when is_binary(text), do: [search: text]

  defp to_filters({:provider_id, ids}, _) when is_list(ids), do: [provider_id: ids]
  defp to_filters({:receiver_id, ids}, _) when is_list(ids), do: [receiver_id: ids]

  defp to_filters({:action, ids}, _) when is_list(ids) or is_binary(ids), do: [action_id: ids]

  defp to_filters({:in_scope_of, ids}, _) when is_list(ids), do: [context_id: ids]

  defp to_filters({:resource_conforms_to, ids}, _) when is_list(ids),
    do: [resource_conforms_to_id: ids]

  defp to_filters({key, uris}, user)
       when key in [:resource_classified_as, :classified_as, :resource_classification],
       do: classification_filter(uris, user)

  defp to_filters({:finished, finished?}, _) when is_boolean(finished?),
    do: [status: if(finished?, do: :closed, else: :open)]

  defp to_filters({:active, active?}, _) when is_boolean(active?), do: [active: active?]

  # a proposal's `purpose`: `false` keeps every proposal whose purpose is not that one, including those with none
  defp to_filters({:is_offer, is?}, _) when is_boolean(is?), do: [purpose: {"offer", is?}]
  defp to_filters({:is_request, is?}, _) when is_boolean(is?), do: [purpose: {"request", is?}]

  defp to_filters({:start_date, %DateTime{} = date}, _), do: [start_date: date]
  defp to_filters({:end_date, %DateTime{} = date}, _), do: [end_date: date]

  defp to_filters({_, nil}, _), do: []

  defp to_filters(other, _) do
    Untangle.warn(other, "VF filter param not handled by `QueryFilters`, skipping")
    []
  end

  # the classification URIs are stored as tags; if none of them is a known tag nothing can match, and an empty `tag_ids` would match everything
  defp classification_filter(uris, user) when is_list(uris) do
    case uris |> Util.maybe_classification_id(user) |> Enum.reject(&is_nil/1) do
      [] -> [id: []]
      ids -> [tag_ids: ids]
    end
  end

  defp classification_filter(uri, user) when is_binary(uri),
    do: classification_filter([uri], user)

  defp classification_filter(_, _), do: []
end
