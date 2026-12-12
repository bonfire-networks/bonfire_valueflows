# SPDX-License-Identifier: AGPL-3.0-only
defmodule ValueFlows.Agent.People do
  # alias ValueFlows.{Simulate}
  import Untangle
  # only the commented-out list functions below used `repo/0`
  # import Bonfire.Common.Config, only: [repo: 0]

  # TODO: removed with the `people` list and `Agents.agents/1`; the `people` Relay connection pages from `Bonfire.Me.Users` in SQL instead (`ValueFlows.Agent.GraphQL.people_connection/2`)
  # def people(signed_in_user) do
  #   if Bonfire.Common.Extend.module_enabled?(Bonfire.Me.Users) do
  #     Bonfire.Me.Users.list(signed_in_user) |> format()
  #   else
  #     if commons_users = Bonfire.Common.Extend.maybe_module(CommonsPub.Users) do
  #       {:ok, users} = commons_users.many([:default, user: signed_in_user])
  #       format(users)
  #     else
  #       error("people feature not implemented")
  #       []
  #     end
  #   end
  # end
  #
  # defp format(people) when is_list(people),
  #   do:
  #     people
  #     |> repo().maybe_preload(:shared_user, label: __MODULE__)
  #     |> Enum.map(&format/1)
  #     |> Enum.reject(fn
  #       %{agent_type: :organization} -> true
  #       _ -> false
  #     end)

  defp format(person) do
    ValueFlows.Agent.Agents.character_to_agent(person)
  end

  def person(id, current_user) when is_binary(id) do
    if Bonfire.Common.Extend.module_enabled?(Bonfire.Me.Users) do
      with {:ok, person} <-
             Bonfire.Me.Users.by_id(id, current_user: current_user) do
        format(person)
      else
        _ ->
          nil
      end
    else
      if commons_users = Bonfire.Common.Extend.maybe_module(CommonsPub.Users) do
        with {:ok, person} <-
               commons_users.one([
                 :default,
                 :geolocation,
                 id: id,
                 user: current_user
               ]) do
          format(person)
        else
          _ ->
            nil
        end
      else
        error("people feature not implemented")
        nil
      end
    end
  end

  def person(_, _), do: nil
end
