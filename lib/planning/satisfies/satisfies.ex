defmodule ValueFlows.Planning.Satisfies do
  @moduledoc "A plain link from a commitment or an economic event (the satisfier) to an intent it satisfies, stored in `vf_satisfies`."

  import Ecto.Query
  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.Planning.Intent

  @table "vf_satisfies"

  @doc "Links a satisfier (a commitment or an economic event) to an intent, once. Refused unless the acting user may edit the satisfier (for an event: may update it, as provider, receiver or editor)."
  def link(user, satisfier, intent) do
    with :ok <- may_set_links(user, satisfier) do
      {_count, _} =
        repo().insert_all(
          @table,
          from(i in Intent,
            where: i.id == ^intent.id,
            select: %{satisfier_id: type(^satisfier.id, Needle.ULID), intent_id: i.id}
          ),
          on_conflict: :nothing
        )

      {:ok, %{satisfier_id: satisfier.id, intent_id: intent.id}}
    end
  end

  @doc "Makes the given intents (ids or intents) the only ones a satisfier satisfies, in one transaction. `nil` leaves the links as they are. Refused unless the acting user may edit the satisfier (for an event: may update it, as provider, receiver or editor), and with `{:error, :not_found}` if any intent does not exist. Costs one existence count, one delete and one insert."
  def replace(_user, _satisfier, nil), do: {:ok, :unchanged}

  def replace(user, satisfier, intents) when is_list(intents) do
    ids = intents |> Enum.map(&Bonfire.Common.Enums.id/1) |> Enum.uniq()

    with :ok <- may_set_links(user, satisfier),
         true <- count_intents(ids) == length(ids) || {:error, :not_found} do
      repo().transact_with(fn ->
        satisfier_id = satisfier.id

        repo().delete_all(
          from(l in @table,
            where:
              l.satisfier_id == type(^satisfier_id, Needle.ULID) and
                l.intent_id not in type(^ids, {:array, Needle.ULID})
          )
        )

        {_count, _} =
          repo().insert_all(
            @table,
            from(i in Intent,
              where: i.id in ^ids,
              select: %{satisfier_id: type(^satisfier_id, Needle.ULID), intent_id: i.id}
            ),
            on_conflict: :nothing
          )

        {:ok, ids}
      end)
    end
  end

  # an event follows its own update rule (provider or receiver, else `:edit`); a commitment needs `:edit`
  defp may_set_links(user, %ValueFlows.EconomicEvent{} = event),
    do: ValueFlows.EconomicEvent.EconomicEvents.validate_may_update(user, event)

  defp may_set_links(user, satisfier), do: ValueFlows.Util.can?(user, :edit, satisfier)

  defp count_intents([]), do: 0

  defp count_intents(ids),
    do: repo().one(from(i in Intent, where: i.id in ^ids, select: count()))

  @doc "The intents a commitment or an economic event satisfies. With a `user:` option, only those that user may read."
  def satisfies(satisfier, opts \\ []) do
    filters = if Keyword.has_key?(opts, :user), do: [:default, user: opts[:user]], else: []

    ValueFlows.Planning.Intent.Queries.query(Intent, filters)
    |> join(:inner, [intent: i], l in @table, on: l.intent_id == i.id, as: :satisfies_link)
    |> where([satisfies_link: l], l.satisfier_id == type(^satisfier.id, Needle.ULID))
    |> repo().many()
  end

  @doc "The satisfiers (commitments and economic events, as pointers) of an intent."
  def satisfied_by(intent) do
    repo().many(
      from(p in Needle.Pointer,
        join: l in "vf_satisfies",
        on: l.satisfier_id == p.id,
        where: l.intent_id == type(^intent.id, Needle.ULID)
      )
    )
  end

  @doc "The commitments and economic events that satisfy an intent, as their own structs, only those the user may read. Costs one query for the links and one per type present."
  def satisfiers(intent, user) do
    by_table = intent |> satisfied_by() |> Enum.group_by(& &1.table_id, & &1.id)

    commitments =
      load(
        by_table,
        ValueFlows.Planning.Commitment,
        &ValueFlows.Planning.Commitment.Commitments.many/1,
        user
      )

    events =
      load(
        by_table,
        ValueFlows.EconomicEvent,
        &ValueFlows.EconomicEvent.EconomicEvents.many/1,
        user
      )

    commitments ++ events
  end

  defp load(by_table, schema, many_fun, user) do
    case Map.get(by_table, schema.__pointers__(:table_id)) do
      nil ->
        []

      ids ->
        {:ok, objects} = many_fun.([:default, user: user, id: ids])
        objects
    end
  end
end
