defmodule ValueFlows.AgreementsTest do
  # an agreement has a name, a note and a scope, and its boundaries decide who reads it
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  alias ValueFlows.Agreement
  alias ValueFlows.Agreements

  defp create_agreement(user, attrs) do
    {:ok, agreement} = Agreements.create(user, Map.merge(%{name: "Fair share"}, attrs))
    agreement
  end

  test "an agreement is created with a name, a note and a scope, and read back" do
    creator = fake_agent!()
    scope = fake_agent!()

    agreement =
      create_agreement(creator, %{
        name: "Shared tools",
        note: "Everyone returns them clean",
        context_id: scope.id
      })

    assert %Agreement{} = agreement
    assert agreement.creator_id == creator.id

    assert {:ok, found} = Agreements.one(id: agreement.id, user: creator)
    assert found.id == agreement.id
    assert found.name == "Shared tools"
    assert found.note == "Everyone returns them clean"
    assert found.context_id == scope.id
    assert found.creator_id == creator.id
  end

  test "created with the public preset is readable by another user (control)" do
    creator = fake_agent!()
    other = fake_agent!()
    agreement = create_agreement(creator, %{to_boundaries: "public"})

    assert {:ok, _} = Agreements.one(id: agreement.id, user: other)
  end

  test "created with the private preset is not readable by another user" do
    creator = fake_agent!()
    other = fake_agent!()
    agreement = create_agreement(creator, %{to_boundaries: "private"})

    assert {:error, :not_found} = Agreements.one(id: agreement.id, user: other)
  end

  test "created with no to_boundaries is not readable by another user" do
    creator = fake_agent!()
    other = fake_agent!()
    agreement = create_agreement(creator, %{})

    assert {:error, :not_found} = Agreements.one(id: agreement.id, user: other)
  end

  test "created with no to_boundaries is readable by its creator" do
    creator = fake_agent!()
    agreement = create_agreement(creator, %{})

    assert {:ok, _} = Agreements.one(id: agreement.id, user: creator)
  end

  # TODO: assert that a private agreement is not queued for federation, with the public preset as the control that it is queued. This waits on ValueFlows' outgoing federation being re-enabled.
end
