defmodule ValueFlows.Proposal.Publishes do
  @moduledoc "A plain link from a proposal to an intent it publishes (what is offered or requested) or to a reciprocal one (the price), stored in `vf_proposal_publishes` with a `reciprocal` flag."

  import Ecto.Query
  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.Planning.Intent
  alias ValueFlows.Proposal

  @table "vf_proposal_publishes"

  @doc "Links an intent to a proposal, once, as a reciprocal intent or (the default) a published one. Refused unless the acting user may edit the proposal."
  def link(user, proposal, intent, reciprocal \\ false) do
    with :ok <- ValueFlows.Util.can?(user, :edit, proposal) do
      insert_links(proposal.id, [intent.id], reciprocal)
      {:ok, %{proposal_id: proposal.id, intent_id: intent.id, reciprocal: reciprocal}}
    end
  end

  @doc "Makes the given intents (ids or intents) the only ones of one side (`reciprocal` true or false) of a proposal, in one transaction. `nil` leaves them as they are. Refused unless the acting user may edit the proposal, and with `{:error, :not_found}` if any intent does not exist. Costs one existence count, one delete and one insert."
  def replace(_user, _proposal, nil, _reciprocal), do: {:ok, :unchanged}

  def replace(user, proposal, intents, reciprocal) when is_list(intents) do
    ids = intents |> Enum.map(&Bonfire.Common.Enums.id/1) |> Enum.uniq()

    with :ok <- ValueFlows.Util.can?(user, :edit, proposal),
         true <- count_intents(ids) == length(ids) || {:error, :not_found} do
      repo().transact_with(fn ->
        proposal_id = proposal.id

        repo().delete_all(
          from(l in @table,
            where:
              l.proposal_id == type(^proposal_id, Needle.ULID) and l.reciprocal == ^reciprocal and
                l.intent_id not in type(^ids, {:array, Needle.ULID})
          )
        )

        insert_links(proposal_id, ids, reciprocal)
        {:ok, ids}
      end)
    end
  end

  defp insert_links(_proposal_id, [], _reciprocal), do: :ok

  defp insert_links(proposal_id, ids, reciprocal) do
    {_count, _} =
      repo().insert_all(
        @table,
        from(i in Intent,
          where: i.id in ^ids,
          select: %{
            proposal_id: type(^proposal_id, Needle.ULID),
            intent_id: i.id,
            reciprocal: type(^reciprocal, :boolean)
          }
        ),
        on_conflict: :nothing
      )

    :ok
  end

  defp count_intents([]), do: 0

  defp count_intents(ids),
    do: repo().one(from(i in Intent, where: i.id in ^ids, select: count()))

  @doc "The intents a proposal publishes. With a `user:` option, only those that user may read."
  def publishes(proposal, opts \\ []), do: intents(proposal, false, opts)

  @doc "The reciprocal intents of a proposal. With a `user:` option, only those that user may read."
  def reciprocal(proposal, opts \\ []), do: intents(proposal, true, opts)

  defp intents(proposal, reciprocal, opts) do
    ValueFlows.Planning.Intent.Queries.query(Intent, filters(opts))
    |> join(:inner, [intent: i], l in @table, on: l.intent_id == i.id, as: :publishes_link)
    |> where(
      [publishes_link: l],
      l.proposal_id == type(^proposal.id, Needle.ULID) and l.reciprocal == ^reciprocal
    )
    |> repo().many()
  end

  @doc "The proposals an intent is published in, as a published or a reciprocal intent. With a `user:` option, only those that user may read."
  def published_in(intent, opts \\ []) do
    Proposal.Queries.query(Proposal, filters(opts))
    |> join(:inner, [proposal: p], l in @table, on: l.proposal_id == p.id, as: :publishes_link)
    |> where([publishes_link: l], l.intent_id == type(^intent.id, Needle.ULID))
    |> distinct([proposal: p], p.id)
    |> repo().many()
  end

  defp filters(opts) do
    if Keyword.has_key?(opts, :user), do: [:default, user: opts[:user]], else: [:default]
  end
end
