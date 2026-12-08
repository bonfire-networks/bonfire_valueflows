defmodule ValueFlows.Repo.Migrations.CreateVfProposedToAgent do
  @moduledoc false
  # `proposedTo` as a plain link from a proposal (or a proposal list) to an agent, with the rows of the existing `vf_proposed_to` copied in
  use Ecto.Migration

  def up do
    ValueFlows.Proposal.ProposedToAgents.Migrations.up()
    # the table is created only when the queued commands run, and the copy reads and writes it
    flush()
    ValueFlows.Proposal.ProposedToAgents.Migrations.copy_from_proposed_to()
  end

  def down, do: ValueFlows.Proposal.ProposedToAgents.Migrations.down()
end
