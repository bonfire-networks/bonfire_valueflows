defmodule ValueFlows.AllMigrations do
  @moduledoc """
  Catch-all migrations intended to be used to initialise new Bonfire apps.
  Add any new up/down ecto migrations in VF modules to the bottom of these two functions.
  """
  def up do
    ValueFlows.Planning.Intent.Migrations.up()

    ValueFlows.Proposal.Migrations.up()

    ValueFlows.Knowledge.ResourceSpecification.Migrations.up()
    ValueFlows.Knowledge.ProcessSpecification.Migrations.up()

    ValueFlows.ValueCalculation.Migrations.up()

    ValueFlows.EconomicResource.Migrations.up()
    ValueFlows.Process.Migrations.up()
    ValueFlows.EconomicEvent.Migrations.up()

    ValueFlows.Planning.Intent.Migrations.add_references()

    ValueFlows.Claim.Migrations.up()

    ValueFlows.Planning.Commitment.Migrations.up()

    # ValueFlows.Planning.Satisfaction.Migrations.up() - removed: a later migration drops the table; on a fresh install the import_commitment_satisfaction migration still creates it before the satisfies copy reads it
    ValueFlows.Planning.Satisfies.Migrations.up()

    ValueFlows.Proposal.Publishes.Migrations.up()
    ValueFlows.Proposal.ProposedToAgents.Migrations.up()
    ValueFlows.ProposalList.Migrations.up()

    ValueFlows.Agreement.Migrations.up()
    ValueFlows.AgreementBundle.Migrations.up()

    ValueFlows.Planning.Fulfills.Migrations.up()

    ValueFlows.Claim.Settles.Migrations.up()

    ValueFlows.Plan.Migrations.up()

    ValueFlows.Recipe.Migrations.up()
  end

  def down do
    ValueFlows.Recipe.Migrations.down()

    ValueFlows.Plan.Migrations.down()

    # first: their foreign keys reference the event, commitment and claim tables
    ValueFlows.Claim.Settles.Migrations.down()
    ValueFlows.Planning.Fulfills.Migrations.down()

    ValueFlows.Planning.Intent.Migrations.down()

    ValueFlows.Proposal.Migrations.down()

    ValueFlows.Knowledge.ResourceSpecification.Migrations.down()
    ValueFlows.Knowledge.ProcessSpecification.Migrations.down()

    ValueFlows.EconomicResource.Migrations.down()
    ValueFlows.Process.Migrations.down()
    ValueFlows.EconomicEvent.Migrations.down()

    ValueFlows.ValueCalculation.Migrations.down()

    ValueFlows.AgreementBundle.Migrations.down()
    ValueFlows.Agreement.Migrations.down()
    ValueFlows.Planning.Satisfies.Migrations.down()
    ValueFlows.Proposal.Publishes.Migrations.down()
    ValueFlows.Proposal.ProposedToAgents.Migrations.down()
    ValueFlows.ProposalList.Migrations.down()

    ValueFlows.Claim.Migrations.down()
    ValueFlows.Planning.Commitment.Migrations.down()

    # ValueFlows.Planning.Satisfaction.Migrations.down() - removed with its up: a later migration drops the table
  end
end
