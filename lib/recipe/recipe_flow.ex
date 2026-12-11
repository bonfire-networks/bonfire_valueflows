defmodule ValueFlows.RecipeFlow do
  @moduledoc "A VF recipe flow: an action with the quantities, resource specification, stage and state it asks for, as the input or output of a recipe process (`recipe_input_of`, `recipe_output_of`) and as a clause or reciprocal clause of a recipe exchange. Who may read it is decided by its boundaries only."

  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    source: "vf_recipe_flow",
    table_id: "6REC1PE0000000000RECP00003"

  alias Ecto.Changeset

  pointable_schema do
    belongs_to(:action, ValueFlows.Knowledge.Action, type: :string)

    field(:state, :string)
    field(:note, :string)

    belongs_to(:resource_quantity, Bonfire.Quantify.Measure, on_replace: :nilify)
    belongs_to(:effort_quantity, Bonfire.Quantify.Measure, on_replace: :nilify)

    belongs_to(:resource_conforms_to, ValueFlows.Knowledge.ResourceSpecification)
    belongs_to(:stage, ValueFlows.Knowledge.ProcessSpecification)

    belongs_to(:recipe_input_of, ValueFlows.RecipeProcess)
    belongs_to(:recipe_output_of, ValueFlows.RecipeProcess)
    belongs_to(:recipe_clause_of, ValueFlows.RecipeExchange)
    belongs_to(:recipe_reciprocal_clause_of, ValueFlows.RecipeExchange)

    belongs_to(:creator, ValueFlows.Util.user_schema())
  end

  @type attrs :: %{required(binary()) => term()} | %{required(atom()) => term()}

  @cast ~w[action_id state note resource_conforms_to_id stage_id recipe_input_of_id recipe_output_of_id recipe_clause_of_id recipe_reciprocal_clause_of_id]a

  def measure_fields, do: [:resource_quantity, :effort_quantity]

  @spec create_changeset(struct(), attrs()) :: Changeset.t()
  def create_changeset(creator, attrs) do
    %__MODULE__{}
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:action_id])
    |> Changeset.change(creator_id: creator.id)
    |> ValueFlows.Util.change_measures(attrs, measure_fields())
  end

  @spec update_changeset(struct(), attrs()) :: Changeset.t()
  def update_changeset(%__MODULE__{} = flow, attrs) do
    flow
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:action_id])
    |> ValueFlows.Util.change_measures(attrs, measure_fields())
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module(), do: ValueFlows.RecipeFlows

  @impl true
  def query_module(), do: ValueFlows.RecipeFlow.Queries

  def follow_filters(), do: [:default]
end
