defmodule ValueFlows.Knowledge.ResourceSpecification do
  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    source: "vf_resource_spec",
    table_id: "1PEC1F1CAT10NK1ND0FRES0VRC"

  import Bonfire.Common.Repo.Utils, only: [change_public: 1, change_disabled: 1]
  use Bonfire.Common.Utils

  alias Ecto.Changeset

  #
  # alias ValueFlows.Knowledge.Action
  alias ValueFlows.Knowledge.ResourceSpecification
  alias Bonfire.Quantify.Unit

  # @type t :: %__MODULE__{}

  pointable_schema do
    field(:name, :string)
    field(:note, :string)

    field(:substitutable, :boolean, default: false)
    field(:medium_of_exchange, :boolean, default: false)

    belongs_to(:image, Bonfire.Files.Media)

    # array of URI
    field(:resource_classified_as, {:array, :string}, virtual: true)

    # TODO hook up unit to contexts/resolvers
    belongs_to(:default_unit_of_effort, Unit, on_replace: :nilify)
    belongs_to(:default_unit_of_resource, Unit, on_replace: :nilify)

    belongs_to(:creator, ValueFlows.Util.user_schema())
    belongs_to(:context, Needle.Pointer)

    field(:is_public, :boolean, virtual: true)
    field(:published_at, :utc_datetime_usec)

    field(:is_disabled, :boolean, virtual: true, default: false)
    field(:disabled_at, :utc_datetime_usec)

    field(:deleted_at, :utc_datetime_usec)

    has_many(:conforming_resources, ValueFlows.EconomicResource, foreign_key: :conforms_to_id)

    timestamps(inserted_at: false)
  end

  @required ~w(name is_public)a
  @cast @required ++ ~w(note is_disabled context_id image_id substitutable medium_of_exchange)a

  def create_changeset(
        creator,
        %{id: _} = context,
        attrs
      ) do
    create_changeset(
      creator,
      attrs
    )
    |> Changeset.change(context_id: context.id)
  end

  def create_changeset(
        %{} = creator,
        attrs
      ) do
    create_changeset(
      nil,
      attrs
    )
    |> Changeset.change(creator_id: creator.id)
  end

  def create_changeset(
        _,
        attrs
      ) do
    %ResourceSpecification{}
    |> Changeset.cast(attrs, @cast)
    |> Changeset.change(is_public: true)
    |> change_units(attrs)
    |> Changeset.validate_required(@required)
    |> common_changeset()
  end

  def update_changeset(
        %ResourceSpecification{} = resource_spec,
        %{id: _} = context,
        attrs
      ) do
    resource_spec
    |> Changeset.cast(attrs, @cast)
    |> Changeset.change(context_id: context.id)
    |> change_units(attrs)
    |> common_changeset()
  end

  def update_changeset(%ResourceSpecification{} = resource_spec, attrs) do
    resource_spec
    |> Changeset.cast(attrs, @cast)
    |> change_units(attrs)
    |> common_changeset()
  end

  # a unit is changed only when given, so an update that doesn't mention it leaves it
  defp change_units(changeset, attrs) do
    Enum.reduce(
      [
        default_unit_of_effort: :default_unit_of_effort_id,
        default_unit_of_resource: :default_unit_of_resource_id
      ],
      changeset,
      fn {key, field}, changeset ->
        if is_map(attrs) and Map.has_key?(attrs, key),
          do: Changeset.put_change(changeset, field, Enums.attr_get_id(attrs, key)),
          else: changeset
      end
    )
  end

  defp common_changeset(changeset) do
    changeset
    # the column cannot be null: an explicit null means the default
    |> Changeset.update_change(:substitutable, &(&1 || false))
    |> Changeset.update_change(:medium_of_exchange, &(&1 || false))
    |> change_public()
    |> change_disabled()
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module,
    do: ValueFlows.Knowledge.ResourceSpecification.ResourceSpecifications

  @impl true
  def query_module, do: ValueFlows.Knowledge.ResourceSpecification.Queries

  def follow_filters, do: [:default]
end
