defmodule ValueFlows.Repo.Migrations.DropVfEventTriggeredBy do
  @moduledoc false
  # `triggered_by_id` leaves events: `triggeredBy` is on claims only, and a value calculation now makes a claim. Events are read through a writable view over their time span mixin, which lists the table's columns when created, so the view is dropped and made again after the column goes. The down puts the column back empty; the links it held are not recoverable.
  use Ecto.Migration
  import Needle.Migration

  # the mixins the views join (see the migration that moved the time spans)
  @mixins [{"bonfire_data_time_span", ["has_beginning", "has_end"], required: true}]

  def up do
    drop_mixin_view("vf_event_view")

    alter table("vf_event") do
      remove_if_exists(:triggered_by_id, :uuid)
    end

    ensure_mixin_view("vf_event", "vf_event_view", @mixins)
  end

  def down do
    drop_mixin_view("vf_event_view")

    # pointer columns are checked first, as adding one also adds its foreign key, which `IF NOT EXISTS` doesn't guard
    if !column_exists?(repo(), "vf_event", :triggered_by_id) do
      alter table("vf_event") do
        add_pointer(:triggered_by_id, :weak, "vf_event", null: true)
      end
    end

    ensure_mixin_view("vf_event", "vf_event_view", @mixins)
  end
end
