# SPDX-License-Identifier: AGPL-3.0-only
defmodule ValueFlows.Planning.Intent.Queries do
  alias ValueFlows.Planning.Intent
  # alias ValueFlows.Planning.Intents

  import Bonfire.Common.Repo.Utils, only: [match_admin: 0]
  import Bonfire.Boundaries.Queries, only: [boundarise: 3]
  import Ecto.Query
  import Geo.PostGIS

  def query(schema \\ Intent)

  def query(Intent) do
    from(c in Intent,
      as: :intent,
      select_merge: %{
        is_offer: not is_nil(c.provider_id) and is_nil(c.receiver_id)
      },
      select_merge: %{
        is_need: not is_nil(c.receiver_id) and is_nil(c.provider_id)
      }
    )
  end

  def query(:count) do
    from(c in Intent, as: :intent)
  end

  def query(filters), do: query(Intent, filters)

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

  def join_to(q, :geolocation, jq) do
    join(q, jq, [intent: c], g in assoc(c, :at_location), as: :geolocation)
  end

  # def join_to(q, :like_count, jq) do
  #   join(q, jq, [intent: c], g in assoc(c, :like_count), as: :like_count)
  # end

  def join_to(q, :tags, jq) do
    join(q, jq, [intent: c], t in assoc(c, :tags), as: :tags)
  end

  def join_to(q, :effort_quantity, jq) do
    join(q, jq, [intent: c], q in assoc(c, :effort_quantity), as: :effort_quantity)
  end

  def join_to(q, :resource_quantity, jq) do
    join(q, jq, [intent: c], q in assoc(c, :resource_quantity), as: :resource_quantity)
  end

  def join_to(q, :available_quantity, jq) do
    join(q, jq, [intent: c], q in assoc(c, :available_quantity), as: :available_quantity)
  end

  def join_to(q, :minimum_quantity, jq) do
    join(q, jq, [intent: c], q in assoc(c, :minimum_quantity), as: :minimum_quantity)
  end

  def filter(q, :deleted, true) do
    where(q, [intent: c], not is_nil(c.deleted_at))
  end

  ### filter/2

  ## by many

  def filter(q, filters) when is_list(filters) do
    Enum.reduce(filters, q, &filter(&2, &1))
  end

  ## by preset

  def filter(q, :default) do
    filter(q, [:deleted, order: :default, preload: :quantities])
  end

  def filter(q, :offer) do
    where(q, [intent: c], is_nil(c.receiver_id))
  end

  def filter(q, :need) do
    where(q, [intent: c], is_nil(c.provider_id))
  end

  ## search

  def filter(q, {:search, text}) when is_binary(text) do
    where(
      q,
      [intent: c],
      ilike(c.name, ^"%#{text}%") or
        ilike(c.note, ^"%#{text}%")
    )
  end

  ## by join

  def filter(q, {:join, {join, qual}}), do: join_to(q, join, qual)
  def filter(q, {:join, join}), do: join_to(q, join)

  ## by user

  def filter(q, {:user, match_admin()}), do: q

  # `published_at` says nothing about who may read an intent (`is_public` is always set), so its boundaries decide
  def filter(q, {:user, nil}) do
    q
    |> filter(~w(disabled private)a)
    |> boundarise(intent.id, current_user: nil)
  end

  def filter(q, {:user, %{id: user_id} = user}) do
    q
    |> where(
      [intent: c],
      not is_nil(c.published_at) or c.creator_id == ^user_id
    )
    |> filter(~w(disabled)a)
    # |> boundarise(intent.id, current_user: ValueFlows.Util.as_subject(user))
    |> boundarise(intent.id, current_user: user)
  end

  ## by status

  def filter(q, :deleted) do
    where(q, [intent: c], is_nil(c.deleted_at))
  end

  def filter(q, :disabled) do
    where(q, [intent: c], is_nil(c.disabled_at))
  end

  def filter(q, :private) do
    where(q, [intent: c], not is_nil(c.published_at))
  end

  def filter(q, {:status, :open}) do
    where(q, [intent: c], c.finished == false)
  end

  def filter(q, {:status, :closed}) do
    where(q, [intent: c], c.finished == true)
  end

  def filter(q, {:status, status}) when is_binary(status) do
    # FIXME: don't do this here, convert in graphql handler
    filter(q, {:status, String.to_existing_atom(status)})
  end

  ## by field values

  def filter(q, {:cursor, [count, id]})
      when is_integer(count) and is_binary(id) do
    where(
      q,
      [intent: c, follower_count: fc],
      (fc.count == ^count and c.id >= ^id) or fc.count > ^count
    )
  end

  def filter(q, {:id, id}) when is_binary(id) do
    where(q, [intent: c], c.id == ^id)
  end

  def filter(q, {:id, ids}) when is_list(ids) do
    where(q, [intent: c], c.id in ^ids)
  end

  def filter(q, {:context_id, id}) when is_binary(id) do
    where(q, [intent: c], c.context_id == ^id)
  end

  def filter(q, {:context_id, ids}) when is_list(ids) do
    where(q, [intent: c], c.context_id in ^ids)
  end

  def filter(q, {:agent_id, id}) when is_binary(id) do
    where(
      q,
      [intent: c],
      c.provider_id == ^id or c.receiver_id == ^id or c.creator_id == ^id
    )
  end

  def filter(q, {:agent_id, ids}) when is_list(ids) do
    where(
      q,
      [intent: c],
      c.provider_id in ^ids or c.receiver_id in ^ids or c.creator_id in ^ids
    )
  end

  def filter(q, {:provider_id, id}) when is_binary(id) do
    where(q, [intent: c], c.provider_id == ^id)
  end

  def filter(q, {:provider_id, ids}) when is_list(ids) do
    where(q, [intent: c], c.provider_id in ^ids)
  end

  def filter(q, {:provider_id, :none}) do
    where(q, [intent: c], is_nil(c.provider_id))
  end

  # someone else is doing it: unassigned intents are left out too, said explicitly rather than left to how SQL compares NULL (which is also why `ids` can't contain nil: `NOT IN` with a NULL in it matches nothing)
  def filter(q, {:provider_id, {:not, ids}}) when is_list(ids) do
    where(q, [intent: c], not is_nil(c.provider_id) and c.provider_id not in ^ids)
  end

  def filter(q, {:receiver_id, id}) when is_binary(id) do
    where(q, [intent: c], c.receiver_id == ^id)
  end

  def filter(q, {:receiver_id, ids}) when is_list(ids) do
    where(q, [intent: c], c.receiver_id in ^ids)
  end

  def filter(q, {:action_id, ids}) when is_list(ids) do
    where(q, [intent: c], c.action_id in ^ids)
  end

  def filter(q, {:action_id, id}) when is_binary(id) do
    where(q, [intent: c], c.action_id == ^id)
  end

  def filter(q, {:at_location_id, at_location_id}) do
    ValueFlows.Util.with_location(q, fn q ->
      q
      |> join_to(:geolocation)
      |> preload(:at_location)
      |> where([intent: c], c.at_location_id == ^at_location_id)
    end)
  end

  def filter(q, {:near_point, geom_point, :distance_meters, meters}) do
    ValueFlows.Util.with_location(q, fn q ->
      q
      |> join_to(:geolocation)
      |> preload(:at_location)
      |> where(
        [intent: c, geolocation: g],
        st_dwithin_in_meters(g.geom, ^geom_point, ^meters)
      )
    end)
  end

  def filter(q, {:location_within, geom_point}) do
    ValueFlows.Util.with_location(q, fn q ->
      q
      |> join_to(:geolocation)
      |> preload(:at_location)
      |> where([intent: c, geolocation: g], st_within(g.geom, ^geom_point))
    end)
  end

  def filter(q, {:tag_ids, ids}) when is_list(ids) do
    # tagged with all of the tags: one EXISTS per tag
    Enum.reduce(ids, q, fn id, q ->
      where(q, exists(Bonfire.Tag.Queries.tagged_with([id], [], :intent, :id)))
    end)
  end

  def filter(q, {:tag_ids, tag_id}) when is_binary(tag_id) do
    filter(q, {:tag_ids, [tag_id]})
  end

  def filter(q, {:tag_id, tag_id}) when is_binary(tag_id) do
    filter(q, {:tag_ids, [tag_id]})
  end

  def filter(q, {:output_of_id, id}) when is_binary(id) do
    where(q, [intent: c], c.output_of_id == ^id)
  end

  def filter(q, {:input_of_id, id}) when is_binary(id) do
    where(q, [intent: c], c.input_of_id == ^id)
  end

  def filter(q, {:input_of_id, ids}) when is_list(ids) do
    where(q, [intent: c], c.input_of_id in ^ids)
  end

  def filter(q, {:output_of_id, ids}) when is_list(ids) do
    where(q, [intent: c], c.output_of_id in ^ids)
  end

  def filter(q, {:planned_within_id, id}) when is_binary(id) do
    where(q, [intent: c], c.planned_within_id == ^id)
  end

  def filter(q, {:planned_within_id, ids}) when is_list(ids) do
    where(q, [intent: c], c.planned_within_id in ^ids)
  end

  def filter(q, {:start_date, start_date}) do
    where(
      q,
      [intent: c],
      c.has_point_in_time >= ^start_date or c.has_beginning >= ^start_date
    )
  end

  def filter(q, {:end_date, end_date}) do
    where(
      q,
      [intent: c],
      c.has_point_in_time < ^end_date or c.has_end < ^end_date
    )
  end

  def filter(q, {:due_before, %DateTime{} = date}) do
    where(q, [intent: c], c.due < ^date)
  end

  def filter(q, {:resource_conforms_to_id, ids}) when is_list(ids) do
    where(q, [intent: c], c.resource_conforms_to_id in ^ids)
  end

  def filter(q, {:resource_conforms_to_id, id}) when is_binary(id) do
    where(q, [intent: c], c.resource_conforms_to_id == ^id)
  end

  ## by ordering

  # vf-graphql's `IntentsOrder`: `orders` is a keyword list of its field names (snake case) and `:asc` or `:desc`. Replaces the default order; the connection adds the id as the last tie-break, so offset cursors stay stable. A quantity sorts by its measure's number, joined (left) by the `:default` preset, else here.
  def filter(q, {:order_by, orders}) when is_list(orders) do
    Enum.reduce(orders, exclude(q, :order_by), &order_by_key(&2, &1))
  end

  def filter(q, {:order, [desc: key]}) when is_atom(key) do
    order_by(q, [intent: c], desc: field(c, ^key))
  end

  def filter(q, {:order, [asc: key]}) when is_atom(key) do
    order_by(q, [intent: c], asc: field(c, ^key))
  end

  def filter(q, {:order, [asc_nulls_last: key]}) when is_atom(key) do
    order_by(q, [intent: c], asc_nulls_last: field(c, ^key))
  end

  def filter(q, {:order, :default}) do
    order_by(q, [intent: c],
      desc: c.has_beginning,
      desc: c.has_point_in_time,
      desc: c.has_end,
      desc: c.due,
      desc: c.updated_at,
      asc: c.id
    )
  end

  def filter(q, {:order, :voted}) do
    filter(q, order: [desc: :voted])
  end

  # def filter(q, {:order, [desc: :voted]}) do
  #   q
  #   |> join_to(:like_count)
  #   |> preload(:like_count)
  #   |> order_by([intent: c, like_count: lc], desc: lc.liker_count)
  # end

  def filter(q, {:order, key}) do
    filter(q, order: [desc: key])
  end

  # grouping and counting

  def filter(q, {:group_count, key}) when is_atom(key) do
    filter(q, group: key, count: key)
  end

  def filter(q, {:group, key}) when is_atom(key) do
    group_by(q, [intent: c], field(c, ^key))
  end

  def filter(q, {:count, key}) when is_atom(key) do
    select(q, [intent: c], {field(c, ^key), count(c.id)})
  end

  def filter(q, {:preload, :all}) do
    q
    |> preload([
      :provider,
      :receiver,
      :input_of,
      :output_of,
      :creator,
      :context,
      :resource_inventoried_as,
      :resource_conforms_to
    ])
    |> ValueFlows.Util.with_location(&preload(&1, :at_location))
    |> filter({:preload, :quantities})
  end

  def filter(q, {:preload, :quantities}) do
    q
    |> join_to([:available_quantity, :minimum_quantity, :effort_quantity, :resource_quantity])
    |> preload([:available_quantity, :minimum_quantity, :effort_quantity, :resource_quantity])
  end

  # pagination

  def filter(q, {:offset, offset}) do
    offset(q, ^offset)
  end

  def filter(q, {:limit, limit}) do
    limit(q, ^limit)
  end

  def filter(q, {:paginate_id, %{after: a, limit: limit}}) do
    limit = limit + 2

    q
    |> where([intent: c], c.id >= ^a)
    |> limit(^limit)
  end

  def filter(q, {:paginate_id, %{before: b, limit: limit}}) do
    q
    |> where([intent: c], c.id <= ^b)
    |> filter(limit: limit + 2)
  end

  def filter(q, {:paginate_id, %{limit: limit}}) do
    filter(q, limit: limit + 1)
  end

  # def filter(q, {:page, [desc: [followers: page_opts]]}) do
  #   q
  #   |> filter(join: :follower_count, order: [desc: :followers])
  #   |> page(page_opts, [desc: :followers])
  #   |> select(
  #     [intent: c,  follower_count: fc],
  #     %{c | follower_count: coalesce(fc.count, 0)}
  #   )
  # end

  # defp page(q, %{after: cursor, limit: limit}, [desc: :followers]) do
  #   filter q, cursor: [followers: {:lte, cursor}], limit: limit + 2
  # end

  # defp page(q, %{before: cursor, limit: limit}, [desc: :followers]) do
  #   filter q, cursor: [followers: {:gte, cursor}], limit: limit + 2
  # end

  # defp page(q, %{limit: limit}, _), do: filter(q, limit: limit + 1)

  def filter(q, other_filter),
    do: ValueFlows.Util.common_filters(q, other_filter)

  defp order_by_key(q, {:name, dir}), do: order_by(q, [intent: c], [{^nulls_last(dir), c.name}])

  defp order_by_key(q, {:start_time, dir}),
    do: order_by(q, [intent: c], [{^nulls_last(dir), c.has_beginning}])

  defp order_by_key(q, {:end_time, dir}),
    do: order_by(q, [intent: c], [{^nulls_last(dir), c.has_end}])

  defp order_by_key(q, {:due, dir}), do: order_by(q, [intent: c], [{^nulls_last(dir), c.due}])

  defp order_by_key(q, {:resource_quantity, dir}) do
    q
    |> ensure_joined(:resource_quantity)
    |> order_by([resource_quantity: m], [{^nulls_last(dir), m.has_numerical_value}])
  end

  defp order_by_key(q, {:effort_quantity, dir}) do
    q
    |> ensure_joined(:effort_quantity)
    |> order_by([effort_quantity: m], [{^nulls_last(dir), m.has_numerical_value}])
  end

  defp order_by_key(q, {:available_quantity, dir}) do
    q
    |> ensure_joined(:available_quantity)
    |> order_by([available_quantity: m], [{^nulls_last(dir), m.has_numerical_value}])
  end

  defp ensure_joined(q, binding) do
    if has_named_binding?(q, binding), do: q, else: join_to(q, binding)
  end

  defp nulls_last(:asc), do: :asc_nulls_last
  defp nulls_last(:desc), do: :desc_nulls_last
end
