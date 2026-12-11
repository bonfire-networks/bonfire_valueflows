defmodule ValueFlows.AgreementBundles do
  @moduledoc "Creates and reads agreement bundles, and sets which agreements a bundle bundles. A read applies the boundaries only with a `user:` filter."

  import Ecto.Query
  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.Agreement
  alias ValueFlows.AgreementBundle
  alias ValueFlows.AgreementBundle.Queries

  @doc "Retrieves a single agreement bundle by filters, as `{:ok, bundle}` or `{:error, :not_found}`."
  def one(filters),
    do: repo().single(Queries.query(filters))

  @doc """
  Creates an agreement bundle and sets its boundaries from `to_boundaries` in the attrs, else the per-type default (private). The `bundles` attr, a list of agreement ids, puts those agreements in the bundle.

  Refused with `{:error, :not_found}` if an agreement does not exist, with `{:error, :already_bundled}` if one is in another bundle (an agreement is in at most one), and when the user may not edit one. Costs one insert, the publish, and for the agreements one count, one count of those already bundled, one update and one edit check each.
  """
  @spec create(struct(), AgreementBundle.attrs()) :: {:ok, AgreementBundle.t()} | {:error, term()}
  def create(creator, attrs) when is_map(attrs) do
    {agreement_ids, attrs} = pop_bundles(attrs)

    repo().transact_with(fn ->
      with {:ok, bundle} <- repo().insert(AgreementBundle.create_changeset(creator, attrs)),
           :ok <- bundle_agreements(creator, bundle, agreement_ids),
           # the creator is the acting user, already loaded with its locality by whoever bound it: a non-public boundary classifies the bundle by its creator's locality
           {:ok, _activity} <-
             ValueFlows.Util.publish(creator, :create, %{bundle | creator: creator}, attrs: attrs) do
        {:ok, %{bundle | creator: creator}}
      end
    end)
  end

  @doc """
  Updates a bundle's name and note. The `bundles` attr, a list of agreement ids, makes those the only agreements in the bundle: the others are taken out of it. Without `bundles` the agreements stay as they are. Needs `current_user:` who created the bundle or may edit it, else `{:error, :not_permitted}`.

  Refused as in `create/2` for an unknown agreement, one in another bundle, or one the user may not edit, and then nothing is changed. Costs the update, the edit check, and for the agreements one unbundling update plus the same as `create/2`.
  """
  def update(%AgreementBundle{} = bundle, attrs, opts) when is_map(attrs) do
    user = opts[:current_user]

    if not is_nil(user) and ValueFlows.Util.can?(user, :edit, bundle) == :ok do
      {agreement_ids, attrs} = pop_bundles(attrs)

      repo().transact_with(fn ->
        with {:ok, bundle} <- repo().update(AgreementBundle.update_changeset(bundle, attrs)),
             :ok <- unbundle_others(bundle, agreement_ids),
             :ok <- bundle_agreements(user, bundle, agreement_ids) do
          {:ok, bundle}
        end
      end)
    else
      {:error, :not_permitted}
    end
  end

  defp unbundle_others(_bundle, nil), do: :ok

  defp unbundle_others(bundle, agreements) when is_list(agreements) do
    ids = agreements |> Enum.map(&Bonfire.Common.Enums.id/1) |> Enum.uniq()

    {_count, _} =
      repo().update_all(
        from(a in Agreement, where: a.bundled_in_id == ^bundle.id and a.id not in ^ids),
        set: [bundled_in_id: nil]
      )

    :ok
  end

  defp pop_bundles(attrs) do
    case Map.pop(attrs, :bundles) do
      {nil, attrs} -> Map.pop(attrs, "bundles")
      popped -> popped
    end
  end

  defp bundle_agreements(_user, _bundle, nil), do: :ok
  defp bundle_agreements(_user, _bundle, []), do: :ok

  defp bundle_agreements(user, bundle, agreements) when is_list(agreements) do
    ids = agreements |> Enum.map(&Bonfire.Common.Enums.id/1) |> Enum.uniq()
    found = repo().all(from(a in Agreement, where: a.id in ^ids))

    cond do
      length(found) != length(ids) ->
        {:error, :not_found}

      Enum.any?(found, &(not is_nil(&1.bundled_in_id) and &1.bundled_in_id != bundle.id)) ->
        {:error, :already_bundled}

      true ->
        with :ok <- may_edit_all(user, found) do
          {_count, _} =
            repo().update_all(from(a in Agreement, where: a.id in ^ids),
              set: [bundled_in_id: bundle.id]
            )

          :ok
        end
    end
  end

  defp may_edit_all(user, agreements) do
    Enum.reduce_while(agreements, :ok, fn agreement, :ok ->
      case ValueFlows.Util.can?(user, :edit, agreement) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  @doc "The agreements a bundle bundles. With a `user:` option, only those that user may read."
  def bundles(bundle, opts \\ []) do
    filters =
      if Keyword.has_key?(opts, :user), do: [:default, user: opts[:user]], else: [:default]

    ValueFlows.Agreement.Queries.query(Agreement, filters)
    |> where([agreement: a], a.bundled_in_id == ^bundle.id)
    |> repo().many()
  end

  @doc "The bundle an agreement is in, if the user may read it, else `nil`. Costs one query."
  def bundled_in(%{bundled_in_id: nil}, _user), do: nil

  def bundled_in(%{bundled_in_id: id}, user) do
    case one(id: id, user: user) do
      {:ok, bundle} -> bundle
      _ -> nil
    end
  end
end
