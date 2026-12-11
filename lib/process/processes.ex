# SPDX-License-Identifier: AGPL-3.0-only
defmodule ValueFlows.Process.Processes do
  use Bonfire.Common.Utils, only: [maybe: 2]

  import Bonfire.Common.Config, only: [repo: 0]
  # alias Bonfire.API.GraphQL
  alias Bonfire.API.GraphQL.Fields
  alias Bonfire.API.GraphQL.Page

  alias ValueFlows.Util

  alias ValueFlows.Process
  alias ValueFlows.Process.Queries
  alias ValueFlows.Planning.Intent.Intents

  @behaviour Bonfire.Federate.ActivityPub.FederationModules
  def federation_module, do: ["ValueFlows:Process", "Process"]

  def cursor(), do: &[&1.id]
  def test_cursor(), do: &[&1["id"]]

  @doc """
  Retrieves a single one by arbitrary filters.
  Used by:
  * GraphQL Item queries
  * ActivityPub integration
  * Various parts of the codebase that need to query for this (inc. tests)
  """
  def one(filters), do: repo().single(Queries.query(Process, filters))

  @doc """
  Retrieves a list of them by arbitrary filters.
  Used by:
  * Various parts of the codebase that need to query for this (inc. tests)
  """
  def many(filters \\ []),
    do: {:ok, repo().many(Queries.query(Process, filters))}

  def fields(group_fn, filters \\ [])
      when is_function(group_fn, 1) do
    {:ok, fields} = many(filters)
    {:ok, Fields.new(fields, group_fn)}
  end

  @doc """
  Retrieves an Page of processes according to various filters

  Used by:
  * GraphQL resolver single-parent resolution
  """
  def page(
        cursor_fn,
        page_opts,
        base_filters \\ [],
        data_filters \\ [],
        count_filters \\ []
      )

  def page(
        cursor_fn,
        %{} = page_opts,
        base_filters,
        data_filters,
        count_filters
      ) do
    base_q = Queries.query(Process, base_filters)
    data_q = Queries.filter(base_q, data_filters)
    count_q = Queries.filter(base_q, count_filters)

    with {:ok, [data, counts]} <-
           repo().transact_many(all: data_q, count: count_q) do
      {:ok, Page.new(data, counts, cursor_fn, page_opts)}
    end
  end

  @doc """
  Retrieves an Pages of processes according to various filters

  Used by:
  * GraphQL resolver bulk resolution
  """
  def pages(
        cursor_fn,
        group_fn,
        page_opts,
        base_filters \\ [],
        data_filters \\ [],
        count_filters \\ []
      )

  def pages(
        cursor_fn,
        group_fn,
        page_opts,
        base_filters,
        data_filters,
        count_filters
      ) do
    Bonfire.API.GraphQL.Pagination.pages(
      Queries,
      Process,
      cursor_fn,
      group_fn,
      page_opts,
      base_filters,
      data_filters,
      count_filters
    )
  end

  def intended_inputs(%{id: id}, filters \\ []) do
    Intents.many([:default, input_of_id: id] ++ filters)
  end

  def intended_outputs(%{id: id}, filters \\ []) do
    Intents.many([:default, output_of_id: id] ++ filters)
  end

  defdelegate trace(
                event,
                recurse_limit \\ Util.default_recurse_limit(),
                recurse_counter \\ 0
              ),
              to: ValueFlows.EconomicEvent.Trace,
              as: :process

  defdelegate track(
                event,
                recurse_limit \\ Util.default_recurse_limit(),
                recurse_counter \\ 0
              ),
              to: ValueFlows.EconomicEvent.Track,
              as: :process

  defdelegate inputs(attrs, action_id \\ nil),
    to: ValueFlows.EconomicEvent.EconomicEvents,
    as: :inputs_of

  defdelegate outputs(attrs, action_id \\ nil),
    to: ValueFlows.EconomicEvent.EconomicEvents,
    as: :outputs_of

  def preload_all(%Process{} = process) do
    # shouldn't fail
    {:ok, process} = one(id: process.id, preload: :all)
    process
  end

  ## mutations

  # @spec create(any(), attrs :: map) :: {:ok, Process.t()} | {:error, Changeset.t()}
  def create(creator, inputs) when is_map(inputs) do
    repo().transact_with(fn ->
      attrs = prepare_attrs(inputs)

      with :ok <- ValueFlows.Plans.validate_links(creator, inputs, [:planned_within]),
           {:ok, process} <-
             repo().insert(Process.create_changeset(creator, attrs)),
           process <- preload_all(process),
           {:ok, process} <-
             ValueFlows.Util.try_tag_thing(creator, process, attrs),
           {:ok, _activity} <- ValueFlows.Util.publish(creator, :create, process, attrs: inputs) do
        # add my own to favourites by default
        Utils.maybe_apply(Bonfire.Social.Likes, :like, [creator, process])

        indexing_object_format(process) |> ValueFlows.Util.index_for_search(creator)

        {:ok, process}
      end
    end)
  end

  @doc "Updates a process. Needs `current_user:` who created it or may edit it, or an explicit `skip_boundary_check: true`; otherwise `{:error, :not_permitted}`."
  def update(%Process{} = process, attrs, opts) do
    if opts[:skip_boundary_check] == true or
         (not is_nil(opts[:current_user]) and
            ValueFlows.Util.can?(opts[:current_user], :edit, process) == :ok) do
      with :ok <- validate_plan_link(attrs, opts),
           {:ok, attrs} <- ValueFlows.Util.apply_upload(attrs, opts),
           do: do_update(process, attrs, opts)
    else
      {:error, :not_permitted}
    end
  end

  # an explicit skip of the boundary check skips the plan's too
  defp validate_plan_link(attrs, opts) do
    if opts[:skip_boundary_check] == true,
      do: :ok,
      else: ValueFlows.Plans.validate_links(opts[:current_user], attrs, [:planned_within])
  end

  defp do_update(process, attrs, opts) do
    repo().transact_with(fn ->
      attrs = prepare_attrs(attrs)

      with {:ok, process} <-
             repo().update(Process.update_changeset(process, attrs)),
           process <- preload_all(process),
           {:ok, process} <-
             ValueFlows.Util.try_tag_thing(
               opts[:current_user],
               process,
               attrs,
               Keyword.take(opts, [:skip_boundary_check]) ++ [replace: true]
             ),
           {:ok, _} <- ValueFlows.Util.publish(process, :update) do
        {:ok, process}
      end
    end)
  end

  def soft_delete(%Process{} = process) do
    repo().transact_with(fn ->
      with {:ok, process} <- Bonfire.Common.Repo.Delete.soft_delete(process),
           {:ok, _} <- ValueFlows.Util.publish(process, :deleted) do
        {:ok, process}
      end
    end)
  end

  def indexing_object_format(obj) do
    %{
      "index_type" => "ValueFlows.Process",
      "id" => obj.id,
      # "url" => obj.canonical_url,
      # "icon" => icon,
      "name" => obj.name,
      "summary" => Map.get(obj, :note),
      "published_at" => obj.published_at,
      "creator" => ValueFlows.Util.indexing_format_creator(obj)

      # "index_instance" => URI.parse(obj.canonical_url).host, # home instance of object
    }
  end

  def ap_publish_activity(subject, activity_name, thing) do
    ValueFlows.Util.Federation.ap_publish_activity(
      subject,
      activity_name,
      :process,
      thing,
      3,
      [
        :published_in
      ]
    )
  end

  def ap_receive_activity(creator, activity, object) do
    ValueFlows.Util.Federation.ap_receive_activity(
      creator,
      activity,
      object,
      &create/2
    )
  end

  def prepare_attrs(attrs) do
    attrs
    |> Enums.maybe_put(:based_on_id, Enums.attr_get_id(attrs, :based_on))
    |> Enums.maybe_put(:planned_within_id, Enums.attr_get_id(attrs, :planned_within))
    |> Enums.maybe_put(
      :context_id,
      attrs |> Map.get(:in_scope_of) |> maybe(&List.first/1)
    )
  end
end
