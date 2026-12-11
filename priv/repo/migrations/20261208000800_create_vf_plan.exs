defmodule ValueFlows.Repo.Migrations.CreateVfPlan do
  @moduledoc false
  # the plan pointable (a name, a note, a due date, a scope and a creator), and the links to it: `planned_within_id` on processes, commitments and intents, and `independent_demand_of_id` on commitments. Each is a single link, so a plan's lists (what it includes, its independent demands) are queries on these columns. Processes, commitments and intents are read through writable views over their time span mixin, which list the table's columns when created, so each view is dropped and made again after the columns change.
  use Ecto.Migration
  import Needle.Migration

  # the mixins the views join (see the migration that moved the time spans)
  @mixins [{"bonfire_data_time_span", ["has_beginning", "has_end"], required: true}]

  # table => the pointer columns to add
  @links [
    {"vf_process", [:planned_within_id]},
    {"vf_commitment", [:planned_within_id, :independent_demand_of_id]},
    {"vf_intent", [:planned_within_id]}
  ]

  def up do
    ValueFlows.Plan.Migrations.up()
    # the table is created only when the queued commands run, and the columns reference it
    flush()

    for {table, columns} <- @links do
      drop_mixin_view(table <> "_view")

      # checked first, as adding a pointer also adds its foreign key, which `IF NOT EXISTS` doesn't guard
      for column <- columns, !column_exists?(repo(), table, column) do
        alter table(table) do
          add_pointer(column, :weak, "vf_plan", null: true)
        end

        create_if_not_exists(index(table, [column]))
      end

      ensure_mixin_view(table, table <> "_view", @mixins)
    end
  end

  def down do
    for {table, columns} <- Enum.reverse(@links) do
      drop_mixin_view(table <> "_view")

      alter table(table) do
        for column <- columns, do: remove_if_exists(column, :uuid)
      end

      ensure_mixin_view(table, table <> "_view", @mixins)
    end

    flush()
    ValueFlows.Plan.Migrations.down()
  end
end
