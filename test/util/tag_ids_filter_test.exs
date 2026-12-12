defmodule ValueFlows.Util.TagIdsFilterTest do
  @moduledoc """
  The `tag_ids` filter of the ValueFlows list queries keeps what is tagged with all of the given tags: one tag lists what has it, two tags list only what has both.
  """
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate

  alias ValueFlows.Planning.Commitment.Commitments
  alias ValueFlows.EconomicEvent.EconomicEvents
  alias ValueFlows.EconomicResource.EconomicResources
  alias ValueFlows.Process.Processes

  defp url(category), do: Bonfire.Common.URIs.canonical_url(category, preload_if_needed: true)

  # kind => {context, how to make one tagged with the given URLs}
  defp kinds do
    %{
      "commitment" =>
        {Commitments,
         fn user, urls ->
           {:ok, commitment} =
             Commitments.create(user, %{
               action: "work",
               has_point_in_time: nil,
               resource_classified_as: urls
             })

           commitment
         end},
      "economic event" =>
        {EconomicEvents,
         fn user, urls ->
           fake_economic_event!(user, %{has_point_in_time: nil, resource_classified_as: urls})
         end},
      "process" => {Processes, fn user, urls -> fake_process!(user, %{classified_as: urls}) end},
      "economic resource" =>
        {EconomicResources,
         fn user, urls ->
           fake_economic_resource!(user, %{resource_classified_as: urls}, maybe_fake_unit(user))
         end}
    }
  end

  for kind <- ["commitment", "economic event", "process", "economic resource"] do
    test "the #{kind} tag_ids filter keeps what has the tag, and with two tags only what has both" do
      {context, make} = Map.fetch!(kinds(), unquote(kind))

      user = fake_agent!()
      a = Bonfire.Classify.Simulate.fake_category!(user)
      b = Bonfire.Classify.Simulate.fake_category!(user)

      only_a = make.(user, [url(a)])
      both = make.(user, [url(a), url(b)])
      none = make.(user, [])

      ids = fn tag_ids ->
        assert {:ok, found} = context.many([:default, user: user, tag_ids: tag_ids])
        found |> Enum.map(& &1.id) |> Enum.sort()
      end

      # control: no filter lists all three
      assert {:ok, all} = context.many([:default, user: user])
      assert Enum.sort([only_a.id, both.id, none.id]) -- Enum.map(all, & &1.id) == []

      assert ids.([a.id]) == Enum.sort([only_a.id, both.id])
      assert ids.([a.id, b.id]) == [both.id]
      assert ids.([b.id]) == [both.id]
    end
  end
end
