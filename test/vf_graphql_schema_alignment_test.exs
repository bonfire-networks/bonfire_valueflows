defmodule Bonfire.ValueFlows.VfGraphqlSchemaAlignmentTest do
  @moduledoc """
  Compares Bonfire's ValueFlows GraphQL SDL with the vf-graphql schema it follows, and vf-graphql with the ValueFlows spec vocabulary.

  Both comparisons parse GraphQL with Absinthe's own parser. Comments are not in its AST, so markers are read from the raw lines next to each definition's line number.

  Rules for Bonfire's SDL versus vf-graphql:
  - A type or field in both must match: type, nullability, list-ness, argument names and types, input fields and enum values.
  - In Bonfire only: allowed when the line(s) directly above the field or type (skipping its description) hold a `# Bonfire-only` comment. A marked field may also carry extra arguments.
  - In vf-graphql only: allowed when a `# TODO: Type.field` comment sits inside that type, or `# TODO: Type` anywhere in the Bonfire SDL files for a whole type.
  - Types that vf-graphql does not define are out of scope. The root `Query` and `Mutation` fields are compared, but Bonfire-only root fields never fail.

  Rules for vf-graphql versus the spec:
  - (A) a vf-graphql type or field with no spec term.
  - (B) a spec property missing from the vf-graphql type of its domain.
  - (C) a different range type, or single versus list.
  - API plumbing the spec does not model is skipped, see the `@plumbing_*` attributes.

  Both clones are read-only inputs. Set `VF_GRAPHQL_PATH` and `VF_SPEC_TTL_PATH` to override their locations.
  """
  use ExUnit.Case, async: true

  alias Absinthe.Language, as: L

  @app_root File.cwd!()
  @vf_path System.get_env("VF_GRAPHQL_PATH") || Path.expand("../vf-graphql", @app_root)
  @ttl_path System.get_env("VF_SPEC_TTL_PATH") ||
              Path.expand("../../valueflows-website/assets/all_vf.TTL", @app_root)

  @moduletag Bonfire.Common.RuntimeConfig.skip_in_ci()

  @vf_missing if File.dir?(@vf_path),
                do: [],
                else: [skip: "vf-graphql clone not found at #{@vf_path} (set VF_GRAPHQL_PATH)"]
  @ttl_missing if File.regular?(@ttl_path),
                 do: [],
                 else: [skip: "spec TTL not found at #{@ttl_path} (set VF_SPEC_TTL_PATH)"]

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
  @todo_marker ~r/^\s*#\s*TODO:\s*([A-Za-z_]\w*)(?:\.(\w+))?/

  # API plumbing the spec does not model.
  @plumbing_fields ~w(id revisionId revision meta)
  # Names: paging info, revision and meta records, root types, sort enum, list ordering, input mirrors of Measure and Duration.
  @plumbing_types ~w(PageInfo RecordMeta Revision Query Mutation Sort IntentsOrder IMeasure IDuration)
  # Suffixes: connection, edge, response, filter, search and order types.
  @plumbing_suffix ~r/(Connection|Edge|Response|FilterParams|SearchParams|OrderBy)$/
  @param_suffix ~r/(Create|Update)Params$/
  # Spec classes left out of vf-graphql for now, with all their properties: no Bonfire use yet, and they can follow in a later release.
  @deferred_classes ~w(Recipe EcologicalAgent)

  @vf_ns "https://w3id.org/valueflows/ont/vf#"
  @owl_class "http://www.w3.org/2002/07/owl#Class"
  @property_types [
    "http://www.w3.org/2002/07/owl#ObjectProperty",
    "http://www.w3.org/2002/07/owl#DatatypeProperty",
    "http://www.w3.org/1999/02/22-rdf-syntax-ns#Property"
  ]
  @rdf_nil "http://www.w3.org/1999/02/22-rdf-syntax-ns#nil"

  # Spec datatype ranges and the GraphQL scalars that carry them.
  @datatype_scalars %{
    "string" => ~w(String ID URI),
    "langString" => ~w(String),
    "Literal" => ~w(String),
    "dateTime" => ~w(DateTime),
    "dateTimeStamp" => ~w(DateTime),
    "date" => ~w(DateTime),
    "numericUnion" => ~w(Decimal Float Int),
    "decimal" => ~w(Decimal Float),
    "double" => ~w(Float Decimal),
    "float" => ~w(Float Decimal),
    "integer" => ~w(Int Decimal),
    "nonNegativeInteger" => ~w(Int Decimal),
    "int" => ~w(Int),
    "boolean" => ~w(Boolean),
    "anyURI" => ~w(URI String)
  }

  describe "Bonfire SDL against vf-graphql" do
    @describetag @vf_missing

    test "types and fields match, or are marked" do
      bonfire = load_sdl(bonfire_files(), &Map.get(@root_aliases, &1, &1))
      vf = load_sdl(vf_files(), & &1)

      failures = compare_sdl(bonfire, vf)

      if failures != [], do: flunk(format_sdl_failures(failures))
    end
  end

  describe "spec TTL reader" do
    @describetag @ttl_missing

    test "reads three real terms" do
      spec = load_spec(@ttl_path)

      # a property with a union domain, a single-value cardinality and an object range
      quantity = spec.props["resourceQuantity"]
      assert quantity.single?
      assert quantity.ranges |> Enum.map(&local/1) == ["Measure"]

      assert Enum.sort(quantity.domains) ==
               Enum.sort(~w(EconomicEvent Commitment Intent RecipeFlow Claim))

      assert quantity.line == line_of(@ttl_path, "vf:resourceQuantity")

      # a property with an inverse and a single domain
      has_input = spec.props["hasInput"]
      assert has_input.inverse_of == ["inputOf"]
      assert has_input.domains == ["Process"]
      refute has_input.single?

      # a class with a parent class
      assert "Person" in spec.classes
      assert spec.sub["Person"] == ["Agent"]
    end
  end

  describe "vf-graphql against the ValueFlows spec" do
    @describetag @vf_missing
    @describetag @ttl_missing

    test "types, fields and shapes match the spec terms" do
      spec = load_spec(@ttl_path)
      vf = load_sdl(vf_files(), & &1)

      result = compare_spec(spec, vf)

      if Enum.any?(result, fn {_group, items} -> items != [] end),
        do: flunk(format_spec_failures(result))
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

  defp line_of(file, prefix) do
    file
    |> File.stream!()
    |> Stream.with_index(1)
    |> Enum.find_value(fn {l, i} ->
      if Regex.match?(~r/^#{Regex.escape(prefix)}(\s|$)/, l), do: i
    end)
  end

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
              {m.name, Map.merge(m, %{file: file, marked?: marked?(lines, m.line)})}
            end)

          this_def = %{file: file, line: d.line, marked?: marked?(lines, d.line)}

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

  defp marked?(lines, line) do
    lines
    |> comments_above(line - 2, [])
    |> Enum.any?(&Regex.match?(@bonfire_marker, &1))
  end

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
    covered? =
      Enum.any?(bonfire.todos, fn t ->
        t.type == tname and t.field == mname and
          Enum.any?(bt.defs, fn d ->
            d.file == t.file and t.line >= d.line and
              t.line <= block_end(bonfire.lines[d.file], d.line)
          end)
      end)

    if covered?,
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
      i[:ttl] && "      spec TTL:   #{i.ttl}"
    ]
    |> Enum.filter(& &1)
    |> Enum.join("\n")
  end

  # ---- Turtle spec loading

  # Returns %{classes: MapSet of class names, props: %{name => prop}, sub: %{class => [parents]}, class_lines: %{name => line}}.
  defp load_spec(path) do
    {:ok, graph} = RDF.Turtle.read_file(path)

    by =
      graph
      |> RDF.Graph.triples()
      |> Enum.reduce(%{}, fn {s, p, o}, acc ->
        Map.update(acc, term(s), %{local(term(p)) => [term(o)]}, fn m ->
          Map.update(m, local(term(p)), [term(o)], &[term(o) | &1])
        end)
      end)

    lines = subject_lines(path)

    vf_subjects =
      for {s, d} <- by, is_binary(s), String.starts_with?(s, @vf_ns), do: {s, d}

    classes =
      for {s, d} <- vf_subjects,
          @owl_class in Map.get(d, "type", []),
          not Map.has_key?(d, "unionOf"),
          do: local(s)

    props =
      for {s, d} <- vf_subjects,
          Enum.any?(Map.get(d, "type", []), &(&1 in @property_types)),
          into: %{} do
        name = local(s)

        {name,
         %{
           name: name,
           line: Map.get(lines, name),
           domains: d |> Map.get("domain", []) |> Enum.flat_map(&expand(by, &1)) |> vf_locals(),
           ranges: d |> Map.get("range", []) |> Enum.flat_map(&expand(by, &1)),
           single?: 1 in Map.get(d, "maxCardinality", []),
           inverse_of: d |> Map.get("inverseOf", []) |> vf_locals()
         }}
      end

    sub =
      for {s, d} <- vf_subjects, local(s) in classes, into: %{} do
        {local(s), d |> Map.get("subClassOf", []) |> vf_locals()}
      end

    individual_classes =
      for {s, d} <- by,
          is_binary(s),
          String.starts_with?(s, @vf_ns),
          "http://www.w3.org/2002/07/owl#NamedIndividual" in Map.get(d, "type", []),
          c <- vf_locals(Map.get(d, "type", [])),
          uniq: true,
          do: c

    %{
      classes: classes,
      props: props,
      sub: sub,
      class_lines: lines,
      individual_classes: individual_classes
    }
  end

  defp term(%RDF.IRI{value: v}), do: v
  defp term(%RDF.BlankNode{value: v}), do: {:blank, to_string(v)}
  defp term(%RDF.Literal{} = l), do: RDF.Literal.value(l)

  defp local(iri) when is_binary(iri), do: iri |> String.split(["#", "/"]) |> List.last()

  defp vf_locals(iris),
    do: for(i <- iris, is_binary(i), String.starts_with?(i, @vf_ns), do: local(i))

  # A union class `owl:unionOf (a b c)` expands to its members.
  defp expand(by, node) do
    case by |> Map.get(node, %{}) |> Map.get("unionOf") do
      [list | _] -> list_items(by, list)
      _ -> [node]
    end
  end

  defp list_items(_by, @rdf_nil), do: []

  defp list_items(by, node) do
    d = Map.fetch!(by, node)
    [first | _] = d["first"]
    [rest | _] = d["rest"]
    [first | list_items(by, rest)]
  end

  # The first line of each `vf:name` subject block.
  defp subject_lines(path) do
    path
    |> File.stream!()
    |> Stream.with_index(1)
    |> Enum.reduce(%{}, fn {l, i}, acc ->
      case Regex.run(~r/^vf:([A-Za-z0-9_]+)(\s|$)/, l) do
        [_, name | _] -> Map.put_new(acc, name, i)
        nil -> acc
      end
    end)
  end

  # ---- vf-graphql against the spec

  defp compare_spec(spec, vf) do
    types = vf.types

    gql_objects =
      for {n, t} <- types, t.kind in [:type, :interface], not plumbing_type?(n), do: {n, t}

    type_a =
      for {name, t} <- Enum.sort(types),
          t.kind in [:type, :interface, :union, :enum, :input],
          not plumbing_type?(name),
          not Regex.match?(@param_suffix, name),
          name not in spec.classes do
        %{
          key: name,
          detail: "#{t.kind} has no spec class `vf:#{name}`",
          vf: loc_of_type(t)
        }
      end

    {field_a, shape_c} =
      gql_objects
      |> Enum.sort()
      |> Enum.filter(fn {n, _} -> n in spec.classes end)
      |> Enum.flat_map(fn {tname, t} ->
        closure = closure(spec, types, tname)

        t.members
        |> Enum.sort()
        |> Enum.reject(fn {f, _} -> f in @plumbing_fields end)
        |> Enum.map(fn {f, m} -> field_vs_spec(spec, types, tname, f, m, closure) end)
      end)
      |> Enum.reduce({[], []}, fn
        {:a, i}, {a, c} -> {[i | a], c}
        {:c, i}, {a, c} -> {a, c ++ i}
        :ok, acc -> acc
      end)

    param_c = param_shapes(spec, types)

    {missing_types, missing_fields} = spec_properties_missing(spec, types)

    %{
      a: type_a ++ Enum.sort_by(field_a, & &1.key),
      b: missing_types ++ missing_fields,
      c: Enum.sort_by(shape_c ++ param_c, & &1.key)
    }
    |> Enum.map(fn {g, items} -> {g, items} end)
  end

  defp plumbing_type?(name),
    do: name in @plumbing_types or Regex.match?(@plumbing_suffix, name)

  # The class itself, its spec ancestors, the GraphQL interfaces it implements and their ancestors.
  defp closure(spec, types, tname) do
    interfaces = types |> Map.get(tname, %{interfaces: []}) |> Map.get(:interfaces)

    [tname | interfaces]
    |> Enum.flat_map(&[&1 | ancestors(spec, &1)])
    |> Enum.uniq()
  end

  defp ancestors(spec, class, seen \\ []) do
    Enum.reduce(Map.get(spec.sub, class, []), seen, fn p, acc ->
      if p in acc, do: acc, else: ancestors(spec, p, acc ++ [p])
    end)
  end

  defp field_vs_spec(spec, types, tname, fname, m, closure) do
    case Map.get(spec.props, fname) do
      nil ->
        {:a,
         %{
           key: "#{tname}.#{fname}",
           detail: "no spec property `vf:#{fname}`",
           vf: loc(m.file, m.line)
         }}

      prop ->
        if Enum.any?(prop.domains, &(&1 in closure)) do
          case shape_diffs(spec, types, prop, m) do
            [] ->
              :ok

            diffs ->
              {:c,
               Enum.map(
                 diffs,
                 &%{
                   key: "#{tname}.#{fname}",
                   detail: &1,
                   vf: loc(m.file, m.line),
                   ttl: ttl_loc(prop)
                 }
               )}
          end
        else
          {:a,
           %{
             key: "#{tname}.#{fname}",
             detail:
               "spec property `vf:#{fname}` has domain #{Enum.join(prop.domains, ", ")}, not `#{tname}`",
             vf: loc(m.file, m.line),
             ttl: ttl_loc(prop)
           }}
        end
    end
  end

  defp shape_diffs(spec, types, prop, m) do
    type = m.sig.type
    [base] = Regex.run(~r/[A-Za-z_]\w*/, type)
    list? = String.contains?(type, "[") or String.ends_with?(base, "Connection")

    range_diff =
      if prop.ranges == [] or range_ok?(spec, types, base, prop.ranges),
        do: [],
        else: ["range: spec #{Enum.map_join(prop.ranges, " | ", &local/1)}, vf-graphql `#{type}`"]

    card_diff =
      cond do
        # without a maximum cardinality of 1 the spec accepts a single value or a list
        prop.single? and list? -> ["spec is single valued, vf-graphql is a list `#{type}`"]
        true -> []
      end

    range_diff ++ card_diff
  end

  defp range_ok?(spec, types, base, ranges) do
    Enum.any?(ranges, fn iri ->
      r = local(iri)

      # a class whose values are named individuals in the spec is carried as a string or an enum
      named_values? =
        r in spec.individual_classes and
          (base == "String" or match?(%{kind: :enum}, Map.get(types, base)))

      base == r or named_values? or base in Map.get(@datatype_scalars, r, []) or
        Enum.any?(graphql_members(types, base), fn g ->
          g == r or r in ancestors(spec, g) or g in ancestors(spec, r)
        end)
    end)
  end

  # The type itself, the members of a union, the object types implementing an interface.
  defp graphql_members(types, base) do
    case Map.get(types, base) do
      %{kind: :union, members: ms} -> [base | Map.keys(ms)]
      %{kind: :interface} -> [base | for({n, %{interfaces: i}} <- types, base in i, do: n)]
      _ -> [base]
    end
  end

  # Create and update params that name a spec property of their class: only single versus list is checked.
  defp param_shapes(spec, types) do
    for {pname, t} <- Enum.sort(types),
        t.kind == :input,
        [_, base] <- [Regex.run(~r/^(.*)(?:Create|Update)Params$/, pname)],
        base in spec.classes,
        {fname, m} <- Enum.sort(t.members),
        fname not in @plumbing_fields,
        prop = Map.get(spec.props, fname),
        prop != nil,
        Enum.any?(prop.domains, &(&1 in closure(spec, types, base))),
        prop.single? and String.contains?(m.sig.type, "[") do
      %{
        key: "#{pname}.#{fname}",
        detail: "spec is single valued, param is a list `#{m.sig.type}`",
        vf: loc(m.file, m.line),
        ttl: ttl_loc(prop)
      }
    end
  end

  # Spec properties absent from the vf-graphql type of their domain, and domain classes that have no type at all.
  defp spec_properties_missing(spec, types) do
    by_domain =
      for {_, prop} <- Enum.sort(spec.props), d <- prop.domains, reduce: %{} do
        acc -> Map.update(acc, d, [prop], &(&1 ++ [prop]))
      end

    by_domain
    |> Enum.sort()
    |> Enum.reject(fn {d, _props} -> d in @deferred_classes end)
    |> Enum.reduce({[], []}, fn {d, props}, {mt, mf} ->
      case Map.get(types, d) do
        %{kind: kind} = t when kind in [:type, :interface] ->
          present = t.members |> Map.keys() |> MapSet.new()

          present =
            Enum.reduce(t.interfaces, present, fn i, acc ->
              case Map.get(types, i) do
                nil -> acc
                it -> MapSet.union(acc, MapSet.new(Map.keys(it.members)))
              end
            end)

          missing =
            for p <- props, p.name not in present and p.name not in @plumbing_fields do
              %{
                key: "#{d}.#{p.name}",
                detail: "spec property `vf:#{p.name}` is missing from the vf-graphql type",
                vf: loc_of_type(t),
                ttl: ttl_loc(p)
              }
            end

          {mt, mf ++ missing}

        _ ->
          item = %{
            key: d,
            detail:
              "no vf-graphql type for the domain class (spec properties: #{Enum.map_join(props, ", ", & &1.name)})",
            ttl: loc(@ttl_path, Map.get(spec.class_lines, d))
          }

          {mt ++ [item], mf}
      end
    end)
  end

  defp ttl_loc(prop), do: loc(@ttl_path, prop.line)

  defp format_spec_failures(result) do
    titles = [
      a: "(A) in vf-graphql, no spec term",
      b: "(B) spec property missing from the vf-graphql type of its domain",
      c: "(C) shape differs: range type, or single versus list"
    ]

    total = result |> Enum.map(fn {_, i} -> length(i) end) |> Enum.sum()

    body =
      Enum.map_join(titles, "\n\n", fn {group, title} ->
        items = result |> Keyword.get(group, [])
        "#{title} (#{length(items)})\n" <> Enum.map_join(items, "\n", &format_item/1)
      end)

    "vf-graphql and the ValueFlows spec differ (#{total}):\n\n" <> body
  end
end
