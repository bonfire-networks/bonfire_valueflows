defmodule ValueFlows.Plan.Migrations do
  @moduledoc false
  use Ecto.Migration

  import Needle.Migration

  alias ValueFlows.Plan

  @table "vf_plan"

  def up() do
    create_pointable_table(Plan) do
      add(:name, :text, null: false)
      add(:note, :text)
      add(:due, :timestamptz)

      add_pointer(:context_id, :weak, Needle.Pointer)
      add_pointer(:creator_id, :weak, ValueFlows.Util.user_schema())
    end

    create_if_not_exists(index(@table, [:creator_id]))
  end

  def down(), do: drop_pointable_table(Plan)
end
