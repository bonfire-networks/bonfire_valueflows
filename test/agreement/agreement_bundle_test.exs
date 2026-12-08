defmodule ValueFlows.AgreementBundleTest do
  # an agreement bundle groups agreements, each in at most one bundle; its boundaries decide who reads it, and it has no API of its own to create it: `Agreement.bundledIn` and `AgreementBundle.bundles` are the edges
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
end
