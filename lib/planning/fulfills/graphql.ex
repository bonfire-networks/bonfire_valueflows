if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.Planning.Fulfills.GraphQL do
    alias Bonfire.API.GraphQL
    alias ValueFlows.Planning.Fulfills

    @doc "The commitments an economic event fulfills, those the current user may read."
    def fetch_fulfills_edge(%{id: id} = event, _, info) when is_binary(id),
      do: {:ok, Fulfills.fulfills(event, user: GraphQL.current_user(info))}

    def fetch_fulfills_edge(_, _, _), do: {:ok, nil}

    @doc "The economic events that fulfill a commitment, those the current user may read."
    def fetch_fulfilled_by_edge(%{id: id} = commitment, _, info) when is_binary(id),
      do: {:ok, Fulfills.fulfilled_by(commitment, user: GraphQL.current_user(info))}

    def fetch_fulfilled_by_edge(_, _, _), do: {:ok, nil}
  end
end
