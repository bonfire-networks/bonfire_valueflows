defmodule ValueFlows.Proposal.ProposedToAgents.Migrations do
  @moduledoc false
  use Ecto.Migration

  import Needle.Migration

  @table "vf_proposed_to_agent"

  def up() do
    create_if_not_exists table(@table, primary_key: false) do
      # a proposal or a proposal list
      add_pointer(:proposed_id, :strong, Needle.Pointer, null: false, primary_key: true)
      add_pointer(:agent_id, :strong, Needle.Pointer, null: false, primary_key: true)
    end

    create_if_not_exists(index(@table, [:agent_id]))
  end

  def down(), do: drop_if_exists(table(@table))

  @doc "Copies the rows of `vf_proposed_to` into `vf_proposed_to_agent`. A row marked deleted is skipped, and a link already there is left alone. Does nothing where the old table is already gone."
  def copy_from_proposed_to() do
    repo = Bonfire.Common.Config.repo()

    if repo.query!("SELECT to_regclass('vf_proposed_to')").rows != [[nil]] do
      repo.query!("""
      INSERT INTO #{@table} (proposed_id, agent_id)
      SELECT p.proposed_id, p.proposed_to_id
      FROM vf_proposed_to p
      WHERE p.deleted_at IS NULL AND p.proposed_id IS NOT NULL AND p.proposed_to_id IS NOT NULL
      ON CONFLICT DO NOTHING
      """)
    end

    :ok
  end
end
