defmodule ValueFlows.Repo.Migrations.RenameVfActionIds do
  @moduledoc false
  # the action ids are the spec's camel case ones (`transferCustody`, not `transfer-custody`), so the ids stored in rows are renamed
  use Ecto.Migration

  def up, do: ValueFlows.Knowledge.Action.Migrations.rename_dashed_ids()

  def down, do: ValueFlows.Knowledge.Action.Migrations.restore_dashed_ids()
end
