defmodule ValueFlows.Recipe do
  @moduledoc "A VF recipe: a name and a note, the resource specification it makes (`primary_output`), and the recipe processes it includes (rows of `vf_recipe_includes`, read with `ValueFlows.Recipes.includes/2`). Who may read it is decided by its boundaries only."

  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    source: "vf_recipe",
    table_id: "6REC1PE0000000000RECP00001"

  alias Ecto.Changeset

  pointable_schema do
    field(:name, :string)
    field(:note, :string)

    belongs_to(:primary_output, ValueFlows.Knowledge.ResourceSpecification)

    belongs_to(:context, Needle.Pointer)

    belongs_to(:creator, ValueFlows.Util.user_schema())
  end

  @type attrs :: %{required(binary()) => term()} | %{required(atom()) => term()}

  @cast ~w[name note primary_output_id context_id]a

  @spec create_changeset(struct(), attrs()) :: Changeset.t()
  def create_changeset(creator, attrs) do
    %__MODULE__{}
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
    |> Changeset.change(creator_id: creator.id)
  end

  @spec update_changeset(struct(), attrs()) :: Changeset.t()
  def update_changeset(%__MODULE__{} = recipe, attrs) do
    recipe
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module(), do: ValueFlows.Recipes

  @impl true
  def query_module(), do: ValueFlows.Recipe.Queries

  def follow_filters(), do: [:default]
end
