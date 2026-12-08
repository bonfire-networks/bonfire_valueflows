defmodule ValueFlows.Agreement.LinksTest do
  # an agreement's links in the GraphQL API: `clauseOf` and `reciprocalClauseOf` on a commitment, `realizationOf` and `reciprocalRealizationOf` on an economic event, and their inverses on the agreement (`stipulates`, `stipulatesReciprocal`, `realizes`, `realizesReciprocal`), all under the boundaries
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # the boundary check classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.Agreements

  @create_commitment """
  mutation ($commitment: CommitmentCreateParams) {
    createCommitment(commitment: $commitment) {
      commitment { id clauseOf { id } reciprocalClauseOf { id } }
    }
  }
  """

  @update_commitment """
  mutation ($commitment: CommitmentUpdateParams) {
    updateCommitment(commitment: $commitment) {
      commitment { id clauseOf { id } reciprocalClauseOf { id } }
    }
  }
  """

  @create_event """
  mutation ($event: EconomicEventCreateParams!) {
    createEconomicEvent(event: $event) {
      economicEvent { id realizationOf { id } reciprocalRealizationOf { id } }
    }
  }
  """

  @update_event """
  mutation ($event: EconomicEventUpdateParams!) {
    updateEconomicEvent(event: $event) {
      economicEvent { id realizationOf { id } reciprocalRealizationOf { id } }
    }
  }
  """

  @agreement """
  query ($id: ID) {
    agreement(id: $id) {
      stipulates { id }
      stipulatesReciprocal { id }
      realizes { id }
      realizesReciprocal { id }
    }
  }
  """

  defp run(user, query, variables),
    do: gql_post_data(user_conn(user), %{query: query, variables: variables})

  defp run_errors(user, query, variables) do
    assert %{"errors" => [_ | _] = errors} =
             gql_post_200(user_conn(user), %{query: query, variables: variables})

    errors
  end

  defp create_agreement(user, attrs \\ %{}) do
    {:ok, agreement} = Agreements.create(user, Map.merge(%{name: "Fair share"}, attrs))
    agreement
  end

  defp commitment_input(user, extra),
    do: Map.merge(%{"action" => "produce", "provider" => user.id, "receiver" => user.id}, extra)

  defp gql_ids(objects), do: objects |> Enum.map(& &1["id"]) |> Enum.sort()

  test "commitments with clauseOf and reciprocalClauseOf are on the agreement's stipulates and stipulatesReciprocal" do
    user = fake_agent!()
    agreement = create_agreement(user)

    assert %{"createCommitment" => %{"commitment" => primary}} =
             run(user, @create_commitment, %{
               "commitment" => commitment_input(user, %{"clauseOf" => agreement.id})
             })

    assert %{"createCommitment" => %{"commitment" => reciprocal}} =
             run(user, @create_commitment, %{
               "commitment" => commitment_input(user, %{"reciprocalClauseOf" => agreement.id})
             })

    assert primary["clauseOf"]["id"] == agreement.id
    assert primary["reciprocalClauseOf"] == nil
    assert reciprocal["reciprocalClauseOf"]["id"] == agreement.id

    assert %{"agreement" => read} = run(user, @agreement, %{"id" => agreement.id})
    assert gql_ids(read["stipulates"]) == [primary["id"]]
    assert gql_ids(read["stipulatesReciprocal"]) == [reciprocal["id"]]
    assert read["realizes"] == []
  end

  test "events with realizationOf and reciprocalRealizationOf are on the agreement's realizes and realizesReciprocal" do
    user = fake_agent!()
    agreement = create_agreement(user)

    assert %{"createEconomicEvent" => %{"economicEvent" => primary}} =
             run(user, @create_event, %{
               "event" => %{"action" => "work", "realizationOf" => agreement.id}
             })

    assert %{"createEconomicEvent" => %{"economicEvent" => reciprocal}} =
             run(user, @create_event, %{
               "event" => %{"action" => "work", "reciprocalRealizationOf" => agreement.id}
             })

    assert primary["realizationOf"]["id"] == agreement.id
    assert reciprocal["reciprocalRealizationOf"]["id"] == agreement.id

    assert %{"agreement" => read} = run(user, @agreement, %{"id" => agreement.id})
    assert gql_ids(read["realizes"]) == [primary["id"]]
    assert gql_ids(read["realizesReciprocal"]) == [reciprocal["id"]]
    assert read["stipulates"] == []
  end

  test "an update moves a commitment and an event to another agreement" do
    user = fake_agent!()
    first = create_agreement(user)
    second = create_agreement(user)

    assert %{"createCommitment" => %{"commitment" => commitment}} =
             run(user, @create_commitment, %{
               "commitment" => commitment_input(user, %{"clauseOf" => first.id})
             })

    assert %{"updateCommitment" => %{"commitment" => updated}} =
             run(user, @update_commitment, %{
               "commitment" => %{"id" => commitment["id"], "clauseOf" => second.id}
             })

    assert updated["clauseOf"]["id"] == second.id

    assert %{"agreement" => %{"stipulates" => []}} = run(user, @agreement, %{"id" => first.id})

    assert %{"createEconomicEvent" => %{"economicEvent" => event}} =
             run(user, @create_event, %{
               "event" => %{"action" => "work", "realizationOf" => first.id}
             })

    assert %{"updateEconomicEvent" => %{"economicEvent" => updated}} =
             run(user, @update_event, %{
               "event" => %{"id" => event["id"], "realizationOf" => second.id}
             })

    assert updated["realizationOf"]["id"] == second.id
  end

  test "a link to an agreement the user cannot see is refused, on create and on update" do
    user = fake_agent!()
    other = fake_agent!()
    hidden = create_agreement(other, %{to_boundaries: "private"})
    visible = create_agreement(user)

    run_errors(user, @create_commitment, %{
      "commitment" => commitment_input(user, %{"clauseOf" => hidden.id})
    })

    run_errors(user, @create_commitment, %{
      "commitment" => commitment_input(user, %{"reciprocalClauseOf" => hidden.id})
    })

    run_errors(user, @create_event, %{
      "event" => %{"action" => "work", "realizationOf" => hidden.id}
    })

    assert %{"createCommitment" => %{"commitment" => commitment}} =
             run(user, @create_commitment, %{
               "commitment" => commitment_input(user, %{"clauseOf" => visible.id})
             })

    run_errors(user, @update_commitment, %{
      "commitment" => %{"id" => commitment["id"], "clauseOf" => hidden.id}
    })

    assert %{"agreement" => %{"stipulates" => [%{"id" => id}]}} =
             run(user, @agreement, %{"id" => visible.id})

    assert id == commitment["id"]
  end

  test "another user sees only the commitments and events of an agreement they may read" do
    user = fake_agent!()
    other = fake_agent!()
    agreement = create_agreement(user, %{to_boundaries: "public"})

    assert %{"createCommitment" => %{"commitment" => _}} =
             run(user, @create_commitment, %{
               "commitment" => commitment_input(user, %{"clauseOf" => agreement.id})
             })

    # the commitment is private by default
    assert %{"agreement" => %{"stipulates" => []}} =
             run(other, @agreement, %{"id" => agreement.id})

    assert %{"agreement" => %{"stipulates" => [_]}} =
             run(user, @agreement, %{"id" => agreement.id})
  end

  test "agreedIn is refused on the create and update params of a commitment, an event and a claim, and is not a field" do
    user = fake_agent!()

    run_errors(user, @create_commitment, %{
      "commitment" => commitment_input(user, %{"agreedIn" => "https://example.com/terms"})
    })

    run_errors(user, @create_event, %{
      "event" => %{"action" => "work", "agreedIn" => "https://example.com/terms"}
    })

    assert %{"createCommitment" => %{"commitment" => commitment}} =
             run(user, @create_commitment, %{"commitment" => commitment_input(user, %{})})

    run_errors(user, @update_commitment, %{
      "commitment" => %{"id" => commitment["id"], "agreedIn" => "https://example.com/terms"}
    })

    assert %{"createEconomicEvent" => %{"economicEvent" => event}} =
             run(user, @create_event, %{"event" => %{"action" => "work"}})

    run_errors(user, @update_event, %{
      "event" => %{"id" => event["id"], "agreedIn" => "https://example.com/terms"}
    })

    run_errors(
      user,
      "mutation ($claim: ClaimCreateParams!) { createClaim(claim: $claim) { claim { id } } }",
      %{"claim" => %{"action" => "work", "agreedIn" => "https://example.com/terms"}}
    )

    for query <- [
          "{ commitment(id: \"x\") { agreedIn } }",
          "{ economicEvent(id: \"x\") { agreedIn } }",
          "{ claim(id: \"x\") { agreedIn } }"
        ] do
      assert %{"errors" => [_ | _]} = gql_post_200(user_conn(user), %{query: query})
    end
  end
end
