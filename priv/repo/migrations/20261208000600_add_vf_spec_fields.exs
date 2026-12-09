defmodule ValueFlows.Repo.Migrations.AddVfSpecFields do
  @moduledoc false
  # fields the spec has: `corrects_id` on events (the event this one corrects), `minimum_quantity_id` on intents (a measure), and on resource specifications `default_unit_of_resource_id` (a unit) and `medium_of_exchange`. Events and intents are read through writable views over their time span mixin, which list the table's columns when created, so each view is dropped and made again after the columns change. Resource specifications have no view. A constant default is added without rewriting the table.
  use Ecto.Migration
  import Needle.Migration

  # the mixins the views join (see the migration that moved the time spans)
  @mixins [{"bonfire_data_time_span", ["has_beginning", "has_end"], required: true}]

  def up do
    drop_mixin_view("vf_event_view")

    # pointer columns are checked first, as adding one also adds its foreign key, which `IF NOT EXISTS` doesn't guard
    if !column_exists?(repo(), "vf_event", :corrects_id) do
      alter table("vf_event") do
        add_pointer(:corrects_id, :weak, "vf_event", null: true)
      end
    end

    ensure_mixin_view("vf_event", "vf_event_view", @mixins)

    drop_mixin_view("vf_intent_view")

    if !column_exists?(repo(), "vf_intent", :minimum_quantity_id) do
      alter table("vf_intent") do
        add_pointer(:minimum_quantity_id, :weak, Bonfire.Quantify.Measure, null: true)
      end
    end

    ensure_mixin_view("vf_intent", "vf_intent_view", @mixins)

    if !column_exists?(repo(), "vf_resource_spec", :default_unit_of_resource_id) do
      alter table("vf_resource_spec") do
        add_pointer(:default_unit_of_resource_id, :weak, Bonfire.Quantify.Unit, null: true)
      end
    end

    alter table("vf_resource_spec") do
      add_if_not_exists(:medium_of_exchange, :boolean, null: false, default: false)
    end
  end

  def down do
    alter table("vf_resource_spec") do
      remove_if_exists(:medium_of_exchange, :boolean)
      remove_if_exists(:default_unit_of_resource_id, :uuid)
    end

    drop_mixin_view("vf_intent_view")

    alter table("vf_intent") do
      remove_if_exists(:minimum_quantity_id, :uuid)
    end

    ensure_mixin_view("vf_intent", "vf_intent_view", @mixins)

    drop_mixin_view("vf_event_view")

    alter table("vf_event") do
      remove_if_exists(:corrects_id, :uuid)
    end

    ensure_mixin_view("vf_event", "vf_event_view", @mixins)
  end
end
