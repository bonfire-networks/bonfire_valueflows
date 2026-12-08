defmodule ValueFlows.Knowledge.Action.ActionIdsMigrationTest do
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate

  alias ValueFlows.Knowledge.Action.Migrations

  defp stored_action_id(table, id) do
    %{rows: [[action_id]]} =
      repo().query!("SELECT action_id FROM #{table} WHERE id = $1", [Needle.ULID.dump!(id)])

    action_id
  end

  defp store_action_id!(table, id, action_id) do
    repo().query!("UPDATE #{table} SET action_id = $1 WHERE id = $2", [
      action_id,
      Needle.ULID.dump!(id)
    ])
  end

  test "the data step renames the dashed ids stored in rows and leaves the others" do
    user = fake_agent!()
    event = fake_economic_event!(user, %{action: "transferCustody"})
    other_event = fake_economic_event!(user, %{action: "dropoff"})
    intent = fake_intent!(user, %{action: "deliverService"})

    store_action_id!("vf_event", event.id, "transfer-custody")
    store_action_id!("vf_intent", intent.id, "deliver-service")

    assert "transfer-custody" == stored_action_id("vf_event", event.id)

    Migrations.rename_dashed_ids()
    # running it again changes nothing
    Migrations.rename_dashed_ids()

    assert "transferCustody" == stored_action_id("vf_event", event.id)
    assert "deliverService" == stored_action_id("vf_intent", intent.id)
    assert "dropoff" == stored_action_id("vf_event", other_event.id)
  end

  test "the step back restores the dashed ids" do
    user = fake_agent!()
    event = fake_economic_event!(user, %{action: "transferAllRights"})

    Migrations.restore_dashed_ids()

    assert "transfer-all-rights" == stored_action_id("vf_event", event.id)
  end
end
