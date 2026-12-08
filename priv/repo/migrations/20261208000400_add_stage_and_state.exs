defmodule ValueFlows.Repo.Migrations.AddStageAndState do
  @moduledoc false
  # `state` (a string) on events, commitments and intents, and `stage` (a process specification) on commitments and intents, as the spec has them (resources have both already). The tables are read through writable views over their time span mixin, which list their columns when created, so each view is dropped and made again after the columns are added.
  use Ecto.Migration
  import Needle.Migration

  # the mixins the views join (see the migration that moved the time spans)
  @mixins [{"bonfire_data_time_span", ["has_beginning", "has_end"], required: true}]

  # table => columns to add as {name, type, pointer_table or nil}
  @tables [
    {"vf_event", [{:state, :string, nil}]},
    {"vf_commitment", [{:state, :string, nil}, {:stage_id, :pointer, "vf_process_spec"}]},
    {"vf_intent", [{:state, :string, nil}, {:stage_id, :pointer, "vf_process_spec"}]}
  ]

  def up do
    for {table, columns} <- @tables do
      drop_mixin_view(table <> "_view")

      alter table(table) do
        for {name, type, ref} <- columns do
          case type do
            :pointer -> add_pointer(name, :weak, ref, null: true)
            type -> add_if_not_exists(name, type)
          end
        end
      end

      flush()
      create_mixin_view(table, table <> "_view", table_columns(table), @mixins)
    end
  end

  def down do
    for {table, columns} <- Enum.reverse(@tables) do
      drop_mixin_view(table <> "_view")

      alter table(table) do
        for {name, _type, _ref} <- columns, do: remove_if_exists(name, :string)
      end

      flush()
      create_mixin_view(table, table <> "_view", table_columns(table), @mixins)
    end
  end

  defp table_columns(table) do
    repo().query!(
      "select column_name from information_schema.columns where table_name = $1 and table_schema = current_schema() order by ordinal_position",
      [table]
    ).rows
    |> List.flatten()
  end
end
