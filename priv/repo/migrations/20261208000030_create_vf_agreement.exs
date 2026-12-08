defmodule ValueFlows.Repo.Migrations.CreateVfAgreement do
  @moduledoc false
  # the agreement pointable: a name, a note, a scope and a creator
  use Ecto.Migration

  def up, do: ValueFlows.Agreement.Migrations.up()

  def down, do: ValueFlows.Agreement.Migrations.down()
end
