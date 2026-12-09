defmodule ValueFlows.EconomicEvent do
  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    # source: "vf_event",
    # a writable view joining the `vf_event` table with the mixins its fields moved to; migrations name the table itself
    source: "vf_event_view",
    table_id: "2CTVA10BSERVEDF10WS0FVA1VE"

  import Bonfire.Common.Repo.Utils, only: [change_public: 1, change_disabled: 1]

  alias Ecto.Changeset

  alias ValueFlows.Knowledge.Action
  alias ValueFlows.Knowledge.ResourceSpecification
  alias ValueFlows.EconomicEvent
  alias ValueFlows.EconomicResource
  alias ValueFlows.Process
  alias ValueFlows.ValueCalculation

  alias Bonfire.Quantify.Measure

  # @type t :: %__MODULE__{}

  pointable_schema do
    field(:note, :string)

    # field(:agreed_in, :string) # agreed_in removed from VF 1.0, replaced by Agreement links

    belongs_to(:realization_of, ValueFlows.Agreement)
    belongs_to(:reciprocal_realization_of, ValueFlows.Agreement)

    field(:has_beginning, :utc_datetime_usec)
    field(:has_end, :utc_datetime_usec)
    field(:has_point_in_time, :utc_datetime_usec)

    belongs_to(:action, Action, type: :string)

    field(:state, :string)

    belongs_to(:input_of, Process)
    belongs_to(:output_of, Process)

    belongs_to(:provider, ValueFlows.Util.user_or_org_schema())
    belongs_to(:receiver, ValueFlows.Util.user_or_org_schema())

    belongs_to(:resource_inventoried_as, EconomicResource)
    belongs_to(:to_resource_inventoried_as, EconomicResource)

    field(:resource_classified_as, {:array, :string}, virtual: true)

    belongs_to(:resource_conforms_to, ResourceSpecification)

    belongs_to(:resource_quantity, Measure, on_replace: :nilify)
    belongs_to(:effort_quantity, Measure, on_replace: :nilify)

    belongs_to(:context, Needle.Pointer)

    belongs_to(:at_location, Bonfire.Geolocate.Geolocation)
    belongs_to(:to_location, Bonfire.Geolocate.Geolocation)

    # `triggeredBy` is on Claim only, not on events
    # belongs_to(:triggered_by, EconomicEvent)

    belongs_to(:corrects, EconomicEvent)

    belongs_to(:calculated_using, ValueCalculation)

    # TODO:
    # track: [ProductionFlowItem!]
    # trace: [ProductionFlowItem!]
    # realizationOf: Agreement
    # appreciationOf: [Appreciation!]
    # appreciatedBy: [Appreciation!]
    # satisfies: [Satisfaction!]
    # field(:deletable, :boolean) # TODO - virtual field? how is it calculated?

    belongs_to(:creator, ValueFlows.Util.user_schema())

    field(:is_public, :boolean, virtual: true)
    field(:published_at, :utc_datetime_usec)
    field(:is_disabled, :boolean, virtual: true, default: false)
    field(:disabled_at, :utc_datetime_usec)
    field(:deleted_at, :utc_datetime_usec)

    timestamps(inserted_at: false)
  end

  @required ~w(action_id provider_id receiver_id is_public)a
  @cast @required ++
          ~w(note resource_classified_as has_beginning has_end has_point_in_time is_disabled state)a ++
          ~w(input_of_id output_of_id resource_conforms_to_id resource_inventoried_as_id to_resource_inventoried_as_id)a ++
          ~w(corrects_id at_location_id to_location_id context_id calculated_using_id realization_of_id reciprocal_realization_of_id)a

  def create_changeset(
        %{} = creator,
        attrs
      ) do
    validate_changeset(attrs)
    |> Changeset.change(creator_id: creator.id)
  end

  def validate_changeset(attrs \\ %{}) do
    %__MODULE__{}
    |> Changeset.cast(attrs, @cast)
    |> ValueFlows.Util.change_measures(attrs, measure_fields())
    |> validate_create_changeset()
  end

  def validate_create_changeset(cs) do
    cs
    |> Changeset.change(is_public: true)
    |> Changeset.validate_required(@required)
    |> common_changeset()
  end

  def update_changeset(%EconomicEvent{} = event, attrs) do
    event
    |> Changeset.cast(attrs, @cast)
    |> ValueFlows.Util.change_measures(attrs, measure_fields())
    |> common_changeset()
  end

  def measure_fields do
    [:resource_quantity, :effort_quantity]
  end

  defp common_changeset(changeset) do
    changeset
    |> Changeset.change(is_public: true)
    |> change_public()
    |> change_disabled()
    |> Changeset.foreign_key_constraint(
      :resource_inventoried_as_id,
      name: :vf_event_resource_inventoried_as_id_fkey
    )
    |> Changeset.foreign_key_constraint(
      :to_resource_inventoried_as_id,
      name: :vf_event_to_resource_inventoried_as_id_fkey
    )
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module, do: ValueFlows.EconomicEvent.EconomicEvents
  @impl true
  def query_module, do: ValueFlows.EconomicEvent.Queries

  def follow_filters, do: [:default]
end
