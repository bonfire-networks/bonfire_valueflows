defmodule ValueFlows.Agreements do
  @moduledoc "Creates and reads agreements. A read applies the boundaries only with a `user:` filter."

  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.Agreement
  alias ValueFlows.Agreement.Queries

  @doc "Retrieves a single agreement by filters, as `{:ok, agreement}` or `{:error, :not_found}`."
  def one(filters),
    do: repo().single(Queries.query(filters))

  @doc "`:ok` if every agreement given in the attrs under `keys` (such as `:clause_of`) is one the user may read, else `{:error, :not_found}`, so a link to an agreement the user cannot see is refused as if it did not exist. A key left out is not checked. Costs one query per agreement given."
  def validate_links(user, attrs, keys) do
    Enum.reduce_while(keys, :ok, fn key, :ok ->
      case Bonfire.Common.Enums.attr_get_id(attrs, key) do
        nil ->
          {:cont, :ok}

        id ->
          case one(id: id, user: user) do
            {:ok, _} -> {:cont, :ok}
            _ -> {:halt, {:error, :not_found}}
          end
      end
    end)
  end

  @doc "The commitments that are a primary clause of an agreement (`clauseOf`), only those the user may read."
  def stipulates(agreement, user),
    do: linked(&ValueFlows.Planning.Commitment.Commitments.many/1, :clause_of_id, agreement, user)

  @doc "The commitments that are a reciprocal clause of an agreement (`reciprocalClauseOf`), only those the user may read."
  def stipulates_reciprocal(agreement, user),
    do:
      linked(
        &ValueFlows.Planning.Commitment.Commitments.many/1,
        :reciprocal_clause_of_id,
        agreement,
        user
      )

  @doc "The economic events that realize an agreement (`realizationOf`), only those the user may read."
  def realizes(agreement, user),
    do:
      linked(
        &ValueFlows.EconomicEvent.EconomicEvents.many/1,
        :realization_of_id,
        agreement,
        user
      )

  @doc "The economic events that realize an agreement as reciprocal ones (`reciprocalRealizationOf`), only those the user may read."
  def realizes_reciprocal(agreement, user),
    do:
      linked(
        &ValueFlows.EconomicEvent.EconomicEvents.many/1,
        :reciprocal_realization_of_id,
        agreement,
        user
      )

  # one indexed query, under the boundaries of the user
  defp linked(many_fun, key, agreement, user) do
    {:ok, objects} = many_fun.([:default, {:user, user}, {key, agreement.id}])
    objects
  end

  @doc "Creates an agreement and sets its boundaries from `to_boundaries` in the attrs, else the per-type default (private). Costs one insert and the publish."
  @spec create(struct(), Agreement.attrs()) :: {:ok, Agreement.t()} | {:error, term()}
  def create(creator, attrs) when is_map(attrs) do
    repo().transact_with(fn ->
      with {:ok, agreement} <- repo().insert(Agreement.create_changeset(creator, attrs)),
           # the creator is the acting user, already loaded with its locality by whoever bound it: a non-public boundary classifies the agreement by its creator's locality
           {:ok, _activity} <-
             ValueFlows.Util.publish(creator, :create, %{agreement | creator: creator},
               attrs: attrs
             ) do
        {:ok, %{agreement | creator: creator}}
      end
    end)
  end
end
