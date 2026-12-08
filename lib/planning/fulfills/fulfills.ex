defmodule ValueFlows.Planning.Fulfills do
  @moduledoc "A plain link from an economic event to a commitment it fulfills, stored in `vf_fulfills`."

  import Ecto.Query
  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.EconomicEvent
  alias ValueFlows.Planning.Commitment

  @table "vf_fulfills"

  @doc "Links an event to a commitment, once. Refused unless the acting user may update the event (as provider, receiver or editor)."
  def link(user, event, commitment) do
    with :ok <- EconomicEvent.EconomicEvents.validate_may_update(user, event) do
      {_count, _} =
        repo().insert_all(
          @table,
          from(c in Commitment,
            where: c.id == ^commitment.id,
            select: %{event_id: type(^event.id, Needle.ULID), commitment_id: c.id}
          ),
          on_conflict: :nothing
        )

      {:ok, %{event_id: event.id, commitment_id: commitment.id}}
    end
  end

  @doc "Makes the given commitments (ids or commitments) the only ones an event fulfills, in one transaction. `nil` leaves the links as they are. Refused unless the acting user may update the event, and with `{:error, :not_found}` if any commitment does not exist. Costs one existence count, one delete and one insert."
  def replace(_user, _event, nil), do: {:ok, :unchanged}

  def replace(user, event, commitments) when is_list(commitments) do
    ids = commitments |> Enum.map(&Bonfire.Common.Enums.id/1) |> Enum.uniq()

    with :ok <- EconomicEvent.EconomicEvents.validate_may_update(user, event),
         true <- count_commitments(ids) == length(ids) || {:error, :not_found} do
      repo().transact_with(fn ->
        event_id = event.id

        repo().delete_all(
          from(l in @table,
            where:
              l.event_id == type(^event_id, Needle.ULID) and
                l.commitment_id not in type(^ids, {:array, Needle.ULID})
          )
        )

        {_count, _} =
          repo().insert_all(
            @table,
            from(c in Commitment,
              where: c.id in ^ids,
              select: %{event_id: type(^event_id, Needle.ULID), commitment_id: c.id}
            ),
            on_conflict: :nothing
          )

        {:ok, ids}
      end)
    end
  end

  defp count_commitments([]), do: 0

  defp count_commitments(ids),
    do: repo().one(from(c in Commitment, where: c.id in ^ids, select: count()))

  @doc "The commitments an event fulfills. With a `user:` option, only those that user may read."
  def fulfills(event, opts \\ []) do
    ValueFlows.Planning.Commitment.Queries.query(Commitment, boundary_filters(opts))
    |> join(:inner, [commitment: c], l in @table, on: l.commitment_id == c.id, as: :fulfills_link)
    |> where([fulfills_link: l], l.event_id == type(^event.id, Needle.ULID))
    |> repo().many()
  end

  @doc "The events that fulfill a commitment. With a `user:` option, only those that user may read."
  def fulfilled_by(commitment, opts \\ []) do
    ValueFlows.EconomicEvent.Queries.query(EconomicEvent, boundary_filters(opts))
    |> join(:inner, [event: e], l in @table, on: l.event_id == e.id, as: :fulfills_link)
    |> where([fulfills_link: l], l.commitment_id == type(^commitment.id, Needle.ULID))
    |> repo().many()
  end

  defp boundary_filters(opts),
    do: if(Keyword.has_key?(opts, :user), do: [:default, user: opts[:user]], else: [])
end
