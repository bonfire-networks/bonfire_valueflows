defmodule ValueFlows.Process.PrivateProcessTest do
  @moduledoc """
  A process created with no `to_boundaries` is private: only its creator reads it, by `Processes.one`, `Processes.many` and the GraphQL `process` and `processes` queries. Another local user, a remote user and a guest get nothing. A public process is read by everyone.
  """
  use Bonfire.ValueFlows.DataCase, async: false
  @moduletag :backend
  @moduletag :federation

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  alias ValueFlows.Process.Processes

  @schema Bonfire.API.GraphQL.Schema

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  setup do
    # `fake_remote_user` fetches the mocked actor over (mocked) HTTP
    Tesla.Mock.mock_global(fn env -> ActivityPub.Test.HttpRequestMock.request(env) end)

    {:ok, remote} = Bonfire.Federate.ActivityPub.Simulate.fake_remote_user()
    {:ok, remote: repo().preload(remote, character: [:peered])}
  end

  defp private_process(creator), do: fake_process!(creator, %{to_boundaries: nil})
  defp public_process(creator), do: fake_process!(creator, %{to_boundaries: "public"})

  defp run(query, variables, user),
    do: Absinthe.run(query, @schema, variables: variables, context: context(user))

  defp context(nil), do: %{}
  defp context(user), do: %{current_user: user}

  @process_query "query($id: ID!) { process(id: $id) { id } }"
  @processes_query "{ processes { edges { node { id } } } }"

  defp gql_process_ids(id, user) do
    {:ok, res} = run(@process_query, %{"id" => id}, user)
    List.wrap(get_in(res, [:data, "process", "id"]))
  end

  defp gql_listed_ids(user) do
    {:ok, %{data: data}} = run(@processes_query, %{}, user)
    Enum.map(data["processes"]["edges"], & &1["node"]["id"])
  end

  defp many_ids(user) do
    {:ok, processes} = Processes.many([:default, user: user])
    Enum.map(processes, & &1.id)
  end

  describe "a public process (control)" do
    test "is read by its creator, another local user, a remote user and a guest", %{
      remote: remote
    } do
      creator = fake_agent!()
      other = fake_agent!()
      process = public_process(creator)

      for reader <- [creator, other, remote] do
        assert {:ok, _} = Processes.one([:default, id: process.id, user: reader])
        assert process.id in many_ids(reader)
        assert process.id in gql_process_ids(process.id, reader)
        assert process.id in gql_listed_ids(reader)
      end

      assert process.id in gql_process_ids(process.id, nil)
      assert process.id in gql_listed_ids(nil)
    end
  end

  describe "a private process" do
    test "is read by its creator (control)" do
      creator = fake_agent!()
      process = private_process(creator)

      assert {:ok, _} = Processes.one([:default, id: process.id, user: creator])
      assert process.id in many_ids(creator)
      assert process.id in gql_process_ids(process.id, creator)
      assert process.id in gql_listed_ids(creator)
    end

    test "is not read by another local user" do
      creator = fake_agent!()
      other = fake_agent!()
      process = private_process(creator)

      assert {:error, :not_found} = Processes.one([:default, id: process.id, user: other])
      refute process.id in many_ids(other)
      refute process.id in gql_process_ids(process.id, other)
      refute process.id in gql_listed_ids(other)
    end

    test "is not read by a remote user", %{remote: remote} do
      creator = fake_agent!()
      process = private_process(creator)

      assert {:error, :not_found} = Processes.one([:default, id: process.id, user: remote])
      refute process.id in many_ids(remote)
      refute process.id in gql_process_ids(process.id, remote)
      refute process.id in gql_listed_ids(remote)
    end

    test "is not read by a guest" do
      creator = fake_agent!()
      process = private_process(creator)

      assert {:error, :not_found} = Processes.one([:default, id: process.id, user: nil])
      refute process.id in many_ids(nil)
      refute process.id in gql_process_ids(process.id, nil)
      refute process.id in gql_listed_ids(nil)
    end
  end
end
