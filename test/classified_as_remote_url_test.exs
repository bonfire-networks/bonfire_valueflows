defmodule ValueFlows.ClassifiedAsRemoteUrlTest do
  # a classification URL that is not an object here is fetched as a web page and tagged as a link Media: the page is served by a global mock, as the preview is fetched from processes the test does not own, so this file can't run async
  use Bonfire.ValueFlows.DataCase, async: false

  @moduletag :backend

  import Bonfire.Common.Simulation
  import ValueFlows.Simulate, except: [fake_agent!: 0, fake_agent!: 1, fake_agent!: 2]
  import ValueFlows.Test.Faking

  alias ValueFlows.EconomicEvent.EconomicEvents

  # a non-public boundary classifies the acting user as local or remote, which needs the user's `character: [:peered]` loaded by whoever binds the user, as the API does
  defp fake_agent!, do: repo().preload(ValueFlows.Simulate.fake_agent!(), character: [:peered])

  setup do
    # Faviconic fetches with Req, which Tesla.Mock does not intercept: answer its requests here so no test reaches the network
    Process.put(:req_adapter, fn request -> {request, Req.Response.new(status: 404)} end)

    Tesla.Mock.mock_global(fn env ->
      %Tesla.Env{
        env
        | status: 200,
          headers: [{"content-type", "text/html"}],
          body: "<html><head><title>A page</title></head><body></body></html>"
      }
    end)

    :ok
  end

  # a page of a host that is not a real one, as the preview tests have
  defp page_url, do: "https://pages.example.test/page/#{System.unique_integer([:positive])}"

  test "a classification URL whose fetch fails is still tagged, as a link Media without a preview" do
    user = fake_agent!()
    url = page_url()

    Tesla.Mock.mock_global(fn _ -> %Tesla.Env{status: 500, body: ""} end)

    q = create_intent_mutation(fields: [:resource_classified_as])
    vars = %{intent: intent_input(%{"resourceClassifiedAs" => [url]})}

    assert intent = grumble_post_key(q, user_conn(user), :create_intent, vars)["intent"]
    assert intent["resourceClassifiedAs"] == [url]
    assert {:ok, [%{path: ^url}]} = Bonfire.Files.Media.many(path: url)
  end

  test "create an intent with URIs as classification" do
    user = fake_agent!()
    tags = some(1..5, &page_url/0)

    q = create_intent_mutation(fields: [:resource_classified_as])
    vars = %{intent: intent_input(%{"resourceClassifiedAs" => tags})}

    assert intent = grumble_post_key(q, user_conn(user), :create_intent, vars)["intent"]

    assert_intent(intent)
    assert intent["resourceClassifiedAs"] == tags
  end

  test "the same classification URL on two intents reuses one link Media" do
    user = fake_agent!()
    url = page_url()

    q = create_intent_mutation(fields: [:resource_classified_as])
    vars = %{intent: intent_input(%{"resourceClassifiedAs" => [url]})}

    for _ <- 1..2 do
      assert intent = grumble_post_key(q, user_conn(user), :create_intent, vars)["intent"]
      assert intent["resourceClassifiedAs"] == [url]
    end

    assert {:ok, [%{path: ^url}]} = Bonfire.Files.Media.many(path: url)
  end

  test "can create an economic event with URI in resource_classified_as" do
    user = fake_agent!()
    attrs = %{resource_classified_as: some(1..5, &page_url/0)}

    assert {:ok, %{economic_event: event}} = EconomicEvents.create(user, economic_event(attrs))

    assert_economic_event(event)
    assert event.resource_classified_as == attrs.resource_classified_as
  end

  test "creates a recipe process with classification URLs, reads them back and updates them" do
    user = fake_agent!()
    urls = some(1..3, &page_url/0)
    new_urls = some(1..2, &page_url/0)

    assert %{"data" => %{"createRecipeProcess" => %{"recipeProcess" => created}}} =
             post(
               user,
               """
               mutation test($recipeProcess: RecipeProcessCreateParams) {
                 createRecipeProcess(recipeProcess: $recipeProcess) { recipeProcess { id processClassifiedAs } }
               }
               """,
               %{recipeProcess: %{name: "Bake", processClassifiedAs: urls}}
             )

    assert Enum.sort(created["processClassifiedAs"]) == Enum.sort(urls)

    read = "query test($id: ID) { recipeProcess(id: $id) { id processClassifiedAs } }"

    assert %{"data" => %{"recipeProcess" => read_back}} = post(user, read, %{id: created["id"]})
    assert Enum.sort(read_back["processClassifiedAs"]) == Enum.sort(urls)

    assert %{"data" => %{"updateRecipeProcess" => %{"recipeProcess" => updated}}} =
             post(
               user,
               """
               mutation test($recipeProcess: RecipeProcessUpdateParams) {
                 updateRecipeProcess(recipeProcess: $recipeProcess) { recipeProcess { id processClassifiedAs } }
               }
               """,
               %{recipeProcess: %{id: created["id"], processClassifiedAs: new_urls}}
             )

    assert Enum.sort(updated["processClassifiedAs"]) == Enum.sort(new_urls)

    assert %{"data" => %{"recipeProcess" => read_back}} = post(user, read, %{id: created["id"]})
    assert Enum.sort(read_back["processClassifiedAs"]) == Enum.sort(new_urls)
  end

  defp post(user, query, variables),
    do: gql_post_200(user_conn(user), %{query: query, variables: variables})
end
