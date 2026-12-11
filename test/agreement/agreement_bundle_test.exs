defmodule ValueFlows.AgreementBundleTest do
  # an agreement bundle groups agreements, each in at most one bundle; its boundaries decide who reads it; `Agreement.bundledIn` and `AgreementBundle.bundles` are the edges, and `agreementBundle`, `createAgreementBundle` and `updateAgreementBundle` the query and mutations
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.AgreementBundles
  alias ValueFlows.Agreements

  defp create_agreement(user, attrs \\ %{}) do
    {:ok, agreement} = Agreements.create(user, Map.merge(%{name: "Line item"}, attrs))
    agreement
  end

  defp create_bundle(user, attrs) do
    {:ok, bundle} = AgreementBundles.create(user, Map.merge(%{name: "Order"}, attrs))
    bundle
  end

  defp ids(objects), do: objects |> Enum.map(& &1.id) |> Enum.sort()

  @query """
  query ($id: ID!) {
    agreement(id: $id) { id bundledIn { id name note created bundles { id } } }
  }
  """

  defp run(user, id),
    do: gql_post_data(user_conn(user), %{query: @query, variables: %{"id" => id}})

  test "a bundle is created with a name, a note and two agreements, which it lists and which show it" do
    user = fake_agent!()
    first = create_agreement(user)
    second = create_agreement(user)

    assert {:ok, bundle} =
             AgreementBundles.create(user, %{
               name: "Order 1",
               note: "2 full price, 1 concession",
               bundles: [first.id, second.id]
             })

    assert bundle.creator_id == user.id
    assert {:ok, found} = AgreementBundles.one(id: bundle.id, user: user)
    assert found.name == "Order 1"
    assert found.note == "2 full price, 1 concession"

    assert ids(AgreementBundles.bundles(bundle)) == ids([first, second])
    assert {:ok, %{bundled_in_id: bundle_id}} = Agreements.one(id: first.id, user: user)
    assert bundle_id == bundle.id
  end

  test "an agreement cannot be in two bundles, and the refused bundle keeps nothing" do
    user = fake_agent!()
    taken = create_agreement(user)
    free = create_agreement(user)
    first = create_bundle(user, %{bundles: [taken.id]})

    assert {:error, :already_bundled} =
             AgreementBundles.create(user, %{name: "Order 2", bundles: [free.id, taken.id]})

    assert ids(AgreementBundles.bundles(first)) == [taken.id]
    assert {:ok, %{bundled_in_id: nil}} = Agreements.one(id: free.id, user: user)

    # control: the free agreement alone is accepted
    second = create_bundle(user, %{bundles: [free.id]})
    assert ids(AgreementBundles.bundles(second)) == [free.id]
  end

  test "an agreement the user may not edit cannot be bundled, and an unknown one is refused" do
    creator = fake_agent!()
    other = fake_agent!()
    agreement = create_agreement(creator, %{to_boundaries: "public"})

    assert {:error, _} =
             AgreementBundles.create(other, %{name: "Mine now", bundles: [agreement.id]})

    assert {:ok, %{bundled_in_id: nil}} = Agreements.one(id: agreement.id, user: creator)

    assert {:error, :not_found} =
             AgreementBundles.create(creator, %{name: "Ghost", bundles: [Needle.UID.generate()]})
  end

  test "the bundle is private by default, and readable with the public preset" do
    creator = fake_agent!()
    other = fake_agent!()
    private = create_bundle(creator, %{})
    public = create_bundle(creator, %{to_boundaries: "public"})

    assert {:error, :not_found} = AgreementBundles.one(id: private.id, user: other)
    assert {:ok, _} = AgreementBundles.one(id: public.id, user: other)
  end

  test "bundledIn gives the bundle with its agreements, null for an unbundled one, and nothing a user may not read" do
    creator = fake_agent!()
    other = fake_agent!()
    first = create_agreement(creator, %{to_boundaries: "public"})
    second = create_agreement(creator, %{to_boundaries: "public"})
    loose = create_agreement(creator, %{to_boundaries: "public"})

    bundle =
      create_bundle(creator, %{note: "Order note", bundles: [first.id, second.id]})

    assert %{"agreement" => %{"bundledIn" => shown}} = run(creator, first.id)
    assert shown["id"] == bundle.id
    assert shown["name"] == "Order"
    assert shown["note"] == "Order note"
    assert Enum.sort(Enum.map(shown["bundles"], & &1["id"])) == ids([first, second])

    assert {:ok, millis} = Needle.UID.timestamp(bundle.id)
    assert {:ok, expected} = DateTime.from_unix(millis, :millisecond)
    assert {:ok, parsed, _} = DateTime.from_iso8601(shown["created"])
    assert DateTime.compare(parsed, expected) == :eq

    assert %{"agreement" => %{"bundledIn" => nil}} = run(creator, loose.id)

    # the agreement is public, the bundle private
    assert %{"agreement" => %{"id" => _, "bundledIn" => nil}} = run(other, first.id)
  end

  describe "update" do
    test "changes the name and note, and replaces the agreements: the dropped one is unbundled, the new one bundled" do
      user = fake_agent!()
      old = create_agreement(user)
      kept = create_agreement(user)
      new = create_agreement(user)
      bundle = create_bundle(user, %{bundles: [old.id, kept.id]})

      assert {:ok, updated} =
               AgreementBundles.update(
                 bundle,
                 %{name: "Renamed", note: "Changed", bundles: [kept.id, new.id]},
                 current_user: user
               )

      assert updated.name == "Renamed"
      assert updated.note == "Changed"
      assert ids(AgreementBundles.bundles(bundle)) == ids([kept, new])
      assert {:ok, %{bundled_in_id: nil}} = Agreements.one(id: old.id, user: user)
    end

    test "without bundles leaves the agreements as they are" do
      user = fake_agent!()
      agreement = create_agreement(user)
      bundle = create_bundle(user, %{bundles: [agreement.id]})

      assert {:ok, %{name: "Only the name"}} =
               AgreementBundles.update(bundle, %{name: "Only the name"}, current_user: user)

      assert ids(AgreementBundles.bundles(bundle)) == [agreement.id]
    end

    test "refuses an agreement that is in another bundle, and changes nothing" do
      user = fake_agent!()
      mine = create_agreement(user)
      taken = create_agreement(user)
      bundle = create_bundle(user, %{bundles: [mine.id]})
      _other = create_bundle(user, %{bundles: [taken.id]})

      assert {:error, :already_bundled} =
               AgreementBundles.update(bundle, %{name: "Nope", bundles: [taken.id]},
                 current_user: user
               )

      assert ids(AgreementBundles.bundles(bundle)) == [mine.id]
      assert {:ok, %{name: "Order"}} = AgreementBundles.one(id: bundle.id, user: user)
    end

    test "is refused for a user who may not edit the bundle" do
      creator = fake_agent!()
      other = fake_agent!()
      bundle = create_bundle(creator, %{to_boundaries: "public"})

      assert {:error, :not_permitted} =
               AgreementBundles.update(bundle, %{name: "Hijacked"}, current_user: other)

      assert {:ok, %{name: "Order"}} = AgreementBundles.one(id: bundle.id, user: creator)
    end
  end

  describe "GraphQL" do
    @create """
    mutation ($agreementBundle: AgreementBundleCreateParams!) {
      createAgreementBundle(agreementBundle: $agreementBundle) {
        agreementBundle { id name note bundles { id } }
      }
    }
    """

    @read """
    query ($id: ID) {
      agreementBundle(id: $id) { id name note created bundles { id bundledIn { id } } }
    }
    """

    @update """
    mutation ($agreementBundle: AgreementBundleUpdateParams!) {
      updateAgreementBundle(agreementBundle: $agreementBundle) {
        agreementBundle { id name note bundles { id } }
      }
    }
    """

    test "createAgreementBundle takes a name, a note and two agreements, and agreementBundle reads them back" do
      user = fake_agent!()
      first = create_agreement(user)
      second = create_agreement(user)
      conn = user_conn(user)

      assert %{"data" => %{"createAgreementBundle" => %{"agreementBundle" => created}}} =
               gql_post_200(conn, %{
                 query: @create,
                 variables: %{
                   agreementBundle: %{
                     name: "Order 1",
                     note: "Two lines",
                     bundles: [first.id, second.id]
                   }
                 }
               })

      assert %{"name" => "Order 1", "note" => "Two lines"} = created
      assert Enum.sort(Enum.map(created["bundles"], & &1["id"])) == ids([first, second])

      assert %{"data" => %{"agreementBundle" => read}} =
               gql_post_200(conn, %{query: @read, variables: %{id: created["id"]}})

      assert read["id"] == created["id"]
      assert {:ok, _, _} = DateTime.from_iso8601(read["created"])
      assert Enum.all?(read["bundles"], &(&1["bundledIn"]["id"] == created["id"]))
    end

    test "a bundle created with the private preset is not readable by another user" do
      user = fake_agent!()
      other = fake_agent!()
      bundle = create_bundle(user, %{})

      assert %{"data" => %{"agreementBundle" => %{"id" => id}}} =
               gql_post_200(user_conn(user), %{query: @read, variables: %{id: bundle.id}})

      assert id == bundle.id

      assert %{"data" => %{"agreementBundle" => nil}} =
               gql_post_200(user_conn(other), %{query: @read, variables: %{id: bundle.id}})
    end

    test "updateAgreementBundle changes the name and replaces the agreements, and refuses one in another bundle" do
      user = fake_agent!()
      old = create_agreement(user)
      new = create_agreement(user)
      taken = create_agreement(user)
      bundle = create_bundle(user, %{bundles: [old.id]})
      _other = create_bundle(user, %{bundles: [taken.id]})
      conn = user_conn(user)

      assert %{"data" => %{"updateAgreementBundle" => %{"agreementBundle" => updated}}} =
               gql_post_200(conn, %{
                 query: @update,
                 variables: %{
                   agreementBundle: %{id: bundle.id, name: "Renamed", bundles: [new.id]}
                 }
               })

      assert updated["name"] == "Renamed"
      assert Enum.map(updated["bundles"], & &1["id"]) == [new.id]

      assert %{"errors" => [_ | _]} =
               gql_post_200(conn, %{
                 query: @update,
                 variables: %{agreementBundle: %{id: bundle.id, bundles: [taken.id]}}
               })

      assert ids(AgreementBundles.bundles(bundle)) == [new.id]
    end
  end
end
