defmodule ValueFlows.Plan do
  @moduledoc "A VF plan: a name, a note and a due date, in the scope of a context. Who may read it is decided by its boundaries only. When it was created is the timestamp of its id (`Needle.ULID.timestamp/1`). What it includes are the processes, commitments and intents whose `planned_within_id` it is, and its independent demands the commitments whose `independent_demand_of_id` it is."

  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    source: "vf_plan",
    table_id: "6P1AN5SEQ0FPR0CESSESAN4C0M"

  alias Ecto.Changeset

  pointable_schema do
    field(:name, :string)
    field(:note, :string)
    field(:due, :utc_datetime_usec)

    # inScopeOf
    belongs_to(:context, Needle.Pointer)

    belongs_to(:creator, ValueFlows.Util.user_schema())
  end

  @type attrs :: %{required(binary()) => term()} | %{required(atom()) => term()}

  @cast ~w[name note due context_id]a

  @spec create_changeset(struct(), attrs()) :: Changeset.t()
  def create_changeset(creator, attrs) do
    %__MODULE__{}
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
    |> Changeset.change(creator_id: creator.id)
  end

  @spec update_changeset(struct(), attrs()) :: Changeset.t()
  def update_changeset(%__MODULE__{} = plan, attrs) do
    plan
    |> Changeset.cast(attrs, @cast)
    |> Changeset.validate_required([:name])
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module(), do: ValueFlows.Plans

  @impl true
  def query_module(), do: ValueFlows.Plan.Queries

  def follow_filters(), do: [:default]
end
