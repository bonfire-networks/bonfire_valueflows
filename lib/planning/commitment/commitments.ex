defmodule ValueFlows.Planning.Commitment.Commitments do
  import Bonfire.Common.Config, only: [repo: 0]

  use Bonfire.Common.Utils,
    only: [maybe: 2, e: 3, e: 4]

  alias ValueFlows.Knowledge.Action.Actions
  alias ValueFlows.Planning.Commitment
  alias ValueFlows.Planning.Commitment.Queries

  @typep attrs :: Commitment.attrs()

  @agreement_links [:clause_of, :reciprocal_clause_of]
  @plan_links [:planned_within, :independent_demand_of]

  def one(filters),
    do: repo().single(Queries.query(filters))

  def by_id(id, user \\ nil),
    do: one([:default, user: user, id: id])

  def many(filters \\ []),
    do: {:ok, repo().many(Queries.query(Commitment, filters))}

  def fields(group_fn, filters \\ []) when is_function(group_fn, 1) do
    {:ok, commitments} = many(filters)
    {:ok, Bonfire.API.GraphQL.Fields.new(commitments, group_fn)}
  end

  def preload_all(comm) do
    {:ok, comm} = one(id: comm.id, preload: :all)
    preload_action(comm)
  end

  def preload_action(comm),
    do: Map.put(comm, :action, Actions.action!(comm.action_id))

  @spec create(any(), attrs()) ::
          {:ok, Commitment.t()} | {:error, Changeset.t()}
  def create(creator, attrs) when is_map(attrs) do
    with :ok <- ValueFlows.Agreements.validate_links(creator, attrs, @agreement_links),
         :ok <- ValueFlows.Plans.validate_links(creator, attrs, @plan_links) do
      do_create(creator, prep_attrs(attrs, creator))
    end
  end

  defp do_create(creator, attrs) do
    repo().transact_with(fn ->
      with {:ok, comm} <-
             Commitment.create_changeset(creator, attrs) |> repo().insert(),
           comm <- preload_all(%{comm | creator: creator}),
           {:ok, comm} <- ValueFlows.Util.try_tag_thing(creator, comm, attrs),
           # sets the boundaries (`to_boundaries`, default public), as for events
           {:ok, _activity} <-
             ValueFlows.Util.publish(creator, comm.action_id, %{comm | creator: creator},
               attrs: attrs
             ) do
        {:ok, comm}
      end
    end)
  end

  @spec update(struct(), String.t(), attrs()) ::
          {:ok, Commitment.t()} | {:error, any()}
  def update(user, id, changes) when is_binary(id) do
    # was `do_update(user, comm, changes)`, which skipped the edit check that the struct clause makes: reading a commitment is not the right to change it
    with {:ok, comm} <- by_id(id, user) do
      update(user, comm, changes)
    end
  end

  @spec update(struct(), Commitment.t(), attrs()) ::
          {:ok, Commitment.t()} | {:error, any()}
  def update(user, comm, changes) do
    import ValueFlows.Util, only: [can?: 2]

    with :ok <- can?(user, comm),
         :ok <- ValueFlows.Agreements.validate_links(user, changes, @agreement_links),
         :ok <- ValueFlows.Plans.validate_links(user, changes, @plan_links) do
      do_update(user, comm, changes)
    end
  end

  @spec do_update(struct(), Commitment.t(), attrs()) ::
          {:ok, Commitment.t()} | {:error, any()}
  defp do_update(user, comm, attrs) do
    attrs = prep_attrs(attrs, Map.get(comm, :creator))

    repo().transact_with(fn ->
      with {:ok, comm} <-
             Commitment.update_changeset(comm, attrs) |> repo().update(),
           comm <- preload_all(comm),
           {:ok, comm} <- ValueFlows.Util.try_tag_thing(user, comm, attrs, replace: true) do
        {:ok, comm}
      end
    end)
  end

  @spec soft_delete(struct(), String.t()) ::
          {:ok, Commitment.t()} | {:error, Changeset.t()}
  def soft_delete(id) when is_binary(id) do
    with {:ok, comm} <- by_id(id) do
      do_soft_delete(comm)
    end
  end

  @spec soft_delete(struct(), Commitment.t()) ::
          {:ok, Commitment.t()} | {:error, Changeset.t()}
  def soft_delete(comm, user) do
    import ValueFlows.Util, only: [can?: 3]

    with :ok <- can?(user, :delete, comm) do
      do_soft_delete(comm)
    end
  end

  @spec do_soft_delete(Commitment.t()) ::
          {:ok, Commitment.t()} | {:error, Chageset.t()}
  defp do_soft_delete(comm) do
    repo().transact_with(fn ->
      with {:ok, comm} <- Bonfire.Common.Repo.Delete.soft_delete(comm) do
        {:ok, comm}
      end
    end)
  end

  @spec prep_attrs(attrs(), struct()) :: attrs()
  def prep_attrs(attrs, creator \\ nil) do
    attrs
    |> Enums.maybe_put(
      :action_id,
      e(attrs, :action, :id, e(attrs, :action, nil))
      |> ValueFlows.Knowledge.Action.Actions.id()
    )
    |> Enums.maybe_put(:input_of_id, Enums.attr_get_id(attrs, :input_of))
    |> Enums.maybe_put(:output_of_id, Enums.attr_get_id(attrs, :output_of))
    # |> Enums.maybe_put(:provider_id, Util.attr_get_agent(attrs, :provider, creator))
    # |> Enums.maybe_put(:receiver_id, Util.attr_get_agent(attrs, :receiver, creator))
    # `Util` is not aliased here, so every create raised
    |> Enums.maybe_put(:provider_id, ValueFlows.Util.attr_get_agent(attrs, :provider, creator))
    |> Enums.maybe_put(:receiver_id, ValueFlows.Util.attr_get_agent(attrs, :receiver, creator))
    |> Enums.maybe_put(
      :resource_conforms_to_id,
      Enums.attr_get_id(attrs, :resource_conforms_to)
    )
    |> Enums.maybe_put(
      :resource_inventoried_as_id,
      Enums.attr_get_id(attrs, :resource_inventoried_as)
    )
    |> Enums.maybe_put(
      :context_id,
      attrs |> Map.get(:in_scope_of) |> maybe(&List.first/1)
    )
    |> Enums.maybe_put(:at_location_id, Enums.attr_get_id(attrs, :at_location))
    |> Enums.maybe_put(:stage_id, Enums.attr_get_id(attrs, :stage))
    |> Enums.maybe_put(:planned_within_id, Enums.attr_get_id(attrs, :planned_within))
    |> Enums.maybe_put(
      :independent_demand_of_id,
      Enums.attr_get_id(attrs, :independent_demand_of)
    )
    |> Enums.maybe_put(:clause_of_id, Enums.attr_get_id(attrs, :clause_of))
    |> Enums.maybe_put(:reciprocal_clause_of_id, Enums.attr_get_id(attrs, :reciprocal_clause_of))
    |> ValueFlows.Util.parse_measurement_attrs(creator)
  end
end
