defmodule ValueFlows.Knowledge.Action do
  use Ecto.Schema

  # import Bonfire.Common.Repo.Utils, only: [change_public: 1, change_disabled: 1]

  # import Ecto.Enum

  # alias Ecto.Changeset
  # alias ValueFlows.Knowledge.Action

  # defenum label_enum, work: 0, produce: 1, consume: 2, use: 3, consume: 4, transfer: 5

  # @type t :: %__MODULE__{}

  # the id is the spec's camel case verb, such as "transferCustody"
  @primary_key {:id, :string, autogenerate: false}
  embedded_schema do
    # A display label for the action.
    field(:label, :string)

    # Denotes if a process input or output, or not related to a process.
    # enum: "input", "output", "outputInput", "notApplicable"
    field(:input_output, :string)

    # The action that should be included on the other direction of the process, for example accept with modify.
    # possible values: "notApplicable" (null), or any of the actions (foreign key)
    # TODO: do we want to do this as an actual Action (optional)? In the VF spec they are NamedIndividuals defined in the spec, including "notApplicable".
    field(:pairs_with, :string)

    # The accounting effect of an economic event on a resource.
    # enum: "increment", "decrement", "decrementIncrement", "incrementTo", "notApplicable"
    field(:accounting_effect, :string)

    # The onhand effect of an economic event on a resource; same values as the accounting effect.
    field(:onhand_effect, :string)

    # The effect on the current location of the resource, "new", "update", "updateTo", "notApplicable". Declared only: applying it to resources is not done yet.
    field(:location_effect, :string)

    # The effect for a resource contained in another, "update", "remove", "notApplicable". Declared only.
    field(:contained_effect, :string)

    # The effect on the primary accountable agent of the resource, "new", "updateTo", "notApplicable". Declared only.
    field(:accountable_effect, :string)

    # The effect on the stage of the resource, "update", "notApplicable". Declared only.
    field(:stage_effect, :string)

    # The effect on the state of the resource, "update", "updateTo", "notApplicable". Declared only.
    field(:state_effect, :string)

    # Whether only the resource quantity, only the effort quantity or both make sense on an event: "resource", "effort", "both".
    field(:event_quantity, :string)

    # Whether an event with this action can create a resource or increment an existing one: "optional", "optionalTo", "notApplicable".
    field(:create_resource, :string)

    # description of the action (not part of VF, and not in the API)
    field(:note, :string)

    timestamps()
  end

  # @required ~w(label accounting_effect)a
  # @cast @required ++ ~w(input_output pairs_with note)a

  # def create_changeset(attrs) do
  #   %Action{}
  #   |> Changeset.cast(attrs, @cast)
  #   |> Changeset.validate_required(@required)
  #   |> common_changeset()
  # end

  # def update_changeset(%Action{} = action, attrs) do
  #   action
  #   |> Changeset.cast(attrs, @cast)
  #   |> common_changeset()
  # end

  # defp common_changeset(changeset) do
  #   changeset
  # end
end
