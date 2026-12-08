defmodule ValueFlows.Repo.Migrations.CreateVfProposalPublishes do
  @moduledoc false
  # `publishes` and `reciprocal` as plain links from a proposal to an intent, with the rows of the existing `vf_proposed_intent` copied in
  use Ecto.Migration

  def up do
    ValueFlows.Proposal.Publishes.Migrations.up()
    # the table is created only when the queued commands run, and the copy reads and writes it
    flush()
    ValueFlows.Proposal.Publishes.Migrations.copy_from_proposed_intent()
  end

  def down, do: ValueFlows.Proposal.Publishes.Migrations.down()
end
