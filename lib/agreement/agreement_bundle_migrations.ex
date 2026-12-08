defmodule ValueFlows.AgreementBundle.Migrations do
  @moduledoc false
  use Ecto.Migration

  import Needle.Migration

  alias ValueFlows.AgreementBundle

  def up() do
    create_pointable_table(AgreementBundle) do
      add(:name, :text, null: false)
      add(:note, :text)

      add_pointer(:creator_id, :weak, ValueFlows.Util.user_schema())
    end
  end

  def down(), do: drop_pointable_table(AgreementBundle)

  @doc "The bundle an agreement is in: at most one, as a column of the agreement."
  def add_bundled_in() do
    alter table("vf_agreement") do
      add_pointer(:bundled_in_id, :weak, AgreementBundle, null: true)
    end

    create_if_not_exists(index("vf_agreement", [:bundled_in_id]))
  end

  def remove_bundled_in() do
    alter table("vf_agreement") do
      remove_if_exists(:bundled_in_id, :uuid)
    end
  end
end
