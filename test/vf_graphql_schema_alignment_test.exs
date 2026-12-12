defmodule Bonfire.ValueFlows.VfGraphqlSchemaAlignmentTest do
  @moduledoc """
  Compares Bonfire's ValueFlows GraphQL SDL with the vf-graphql schema it follows, and both with the spec GraphQL that LinkML generates from ValueFlows' own LinkML schema.

  All comparisons parse GraphQL with Absinthe's own parser. Comments are not in its AST, so markers are read from the raw lines next to each definition's line number.

  Rules for Bonfire's SDL versus vf-graphql:
  - A type or field in both must match: type, nullability, list-ness, argument names and types, input fields and enum values.
  - In Bonfire only: allowed when the line(s) directly above the field or type (skipping its description) hold a `# Bonfire-only` comment (Bonfire's own addition) or a `# vf-graphql-only` comment (in vf-graphql, never in the spec). A marked field may also carry extra arguments. The test output reports the two counts separately.
  - In vf-graphql only: allowed when a `# TODO: Type.field` comment sits inside that type, or `# TODO: Type` anywhere in the Bonfire SDL files for a whole type.
  - Types that vf-graphql does not define are out of scope. The root `Query` and `Mutation` fields are compared, but Bonfire-only root fields never fail.

  Rules for a side (Bonfire, then vf-graphql) versus the spec GraphQL, for the spec's object types and their fields only:
  - (A) a side type or field with no spec counterpart, for types the spec has. A side type the spec lacks is listed by name once. On the Bonfire side a `# Bonfire-only` or `# vf-graphql-only` marker allows it, and so does a listing in `@spec_query_names`, the query names of the spec's query-naming page, or in `@spec_union_types`, the union ranges the vocabulary names.
  - (B) a spec field or type missing on the side. On the Bonfire side a `# TODO: Type.field` (or `# TODO: Type`) marker allows it.
  - (C) a shape mismatch: scalar or object type, single versus list, or a spec `!` the side lacks. List items' non-null-ness is ignored.
  - Stricter than the spec: the side has `!` where the spec has none. Reported, but does not fail on its own.
  - Union ranges: the spec types `hasInput`, `hasOutput` and `planIncludes` as `[String]`, as LinkML cannot express their union ranges. They are listed apart and do not fail.
  - Root types, inputs, connections, edges and responses do not exist in the spec schema, so they are not compared here, and neither are Bonfire's root `Query` and `Mutation` fields.
  - Side API plumbing fields and types are skipped, see the `@plumbing_*` attributes.

  The spec GraphQL file comes from `just test-vf-alignment`, which generates it with `uvx --from linkml gen-graphql` and sets `VF_SPEC_GRAPHQL_PATH`. The clones are read-only inputs. Set `VF_GRAPHQL_PATH` to override the vf-graphql location.
  """
  use ExUnit.Case, async: true

  alias Absinthe.Language, as: L

  @app_root File.cwd!()
  @vf_path System.get_env("VF_GRAPHQL_PATH") || Path.expand("../vf-graphql", @app_root)
  @spec_path System.get_env("VF_SPEC_GRAPHQL_PATH") ||
               Path.join(@app_root, "_build/vf-alignment/valueflows.graphql")

  @moduletag Bonfire.Common.RuntimeConfig.skip_in_ci()

  @vf_missing if File.dir?(@vf_path),
                do: [],
                else: [skip: "vf-graphql clone not found at #{@vf_path} (set VF_GRAPHQL_PATH)"]
  @spec_missing if File.regular?(@spec_path),
                  do: [],
                  else: [
                    skip: "spec GraphQL not found at #{@spec_path}, run `just test-vf-alignment`"
                  ]

  # The SDL files Bonfire's ValueFlows schema loads, as {extension, file}.
  @bonfire_sdl [
    {"bonfire_valueflows_api_schema", "lib/schema.gql"},
    {"bonfire_valueflows_api_schema", "lib/observe.gql"},
    {"bonfire_quantify", "lib/measurement.gql"},
    {"bonfire_geolocate", "lib/geolocation.gql"}
  ]

  # The app schema imports these Bonfire root types into the root Query and Mutation types.
  @root_aliases %{
    "ValueFlowsQuery" => "Query",
    "MeasurementQuery" => "Query",
    "GeolocationQuery" => "Query",
    "ValueFlowsMutation" => "Mutation",
    "MeasurementMutation" => "Mutation",
    "GeolocationMutation" => "Mutation",
    "ValueflowsObserveMutations" => "Mutation"
  }

  @bonfire_marker ~r/^\s*#\s*Bonfire-only/
  @vf_graphql_marker ~r/^\s*#\s*vf-graphql-only/
  @todo_marker ~r/^\s*#\s*TODO:\s*([A-Za-z_]\w*)(?:\.(\w+))?/

  # API plumbing the spec does not model.
  @plumbing_fields ~w(revisionId revision meta)
  # Names: paging info, revision and meta records, root types, sort enum, list ordering, input mirrors of Measure and Duration.
  @plumbing_types ~w(PageInfo RecordMeta Revision Query Mutation Sort IntentsOrder IMeasure IDuration)
  # Suffixes: connection, edge, response, filter, search and order types.
  @plumbing_suffix ~r/(Connection|Edge|Response|FilterParams|SearchParams|OrderBy)$/

  # Spec classes left out of vf-graphql for now, with all their fields and the fields that point to them: no Bonfire use yet, and they can follow in a later release.
  @deferred_classes ~w(EcologicalAgent)

  # Spec fields typed `[String]` only because LinkML cannot express their union ranges.
  @union_range_fields ~w(hasInput hasOutput planIncludes)

  # Fields the spec's query-naming page lists as inverse or other queries, though the vocabulary has no property for them. They count as spec names, so they need no marker.
  # Source: valueflows-website/specification/inverses/index.html, lines 2241-2426 (Agent 2243-2261, Process 2273-2282, EconomicEvent 2294-2295, EconomicResource 2315-2316, Intent 2343, Commitment 2368 and 2372, Claim 2382, ResourceSpecification 2408, ProcessSpecification 2425-2426).
  @agent_query_names ~w(economicEvents commitments intents plans proposals processes inventoriedEconomicResources)
  @spec_query_names %{
    "Agent" => @agent_query_names,
    "Person" => @agent_query_names,
    "Organization" => @agent_query_names,
    "Process" => ~w(unplannedInputs unplannedOutputs workingAgents previous next),
    "EconomicEvent" => ~w(previous next),
    "EconomicResource" => ~w(previous next),
    "Intent" => ~w(satisfiedBy),
    "Commitment" => ~w(fulfilledBy involvedAgents),
    "Claim" => ~w(settledBy),
    "ResourceSpecification" => ~w(conformingResources),
    "ProcessSpecification" => ~w(resourcesCurrentlyAtStage commitmentsRequiringStage)
  }

  # The union types of the spec's union ranges. The vocabulary names them as classes (VF-Release-1-0-0/all_vf.TTL, `vf:HasInputRange` line 253, `vf:HasOutputRange` line 258, `vf:PlanIncludesRange` line 303), but LinkML only has `any_of` lists, so the generated GraphQL has none.
  @spec_union_types ~w(HasInputRange HasOutputRange PlanIncludesRange)

  # GraphQL scalars that carry a spec `String`.
  @string_scalars ~w(String ID URI DateTime Decimal Float Int)

  describe "Bonfire SDL against vf-graphql" do
    @describetag @vf_missing
    # TODO: re-enable when vf-graphql is aligned again; Bonfire is checked against the spec GraphQL meanwhile
    @describetag skip: "vf-graphql set aside, Bonfire follows the spec GraphQL"

    test "types and fields match, or are marked" do
      bonfire = load_sdl(bonfire_files(), &Map.get(@root_aliases, &1, &1))
      vf = load_sdl(vf_files(), & &1)

      failures = compare_sdl(bonfire, vf)

      if failures != [], do: flunk(format_sdl_failures(failures))
    end
  end

  describe "Bonfire SDL against the spec GraphQL" do
    @describetag @spec_missing

    test "types, fields and shapes match the spec, or are marked" do
      spec = load_sdl([@spec_path], & &1)
      bonfire = load_sdl(bonfire_files(), &Map.get(@root_aliases, &1, &1))

      result = compare_spec(:bonfire, bonfire, spec)

      IO.puts("Bonfire SDL: " <> format_marker_counts(marker_counts(bonfire)))

      if failing?(result),
        do:
          flunk(
            format_spec_failures("Bonfire", result) <>
              "\n\n" <> format_marker_counts(marker_counts(bonfire))
          )
    end
  end

  describe "vf-graphql against the spec GraphQL" do
    @describetag @vf_missing
    @describetag @spec_missing
    # TODO: re-enable when vf-graphql is aligned again
    @describetag skip: "vf-graphql set aside, Bonfire follows the spec GraphQL"

    test "types, fields and shapes match the spec" do
      spec = load_sdl([@spec_path], & &1)
      vf = load_sdl(vf_files(), & &1)

      result = compare_spec(:vf, vf, spec)

      if failing?(result), do: flunk(format_spec_failures("vf-graphql", result))
    end
  end

  # ---- files

  defp bonfire_files do
    Enum.map(@bonfire_sdl, fn {ext, file} ->
      [Path.join([@app_root, "extensions", ext, file]), Path.join([@app_root, "deps", ext, file])]
      |> Enum.find(&File.regular?/1)
      |> Kernel.||(flunk("Bonfire SDL file not found: #{ext}/#{file}"))
    end)
  end

  defp vf_files do
    schemas = Path.join(@vf_path, "lib/schemas")

    Enum.sort(
      Path.wildcard(Path.join(schemas, "*.gql")) ++
        Path.wildcard(Path.join(schemas, "bridging/*.gql"))
    )
  end

  defp loc(file, line), do: "#{file}:#{line}"

  # ---- GraphQL SDL loading

  # Returns %{types: %{name => type}, todos: [...], lines: %{file => tuple of lines}}.
  # A type is %{kind, name, defs: [%{file, line, marked?}], members: %{name => member}}.
  # Definitions repeated across files, and `extend` definitions, are merged into one type.
  defp load_sdl(files, rename) do
    Enum.reduce(files, %{types: %{}, todos: [], lines: %{}}, fn file, acc ->
      src = File.read!(file)
      lines = src |> String.split("\n") |> List.to_tuple()

      {:ok, %{input: %L.Document{definitions: defs}}} =
        Absinthe.Phase.Parse.run(%Absinthe.Blueprint{input: src}, [])

      types =
        defs
        |> Enum.map(&definition/1)
        |> Enum.reject(&is_nil/1)
        |> Enum.reduce(acc.types, fn d, types ->
          name = rename.(d.name)

          members =
            Map.new(d.members, fn m ->
              marker = marker(lines, m.line)
              {m.name, Map.merge(m, %{file: file, marker: marker, marked?: marker != nil})}
            end)

          marker = marker(lines, d.line)
          this_def = %{file: file, line: d.line, marker: marker, marked?: marker != nil}

          Map.update(
            types,
            name,
            %{
              kind: d.kind,
              name: name,
              defs: [this_def],
              members: members,
              interfaces: d.interfaces
            },
            fn t ->
              %{
                t
                | defs: t.defs ++ [this_def],
                  members: Map.merge(members, t.members),
                  interfaces: Enum.uniq(t.interfaces ++ d.interfaces)
              }
            end
          )
        end)

      todos =
        lines
        |> Tuple.to_list()
        |> Enum.with_index(1)
        |> Enum.flat_map(fn {l, i} ->
          case Regex.run(@todo_marker, l) do
            [_, type] -> [%{file: file, line: i, type: type, field: nil}]
            [_, type, field] -> [%{file: file, line: i, type: type, field: field}]
            nil -> []
          end
        end)

      %{types: types, todos: acc.todos ++ todos, lines: Map.put(acc.lines, file, lines)}
    end)
  end

  defp definition(%L.TypeExtensionDefinition{definition: d}), do: definition(d)

  defp definition(%L.ObjectTypeDefinition{} = d),
    do: %{
      kind: :type,
      name: d.name,
      line: d.loc.line,
      members: Enum.map(d.fields, &field/1),
      interfaces: Enum.map(d.interfaces, & &1.name)
    }

  defp definition(%L.InterfaceTypeDefinition{} = d),
    do: %{
      kind: :interface,
      name: d.name,
      line: d.loc.line,
      members: Enum.map(d.fields, &field/1),
      interfaces: []
    }

  defp definition(%L.InputObjectTypeDefinition{} = d),
    do: %{
      kind: :input,
      name: d.name,
      line: d.loc.line,
      members: Enum.map(d.fields, &input_value/1),
      interfaces: []
    }

  defp definition(%L.EnumTypeDefinition{} = d),
    do: %{
      kind: :enum,
      name: d.name,
      line: d.loc.line,
      members: Enum.map(d.values, &%{name: &1.value, line: node_line(&1, d), sig: nil}),
      interfaces: []
    }

  defp definition(%L.UnionTypeDefinition{} = d),
    do: %{
      kind: :union,
      name: d.name,
      line: d.loc.line,
      members: Enum.map(d.types, &%{name: &1.name, line: node_line(&1, d), sig: nil}),
      interfaces: []
    }

  # Enum values and union members carry no location in Absinthe's AST, so they take their type's line.
  defp node_line(%{loc: %{line: line}}, _parent) when is_integer(line), do: line
  defp node_line(_node, parent), do: parent.loc.line

  defp definition(%L.ScalarTypeDefinition{} = d),
    do: %{kind: :scalar, name: d.name, line: d.loc.line, members: [], interfaces: []}

  defp definition(_), do: nil

  defp field(%L.FieldDefinition{} = f) do
    args = Map.new(f.arguments, &{&1.name, type_str(&1.type)})
    %{name: f.name, line: f.loc.line, sig: %{type: type_str(f.type), args: args}}
  end

  defp input_value(%L.InputValueDefinition{} = f),
    do: %{name: f.name, line: f.loc.line, sig: %{type: type_str(f.type), args: %{}}}

  defp type_str(%L.NonNullType{type: t}), do: type_str(t) <> "!"
  defp type_str(%L.ListType{type: t}), do: "[" <> type_str(t) <> "]"
  defp type_str(%L.NamedType{name: n}), do: n

  # ---- markers read from the raw lines

  # :bonfire, :vf_graphql, or nil when no marker comment sits directly above the line.
  defp marker(lines, line) do
    comments = comments_above(lines, line - 2, [])

    cond do
      Enum.any?(comments, &Regex.match?(@bonfire_marker, &1)) -> :bonfire
      Enum.any?(comments, &Regex.match?(@vf_graphql_marker, &1)) -> :vf_graphql
      true -> nil
    end
  end

  # How many types and fields of the SDL carry each marker.
  defp marker_counts(sdl) do
    markers =
      Enum.flat_map(Map.values(sdl.types), fn t ->
        Enum.map(t.defs, & &1.marker) ++ Enum.map(Map.values(t.members), & &1.marker)
      end)

    %{
      bonfire: Enum.count(markers, &(&1 == :bonfire)),
      vf_graphql: Enum.count(markers, &(&1 == :vf_graphql))
    }
  end

  defp format_marker_counts(%{bonfire: b, vf_graphql: v}),
    do: "marked Bonfire-only: #{b}, marked vf-graphql-only: #{v}"

  # Walks up from the 0-based index `i`, collecting comment lines and stepping over descriptions.
  defp comments_above(_lines, i, acc) when i < 0, do: acc

  defp comments_above(lines, i, acc) do
    t = lines |> elem(i) |> String.trim()

    cond do
      String.starts_with?(t, "#") -> comments_above(lines, i - 1, [t | acc])
      description_end?(t) -> comments_above(lines, description_start(lines, i) - 1, acc)
      true -> acc
    end
  end

  defp description_end?(t),
    do:
      String.ends_with?(t, ~s(""")) or
        (String.length(t) >= 2 and String.starts_with?(t, ~s(")) and String.ends_with?(t, ~s(")))

  defp description_start(lines, i) do
    t = lines |> elem(i) |> String.trim()

    cond do
      not String.ends_with?(t, ~s(""")) -> i
      String.starts_with?(t, ~s(""")) and String.length(t) >= 6 -> i
      true -> block_open(lines, i - 1)
    end
  end

  defp block_open(_lines, i) when i <= 0, do: 0

  defp block_open(lines, i) do
    if lines |> elem(i) |> String.trim() |> String.starts_with?(~s(""")),
      do: i,
      else: block_open(lines, i - 1)
  end

  # The 1-based last line of the definition that starts on `line`: the first line that is only `}`.
  defp block_end(lines, line) do
    total = tuple_size(lines)

    Enum.find(line..total//1, line, fn l -> lines |> elem(l - 1) |> String.trim() == "}" end)
  end

  # A `# TODO: Type.field` comment inside one of the type's definitions.
  defp todo_covers?(sdl, t, tname, fname) do
    Enum.any?(sdl.todos, fn todo ->
      todo.type == tname and todo.field == fname and
        Enum.any?(t.defs, fn d ->
          d.file == todo.file and todo.line >= d.line and
            todo.line <= block_end(sdl.lines[d.file], d.line)
        end)
    end)
  end

  # ---- Bonfire SDL against vf-graphql

  defp compare_sdl(bonfire, vf) do
    vf_failures =
      Enum.flat_map(Enum.sort(vf.types), fn {name, vt} ->
        case Map.get(bonfire.types, name) do
          nil -> missing_type(name, vt, bonfire)
          bt -> compare_type(name, vt, bt, bonfire)
        end
      end)

    # Bonfire-only members of types vf-graphql defines. Whole Bonfire-only types are out of scope.
    bonfire_failures =
      for {name, vt} <- Enum.sort(vf.types),
          bt = Map.get(bonfire.types, name),
          bt != nil,
          name not in ["Query", "Mutation"],
          not Enum.any?(bt.defs, & &1.marked?),
          {mname, bm} <- Enum.sort(bt.members),
          not Map.has_key?(vt.members, mname),
          not bm.marked? do
        %{
          group: :bonfire_only,
          key: "#{name}.#{mname}",
          detail: "in Bonfire, not in vf-graphql, no `# Bonfire-only` above it",
          bonfire: loc(bm.file, bm.line),
          vf: loc_of_type(vt)
        }
      end

    vf_failures ++ bonfire_failures
  end

  defp missing_type(name, vt, bonfire) do
    cond do
      vt.kind == :scalar and scalar_known?(name) ->
        []

      # stub scalar vf-graphql declares to keep an otherwise empty module valid
      vt.kind == :scalar and String.starts_with?(name, "_vf_") ->
        []

      Enum.any?(bonfire.todos, &(&1.type == name and &1.field == nil)) ->
        []

      true ->
        [
          %{
            group: :vf_only,
            key: name,
            detail: "type `#{vt.kind}` is in vf-graphql, not in Bonfire, no `# TODO: #{name}`",
            vf: loc_of_type(vt)
          }
        ]
    end
  end

  # A scalar that Bonfire's app schema defines in Elixir rather than in the SDL files.
  defp scalar_known?(name) do
    match?(%Absinthe.Type.Scalar{}, Absinthe.Schema.lookup_type(Bonfire.API.GraphQL.Schema, name))
  end

  defp compare_type(name, vt, bt, bonfire) do
    kind_failures =
      if vt.kind == bt.kind,
        do: [],
        else: [
          %{
            group: :mismatch,
            key: name,
            detail: "kind differs: vf-graphql `#{vt.kind}`, Bonfire `#{bt.kind}`",
            bonfire: loc_of_type(bt),
            vf: loc_of_type(vt)
          }
        ]

    member_failures =
      Enum.flat_map(Enum.sort(vt.members), fn {mname, vm} ->
        case Map.get(bt.members, mname) do
          nil -> missing_member(name, mname, vm, bt, bonfire)
          bm -> compare_member(name, mname, vm, bm)
        end
      end)

    kind_failures ++ member_failures
  end

  defp missing_member(tname, mname, vm, bt, bonfire) do
    if todo_covers?(bonfire, bt, tname, mname),
      do: [],
      else: [
        %{
          group: :vf_only,
          key: "#{tname}.#{mname}",
          detail: "in vf-graphql, not in Bonfire, no `# TODO: #{tname}.#{mname}` inside the type",
          bonfire: loc_of_type(bt),
          vf: loc(vm.file, vm.line)
        }
      ]
  end

  defp compare_member(_tname, _mname, %{sig: nil}, _bm), do: []

  defp compare_member(tname, mname, vm, bm) do
    diffs =
      [
        if(vm.sig.type != bm.sig.type,
          do: "type: vf-graphql `#{vm.sig.type}`, Bonfire `#{bm.sig.type}`"
        )
      ] ++
        Enum.flat_map(vm.sig.args, fn {arg, type} ->
          case Map.get(bm.sig.args, arg) do
            nil -> ["argument `#{arg}` missing in Bonfire"]
            ^type -> []
            other -> ["argument `#{arg}`: vf-graphql `#{type}`, Bonfire `#{other}`"]
          end
        end) ++
        if bm.marked?,
          do: [],
          else:
            for(
              {arg, _} <- bm.sig.args,
              not Map.has_key?(vm.sig.args, arg),
              do: "argument `#{arg}` only in Bonfire, field has no `# Bonfire-only`"
            )

    case Enum.reject(diffs, &is_nil/1) do
      [] ->
        []

      diffs ->
        [
          %{
            group: :mismatch,
            key: "#{tname}.#{mname}",
            detail: Enum.join(diffs, "; "),
            bonfire: loc(bm.file, bm.line),
            vf: loc(vm.file, vm.line)
          }
        ]
    end
  end

  defp loc_of_type(%{defs: [%{file: f, line: l} | _]}), do: loc(f, l)

  defp format_sdl_failures(failures) do
    groups = [
      bonfire_only: "In Bonfire, not in vf-graphql, unmarked",
      vf_only: "In vf-graphql, not in Bonfire, no TODO",
      mismatch: "In both, differ"
    ]

    body =
      Enum.map_join(groups, "\n\n", fn {group, title} ->
        items = failures |> Enum.filter(&(&1.group == group)) |> Enum.sort_by(& &1.key)
        "#{title} (#{length(items)})\n" <> Enum.map_join(items, "\n", &format_item/1)
      end)

    "Bonfire's ValueFlows SDL and vf-graphql differ (#{length(failures)}):\n\n" <> body
  end

  defp format_item(i) do
    [
      "  #{i.key}: #{i.detail}",
      i[:bonfire] && "      bonfire:    #{i.bonfire}",
      i[:vf] && "      vf-graphql: #{i.vf}",
      i[:side] && "      side:       #{i.side}",
      i[:spec] && "      spec:       #{i.spec}"
    ]
    |> Enum.filter(& &1)
    |> Enum.join("\n")
  end

  # ---- a side against the spec GraphQL

  # `side_name` is :bonfire (markers allow differences) or :vf (no markers).
  defp compare_spec(side_name, side, spec) do
    spec_objects =
      for {n, %{kind: :type} = t} <- Enum.sort(spec.types), n not in @deferred_classes, do: {n, t}

    type_a =
      for {name, t} <- Enum.sort(side.types),
          t.kind in [:type, :interface, :union, :enum],
          not plumbing_type?(name),
          not Map.has_key?(spec.types, name),
          name not in @spec_union_types,
          not (side_name == :bonfire and Enum.any?(t.defs, & &1.marked?)) do
        %{
          key: name,
          detail: "#{t.kind} has no spec counterpart",
          side: loc_of_type(t)
        }
      end

    per_type =
      for {tname, st} <- spec_objects do
        case Map.get(side.types, tname) do
          nil ->
            missing_spec_type(side_name, side, tname, st)

          t when t.kind in [:type, :interface] ->
            compare_spec_type(side_name, side, spec, tname, st, t)

          t ->
            %{a: [], b: [], c: [kind_item(tname, st, t)], stricter: [], union: []}
        end
      end

    merge = fn group -> per_type |> Enum.flat_map(& &1[group]) |> Enum.sort_by(& &1.key) end

    %{
      a: type_a ++ merge.(:a),
      b: merge.(:b),
      c: merge.(:c),
      stricter: merge.(:stricter),
      union: merge.(:union)
    }
  end

  defp missing_spec_type(side_name, side, tname, st) do
    covered? =
      side_name == :bonfire and Enum.any?(side.todos, &(&1.type == tname and &1.field == nil))

    b =
      if covered?,
        do: [],
        else: [
          %{
            key: tname,
            detail: "spec type is missing on the side (#{map_size(st.members)} fields)",
            spec: "spec type #{tname}"
          }
        ]

    %{a: [], b: b, c: [], stricter: [], union: []}
  end

  defp kind_item(tname, st, t) do
    %{
      key: tname,
      detail: "spec `#{st.kind}`, side `#{t.kind}`",
      side: loc_of_type(t),
      spec: "spec type #{tname}"
    }
  end

  defp compare_spec_type(side_name, side, spec, tname, st, t) do
    members = all_members(side.types, t)
    type_marked? = side_name == :bonfire and Enum.any?(t.defs, & &1.marked?)

    a =
      for {fname, m} <- Enum.sort(t.members),
          fname not in @plumbing_fields,
          not Map.has_key?(st.members, fname),
          not type_marked?,
          fname not in Map.get(@spec_query_names, tname, []),
          not (side_name == :bonfire and m.marked?) do
        %{
          key: "#{tname}.#{fname}",
          detail: "no spec field, side `#{m.sig.type}`",
          side: loc(m.file, m.line),
          spec: "spec type #{tname}"
        }
      end

    b =
      for {fname, sm} <- Enum.sort(st.members),
          fname not in @union_range_fields,
          not deferred_field?(sm),
          not Map.has_key?(members, fname),
          not (side_name == :bonfire and todo_covers?(side, t, tname, fname)) do
        %{
          key: "#{tname}.#{fname}",
          detail: "spec field `#{sm.sig.type}` is missing on the side",
          side: loc_of_type(t),
          spec: "spec type #{tname}"
        }
      end

    shared =
      for {fname, sm} <- Enum.sort(st.members),
          fname not in @union_range_fields,
          not deferred_field?(sm),
          m = Map.get(members, fname),
          m != nil,
          do: {fname, sm, m}

    c =
      for {fname, sm, m} <- shared,
          diff <- shape_diffs(side.types, spec.types, sm.sig.type, m.sig.type) do
        %{
          key: "#{tname}.#{fname}",
          detail: diff,
          side: loc(m.file, m.line),
          spec: "spec type #{tname}"
        }
      end

    stricter =
      for {fname, sm, m} <- shared,
          String.ends_with?(m.sig.type, "!") and not String.ends_with?(sm.sig.type, "!") do
        %{
          key: "#{tname}.#{fname}",
          detail: "side `#{m.sig.type}`, spec `#{sm.sig.type}`",
          side: loc(m.file, m.line),
          spec: "spec type #{tname}"
        }
      end

    union =
      for {fname, sm} <- Enum.sort(st.members), fname in @union_range_fields do
        case Map.get(members, fname) do
          nil ->
            %{
              key: "#{tname}.#{fname}",
              detail: "spec `#{sm.sig.type}`, missing on the side",
              side: loc_of_type(t),
              spec: "spec type #{tname}"
            }

          m ->
            %{
              key: "#{tname}.#{fname}",
              detail: "spec `#{sm.sig.type}`, side `#{m.sig.type}`",
              side: loc(m.file, m.line),
              spec: "spec type #{tname}"
            }
        end
      end

    %{a: a, b: b, c: c, stricter: stricter, union: union}
  end

  defp deferred_field?(spec_member), do: shape(spec_member.sig.type).base in @deferred_classes

  # The type's own members plus those of the interfaces it implements.
  defp all_members(types, t) do
    Enum.reduce(t.interfaces, t.members, fn i, acc ->
      case Map.get(types, i) do
        nil -> acc
        it -> Map.merge(it.members, acc)
      end
    end)
  end

  defp plumbing_type?(name),
    do: name in @plumbing_types or Regex.match?(@plumbing_suffix, name)

  defp shape(type) do
    [base] = Regex.run(~r/[A-Za-z_]\w*/, type)
    connection? = String.ends_with?(base, "Connection")

    %{
      base: if(connection?, do: String.replace_suffix(base, "Connection", ""), else: base),
      list?: connection? or String.starts_with?(type, "["),
      non_null?: String.ends_with?(type, "!")
    }
  end

  defp shape_diffs(side_types, spec_types, spec_type, side_type) do
    sp = shape(spec_type)
    sd = shape(side_type)

    [
      if(sp.list? != sd.list?,
        do:
          "spec #{if sp.list?, do: "list", else: "single"} `#{spec_type}`, side #{if sd.list?, do: "list", else: "single"} `#{side_type}`"
      ),
      if(not base_ok?(side_types, spec_types, sp.base, sd.base),
        do: "type: spec `#{spec_type}`, side `#{side_type}`"
      ),
      if(sp.non_null? and not sd.non_null?,
        do: "spec requires `!`: spec `#{spec_type}`, side `#{side_type}`"
      )
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp base_ok?(side_types, spec_types, spec_base, side_base) do
    cond do
      spec_base == side_base ->
        true

      # the spec's own catch-all scalar
      spec_base == "Any" ->
        true

      match?(%{kind: :enum}, Map.get(spec_types, spec_base)) ->
        side_base == "String"

      spec_base == "String" ->
        side_base in @string_scalars or match?(%{kind: :enum}, Map.get(side_types, side_base))

      spec_base in ~w(Integer Int) ->
        side_base in ~w(Int Decimal)

      spec_base == "Float" ->
        side_base in ~w(Float Decimal)

      spec_base == "Agent" and side_base in ~w(Person Organization Agent) ->
        true

      true ->
        spec_base in graphql_members(side_types, side_base)
    end
  end

  # The type itself, the members of a union, the object types implementing an interface.
  defp graphql_members(types, base) do
    case Map.get(types, base) do
      %{kind: :union, members: ms} -> [base | Map.keys(ms)]
      %{kind: :interface} -> [base | for({n, %{interfaces: i}} <- types, base in i, do: n)]
      _ -> [base]
    end
  end

  defp failing?(result), do: Enum.any?([:a, :b, :c], &(result[&1] != []))

  defp format_spec_failures(side_label, result) do
    titles = [
      a: "(A) in #{side_label}, no spec counterpart",
      b: "(B) spec field or type missing in #{side_label}",
      c: "(C) shape differs: type, single versus list, or spec `!` missing",
      stricter: "Stricter than the spec: `!` in #{side_label}, none in the spec (does not fail)",
      union: "Union ranges, see the plan (does not fail)"
    ]

    total = Enum.sum(for g <- [:a, :b, :c], do: length(result[g]))

    body =
      Enum.map_join(titles, "\n\n", fn {group, title} ->
        items = Map.fetch!(result, group)
        "#{title} (#{length(items)})\n" <> Enum.map_join(items, "\n", &format_item/1)
      end)

    "#{side_label} and the spec GraphQL differ (#{total}):\n\n" <> body
  end
end
