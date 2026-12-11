defmodule ValueFlows.Recipes do
  @moduledoc "Creates, reads, updates and deletes recipes, and sets which recipe processes a recipe includes. A read applies the boundaries only with a `user:` filter."

  import Ecto.Query
  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.Recipe
  alias ValueFlows.RecipeProcess
  alias ValueFlows.Recipe.Queries

  @table "vf_recipe_includes"

  @doc "Retrieves a single recipe by filters, as `{:ok, recipe}` or `{:error, :not_found}`."
  def one(filters),
    do: repo().single(Queries.query(filters))

  @doc "Retrieves the recipes matching the filters, as `{:ok, recipes}`."
  def many(filters \\ []),
    do: {:ok, repo().many(Queries.query(Recipe, filters))}

  @doc "Creates a recipe and sets its boundaries from `to_boundaries` in the attrs, else the creator's default. `recipe_includes` (ids or recipe processes) sets the processes it includes. Costs one insert, the publish and, with `recipe_includes`, an existence count and one insert."
  @spec create(struct(), Recipe.attrs()) :: {:ok, Recipe.t()} | {:error, term()}
  def create(creator, attrs) when is_map(attrs) do
    repo().transact_with(fn ->
      with {:ok, recipe} <-
             repo().insert(Recipe.create_changeset(creator, prepare_attrs(attrs))),
           {:ok, _ids} <- set_includes(recipe, Map.get(attrs, :recipe_includes)),
           # the creator is the acting user, already loaded with its locality by whoever bound it: a non-public boundary classifies the recipe by its creator's locality
           {:ok, _activity} <-
             ValueFlows.Util.publish(creator, :create, %{recipe | creator: creator}, attrs: attrs) do
        {:ok, %{recipe | creator: creator}}
      end
    end)
  end

  @doc "Updates a recipe, and replaces the processes it includes if `recipe_includes` is given. Needs `current_user:` who created it or may edit it, or an explicit `skip_boundary_check: true`; otherwise `{:error, :not_permitted}`."
  def update(%Recipe{} = recipe, attrs, opts) do
    if opts[:skip_boundary_check] == true or
         (not is_nil(opts[:current_user]) and
            ValueFlows.Util.can?(opts[:current_user], :edit, recipe) == :ok) do
      repo().transact_with(fn ->
        with {:ok, recipe} <-
               repo().update(Recipe.update_changeset(recipe, prepare_attrs(attrs))),
             {:ok, _ids} <- set_includes(recipe, Map.get(attrs, :recipe_includes)) do
          {:ok, recipe}
        end
      end)
    else
      {:error, :not_permitted}
    end
  end

  defp prepare_attrs(attrs) do
    attrs
    |> Bonfire.Common.Enums.maybe_put(
      :primary_output_id,
      Bonfire.Common.Enums.attr_get_id(attrs, :primary_output)
    )
    |> Bonfire.Common.Enums.maybe_put(
      :context_id,
      attrs |> Map.get(:in_scope_of) |> Bonfire.Common.Enums.maybe_list(&List.first/1)
    )
  end

  @doc "Deletes a recipe, if the user may delete it, else `{:error, :not_permitted}`. The processes it included stay."
  def soft_delete(%Recipe{} = recipe, user) do
    with :ok <- ValueFlows.Util.can?(user, :delete, recipe) do
      repo().transact_with(fn ->
        with {:ok, recipe} <- Bonfire.Common.Repo.Delete.soft_delete(recipe),
             {:ok, _} <- ValueFlows.Util.publish(recipe, :deleted) do
          {:ok, recipe}
        end
      end)
    end
  end

  # nil leaves the processes as they are; a list makes them the only ones. Costs one existence count, one delete and one insert.
  defp set_includes(_recipe, nil), do: {:ok, :unchanged}

  defp set_includes(recipe, processes) when is_list(processes) do
    ids = processes |> Enum.map(&Bonfire.Common.Enums.id/1) |> Enum.uniq()

    if count_processes(ids) == length(ids) do
      recipe_id = recipe.id

      repo().delete_all(
        from(i in @table,
          where:
            i.recipe_id == type(^recipe_id, Needle.ULID) and
              i.process_id not in type(^ids, {:array, Needle.ULID})
        )
      )

      insert_includes(recipe_id, ids)
      {:ok, ids}
    else
      {:error, :not_found}
    end
  end

  defp insert_includes(_recipe_id, []), do: :ok

  defp insert_includes(recipe_id, ids) do
    {_count, _} =
      repo().insert_all(
        @table,
        from(p in RecipeProcess,
          where: p.id in ^ids,
          select: %{recipe_id: type(^recipe_id, Needle.ULID), process_id: p.id}
        ),
        on_conflict: :nothing
      )

    :ok
  end

  defp count_processes([]), do: 0

  defp count_processes(ids),
    do: repo().one(from(p in RecipeProcess, where: p.id in ^ids, select: count()))

  @doc "The recipe processes a recipe includes. With a `user:` option, only those that user may read."
  def includes(recipe, opts \\ []) do
    {:ok, includes_by_recipe([recipe.id], opts) |> Map.get(recipe.id, [])}
  end

  @doc "The recipe processes several recipes include, in one query, as a map from each recipe's id to its processes. A recipe with none is not in the map. With a `user:` option, only those that user may read."
  def includes_by_recipe(recipe_ids, opts \\ []) when is_list(recipe_ids) do
    base =
      if Keyword.has_key?(opts, :user),
        do: [:default, user: opts[:user]],
        else: [:default]

    ValueFlows.RecipeProcess.Queries.query(RecipeProcess, base)
    |> join(:inner, [recipe_process: p], i in @table,
      on: i.process_id == p.id,
      as: :includes_link
    )
    |> where([includes_link: i], i.recipe_id in type(^recipe_ids, {:array, Needle.ULID}))
    |> select([recipe_process: p, includes_link: i], {type(i.recipe_id, Needle.ULID), p})
    |> repo().all()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end
end
