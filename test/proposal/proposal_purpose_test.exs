defmodule ValueFlows.Proposal.PurposeTest do
  # `Proposal.purpose` is `offer` or `request`, and the `isOffer` and `isRequest` filters of the `proposals` connection narrow on it
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import Bonfire.Common.Simulation
  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]
  import ValueFlows.Test.Faking

  alias ValueFlows.Proposal.Proposals

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  defp public_proposal!(user, attrs),
    do: fake_proposal!(user, Map.put(attrs, :to_boundaries, "public"))

  describe "context" do
    test "a proposal keeps its purpose, and none is allowed" do
      user = fake_agent!()

      assert {:ok, offer} = Proposals.create(user, proposal(%{purpose: "offer"}))
      assert offer.purpose == "offer"
      assert {:ok, request} = Proposals.create(user, proposal(%{purpose: "request"}))
      assert request.purpose == "request"
      assert {:ok, none} = Proposals.create(user, proposal())
      assert is_nil(none.purpose)
    end

    test "any other purpose is refused with a changeset error, on create and on update" do
      user = fake_agent!()

      assert {:error, %Ecto.Changeset{errors: errors}} =
               Proposals.create(user, proposal(%{purpose: "other"}))

      assert Keyword.has_key?(errors, :purpose)

      proposal = fake_proposal!(user, %{purpose: "offer"})

      assert {:error, %Ecto.Changeset{errors: errors}} =
               Proposals.update(proposal, %{purpose: "other"}, current_user: user)

      assert Keyword.has_key?(errors, :purpose)

      # control
      assert {:ok, updated} =
               Proposals.update(proposal, %{purpose: "request"}, current_user: user)

      assert updated.purpose == "request"
    end
  end

  describe "GraphQL" do
    test "createProposal and updateProposal take purpose, and the proposal reads it back" do
      user = fake_agent!()
      conn = user_conn(user)

      q = create_proposal_mutation(fields: [:purpose])
      vars = %{proposal: proposal_input(%{"purpose" => "offer"})}
      assert proposal = grumble_post_key(q, conn, :create_proposal, vars)["proposal"]
      assert proposal["purpose"] == "offer"

      q = update_proposal_mutation(fields: [:purpose])
      vars = %{proposal: update_proposal_input(%{"id" => proposal["id"], "purpose" => "request"})}
      assert updated = grumble_post_key(q, conn, :update_proposal, vars)["proposal"]
      assert updated["purpose"] == "request"
    end

    test "a purpose that is neither offer nor request is refused" do
      user = fake_agent!()
      q = create_proposal_mutation(fields: [:purpose])
      vars = %{proposal: proposal_input(%{"purpose" => "other"})}

      assert [_ | _] = grumble_post_errors(q, user_conn(user), vars)
    end

    test "isOffer and isRequest narrow the proposals connection, each in both states" do
      user = fake_agent!()
      conn = user_conn(user)
      offer = public_proposal!(user, %{purpose: "offer"})
      request = public_proposal!(user, %{purpose: "request"})
      none = public_proposal!(user, %{})

      ids = fn filter ->
        conn
        |> fetch_connection(
          "proposals",
          %{first: 20, filter: filter},
          "id",
          {"filter", "ProposalFilterParams"}
        )
        |> connection_node_ids()
        |> Enum.sort()
      end

      assert ids.(%{isOffer: true}) == [offer.id]
      assert ids.(%{isRequest: true}) == [request.id]
      assert ids.(%{isOffer: false}) == Enum.sort([request.id, none.id])
      assert ids.(%{isRequest: false}) == Enum.sort([offer.id, none.id])

      assert ids.(%{}) == Enum.sort([offer.id, request.id, none.id]),
             "control: no filter lists all"
    end
  end

  describe "offers and requests connections" do
    test "offers lists the proposals with purpose offer, requests those with purpose request, each paging and counting" do
      user = fake_agent!()
      conn = user_conn(user)
      offers = some(5, fn -> public_proposal!(user, %{purpose: "offer"}) end)
      requests = some(5, fn -> public_proposal!(user, %{purpose: "request"}) end)
      _no_purpose = public_proposal!(user, %{})

      fetch = fn field ->
        fn vars -> fetch_connection(conn, field, vars, "id purpose") end
      end

      assert_connection_paging(conn, "offers", Enum.map(offers, & &1.id), fetch: fetch.("offers"))

      assert_connection_paging(conn, "requests", Enum.map(requests, & &1.id),
        fetch: fetch.("requests")
      )

      assert Enum.all?(
               fetch.("offers").(%{first: 20})["edges"],
               &(&1["node"]["purpose"] == "offer")
             ),
             "control: every node is a proposal with the purpose"
    end

    test "only the proposals the user may see are listed" do
      user = fake_agent!()
      other = fake_agent!()
      visible = public_proposal!(user, %{purpose: "offer"})
      hidden = fake_proposal!(other, %{purpose: "offer", to_boundaries: "private"})

      ids = user_conn(user) |> fetch_connection("offers", %{first: 20}) |> connection_node_ids()
      assert visible.id in ids
      refute hidden.id in ids
    end

    test "the old offersPages and needsPages fields, and the needs connection, are gone" do
      conn = user_conn(fake_agent!())
      assert_old_field_gone(conn, "offers", "offersPages")
      assert_old_field_gone(conn, "requests", "needsPages")

      assert %{"errors" => [_ | _]} =
               gql_post_200(conn, %{query: "{ needs { edges { node { id } } } }"})
    end
  end
end
