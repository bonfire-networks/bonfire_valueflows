defmodule ValueFlows.Util.FederationJSONTest do
  @moduledoc """
  The JSON of ValueFlows objects (`Bonfire.Common.Enums.nested_structs_to_json/1`, as federation logs it) writes a measure's amount as a JSON number, as it was when amounts were floats, now that they are decimals.
  """
  use ExUnit.Case, async: true
  @moduletag :backend

  alias Bonfire.Common.Enums
  alias Bonfire.Quantify.Measure

  test "a measure's decimal amount is a JSON number, with the exact digits" do
    json = Enums.nested_structs_to_json(%Measure{has_numerical_value: Decimal.new("0.10")})

    assert json =~ ~s("has_numerical_value":0.10)
    assert %{"has_numerical_value" => 0.1} = Jason.decode!(json)
  end

  test "a measure nested in a map has its amount as a JSON number too" do
    json =
      Enums.nested_structs_to_json(%{
        resource_quantity: %Measure{has_numerical_value: Decimal.new("5")}
      })

    assert %{"resource_quantity" => %{"has_numerical_value" => 5}} = Jason.decode!(json)
  end

  test "a geometry keeps its own GeoJSON encoding" do
    json = Enums.nested_structs_to_json(%{at: %Geo.Point{coordinates: {3.5, 50.1}, srid: 4326}})

    assert %{"at" => %{"type" => "Point", "coordinates" => [3.5, 50.1]}} = Jason.decode!(json)
  end

  test "control: other values keep their JSON form" do
    json = Enums.nested_structs_to_json(%{note: "5", count: 3, at: ~U[2026-12-02 10:00:00Z]})

    assert %{"note" => "5", "count" => 3, "at" => "2026-12-02T10:00:00Z"} = Jason.decode!(json)
  end
end
