defmodule ValueFlows.ProposalLists do
  @moduledoc "Creates, reads and updates proposal lists, and sets which proposals a list lists. A read applies the boundaries only with a `user:` filter."

  import Ecto.Query
  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.Proposal
  alias ValueFlows.ProposalList
  alias ValueFlows.ProposalList.Queries

  @table "vf_proposal_lists"

  @doc "Retrieves a single proposal list by filters, as `{:ok, list}` or `{:error, :not_found}`."
  def one(filters),
    do: repo().single(Queries.query(filters))

  @doc "Creates a proposal list and sets its boundaries from `to_boundaries` in the attrs, else the per-type default (private). Costs one insert and the publish."
  @spec create(struct(), ProposalList.attrs()) :: {:ok, ProposalList.t()} | {:error, term()}
  def create(creator, attrs) when is_map(attrs) do
    repo().transact_with(fn ->
      with {:ok, list} <- repo().insert(ProposalList.create_changeset(creator, attrs)),
           # the creator is the acting user, already loaded with its locality by whoever bound it: a non-public boundary classifies the list by its creator's locality
           {:ok, _activity} <-
             ValueFlows.Util.publish(creator, :create, %{list | creator: creator}, attrs: attrs) do
        {:ok, %{list | creator: creator}}
      end
    end)
  end

  @doc "Updates a proposal list. Needs `current_user:` who created it or may edit it, or an explicit `skip_boundary_check: true`; otherwise `{:error, :not_permitted}`."
  def update(%ProposalList{} = list, attrs, opts) do
    if opts[:skip_boundary_check] == true or
         (not is_nil(opts[:current_user]) and
            ValueFlows.Util.can?(opts[:current_user], :edit, list) == :ok) do
      repo().update(ProposalList.update_changeset(list, attrs))
    else
      {:error, :not_permitted}
    end
  end

  @doc "Makes the given proposals (ids or proposals) the only ones a list lists, in one transaction. `nil` leaves them as they are. Refused unless the acting user may edit the list, and with `{:error, :not_found}` if any proposal does not exist. Costs one existence count, one delete and one insert."
  def replace(_user, _list, nil), do: {:ok, :unchanged}

  def replace(user, list, proposals) when is_list(proposals) do
    ids = proposals |> Enum.map(&Bonfire.Common.Enums.id/1) |> Enum.uniq()

    with :ok <- ValueFlows.Util.can?(user, :edit, list),
         true <- count_proposals(ids) == length(ids) || {:error, :not_found} do
      repo().transact_with(fn ->
        list_id = list.id

        repo().delete_all(
          from(l in @table,
            where:
              l.list_id == type(^list_id, Needle.ULID) and
                l.proposal_id not in type(^ids, {:array, Needle.ULID})
          )
        )

        insert_links(list_id, ids)
        {:ok, ids}
      end)
    end
  end

  defp insert_links(_list_id, []), do: :ok

  defp insert_links(list_id, ids) do
    {_count, _} =
      repo().insert_all(
        @table,
        from(p in Proposal,
          where: p.id in ^ids,
          select: %{list_id: type(^list_id, Needle.ULID), proposal_id: p.id}
        ),
        on_conflict: :nothing
      )

    :ok
  end

  defp count_proposals([]), do: 0

  defp count_proposals(ids),
    do: repo().one(from(p in Proposal, where: p.id in ^ids, select: count()))

  @doc "The proposals a list lists. With a `user:` option, only those that user may read."
  def lists(list, opts \\ []) do
    Proposal.Queries.query(Proposal, filters(opts))
    |> join(:inner, [proposal: p], l in @table, on: l.proposal_id == p.id, as: :lists_link)
    |> where([lists_link: l], l.list_id == type(^list.id, Needle.ULID))
    |> repo().many()
  end

  @doc "The lists a proposal is part of. With a `user:` option, only those that user may read."
  def listed_in(proposal, opts \\ []) do
    base = if Keyword.has_key?(opts, :user), do: [:default, user: opts[:user]], else: [:default]

    Queries.query(ProposalList, base)
    |> join(:inner, [proposal_list: pl], l in @table, on: l.list_id == pl.id, as: :lists_link)
    |> where([lists_link: l], l.proposal_id == type(^proposal.id, Needle.ULID))
    |> repo().many()
  end

  defp filters(opts) do
    if Keyword.has_key?(opts, :user), do: [:default, user: opts[:user]], else: [:default]
  end
end
