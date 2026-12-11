# SPDX-License-Identifier: AGPL-3.0-only
defmodule ValueFlows.Planning.Intent.IntentsTest do
  use Bonfire.ValueFlows.DataCase, async: true

  # import Bonfire.Common.Simulation

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  alias ValueFlows.Planning.Intent.Intents

  describe "one" do
    test "fetches an existing intent by ID" do
      user = fake_agent!()
      intent = fake_intent!(user)

      assert {:ok, fetched} = Intents.one(id: intent.id)
      assert_intent(intent, fetched)
      assert {:ok, fetched} = Intents.one(user: user)
      assert_intent(intent, fetched)
      # TODO
      # assert {:ok, fetched} = Intents.one(context: comm)
    end
  end

  describe "create" do
    test "can create an intent" do
      user = fake_agent!()

      assert {:ok, intent} = Intents.create(user, intent())
      assert_intent(intent)
    end

    test "can create an intent with measure" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      measures = %{
        resource_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id}),
        effort_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id}),
        available_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id})
      }

      assert {:ok, intent} = Intents.create(user, intent(measures))
      assert_intent(intent)
    end

    test "can create an intent with a minimum quantity" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)

      measures = %{
        minimum_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id})
      }

      assert {:ok, intent} = Intents.create(user, intent(measures))
      assert_intent(intent)
      assert intent.minimum_quantity_id
      assert intent.minimum_quantity.unit.id == unit.id
    end

    test "can create an intent with provider and receiver" do
      user = fake_agent!()

      attrs = %{
        provider: fake_agent!().id
      }

      assert {:ok, intent} = Intents.create(user, intent(attrs))
      assert intent.provider_id == attrs.provider

      attrs = %{
        receiver: fake_agent!().id
      }

      assert {:ok, intent} = Intents.create(user, intent(attrs))
      assert intent.receiver_id == attrs.receiver

      attrs = %{
        receiver: fake_agent!().id,
        provider: fake_agent!().id
      }

      assert {:ok, intent} = Intents.create(user, intent(attrs))
      assert intent.receiver_id == attrs.receiver
      assert intent.provider_id == attrs.provider
    end

    test "can create an intent with a context" do
      user = fake_agent!()
      context = fake_agent!()

      attrs = %{in_scope_of: [context.id]}

      assert {:ok, intent} = Intents.create(user, intent(attrs))
      assert_intent(intent)
      assert intent.context.id == context.id
    end

    test "can create an intent with tags" do
      user = fake_agent!()
      tags = some_fake_categories(user)

      attrs = intent(%{tags: tags})
      assert {:ok, intent} = Intents.create(user, attrs)
      assert_intent(intent)
      intent = repo().preload(intent, :tags)
      assert Enum.count(intent.tags) == Enum.count(tags)
    end

    test "an image URL that fails to upload is skipped and logged, and the others are still attached" do
      user = fake_agent!()
      [good] = unique_image_urls(1)
      failing = "/no/such/file.png"

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert {:ok, intent} = Intents.create(user, intent(%{image_list: [good, failing]}))
          assert ValueFlows.Util.image_list_urls(intent) == [good]
        end)

      assert log =~ failing
    end

    test "an update whose image URLs all fail to upload keeps the existing images and logs the URLs" do
      user = fake_agent!()
      [good] = unique_image_urls(1)
      failing = ["/no/such/file.png", "/no/such/other.png"]
      assert {:ok, intent} = Intents.create(user, intent(%{image_list: [good]}))
      assert ValueFlows.Util.image_list_urls(intent) == [good]

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert {:ok, updated} = Intents.update(user, intent, %{image_list: failing})
          assert ValueFlows.Util.image_list_urls(updated) == [good]
        end)

      for url <- failing, do: assert(log =~ url)
    end

    test "an update with an empty image list clears the existing images" do
      user = fake_agent!()
      [good] = unique_image_urls(1)
      assert {:ok, intent} = Intents.create(user, intent(%{image_list: [good]}))
      assert ValueFlows.Util.image_list_urls(intent) == [good]

      assert {:ok, updated} = Intents.update(user, intent, %{image_list: []})
      assert ValueFlows.Util.image_list_urls(updated) == []
    end
  end

  describe "publish" do
    defp feed_publishes_count(intent) do
      import Ecto.Query

      from(f in Bonfire.Data.Social.FeedPublish,
        join: a in Bonfire.Data.Social.Activity,
        on: a.id == f.id,
        where: a.object_id == ^intent.id
      )
      |> Bonfire.Common.Config.repo().aggregate(:count)
    end

    test "a creator publishes to feeds, a missing creator publishes nothing" do
      user = fake_agent!()
      intent = fake_intent!(user)
      published = feed_publishes_count(intent)

      # a different subject, as publishing again by the same subject reuses its activity
      assert {:ok, %{id: _}} = ValueFlows.Util.publish(fake_agent!(), :update, intent)
      assert feed_publishes_count(intent) > published

      published = feed_publishes_count(intent)

      assert {:ok, nil} = ValueFlows.Util.publish(nil, :update, intent)
      assert feed_publishes_count(intent) == published
    end
  end

  describe "update" do
    test "updates an existing intent" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      intent = fake_intent!(user)

      measures = %{
        resource_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id}),
        # don't update one of them
        # effort_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id}),
        available_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id})
      }

      assert {:ok, updated} = Intents.update(user, intent, intent(measures))
      assert_intent(updated)
      assert intent != updated
      assert intent.effort_quantity_id == updated.effort_quantity_id
      assert intent.resource_quantity_id != updated.resource_quantity_id
      assert intent.available_quantity_id != updated.available_quantity_id
    end

    test "updates the minimum quantity of an intent" do
      user = fake_agent!()
      unit = maybe_fake_unit(user)
      intent = fake_intent!(user)

      measures = %{
        minimum_quantity: Bonfire.Quantify.Simulate.measure(%{unit_id: unit.id})
      }

      assert {:ok, updated} = Intents.update(user, intent, intent(measures))
      assert_intent(updated)
      assert updated.minimum_quantity_id
      assert intent.minimum_quantity_id != updated.minimum_quantity_id
    end

    test "fails if we don't have permission" do
      user = fake_agent!()
      random = fake_agent!()
      intent = fake_intent!(user)

      assert {:error, :not_permitted} =
               Intents.update(random, intent, intent(%{note: "i can hackz?"}))
    end

    test "doesn't update if invalid action is given" do
      user = fake_agent!()
      intent = fake_intent!(user)

      assert {:ok, %{action: action}} =
               Intents.update(user, intent, intent(%{action: "sleeping"}))

      assert action == intent.action
    end

    # the task UI marks a task done by sending only the status change (see `ValueFlows.Planning.Intent.LiveHandler`)
    test "marking an assigned intent finished keeps its provider and receiver" do
      user = fake_agent!()
      assignee = fake_agent!()
      intent = fake_intent!(user, %{provider: assignee.id, receiver: user.id})
      assert intent.provider_id == assignee.id

      assert {:ok, updated} = Intents.update(user, intent, %{finished: true}, :label)

      assert updated.finished
      assert updated.provider_id == assignee.id
      assert updated.receiver_id == user.id
    end

    test "unassigning with an explicit nil provider still unsets it" do
      user = fake_agent!()
      intent = fake_intent!(user, %{provider: fake_agent!().id})

      assert {:ok, updated} = Intents.update(user, intent, %{provider: nil}, :assign)

      assert is_nil(updated.provider_id)
    end
  end
end
