defmodule ValueFlows.Process do
  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    # source: "vf_process",
    # a writable view joining the `vf_process` table with the mixins its fields moved to; migrations name the table itself
    source: "vf_process_view",
    table_id: "4AYF0R1NPVTST0BEC0ME0VTPVT"

  import Bonfire.Common.Repo.Utils, only: [change_public: 1, change_disabled: 1]

  alias Ecto.Changeset

  alias ValueFlows.Process
  # alias Bonfire.Quantify.Measure

  # alias ValueFlows.Knowledge.Action
  alias ValueFlows.Knowledge.ProcessSpecification
  alias ValueFlows.Planning.Intent
  alias ValueFlows.EconomicEvent

  # @type t :: %__MODULE__{}

  pointable_schema do
    field(:name, :string)
    field(:note, :string)

    # belongs_to(:image, Bonfire.Files.Media)

    field(:has_beginning, :utc_datetime_usec)
    field(:has_end, :utc_datetime_usec)

    field(:finished, :boolean, default: false)

    field(:classified_as, {:array, :string}, virtual: true)

    belongs_to(:based_on, ProcessSpecification)

    belongs_to(:context, Needle.Pointer)

    belongs_to(:planned_within, ValueFlows.Plan)

    has_many(:intended_inputs, Intent,
      foreign_key: :input_of_id,
      references: :id
    )

    has_many(:intended_outputs, Intent,
      foreign_key: :output_of_id,
      references: :id
    )

    has_many(:trace, EconomicEvent, foreign_key: :input_of_id, references: :id)
    has_many(:inputs, EconomicEvent, foreign_key: :input_of_id, references: :id)

    has_many(:track, EconomicEvent, foreign_key: :output_of_id, references: :id)

    has_many(:outputs, EconomicEvent,
      foreign_key: :output_of_id,
      references: :id
    )

    # TODO
    # workingAgents: [Agent!]
    # unplannedEconomicEvents(action: ID): [EconomicEvent!]

    # nextProcesses: [Process!]
    # previousProcesses: [Process!]

    # committedInputs(action: ID): [Commitment!]
    # committedOutputs(action: ID): [Commitment!]

    # plannedWithin: Plan
    # nestedIn: Scenario
    # field(:deletable, :boolean) # TODO - virtual field? how is it calculated?

    belongs_to(:creator, ValueFlows.Util.user_schema())

    field(:is_public, :boolean, virtual: true)
    field(:published_at, :utc_datetime_usec)
    field(:is_disabled, :boolean, virtual: true, default: false)
    field(:disabled_at, :utc_datetime_usec)
    field(:deleted_at, :utc_datetime_usec)

    timestamps(inserted_at: false)
  end

  @required ~w(name is_public)a
  @cast @required ++
          ~w(note has_beginning has_end finished is_disabled context_id based_on_id planned_within_id)a

  def validate_changeset(attrs \\ %{}) do
    %Process{}
    |> Changeset.cast(attrs, @cast)
    |> Changeset.change(is_public: true)
    |> Changeset.validate_required(@required)
    |> common_changeset()
  end

  def create_changeset(
        %{} = creator,
        attrs
      ) do
    attrs
    |> validate_changeset()
    |> Changeset.change(creator_id: creator.id)
  end

  def create_changeset(
        _,
        attrs
      ) do
    validate_changeset(attrs)
  end

  def update_changeset(%Process{} = process, attrs) do
    process
    |> Changeset.cast(attrs, @cast)
    |> common_changeset()
  end

  defp common_changeset(changeset) do
    changeset
    |> change_public()
    |> change_disabled()
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module, do: ValueFlows.Process.Processes
  @impl true
  def query_module, do: ValueFlows.Process.Queries

  def follow_filters, do: [:default]
end
