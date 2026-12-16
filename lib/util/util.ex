# SPDX-License-Identifier: AGPL-3.0-only
defmodule ValueFlows.Util do
  use Bonfire.Common.Utils
  import Bonfire.Common.Config, only: [repo: 0]

  import Untangle

  @doc """
  Applies a query step that touches the location tables of `bonfire_geolocate` (the join, its filters and its preload, all together) only when `Bonfire.Geolocate.Geolocation` is enabled, and otherwise returns the query as it was.

  Skipping the join alone is not enough, since a `where` or `preload` that uses its binding would fail next, so wrap the whole step. Limitation: the query then runs without the step, so a location filter widens the result instead of narrowing it. For other optional extensions, check `Bonfire.Common.Extend.module_enabled?/2` the same way.
  """
  def with_location(q, fun) when is_function(fun, 1) do
    if Bonfire.Common.Extend.module_enabled?(Bonfire.Geolocate.Geolocation), do: fun.(q), else: q
  end

  def common_filters(q, unknown_filter) do
    error(unknown_filter, "Unknown query filter, skipping")
    q
  end

  @doc """
  The subject to hand to core (boundaries, feeds, federation) for an agent: the user or organisation struct that `ValueFlows.Agent.Agents.character_to_agent/1` keeps under `:user`, since core refuses the agent map itself. It preloads nothing: whoever binds the acting user loads its `character: [:peered]`, once, and core raises if that was missed.
  """

  # real callers pass the acting user as a struct; only the test fake handed agent maps here
  # def as_subject(%_{} = subject), do: subject
  # def as_subject(%{user: %_{} = user}), do: user
  # def as_subject(other), do: other

  def can?(current_user, verb \\ :update, object) do
    # TODO check also based on the scope / context / user's organisation etc?
    user_id = uid(current_user)

    # Bonfire.Boundaries.can?(as_subject(current_user), verb, object)) do
    if not is_nil(user_id) and
         (e(object, :creator_id, nil) == user_id or
            e(object, :provider_id, nil) == user_id or
            Bonfire.Boundaries.can?(current_user, verb, object)) do
      :ok
    else
      {:error, :not_permitted}
    end
  end

  @doc "Runs the `upload:` function of an update's options, if any, on its attributes and merges what it returns in. Updates call it only after their permission check, so a caller who may not update stores no file."
  def apply_upload(attrs, opts) do
    case opts[:upload] do
      upload when is_function(upload, 1) ->
        with {:ok, uploads} <- upload.(attrs), do: {:ok, Map.merge(attrs, uploads)}

      _ ->
        {:ok, attrs}
    end
  end

  def publish(creator, verb, thing, opts \\ [])

  def publish(nil, _verb, thing, opts) do
    warn("VF - No creator for object so we can't publish it")

    # make visible
    prepare_opts_and_maybe_set_boundaries(
      creator_or_provider(thing),
      thing,
      opts
    )

    {:ok, nil}
  end

  def publish(creator, verb, thing, opts) do
    # a non-public boundary makes feed fan-out classify the creator, and the thing's creator, as local or remote, which needs their peered info: load it here, once, only when missing
    creator = repo().maybe_preload(creator, character: [:peered])
    thing = maybe_preload_creator_peered(thing)

    # creator = as_subject(creator)
    # this sets permissions & returns recipients in opts to be used for publishing
    opts = prepare_opts_and_maybe_set_boundaries(creator, thing, opts)

    # maybe in reply to
    case opts[:attrs] do
      %{} = attrs ->
        thing
        |> repo().maybe_preload(:replied)
        |> maybe_apply(Bonfire.Social.Threads, :cast, [..., attrs, creator, opts])

      _ ->
        nil
    end

    if module_enabled?(Bonfire.Social.FeedActivities, creator) do
      # add to activity feed + maybe federate
      maybe_apply(Bonfire.Social.FeedActivities, :publish, [creator, verb, thing, opts])
    else
      warn("VF - No integration available to publish activity to feeds")

      ValueFlows.Util.Federation.ap_publish(creator, verb, thing)

      {:ok, nil}
    end
  end

  defp maybe_preload_creator_peered(%schema{} = thing) do
    if function_exported?(schema, :__schema__, 2) and schema.__schema__(:association, :creator),
      do: repo().maybe_preload(thing, creator: [character: [:peered]]),
      else: thing
  end

  defp maybe_preload_creator_peered(thing), do: thing

  def prepare_opts_and_maybe_set_boundaries(creator, thing, opts \\ []) do
    # TODO: make default audience configurable & per object audience selectable by user in API and UI (note: also in `Federation.ap_prepare_activity`)
    # the caller's choice, then the per-type setting (user, then instance, then config), then private
    boundary_preset =
      e(opts, :attrs, :to_boundaries, nil) ||
        default_boundary_preset_for(creator, thing)

    debug(boundary_preset, "boundary_preset")

    to =
      [
        e(thing, :context, nil) || e(thing, :context_id, nil),
        e(thing, :provider, nil) || e(thing, :provider_id, nil),
        e(thing, :receiver, nil) || e(thing, :receiver_id, nil),
        e(thing, :parent_category, nil) || e(thing, :parent_category_id, nil) ||
          e(thing, :tree, :parent, nil) || e(thing, :tree, :parent_id, nil)
      ]
      |> Enums.filter_empty([])

    to_circles =
      Bonfire.Common.Config.get_ext(__MODULE__, :publish_to_default_circles, []) ++
        to

    to_feeds =
      if feeds = maybe_module(Bonfire.Social.Feeds, creator),
        do: feeds.feed_ids(:notifications, to)

    opts =
      opts ++
        [
          boundary: boundary_preset,
          to_circles: to_circles || [],
          to_feeds: to_feeds,
          # TODO: disabled with the rest of ValueFlows' outgoing federation until it is refactored: it makes an edit go through `Bonfire.Social.APActivities.ap_receive`, the fallback for incoming ActivityPub, which cannot classify a local verb with a bare object id
          # activity_json: if(e(opts, :editing, nil), do: true),
          for_module: __MODULE__
        ]

    debug(
      opts,
      "boundaries to set & recipients to include (should include scope, provider, and receiver if any)"
    )

    if !e(opts, :editing, nil) and module_enabled?(Bonfire.Boundaries),
      # the creator is the one acting, and is refused if they may not configure the thing; a caller with no creator passes `skip_boundary_check: true`
      do: Bonfire.Boundaries.set_boundaries(creator, thing, opts)

    opts
  end

  defp default_boundary_preset_for(creator, thing) do
    # the type's preset: the creator's own setting, else the instance's, else the type's config entry, else private (the creator's general default preset for posts is not used)
    # TODO: a settings UI for these per-type defaults (one row per type, showing the config's value as the default); today they can only be set in code
    type_preset =
      if is_struct(thing) do
        Bonfire.Common.Settings.get(
          [thing.__struct__, :default_boundary_preset],
          nil,
          current_user: creator
        )
      end

    # saved settings may come back with atom values
    if not is_nil(type_preset) and maybe_to_string(type_preset) != "",
      do: maybe_to_string(type_preset),
      else: "private"
  end

  def publish(%{creator: creator, creator_id: creator_id, id: _} = thing, :update) do
    # TODO: wrong if edited by admin
    ValueFlows.Util.Federation.ap_publish(creator || creator_id, :update, thing)
  end

  # deprecate
  # def publish(%{creator_id: creator_id, id: thing_id}, :updated) do
  #   publish(%{creator_id: creator_id, id: thing_id}, :update)
  # end
  # passes the thing on whole: a map with only `creator_id` and `id` has no `creator` key, so it skipped the clause above and reached `FeedActivities.publish` with a bare creator id
  def publish(%{creator_id: _, id: _} = thing, :updated), do: publish(thing, :update)

  def publish(%{creator: creator, creator_id: creator_id, id: _} = thing, :delete) do
    # TODO: wrong if edited by admin
    ValueFlows.Util.Federation.ap_publish(creator || creator_id, :delete, thing)
  end

  # deprecate
  # def publish(%{creator_id: creator_id, id: thing_id}, :deleted) do
  #   publish(%{creator_id: creator_id, id: thing_id}, :delete)
  # end
  # passes the thing on whole, as for `:updated` above
  def publish(%{creator_id: _, id: _} = thing, :deleted), do: publish(thing, :delete)

  def publish(thing, verb) do
    publish(creator_or_provider(thing), verb, thing, editing: true)
  end

  # TODO: shadowed by the `publish(thing, verb)` clause above, which matches the same args
  # def publish(%{creator_id: _creator_id}, verb) do
  #   warn("Could not publish (#{verb})")
  #   {:ok, nil}
  # end

  defp creator_or_provider(thing) do
    e(thing, :creator, nil) || e(thing, :provider, nil) || e(thing, :creator_id, nil) ||
      e(thing, :provider_id, nil)
  end

  def attr_get_agent(attrs, field, creator) do
    case Map.get(attrs, field) do
      "me" ->
        uid(creator)

      id_or_uri_or_username when is_binary(id_or_uri_or_username) ->
        uid(id_or_uri_or_username) ||
          if(adapter_utils = maybe_module(Bonfire.Federate.ActivityPub.AdapterUtils),
            do: adapter_utils.get_by_url_ap_id_or_username(id_or_uri_or_username)
          )
          |> uid()

      other ->
        uid(other)
    end
  end

  def search_for_matches(%{name: name, note: note, is_offer: true}) do
    facets = %{index_type: "ValueFlows.Planning.Need"}

    Bonfire.Search.Fuzzy.search_filtered(name, facets) ||
      Bonfire.Search.Fuzzy.search_filtered(note, facets)
  end

  def search_for_matches(%{name: name, note: note, is_need: true}) do
    facets = %{index_type: "ValueFlows.Planning.Offer"}

    Bonfire.Search.Fuzzy.search_filtered(name, facets) ||
      Bonfire.Search.Fuzzy.search_filtered(note, facets)
  end

  def search_for_matches(%{name: name, note: note}) do
    Bonfire.Search.Fuzzy.search(name) || Bonfire.Search.Fuzzy.search(note)
  end

  def index_for_search(object, creator) do
    if module = maybe_module(Bonfire.Search) do
      module.maybe_index(object, nil, creator)
    else
      :ok
    end
  end

  def indexing_format_creator(%{creator_id: id} = obj) when not is_nil(id) do
    repo().maybe_preload(obj,
      creator: [
        :character,
        :profile
        # : [:icon]
      ]
    )
    |> Map.get(:creator)
    |> indexing_format_creator()
  end

  def indexing_format_creator(%Needle.Pointer{} = pointer) do
    Bonfire.Common.Needles.get(pointer) |> indexing_format_creator()
  end

  def indexing_format_creator(%{id: id} = creator) when not is_nil(id) do
    Bonfire.Me.Integration.indexing_format_creator(creator)
  end

  def indexing_format_creator(_) do
    nil
  end

  def indexing_format_tags(obj) do
    if module_enabled?(Bonfire.Tag) do
      repo().maybe_preload(obj, tags: [:profile])
      |> Map.get(:tags, [])
      |> Enum.map(&Bonfire.Tag.indexing_object_format_name/1)
    end
  end

  def maybe_search(search, facets) do
    # TODO: pass current_user in opts for boundaries
    maybe_apply(Bonfire.Search, :search_by_type, [search, facets], fallback_return: nil)
  end

  def image_url(%{icon_id: icon_id} = thing) when not is_nil(icon_id) do
    # debug(thing)
    # debug(icon_id)
    # debug(thing.icon)
    Bonfire.Common.Media.avatar_url(thing)
  end

  def image_url(%{image_id: image_id} = thing) when not is_nil(image_id) do
    # debug(image_url: thing)
    Bonfire.Common.Media.image_url(thing)
  end

  # def image_url(%{icon_id: icon_id} = thing) when not is_nil(icon_id) do
  #   Bonfire.Common.Repo.maybe_preload(thing, icon: [:content_upload, :content_mirror])
  #   # |> debug()
  #   |> Map.get(:icon)
  #   |> content_url_or_path()
  # end

  # def image_url(%{image_id: image_id} = thing) when not is_nil(image_id) do
  #   #debug(thing)
  #   Bonfire.Common.Repo.maybe_preload(thing, image: [:content_upload, :content_mirror])
  #   |> Map.get(:image)
  #   |> content_url_or_path()
  # end

  # def image_url(%{profile: _} = thing) do
  #   Bonfire.Common.Repo.maybe_preload(thing, profile: [image: [:content_upload, :content_mirror], icon: [:content_upload, :content_mirror]])
  #   |> Map.get(:profile)
  #   |> image_url()
  # end

  def image_url(_) do
    nil
  end

  @doc "The URLs of the images attached to `thing` (through the `files` association), in the order the media were made: sorted by the media's id, which is a ULID."
  def image_list_urls(%{id: id}) when is_binary(id),
    do: image_list_urls_by_id([id]) |> Map.get(id, [])

  def image_list_urls(_), do: []

  @doc "The image URLs (see `image_list_urls/1`) of several things in one query, as a map from each thing's id to its URLs in order. A thing with no images is not in the map."
  def image_list_urls_by_id(ids) when is_list(ids) do
    import Ecto.Query, only: [from: 2]

    from(f in Bonfire.Files,
      join: m in assoc(f, :media),
      where: f.id in ^ids,
      order_by: [asc: m.id],
      select: {f.id, m}
    )
    |> repo().all()
    |> Enum.flat_map(fn {id, media} ->
      case Bonfire.Files.ImageUploader.remote_url(media) do
        nil -> []
        url -> [{id, url}]
      end
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  @doc "Makes the images of `thing` the ones at the URLs in `attrs[:image_list]`, replacing any it had. Does nothing when the attributes have no `:image_list`, or when it has URLs and none of them uploads (the images stay and it is logged); an empty list clears them."
  def put_image_list(creator, thing, attrs) do
    case Map.get(attrs, :image_list) do
      urls when is_list(urls) ->
        Bonfire.Files.update_object_media(thing, urls, fn ->
          case upload_image_urls(creator, urls) do
            [] when urls != [] ->
              error(urls, "Keeping the existing images, as none of the image URLs uploaded")
              :keep

            media ->
              media
          end
        end)

      _ ->
        {:ok, thing}
    end
  end

  # one at a time, so the media ids (and so the list's order) follow the order of the URLs; a URL that fails to upload is logged and left out, so the others are still attached
  defp upload_image_urls(creator, urls) do
    Enum.flat_map(urls, fn url ->
      case Bonfire.Files.upload(Bonfire.Files.ImageUploader, creator, url, %{}) do
        {:ok, media} ->
          [media]

        other ->
          warn(other, "Skipping an image URL that failed to upload: #{url}")
          []
      end
    end)
  end

  def content_url_or_path(content) do
    e(
      content,
      :content_upload,
      :path,
      e(content, :content_mirror, :url, nil)
    )
  end

  def handle_changeset_errors(cs, attrs, fn_list) do
    Enum.reduce_while(fn_list, cs, fn cs_handler, cs ->
      case cs_handler.(cs, attrs) do
        {:error, reason} -> {:halt, {:error, reason}}
        cs -> {:cont, cs}
      end
    end)
    |> case do
      {:error, _} = e -> e
      cs -> {:ok, cs}
    end
  end

  def user_schema() do
    # Bonfire.Common.Extend.maybe_schema_or_pointer(Bonfire.Common.Config.get(:user_schema, Bonfire.Data.Identity.User))
    Needle.Pointer
  end

  def org_schema() do
    # Bonfire.Common.Extend.maybe_schema_or_pointer(Bonfire.Common.Config.get(:organisation_schema, user_schema()))
    Needle.Pointer
  end

  def user_or_org_schema() do
    user_schema()
  end

  def image_schema() do
    Bonfire.Common.Extend.maybe_schema_or_pointer(
      Bonfire.Common.Config.get(:files_media_schema, Bonfire.Files.Media)
    )
  end

  def change_measures(changeset, %{} = attrs, measure_fields) do
    # TODO: combine parse_measurement_attrs with this one?

    measures = Map.take(attrs, measure_fields)

    Enum.reduce(measures, changeset, fn {field_name, measure}, c ->
      put_measure(c, field_name, measure)
    end)
  end

  defp put_measure(c, field_name, measure) when is_struct(measure) do
    Ecto.Changeset.put_assoc(c, field_name, measure)
  end

  defp put_measure(c, field_name, _measure) do
    Ecto.Changeset.cast_assoc(c, field_name, with: &Bonfire.Quantify.Measure.validate_changeset/2)
  end

  def parse_measurement_attrs(attrs, user \\ nil) do
    Enum.reduce(attrs, %{}, fn
      {k, %{has_unit: unit} = v}, acc ->
        Map.put(
          acc,
          k,
          with false <- is_uid?(unit),
               {:error, e} <- Bonfire.Quantify.Units.get_or_create(unit, user) do
            error(e)
            raise {:error, "Invalid unit used for quantity"}
          else
            {:ok, %{id: id} = found_or_created_unit} ->
              v
              |> Map.put(:unit, found_or_created_unit)
              |> Map.put(:unit_id, id)
              |> Map.drop([:has_unit])

            _ ->
              Enums.map_key_replace(v, :has_unit, :unit_id)
          end
        )

      {k, v}, acc ->
        Map.put(acc, k, v)
    end)
  end

  # def parse_measurement_attrs(attrs) do
  #   for {k, v} <- attrs, into: %{} do
  #     v =
  #       if is_map(v) and Map.has_key?(v, :has_unit) do
  #         Enums.map_key_replace(v, :has_unit, :unit_id)
  #       else
  #         v
  #       end

  #     {k, v}
  #   end
  # end

  # TODO: configurable
  def default_recurse_limit(), do: 2
  # TODO: configurable
  def max_recurse_limit(), do: 1000

  @doc """
  lookup tag from URL(s), to support vf-graphql mode
  """

  # def try_tag_thing(_user, thing, %{resource_classified_as: urls})
  #     when is_list(urls) and length(urls) > 0 do
  #   # todo: lookup tag by URL
  #   {:ok, thing}
  # end

  def maybe_classification(user, tags) when is_list(tags),
    do: Enum.map(tags, &maybe_classification(user, &1))

  def maybe_classification(user, %{value: tag}),
    do: maybe_classification(user, tag)

  def maybe_classification(user, tag) do
    with {:ok, c} <- Bonfire.Tag.maybe_find_tag(user, tag) do
      c
    end
  end

  def maybe_classification_id(user, tags) when is_list(tags) do
    Enum.map(tags, &maybe_classification_id(user, &1))
  end

  def maybe_classification_id(user, tag) do
    maybe_classification(user, tag) |> e(:id, nil)
  end

  @doc "Tags a thing, as the user may (`:tag` on it, or its creator). With no user, pass `skip_boundary_check: true` in `opts` for a system path, or it is refused. With `replace: true` in `opts` (for an update), the thing's tags become exactly the given ones, so an empty list clears them; given attrs with none of the tag keys set, the tags stay as they are."
  def try_tag_thing(user, thing, attrs_or_tags, opts \\ [])

  def try_tag_thing(user, thing, %{} = attrs, opts) do
    if not is_nil(thing) and module_enabled?(Bonfire.Tag, user) do
      tag_keys = [:tags, :resource_classified_as, :classified_as]

      # `e/3` gives its default for an empty list too, and an empty list sent is what clears the tags
      value = fn key -> Map.get(attrs, key, Map.get(attrs, Atom.to_string(key))) end

      input_tags = Enum.flat_map(tag_keys, &List.wrap(value.(&1)))

      opts =
        if Enum.any?(tag_keys, &(not is_nil(value.(&1)))),
          do: opts,
          else: Keyword.delete(opts, :replace)

      try_tag_thing(user, thing, input_tags, opts)
    else
      {:ok, thing}
    end
  end

  def try_tag_thing(user, thing, tags, opts) when is_list(tags) do
    cond do
      is_nil(thing) or not module_enabled?(Bonfire.Tag, user) ->
        {:ok, thing}

      opts[:replace] == true ->
        replace_tags(user, thing, tags, Keyword.delete(opts, :replace))

      # nothing to tag, so nothing to check
      tags == [] ->
        {:ok, thing}

      true ->
        Bonfire.Tag.maybe_tag(user, thing, tags, true, opts)
    end
  end

  # the thing's tags become exactly the given ones: only those dropped are removed, and only those new are added
  defp replace_tags(user, thing, tags, opts) do
    if opts[:skip_boundary_check] == true or can?(user, :tag, thing) == :ok do
      resolved = tags |> Enum.map(&Bonfire.Tag.resolve_tag(user, &1)) |> Enum.reject(&is_nil/1)
      thing = repo().maybe_preload(thing, :tags)

      with {:ok, _} <- Bonfire.Tag.maybe_update_tags(user, thing, %{tags: resolved}, opts) do
        {:ok, Map.put(thing, :tags, resolved)}
      end
    else
      error(thing, "No permission to tag this")
      {:error, :not_permitted}
    end
  end

  @doc "The URLs a thing is classified as: the canonical URL of each object it is tagged with, and the `path` of each link Media (made for a URL that is not an object)."
  def classification_urls(%{tags: _} = thing) do
    # an actor (a user or category) has its locality under `character`, any other object on itself, and the type of a user's URL depends on its `shared_user`
    tags =
      thing
      |> repo().maybe_preload(tags: [:peered, :shared_user, character: [:peered]])
      |> e(:tags, [])

    # the link Media, in one query, as a pointer does not have its `path`
    paths =
      case tags |> Enum.filter(&link_media?/1) |> Enum.map(& &1.id) do
        [] ->
          %{}

        ids ->
          {:ok, media} = Bonfire.Files.Media.many(id: ids)
          Map.new(media, &{&1.id, &1.path})
      end

    Enum.map(tags, &(paths[&1.id] || Bonfire.Common.URIs.canonical_url(&1)))
  end

  def classification_urls(_), do: nil

  defp link_media?(%{table_id: table_id}),
    do: Needle.Tables.schema(table_id) == {:ok, Bonfire.Files.Media}

  defp link_media?(_), do: false

  def map_values(%{} = map, func) do
    for {k, v} <- map, into: %{}, do: {k, func.(v)}
  end
end
