defmodule ValueFlows.Planning.Fulfills.Migrations do
  @moduledoc false
  use Ecto.Migration

  import Needle.Migration

  @table "vf_fulfills"

  def up() do
    create_if_not_exists table(@table, primary_key: false) do
      # the tables, as the event and commitment sources are views and a foreign key cannot reference a view
      add_pointer(:event_id, :strong, "vf_event", null: false, primary_key: true)
      add_pointer(:commitment_id, :strong, "vf_commitment", null: false, primary_key: true)
    end

    create_if_not_exists(index(@table, [:commitment_id]))
  end

  def down(), do: drop_if_exists(table(@table))
end
