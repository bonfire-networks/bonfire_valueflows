defmodule ValueFlows.Process.GraphQLTest do
  use Bonfire.ValueFlows.DataCase, async: true

  import Bonfire.Common.Simulation

  # alias Grumble.PP
  # import Grumble
  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  alias ValueFlows.Process.Processes

  @debug false
  @schema Bonfire.API.GraphQL.Schema

  describe "Process" do
    test "fetches a basic process by ID (via HTTP)" do
      user = fake_agent!()
      process = fake_process!(user)
      q = process_query()
      conn = user_conn(user)
      assert_process(grumble_post_key(q, conn, :process, %{id: process.id}))
    end

    @tag :skip
    test "fetches a full nested process by ID (via Absinthe.run)" do
      user = fake_agent!()

      process = fake_process!(user)

      assert queried =
               Bonfire.API.GraphQL.QueryHelper.run_query_id(
                 process.id,
                 @schema,
                 :process,
                 3,
                 nil,
                 @debug
               )

      assert_process(queried)
    end

    test "fails if has been deleted" do
      user = fake_agent!()
      spec = fake_process!(user)

      q = process_query()
      conn = user_conn(user)

      assert {:ok, spec} = Processes.soft_delete(spec)

      assert [%{"code" => "not_found", "path" => ["process"], "status" => 404}] =
               grumble_post_errors(q, conn, %{id: spec.id})
    end
  end

  describe "processes connection" do
    test "pages through the processes that are not deleted, and counts them" do
      user = fake_agent!()
      processes = some(5, fn -> fake_process!(user) end)
      # deleted
      some(2, fn ->
        process = fake_process!(user)
        {:ok, process} = Processes.soft_delete(process)
        process
      end)

      assert_connection_paging(user_conn(user), "processes", Enum.map(processes, & &1.id))
    end

    test "the vf-graphql filter params narrow the connection, which still pages and counts" do
      user = fake_agent!()
      conn = user_conn(user)
      open = some(5, fn -> fake_process!(user, %{name: "sowing field", finished: false}) end)
      _done = fake_process!(user, %{name: "sowing field", finished: true})
      _other = fake_process!(user, %{name: "baking bread", finished: false})

      fetch = fn vars ->
        fetch_connection(
          conn,
          "processes",
          Map.put(vars, :filter, %{searchString: "sowing", finished: false}),
          "id",
          {"filter", "ProcessFilterParams"}
        )
      end

      assert_connection_paging(conn, "processes", Enum.map(open, & &1.id), fetch: fetch)
    end

    test "a process's edges take the vf-graphql filter params" do
      user = fake_agent!()
      conn = user_conn(user)
      process = fake_process!(user)
      work = fake_intent!(user, %{input_of: process.id, action: "work", provider: user})
      _use = fake_intent!(user, %{input_of: process.id, action: "use", provider: user})

      query = """
      query test($id: ID!, $intents: ProcessIntentFilterParams) {
        process(id: $id) { intendedInputs(filter: $intents) { id } }
      }
      """

      assert %{"data" => %{"process" => %{"intendedInputs" => intents}}} =
               gql_post_200(conn, %{
                 query: query,
                 variables: %{id: process.id, intents: %{action: ["work"], providerId: [user.id]}}
               })

      assert Enum.map(intents, & &1["id"]) == [work.id]

      {:ok, commitment} =
        ValueFlows.Planning.Commitment.Commitments.create(user, %{
          action: "work",
          input_of: process.id,
          note: "weeding"
        })

      {:ok, _other} =
        ValueFlows.Planning.Commitment.Commitments.create(user, %{
          action: "work",
          input_of: process.id,
          note: "watering"
        })

      query = """
      query test($id: ID!, $commitments: ProcessCommitmentFilterParams) {
        process(id: $id) { committedInputs(filter: $commitments) { id } }
      }
      """

      assert %{"data" => %{"process" => %{"committedInputs" => committed}}} =
               gql_post_200(conn, %{
                 query: query,
                 variables: %{id: process.id, commitments: %{searchString: "weeding"}}
               })

      assert Enum.map(committed, & &1["id"]) == [commitment.id]
    end

    test "an agent's processes edge takes AgentProcessFilterParams" do
      user = fake_agent!()
      conn = user_conn(user)
      open = fake_process!(user, %{name: "planting", finished: false})
      _done = fake_process!(user, %{name: "planting again", finished: true})

      query = """
      query test($id: ID!, $filter: AgentProcessFilterParams) {
        person(id: $id) { processes(filter: $filter) { id } }
      }
      """

      assert %{"data" => %{"person" => %{"processes" => processes}}} =
               gql_post_200(conn, %{
                 query: query,
                 variables: %{id: user.id, filter: %{finished: false}}
               })

      assert Enum.map(processes, & &1["id"]) == [open.id]
    end

    test "the old processesPages field is gone" do
      assert_old_field_gone(user_conn(fake_agent!()), "processes", "processesPages")
    end
  end

  describe "createProcess" do
    test "create a new process" do
      user = fake_agent!()
      q = create_process_mutation()
      conn = user_conn(user)
      vars = %{process: process_input()}
      assert spec = grumble_post_key(q, conn, :create_process, vars)["process"]
      assert_process(spec)
    end

    test "create a new process with a scope" do
      user = fake_agent!()
      parent = fake_agent!()

      q = create_process_mutation()
      conn = user_conn(user)
      vars = %{process: process_input(%{"inScopeOf" => parent.id})}
      assert spec = grumble_post_key(q, conn, :create_process, vars)["process"]
      assert_process(spec)
    end
  end

  describe "updateProcess" do
    test "update an existing process" do
      user = fake_agent!()
      spec = fake_process!(user)

      q = update_process_mutation()
      conn = user_conn(user)
      vars = %{process: process_input(%{"id" => spec.id})}
      assert spec = grumble_post_key(q, conn, :update_process, vars)["process"]
      assert_process(spec)
    end

    test "fail if has been deleted" do
      user = fake_agent!()
      spec = fake_process!(user)

      q = update_process_mutation()
      conn = user_conn(user)
      vars = %{process: process_input(%{"id" => spec.id})}
      assert {:ok, _spec} = Processes.soft_delete(spec)

      assert [
               %{
                 "code" => "not_found",
                 "path" => ["updateProcess"],
                 "status" => 404
               }
             ] = grumble_post_errors(q, conn, vars)
    end
  end

  describe "hasInput and hasOutput" do
    @flow_query """
    query test($first: Int) {
      processes(first: $first) {
        edges {
          node {
            id
            hasInput { __typename ... on Intent { id } ... on Commitment { id } ... on EconomicEvent { id } }
            hasOutput { __typename ... on Intent { id } ... on Commitment { id } ... on EconomicEvent { id } }
            intendedInputs { id }
            committedInputs { id }
            observedInputs { id }
            intendedOutputs { id }
            committedOutputs { id }
            observedOutputs { id }
          }
        }
      }
    }
    """

    defp flow_nodes(conn, first) do
      assert %{"data" => %{"processes" => %{"edges" => edges}}} =
               gql_post_200(conn, %{query: @flow_query, variables: %{first: first}})

      Map.new(edges, fn %{"node" => node} -> {node["id"], node} end)
    end

    defp flow_ids(items), do: items |> Enum.map(& &1["id"]) |> Enum.sort()

    defp fake_flows!(user, process, direction, boundaries) do
      of = %{input: :input_of, output: :output_of}[direction]

      {:ok, commitment} =
        ValueFlows.Planning.Commitment.Commitments.create(user, %{
          :action => "work",
          :has_point_in_time => nil,
          of => process.id,
          :to_boundaries => boundaries
        })

      %{
        intent:
          fake_intent!(user, %{
            :action => "work",
            :provider => user,
            of => process.id,
            :to_boundaries => boundaries
          }),
        commitment: commitment,
        event:
          fake_economic_event!(user, %{
            :has_point_in_time => nil,
            of => process.id,
            :to_boundaries => boundaries
          })
      }
    end

    test "give each process its intents, commitments and events with their types, as the old fields do, hide another user's private ones, and the queries do not grow with the processes" do
      user = fake_agent!()
      other = repo().preload(fake_agent!(), character: [:peered])

      processes =
        for _ <- 1..3 do
          process = fake_process!(user, %{to_boundaries: "public"})

          %{
            process: process,
            inputs: fake_flows!(user, process, :input, "public"),
            outputs: fake_flows!(user, process, :output, "public")
          }
        end

      # control: private flows on the first process stay out for another user
      first = hd(processes).process
      hidden_in = fake_flows!(user, first, :input, "private")
      hidden_out = fake_flows!(user, first, :output, "private")

      # a process with several flows of one kind lists them all
      extra =
        fake_intent!(user, %{
          action: "work",
          provider: user,
          input_of: first.id,
          to_boundaries: "public"
        })

      conn = user_conn(other)
      {nodes, many} = Bonfire.Common.Testing.count_queries(fn -> flow_nodes(conn, 3) end)

      for %{process: process, inputs: inputs, outputs: outputs} <- processes do
        node = nodes[process.id]

        for {field, flows, old} <- [
              {"hasInput", inputs, ~w(intendedInputs committedInputs observedInputs)},
              {"hasOutput", outputs, ~w(intendedOutputs committedOutputs observedOutputs)}
            ] do
          assert Enum.sort(Enum.map(node[field], &{&1["__typename"], &1["id"]})) ==
                   Enum.sort(
                     [
                       {"Intent", flows.intent.id},
                       {"Commitment", flows.commitment.id},
                       {"EconomicEvent", flows.event.id}
                     ] ++
                       if(field == "hasInput" and process.id == first.id,
                         do: [{"Intent", extra.id}],
                         else: []
                       )
                   )

          assert flow_ids(node[field]) == flow_ids(Enum.flat_map(old, &node[&1]))
        end
      end

      hidden = for h <- [hidden_in, hidden_out], x <- Map.values(h), do: x.id
      shown = Enum.flat_map(Map.values(nodes), &(&1["hasInput"] ++ &1["hasOutput"]))
      assert Enum.all?(hidden, &(&1 not in Enum.map(shown, fn s -> s["id"] end)))

      {_, one} = Bonfire.Common.Testing.count_queries(fn -> flow_nodes(conn, 1) end)
      assert many == one, "3 processes took #{many} queries, 1 process took #{one}"
    end
  end

  describe "intendedInputs and intendedOutputs with the filters the board and process pages pass" do
    @page_filter_query """
    query test($first: Int, $search: String, $provider: [ID!]) {
      processes(first: $first) {
        edges {
          node {
            id
            all: intendedInputs { id }
            searched: intendedInputs(filter: {searchString: $search}) { id }
            worked: intendedInputs(filter: {action: ["work"], providerId: $provider}) { id }
            allOut: intendedOutputs { id }
            searchedOut: intendedOutputs(filter: {searchString: $search}) { id }
          }
        }
      }
    }
    """

    test "each process gets only its own intents that match, the unfiltered field still gives all of them, and the queries do not grow with the processes" do
      user = fake_agent!()
      category = Bonfire.Classify.Simulate.fake_category!(user)
      url = Bonfire.Common.URIs.canonical_url(category, preload_if_needed: true)

      rows =
        for i <- 1..3 do
          process = fake_process!(user)

          mk = fn of, name, attrs ->
            fake_intent!(
              user,
              Map.merge(%{of => process.id, action: "work", provider: user, name: name}, attrs)
            )
          end

          %{
            process: process,
            in_match: mk.(:input_of, "weeding bed #{i}", %{resource_classified_as: [url]}),
            in_other: mk.(:input_of, "watering pot #{i}", %{action: "use"}),
            out_match: mk.(:output_of, "weeding row #{i}", %{}),
            out_other: mk.(:output_of, "watering row #{i}", %{})
          }
        end

      conn = user_conn(user)

      fetch = fn first ->
        assert %{"data" => %{"processes" => %{"edges" => edges}}} =
                 gql_post_200(conn, %{
                   query: @page_filter_query,
                   variables: %{
                     first: first,
                     search: "weeding",
                     provider: [user.id]
                   }
                 })

        Map.new(edges, fn %{"node" => node} -> {node["id"], node} end)
      end

      ids = fn items -> items |> Enum.map(& &1["id"]) |> Enum.sort() end

      {nodes, many} = Bonfire.Common.Testing.count_queries(fn -> fetch.(3) end)

      for %{process: process} = row <- rows do
        node = nodes[process.id]
        assert ids.(node["all"]) == Enum.sort([row.in_match.id, row.in_other.id])
        assert ids.(node["searched"]) == [row.in_match.id]
        assert ids.(node["worked"]) == [row.in_match.id]
        assert ids.(node["allOut"]) == Enum.sort([row.out_match.id, row.out_other.id])
        assert ids.(node["searchedOut"]) == [row.out_match.id]
      end

      {_, one} = Bonfire.Common.Testing.count_queries(fn -> fetch.(1) end)
      assert many == one, "3 processes took #{many} queries, 1 process took #{one}"
    end

    test "the resourceClassifiedAs filter gives each process only its own classified intents" do
      user = fake_agent!()
      category = Bonfire.Classify.Simulate.fake_category!(user)
      url = Bonfire.Common.URIs.canonical_url(category, preload_if_needed: true)

      rows =
        for i <- 1..3 do
          process = fake_process!(user)

          %{
            process: process,
            match:
              fake_intent!(user, %{
                input_of: process.id,
                action: "work",
                provider: user,
                name: "classified #{i}",
                resource_classified_as: [url]
              }),
            other:
              fake_intent!(user, %{
                input_of: process.id,
                action: "work",
                provider: user,
                name: "plain #{i}"
              })
          }
        end

      query = """
      query test($classified: [URI!]) {
        processes(first: 3) {
          edges { node { id intendedInputs(filter: {resourceClassifiedAs: $classified}) { id } } }
        }
      }
      """

      assert %{"data" => %{"processes" => %{"edges" => edges}}} =
               gql_post_200(user_conn(user), %{query: query, variables: %{classified: [url]}})

      nodes = Map.new(edges, fn %{"node" => node} -> {node["id"], node} end)

      for %{process: process, match: match} <- rows do
        assert Enum.map(nodes[process.id]["intendedInputs"], & &1["id"]) == [match.id]
      end
    end
  end

  describe "deleteProcess" do
    test "deletes an existing process" do
      user = fake_agent!()
      spec = fake_process!(user)

      q = delete_process_mutation()
      conn = user_conn(user)
      assert grumble_post_key(q, conn, :delete_process, %{id: spec.id})
    end
  end
end
