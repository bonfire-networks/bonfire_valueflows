defmodule ValueFlows.Knowledge.Action.Actions do
  # @on_load :actions_map

  # the ids are the spec's camel case ones, as in https://w3id.org/valueflows
  @default_actions ~w(accept cite combine consume copy deliverService dropoff lower modify move pickup produce raise separate transfer transferAllRights transferCustody use work)

  # NOTE: you can define new actions below, but do not add them to @default_actions above unless they are already defined at https://w3id.org/valueflows

  # effects, as the spec gives them to each action; what an action leaves out is "notApplicable"
  defp action(id, label, note, effects) do
    struct!(
      %ValueFlows.Knowledge.Action{
        id: id,
        label: label,
        note: note,
        input_output: "notApplicable",
        pairs_with: "notApplicable",
        accounting_effect: "notApplicable",
        onhand_effect: "notApplicable",
        location_effect: "notApplicable",
        contained_effect: "notApplicable",
        accountable_effect: "notApplicable",
        stage_effect: "notApplicable",
        state_effect: "notApplicable",
        event_quantity: "resource",
        create_resource: "notApplicable"
      },
      effects
    )
  end

  def actions_map do
    [
      action(
        "dropoff",
        "dropoff",
        "transported resource or person leaves the process, the same resource will appear in input",
        input_output: "output",
        pairs_with: "pickup",
        onhand_effect: "increment",
        location_effect: "update",
        stage_effect: "update",
        state_effect: "update"
      ),
      action(
        "pickup",
        "pickup",
        "transported resource or person enters the process, the same resource will appear in output",
        input_output: "input",
        pairs_with: "dropoff",
        onhand_effect: "decrement",
        location_effect: "update",
        state_effect: "update"
      ),
      action(
        "consume",
        "consume",
        "for example an ingredient or component composed into the output, after the process the ingredient is gone",
        input_output: "input",
        accounting_effect: "decrement",
        onhand_effect: "decrement",
        state_effect: "update"
      ),
      action(
        "use",
        "use",
        "for example a tool used in process, after the process, the tool still exists",
        input_output: "input",
        event_quantity: "both",
        state_effect: "update"
      ),
      action("work", "work", "labor power towards a process",
        input_output: "input",
        event_quantity: "effort"
      ),
      action(
        "cite",
        "cite",
        "for example a design file, neither used nor consumed, the file remains available at all times",
        input_output: "input",
        state_effect: "update"
      ),
      action(
        "produce",
        "produce",
        "new resource created in that process or an existing stock resource added to",
        input_output: "output",
        create_resource: "optional",
        accounting_effect: "increment",
        onhand_effect: "increment",
        location_effect: "new",
        accountable_effect: "new",
        stage_effect: "update",
        state_effect: "update"
      ),
      action(
        "accept",
        "accept",
        "in processes like repair or modification or testing, the same resource will appear in output with vf:modify verb",
        input_output: "input",
        pairs_with: "modify",
        onhand_effect: "decrement",
        location_effect: "update",
        state_effect: "update"
      ),
      action(
        "modify",
        "modify",
        "in processes like repair or modification or testing, the same resource will appear in input with vf:accept verb",
        input_output: "output",
        pairs_with: "accept",
        onhand_effect: "increment",
        location_effect: "update",
        stage_effect: "update",
        state_effect: "update"
      ),
      action(
        "deliverService",
        "deliver service",
        "new service produced and delivered (being a service implies that an agent actively receives the service",
        input_output: "outputInput"
      ),
      action(
        "transferAllRights",
        "transfer all rights",
        "give full (in the human realm) rights and responsibilities to another agent, without transferring physical custody",
        create_resource: "optionalTo",
        accounting_effect: "decrementIncrement",
        accountable_effect: "updateTo",
        state_effect: "updateTo"
      ),
      action(
        "transferCustody",
        "transfer custody",
        "give physical custody and control of a resource, without full accounting or ownership rights",
        create_resource: "optionalTo",
        onhand_effect: "decrementIncrement",
        location_effect: "updateTo",
        state_effect: "updateTo"
      ),
      action(
        "transfer",
        "transfer",
        "give full rights and responsibilities plus physical custody",
        create_resource: "optionalTo",
        accounting_effect: "decrementIncrement",
        onhand_effect: "decrementIncrement",
        location_effect: "updateTo",
        accountable_effect: "updateTo",
        state_effect: "updateTo"
      ),
      action(
        "move",
        "move",
        "change location and/or identity of a resource with no change of agent",
        create_resource: "optionalTo",
        accounting_effect: "decrementIncrement",
        onhand_effect: "decrementIncrement",
        location_effect: "updateTo",
        state_effect: "updateTo"
      ),
      action(
        "raise",
        "raise",
        "adjusts a quantity up based on a beginning balance or inventory count",
        create_resource: "optional",
        accounting_effect: "increment",
        onhand_effect: "increment",
        accountable_effect: "new",
        state_effect: "update"
      ),
      action(
        "lower",
        "lower",
        "adjusts a quantity down based on a beginning balance or inventory count",
        create_resource: "optional",
        accounting_effect: "decrement",
        onhand_effect: "decrement",
        accountable_effect: "new",
        state_effect: "update"
      )
    ]
    |> Map.new(&{&1.id, &1})
  end

  def id(label) do
    with {:ok, action} <- action(label) do
      action.id
    else
      _ -> nil
    end
  end

  def action!(label) do
    with {:ok, action} <- action(label) do
      action
    else
      _ -> nil
    end
  end

  def action(%{id: id}), do: action(id)
  # the label an action shows is not its id, so it is looked up apart
  def action(%{label: label}), do: by_id_or_label(label)
  def action("https://w3id.org/valueflows#" <> label), do: action(label)

  def action(label) when is_atom(label) do
    action(Atom.to_string(label))
  end

  def action(label) do
    case actions_map()[label] do
      nil ->
        {:error, :not_found}

      action ->
        {:ok, action}
    end
  end

  defp by_id_or_label(label) do
    case action(label) do
      {:ok, action} ->
        {:ok, action}

      _ ->
        case Enum.find(actions_list(), &(&1.label == label)) do
          nil -> {:error, :not_found}
          action -> {:ok, action}
        end
    end
  end

  def actions_list() do
    Map.values(actions_map())
  end

  def default_actions, do: @default_actions
end
