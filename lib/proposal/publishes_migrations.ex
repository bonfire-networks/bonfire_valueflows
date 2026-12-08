defmodule ValueFlows.Proposal.Publishes.Migrations do
  @moduledoc false
  use Ecto.Migration

  import Needle.Migration

  @table "vf_proposal_publishes"

  def up() do
    create_if_not_exists table(@table, primary_key: false) do
      # the tables, as the sources of Proposal and Intent are views and a foreign key cannot reference a view
      add_pointer(:proposal_id, :strong, "vf_proposal", null: false, primary_key: true)
      add_pointer(:intent_id, :strong, "vf_intent", null: false, primary_key: true)
      # true for an intent of the reciprocal side (the price), false for a published one
      add(:reciprocal, :boolean, null: false, default: false, primary_key: true)
    end

    create_if_not_exists(index(@table, [:intent_id]))
  end

  def down(), do: drop_if_exists(table(@table))

  @doc "Copies the rows of `vf_proposed_intent` into `vf_proposal_publishes`, a row with no reciprocal flag as a published one. A row marked deleted is skipped, and a link already there is left alone. Does nothing where the old table is already gone."
  def copy_from_proposed_intent() do
    repo = Bonfire.Common.Config.repo()

    if repo.query!("SELECT to_regclass('vf_proposed_intent')").rows != [[nil]] do
      repo.query!("""
      INSERT INTO #{@table} (proposal_id, intent_id, reciprocal)
      SELECT p.published_in_id, p.publishes_id, COALESCE(p.reciprocal, false)
      FROM vf_proposed_intent p
      WHERE p.deleted_at IS NULL AND p.published_in_id IS NOT NULL AND p.publishes_id IS NOT NULL
      ON CONFLICT DO NOTHING
      """)
    end

    :ok
  end
end
