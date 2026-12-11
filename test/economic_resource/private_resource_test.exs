defmodule ValueFlows.EconomicResource.PrivateResourceTest do
  @moduledoc """
  A resource created with no boundary choice is private: only its creator reads it, by `EconomicResources.one`, `EconomicResources.many` and the GraphQL `economicResource` and `economicResources` queries. Another local user, a remote user and a guest get nothing. A resource of a type set to public is read by every signed-in user. A guest has no access to the resource queries over GraphQL at all.
  """
  use Bonfire.ValueFlows.DataCase, async: false
  @moduletag :backend
  @moduletag :federation

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  alias ValueFlows.EconomicResource.EconomicResources

  @schema Bonfire.API.GraphQL.Schema
  @public_default [:bonfire_valueflows, ValueFlows.EconomicResource, :default_boundary_preset]

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  setup do
    # `fake_remote_user` fetches the mocked actor over (mocked) HTTP
    Tesla.Mock.mock_global(fn env -> ActivityPub.Test.HttpRequestMock.request(env) end)

    {:ok, remote} = Bonfire.Federate.ActivityPub.Simulate.fake_remote_user()
    {:ok, remote: repo().preload(remote, character: [:peered])}
  end

  defp private_resource(creator), do: fake_economic_resource!(creator)

  defp public_resource(creator) do
    Process.put(@public_default, "public")
    resource = fake_economic_resource!(creator)
    Process.delete(@public_default)
    resource
  end

  defp run(query, variables, user),
    do: Absinthe.run(query, @schema, variables: variables, context: context(user))

  defp context(nil), do: %{}
  defp context(user), do: %{current_user: user}

  @resource_query "query($id: ID!) { economicResource(id: $id) { id } }"
  @resources_query "{ economicResources { edges { node { id } } } }"

  defp gql_resource_ids(id, user) do
    {:ok, res} = run(@resource_query, %{"id" => id}, user)
    List.wrap(get_in(res, [:data, "economicResource", "id"]))
  end

  defp gql_listed_ids(user) do
    {:ok, res} = run(@resources_query, %{}, user)

    (get_in(res, [:data, "economicResources", "edges"]) || [])
    |> Enum.map(& &1["node"]["id"])
  end

  defp many_ids(user) do
    {:ok, resources} = EconomicResources.many([:default, user: user])
    Enum.map(resources, & &1.id)
  end

  describe "a public resource (control)" do
    test "is read by its creator, another local user and a remote user", %{remote: remote} do
      creator = fake_agent!()
      other = fake_agent!()
      resource = public_resource(creator)

      for reader <- [creator, other, remote] do
        assert {:ok, _} = EconomicResources.one([:default, id: resource.id, user: reader])
        assert resource.id in many_ids(reader)
        assert resource.id in gql_resource_ids(resource.id, reader)
        assert resource.id in gql_listed_ids(reader)
      end

      assert {:ok, _} = EconomicResources.one([:default, id: resource.id, user: nil])
      assert resource.id in many_ids(nil)
    end
  end

  describe "a private resource" do
    test "is read by its creator (control)" do
      creator = fake_agent!()
      resource = private_resource(creator)

      assert {:ok, _} = EconomicResources.one([:default, id: resource.id, user: creator])
      assert resource.id in many_ids(creator)
      assert resource.id in gql_resource_ids(resource.id, creator)
      assert resource.id in gql_listed_ids(creator)
    end

    test "is not read by another local user" do
      creator = fake_agent!()
      other = fake_agent!()
      resource = private_resource(creator)

      assert {:error, :not_found} =
               EconomicResources.one([:default, id: resource.id, user: other])

      refute resource.id in many_ids(other)
      refute resource.id in gql_resource_ids(resource.id, other)
      refute resource.id in gql_listed_ids(other)
    end

    test "is not read by a remote user", %{remote: remote} do
      creator = fake_agent!()
      resource = private_resource(creator)

      assert {:error, :not_found} =
               EconomicResources.one([:default, id: resource.id, user: remote])

      refute resource.id in many_ids(remote)
      refute resource.id in gql_resource_ids(resource.id, remote)
      refute resource.id in gql_listed_ids(remote)
    end

    test "is not read by a guest" do
      creator = fake_agent!()
      resource = private_resource(creator)

      assert {:error, :not_found} = EconomicResources.one([:default, id: resource.id, user: nil])
      refute resource.id in many_ids(nil)
      refute resource.id in gql_resource_ids(resource.id, nil)
      refute resource.id in gql_listed_ids(nil)
    end
  end
end
