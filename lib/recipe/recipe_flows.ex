defmodule ValueFlows.RecipeFlows do
  @moduledoc "Creates, reads, updates and deletes recipe flows. A read applies the boundaries only with a `user:` filter."

  use Bonfire.Common.Utils, only: [e: 3, e: 4]

  import Bonfire.Common.Config, only: [repo: 0]

  alias Bonfire.API.GraphQL.Fields

  alias ValueFlows.RecipeFlow
  alias ValueFlows.RecipeFlow.Queries

  @doc "Retrieves a single recipe flow by filters, as `{:ok, flow}` or `{:error, :not_found}`."
  def one(filters),
    do: repo().single(Queries.query(filters))

  @doc "Retrieves the recipe flows matching the filters, as `{:ok, flows}`."
  def many(filters \\ []),
    do: {:ok, repo().many(Queries.query(RecipeFlow, filters))}

  @doc "The recipe flows matching the filters, grouped by `group_fn`, for batched edges."
  def fields(group_fn, filters \\ []) when is_function(group_fn, 1) do
    {:ok, flows} = many(filters)
    {:ok, Fields.new(flows, group_fn)}
  end

  @doc "Creates a recipe flow and sets its boundaries from `to_boundaries` in the attrs, else the creator's default. Costs one insert, one per quantity, and the publish."
  @spec create(struct(), RecipeFlow.attrs()) :: {:ok, RecipeFlow.t()} | {:error, term()}
  def create(creator, attrs) when is_map(attrs) do
    repo().transact_with(fn ->
      with {:ok, flow} <-
             repo().insert(RecipeFlow.create_changeset(creator, prepare_attrs(attrs, creator))),
           # the creator is the acting user, already loaded with its locality by whoever bound it: a non-public boundary classifies the flow by its creator's locality
           {:ok, _activity} <-
             ValueFlows.Util.publish(creator, :create, %{flow | creator: creator}, attrs: attrs) do
        {:ok, %{flow | creator: creator}}
      end
    end)
  end

  @doc "Updates a recipe flow. Needs `current_user:` who created it or may edit it, or an explicit `skip_boundary_check: true`; otherwise `{:error, :not_permitted}`."
  def update(%RecipeFlow{} = flow, attrs, opts) do
    if opts[:skip_boundary_check] == true or
         (not is_nil(opts[:current_user]) and
            ValueFlows.Util.can?(opts[:current_user], :edit, flow) == :ok) do
      repo().update(RecipeFlow.update_changeset(flow, prepare_attrs(attrs, opts[:current_user])))
    else
      {:error, :not_permitted}
    end
  end

  defp prepare_attrs(attrs, user) do
    attrs
    |> Bonfire.Common.Enums.maybe_put(
      :action_id,
      e(attrs, :action, :id, e(attrs, :action, nil))
      |> ValueFlows.Knowledge.Action.Actions.id()
    )
    |> Bonfire.Common.Enums.maybe_put(
      :resource_conforms_to_id,
      Bonfire.Common.Enums.attr_get_id(attrs, :resource_conforms_to)
    )
    |> Bonfire.Common.Enums.maybe_put(:stage_id, Bonfire.Common.Enums.attr_get_id(attrs, :stage))
    |> Bonfire.Common.Enums.maybe_put(
      :recipe_input_of_id,
      Bonfire.Common.Enums.attr_get_id(attrs, :recipe_input_of)
    )
    |> Bonfire.Common.Enums.maybe_put(
      :recipe_output_of_id,
      Bonfire.Common.Enums.attr_get_id(attrs, :recipe_output_of)
    )
    |> Bonfire.Common.Enums.maybe_put(
      :recipe_clause_of_id,
      Bonfire.Common.Enums.attr_get_id(attrs, :recipe_clause_of)
    )
    |> Bonfire.Common.Enums.maybe_put(
      :recipe_reciprocal_clause_of_id,
      Bonfire.Common.Enums.attr_get_id(attrs, :recipe_reciprocal_clause_of)
    )
    |> ValueFlows.Util.parse_measurement_attrs(user)
  end

  @doc "Deletes a recipe flow, if the user may delete it, else `{:error, :not_permitted}`."
  def soft_delete(%RecipeFlow{} = flow, user) do
    with :ok <- ValueFlows.Util.can?(user, :delete, flow) do
      repo().transact_with(fn ->
        with {:ok, flow} <- Bonfire.Common.Repo.Delete.soft_delete(flow),
             {:ok, _} <- ValueFlows.Util.publish(flow, :deleted) do
          {:ok, flow}
        end
      end)
    end
  end
end
