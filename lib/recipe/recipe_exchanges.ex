defmodule ValueFlows.RecipeExchanges do
  @moduledoc "Creates, reads, updates and deletes recipe exchanges. A read applies the boundaries only with a `user:` filter."

  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.RecipeExchange
  alias ValueFlows.RecipeExchange.Queries

  @doc "Retrieves a single recipe exchange by filters, as `{:ok, exchange}` or `{:error, :not_found}`."
  def one(filters),
    do: repo().single(Queries.query(filters))

  @doc "Retrieves the recipe exchanges matching the filters, as `{:ok, exchanges}`."
  def many(filters \\ []),
    do: {:ok, repo().many(Queries.query(RecipeExchange, filters))}

  @doc "Creates a recipe exchange and sets its boundaries from `to_boundaries` in the attrs, else the creator's default. Costs one insert and the publish."
  @spec create(struct(), RecipeExchange.attrs()) :: {:ok, RecipeExchange.t()} | {:error, term()}
  def create(creator, attrs) when is_map(attrs) do
    repo().transact_with(fn ->
      with {:ok, exchange} <-
             repo().insert(RecipeExchange.create_changeset(creator, prepare_attrs(attrs))),
           # the creator is the acting user, already loaded with its locality by whoever bound it: a non-public boundary classifies the exchange by its creator's locality
           {:ok, _activity} <-
             ValueFlows.Util.publish(creator, :create, %{exchange | creator: creator},
               attrs: attrs
             ) do
        {:ok, %{exchange | creator: creator}}
      end
    end)
  end

  @doc "Updates a recipe exchange. Needs `current_user:` who created it or may edit it, or an explicit `skip_boundary_check: true`; otherwise `{:error, :not_permitted}`."
  def update(%RecipeExchange{} = exchange, attrs, opts) do
    if opts[:skip_boundary_check] == true or
         (not is_nil(opts[:current_user]) and
            ValueFlows.Util.can?(opts[:current_user], :edit, exchange) == :ok) do
      repo().update(RecipeExchange.update_changeset(exchange, prepare_attrs(attrs)))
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

  @doc "Deletes a recipe exchange, if the user may delete it, else `{:error, :not_permitted}`. The recipe flows that were its clauses stay, with no exchange."
  def soft_delete(%RecipeExchange{} = exchange, user) do
    with :ok <- ValueFlows.Util.can?(user, :delete, exchange) do
      repo().transact_with(fn ->
        with {:ok, exchange} <- Bonfire.Common.Repo.Delete.soft_delete(exchange),
             {:ok, _} <- ValueFlows.Util.publish(exchange, :deleted) do
          {:ok, exchange}
        end
      end)
    end
  end
end
