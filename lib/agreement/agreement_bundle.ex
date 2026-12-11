defmodule ValueFlows.AgreementBundle do
  @moduledoc "A VF agreement bundle: a name and a note, grouping agreements to bundle detailed line item reciprocity, such as the lines of an order. Who may read it is decided by its boundaries only. When it was created is the timestamp of its id (`Needle.ULID.timestamp/1`)."

  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    source: "vf_agreement_bundle",
    table_id: "2AGREEMENTBVNDEDF0RAN0RDER"

  alias Ecto.Changeset

  pointable_schema do
    field(:name, :string)
    field(:note, :string)

    belongs_to(:creator, ValueFlows.Util.user_schema())
  end

  @type attrs :: %{required(binary()) => term()} | %{required(atom()) => term()}

  @cast ~w[name note]a

  @spec create_changeset(struct(), attrs()) :: Changeset.t()
  def create_changeset(creator, attrs) do
    %__MODULE__{}
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
    |> Changeset.change(creator_id: creator.id)
  end

  def update_changeset(%__MODULE__{} = bundle, attrs) do
    bundle
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module(), do: ValueFlows.AgreementBundles

  @impl true
  def query_module(), do: ValueFlows.AgreementBundle.Queries

  def follow_filters(), do: [:default]
end
