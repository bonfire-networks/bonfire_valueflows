defmodule ValueFlows.Repo.Migrations.AddEventToLocation do
  @moduledoc false
  # `to_location_id` on events: the new location of the receiving resource, as the spec has it. Events are read through a writable view over their time span mixin, which lists its columns when created, so the view is dropped and made again after the column is added.
  use Ecto.Migration
  import Needle.Migration

  # the mixins the view joins (see the migration that moved the time spans)
  @mixins [{"bonfire_data_time_span", ["has_beginning", "has_end"], required: true}]

  def up do
    drop_mixin_view("vf_event_view")

    # checked first, as adding a pointer also adds its foreign key, which `IF NOT EXISTS` doesn't guard
    if !column_exists?(repo(), "vf_event", :to_location_id) do
      alter table("vf_event") do
        add_pointer(:to_location_id, :weak, Bonfire.Geolocate.Geolocation, null: true)
      end
    end

    ensure_mixin_view("vf_event", "vf_event_view", @mixins)
  end

  def down do
    drop_mixin_view("vf_event_view")

    alter table("vf_event") do
      remove_if_exists(:to_location_id, :string)
    end

    ensure_mixin_view("vf_event", "vf_event_view", @mixins)
  end
end
