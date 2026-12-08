defmodule ValueFlows.PreviousNextGraphQLTest do
  # `previous` and `next` are the one-step edges of vf-graphql: a process's events, an event's process or resources, a resource's events; `track` and `trace` stay on events and resources, with every step, and a process has no `track` and `trace`
  use Bonfire.ValueFlows.DataCase, async: true

  @moduletag :backend

  import ValueFlows.Simulate

  @process """
  query ($id: ID!) {
    process(id: $id) { previous { __typename id } next { __typename id } }
  }
  """

  @event """
  query ($id: ID) {
    economicEvent(id: $id) {
      previous { __typename ... on Process { id } ... on EconomicResource { id } }
      next { __typename ... on Process { id } ... on EconomicResource { id } }
    }
  }
  """

  @resource """
  query ($id: ID) {
    economicResource(id: $id) { previous { __typename id } next { __typename id } }
  }
  """

  defp run(user, query, id),
    do: gql_post_data(user_conn(user), %{query: query, variables: %{"id" => id}})

  defp ids(items), do: items |> Enum.map(& &1["id"]) |> Enum.sort()

  test "a process's previous lists its input events and next its output events" do
    user = fake_agent!()
    process = fake_process!(user)
    input = fake_economic_event!(user, %{input_of: process.id, action: "use"})
    output = fake_economic_event!(user, %{output_of: process.id, action: "produce"})

    assert %{"process" => %{"previous" => previous, "next" => next}} =
             run(user, @process, process.id)

    assert previous == [%{"__typename" => "EconomicEvent", "id" => input.id}]
    assert next == [%{"__typename" => "EconomicEvent", "id" => output.id}]
  end

  test "an event's previous is the process it outputs from and next the process it inputs to" do
    user = fake_agent!()
    process = fake_process!(user)
    input = fake_economic_event!(user, %{input_of: process.id, action: "use"})
    output = fake_economic_event!(user, %{output_of: process.id, action: "produce"})

    assert %{"economicEvent" => %{"previous" => [], "next" => next}} =
             run(user, @event, input.id)

    assert Enum.any?(next, &(&1 == %{"__typename" => "Process", "id" => process.id}))

    assert %{"economicEvent" => %{"previous" => previous}} = run(user, @event, output.id)
    assert Enum.any?(previous, &(&1 == %{"__typename" => "Process", "id" => process.id}))
  end

  test "a resource's previous lists the events that produced it and next the events that took it as input" do
    user = fake_agent!()
    unit = maybe_fake_unit(user)
    resource = fake_economic_resource!(user, %{}, unit)
    process = fake_process!(user)

    produced =
      fake_economic_event!(
        user,
        %{output_of: process.id, resource_inventoried_as: resource.id, action: "produce"},
        unit
      )

    used =
      fake_economic_event!(
        user,
        %{input_of: process.id, resource_inventoried_as: resource.id, action: "use"},
        unit
      )

    assert %{"economicResource" => %{"previous" => previous, "next" => next}} =
             run(user, @resource, resource.id)

    assert Enum.all?(previous ++ next, &(&1["__typename"] == "EconomicEvent"))
    assert produced.id in ids(previous)
    assert used.id in ids(next)
  end

  test "a process has no track and trace, events and resources keep them, and the unions are vf-graphql's" do
    user = fake_agent!()

    assert %{
             "process" => process,
             "event" => event,
             "resource" => resource,
             "flow" => flow,
             "trace" => trace
           } =
             gql_post_data(user_conn(user), %{
               query: """
               {
                 process: __type(name: "Process") { fields { name } }
                 event: __type(name: "EconomicEvent") { fields { name type { ofType { ofType { name } } } } }
                 resource: __type(name: "EconomicResource") { fields { name } }
                 flow: __type(name: "ProductionFlowItem") { possibleTypes { name } }
                 trace: __type(name: "TrackTraceItem") { possibleTypes { name } }
               }
               """
             })

    names = fn type -> Enum.map(type["fields"], & &1["name"]) end

    assert "observedInputs" in names.(process), "control: the type is read"
    assert "previous" in names.(process) and "next" in names.(process)
    refute "track" in names.(process) or "trace" in names.(process)

    for type <- [event, resource] do
      assert Enum.all?(~w(previous next track trace), &(&1 in names.(type)))
    end

    assert flow["possibleTypes"] |> Enum.map(& &1["name"]) |> Enum.sort() ==
             ["EconomicResource", "Process"]

    assert trace["possibleTypes"] |> Enum.map(& &1["name"]) |> Enum.sort() ==
             ["EconomicEvent", "EconomicResource", "Process"]

    track_field = Enum.find(event["fields"], &(&1["name"] == "track"))
    assert track_field["type"]["ofType"]["ofType"]["name"] == "TrackTraceItem"
  end
end
