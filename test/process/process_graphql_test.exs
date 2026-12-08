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
