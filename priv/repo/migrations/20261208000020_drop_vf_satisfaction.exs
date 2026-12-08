defmodule ValueFlows.Repo.Migrations.DropVfSatisfaction do
  @moduledoc false
  # the `Satisfaction` class is replaced by the plain `vf_satisfies` link, whose rows the earlier migration copied from this table; the quantities, note and creator of the old rows are not kept
  use Ecto.Migration

  def up, do: ValueFlows.Planning.Satisfaction.Migrations.down()

  # recreates the empty table, not its rows
  def down, do: ValueFlows.Planning.Satisfaction.Migrations.up()
end
