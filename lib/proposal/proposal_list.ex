defmodule ValueFlows.ProposalList do
  @moduledoc "A VF proposal list: a name and a note, grouping proposals for publishing as a list. Who may read it is decided by its boundaries only. When it was created is the timestamp of its id (`Needle.ULID.timestamp/1`)."

  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    source: "vf_proposal_list",
    table_id: "6R0P0SA11STB4TCHEDF0RP0ST1"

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

  @spec update_changeset(struct(), attrs()) :: Changeset.t()
  def update_changeset(%__MODULE__{} = list, attrs) do
    list
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module(), do: ValueFlows.ProposalLists

  @impl true
  def query_module(), do: ValueFlows.ProposalList.Queries

  def follow_filters(), do: [:default]
end
