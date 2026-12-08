defmodule ValueFlows.Planning.Satisfies.Migrations do
  @moduledoc false
  use Ecto.Migration

  import Needle.Migration

  @table "vf_satisfies"

  def up() do
    create_if_not_exists table(@table, primary_key: false) do
      # a commitment or an economic event
      add_pointer(:satisfier_id, :strong, Needle.Pointer, null: false, primary_key: true)
      # the table, as Intent's source is a view over it and a foreign key cannot reference a view
      add_pointer(:intent_id, :strong, "vf_intent", null: false, primary_key: true)
    end

    create_if_not_exists(index(@table, [:intent_id]))
  end

  def down(), do: drop_if_exists(table(@table))

  @doc "Copies the two ids of each `vf_satisfaction` row into `vf_satisfies`. A row missing either id is skipped, and a link already there is left alone. The quantities, note and creator of a row are not copied."
  def copy_from_satisfaction() do
    Bonfire.Common.Config.repo().query!("""
    INSERT INTO #{@table} (satisfier_id, intent_id)
    SELECT s.satisfied_by_id, s.satisfies_id
    FROM vf_satisfaction s
    WHERE s.satisfied_by_id IS NOT NULL AND s.satisfies_id IS NOT NULL
    ON CONFLICT DO NOTHING
    """)

    :ok
  end
end
