defmodule ValueFlows.Proposal.GraphQLTest do
  use Bonfire.ValueFlows.DataCase, async: true

  import Bonfire.Common.Simulation

  import Bonfire.Geolocate.Simulate

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  @debug false
  @schema Bonfire.API.GraphQL.Schema

  describe "proposal" do
    test "fetches a proposal by ID (via GraphQL HTTP)" do
      user = fake_agent!()
      proposal = fake_proposal!(user)

      q = proposal_query()
      # IO.inspect(q)

      conn = user_conn(user)

      assert proposal_queried =
               grumble_post_key(
                 q,
                 conn,
                 :proposal,
                 %{id: proposal.id},
                 "test",
                 false
               )

      assert_proposal_full(proposal_queried)
    end

    @tag :skip
    test "fetches a full nested proposal by ID (via Absinthe.run)" do
      user = fake_agent!()
      parent = fake_agent!()
      location = fake_geolocation!(user)

      proposal =
        fake_proposal!(user, %{
          in_scope_of: [parent.id],
          eligible_location_id: location.id
        })

      intent = fake_intent!(user)

      some(5, fn ->
        fake_proposed_intent!(proposal, intent)
      end)

      some(5, fn ->
        fake_proposed_to!(fake_agent!(), proposal)
      end)

      assert proposal_queried =
               Bonfire.API.GraphQL.QueryHelper.run_query_id(
                 proposal.id,
                 @schema,
                 :proposal,
                 4,
                 nil,
                 @debug
               )

      assert_proposal_full(proposal_queried)
    end
  end

  describe "proposal.publishes" do
    test "fetches all proposed intents for a proposal" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      intent = fake_intent!(user)

      some(5, fn ->
        fake_proposed_intent!(proposal, intent)
      end)

      q = proposal_query(fields: [publishes: [:id]])
      conn = user_conn(user)
      assert proposal = grumble_post_key(q, conn, :proposal, %{id: proposal.id})
      assert Enum.count(proposal["publishes"]) == 5
    end
  end

  describe "proposal.publishes.publishedIn" do
    test "lists the proposals for a proposed intent" do
      user = fake_agent!()
      proposal = fake_proposal!(user)
      intent = fake_intent!(user)

      some(5, fn -> fake_proposed_intent!(proposal, intent) end)

      q =
        proposal_query(
          fields: [
            publishes: [:id, published_in: proposal_fields()]
          ]
        )

      conn = user_conn(user)
      assert fetched = grumble_post_key(q, conn, :proposal, %{id: proposal.id})
      assert_proposal(proposal, fetched)
    end
  end

  describe "proposal.publishedTo" do
    test "fetches all proposed to items for a proposal" do
      user = fake_agent!()
      proposal = fake_proposal!(user)

      some(5, fn ->
        fake_proposed_to!(fake_agent!(), proposal)
      end)

      q = proposal_query(fields: [published_to: [:id]])
      conn = user_conn(user)
      assert proposal = grumble_post_key(q, conn, :proposal, %{id: proposal.id})
      assert Enum.count(proposal["publishedTo"]) == 5
    end
  end

  describe "proposal.eligibleLocation" do
    test "fetches an associated eligible location" do
      user = fake_agent!()
      location = fake_geolocation!(user)
      proposal = fake_proposal!(user, %{eligible_location_id: location.id})

      q = proposal_query(fields: [eligible_location: [:id]])
      conn = user_conn(user)
      assert proposal = grumble_post_key(q, conn, :proposal, %{id: proposal.id})
      assert proposal["eligibleLocation"]["id"] == location.id
    end
  end

  describe "proposal.inScopeOf" do
    test "returns the scope of the proposal" do
      user = fake_agent!()
      parent = fake_agent!()
      proposal = fake_proposal!(user, %{in_scope_of: [parent.id]})

      q = proposal_query(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)
      assert proposal = grumble_post_key(q, conn, :proposal, %{id: proposal.id})
      assert hd(proposal["inScopeOf"])["__typename"] == "Person"
    end
  end

  describe "proposals connection" do
    # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
    defp fake_peered_agent!,
      do: repo().preload(fake_agent!(), character: [:peered])

    defp fake_public_proposal!(user), do: fake_proposal!(user, %{to_boundaries: "public"})

    defp connection(conn, vars) do
      assert %{"data" => %{"proposals" => connection}} =
               gql_post_200(conn, %{query: proposals_connection_query(), variables: vars})

      connection
    end

    defp node_ids(%{"edges" => edges}), do: Enum.map(edges, & &1["node"]["id"])

    test "first: 2 gives 2 edges, hasNextPage and a string endCursor" do
      user = fake_peered_agent!()
      _proposals = some(5, fn -> fake_public_proposal!(user) end)

      assert %{"edges" => [%{"cursor" => cursor1}, _], "pageInfo" => page_info} =
               connection(user_conn(user), %{first: 2})

      assert is_binary(cursor1)

      assert %{"hasNextPage" => true, "hasPreviousPage" => false, "endCursor" => end_cursor} =
               page_info

      assert is_binary(end_cursor)
    end

    test "after: endCursor gives the following items, without the cursor's item" do
      user = fake_peered_agent!()
      _proposals = some(5, fn -> fake_public_proposal!(user) end)
      conn = user_conn(user)

      all_ids = node_ids(connection(conn, %{first: 10}))
      assert length(all_ids) == 5, "control: all 5 are listed without a cursor"

      page1 = connection(conn, %{first: 2})
      assert node_ids(page1) == Enum.take(all_ids, 2)

      page2 = connection(conn, %{first: 2, after: page1["pageInfo"]["endCursor"]})
      assert node_ids(page2) == Enum.slice(all_ids, 2, 2)
      refute List.last(node_ids(page1)) in node_ids(page2)
      assert page2["pageInfo"]["hasPreviousPage"] == true
      assert page2["pageInfo"]["hasNextPage"] == true

      page3 = connection(conn, %{first: 2, after: page2["pageInfo"]["endCursor"]})
      assert node_ids(page3) == Enum.drop(all_ids, 4)
      assert page3["pageInfo"]["hasNextPage"] == false
    end

    test "last: 2 with before: pages back" do
      user = fake_peered_agent!()
      _proposals = some(5, fn -> fake_public_proposal!(user) end)
      conn = user_conn(user)

      all_ids = node_ids(connection(conn, %{first: 10}))

      last_page =
        connection(conn, %{
          first: 2,
          after: connection(conn, %{first: 4})["pageInfo"]["endCursor"]
        })

      assert node_ids(last_page) == Enum.drop(all_ids, 4), "control: the last item"

      back = connection(conn, %{last: 2, before: hd(last_page["edges"])["cursor"]})
      assert node_ids(back) == Enum.slice(all_ids, 2, 2)
      assert back["pageInfo"]["hasPreviousPage"] == true
      assert is_binary(back["pageInfo"]["startCursor"])
    end

    test "totalCount counts only the proposals the user may see" do
      user = fake_peered_agent!()
      other = fake_peered_agent!()
      _visible = some(3, fn -> fake_public_proposal!(user) end)
      mine_private = fake_proposal!(user, %{to_boundaries: "private"})
      hidden = fake_proposal!(other, %{to_boundaries: "private"})

      listed = connection(user_conn(user), %{first: 10})

      assert listed["pageInfo"]["totalCount"] == 4,
             "5 exist, the other user's private one is not counted"

      assert mine_private.id in node_ids(listed)
      refute hidden.id in node_ids(listed)

      assert connection(user_conn(other), %{first: 1})["pageInfo"]["totalCount"] == 4,
             "control: the other user sees the 3 public ones and its own, not the first user's private one"
    end

    test "the old proposalsPages field is gone" do
      user = fake_peered_agent!()

      assert %{"errors" => [_ | _]} =
               gql_post_200(user_conn(user), %{query: proposals_pages_old_query()})
    end
  end

  describe "createProposal" do
    test "creates a new proposal" do
      user = fake_agent!()
      q = create_proposal_mutation()
      conn = user_conn(user)
      vars = %{proposal: proposal_input()}

      assert proposal = grumble_post_key(q, conn, :create_proposal, vars)["proposal"]

      assert_proposal_full(proposal)
    end

    test "creates a new proposal with a scope" do
      user = fake_agent!()
      parent = fake_agent!()

      q = create_proposal_mutation(fields: [in_scope_of: [:__typename]])
      conn = user_conn(user)
      vars = %{proposal: proposal_input(%{"inScopeOf" => [parent.id]})}

      assert proposal = grumble_post_key(q, conn, :create_proposal, vars)["proposal"]

      assert_proposal_full(proposal)
      assert hd(proposal["inScopeOf"])["__typename"] == "Person"
    end

    test "creates a new proposal with an eligible location" do
      user = fake_agent!()
      location = fake_geolocation!(user)

      q = create_proposal_mutation(fields: [eligible_location: [:id]])
      conn = user_conn(user)
      vars = %{proposal: proposal_input(%{"eligibleLocation" => location.id})}

      assert proposal = grumble_post_key(q, conn, :create_proposal, vars)["proposal"]

      assert proposal["eligibleLocation"]["id"] == location.id
    end
  end

  describe "updateProposal" do
    test "updates an existing proposal" do
      user = fake_agent!()
      proposal = fake_proposal!(user)

      q = update_proposal_mutation()
      conn = user_conn(user)
      vars = %{proposal: update_proposal_input(%{"id" => proposal.id})}

      assert proposal = grumble_post_key(q, conn, :update_proposal, vars)["proposal"]

      assert_proposal_full(proposal)
    end

    test "updates an existing proposal with a new scope" do
      user = fake_agent!()
      scope = fake_agent!()
      proposal = fake_proposal!(user, %{in_scope_of: [scope.id]})

      new_scope = fake_agent!()
      q = update_proposal_mutation()
      conn = user_conn(user)

      vars = %{
        proposal:
          update_proposal_input(%{
            "id" => proposal.id,
            "inScopeOf" => [new_scope.id]
          })
      }

      assert proposal = grumble_post_key(q, conn, :update_proposal, vars)["proposal"]

      assert_proposal_full(proposal)
    end
  end

  describe "deleteProposal" do
    test "deletes an existing proposal" do
      user = fake_agent!()
      proposal = fake_proposal!(user)

      q = delete_proposal_mutation()
      conn = user_conn(user)
      assert grumble_post_key(q, conn, :delete_proposal, %{"id" => proposal.id})
    end
  end
end
