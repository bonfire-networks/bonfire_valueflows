if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.Claim.Settles.GraphQL do
    alias Bonfire.API.GraphQL
    alias ValueFlows.Claim.Settles

    @doc "The claims an economic event settles, those the current user may read."
    def fetch_settles_edge(%{id: id} = event, _, info) when is_binary(id),
      do: {:ok, Settles.settles(event, user: GraphQL.current_user(info))}

    def fetch_settles_edge(_, _, _), do: {:ok, nil}

    @doc "The economic events that settle a claim, those the current user may read."
    def fetch_settled_by_edge(%{id: id} = claim, _, info) when is_binary(id),
      do: {:ok, Settles.settled_by(claim, user: GraphQL.current_user(info))}

    def fetch_settled_by_edge(_, _, _), do: {:ok, nil}
  end
end
