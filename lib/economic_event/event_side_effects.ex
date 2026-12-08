defmodule ValueFlows.EconomicEvent.EventSideEffects do
  # import Logger

  use Bonfire.Common.Utils
  import Bonfire.Common.Config, only: [repo: 0]

  alias ValueFlows.EconomicEvent
  # alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicResource.EconomicResources
  # alias ValueFlows.EconomicEvent.Queries

  @doc "Applies the event's effects on its resources: the quantity effects, then the state, stage and location effects of its action. The resource updates among them are made as the person acting (`current_user:`, else the event's creator), so they are checked against the resource, not against the event."
  def event_side_effects(event, opts \\ []) do
    with {:ok, event} <- quantity_effects(event, opts) do
      action_effects(event, opts)
    end
  end

  # the person acting: never read as anyone else when missing, so the resource update is refused
  defp acting_user(event, opts), do: Keyword.get(opts, :current_user) || e(event, :creator, nil)

  @doc "Applies the state, stage and location effects of the event's action to its resources in one update each: `update` to the resource the event names, `updateTo` to the receiving one."
  def action_effects(%EconomicEvent{action: %{} = action} = event, opts) do
    opts = [current_user: acting_user(event, opts)]

    with {:ok, resource} <-
           update_for_effects(event.resource_inventoried_as, event, action, "update", opts),
         {:ok, to_resource} <-
           update_for_effects(event.to_resource_inventoried_as, event, action, "updateTo", opts) do
      {:ok, %{event | resource_inventoried_as: resource, to_resource_inventoried_as: to_resource}}
    end
  end

  def action_effects(event, _opts), do: {:ok, event}

  defp update_for_effects(nil, _event, _action, _which, _opts), do: {:ok, nil}

  defp update_for_effects(resource, event, action, which, opts) do
    # only what would change is written, so a resource that already holds those values is neither updated nor checked
    attrs =
      event
      |> effect_attrs(action, which)
      |> Map.reject(fn {field, value} -> Map.get(resource, field) == value end)

    if attrs == %{},
      do: {:ok, resource},
      else: EconomicResources.update(resource, attrs, current_user: opts[:current_user])
  end

  # the resource fields that the action's effects (`which` is "update" or "updateTo") set from the event, a field the event gives no value for is left out
  defp effect_attrs(event, action, which) do
    %{}
    |> put_effect(action.state_effect == which, :state_id, event.state)
    |> put_effect(action.stage_effect == which, :stage_id, fn -> stage_id(event) end)
    # the place of the event for the resource it names, the event's new location for the receiving one
    |> put_effect(
      action.location_effect == which,
      :current_location_id,
      if(which == "update", do: event.at_location_id, else: event.to_location_id)
    )
  end

  defp put_effect(attrs, true, field, value_or_fun) do
    value = if is_function(value_or_fun, 0), do: value_or_fun.(), else: value_or_fun
    if is_nil(value), do: attrs, else: Map.put(attrs, field, value)
  end

  defp put_effect(attrs, _not_applicable, _field, _value), do: attrs

  # the stage of an output is the specification of the process it comes out of (the last process the resource went through)
  defp stage_id(%{output_of_id: nil}), do: nil

  defp stage_id(event),
    do: e(repo().maybe_preload(event, :output_of), :output_of, :based_on_id, nil)

  defp quantity_effects(
         %EconomicEvent{
           action: %{
             id: action,
             onhand_effect: onhand_effect,
             accounting_effect: resource_effect
           },
           resource_quantity: quantity
         } = event,
         opts
       ) do
    event =
      repo().preload(event,
        resource_inventoried_as: [:accounting_quantity, :onhand_quantity],
        to_resource_inventoried_as: [:accounting_quantity, :onhand_quantity]
      )

    resource = event.resource_inventoried_as

    # TODO: the destination resource's quantity changes with no check on that resource, so anyone naming someone as receiver can add to their inventory unasked; decide whether it needs `:edit` on it, the receiver acting, or the receiver's acceptance
    to_resource = event.to_resource_inventoried_as

    opts = [current_user: acting_user(event, opts)]

    # REFERENCE ISSUE:  https://lab.allmende.io/valueflows/vf-app-specs/vf-apps/-/issues/4
    cond do
      # the event's own checks only ask that its creator is involved in it and accountable for the resource, so the quantity of the resource the event takes from or adds to is changed only by someone who may update that resource
      not is_nil(resource) and
        (resource_effect in ["increment", "decrement", "decrementIncrement"] or
           onhand_effect == "decrementIncrement") and
          ValueFlows.Util.can?(opts[:current_user], :edit, resource) != :ok ->
        {:error, :not_permitted}

      #     If action.resourceEffect is "+" or "-"
      resource_effect == "increment" or
          (resource_effect == "decrement" and
             event.resource_inventoried_as_id != nil) ->
        #         Add event resourceQuantity to accountingQuantity
        resource =
          quantity_effect(
            :accounting_quantity,
            resource,
            quantity,
            resource_effect,
            opts
          )

        #         Add event resourceQuantity to onhandQuantity
        resource = quantity_effect(:onhand_quantity, resource, quantity, resource_effect, opts)

        return_updated_event(event, resource)

      # ElseIf action.resourceEffect is "-+"
      resource_effect == "decrementIncrement" or
          onhand_effect == "decrementIncrement" ->
        # # (two resources can be affected)
        # If action is "transfer-custody" or "transfer-complete" or "move"
        cond do
          action == "transfer" or action == "move" ->
            #     If the from-resource exists
            #         Subtract event resourceQuantity from from_resource.onhandQuantity and accountingQuantity
            resource = quantity_effect(:onhand_quantity, resource, quantity, "decrement", opts)

            resource =
              quantity_effect(
                :accounting_quantity,
                resource,
                quantity,
                "decrement",
                opts
              )

            #     If the to-resource exists
            #         Add event resourceQuantity to to_resource.onhandQuantity and accountingQuantity
            to_resource =
              quantity_effect(
                :onhand_quantity,
                to_resource,
                quantity,
                "increment",
                opts
              )

            to_resource =
              quantity_effect(
                :accounting_quantity,
                to_resource,
                quantity,
                "increment",
                opts
              )

            return_updated_event(event, resource, to_resource)

          action == "transferCustody" ->
            #     If the from-resource exists
            #         Subtract event resourceQuantity from from_resource.onhandQuantity
            resource = quantity_effect(:onhand_quantity, resource, quantity, "decrement", opts)

            #     If the to-resource exists
            #         Add event resourceQuantity to to_resource.onhandQuantity
            to_resource =
              quantity_effect(
                :onhand_quantity,
                to_resource,
                quantity,
                "increment",
                opts
              )

            return_updated_event(event, resource, to_resource)

          # ElseIf action is "transfer-all-rights" or "transfer-complete" or "move"
          action == "transferAllRights" ->
            #     If the from-resource exists
            #         Subtract event resourceQuantity from from_resource.accountingQuantity
            resource =
              quantity_effect(
                :accounting_quantity,
                resource,
                quantity,
                "decrement",
                opts
              )

            #     If the to-resource exists
            #         Add event resourceQuantity to to_resource.accountingQuantity
            to_resource =
              quantity_effect(
                :accounting_quantity,
                to_resource,
                quantity,
                "increment",
                opts
              )

            return_updated_event(event, resource, to_resource)

          # Else
          true ->
            {:ok, event}
        end

      # Else
      true ->
        {:ok, event}
    end
  end

  def quantity_effect(field, resource, quantity, operation, opts \\ [])

  def quantity_effect(
        :onhand_quantity,
        %{
          onhand_quantity: %{unit_id: onhand_unit} = _onhand_quantity
        } = _resource,
        %{unit_id: event_unit},
        _,
        _opts
      )
      when onhand_unit != event_unit do
    {:error,
     "The units used on the existing resource's onhand quantity (#{onhand_unit}) do not match the event's unit (#{event_unit})"}
  end

  def quantity_effect(
        :accounting_quantity,
        %{
          accounting_quantity: %{unit_id: accounting_unit} = _accounting_quantity
        } = _resource,
        %{unit_id: event_unit},
        _,
        _opts
      )
      when accounting_unit != event_unit do
    {:error,
     "The units used on the existing the resource's accounting quantity (#{accounting_unit}) do not match the event's unit (#{event_unit})"}
  end

  def quantity_effect(
        :onhand_quantity = _field,
        %{
          onhand_quantity: %{unit_id: onhand_unit} = onhand_quantity
        } = resource,
        %{unit_id: event_unit, has_numerical_value: amount} = _by_quantity,
        operation,
        _opts
      )
      when onhand_unit == event_unit do
    with {:ok, onhand_quantity} <-
           measurement_effect(operation, onhand_quantity, amount,
             allow_negative: allow_negative?(resource)
           ) do
      %{resource | onhand_quantity: onhand_quantity}
    end
  end

  def quantity_effect(
        :accounting_quantity = _field,
        %{
          accounting_quantity: %{unit_id: accounting_unit} = accounting_quantity
        } = resource,
        %{unit_id: event_unit, has_numerical_value: amount} = _by_quantity,
        operation,
        _opts
      )
      when accounting_unit == event_unit do
    with {:ok, accounting_quantity} <-
           measurement_effect(operation, accounting_quantity, amount,
             allow_negative: allow_negative?(resource)
           ) do
      %{resource | accounting_quantity: accounting_quantity}
    end
  end

  def quantity_effect(
        :onhand_quantity = _field,
        %{
          onhand_quantity_id: existing_quantity
        } = resource,
        by_quantity,
        operation,
        opts
      )
      when is_nil(existing_quantity) do
    # the quantity set must be in the unit of the resource's other quantity
    with :ok <- same_unit(:accounting_quantity, resource, by_quantity),
         {:ok, new_quantity} <- first_quantity(operation, resource, by_quantity),
         # Set onhandQuantity on a resource with no previous onhandQuantity, as the person acting: they must be allowed to update the resource itself
         {:ok, resource} <-
           EconomicResources.update(resource, %{onhand_quantity: new_quantity},
             current_user: opts[:current_user]
           ) do
      resource
    end
  end

  def quantity_effect(
        :accounting_quantity = _field,
        %{
          accounting_quantity_id: existing_quantity
        } = resource,
        by_quantity,
        operation,
        opts
      )
      when is_nil(existing_quantity) do
    # the quantity set must be in the unit of the resource's other quantity
    with :ok <- same_unit(:onhand_quantity, resource, by_quantity),
         {:ok, new_quantity} <- first_quantity(operation, resource, by_quantity),
         # Set accountingQuantity on a resource with no previous accountingQuantity, as the person acting: they must be allowed to update the resource itself
         {:ok, resource} <-
           EconomicResources.update(resource, %{accounting_quantity: new_quantity},
             current_user: opts[:current_user]
           ) do
      resource
    end
  end

  def quantity_effect(_, resource, _, _, _opts) do
    resource
  end

  defp allow_negative?(resource), do: Map.get(resource, :allow_negative) == true

  # the quantity a resource with none yet starts with: it held zero, so an increment makes it the amount, and a decrement makes it minus the amount, which only a resource allowed to go negative may hold
  defp first_quantity("decrement", resource, %{has_numerical_value: amount} = by_quantity) do
    if allow_negative?(resource) do
      {:ok,
       %{
         Bonfire.Quantify.Measure.copy(by_quantity)
         | has_numerical_value:
             amount |> Bonfire.Quantify.Measure.to_decimal() |> Decimal.negate()
       }}
    else
      {:error, "The quantity of the resource cannot go below zero"}
    end
  end

  defp first_quantity(_operation, _resource, by_quantity),
    do: {:ok, Bonfire.Quantify.Measure.copy(by_quantity)}

  # a resource's two quantities are in the same unit: an empty one takes the unit of the other
  defp same_unit(other_field, resource, %{unit_id: event_unit}) do
    case Map.get(resource, other_field) do
      %{unit_id: other_unit} when other_unit != event_unit ->
        {:error,
         "The unit used for the event (#{event_unit}) does not match the unit of the existing resource's #{other_field} (#{other_unit})"}

      _ ->
        :ok
    end
  end

  # an event with no quantity has no unit to check
  defp same_unit(_other_field, _resource, _by_quantity), do: :ok

  @doc "Adds the amount to a measure (subtracts it for \"decrement\"), as `{:ok, measure}`. Fails with an error, rather than raising, when the measure does not exist or the result would be below zero (unless `allow_negative: true`)."
  def measurement_effect(operation, measurement, amount, opts \\ [])

  def measurement_effect("decrement", measurement, amount, opts) do
    # minus
    measurement_effect(
      nil,
      measurement,
      amount |> Bonfire.Quantify.Measure.to_decimal() |> Decimal.negate(),
      opts
    )
  end

  def measurement_effect(_, %{id: id} = _measurement, amount, opts) do
    case Bonfire.Quantify.Measures.Queries.inc_quantity(id, amount, opts) do
      {1, _} ->
        # reload the measurement
        Bonfire.Quantify.Measures.one(id: id)

      _ ->
        # nothing was updated: either there is no such measure, or the update would take it below zero
        with {:ok, _measurement} <- Bonfire.Quantify.Measures.one(id: id) do
          {:error, "The quantity of the resource cannot go below zero"}
        end
    end
  end

  def return_updated_event(_event, {:error, e}) do
    {:error, e}
  end

  def return_updated_event(event, resource) do
    {:ok, %{event | resource_inventoried_as: resource}}
  end

  def return_updated_event(_event, {:error, e}, _) do
    {:error, e}
  end

  def return_updated_event(_event, _, {:error, e}) do
    {:error, e}
  end

  def return_updated_event(event, resource, to_resource) do
    {:ok,
     %{
       event
       | resource_inventoried_as: resource,
         to_resource_inventoried_as: to_resource
     }}
  end
end
