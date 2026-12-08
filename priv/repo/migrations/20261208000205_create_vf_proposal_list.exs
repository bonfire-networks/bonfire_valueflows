defmodule ValueFlows.Repo.Migrations.CreateVfProposalList do
  @moduledoc false
  # the proposal list pointable (a name, a note and a creator) and the table of the proposals it lists
  use Ecto.Migration

  def up, do: ValueFlows.ProposalList.Migrations.up()

  def down, do: ValueFlows.ProposalList.Migrations.down()
end
