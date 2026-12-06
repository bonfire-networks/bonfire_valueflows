defmodule Bonfire.ValueFlows.ReferencedMediaUploadersTest do
  @moduledoc """
  The GraphQL upload maps a ValueFlows `image` field to `ImageUploader` and writes `image_id`, so a Waffle-era media one of these columns points at was stored by it. This extension declares that next to its `referenced_by`, for `Bonfire.Files.DataMigrations.MigrateWaffleEraFiles`.
  """
  use Bonfire.ValueFlows.DataCase, async: true
  @moduletag :backend

  test "each ValueFlows schema that holds an image names ImageUploader for its image_id" do
    declared =
      Bonfire.Common.Config.get([Bonfire.Files.Media, :uploader_by_reference], [])

    for schema <- [
          ValueFlows.Planning.Intent,
          ValueFlows.EconomicResource,
          ValueFlows.Knowledge.ResourceSpecification
        ] do
      assert [image_id: Bonfire.Files.ImageUploader] == Keyword.get(declared, schema),
             "#{inspect(schema)} should name ImageUploader for image_id"
    end
  end
end
