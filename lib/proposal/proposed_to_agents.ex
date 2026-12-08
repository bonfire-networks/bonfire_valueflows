defmodule ValueFlows.Proposal.ProposedToAgents do
  @moduledoc "A plain link from a proposal or a proposal list to an agent it is proposed to, stored in `vf_proposed_to_agent`."

  import Ecto.Query
  import Bonfire.Common.Config, only: [repo: 0]

  @table "vf_proposed_to_agent"

  @doc "Links an agent to a proposal or a proposal list, once. Refused unless the acting user may edit the proposal or list."
  def link(user, proposed, agent) do
    with :ok <- ValueFlows.Util.can?(user, :edit, proposed) do
      insert_links(proposed.id, [agent.id])
      {:ok, %{proposed_id: proposed.id, agent_id: agent.id}}
    end
  end

  @doc "Makes the given agents (ids or agents) the only ones a proposal or list is proposed to, in one transaction. `nil` leaves them as they are. Refused unless the acting user may edit the proposal or list, and with `{:error, :not_found}` if any agent does not exist. Costs one existence count, one delete and one insert."
  def replace(_user, _proposed, nil), do: {:ok, :unchanged}

  def replace(user, proposed, agents) when is_list(agents) do
    ids = agents |> Enum.map(&Bonfire.Common.Enums.id/1) |> Enum.uniq()

    with :ok <- ValueFlows.Util.can?(user, :edit, proposed),
         true <- count_agents(ids) == length(ids) || {:error, :not_found} do
      repo().transact_with(fn ->
        proposed_id = proposed.id

        repo().delete_all(
          from(l in @table,
            where:
              l.proposed_id == type(^proposed_id, Needle.ULID) and
                l.agent_id not in type(^ids, {:array, Needle.ULID})
          )
        )

        insert_links(proposed_id, ids)
        {:ok, ids}
      end)
    end
  end

  defp insert_links(_proposed_id, []), do: :ok

  defp insert_links(proposed_id, ids) do
    {_count, _} =
      repo().insert_all(
        @table,
        from(p in Needle.Pointer,
          where: p.id in ^ids,
          select: %{proposed_id: type(^proposed_id, Needle.ULID), agent_id: p.id}
        ),
        on_conflict: :nothing
      )

    :ok
  end

  defp count_agents([]), do: 0

  defp count_agents(ids),
    do: repo().one(from(p in Needle.Pointer, where: p.id in ^ids, select: count()))

  @doc "The agents a proposal or list is proposed to. Costs one query for the ids and one per agent."
  def agents(proposed) do
    from(l in @table,
      where: l.proposed_id == type(^proposed.id, Needle.ULID),
      select: type(l.agent_id, Needle.ULID)
    )
    |> repo().all()
    |> Enum.map(&ValueFlows.Agent.Agents.agent(&1, nil))
    |> Enum.reject(&(is_nil(&1) or match?({:error, _}, &1)))
  end
end
