# TODO: delete once every instance has run the migration dropping `vf_satisfaction`. Commented out because the Satisfaction class is replaced by `ValueFlows.Planning.Satisfies`, a plain link from a commitment or event to an intent that carries no quantities, note or creator, and the `satisfaction` queries and mutations are gone from the schema. The `EventOrCommitment` type resolver moved to `ValueFlows.Planning.Satisfies.GraphQL`.
#
# if Code.ensure_loaded?(Bonfire.API.GraphQL) do
#   defmodule ValueFlows.Planning.Satisfaction.GraphQL do
#     import Bonfire.API.GraphQL, only: [current_user_or_not_logged_in: 1]
#     import Bonfire.Common.Config, only: [repo: 0]
#
#     alias ValueFlows.Planning.Satisfaction
#     alias ValueFlows.Planning.Satisfaction.Satisfactions
#
#     alias ValueFlows.Planning.Commitment
#     alias ValueFlows.EconomicEvent
#
#     def satisfaction(%{id: id}, info) do
#       alias Bonfire.API.GraphQL.ResolveField
#
#       ResolveField.run(%ResolveField{
#         module: __MODULE__,
#         fetcher: :fetch_satisfaction,
#         context: id,
#         info: info
#       })
#     end
#
#     def satisfactions_filtered(args, info) do
#       import Bonfire.API.GraphQL, only: [current_user: 1]
#
#       limit = Map.get(args, :limit, 10)
#       offset = Map.get(args, :start, 0)
#       Satisfactions.many([:default, user: current_user(info), limit: limit, offset: offset])
#     end
#
#     def fetch_satisfaction(info, id) do
#       import Bonfire.API.GraphQL, only: [current_user: 1]
#
#       Satisfactions.by_id(id, current_user(info))
#     end
#
#     def fetch_satisfies_edge(%{satisfies_id: id} = satis, _, _)
#         when is_binary(id) do
#       satis = repo().preload(satis, :satisfies)
#       {:ok, Map.get(satis, :satisfies, nil)}
#     end
#
#     def fetch_satisfies_edge(_, _, _),
#       do: {:ok, nil}
#
#     def fetch_satisfied_by_edge(%Satisfaction{} = satis, _, _) do
#       %{satisfied_by: satis_by} = repo().preload(satis, :satisfied_by)
#       {:ok, Bonfire.Common.Needles.get(satis_by)}
#     end
#
#     def fetch_satisfied_by_edge(_, _, _),
#       do: {:ok, nil}
#
#     def event_or_commitment_resolve_type(%EconomicEvent{}, _),
#       do: :economic_event
#
#     def event_or_commitment_resolve_type(%Commitment{}, _),
#       do: :commitment
#
#     def event_or_commitment_resolve_type(_, _),
#       do: nil
#
#     def create(%{satisfaction: attrs}, info) do
#       repo().transact_with(fn ->
#         with {:ok, user} <- current_user_or_not_logged_in(info),
#              {:ok, satis} <- Satisfactions.create(user, attrs) do
#           {:ok, %{satisfaction: satis}}
#         end
#       end)
#     end
#
#     def update(%{satisfaction: %{id: id} = changes}, info) do
#       with {:ok, user} <- current_user_or_not_logged_in(info),
#            {:ok, satis} <- Satisfactions.update(user, id, changes) do
#         {:ok, %{satisfaction: satis}}
#       end
#     end
#
#     def delete(%{id: id}, info) do
#       with {:ok, user} <- current_user_or_not_logged_in(info),
#            {:ok, _} <- Satisfactions.soft_delete(id, user) do
#         {:ok, true}
#       end
#     end
#   end
# end
