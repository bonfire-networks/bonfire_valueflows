defmodule ValueFlows.Agreements do
  @moduledoc "Creates and reads agreements. A read applies the boundaries only with a `user:` filter."

  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.Agreement
  alias ValueFlows.Agreement.Queries

  @doc "Retrieves a single agreement by filters, as `{:ok, agreement}` or `{:error, :not_found}`."
  def one(filters),
    do: repo().single(Queries.query(filters))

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
