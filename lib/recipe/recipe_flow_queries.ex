defmodule ValueFlows.RecipeFlow.Queries do
  alias ValueFlows.RecipeFlow

  import Bonfire.Common.Repo.Utils, only: [match_admin: 0]
  import Bonfire.Boundaries.Queries, only: [boundarise: 3]
  import Ecto.Query

  # the pointer columns a flow can be filtered by, each by one id or a list of them
  @links ~w(recipe_input_of_id recipe_output_of_id recipe_clause_of_id recipe_reciprocal_clause_of_id)a

  def query(RecipeFlow),
    do: from(f in RecipeFlow, as: :recipe_flow)

  def query(filters),
    do: query(RecipeFlow, filters)

  def query(q, filters),
    do: filter(query(q), filters)

  def filter(q, filters) when is_list(filters),
    do: Enum.reduce(filters, q, &filter(&2, &1))

  def filter(q, :default),
    do: filter(q, order: :default)

  # user
  def filter(q, {:user, match_admin()}), do: q

  def filter(q, {:user, nil}),
    do: boundarise(q, recipe_flow.id, current_user: nil)

  def filter(q, {:user, %{id: _} = user}),
    do: boundarise(q, recipe_flow.id, current_user: user)

  # field
  def filter(q, {:id, id}) when is_binary(id),
    do: where(q, [recipe_flow: f], f.id == ^id)

  def filter(q, {:id, ids}) when is_list(ids),
    do: where(q, [recipe_flow: f], f.id in ^ids)

  def filter(q, {:creator_id, id}) when is_binary(id),
    do: where(q, [recipe_flow: f], f.creator_id == ^id)

  def filter(q, {link, id}) when link in @links and is_binary(id),
    do: where(q, [recipe_flow: f], field(f, ^link) == ^id)

  def filter(q, {link, ids}) when link in @links and is_list(ids),
    do: where(q, [recipe_flow: f], field(f, ^link) in ^ids)

  # order
  def filter(q, {:order, :default}),
    do: order_by(q, [recipe_flow: f], desc: f.id)
end
