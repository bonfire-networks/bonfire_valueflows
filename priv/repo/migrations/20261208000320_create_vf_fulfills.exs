defmodule ValueFlows.Repo.Migrations.CreateVfFulfills do
  @moduledoc false
  # `fulfills` as a plain link from an economic event to a commitment; the `Fulfillment` type never had a table, so there is nothing to copy
  use Ecto.Migration

  def up, do: ValueFlows.Planning.Fulfills.Migrations.up()

  def down, do: ValueFlows.Planning.Fulfills.Migrations.down()
end
