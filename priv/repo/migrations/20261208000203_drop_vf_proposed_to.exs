defmodule ValueFlows.Repo.Migrations.DropVfProposedTo do
  @moduledoc false
  # the `ProposedTo` class is replaced by the plain `vf_proposed_to_agent` link, whose rows the earlier migration copied from this table
  use Ecto.Migration
  import Needle.Migration

  def up, do: drop_pointable_table(ValueFlows.Proposal.ProposedTo)

  # recreates the empty table, not its rows
  def down do
    create_pointable_table(ValueFlows.Proposal.ProposedTo) do
      add(:deleted_at, :timestamptz)
      add_pointer(:proposed_to_id, :weak, Needle.Pointer, null: false)
      add_pointer(:proposed_id, :weak, Needle.Pointer, null: false)
    end
  end
end
