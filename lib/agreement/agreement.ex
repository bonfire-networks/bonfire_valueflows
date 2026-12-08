defmodule ValueFlows.Agreement do
  @moduledoc "A VF agreement: a name and a note, in the scope of a context. Who may read it is decided by its boundaries only. When it was created is the timestamp of its id (`Needle.ULID.timestamp/1`)."

  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    source: "vf_agreement",
    table_id: "2AGREEMENTMADEBETWEENPARTY"

  alias Ecto.Changeset

  pointable_schema do
    field(:name, :string)
    field(:note, :string)

    # inScopeOf
    belongs_to(:context, Needle.Pointer)

    # bundledIn, at most one
    belongs_to(:bundled_in, ValueFlows.AgreementBundle)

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

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module(), do: ValueFlows.Agreements

  @impl true
  def query_module(), do: ValueFlows.Agreement.Queries

  def follow_filters(), do: [:default]
end
