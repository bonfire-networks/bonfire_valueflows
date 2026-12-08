defmodule ValueFlows.Knowledge.Action.Migrations do
  @moduledoc false

  # the three ids that had dashes, as stored before the spec's camel case ids were used
  @renamed [
    {"deliver-service", "deliverService"},
    {"transfer-all-rights", "transferAllRights"},
    {"transfer-custody", "transferCustody"}
  ]

  # table and column of each stored action id; the resource's state is one too
  @columns [
    {"vf_event", "action_id"},
    {"vf_commitment", "action_id"},
    {"vf_intent", "action_id"},
    {"vf_claim", "action_id"},
    {"vf_value_calculation", "action_id"},
    {"vf_value_calculation", "value_action_id"},
    {"vf_resource", "state_id"}
  ]

  @doc "Renames the dashed action ids stored in rows to the camel case ones. A row with another id is left alone, so running it again changes nothing."
  def rename_dashed_ids(), do: rename(@renamed)

  @doc "Puts the dashed action ids back."
  def restore_dashed_ids(), do: rename(Enum.map(@renamed, fn {from, to} -> {to, from} end))

  defp rename(pairs) do
    repo = Bonfire.Common.Config.repo()

    for {table, column} <- @columns, {from, to} <- pairs do
      repo.query!("UPDATE #{table} SET #{column} = $1 WHERE #{column} = $2", [to, from])
    end

    :ok
  end
end
