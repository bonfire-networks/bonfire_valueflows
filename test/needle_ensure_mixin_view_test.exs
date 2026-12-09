defmodule Bonfire.ValueFlows.NeedleEnsureMixinViewTest do
  use Bonfire.ValueFlows.DataCase, async: false

  @moduletag :backend

  alias Bonfire.Common.Repo

  @table "test_emv_table"
  @view "test_emv_table_view"
  @mixin "test_emv_mixin"
  @mixins [{@mixin, ["has_beginning", "has_end"], required: true}]
  @begin "2030-01-01 10:00:00+00"
  @finish "2031-02-02 12:30:00+00"
  @id "01890000-0000-7000-8000-000000000001"

  defmodule EnsureView do
    use Ecto.Migration

    def up do
      Needle.Migration.ensure_mixin_view(
        "test_emv_table",
        "test_emv_table_view",
        [{"test_emv_mixin", ["has_beginning", "has_end"], required: true}]
      )
    end
  end

  setup do
    Repo.query!(
      ~s[create table "#{@mixin}" (id uuid primary key, has_beginning timestamptz, has_end timestamptz)]
    )

    :ok
  end

  # in this process, as the migrator runs a migration in another one, which cannot use the test's sandboxed connection
  defp run_migration do
    Ecto.Migration.Runner.run(
      Repo,
      Repo.config(),
      20_990_101_000_000,
      EnsureView,
      :forward,
      :up,
      :up,
      log: false
    )
  end

  defp rows(sql), do: Repo.query!(sql).rows

  defp view_columns,
    do:
      rows(
        "select column_name from information_schema.columns where table_name = '#{@view}' and table_schema = current_schema() order by ordinal_position"
      )
      |> List.flatten()

  defp table_columns,
    do:
      rows(
        "select column_name from information_schema.columns where table_name = '#{@table}' and table_schema = current_schema()"
      )
      |> List.flatten()

  defp ts(sql_text), do: Repo.query!("select '#{sql_text}'::timestamptz").rows |> hd() |> hd()

  test "a table that still has the columns and no view: they move into the mixin and the view has each once" do
    Repo.query!(
      ~s[create table "#{@table}" (id uuid primary key, name text, has_beginning timestamptz, has_end timestamptz)]
    )

    Repo.query!(
      ~s[insert into "#{@table}" (id, name, has_beginning, has_end) values ('#{@id}'::uuid, 'a', '#{@begin}', '#{@finish}')]
    )

    run_migration()

    refute "has_beginning" in table_columns()
    refute "has_end" in table_columns()
    assert ["id", "name", "has_beginning", "has_end"] == view_columns()

    assert [[ts(@begin), ts(@finish)]] ==
             rows(~s[select has_beginning, has_end from "#{@mixin}" where id = '#{@id}'::uuid])

    assert [["a", ts(@begin), ts(@finish)]] ==
             rows(~s[select name, has_beginning, has_end from "#{@view}"])
  end

  test "one column already moved and a view without the other: only the one left moves, the moved value stays" do
    Repo.query!(
      ~s[create table "#{@table}" (id uuid primary key, name text, has_end timestamptz)]
    )

    Repo.query!(
      ~s[insert into "#{@table}" (id, name, has_end) values ('#{@id}'::uuid, 'a', '#{@finish}')]
    )

    Repo.query!(
      ~s[insert into "#{@mixin}" (id, has_beginning) values ('#{@id}'::uuid, '#{@begin}')]
    )

    Repo.query!(
      ~s[create view "#{@view}" as select t.id, t.name, t.has_end, m.has_beginning from "#{@table}" t join "#{@mixin}" m on m.id = t.id]
    )

    run_migration()

    refute "has_end" in table_columns()
    assert ["id", "name", "has_beginning", "has_end"] == view_columns()

    assert [["a", ts(@begin), ts(@finish)]] ==
             rows(~s[select name, has_beginning, has_end from "#{@view}"])
  end

  test "a table already moved: the view is made again, with the same columns and data" do
    Repo.query!(~s[create table "#{@table}" (id uuid primary key, name text)])
    Repo.query!(~s[insert into "#{@table}" (id, name) values ('#{@id}'::uuid, 'a')])

    Repo.query!(
      ~s[insert into "#{@mixin}" (id, has_beginning, has_end) values ('#{@id}'::uuid, '#{@begin}', '#{@finish}')]
    )

    Repo.query!(
      ~s[create view "#{@view}" as select t.*, m.has_beginning, m.has_end from "#{@table}" t join "#{@mixin}" m on m.id = t.id]
    )

    run_migration()

    assert ["id", "name", "has_beginning", "has_end"] == view_columns()

    assert [["a", ts(@begin), ts(@finish)]] ==
             rows(~s[select name, has_beginning, has_end from "#{@view}"])
  end
end
