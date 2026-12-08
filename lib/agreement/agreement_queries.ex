defmodule ValueFlows.Agreement.Queries do
  alias ValueFlows.Agreement

  import Bonfire.Common.Repo.Utils, only: [match_admin: 0]
  import Bonfire.Boundaries.Queries, only: [boundarise: 3]
  import Ecto.Query

  def query(Agreement),
    do: from(a in Agreement, as: :agreement)

  def query(filters),
    do: query(Agreement, filters)

  def query(q, filters),
    do: filter(query(q), filters)

  def filter(q, filters) when is_list(filters),
    do: Enum.reduce(filters, q, &filter(&2, &1))

  def filter(q, :default),
    do: filter(q, order: :default)

  # user
  def filter(q, {:user, match_admin()}), do: q

  def filter(q, {:user, nil}),
    do: boundarise(q, agreement.id, current_user: nil)

  def filter(q, {:user, %{id: _} = user}),
    do: boundarise(q, agreement.id, current_user: user)

  # field
  def filter(q, {:id, id}) when is_binary(id),
    do: where(q, [agreement: a], a.id == ^id)

  def filter(q, {:id, ids}) when is_list(ids),
    do: where(q, [agreement: a], a.id in ^ids)

  def filter(q, {:context_id, id}) when is_binary(id),
    do: where(q, [agreement: a], a.context_id == ^id)

  def filter(q, {:context_id, ids}) when is_list(ids),
    do: where(q, [agreement: a], a.context_id in ^ids)

  # order
  def filter(q, {:order, :default}),
    do: order_by(q, [agreement: a], desc: a.id)
end
