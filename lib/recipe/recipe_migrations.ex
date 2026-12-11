defmodule ValueFlows.Recipe.Migrations do
  @moduledoc false
  # the four recipe tables and the join between a recipe and the processes it includes. Every link but `recipeIncludes` is single-valued on one side, so it is a pointer column, and the many side is a query on that column.
  use Ecto.Migration

  import Needle.Migration

  @includes_table "vf_recipe_includes"

  def up() do
    create_pointable_table(ValueFlows.RecipeExchange) do
      add(:name, :text, null: false)
      add(:note, :text)

      add_pointer(:context_id, :weak, Needle.Pointer)
      add_pointer(:creator_id, :weak, ValueFlows.Util.user_schema())
    end

    create_pointable_table(ValueFlows.RecipeProcess) do
      add(:name, :text, null: false)
      add(:note, :text)

      add_pointer(:has_duration_id, :weak, Bonfire.Quantify.Measure)
      add_pointer(:process_conforms_to_id, :weak, ValueFlows.Knowledge.ProcessSpecification)
      add_pointer(:image_id, :weak, ValueFlows.Util.image_schema())
      add_pointer(:context_id, :weak, Needle.Pointer)
      add_pointer(:creator_id, :weak, ValueFlows.Util.user_schema())
    end

    create_pointable_table(ValueFlows.RecipeFlow) do
      add(:action_id, :string, null: false)
      add(:state, :text)
      add(:note, :text)

      add_pointer(:resource_quantity_id, :weak, Bonfire.Quantify.Measure)
      add_pointer(:effort_quantity_id, :weak, Bonfire.Quantify.Measure)
      add_pointer(:resource_conforms_to_id, :weak, ValueFlows.Knowledge.ResourceSpecification)
      add_pointer(:stage_id, :weak, ValueFlows.Knowledge.ProcessSpecification)
      add_pointer(:recipe_input_of_id, :weak, ValueFlows.RecipeProcess)
      add_pointer(:recipe_output_of_id, :weak, ValueFlows.RecipeProcess)
      add_pointer(:recipe_clause_of_id, :weak, ValueFlows.RecipeExchange)
      add_pointer(:recipe_reciprocal_clause_of_id, :weak, ValueFlows.RecipeExchange)
      add_pointer(:creator_id, :weak, ValueFlows.Util.user_schema())
    end

    create_pointable_table(ValueFlows.Recipe) do
      add(:name, :text, null: false)
      add(:note, :text)

      add_pointer(:primary_output_id, :weak, ValueFlows.Knowledge.ResourceSpecification)
      add_pointer(:context_id, :weak, Needle.Pointer)
      add_pointer(:creator_id, :weak, ValueFlows.Util.user_schema())
    end

    # the processes a recipe includes
    create_if_not_exists table(@includes_table, primary_key: false) do
      add_pointer(:recipe_id, :strong, "vf_recipe", null: false, primary_key: true)
      add_pointer(:process_id, :strong, "vf_recipe_process", null: false, primary_key: true)
    end

    create_if_not_exists(index(@includes_table, [:process_id]))

    for {table, column} <- [
          {"vf_recipe_flow", :recipe_input_of_id},
          {"vf_recipe_flow", :recipe_output_of_id},
          {"vf_recipe_flow", :recipe_clause_of_id},
          {"vf_recipe_flow", :recipe_reciprocal_clause_of_id},
          {"vf_recipe", :creator_id},
          {"vf_recipe_process", :creator_id},
          {"vf_recipe_flow", :creator_id},
          {"vf_recipe_exchange", :creator_id}
        ] do
      create_if_not_exists(index(table, [column]))
    end
  end

  def down() do
    drop_if_exists(table(@includes_table))
    drop_pointable_table(ValueFlows.Recipe)
    drop_pointable_table(ValueFlows.RecipeFlow)
    drop_pointable_table(ValueFlows.RecipeProcess)
    drop_pointable_table(ValueFlows.RecipeExchange)
  end
end
