if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.Planning.Satisfies.GraphQL do
    alias Bonfire.API.GraphQL
    alias ValueFlows.Planning.Satisfies

    @doc "The intents a commitment or an economic event satisfies, those the current user may read."
    def fetch_satisfies_edge(%{id: id} = satisfier, _, info) when is_binary(id),
      do: {:ok, Satisfies.satisfies(satisfier, user: GraphQL.current_user(info))}

    def fetch_satisfies_edge(_, _, _), do: {:ok, nil}

    @doc "The commitments and economic events that satisfy an intent, those the current user may read."
    def fetch_satisfied_by_edge(%{id: id} = intent, _, info) when is_binary(id),
      do: {:ok, Satisfies.satisfiers(intent, GraphQL.current_user(info))}

    def fetch_satisfied_by_edge(_, _, _), do: {:ok, nil}

    def event_or_commitment_resolve_type(%ValueFlows.EconomicEvent{}, _), do: :economic_event
    def event_or_commitment_resolve_type(%ValueFlows.Planning.Commitment{}, _), do: :commitment
    def event_or_commitment_resolve_type(_, _), do: nil
  end
end
