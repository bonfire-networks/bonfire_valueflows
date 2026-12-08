defmodule ValueFlows.Proposal do
  @moduledoc """
  Schema for proposal, using `Needle.Pointable`
  """
  use Needle.Pointable,
    otp_app: :bonfire_valueflows,
    # source: "vf_proposal",
    # a writable view joining the `vf_proposal` table with the mixins its fields moved to; migrations name the table itself
    source: "vf_proposal_view",
    table_id: "6R0P0SA11SMADE0FTW01NTENTS"

  import Bonfire.Common.Repo.Utils, only: [change_public: 1]
  alias Ecto.Changeset

  alias ValueFlows.Proposal
  # alias ValueFlows.Proposal.ProposedIntent
  # alias ValueFlows.Proposal.ProposedTo

  # alias ValueFlows.Planning.Intent

  # @type t :: %__MODULE__{}

  pointable_schema do
    field(:name, :string)
    field(:note, :string)

    # not `:created`, which everywhere else in Bonfire is the creator mixin: `Bonfire.Social.Objects.preload_creator/2` matches on that key and preloads it as an association
    field(:created_at, :utc_datetime_usec, source: :created)

    field(:has_beginning, :utc_datetime_usec)
    field(:has_end, :utc_datetime_usec)

    # TODO: should be the same as has_beginning?
    field(:published_at, :utc_datetime_usec)
    field(:is_public, :boolean, virtual: true)

    field(:is_disabled, :boolean, virtual: true, default: false)
    field(:disabled_at, :utc_datetime_usec)

    field(:deleted_at, :utc_datetime_usec)

    field(:unit_based, :boolean, default: false)

    # "offer" or "request"
    field(:purpose, :string)

    belongs_to(:creator, ValueFlows.Util.user_schema())

    belongs_to(:context, Needle.Pointer)

    belongs_to(:eligible_location, Bonfire.Geolocate.Geolocation)

    # disabled: `ProposedIntent` is replaced by the links in `vf_proposal_publishes`, read with `ValueFlows.Proposal.Publishes`
    # has_many(:publishes, ProposedIntent, foreign_key: :published_in_id)
    #
    # many_to_many(:publishes_intents, Intent,
    #   join_through: ProposedIntent,
    #   join_keys: [published_in_id: :id, publishes_id: :id]
    # )

    # disabled: `ProposedTo` is replaced by the links in `vf_proposed_to_agent`, read with `ValueFlows.Proposal.ProposedToAgents`
    # many_to_many(:proposed_to, Needle.Pointer,
    #   join_through: ProposedTo,
    #   join_keys: [proposed_id: :id, proposed_to_id: :id]
    # )

    timestamps(inserted_at: false)
  end

  @required ~w(name is_public)a
  @cast @required ++
          ~w(note has_beginning has_end unit_based purpose eligible_location_id context_id)a

  @purposes ~w(offer request)

  def create_changeset(
        %{} = creator,
        attrs
      ) do
    %Proposal{}
    |> Changeset.cast(attrs, @cast)
    |> Changeset.change(
      created_at: DateTime.utc_now(),
      creator_id: creator.id,
      is_public: true
    )
    |> Changeset.validate_required(@required)
    |> common_changeset()
  end

  def update_changeset(%Proposal{} = proposal, attrs) do
    proposal
    |> Changeset.cast(attrs, @cast)
    |> common_changeset()
  end

  defp common_changeset(changeset) do
    changeset
    |> Changeset.validate_inclusion(:purpose, @purposes)
    |> change_public()
    |> Changeset.foreign_key_constraint(
      :eligible_location,
      name: :vf_proposal_eligible_location_id_fkey
    )
  end

  @behaviour Bonfire.Common.SchemaModule
  @impl true
  def context_module, do: ValueFlows.Proposal.Proposals
  @impl true
  def query_module, do: ValueFlows.Proposal.Queries

  def follow_filters, do: [:default]
end
