if Code.ensure_loaded?(Bonfire.API.GraphQL) do
  defmodule ValueFlows.AgreementBundle.GraphQL do
    alias Bonfire.API.GraphQL

    alias Bonfire.API.GraphQL.ResolveField

    alias ValueFlows.AgreementBundles

    ## resolvers

    def agreement_bundle(%{id: id}, info) do
      ResolveField.run(%ResolveField{
        module: __MODULE__,
        fetcher: :fetch_agreement_bundle,
        context: id,
        info: info
      })
    end

    def create_agreement_bundle(%{agreement_bundle: attrs}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, bundle} <- AgreementBundles.create(user, attrs) do
        {:ok, %{agreement_bundle: bundle}}
      end
    end

    def update_agreement_bundle(%{agreement_bundle: %{id: id} = changes}, info) do
      with {:ok, user} <- GraphQL.current_user_or_not_logged_in(info),
           {:ok, bundle} <- fetch_agreement_bundle(info, id),
           {:ok, bundle} <-
             AgreementBundles.update(bundle, Map.delete(changes, :id), current_user: user) do
        {:ok, %{agreement_bundle: bundle}}
      end
    end

    ## fetchers

    def fetch_agreement_bundle(info, id) do
      AgreementBundles.one(id: id, user: GraphQL.current_user(info))
    end

    ## edges

    @doc "The agreement bundle an agreement is in, if the current user may read it."
    def bundled_in_edge(agreement, _, info),
      do: {:ok, AgreementBundles.bundled_in(agreement, GraphQL.current_user(info))}

    @doc "The agreements in a bundle, those the current user may read."
    def bundles_edge(bundle, _, info),
      do: {:ok, AgreementBundles.bundles(bundle, user: GraphQL.current_user(info))}
  end
end
