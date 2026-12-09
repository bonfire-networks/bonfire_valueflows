defmodule ValueFlows.Repo.Migrations.CreateVfSettles do
  @moduledoc false
  # `settles` as a plain link from an economic event to a claim; the `Settlement` type never had a table, so there is nothing to copy
  use Ecto.Migration

  def up, do: ValueFlows.Claim.Settles.Migrations.up()

  def down, do: ValueFlows.Claim.Settles.Migrations.down()
end
