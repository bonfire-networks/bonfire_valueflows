defmodule ValueFlows.Proposal.Migrations do
  @moduledoc false
  use Ecto.Migration
  import Needle.Migration

  @proposal_table "vf_proposal"
  @proposal_table_id "6R0P0SA11SMADE0FTW01NTENTS"

  def up do
    # create_pointable_table(ValueFlows.Proposal) do
    # the table, named here because Proposal's source is a view over it
    create_pointable_table(@proposal_table, @proposal_table_id) do
      add(:name, :string)
      add(:note, :text)

      add_pointer(:creator_id, :weak, ValueFlows.Util.user_schema(), null: true)
      add_pointer(:eligible_location_id, :weak, Bonfire.Geolocate.Geolocation, null: true)
      add_pointer(:context_id, :weak, Needle.Pointer, null: true)

      add(:unit_based, :boolean, default: false)

      add(:has_beginning, :timestamptz)
      add(:has_end, :timestamptz)
      add(:created, :timestamptz)

      add(:published_at, :timestamptz)
      add(:deleted_at, :timestamptz)
      add(:disabled_at, :timestamptz)

      timestamps(inserted_at: false, type: :utc_datetime_usec)
    end

    create_pointable_table(ValueFlows.Proposal.ProposedIntent) do
      add(:reciprocal, :boolean, null: true)
      add(:deleted_at, :timestamptz)

      # add_pointer(:publishes_id, :strong, ValueFlows.Planning.Intent, null: false)
      # the table, as Intent's source is a view over it and a foreign key cannot reference a view
      add_pointer(:publishes_id, :strong, "vf_intent", null: false)
      # add_pointer(:published_in_id, :strong, ValueFlows.Proposal, null: false)
      add_pointer(:published_in_id, :strong, @proposal_table, null: false)
    end

    create_pointable_table(ValueFlows.Proposal.ProposedTo) do
      add(:deleted_at, :timestamptz)
      add_pointer(:proposed_to_id, :weak, Needle.Pointer, null: false)
      add_pointer(:proposed_id, :weak, Needle.Pointer, null: false)
    end
  end

  @view "vf_proposal_view"
  # the mixin columns the view takes from `bonfire_data_time_span`, as the migration that made the view has them
  @view_mixins [{"bonfire_data_time_span", ["has_beginning", "has_end"], required: true}]

  @doc "Adds the `purpose` column to the table. The view selects the table's columns as they were when it was made, so it is made again with the new one."
  def add_purpose do
    drop_mixin_view(@view)

    alter table(@proposal_table) do
      add_if_not_exists(:purpose, :string)
    end

    recreate_view()
  end

  @doc "Undoes `add_purpose/0`."
  def remove_purpose do
    drop_mixin_view(@view)

    alter table(@proposal_table) do
      remove_if_exists(:purpose, :string)
    end

    recreate_view()
  end

  defp recreate_view do
    # the table's columns as they are once the queued commands have run
    flush()

    columns =
      repo().query!(
        "select column_name from information_schema.columns where table_name = $1 and table_schema = current_schema() order by ordinal_position",
        [@proposal_table]
      ).rows
      |> List.flatten()

    create_mixin_view(@proposal_table, @view, columns, @view_mixins)
  end

  def down do
    drop_pointable_table(ValueFlows.Proposal.ProposedTo)
    drop_pointable_table(ValueFlows.Proposal.ProposedIntent)
    # drop_pointable_table(ValueFlows.Proposal)
    drop_pointable_table(@proposal_table, @proposal_table_id)
  end
end
