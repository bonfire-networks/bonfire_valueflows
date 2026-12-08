defmodule ValueFlows.Repo.Migrations.CreateVfAgreementBundle do
  @moduledoc false
  # the agreement bundle pointable (a name, a note and a creator), and the `bundled_in_id` column of an agreement, at most one bundle each
  use Ecto.Migration

  def up do
    ValueFlows.AgreementBundle.Migrations.up()
    # the table is created only when the queued commands run, and the column references it
    flush()
    ValueFlows.AgreementBundle.Migrations.add_bundled_in()
  end

  def down do
    ValueFlows.AgreementBundle.Migrations.remove_bundled_in()
    flush()
    ValueFlows.AgreementBundle.Migrations.down()
  end
end
