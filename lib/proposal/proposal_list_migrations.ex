defmodule ValueFlows.ProposalList.Migrations do
  @moduledoc false
  use Ecto.Migration

  import Needle.Migration

  alias ValueFlows.ProposalList

  @table "vf_proposal_list"
  @lists_table "vf_proposal_lists"

  def up() do
    create_pointable_table(ProposalList) do
      add(:name, :text, null: false)
      add(:note, :text)

      add_pointer(:creator_id, :weak, ValueFlows.Util.user_schema())
    end

    # the proposals a list lists
    create_if_not_exists table(@lists_table, primary_key: false) do
      add_pointer(:list_id, :strong, @table, null: false, primary_key: true)
      # the table, as the source of Proposal is a view and a foreign key cannot reference a view
      add_pointer(:proposal_id, :strong, "vf_proposal", null: false, primary_key: true)
    end

    create_if_not_exists(index(@lists_table, [:proposal_id]))
  end

  def down() do
    drop_if_exists(table(@lists_table))
    drop_pointable_table(ProposalList)
  end
end
