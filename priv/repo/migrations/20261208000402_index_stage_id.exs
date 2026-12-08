defmodule ValueFlows.Repo.Migrations.IndexStageId do
  @moduledoc false
  # the `resourcesCurrentlyAtStage` and `commitmentsRequiringStage` edges of a process specification look rows up by `stage_id`, which is null on most rows, so the indexes only hold the rows that have one
  use Ecto.Migration

  def up do
    create_if_not_exists(index("vf_resource", [:stage_id], where: "stage_id is not null"))
    create_if_not_exists(index("vf_commitment", [:stage_id], where: "stage_id is not null"))
  end

  def down do
    drop_if_exists(index("vf_commitment", [:stage_id], where: "stage_id is not null"))
    drop_if_exists(index("vf_resource", [:stage_id], where: "stage_id is not null"))
  end
end
