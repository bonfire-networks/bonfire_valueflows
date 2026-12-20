# SPDX-License-Identifier: AGPL-3.0-only
defmodule ValueFlows.EconomicEvent.EconomicEvents do
  use Bonfire.Common.Utils
  use Arrows
  import Bonfire.Common.Config, only: [repo: 0]
  alias ValueFlows.Util
  # alias Bonfire.API.GraphQL
  alias Bonfire.API.GraphQL.Fields
  alias Bonfire.API.GraphQL.Page

  alias ValueFlows.EconomicEvent
  alias ValueFlows.EconomicResource.EconomicResources
  alias ValueFlows.Knowledge.ResourceSpecification.ResourceSpecifications
  alias ValueFlows.EconomicEvent.Queries
  alias ValueFlows.EconomicEvent.EventSideEffects

  alias ValueFlows.ValueCalculation.ValueCalculations

  import Bonfire.Fail

  import Untangle

  @behaviour Bonfire.Federate.ActivityPub.FederationModules
  def federation_module, do: ["ValueFlows:EconomicEvent", "EconomicEvent"]

  def cursor(), do: &[&1.id]
  def test_cursor(), do: &[&1["id"]]

  @doc """
  Retrieves a single one by arbitrary filters.
  Used by:
  * GraphQL Item queries
  * ActivityPub integration
  * Various parts of the codebase that need to query for this (inc. tests)
  """
  def one(filters), do: repo().single(Queries.query(EconomicEvent, filters))

  @doc """
  Retrieves a list of them by arbitrary filters.
  Used by:
  * Various parts of the codebase that need to query for this (inc. tests)
  """
  def many(filters \\ []),
    do: {:ok, repo().many(Queries.query(EconomicEvent, filters))}

  def fields(group_fn, filters \\ [])
      when is_function(group_fn, 1) do
    {:ok, fields} = many(filters)
    {:ok, Fields.new(fields, group_fn)}
  end

  @doc """
  Retrieves an Page of events according to various filters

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
    base_q = Queries.query(EconomicEvent, base_filters)
    data_q = Queries.filter(base_q, data_filters)
    count_q = Queries.filter(base_q, count_filters)

    with {:ok, [data, counts]} <-
           repo().transact_many(all: data_q, count: count_q) do
      {:ok, Page.new(data, counts, cursor_fn, page_opts)}
    end
  end

  @doc """
  Retrieves an Pages of events according to various filters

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
      EconomicEvent,
      cursor_fn,
      group_fn,
      page_opts,
      base_filters,
      data_filters,
      count_filters
    )
  end

  def preload_all(%EconomicEvent{} = event) do
    with {:ok, event} <- one(id: event.id, preload: :all) do
      preload_action(event)
    else
      _ ->
        preload_action(event)
    end
  end

  def preload_action(%{action_id: action_id} = event)
      when is_binary(action_id) do
    Map.put(event, :action, ValueFlows.Knowledge.Action.Actions.action!(action_id))
  end

  def preload_action(%{action: action_id} = event) when is_binary(action_id) do
    Map.put(event, :action, ValueFlows.Knowledge.Action.Actions.action!(action_id))
  end

  def preload_action(%{action: %{id: action_id}} = event)
      when is_binary(action_id) do
    Map.put(event, :action, ValueFlows.Knowledge.Action.Actions.action!(action_id))
  end

  def preload_action(%{action: %{label: label}} = event)
      when is_binary(label) do
    Map.put(event, :action, ValueFlows.Knowledge.Action.Actions.action!(label))
  end

  # fallback
  def preload_action(%{action: action} = event) do
    Map.put(event, :action, action)
  end

  def inputs_of(attrs, action_id \\ nil)

  def inputs_of(process, action_id) when not is_nil(action_id) do
    case uid(process) do
      id when is_binary(id) ->
        many([:default, input_of_id: id, action_id: action_id, order: [asc: :id]])

      _ ->
        {:ok, nil}
    end
  end

  def inputs_of(process, _) do
    case uid(process) do
      id when is_binary(id) -> many([:default, input_of_id: id, order: [asc: :id]])
      _ -> {:ok, nil}
    end
  end

  def outputs_of(attrs, action_id \\ nil)

  def outputs_of(process, action_id) when not is_nil(action_id) do
    case uid(process) do
      id when is_binary(id) ->
        many([:default, output_of_id: id, action_id: action_id, order: [asc: :id]])

      _ ->
        {:ok, nil}
    end
  end

  def outputs_of(process, _) do
    case uid(process) do
      id when is_binary(id) -> many([:default, output_of_id: id, order: [asc: :id]])
      _ -> {:ok, nil}
    end
  end

  defdelegate trace(
                event,
                recurse_limit \\ Util.default_recurse_limit(),
                recurse_counter \\ 0
              ),
              to: ValueFlows.EconomicEvent.Trace,
              as: :event

  defdelegate track(
                event,
                recurse_limit \\ Util.default_recurse_limit(),
                recurse_counter \\ 0
              ),
              to: ValueFlows.EconomicEvent.Track,
              as: :event

  ## mutations

  @doc "Create an event, and possibly linked resources."
  def create(creator, event_attrs, extra_attrs \\ %{}) do
    with :ok <-
           ValueFlows.Agreements.validate_links(creator, event_attrs, [
             :realization_of,
             :reciprocal_realization_of
           ]) do
      create_somethings(creator, prepare_create_attrs(event_attrs, creator), extra_attrs)
    end
  end

  @doc """
  Creates the opposite of an event that moves a quantity between two resources (a transfer or a move): the provider and receiver, and the two resources, swapped, for the same quantity. The new event points to the first with `corrects`. If an event with the provider and receiver swapped already corrects the first, that one is returned and nothing is created, so reversing an event again changes nothing. The user must be allowed to record the opposite event, as for any event.
  """
  def reverse(user, %EconomicEvent{} = event) do
    event = preload_all(event)

    reversal_filters = [
      corrects_id: event.id,
      provider_id: event.receiver_id,
      receiver_id: event.provider_id
    ]

    cond do
      not reversible?(event) ->
        {:error, "Oops, only an event moving a quantity between two resources can be reversed."}

      repo().exists?(Queries.query(EconomicEvent, reversal_filters)) ->
        with {:ok, reversal} <- one(reversal_filters) do
          {:ok, %{economic_event: preload_all(reversal), claims: []}}
        end

      true ->
        create(
          user,
          %{
            action: event.action_id,
            provider: event.receiver_id,
            receiver: event.provider_id,
            resource_inventoried_as: event.to_resource_inventoried_as_id,
            to_resource_inventoried_as: event.resource_inventoried_as_id,
            resource_quantity: Bonfire.Quantify.Measure.copy(event.resource_quantity),
            effort_quantity: Bonfire.Quantify.Measure.copy(event.effort_quantity),
            context_id: event.context_id,
            note: e(event, :note, nil),
            corrects: event.id
          }
          # a quantity or note the first event does not have is left out
          |> Map.reject(fn {_key, value} -> is_nil(value) end)
        )
    end
  end

  defp reversible?(%{
         action: %{accounting_effect: resource_effect, onhand_effect: onhand_effect},
         resource_inventoried_as_id: from,
         to_resource_inventoried_as_id: to
       })
       when not is_nil(from) and not is_nil(to),
       do: "decrementIncrement" in [resource_effect, onhand_effect]

  defp reversible?(_event), do: false

  # defp create_somethings(creator, event_attrs, extra_attrs)

  defp create_somethings(
         _creator,
         %{
           resource_inventoried_as: from_existing_resource,
           to_resource_inventoried_as: to_existing_resource
         },
         %{
           new_inventoried_resource: new_inventoried_resource
         }
       )
       when not is_nil(from_existing_resource) and
              not is_nil(to_existing_resource) and
              not is_nil(new_inventoried_resource) and
              new_inventoried_resource != %{} and
              from_existing_resource != to_existing_resource and
              from_existing_resource != new_inventoried_resource and
              to_existing_resource != new_inventoried_resource do
    error = "Oops, you cannot act on three resources in one event."
    warn("Events.create/3: " <> error)

    IO.inspect(
      event_with_three_resources: [
        %{
          resource_inventoried_as: from_existing_resource,
          to_resource_inventoried_as: to_existing_resource
        },
        %{
          new_inventoried_resource: new_inventoried_resource
        }
      ]
    )

    {:error, error}
  end

  defp create_somethings(
         creator,
         %{
           resource_inventoried_as: from_existing_resource,
           to_resource_inventoried_as: _to_existing_resource
         } = event_attrs,
         _
       )
       when not is_nil(from_existing_resource) do
    debug("Events.create/3: recording an event between two EXISTING resources")

    create_event(creator, event_attrs)
  end

  defp create_somethings(
         creator,
         %{
           resource_inventoried_as: from_existing_resource
         } = event_attrs,
         %{
           new_inventoried_resource: new_inventoried_resource
         }
       )
       when not is_nil(from_existing_resource) do
    debug("Events.create/3: creating a new TO resource to go with an existing FROM resource")

    new_resource_attrs =
      Map.put_new(
        new_inventoried_resource,
        :primary_accountable,
        Map.get(event_attrs, :receiver, creator)
      )

    create_resource_and_event(
      creator,
      event_attrs,
      new_resource_attrs,
      :to_resource_inventoried_as_id
    )
  end

  defp create_somethings(
         creator,
         %{
           to_resource_inventoried_as: to_existing_resource
         } = event_attrs,
         %{
           new_inventoried_resource: new_inventoried_resource
         }
       )
       when not is_nil(to_existing_resource) do
    debug("Events.create/3: creating a new FROM resource to go with an existing TO resource")

    new_resource_attrs =
      Map.put_new(
        new_inventoried_resource,
        :primary_accountable,
        Map.get(event_attrs, :provider, creator)
      )

    create_resource_and_event(
      creator,
      event_attrs,
      new_resource_attrs,
      :resource_inventoried_as_id
    )
  end

  defp create_somethings(creator, event_attrs, %{
         new_inventoried_resource: new_inventoried_resource
       }) do
    debug("Events.create/3: creating a NEW resource")

    new_resource_attrs =
      Map.put_new(
        new_inventoried_resource,
        :primary_accountable,
        Map.get(event_attrs, :provider, creator)
      )

    create_resource_and_event(
      creator,
      event_attrs,
      new_resource_attrs,
      :resource_inventoried_as_id
    )
  end

  defp create_somethings(creator, %{action_id: action} = event_attrs, _)
       when is_binary(action) do
    create_with_action(
      creator,
      event_attrs,
      ValueFlows.Knowledge.Action.Actions.action!(action)
    )
  end

  defp create_somethings(creator, event_attrs, _) do
    debug("Events.create/3: creating an event but NOT a resource")
    create_event(creator, event_attrs)
  end

  # producing or raising into an existing resource increments that resource (`EventSideEffects`), rather than making a new one beside it, which a trace of the existing resource would not find
  defp create_with_action(
         creator,
         %{resource_inventoried_as: existing_resource} = event_attrs,
         %{accounting_effect: "increment"} = _action
       )
       when not is_nil(existing_resource) do
    debug("Events.create_with_action: incrementing an existing resource")

    create_event(creator, event_attrs)
  end

  defp create_with_action(
         creator,
         event_attrs,
         %{accounting_effect: resource_effect} = _action
       )
       when resource_effect == "increment" do
    debug(
      "Events.create_with_action: incrementing (eg. producing or raising a new resource), using info from the event and/or resource_conforms_to"
    )

    # IO.inspect(create_with_action: event_attrs)

    resource_conforms_to = ResourceSpecifications.maybe_get(event_attrs)

    attrs = %{
      # name: Map.get(event_attrs, :note, "Unknown Resource"),
      # the note can be longer than the name column (255)
      name:
        Bonfire.Common.Text.truncate(Map.get(event_attrs, :note, "Unknown Resource"), 255, "…"),
      current_location: Map.get(event_attrs, :at_location),
      conforms_to: resource_conforms_to
      # note: Map.get(event_attrs, :resource_note, "")
    }

    # IO.inspect(attrs)

    create_somethings(creator, event_attrs, %{
      new_inventoried_resource:
        maybe_to_map(Map.merge(attrs, resource_conforms_to || %{}))
        # |> Map.merge(%{
        #   note: Map.get(event_attrs, :resource_note, nil),
        #   name: Map.get(event_attrs, :resource_name, nil),
        #   image_id: ...
        # })
        # only the values given replace the defaults above, so a resource with no `resource_name` keeps the name from the event's note or the resource specification rather than a nil that fails the required check
        |> Map.merge(
          Bonfire.Common.Enums.filter_empty(
            %{
              note: Map.get(event_attrs, :resource_note, nil),
              name: Map.get(event_attrs, :resource_name, nil),
              image_id:
                uid(
                  Map.get(event_attrs, :resource_image_id, nil) ||
                    Map.get(event_attrs, :resource_image, nil)
                )
            },
            %{}
          )
        )
    })
  end

  defp create_with_action(
         creator,
         %{
           resource_inventoried_as_id: resource_inventoried_as_id
         } = event_attrs,
         %{accounting_effect: resource_effect} = _action
       )
       when resource_effect == "decrementIncrement" do
    log =
      "Events.create_with_action: decrementing+incrementing (eg. transfering or moving [part of] a resource)"

    # IO.inspect(create_with_action: event_attrs)

    attrs = %{
      # name: Map.get(event_attrs, :note, "Unknown Resource"),
      # the note can be longer than the name column (255)
      name:
        Bonfire.Common.Text.truncate(Map.get(event_attrs, :note, "Unknown Resource"), 255, "…"),
      current_location: Map.get(event_attrs, :at_location)
    }

    new_inventoried_resource_attrs =
      with {:ok, fetched} <-
             EconomicResources.one([
               :preload_primary_accountable,
               id: resource_inventoried_as_id
             ]) do
        debug(
          log <>
            " creating the target resource based on info from resource_inventoried_as and the event"
        )

        maybe_to_map(Map.merge(attrs, fetched || %{}))
      else
        _ ->
          debug(
            log <>
              " creating a blank target resource (based on info from the event)"
          )

          attrs
      end

    create_somethings(creator, event_attrs, %{
      new_inventoried_resource: put_allow_negative(new_inventoried_resource_attrs, event_attrs)
    })
  end

  defp create_with_action(
         creator,
         %{
           resource_inventoried_as_id: resource_inventoried_as_id
         } = event_attrs,
         %{accounting_effect: resource_effect} = _action
       )
       when resource_effect == "decrement" do
    log =
      "Events.create_with_action: decrementing (eg. consuming or lowering [part of] a resource)"

    # IO.inspect(create_with_action: event_attrs)

    attrs = %{
      # name: Map.get(event_attrs, :note, "Unknown Resource"),
      # the note can be longer than the name column (255)
      name:
        Bonfire.Common.Text.truncate(Map.get(event_attrs, :note, "Unknown Resource"), 255, "…"),
      current_location: Map.get(event_attrs, :at_location)
    }

    new_inventoried_resource_attrs =
      with {:ok, fetched} <-
             EconomicResources.one([
               :preload_primary_accountable,
               id: resource_inventoried_as_id
             ]) do
        debug(
          log <>
            " creating the target resource based on info from resource_inventoried_as and the event"
        )

        maybe_to_map(Map.merge(attrs, fetched || %{}))
      else
        _ ->
          debug(
            log <>
              " creating a blank target resource (based on info from the event)"
          )

          attrs
      end

    create_somethings(creator, event_attrs, %{
      new_inventoried_resource: put_allow_negative(new_inventoried_resource_attrs, event_attrs)
    })
  end

  defp create_with_action(creator, event_attrs, _) do
    debug("Events.create_with_action: creating an event but not a resource")
    create_event(creator, event_attrs)
  end

  # an action whose accountable effect is "new" (produce, raise, lower) makes the event's receiver accountable for the resource it creates. Done once the event is made, as the event's own check asks the provider to be accountable for the resource it names, and as the person acting, who must be allowed to update the resource
  defp apply_new_accountable_effect(resource, creator, event_attrs) do
    receiver_id = Map.get(event_attrs, :receiver_id)

    with {:ok, %{accountable_effect: "new"}} <-
           ValueFlows.Knowledge.Action.Actions.action(Map.get(event_attrs, :action_id)),
         true <- not is_nil(receiver_id) and receiver_id != resource.primary_accountable_id do
      EconomicResources.update(resource, %{primary_accountable: receiver_id},
        current_user: creator
      )
    else
      _ -> {:ok, resource}
    end
  end

  # a resource made from another one does not inherit its `allow_negative`: the new one may go below zero only when the event's attrs say so
  defp put_allow_negative(resource_attrs, event_attrs),
    do: Map.put(resource_attrs, :allow_negative, Map.get(event_attrs, :allow_negative) == true)

  # Create resource + event. Call create/3 instead.
  defp create_resource_and_event(
         creator,
         event_attrs,
         new_inventoried_resource,
         field_name
       ) do
    new_resource_attrs = Map.put_new(new_inventoried_resource, :is_public, true)

    repo().transact_with(fn ->
      with {:ok, %{id: new_resource_id} = new_resource} <-
             EconomicResources.create(
               creator,
               new_resource_attrs
             ),
           {:ok, event_ret} <-
             create_event(
               creator,
               Map.merge(event_attrs, %{field_name => new_resource_id})
             ),
           {:ok, updated_resource} <-
             apply_new_accountable_effect(new_resource, creator, event_attrs) do
        # the event returned names the resource with its new holder
        event_ret =
          if updated_resource.primary_accountable_id == new_resource.primary_accountable_id,
            do: event_ret,
            else:
              Map.update!(
                event_ret,
                :economic_event,
                &Map.put(&1, resource_assoc(field_name), updated_resource)
              )

        {:ok,
         Map.put(
           event_ret,
           :economic_resource,
           updated_resource

           # |> Map.merge(%{primary_accountable: creator}) # preload
         )}
      end
    end)
  end

  defp resource_assoc(:resource_inventoried_as_id), do: :resource_inventoried_as
  defp resource_assoc(:to_resource_inventoried_as_id), do: :to_resource_inventoried_as

  # Create an Event (with preexisting resources). Use create/3 instead.
  defp create_event(creator, new_event_attrs) do
    repo().transact_with(fn ->
      with :ok <- validate_user_involvement(creator, new_event_attrs),
           :ok <- validate_provider_is_primary_accountable(new_event_attrs),
           :ok <- validate_receiver_is_primary_accountable(new_event_attrs),
           {:ok, event} <-
             repo().insert(EconomicEvent.create_changeset(creator, new_event_attrs)),
           {:ok, event} <- post_create_event(event, creator, new_event_attrs),
           {:ok, claims} <- create_claims(event) do
        {:ok, %{economic_event: event, claims: claims}}
      end
    end)
  end

  defp post_create_event(event, creator, attrs) do
    # the creator is the acting user, already loaded with its locality by whoever bound it: reuse it rather than the creator that `preload_all` reloads without it, as a non-public boundary classifies the event by its creator's locality
    with event = %{preload_all(event) | creator: creator},
         {:ok, event} <- maybe_apply_to_resources(event, creator),
         {:ok, event} <- ValueFlows.Util.try_tag_thing(creator, event, attrs),
         event = with_classified_as(event),
         {:ok, _activity} <-
           ValueFlows.Util.publish(creator, event.action_id, event, attrs: attrs) do
      indexing_object_format(event) |> ValueFlows.Util.index_for_search(creator)
      {:ok, event}
    end
  end

  # `resource_classified_as` is not stored: it is read from the tags just set
  defp with_classified_as(%{tags: [_ | _]} = event),
    do: %{event | resource_classified_as: ValueFlows.Util.classification_urls(event)}

  defp with_classified_as(event), do: event

  # an event by a remote actor is stored and shown, but does not move the quantities or holders of resources here: only the instance of the actor can say what its balances are
  defp maybe_apply_to_resources(event, creator) do
    if local_creator?(creator) do
      with {:ok, event} <- maybe_transfer_resource(event, creator) do
        EventSideEffects.event_side_effects(event, current_user: creator)
      end
    else
      debug("Events.create: the creator is remote, so the event does not move any resource here")
      {:ok, event}
    end
  end

  defp local_creator?(creator) do
    creator = repo().maybe_preload(creator, character: [:peered])

    # without federation everything is local
    if adapter_utils = maybe_module(Bonfire.Federate.ActivityPub.AdapterUtils),
      do: adapter_utils.is_local?(creator),
      else: true
  end

  # Find the value calculation related to the event and run it, making a claim for the result: what the receiver of the event owes its provider in return, triggered by the event. No event is recorded for it, as it is not yet done.
  defp create_claims(%{} = event) do
    case ValueCalculations.one([:default, event: event]) do
      # FIXME: throw error on multiple calcs
      {:ok, calc} ->
        with {:ok, result} <- ValueCalculations.apply_to(event, calc),
             {:ok, claim} <- create_claim(event, calc, result) do
          {:ok, [claim]}
        end

      {:error, :not_found} ->
        {:ok, []}
    end
  end

  defp create_claim(event, calc, result) do
    attrs =
      %{action: calc.value_action_id, triggered_by: event.id}
      # don't set if value not set
      |> maybe_put(:resource_conforms_to, calc.value_resource_conforms_to_id)
      |> Map.put(
        claim_quantity_context(calc),
        %{
          unit_id: calc.value_unit_id,
          has_numerical_value: result
        }
      )

    case event do
      %{provider_id: owed, receiver_id: owing} when is_binary(owed) and is_binary(owing) ->
        ValueFlows.Claim.Claims.create(event.creator, %{id: owing}, %{id: owed}, attrs)

      # an event with no provider or receiver leaves the claim without them
      _ ->
        ValueFlows.Claim.Claims.create(event.creator, attrs)
    end
  end

  # if valueAction is "work" or "use", calculate the effortQuantity, else calculate the resourceQuantity
  defp claim_quantity_context(%{value_action_id: action_id} = _calc)
       when action_id in ["work", "use"],
       do: :effort_quantity

  defp claim_quantity_context(_calc), do: :resource_quantity

  @doc "Updates an event. The user must be involved in it (provider or receiver) or be allowed to `:edit` it (creator, or granted `:edit`). An `upload:` option runs only after that check."
  # @spec update(%EconomicEvent{}, attrs :: map) :: {:ok, EconomicEvent.t()} | {:error, Changeset.t()}
  def update(user, %EconomicEvent{} = event, attrs, opts \\ []) do
    event = preload_all(event)

    with :ok <- validate_may_update(user, event),
         :ok <-
           ValueFlows.Agreements.validate_links(user, attrs, [
             :realization_of,
             :reciprocal_realization_of
           ]),
         {:ok, attrs} <- ValueFlows.Util.apply_upload(attrs, opts) do
      do_update(user, event, attrs)
    end
  end

  @doc "`:ok` if the user may update the event: provider or receiver of it, else allowed to `:edit` it. Also the rule for setting its `satisfies` links."
  def validate_may_update(user, event) do
    with {:error, _} <- validate_user_involvement(user, event) do
      ValueFlows.Util.can?(user, :edit, event)
    end
  end

  defp do_update(user, event, attrs) do
    repo().transact_with(fn ->
      attrs = prepare_attrs(attrs, e(event, :creator, nil))

      with {:ok, event} <-
             repo().update(EconomicEvent.update_changeset(event, attrs)),
           {:ok, event} <- maybe_transfer_resource(event, user),
           {:ok, event} <- ValueFlows.Util.try_tag_thing(user, event, attrs, replace: true),
           event = with_classified_as(event),
           {:ok, _} <- ValueFlows.Util.publish(event, :update) do
        {:ok, event}
      end
    end)
  end

  defp maybe_transfer_resource(
         %EconomicEvent{
           to_resource_inventoried_as_id: to_resource_id,
           provider_id: provider_id,
           receiver_id: receiver_id,
           action_id: action_id
         } = event,
         user
       )
       when action_id in ["transfer", "transferAllRights"] and
              not is_nil(to_resource_id) and
              not is_nil(provider_id) and not is_nil(receiver_id) and
              provider_id != receiver_id do
    with {:ok, to_resource} <-
           EconomicResources.one([
             :preload_primary_accountable,
             id: to_resource_id
           ]),
         :ok <- validate_provider_is_primary_accountable(event),
         {:ok, to_resource} <- maybe_set_holder(to_resource, receiver_id, user) do
      debug("Events.maybe_transfer_resource: updated the primary_accountable of the to_resource")

      {:ok, %{event | to_resource_inventoried_as: to_resource}}
    else
      failure ->
        # a transfer that could not change the holder of the receiving resource fails the event, rather than leaving the quantities to move without it
        warn(
          failure,
          "Events.maybe_transfer_resource: did not transfer the resource (could not find or update the to_resource, or user not authorized to do so)"
        )

        case failure do
          {:error, _} -> failure
          other -> {:error, other}
        end
    end
  end

  defp maybe_transfer_resource(event, _user) do
    debug("Events.maybe_transfer_resource: did not transfer the resource (criteria not met)")

    {:ok, event}
  end

  # a resource the receiver already holds needs no change, so no permission to change it either (eg. a transfer into the receiver's own resource)
  defp maybe_set_holder(%{primary_accountable_id: receiver_id} = resource, receiver_id, _user),
    do: {:ok, resource}

  # as the person acting, who must be allowed to update the resource itself: the event's own check does not cover that
  defp maybe_set_holder(resource, receiver_id, user) do
    EconomicResources.update(resource, %{primary_accountable: receiver_id}, current_user: user)
  end

  defp validate_user_involvement(
         %{id: creator_id},
         %{provider_id: provider_id, receiver_id: receiver_id} = _event
       )
       when provider_id == creator_id or receiver_id == creator_id do
    # TODO add more complex rules once we have agent roles/relationships
    :ok
  end

  defp validate_user_involvement(
         %{id: creator_id},
         %{provider: provider, receiver: receiver} = _event
       )
       when (is_binary(provider) and is_binary(receiver) and
               provider == creator_id) or
              receiver == creator_id do
    :ok
  end

  defp validate_user_involvement(
         creator,
         %{provider: provider, receiver: receiver} = _event
       )
       when provider == creator or
              receiver == creator do
    :ok
  end

  defp validate_user_involvement(creator, event) do
    error(
      "VF - Permission error, creator is #{inspect(creator)} and provider is #{inspect(event.provider)} and receiver is #{inspect(event.receiver)}"
    )

    {:error, fail(403, "You cannot do this because you are not involved in that event.")}
  end

  defp validate_provider_is_primary_accountable(
         %{resource_inventoried_as_id: resource_id, provider_id: provider_id} = _event
       )
       when not is_nil(resource_id) and not is_nil(provider_id) do
    with {:ok, resource} <-
           EconomicResources.one([:preload_primary_accountable, id: resource_id]) do
      validate_provider_is_primary_accountable(%{
        resource_inventoried_as: resource,
        provider_id: provider_id
      })
    end
  end

  defp validate_provider_is_primary_accountable(
         %{resource_inventoried_as: resource, provider_id: provider_id} = _event
       )
       when is_struct(resource) and not is_nil(provider_id) do
    if is_nil(resource.primary_accountable_id) or
         provider_id == resource.primary_accountable_id do
      :ok
    else
      # IO.inspect(resource.primary_accountable)
      # {:error,
      #  error(
      #    403,
      #    "You cannot do this because you are not accountable for that resource. Please contact #{e(resource, :primary_accountable, :character, :username, resource.primary_accountable_id)}"
      #  )}
      # Untangle's `error/2` only logs the 403 and returns the text, which the API then reports as a 500
      {:error,
       Bonfire.Fail.fail(
         :not_permitted,
         "to do this, as you are not accountable for that resource. Please contact #{e(resource, :primary_accountable, :character, :username, resource.primary_accountable_id)}"
       )}
    end
  end

  defp validate_provider_is_primary_accountable(_event) do
    :ok
  end

  defp validate_receiver_is_primary_accountable(
         %{
           to_resource_inventoried_as_id: resource_id,
           receiver_id: receiver_id,
           provider_id: provider_id
         } = _event
       )
       when not is_nil(resource_id) do
    with {:ok, resource} <-
           EconomicResources.one([:preload_primary_accountable, id: resource_id]) do
      if is_nil(resource.primary_accountable_id) or
           receiver_id == resource.primary_accountable_id or
           provider_id == resource.primary_accountable_id do
        :ok
      else
        # {:error,
        #  fail(
        #    403,
        #    "You cannot do this because you are not accountable for the target resource. Please contact #{e(resource, :primary_accountable, :character, :username, resource.primary_accountable_id)})"
        #  )}
        # `fail/2` with a bare 403 takes the message of whichever error is registered first with that status
        {:error,
         Bonfire.Fail.fail(
           :not_permitted,
           "to do this, as you are not accountable for the target resource. Please contact #{e(resource, :primary_accountable, :character, :username, resource.primary_accountable_id)}"
         )}
      end
    end
  end

  defp validate_receiver_is_primary_accountable(_event) do
    :ok
  end

  def prepare_create_attrs(attrs, creator \\ nil) do
    attrs
    # fallbacks if none indicated
    |> Map.put_new(:provider, creator)
    |> Map.put_new(:receiver, creator)
    |> prepare_attrs(creator)
  end

  def prepare_attrs(attrs, creator \\ nil) do
    attrs
    |> maybe_put(
      :action_id,
      e(attrs, :action, :id, e(attrs, :action, nil))
      |> ValueFlows.Knowledge.Action.Actions.id()
    )
    |> maybe_put(
      :context_id,
      attrs |> Map.get(:in_scope_of) |> maybe(&List.first/1)
    )
    |> maybe_put(:provider_id, Util.attr_get_agent(attrs, :provider, creator))
    |> maybe_put(:receiver_id, Util.attr_get_agent(attrs, :receiver, creator))
    |> maybe_put(:input_of_id, attr_get_id(attrs, :input_of))
    |> maybe_put(:output_of_id, attr_get_id(attrs, :output_of))
    |> maybe_put(
      :resource_conforms_to_id,
      attr_get_id(attrs, :resource_conforms_to)
    )
    |> maybe_put(
      :resource_inventoried_as_id,
      attr_get_id(attrs, :resource_inventoried_as)
    )
    |> maybe_put(
      :to_resource_inventoried_as_id,
      attr_get_id(attrs, :to_resource_inventoried_as)
    )
    # `triggeredBy` is on Claim only, not on events
    # |> maybe_put(:triggered_by_id, attr_get_id(attrs, :triggered_by))
    |> maybe_put(:corrects_id, attr_get_id(attrs, :corrects))
    |> maybe_put(:realization_of_id, attr_get_id(attrs, :realization_of))
    |> maybe_put(:reciprocal_realization_of_id, attr_get_id(attrs, :reciprocal_realization_of))
    |> maybe_put(:at_location_id, attr_get_id(attrs, :at_location))
    |> maybe_put(:to_location_id, attr_get_id(attrs, :to_location))
    |> maybe_put(:calculated_using_id, attr_get_id(attrs, :calculated_using))
    |> Util.parse_measurement_attrs(creator)

    # |> IO.inspect(label: "Events: prepared attrs")
  end

  def soft_delete(%EconomicEvent{} = event) do
    repo().transact_with(fn ->
      with {:ok, event} <- Bonfire.Common.Repo.Delete.soft_delete(event),
           {:ok, _} <- ValueFlows.Util.publish(event, :deleted) do
        {:ok, event}
      end
    end)
  end

  def indexing_object_format(obj) do
    %{
      "index_type" => "ValueFlows.EconomicEvent",
      "id" => obj.id,
      # "url" => obj.character.canonical_url,
      # "icon" => icon,
      "summary" => Map.get(obj, :note),
      "published_at" => obj.published_at,
      "creator" => ValueFlows.Util.indexing_format_creator(obj)

      # "index_instance" => URI.parse(obj.character.canonical_url).host, # home instance of object
    }
  end

  def ap_publish_activity(subject, activity_name, thing) do
    ValueFlows.Util.Federation.ap_publish_activity(
      subject,
      activity_name,
      :economic_event,
      thing,
      3,
      []
    )
  end

  def ap_receive_activity(creator, activity, object) do
    with {:ok, %{economic_event: event}} <-
           ValueFlows.Util.Federation.ap_receive_activity(
             creator,
             activity,
             object,
             &create/2
           ) do
      {:ok, event}
    end
  end
end
