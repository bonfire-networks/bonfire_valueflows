defmodule ValueFlows.StageStateGraphQLTest do
  # `state` (a string) and `stage` (a process specification) as the spec's StateDomain and StageDomain have them: `state` on EconomicResource, EconomicEvent, Commitment and Intent, `stage` on EconomicResource, Commitment and Intent; and `RecipeProcess.hasDuration` as a Measure
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # the boundary check classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.EconomicResource.EconomicResources

  @create_commitment """
  mutation ($commitment: CommitmentCreateParams) {
    createCommitment(commitment: $commitment) { commitment { id state stage { id } } }
  }
  """

  @update_commitment """
  mutation ($commitment: CommitmentUpdateParams) {
    updateCommitment(commitment: $commitment) { commitment { id state stage { id } } }
  }
  """

  @create_intent """
  mutation ($intent: IntentCreateParams) {
    createIntent(intent: $intent) { intent { id state stage { id } } }
  }
  """

  @update_intent """
  mutation ($intent: IntentUpdateParams) {
    updateIntent(intent: $intent) { intent { id state stage { id } } }
  }
  """

  @create_event """
  mutation ($event: EconomicEventCreateParams!) {
    createEconomicEvent(event: $event) { economicEvent { id state } }
  }
  """

  @update_event """
  mutation ($event: EconomicEventUpdateParams!) {
    updateEconomicEvent(event: $event) { economicEvent { id state } }
  }
  """

  @resource """
  query ($id: ID) {
    economicResource(id: $id) { id state stage { id } }
  }
  """

  @field_type """
  query ($name: String!) {
    __type(name: $name) { fields { name type { name kind ofType { name } } } }
  }
  """

  defp run(user, query, variables),
    do: gql_post_data(user_conn(user), %{query: query, variables: variables})

  defp field_type(user, type_name, field_name) do
    assert %{"__type" => %{"fields" => fields}} = run(user, @field_type, %{"name" => type_name})
    assert %{"type" => type} = Enum.find(fields, &(&1["name"] == field_name))
    type["name"] || get_in(type, ["ofType", "name"])
  end

  describe "EconomicResource" do
    test "state is the string it was given, and stage is its process specification" do
      user = fake_agent!()
      spec = fake_process_specification!(user)

      assert {:ok, resource} =
               EconomicResources.create(
                 user,
                 economic_resource(%{state: "pass", stage: spec.id})
               )

      assert %{"economicResource" => fetched} = run(user, @resource, %{"id" => resource.id})
      assert fetched["state"] == "pass"
      assert fetched["stage"]["id"] == spec.id
    end

    test "a resource with no state and no stage returns null for both" do
      user = fake_agent!()

      assert {:ok, resource} =
               EconomicResources.create(
                 user,
                 economic_resource(%{}) |> Map.delete(:state)
               )

      assert %{"economicResource" => fetched} = run(user, @resource, %{"id" => resource.id})
      assert fetched["state"] == nil
      assert fetched["stage"] == nil
    end
  end

  describe "Commitment" do
    test "state and stage are set on create and replaced on update" do
      user = fake_agent!()
      spec = fake_process_specification!(user)
      other_spec = fake_process_specification!(user)

      assert %{"createCommitment" => %{"commitment" => created}} =
               run(user, @create_commitment, %{
                 "commitment" => %{
                   "action" => "produce",
                   "provider" => user.id,
                   "receiver" => user.id,
                   "state" => "pass",
                   "stage" => spec.id
                 }
               })

      assert created["state"] == "pass"
      assert created["stage"]["id"] == spec.id

      assert %{"updateCommitment" => %{"commitment" => updated}} =
               run(user, @update_commitment, %{
                 "commitment" => %{
                   "id" => created["id"],
                   "state" => "fail",
                   "stage" => other_spec.id
                 }
               })

      assert updated["state"] == "fail"
      assert updated["stage"]["id"] == other_spec.id
    end
  end

  describe "Intent" do
    test "state and stage are set on create and replaced on update" do
      user = fake_agent!()
      spec = fake_process_specification!(user)
      other_spec = fake_process_specification!(user)

      assert %{"createIntent" => %{"intent" => created}} =
               run(user, @create_intent, %{
                 "intent" => %{
                   "name" => "a reviewed draft",
                   "action" => "work",
                   "state" => "pass",
                   "stage" => spec.id
                 }
               })

      assert created["state"] == "pass"
      assert created["stage"]["id"] == spec.id

      assert %{"updateIntent" => %{"intent" => updated}} =
               run(user, @update_intent, %{
                 "intent" => %{"id" => created["id"], "state" => "fail", "stage" => other_spec.id}
               })

      assert updated["state"] == "fail"
      assert updated["stage"]["id"] == other_spec.id
    end
  end

  describe "EconomicEvent" do
    test "state is set on create and replaced on update" do
      user = fake_agent!()

      assert %{"createEconomicEvent" => %{"economicEvent" => created}} =
               run(user, @create_event, %{"event" => %{"action" => "work", "state" => "pass"}})

      assert created["state"] == "pass"

      assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
               run(user, @update_event, %{"event" => %{"id" => created["id"], "state" => "fail"}})

      assert updated["state"] == "fail"
    end
  end

  describe "schema" do
    test "RecipeProcess.hasDuration is a Measure, not a Duration" do
      user = fake_agent!()

      assert field_type(user, "RecipeProcess", "hasDuration") == "Measure"
    end

    test "EconomicResource.state is a String" do
      user = fake_agent!()

      assert field_type(user, "EconomicResource", "state") == "String"
    end
  end
end
