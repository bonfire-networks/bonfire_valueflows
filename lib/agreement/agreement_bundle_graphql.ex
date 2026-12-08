if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.AgreementBundle.GraphQL do
    alias Bonfire.API.GraphQL

    alias ValueFlows.AgreementBundles

    @doc "The agreement bundle an agreement is in, if the current user may read it."
    def bundled_in_edge(agreement, _, info),
      do: {:ok, AgreementBundles.bundled_in(agreement, GraphQL.current_user(info))}

    @doc "The agreements in a bundle, those the current user may read."
    def bundles_edge(bundle, _, info),
      do: {:ok, AgreementBundles.bundles(bundle, user: GraphQL.current_user(info))}
  end
end
