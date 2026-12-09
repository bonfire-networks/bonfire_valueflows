defmodule ValueFlows.EconomicResource do
  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    source: "vf_resource",
    table_id: "2N0BSERVEDANDVSEFV1RES0VRC"

  import Bonfire.Common.Repo.Utils, only: [change_public: 1, change_disabled: 1]
  alias Ecto.Changeset

  alias Bonfire.Quantify.Measure
  alias Bonfire.Quantify.Unit

  # alias ValueFlows.Knowledge.Action
  alias ValueFlows.Knowledge.ResourceSpecification
  alias ValueFlows.Knowledge.ProcessSpecification

  alias ValueFlows.EconomicResource
  alias Bonfire.Common

  # @type t :: %__MODULE__{}

  pointable_schema do
    field(:name, :string)
    field(:note, :string)
    field(:tracking_identifier, :string)

    # whether an event may take its quantity below zero (eg. a mutual credit account); by default it may not
    field(:allow_negative, :boolean, default: false)

    belongs_to(:image, Bonfire.Files.Media)

    field(:classified_as, {:array, :string}, virtual: true)

    belongs_to(:conforms_to, ResourceSpecification)

    belongs_to(:current_location, Bonfire.Geolocate.Geolocation)

    belongs_to(:contained_in, EconomicResource)

    # optional context as in_scope_of
    belongs_to(:context, Needle.Pointer)

    # the spec's range for `state` is a string, no longer an Action
    # belongs_to(:state, Action, type: :string)
    field(:state_id, :string)

    belongs_to(:stage, ProcessSpecification)

    belongs_to(:primary_accountable, ValueFlows.Util.user_or_org_schema())

    belongs_to(:accounting_quantity, Measure, on_replace: :nilify)
    belongs_to(:onhand_quantity, Measure, on_replace: :nilify)

    belongs_to(:unit_of_effort, Unit, on_replace: :nilify)

    # has_many(:inputs, EconomicEvent, foreign_key: :resource_inventoried_as_id, references: :id)
    # has_many(:outputs, EconomicEvent, foreign_key: :to_resource_inventoried_as_id, references: :id)

    # TODO relations:
    # lot: ProductBatch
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
          ~w(note tracking_identifier current_location_id is_disabled image_id allow_negative context_id)a ++
          ~w(primary_accountable_id state_id stage_id contained_in_id unit_of_effort_id conforms_to_id current_location_id)a

  def create_changeset(
        creator,
        attrs
      ) do
    %EconomicResource{}
    |> Changeset.cast(attrs, @cast)
    |> Changeset.change(
      creator_id: Bonfire.Common.Types.uid(creator),
      is_public: true
    )
    |> Changeset.validate_required(@required)
    |> common_changeset(attrs)
  end

  def update_changeset(%EconomicResource{} = resource, attrs) do
    resource
    |> Changeset.cast(attrs, @cast)
    |> common_changeset(attrs)
  end

  def measure_fields do
    [:onhand_quantity, :accounting_quantity]
  end

  defp common_changeset(changeset, attrs) do
    changeset
    |> ValueFlows.Util.change_measures(attrs, measure_fields())
    |> change_public()
    |> change_disabled()
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module, do: ValueFlows.EconomicResource.EconomicResources
  @impl true
  def query_module, do: ValueFlows.EconomicResource.Queries

  def follow_filters, do: [:default]
end
