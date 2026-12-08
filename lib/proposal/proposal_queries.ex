# SPDX-License-Identifier: AGPL-3.0-only
defmodule ValueFlows.Proposal.Queries do
  alias ValueFlows.Proposal

  # alias ValueFlows.Proposal.Proposals

  import Bonfire.Common.Repo.Utils, only: [match_admin: 0]
  import Bonfire.Boundaries.Queries, only: [boundarise: 3]
  import Ecto.Query
  import Geo.PostGIS

  def query(Proposal) do
    from(c in Proposal, as: :proposal)
  end

  def query(:count) do
    from(c in Proposal, as: :proposal)
  end

  def query(filters), do: query(Proposal, filters)

  def query(q, filters), do: filter(query(q), filters)

  def queries(query, _page_opts, base_filters, data_filters, count_filters) do
    base_q = query(query, base_filters)
    data_q = filter(base_q, data_filters)
    count_q = filter(base_q, count_filters)
    {data_q, count_q}
  end

  def join_to(q, spec, join_qualifier \\ :left)

  def join_to(q, specs, jq) when is_list(specs) do
    Enum.reduce(specs, q, &join_to(&2, &1, jq))
  end

  def join_to(q, :context, jq) do
    join(q, jq, [proposal: c], c2 in assoc(c, :context), as: :context)
  end

  def join_to(q, :geolocation, jq) do
    join(q, jq, [proposal: c], g in assoc(c, :eligible_location), as: :geolocation)
  end

  ### filter/2
  ## by many

  def filter(q, filters) when is_list(filters) do
    Enum.reduce(filters, q, &filter(&2, &1))
  end

  ## by preset

  def filter(q, :default) do
    filter(q, [:deleted])

    # filter q, [:deleted, {:preload, :provider}, {:preload, :receiver}]
  end

  ## by join

  def filter(q, {:join, {join, qual}}), do: join_to(q, join, qual)
  def filter(q, {:join, join}), do: join_to(q, join)

  ## by user

  def filter(q, {:user, match_admin()}), do: q

  # `published_at` says nothing about who may read a proposal (`is_public` is always set), so its boundaries decide
  def filter(q, {:user, nil}) do
    q
    |> filter(~w(disabled private)a)
    |> boundarise(proposal.id, current_user: nil)
  end

  def filter(q, {:user, %{id: user_id} = user}) do
    q
    |> where(
      [proposal: c],
      not is_nil(c.published_at) or c.creator_id == ^user_id
    )
    |> filter(~w(disabled)a)
    # |> boundarise(proposal.id, current_user: ValueFlows.Util.as_subject(user))
    |> boundarise(proposal.id, current_user: user)
  end

  ## by status

  def filter(q, :deleted) do
    where(q, [proposal: c], is_nil(c.deleted_at))
  end

  def filter(q, :disabled) do
    where(q, [proposal: c], is_nil(c.disabled_at))
  end

  def filter(q, :private) do
    where(q, [proposal: c], not is_nil(c.published_at))
  end

  ## by field values

  def filter(q, {:id, id}) when is_binary(id) do
    where(q, [proposal: c], c.id == ^id)
  end

  def filter(q, {:id, ids}) when is_list(ids) do
    where(q, [proposal: c], c.id in ^ids)
  end

  def filter(q, {:context_id, id}) when is_binary(id) do
    where(q, [proposal: c], c.context_id == ^id)
  end

  def filter(q, {:context_id, ids}) when is_list(ids) do
    where(q, [proposal: c], c.context_id in ^ids)
  end

  def filter(q, {:agent_id, id}) when is_binary(id) do
    where(q, [proposal: c], c.creator_id == ^id)
  end

  def filter(q, {:agent_id, ids}) when is_list(ids) do
    where(q, [proposal: c], c.creator_id in ^ids)
  end

  def filter(q, {:eligible_location_id, eligible_location_id})
      when is_binary(eligible_location_id) do
    where(q, [proposal: c], c.eligible_location_id == ^eligible_location_id)
  end

  def filter(q, {:eligible_location_id, eligible_location_id})
      when is_list(eligible_location_id) do
    where(q, [proposal: c], c.eligible_location_id in ^eligible_location_id)
  end

  def filter(q, {:near_point, geom_point, :distance_meters, meters}) do
    q
    |> join_to(:geolocation)
    |> where(
      [proposal: c, geolocation: g],
      st_dwithin_in_meters(g.geom, ^geom_point, ^meters)
    )
  end

  def filter(q, {:search, text}) when is_binary(text) do
    where(q, [proposal: c], ilike(c.name, ^"%#{text}%") or ilike(c.note, ^"%#{text}%"))
  end

  def filter(q, {:purpose, {purpose, true}}) when is_binary(purpose) do
    where(q, [proposal: c], c.purpose == ^purpose)
  end

  def filter(q, {:purpose, {purpose, false}}) when is_binary(purpose) do
    where(q, [proposal: c], is_nil(c.purpose) or c.purpose != ^purpose)
  end

  def filter(q, {:purpose, purpose}) when is_binary(purpose) do
    where(q, [proposal: c], c.purpose == ^purpose)
  end

  # vf-graphql's `active`: a proposal that has begun and not ended (a missing date is open ended), or any other for `false`
  def filter(q, {:active, true}) do
    now = DateTime.utc_now()

    where(
      q,
      [proposal: c],
      (is_nil(c.has_beginning) or c.has_beginning <= ^now) and
        (is_nil(c.has_end) or c.has_end > ^now)
    )
  end

  def filter(q, {:active, false}) do
    now = DateTime.utc_now()
    where(q, [proposal: c], c.has_beginning > ^now or c.has_end <= ^now)
  end

  ## by ordering

  def filter(q, {:order, :id}) do
    filter(q, order: [desc: :id])
  end

  def filter(q, {:order, [desc: :id]}) do
    order_by(q, [proposal: c, id: id],
      desc: coalesce(id.count, 0),
      desc: c.id
    )
  end

  # grouping and counting

  def filter(q, {:group_count, key}) when is_atom(key) do
    filter(q, group: key, count: key)
  end

  def filter(q, {:group, key}) when is_atom(key) do
    group_by(q, [proposal: c], field(c, ^key))
  end

  def filter(q, {:count, key}) when is_atom(key) do
    select(q, [proposal: c], {field(c, ^key), count(c.id)})
  end

  def filter(q, other_filter),
    do: ValueFlows.Util.common_filters(q, other_filter)
end
