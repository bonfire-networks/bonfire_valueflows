defmodule ValueFlows.RecipeProcess do
  @moduledoc "A VF recipe process: a name, a note, a planned duration, the process specification it conforms to and an image. Its inputs and outputs are the recipe flows whose `recipe_input_of_id` or `recipe_output_of_id` it is. Who may read it is decided by its boundaries only."

  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    source: "vf_recipe_process",
    table_id: "6REC1PE0000000000RECP00002"

  alias Ecto.Changeset

  pointable_schema do
    field(:name, :string)
    field(:note, :string)

    belongs_to(:has_duration, Bonfire.Quantify.Measure, on_replace: :nilify)
    belongs_to(:process_conforms_to, ValueFlows.Knowledge.ProcessSpecification)
    belongs_to(:image, Bonfire.Files.Media)

    belongs_to(:context, Needle.Pointer)

    belongs_to(:creator, ValueFlows.Util.user_schema())
  end

  @type attrs :: %{required(binary()) => term()} | %{required(atom()) => term()}

  @cast ~w[name note process_conforms_to_id image_id context_id]a

  @spec create_changeset(struct(), attrs()) :: Changeset.t()
  def create_changeset(creator, attrs) do
    %__MODULE__{}
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
    |> Changeset.change(creator_id: creator.id)
    |> ValueFlows.Util.change_measures(attrs, [:has_duration])
  end

  @spec update_changeset(struct(), attrs()) :: Changeset.t()
  def update_changeset(%__MODULE__{} = process, attrs) do
    process
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
    |> ValueFlows.Util.change_measures(attrs, [:has_duration])
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module(), do: ValueFlows.RecipeProcesses

  @impl true
  def query_module(), do: ValueFlows.RecipeProcess.Queries

  def follow_filters(), do: [:default]
end
