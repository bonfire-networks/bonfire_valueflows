defmodule ValueFlows.ProposalListTest do
  # a proposal list has a name and a note, lists proposals, can be proposed to agents like a proposal, and is private unless its creator chooses otherwise
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]
  import ValueFlows.Test.Faking

  alias ValueFlows.ProposalLists
  alias ValueFlows.Proposal.ProposedToAgents

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  defp create_list(user, attrs \\ %{}) do
    {:ok, list} = ProposalLists.create(user, Map.merge(%{name: "Spring offers"}, attrs))
    list
  end

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()

  describe "context" do
    test "creates a list with a name and a note, and reads it back" do
      user = fake_agent!()

      assert {:ok, list} = ProposalLists.create(user, %{name: "Spring offers", note: "Seeds"})
      assert {:ok, read} = ProposalLists.one(id: list.id, user: user)
      assert read.name == "Spring offers"
      assert read.note == "Seeds"
      assert read.creator_id == user.id
    end

    test "a list without a name is refused" do
      assert {:error, %Ecto.Changeset{}} = ProposalLists.create(fake_agent!(), %{note: "No name"})
    end

    test "update changes the name, for a user who may edit it and not for another" do
      user = fake_agent!()
      other = fake_agent!()
      list = create_list(user)

      assert {:error, :not_permitted} =
               ProposalLists.update(list, %{name: "Mine now"}, current_user: other)

      assert {:ok, updated} =
               ProposalLists.update(list, %{name: "Autumn offers"}, current_user: user)

      assert updated.name == "Autumn offers"
    end

    test "a list lists its proposals and a proposal says which lists it is in" do
      user = fake_agent!()
      list = create_list(user)
      other_list = create_list(user)
      one = fake_proposal!(user)
      two = fake_proposal!(user)
      assert {:ok, _} = ProposalLists.replace(user, other_list, [one.id])

      assert {:ok, _} = ProposalLists.replace(user, list, [one.id, two.id, two.id])
      assert ids(ProposalLists.lists(list)) == ids([one, two])
      assert ids(ProposalLists.listed_in(one)) == ids([list, other_list])
      assert ids(ProposalLists.listed_in(two)) == [list.id]

      assert {:ok, _} = ProposalLists.replace(user, list, [two.id])
      assert ids(ProposalLists.lists(list)) == [two.id]
      assert ids(ProposalLists.listed_in(one)) == [other_list.id]

      assert {:ok, _} = ProposalLists.replace(user, list, nil)
      assert ids(ProposalLists.lists(list)) == [two.id]
    end

    test "listing is refused for a user who may not edit the list, and for an unknown proposal" do
      creator = fake_agent!()
      other = fake_agent!()
      list = create_list(creator)
      proposal = fake_proposal!(creator)

      assert {:error, :not_permitted} = ProposalLists.replace(other, list, [proposal.id])
      assert {:error, :not_found} = ProposalLists.replace(creator, list, [Needle.UID.generate()])
      assert [] = ProposalLists.lists(list)

      # control
      assert {:ok, _} = ProposalLists.replace(creator, list, [proposal.id])
      assert [_] = ProposalLists.lists(list)
    end

    test "is private by default, and public when its creator says so" do
      user = fake_agent!()
      other = fake_agent!()
      private = create_list(user)
      public = create_list(user, %{to_boundaries: "public"})

      assert {:ok, _} = ProposalLists.one(id: private.id, user: user)
      assert {:error, :not_found} = ProposalLists.one(id: private.id, user: other)
      assert {:ok, _} = ProposalLists.one(id: public.id, user: other)
    end

    test "can be proposed to agents, as a proposal can" do
      user = fake_agent!()
      list = create_list(user)
      agent = fake_agent!()

      assert {:ok, _} = ProposedToAgents.link(user, list, agent)
      assert ids(ProposedToAgents.agents(list)) == [agent.id]
    end
  end

  describe "GraphQL" do
    @create """
    mutation test($proposalList: ProposalListCreateParams!) {
      createProposalList(proposalList: $proposalList) {
        proposalList { id name note lists { id } proposedTo { id } }
      }
    }
    """

    @read """
    query test($id: ID!) {
      proposalList(id: $id) { id name note created lists { id listedIn { id } } proposedTo { id } }
    }
    """

    test "createProposalList takes a name, a note, two proposals and an agent, and proposalList reads them back" do
      user = fake_agent!()
      agent = fake_agent!()
      one = fake_proposal!(user)
      two = fake_proposal!(user)
      conn = user_conn(user)

      assert %{"data" => %{"createProposalList" => %{"proposalList" => created}}} =
               gql_post_200(conn, %{
                 query: @create,
                 variables: %{
                   proposalList: %{
                     name: "Spring offers",
                     note: "Seeds",
                     lists: [one.id, two.id],
                     proposedTo: [agent.id]
                   }
                 }
               })

      assert %{"name" => "Spring offers", "note" => "Seeds"} = created
      assert Enum.sort(Enum.map(created["lists"], & &1["id"])) == ids([one, two])
      assert Enum.map(created["proposedTo"], & &1["id"]) == [agent.id]

      assert %{"data" => %{"proposalList" => read}} =
               gql_post_200(conn, %{query: @read, variables: %{id: created["id"]}})

      assert read["id"] == created["id"]
      assert {:ok, _, _} = DateTime.from_iso8601(read["created"])

      assert Enum.all?(
               read["lists"],
               &(Enum.map(&1["listedIn"], fn l -> l["id"] end) == [created["id"]])
             )
    end

    test "Proposal.listedIn shows the lists a proposal is in" do
      user = fake_agent!()
      list = create_list(user)
      proposal = fake_proposal!(user)
      assert {:ok, _} = ProposalLists.replace(user, list, [proposal.id])

      q = proposal_query(fields: [listed_in: [:id, :name]])
      assert fetched = grumble_post_key(q, user_conn(user), :proposal, %{id: proposal.id})
      assert [%{"id" => id}] = fetched["listedIn"]
      assert id == list.id
    end

    test "a list created with the private preset is not readable by another user" do
      user = fake_agent!()
      other = fake_agent!()
      list = create_list(user)

      assert %{"data" => %{"proposalList" => %{"id" => id}}} =
               gql_post_200(user_conn(user), %{query: @read, variables: %{id: list.id}})

      assert id == list.id

      assert %{"data" => %{"proposalList" => nil}} =
               gql_post_200(user_conn(other), %{query: @read, variables: %{id: list.id}})
    end

    test "updateProposalList replaces the proposals and the agents" do
      user = fake_agent!()
      list = create_list(user)
      old = fake_proposal!(user)
      new = fake_proposal!(user)
      agent = fake_agent!()
      assert {:ok, _} = ProposalLists.replace(user, list, [old.id])

      mutation = """
      mutation test($proposalList: ProposalListUpdateParams!) {
        updateProposalList(proposalList: $proposalList) {
          proposalList { id name lists { id } proposedTo { id } }
        }
      }
      """

      assert %{"data" => %{"updateProposalList" => %{"proposalList" => updated}}} =
               gql_post_200(user_conn(user), %{
                 query: mutation,
                 variables: %{
                   proposalList: %{
                     id: list.id,
                     name: "Renamed",
                     lists: [new.id],
                     proposedTo: [agent.id]
                   }
                 }
               })

      assert updated["name"] == "Renamed"
      assert Enum.map(updated["lists"], & &1["id"]) == [new.id]
      assert Enum.map(updated["proposedTo"], & &1["id"]) == [agent.id]
    end
  end
end
