defmodule ValueFlows.Repo.Migrations.CreateVfSatisfies do
  @moduledoc false
  # `satisfies` as a plain link from a commitment or an economic event to an intent, with the two ids of the existing `vf_satisfaction` rows copied in
  use Ecto.Migration

  def up do
    ValueFlows.Planning.Satisfies.Migrations.up()
    # the table is created only when the queued commands run, and the copy reads and writes it
    flush()
    ValueFlows.Planning.Satisfies.Migrations.copy_from_satisfaction()
  end

  def down, do: ValueFlows.Planning.Satisfies.Migrations.down()
end
