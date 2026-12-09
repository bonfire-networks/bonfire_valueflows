defmodule ValueFlows.Claim.Settles do
  @moduledoc "A plain link from an economic event to a claim it settles, stored in `vf_settles`."

  import Ecto.Query
  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.EconomicEvent
  alias ValueFlows.Claim

  @table "vf_settles"

  @doc "Links an event to a claim, once. Refused unless the acting user may update the event (as provider, receiver or editor)."
  def link(user, event, claim) do
    with :ok <- EconomicEvent.EconomicEvents.validate_may_update(user, event) do
      {_count, _} =
        repo().insert_all(
          @table,
          from(c in Claim,
            where: c.id == ^claim.id,
            select: %{event_id: type(^event.id, Needle.ULID), claim_id: c.id}
          ),
          on_conflict: :nothing
        )

      {:ok, %{event_id: event.id, claim_id: claim.id}}
    end
  end

  @doc "Makes the given claims (ids or claims) the only ones an event settles, in one transaction. `nil` leaves the links as they are. Refused unless the acting user may update the event, and with `{:error, :not_found}` if any claim does not exist. Costs one existence count, one delete and one insert."
  def replace(_user, _event, nil), do: {:ok, :unchanged}

  def replace(user, event, claims) when is_list(claims) do
    ids = claims |> Enum.map(&Bonfire.Common.Enums.id/1) |> Enum.uniq()

    with :ok <- EconomicEvent.EconomicEvents.validate_may_update(user, event),
         true <- count_claims(ids) == length(ids) || {:error, :not_found} do
      repo().transact_with(fn ->
        event_id = event.id

        repo().delete_all(
          from(l in @table,
            where:
              l.event_id == type(^event_id, Needle.ULID) and
                l.claim_id not in type(^ids, {:array, Needle.ULID})
          )
        )

        {_count, _} =
          repo().insert_all(
            @table,
            from(c in Claim,
              where: c.id in ^ids,
              select: %{event_id: type(^event_id, Needle.ULID), claim_id: c.id}
            ),
            on_conflict: :nothing
          )

        {:ok, ids}
      end)
    end
  end

  defp count_claims([]), do: 0

  defp count_claims(ids),
    do: repo().one(from(c in Claim, where: c.id in ^ids, select: count()))

  @doc "The claims an event settles. With a `user:` option, only those that user may read."
  def settles(event, opts \\ []) do
    ValueFlows.Claim.Queries.query(Claim, claim_filters(opts))
    |> join(:inner, [claim: c], l in @table, on: l.claim_id == c.id, as: :settles_link)
    |> where([settles_link: l], l.event_id == type(^event.id, Needle.ULID))
    |> repo().many()
  end

  @doc "The events that settle a claim. With a `user:` option, only those that user may read."
  def settled_by(claim, opts \\ []) do
    ValueFlows.EconomicEvent.Queries.query(EconomicEvent, event_filters(opts))
    |> join(:inner, [event: e], l in @table, on: l.event_id == e.id, as: :settles_link)
    |> where([settles_link: l], l.claim_id == type(^claim.id, Needle.ULID))
    |> repo().many()
  end

  # claims are read by their creator, or by anyone once published, as in the `claims` query
  defp claim_filters(opts),
    do: if(Keyword.has_key?(opts, :user), do: [:default, creator: opts[:user]], else: [])

  defp event_filters(opts),
    do: if(Keyword.has_key?(opts, :user), do: [:default, user: opts[:user]], else: [])
end
