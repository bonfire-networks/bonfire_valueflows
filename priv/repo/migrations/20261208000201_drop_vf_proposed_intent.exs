defmodule ValueFlows.Repo.Migrations.DropVfProposedIntent do
  @moduledoc false
  # the `ProposedIntent` class is replaced by the plain `vf_proposal_publishes` link, whose rows the earlier migration copied from this table
  use Ecto.Migration
  import Needle.Migration

  def up, do: drop_pointable_table(ValueFlows.Proposal.ProposedIntent)

  # recreates the empty table, not its rows
  def down do
    create_pointable_table(ValueFlows.Proposal.ProposedIntent) do
      add(:reciprocal, :boolean, null: true)
      add(:deleted_at, :timestamptz)
      add_pointer(:publishes_id, :strong, "vf_intent", null: false)
      add_pointer(:published_in_id, :strong, "vf_proposal", null: false)
    end
  end
end
