defmodule ValueFlows.Repo.Migrations.AddEventToLocation do
  @moduledoc false
  # `to_location_id` on events: the new location of the receiving resource, as the spec has it. Events are read through a writable view over their time span mixin, which lists its columns when created, so the view is dropped and made again after the column is added.
  use Ecto.Migration
  import Needle.Migration

  # the mixins the view joins (see the migration that moved the time spans)
  @mixins [{"bonfire_data_time_span", ["has_beginning", "has_end"], required: true}]

  def up do
    drop_mixin_view("vf_event_view")

    alter table("vf_event") do
      add_pointer(:to_location_id, :weak, Bonfire.Geolocate.Geolocation, null: true)
    end

    flush()
    create_mixin_view("vf_event", "vf_event_view", table_columns("vf_event"), @mixins)
  end

  def down do
    drop_mixin_view("vf_event_view")

    alter table("vf_event") do
      remove_if_exists(:to_location_id, :string)
    end

    flush()
    create_mixin_view("vf_event", "vf_event_view", table_columns("vf_event"), @mixins)
  end

  defp table_columns(table) do
    repo().query!(
      "select column_name from information_schema.columns where table_name = $1 and table_schema = current_schema() order by ordinal_position",
      [table]
    ).rows
    |> List.flatten()
  end
end
