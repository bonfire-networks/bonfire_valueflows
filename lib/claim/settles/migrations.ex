defmodule ValueFlows.Claim.Settles.Migrations do
  @moduledoc false
  use Ecto.Migration

  import Needle.Migration

  @table "vf_settles"

  def up() do
    create_if_not_exists table(@table, primary_key: false) do
      # the tables, as the event source is a view and a foreign key cannot reference a view
      add_pointer(:event_id, :strong, "vf_event", null: false, primary_key: true)
      add_pointer(:claim_id, :strong, "vf_claim", null: false, primary_key: true)
    end

    create_if_not_exists(index(@table, [:claim_id]))
  end

  def down(), do: drop_if_exists(table(@table))
end
