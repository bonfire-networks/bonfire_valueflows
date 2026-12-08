defmodule ValueFlows.ProposalList.Queries do
  alias ValueFlows.ProposalList

  import Bonfire.Common.Repo.Utils, only: [match_admin: 0]
  import Bonfire.Boundaries.Queries, only: [boundarise: 3]
  import Ecto.Query

  def query(ProposalList),
    do: from(l in ProposalList, as: :proposal_list)

  def query(filters),
    do: query(ProposalList, filters)

  def query(q, filters),
    do: filter(query(q), filters)

  def filter(q, filters) when is_list(filters),
    do: Enum.reduce(filters, q, &filter(&2, &1))

  def filter(q, :default),
    do: filter(q, order: :default)

  # user
  def filter(q, {:user, match_admin()}), do: q

  def filter(q, {:user, nil}),
    do: boundarise(q, proposal_list.id, current_user: nil)

  def filter(q, {:user, %{id: _} = user}),
    do: boundarise(q, proposal_list.id, current_user: user)

  # field
  def filter(q, {:id, id}) when is_binary(id),
    do: where(q, [proposal_list: l], l.id == ^id)

  def filter(q, {:id, ids}) when is_list(ids),
    do: where(q, [proposal_list: l], l.id in ^ids)

  # order
  def filter(q, {:order, :default}),
    do: order_by(q, [proposal_list: l], desc: l.id)
end
