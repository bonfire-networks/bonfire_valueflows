defmodule ValueFlows.RecipeProcess.Queries do
  alias ValueFlows.RecipeProcess

  import Bonfire.Common.Repo.Utils, only: [match_admin: 0]
  import Bonfire.Boundaries.Queries, only: [boundarise: 3]
  import Ecto.Query

  def query(RecipeProcess),
    do: from(p in RecipeProcess, as: :recipe_process)

  def query(filters),
    do: query(RecipeProcess, filters)

  def query(q, filters),
    do: filter(query(q), filters)

  def filter(q, filters) when is_list(filters),
    do: Enum.reduce(filters, q, &filter(&2, &1))

  def filter(q, :default),
    do: filter(q, order: :default)

  # user
  def filter(q, {:user, match_admin()}), do: q

  def filter(q, {:user, nil}),
    do: boundarise(q, recipe_process.id, current_user: nil)

  def filter(q, {:user, %{id: _} = user}),
    do: boundarise(q, recipe_process.id, current_user: user)

  # field
  def filter(q, {:id, id}) when is_binary(id),
    do: where(q, [recipe_process: p], p.id == ^id)

  def filter(q, {:id, ids}) when is_list(ids),
    do: where(q, [recipe_process: p], p.id in ^ids)

  def filter(q, {:creator_id, id}) when is_binary(id),
    do: where(q, [recipe_process: p], p.creator_id == ^id)

  def filter(q, {:search, text}) when is_binary(text),
    do: where(q, [recipe_process: p], ilike(p.name, ^"%#{text}%") or ilike(p.note, ^"%#{text}%"))

  # order
  def filter(q, {:order, :default}),
    do: order_by(q, [recipe_process: p], desc: p.id)
end
