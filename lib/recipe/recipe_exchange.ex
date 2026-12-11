defmodule ValueFlows.RecipeExchange do
  @moduledoc "A VF recipe exchange: a name and a note. The recipe flows that stipulate it are the ones whose `recipe_clause_of_id` or `recipe_reciprocal_clause_of_id` it is. Who may read it is decided by its boundaries only."

  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    source: "vf_recipe_exchange",
    table_id: "6REC1PE0000000000RECP00004"

  alias Ecto.Changeset

  pointable_schema do
    field(:name, :string)
    field(:note, :string)

    belongs_to(:context, Needle.Pointer)

    belongs_to(:creator, ValueFlows.Util.user_schema())
  end

  @type attrs :: %{required(binary()) => term()} | %{required(atom()) => term()}

  @cast ~w[name note context_id]a

  @spec create_changeset(struct(), attrs()) :: Changeset.t()
  def create_changeset(creator, attrs) do
    %__MODULE__{}
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
    |> Changeset.change(creator_id: creator.id)
  end

  @spec update_changeset(struct(), attrs()) :: Changeset.t()
  def update_changeset(%__MODULE__{} = exchange, attrs) do
    exchange
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module(), do: ValueFlows.RecipeExchanges

  @impl true
  def query_module(), do: ValueFlows.RecipeExchange.Queries

  def follow_filters(), do: [:default]
end
