defmodule ValueFlows.Repo.Migrations.AddProposalPurpose do
  @moduledoc false
  # `Proposal.purpose`, "offer" or "request": a nullable string column on the proposal table, with the writable view over it made again to include it
  use Ecto.Migration

  def up, do: ValueFlows.Proposal.Migrations.add_purpose()

  def down, do: ValueFlows.Proposal.Migrations.remove_purpose()
end
