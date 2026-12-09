defmodule ValueFlows.RemovedTypesGraphQLTest do
  # the types and fields the spec does not have are gone from the schema, read by introspection
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  @introspection """
  {
    __schema {
      queryType { fields { name } }
      mutationType { fields { name } }
      types {
        name
        fields { name args { name } }
        inputFields { name }
      }
    }
  }
  """

  @removed_type_prefixes ~w(Appreciation Scenario AgentRelationship ProductBatch)

  @removed_field_prefixes ~w(appreciation scenario agentRelationship productBatch)

  @removed_field_names ~w(relationships relationshipsAsSubject relationshipsAsObject roles lot nestedIn refinementOf scenariosInScope appreciationOf appreciatedBy appreciationWith)

  setup do
    user = fake_agent!()

    assert %{"__schema" => schema} = gql_post_data(user_conn(user), %{query: @introspection})

    {:ok, schema: schema}
  end

  defp starts_with_any?(name, prefixes), do: Enum.any?(prefixes, &String.starts_with?(name, &1))

  test "Appreciation, Scenario, AgentRelationship and ProductBatch are gone, with their params",
       %{
         schema: schema
       } do
    type_names = Enum.map(schema["types"], & &1["name"])

    # the schema is read, and still has its neighbours
    assert "EconomicEvent" in type_names
    assert "Claim" in type_names

    assert Enum.filter(type_names, &starts_with_any?(&1, @removed_type_prefixes)) == []

    # nothing is left of the units of time of a scenario definition either
    refute Enum.any?(type_names, &(&1 in ~w(Duration IDuration TimeUnit)))
  end

  test "their queries and mutations are gone", %{schema: schema} do
    query_fields = Enum.map(schema["queryType"]["fields"], & &1["name"])
    mutation_fields = Enum.map(schema["mutationType"]["fields"], & &1["name"])

    # control
    assert "claims" in query_fields
    assert "createClaim" in mutation_fields

    assert Enum.filter(query_fields ++ mutation_fields, fn name ->
             starts_with_any?(name, @removed_field_prefixes) or
               String.ends_with?(name, ~w(Appreciation Scenario ScenarioDefinition ProductBatch)) or
               String.contains?(name, ["AgentRelationship", "Scenario"])
           end) == []
  end

  test "the fields that returned them are gone from every type", %{schema: schema} do
    types = Enum.filter(schema["types"], &(not String.starts_with?(&1["name"], "__")))

    person = Enum.find(types, &(&1["name"] == "Person"))
    # control: the type is read with its fields
    assert "name" in Enum.map(person["fields"], & &1["name"])

    leftover =
      for type <- types,
          field <- (type["fields"] || []) ++ (type["inputFields"] || []),
          field["name"] in @removed_field_names,
          do: {type["name"], field["name"]}

    assert leftover == []
  end

  test "EconomicResource has no lot, and Claim has triggeredBy and settledBy", %{schema: schema} do
    fields = fn type_name ->
      schema["types"]
      |> Enum.find(&(&1["name"] == type_name))
      |> Map.fetch!("fields")
      |> Enum.map(& &1["name"])
    end

    assert "onhandQuantity" in fields.("EconomicResource")
    refute "lot" in fields.("EconomicResource")

    assert "triggeredBy" in fields.("Claim")
    assert "settledBy" in fields.("Claim")
    assert "settles" in fields.("EconomicEvent")
    refute "triggeredBy" in fields.("EconomicEvent")
  end
end
