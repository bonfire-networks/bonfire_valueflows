defmodule ValueFlows.Plans do
  @moduledoc "Creates, reads, updates and deletes plans. A read applies the boundaries only with a `user:` filter."

  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.Plan
  alias ValueFlows.Plan.Queries

  @doc "Retrieves a single plan by filters, as `{:ok, plan}` or `{:error, :not_found}`."
  def one(filters),
    do: repo().single(Queries.query(filters))

  @doc "Retrieves the plans matching the filters, as `{:ok, plans}`."
  def many(filters \\ []),
    do: {:ok, repo().many(Queries.query(Plan, filters))}

  @doc "Creates a plan and sets its boundaries from `to_boundaries` in the attrs, else the per-type default (private). Costs one insert and the publish."
  @spec create(struct(), Plan.attrs()) :: {:ok, Plan.t()} | {:error, term()}
  def create(creator, attrs) when is_map(attrs) do
    repo().transact_with(fn ->
      with {:ok, plan} <- repo().insert(Plan.create_changeset(creator, prepare_attrs(attrs))),
           # the creator is the acting user, already loaded with its locality by whoever bound it: a non-public boundary classifies the plan by its creator's locality
           {:ok, _activity} <-
             ValueFlows.Util.publish(creator, :create, %{plan | creator: creator}, attrs: attrs) do
        {:ok, %{plan | creator: creator}}
      end
    end)
  end

  @doc "`:ok` if every plan given in the attrs under `keys` (such as `:planned_within`) is one the user may edit, `{:error, :not_found}` if the user may not read it, else `{:error, :not_permitted}`. A key left out, or set to nil to unlink, is not checked. Costs one read and one boundary check per plan given."
  def validate_links(user, attrs, keys) do
    Enum.reduce_while(keys, :ok, fn key, :ok ->
      case Bonfire.Common.Enums.attr_get_id(attrs, key) do
        nil ->
          {:cont, :ok}

        id ->
          with {:ok, plan} <- one(id: id, user: user),
               :ok <- ValueFlows.Util.can?(user, :edit, plan) do
            {:cont, :ok}
          else
            error -> {:halt, error}
          end
      end
    end)
  end

  @doc "Updates a plan. Needs `current_user:` who created it or may edit it, or an explicit `skip_boundary_check: true`; otherwise `{:error, :not_permitted}`."
  def update(%Plan{} = plan, attrs, opts) do
    if opts[:skip_boundary_check] == true or
         (not is_nil(opts[:current_user]) and
            ValueFlows.Util.can?(opts[:current_user], :edit, plan) == :ok) do
      repo().update(Plan.update_changeset(plan, prepare_attrs(attrs)))
    else
      {:error, :not_permitted}
    end
  end

  defp prepare_attrs(attrs) do
    Bonfire.Common.Enums.maybe_put(
      attrs,
      :context_id,
      attrs |> Map.get(:in_scope_of) |> Bonfire.Common.Enums.maybe_list(&List.first/1)
    )
  end

  @doc "Deletes a plan, if the user may delete it, else `{:error, :not_permitted}`. The processes, commitments and intents planned within it stay, with no plan."
  def soft_delete(%Plan{} = plan, user) do
    with :ok <- ValueFlows.Util.can?(user, :delete, plan) do
      repo().transact_with(fn ->
        with {:ok, plan} <- Bonfire.Common.Repo.Delete.soft_delete(plan),
             {:ok, _} <- ValueFlows.Util.publish(plan, :deleted) do
          {:ok, plan}
        end
      end)
    end
  end
end
