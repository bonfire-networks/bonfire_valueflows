defmodule ValueFlows.Repo.Migrations.CreateVfRecipes do
  @moduledoc false
  # the recipe, recipe process, recipe flow and recipe exchange pointables, and the join between a recipe and the processes it includes (the tables are created only if they don't exist)
  use Ecto.Migration

  def up, do: ValueFlows.Recipe.Migrations.up()

  def down, do: ValueFlows.Recipe.Migrations.down()
end
