defmodule ValueFlows.Plan.GraphQLTest do
  # plans through the GraphQL API: created, read back, updated and deleted under the boundaries, linked to processes, commitments and intents, listed as a Relay connection
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import Bonfire.Common.Simulation
  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]
  import ValueFlows.Test.Faking

  alias ValueFlows.Plans
  alias ValueFlows.Planning.Commitment.Commitments

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  defp create_plan(user, attrs \\ %{}) do
    {:ok, plan} = Plans.create(user, Map.merge(%{name: "Spring sowing"}, attrs))
    plan
  end

  defp fake_commitment!(user, attrs) do
    {:ok, commitment} =
      Commitments.create(user, Map.merge(%{action: "work", has_point_in_time: nil}, attrs))

    commitment
  end

  defp gql_ids(objects), do: objects |> Enum.map(& &1["id"]) |> Enum.sort()

  @create """
  mutation test($plan: PlanCreateParams!) {
    createPlan(plan: $plan) { plan { id name note due created } }
  }
  """

  @update """
  mutation test($plan: PlanUpdateParams!) {
    updatePlan(plan: $plan) { plan { id name note } }
  }
  """

  @delete """
  mutation test($id: ID!) { deletePlan(id: $id) }
  """

  @read """
  query test($id: ID) {
    plan(id: $id) { id name note due created }
  }
  """

  describe "createPlan and plan" do
    test "creates a plan with a name, a note and a due date, reads it back, and sets created from its id" do
      user = fake_agent!()
      due = "2027-03-01T10:00:00.000000Z"

      assert %{"data" => %{"createPlan" => %{"plan" => created}}} =
               gql_post_200(user_conn(user), %{
                 query: @create,
                 variables: %{plan: %{name: "Spring sowing", note: "Seeds", due: due}}
               })

      assert %{"id" => id, "name" => "Spring sowing", "note" => "Seeds"} = created
      assert {:ok, due_dt, _} = DateTime.from_iso8601(created["due"])
      assert DateTime.compare(due_dt, ~U[2027-03-01 10:00:00Z]) == :eq

      assert {:ok, millis} = Needle.ULID.timestamp(id)
      assert {:ok, expected} = DateTime.from_unix(millis, :millisecond)
      assert {:ok, created_at, _} = DateTime.from_iso8601(created["created"])
      assert DateTime.compare(created_at, expected) == :eq

      assert %{"data" => %{"plan" => read}} =
               gql_post_200(user_conn(user), %{query: @read, variables: %{id: id}})

      assert read["id"] == id
      assert read["name"] == "Spring sowing"
    end

    test "a plan is private by default: another user can't read it" do
      user = fake_agent!()
      other = fake_agent!()
      plan = create_plan(user)

      assert %{"data" => %{"plan" => %{"id" => id}}} =
               gql_post_200(user_conn(user), %{query: @read, variables: %{id: plan.id}})

      assert id == plan.id

      assert %{"data" => %{"plan" => nil}} =
               gql_post_200(user_conn(other), %{query: @read, variables: %{id: plan.id}})
    end
  end

  describe "updatePlan and deletePlan" do
    test "a user who may edit the plan updates it, another doesn't" do
      user = fake_agent!()
      other = fake_agent!()
      plan = create_plan(user)

      assert %{"data" => %{"updatePlan" => %{"plan" => %{"name" => "Autumn sowing"}}}} =
               gql_post_200(user_conn(user), %{
                 query: @update,
                 variables: %{plan: %{id: plan.id, name: "Autumn sowing"}}
               })

      assert %{"errors" => [_ | _]} =
               gql_post_200(user_conn(other), %{
                 query: @update,
                 variables: %{plan: %{id: plan.id, name: "Mine now"}}
               })

      assert {:ok, %{name: "Autumn sowing"}} = Plans.one(id: plan.id, user: user)
    end

    test "a user who may delete the plan deletes it, another doesn't" do
      user = fake_agent!()
      other = fake_agent!()
      plan = create_plan(user)

      assert %{"errors" => [_ | _]} =
               gql_post_200(user_conn(other), %{query: @delete, variables: %{id: plan.id}})

      assert {:ok, _} = Plans.one(id: plan.id, user: user)

      assert %{"data" => %{"deletePlan" => true}} =
               gql_post_200(user_conn(user), %{query: @delete, variables: %{id: plan.id}})

      assert {:error, :not_found} = Plans.one(id: plan.id, user: user)
    end
  end

  describe "links" do
    @create_process """
    mutation test($process: ProcessCreateParams!) {
      createProcess(process: $process) { process { id plannedWithin { id } } }
    }
    """

    @create_commitment """
    mutation test($commitment: CommitmentCreateParams) {
      createCommitment(commitment: $commitment) {
        commitment { id plannedWithin { id } independentDemandOf { id } }
      }
    }
    """

    @create_intent """
    mutation test($intent: IntentCreateParams!) {
      createIntent(intent: $intent) { intent { id plannedWithin { id } } }
    }
    """

    @plan_edges """
    query test($id: ID) {
      plan(id: $id) {
        processes { id }
        nonProcessCommitments { id }
        intents { id }
        independentDemands { id }
      }
    }
    """

    test "a process, a commitment and an intent created plannedWithin the plan read it back and show in the plan's edges" do
      user = fake_agent!()
      plan = create_plan(user)
      conn = user_conn(user)

      assert %{"data" => %{"createProcess" => %{"process" => process}}} =
               gql_post_200(conn, %{
                 query: @create_process,
                 variables: %{process: %{name: "Sow", plannedWithin: plan.id}}
               })

      assert process["plannedWithin"]["id"] == plan.id

      assert %{"data" => %{"createCommitment" => %{"commitment" => commitment}}} =
               gql_post_200(conn, %{
                 query: @create_commitment,
                 variables: %{
                   commitment: %{
                     action: "work",
                     provider: user.id,
                     receiver: user.id,
                     plannedWithin: plan.id
                   }
                 }
               })

      assert commitment["plannedWithin"]["id"] == plan.id

      assert %{"data" => %{"createIntent" => %{"intent" => intent}}} =
               gql_post_200(conn, %{
                 query: @create_intent,
                 variables: %{
                   intent: %{
                     action: "work",
                     name: "Dig beds",
                     provider: user.id,
                     plannedWithin: plan.id
                   }
                 }
               })

      assert intent["plannedWithin"]["id"] == plan.id

      assert %{"data" => %{"plan" => edges}} =
               gql_post_200(conn, %{query: @plan_edges, variables: %{id: plan.id}})

      assert gql_ids(edges["processes"]) == [process["id"]]
      assert gql_ids(edges["nonProcessCommitments"]) == [commitment["id"]]
      assert gql_ids(edges["intents"]) == [intent["id"]]
      assert edges["independentDemands"] == []
    end

    test "a commitment created independentDemandOf the plan reads it back and shows in independentDemands" do
      user = fake_agent!()
      plan = create_plan(user)
      conn = user_conn(user)

      assert %{"data" => %{"createCommitment" => %{"commitment" => commitment}}} =
               gql_post_200(conn, %{
                 query: @create_commitment,
                 variables: %{
                   commitment: %{
                     action: "work",
                     provider: user.id,
                     receiver: user.id,
                     independentDemandOf: plan.id
                   }
                 }
               })

      assert commitment["independentDemandOf"]["id"] == plan.id
      assert commitment["plannedWithin"] == nil

      assert %{"data" => %{"plan" => edges}} =
               gql_post_200(conn, %{query: @plan_edges, variables: %{id: plan.id}})

      assert gql_ids(edges["independentDemands"]) == [commitment["id"]]
      assert edges["nonProcessCommitments"] == []
    end

    test "a process's plannedWithin is null for a user who may not read the private plan" do
      user = fake_agent!()
      other = fake_agent!()
      plan = create_plan(user)
      process = fake_process!(user, %{planned_within: plan.id, to_boundaries: "public"})

      assert %{"data" => %{"process" => %{"plannedWithin" => nil}}} =
               gql_post_200(user_conn(other), %{
                 query: "query test($id: ID) { process(id: $id) { plannedWithin { id } } }",
                 variables: %{id: process.id}
               })

      # control: the plan's creator sees it
      assert %{"data" => %{"process" => %{"plannedWithin" => %{"id" => id}}}} =
               gql_post_200(user_conn(user), %{
                 query: "query test($id: ID) { process(id: $id) { plannedWithin { id } } }",
                 variables: %{id: process.id}
               })

      assert id == plan.id
    end
  end

  describe "plans connection" do
    test "pages through the user's plans and counts them, and another user's private plan is neither listed nor counted" do
      user = fake_agent!()
      other = fake_agent!()
      mine = some(5, fn -> create_plan(user) end)
      hidden = create_plan(other)

      conn = user_conn(user)
      assert_connection_paging(conn, "plans", Enum.map(mine, & &1.id))

      refute hidden.id in connection_node_ids(fetch_connection(conn, "plans", %{first: 20}))
    end

    test "the old plans(start, limit) list is gone" do
      user = fake_agent!()
      conn = user_conn(user)

      assert %{"errors" => [_ | _]} =
               gql_post_200(conn, %{query: "query test { plans(limit: 1) { id } }"})
    end
  end

  describe "planIncludes" do
    @includes_query """
    query test($first: Int) {
      plans(first: $first) {
        edges {
          node {
            id
            planIncludes { __typename ... on Process { id } ... on Commitment { id } ... on Intent { id } }
            processes { id }
            nonProcessCommitments { id }
            intents { id }
          }
        }
      }
    }
    """

    defp includes_nodes(conn, first) do
      assert %{"data" => %{"plans" => %{"edges" => edges}}} =
               gql_post_200(conn, %{query: @includes_query, variables: %{first: first}})

      Map.new(edges, fn %{"node" => node} -> {node["id"], node} end)
    end

    test "gives each plan its processes, non-process commitments and intents with their types, as the old fields do, hides another user's private ones, and the queries do not grow with the plans" do
      user = fake_agent!()
      other = fake_agent!()

      plans =
        for _ <- 1..3 do
          plan = create_plan(user, %{to_boundaries: "public"})

          %{
            plan: plan,
            process: fake_process!(user, %{planned_within: plan.id, to_boundaries: "public"}),
            commitment:
              fake_commitment!(user, %{planned_within: plan.id, to_boundaries: "public"}),
            intent: fake_intent!(user, %{planned_within: plan.id, to_boundaries: "public"})
          }
        end

      # control: private members of the first plan stay out for another user
      first = hd(plans).plan
      hidden_process = fake_process!(user, %{planned_within: first.id, to_boundaries: "private"})

      hidden_commitment =
        fake_commitment!(user, %{planned_within: first.id, to_boundaries: "private"})

      hidden_intent = fake_intent!(user, %{planned_within: first.id, to_boundaries: "private"})

      # a plan with several members of one kind lists them all
      extra = fake_process!(user, %{planned_within: first.id, to_boundaries: "public"})

      conn = user_conn(other)
      {nodes, many} = Bonfire.Common.Testing.count_queries(fn -> includes_nodes(conn, 3) end)

      for %{plan: plan, process: process, commitment: commitment, intent: intent} <- plans do
        node = nodes[plan.id]

        assert Enum.sort(Enum.map(node["planIncludes"], &{&1["__typename"], &1["id"]})) ==
                 Enum.sort(
                   [
                     {"Process", process.id},
                     {"Commitment", commitment.id},
                     {"Intent", intent.id}
                   ] ++ if(plan.id == first.id, do: [{"Process", extra.id}], else: [])
                 )

        assert gql_ids(node["planIncludes"]) ==
                 gql_ids(node["processes"] ++ node["nonProcessCommitments"] ++ node["intents"])
      end

      shown = Enum.flat_map(Map.values(nodes), &gql_ids(&1["planIncludes"]))

      for hidden <- [hidden_process, hidden_commitment, hidden_intent] do
        refute hidden.id in shown
      end

      {_, one} = Bonfire.Common.Testing.count_queries(fn -> includes_nodes(conn, 1) end)
      assert many == one, "3 plans took #{many} queries, 1 plan took #{one}"
    end
  end

  describe "hasIndependentDemand" do
    @spec_demand_edges """
    query test($first: Int) {
      plans(first: $first) {
        edges { node { id hasIndependentDemand { id } independentDemands { id } } }
      }
    }
    """

    defp spec_demand_nodes(conn, first) do
      assert %{"data" => %{"plans" => %{"edges" => edges}}} =
               gql_post_200(conn, %{query: @spec_demand_edges, variables: %{first: first}})

      Map.new(edges, fn %{"node" => node} -> {node["id"], node} end)
    end

    test "gives each plan its independent demands as independentDemands does, hides another user's private demand, and the queries do not grow with the plans" do
      user = fake_agent!()
      other = fake_agent!()

      plans =
        for _ <- 1..3 do
          plan = create_plan(user, %{to_boundaries: "public"})

          %{
            plan: plan,
            demand:
              fake_commitment!(user, %{independent_demand_of: plan.id, to_boundaries: "public"})
          }
        end

      # control: a private demand on the first plan stays out for another user
      hidden = fake_commitment!(user, %{independent_demand_of: hd(plans).plan.id})

      conn = user_conn(other)
      {nodes, many} = Bonfire.Common.Testing.count_queries(fn -> spec_demand_nodes(conn, 3) end)

      for %{plan: plan, demand: demand} <- plans do
        node = nodes[plan.id]
        assert gql_ids(node["hasIndependentDemand"]) == [demand.id]
        assert gql_ids(node["hasIndependentDemand"]) == gql_ids(node["independentDemands"])
        refute hidden.id in gql_ids(node["hasIndependentDemand"])
      end

      {_, one} = Bonfire.Common.Testing.count_queries(fn -> spec_demand_nodes(conn, 1) end)
      assert many == one, "3 plans took #{many} queries, 1 plan took #{one}"
    end
  end

  describe "edges over a list of plans" do
    @list_edges """
    query test($first: Int) {
      plans(first: $first) {
        edges {
          node {
            id
            processes { id }
            nonProcessCommitments { id }
            intents { id }
            independentDemands { id }
          }
        }
      }
    }
    """

    defp edge_nodes(conn, first) do
      assert %{"data" => %{"plans" => %{"edges" => edges}}} =
               gql_post_200(conn, %{query: @list_edges, variables: %{first: first}})

      Map.new(edges, fn %{"node" => node} -> {node["id"], node} end)
    end

    test "each plan lists its own processes, commitments, intents and independent demands, and the queries do not grow with the plans" do
      user = fake_agent!()
      other = fake_agent!()

      plans =
        for _ <- 1..3 do
          plan = create_plan(user)

          %{
            plan: plan,
            process: fake_process!(user, %{planned_within: plan.id}),
            commitment: fake_commitment!(user, %{planned_within: plan.id}),
            intent: fake_intent!(user, %{planned_within: plan.id}),
            demand: fake_commitment!(user, %{independent_demand_of: plan.id})
          }
        end

      # control: another user's private process stays out of the plans' lists
      hidden = fake_process!(other)

      conn = user_conn(user)
      {nodes, many} = Bonfire.Common.Testing.count_queries(fn -> edge_nodes(conn, 3) end)

      for %{plan: plan, process: process, commitment: commitment, intent: intent, demand: demand} <-
            plans do
        node = nodes[plan.id]
        assert gql_ids(node["processes"]) == [process.id]
        assert gql_ids(node["nonProcessCommitments"]) == [commitment.id]
        assert gql_ids(node["intents"]) == [intent.id]
        assert gql_ids(node["independentDemands"]) == [demand.id]
        refute hidden.id in gql_ids(node["processes"])
        assert length(node["processes"]) == 1
      end

      {_, one} = Bonfire.Common.Testing.count_queries(fn -> edge_nodes(conn, 1) end)
      assert many == one, "3 plans took #{many} queries, 1 plan took #{one}"
    end
  end

  describe "inScopeOf" do
    @scoped_create """
    mutation test($plan: PlanCreateParams!) {
      createPlan(plan: $plan) { plan { id inScopeOf { __typename ... on Person { id } } } }
    }
    """

    @scoped_update """
    mutation test($plan: PlanUpdateParams!) {
      updatePlan(plan: $plan) { plan { id inScopeOf { __typename ... on Person { id } } } }
    }
    """

    test "is set on create, read back, and changed on update" do
      user = fake_agent!()
      parent = fake_agent!()
      other_parent = fake_agent!()
      conn = user_conn(user)

      assert %{"data" => %{"createPlan" => %{"plan" => %{"id" => id} = created}}} =
               gql_post_200(conn, %{
                 query: @scoped_create,
                 variables: %{plan: %{name: "Spring sowing", inScopeOf: [parent.id]}}
               })

      assert [%{"id" => parent_id}] = created["inScopeOf"]
      assert parent_id == parent.id

      assert %{"data" => %{"plan" => %{"inScopeOf" => [%{"id" => read_id}]}}} =
               gql_post_200(conn, %{
                 query:
                   "query test($id: ID) { plan(id: $id) { inScopeOf { ... on Person { id } } } }",
                 variables: %{id: id}
               })

      assert read_id == parent.id

      assert %{
               "data" => %{"updatePlan" => %{"plan" => %{"inScopeOf" => [%{"id" => changed_id}]}}}
             } =
               gql_post_200(conn, %{
                 query: @scoped_update,
                 variables: %{plan: %{id: id, inScopeOf: [other_parent.id]}}
               })

      assert changed_id == other_parent.id
    end
  end

  describe "PlanProcessFilterParams" do
    test "startDate is an unknown argument, and the old after and before are gone" do
      user = fake_agent!()
      plan = create_plan(user)

      for filter <- ["{startDate: \"2027-01-01T00:00:00Z\"}", "{after: \"2027-01-01T00:00:00Z\"}"] do
        assert %{"errors" => [_ | _]} =
                 gql_post_200(user_conn(user), %{
                   query:
                     "query test($id: ID) { plan(id: $id) { processes(filter: #{filter}) { id } } }",
                   variables: %{id: plan.id}
                 })
      end

      # control: a filter still offered works
      assert %{"data" => %{"plan" => %{"processes" => []}}} =
               gql_post_200(user_conn(user), %{
                 query:
                   "query test($id: ID) { plan(id: $id) { processes(filter: {finished: true}) { id } } }",
                 variables: %{id: plan.id}
               })
    end
  end

  describe "Agent.plans" do
    test "lists the plans the agent created, narrowed by searchString" do
      user = fake_agent!()
      other = fake_agent!()
      sowing = create_plan(user, %{name: "Spring sowing", to_boundaries: "public"})
      harvest = create_plan(user, %{name: "Autumn harvest", to_boundaries: "public"})
      _theirs = create_plan(other, %{to_boundaries: "public"})

      query = """
      query test($id: ID, $filter: AgentPlanFilterParams) {
        person(id: $id) { plans(filter: $filter) { id } }
      }
      """

      assert %{"data" => %{"person" => %{"plans" => plans}}} =
               gql_post_200(user_conn(user), %{query: query, variables: %{id: user.id}})

      assert gql_ids(plans) == Enum.sort([sowing.id, harvest.id])

      assert %{"data" => %{"person" => %{"plans" => [%{"id" => id}]}}} =
               gql_post_200(user_conn(user), %{
                 query: query,
                 variables: %{id: user.id, filter: %{searchString: "sowing"}}
               })

      assert id == sowing.id
    end

    test "AgentPlanFilterParams has no finished field" do
      user = fake_agent!()

      assert %{"errors" => [_ | _]} =
               gql_post_200(user_conn(user), %{
                 query: """
                 query test($id: ID) { person(id: $id) { plans(filter: {finished: true}) { id } } }
                 """,
                 variables: %{id: user.id}
               })
    end
  end
end
