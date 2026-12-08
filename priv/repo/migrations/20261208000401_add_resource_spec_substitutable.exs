defmodule ValueFlows.Repo.Migrations.AddResourceSpecSubstitutable do
  @moduledoc false
  # whether any resource of a type can be freely substituted for any other of that type; a constant default is added without rewriting the table
  use Ecto.Migration

  @table "vf_resource_spec"

  def up do
    alter table(@table) do
      add_if_not_exists(:substitutable, :boolean, null: false, default: false)
    end
  end

  def down do
    alter table(@table) do
      remove_if_exists(:substitutable, :boolean)
    end
  end
end
