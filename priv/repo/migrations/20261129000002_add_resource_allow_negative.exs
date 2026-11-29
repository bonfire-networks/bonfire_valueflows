defmodule ValueFlows.Repo.Migrations.AddResourceAllowNegative do
  @moduledoc false
  # a resource whose quantity may go below zero (eg. a mutual credit account); every other resource refuses an event that would take it below zero. A constant default is added without rewriting the table.
  use Ecto.Migration

  @table "vf_resource"

  def up do
    alter table(@table) do
      add_if_not_exists(:allow_negative, :boolean, null: false, default: false)
    end
  end

  def down do
    alter table(@table) do
      remove_if_exists(:allow_negative, :boolean)
    end
  end
end
