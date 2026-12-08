defmodule ValueFlows.Repo.Migrations.AddVfAgreementLinks do
  @moduledoc false
  # an agreement is linked by a commitment (`clause_of_id`, `reciprocal_clause_of_id`) and by an economic event (`realization_of_id`, `reciprocal_realization_of_id`), at most one agreement each, and the free text `agreed_in` of commitments, events and claims is dropped, its values not kept. Commitments and events are read through writable views over their time span mixin, which list the table's columns when created, so each view is dropped and made again after the columns change.
  use Ecto.Migration
  import Needle.Migration

  # the mixins the views join (see the migration that moved the time spans)
  @mixins [{"bonfire_data_time_span", ["has_beginning", "has_end"], required: true}]

  @tables [
    {"vf_commitment", [:clause_of_id, :reciprocal_clause_of_id]},
    {"vf_event", [:realization_of_id, :reciprocal_realization_of_id]}
  ]

  def up do
    for {table, columns} <- @tables do
      drop_mixin_view(table <> "_view")

      alter table(table) do
        for column <- columns, do: add_pointer(column, :weak, ValueFlows.Agreement, null: true)
        remove_if_exists(:agreed_in, :string)
      end

      for column <- columns, do: create_if_not_exists(index(table, [column]))

      flush()
      create_mixin_view(table, table <> "_view", table_columns(table), @mixins)
    end

    alter table("vf_claim") do
      remove_if_exists(:agreed_in, :text)
    end
  end

  def down do
    alter table("vf_claim") do
      add_if_not_exists(:agreed_in, :text)
    end

    for {table, columns} <- Enum.reverse(@tables) do
      drop_mixin_view(table <> "_view")

      alter table(table) do
        for column <- columns, do: remove_if_exists(column, :uuid)
        add_if_not_exists(:agreed_in, :string)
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
