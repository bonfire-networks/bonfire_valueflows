defmodule ValueFlows.Agreement.Migrations do
  @moduledoc false
  use Ecto.Migration

  import Needle.Migration

  alias ValueFlows.Agreement

  def up() do
    create_pointable_table(Agreement) do
      add(:name, :text, null: false)
      add(:note, :text)

      add_pointer(:context_id, :weak, Needle.Pointer)
      add_pointer(:creator_id, :weak, ValueFlows.Util.user_schema())
    end

    create_if_not_exists(index("vf_agreement", [:context_id]))
  end

  def down(), do: drop_pointable_table(Agreement)
end
