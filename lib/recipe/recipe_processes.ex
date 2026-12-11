defmodule ValueFlows.RecipeProcesses do
  @moduledoc "Creates, reads, updates and deletes recipe processes. A read applies the boundaries only with a `user:` filter."

  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.RecipeProcess
  alias ValueFlows.RecipeProcess.Queries

  @doc "Retrieves a single recipe process by filters, as `{:ok, process}` or `{:error, :not_found}`."
  def one(filters),
    do: repo().single(Queries.query(filters))

  @doc "Retrieves the recipe processes matching the filters, as `{:ok, processes}`."
  def many(filters \\ []),
    do: {:ok, repo().many(Queries.query(RecipeProcess, filters))}

  @doc "Creates a recipe process and sets its boundaries from `to_boundaries` in the attrs, else the creator's default. Costs one insert, one for a duration, and the publish."
  @spec create(struct(), RecipeProcess.attrs()) :: {:ok, RecipeProcess.t()} | {:error, term()}
  def create(creator, attrs) when is_map(attrs) do
    repo().transact_with(fn ->
      with {:ok, process} <-
             repo().insert(RecipeProcess.create_changeset(creator, prepare_attrs(attrs, creator))),
           {:ok, process} <-
             ValueFlows.Util.try_tag_thing(
               creator,
               %{process | creator: creator},
               classified_as(attrs)
             ),
           # the creator is the acting user, already loaded with its locality by whoever bound it: a non-public boundary classifies the process by its creator's locality
           {:ok, _activity} <-
             ValueFlows.Util.publish(creator, :create, %{process | creator: creator},
               attrs: attrs
             ) do
        {:ok, %{process | creator: creator}}
      end
    end)
  end

  @doc "Updates a recipe process. Needs `current_user:` who created it or may edit it, or an explicit `skip_boundary_check: true`; otherwise `{:error, :not_permitted}`. An `upload:` function in the options runs on the attrs after the permission check."
  def update(%RecipeProcess{} = process, attrs, opts) do
    if opts[:skip_boundary_check] == true or
         (not is_nil(opts[:current_user]) and
            ValueFlows.Util.can?(opts[:current_user], :edit, process) == :ok) do
      with {:ok, attrs} <- ValueFlows.Util.apply_upload(attrs, opts) do
        with {:ok, process} <-
               repo().update(
                 RecipeProcess.update_changeset(
                   process,
                   prepare_attrs(attrs, opts[:current_user])
                 )
               ) do
          ValueFlows.Util.try_tag_thing(
            opts[:current_user],
            process,
            classified_as(attrs),
            Keyword.take(opts, [:skip_boundary_check]) ++ replace_opt(attrs)
          )
        end
      end
    else
      {:error, :not_permitted}
    end
  end

  defp classified_as(attrs), do: List.wrap(Map.get(attrs, :process_classified_as))

  # an update that sends the classification replaces it, and one that omits it leaves it
  defp replace_opt(attrs),
    do: if(is_nil(Map.get(attrs, :process_classified_as)), do: [], else: [replace: true])

  defp prepare_attrs(attrs, user) do
    attrs
    |> Bonfire.Common.Enums.maybe_put(
      :process_conforms_to_id,
      Bonfire.Common.Enums.attr_get_id(attrs, :process_conforms_to)
    )
    |> Bonfire.Common.Enums.maybe_put(
      :context_id,
      attrs |> Map.get(:in_scope_of) |> Bonfire.Common.Enums.maybe_list(&List.first/1)
    )
    |> ValueFlows.Util.parse_measurement_attrs(user)
  end

  @doc "Deletes a recipe process, if the user may delete it, else `{:error, :not_permitted}`. The recipe flows that were its inputs and outputs stay, with no process, and it is no longer included in any recipe."
  def soft_delete(%RecipeProcess{} = process, user) do
    with :ok <- ValueFlows.Util.can?(user, :delete, process) do
      repo().transact_with(fn ->
        with {:ok, process} <- Bonfire.Common.Repo.Delete.soft_delete(process),
             {:ok, _} <- ValueFlows.Util.publish(process, :deleted) do
          {:ok, process}
        end
      end)
    end
  end
end
