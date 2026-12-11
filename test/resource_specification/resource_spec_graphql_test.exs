defmodule ValueFlows.Knowledge.ResourceSpecification.GraphQLTest do
  use Bonfire.ValueFlows.DataCase, async: true

  import Bonfire.Common.Simulation, only: [some: 2]

  import ValueFlows.Simulate
  import ValueFlows.Test.Faking

  alias ValueFlows.Knowledge.ResourceSpecification.ResourceSpecifications

  @debug false
  @schema Bonfire.API.GraphQL.Schema

  describe "resourceSpecification" do
    test "fetches a resource specification by ID" do
      user = fake_agent!()
      spec = fake_resource_specification!(user)

      q = resource_specification_query()
      conn = user_conn(user)

      assert fetched = grumble_post_key(q, conn, :resource_specification, %{id: spec.id})

      assert_resource_specification(fetched)
    end

    @tag :skip
    test "fetches a nested resource specification by ID (via Absinthe.run)" do
      user = fake_agent!()
      spec = fake_resource_specification!(user)

      assert queried =
               Bonfire.API.GraphQL.QueryHelper.run_query_id(
                 spec.id,
                 @schema,
                 :resource_specification,
                 4,
                 nil,
                 @debug
               )

      assert_resource_specification(queried)
    end

    test "fails if has been deleted" do
      user = fake_agent!()
      spec = fake_resource_specification!(user)

      q = resource_specification_query()
      conn = user_conn(user)
      assert {:ok, spec} = ResourceSpecifications.soft_delete(spec)

      assert [
               %{
                 "code" => "not_found",
                 "path" => ["resourceSpecification"],
                 "status" => 404
               }
             ] = grumble_post_errors(q, conn, %{id: spec.id})
    end
  end

  describe "resourceSpecifications connection" do
    test "pages through the resource specifications that are not deleted, and counts them" do
      user = fake_agent!()
      specs = some(5, fn -> fake_resource_specification!(user) end)
      # deleted
      some(2, fn ->
        spec = fake_resource_specification!(user)
        {:ok, spec} = ResourceSpecifications.soft_delete(spec)
        spec
      end)

      assert_connection_paging(
        user_conn(user),
        "resourceSpecifications",
        Enum.map(specs, & &1.id)
      )
    end

    test "the old resourceSpecificationsPages field is gone" do
      assert_old_field_gone(
        user_conn(fake_agent!()),
        "resourceSpecifications",
        "resourceSpecificationsPages"
      )
    end
  end

  describe "createResourceSpecification" do
    test "create a new resource specification" do
      user = fake_agent!()
      q = create_resource_specification_mutation()
      conn = user_conn(user)
      vars = %{resource_specification: resource_specification_input()}

      assert spec =
               grumble_post_key(q, conn, :create_resource_specification, vars)[
                 "resourceSpecification"
               ]

      assert_resource_specification(spec)
    end

    test "creates a new resource specification with a url image" do
      user = fake_agent!()

      q = create_resource_specification_mutation(fields: [:image])
      conn = user_conn(user)

      vars = %{
        resource_specification:
          resource_specification_input(%{
            "image" => "https://via.placeholder.com/150.png"
          })
      }

      assert spec =
               grumble_post_key(q, conn, :create_resource_specification, vars)[
                 "resourceSpecification"
               ]

      assert_resource_specification(spec)

      assert spec["image"] |> String.split_at(-4) |> elem(1) == ".png"
    end

    test "creates a new resource specification with an imageList, read back in creation order" do
      user = fake_agent!()
      [first, second] = urls = unique_image_urls(2)

      q = create_resource_specification_mutation(fields: [:image_list])

      vars = %{
        resource_specification: resource_specification_input(%{"imageList" => urls})
      }

      assert spec =
               grumble_post_key(q, user_conn(user), :create_resource_specification, vars)[
                 "resourceSpecification"
               ]

      assert [^first, ^second] = spec["imageList"]
    end

    test "a resource specification with no imageList reads an empty list" do
      user = fake_agent!()
      spec = fake_resource_specification!(user)

      q = resource_specification_query(fields: [:image_list])

      assert fetched =
               grumble_post_key(q, user_conn(user), :resource_specification, %{id: spec.id})

      assert fetched["imageList"] == []
    end

    # test "create a new resource specification with a scope" do
    #   user = fake_agent!()
    #   parent = fake_agent!()

    #   q = create_resource_specification_mutation()
    #   conn = user_conn(user)
    #   vars = %{resource_specification: resource_specification_input(%{"inScopeOf" => parent.id})}
    #   assert spec = grumble_post_key(q, conn, :create_resource_specification, vars)["resourceSpecification"]
    #   assert_resource_specification(spec)
    # end
  end

  describe "updateResourceSpecification" do
    test "update an existing resource specification" do
      user = fake_agent!()
      spec = fake_resource_specification!(user)

      q = update_resource_specification_mutation()
      conn = user_conn(user)

      vars = %{
        resource_specification: resource_specification_input(%{"id" => spec.id})
      }

      assert spec =
               grumble_post_key(q, conn, :update_resource_specification, vars)[
                 "resourceSpecification"
               ]

      assert_resource_specification(spec)
    end

    test "an update replaces the imageList, and leaves it when not given" do
      user = fake_agent!()
      conn = user_conn(user)
      [first, second] = unique_image_urls(2)
      [third] = unique_image_urls(1)
      spec = fake_resource_specification!(user)

      q = update_resource_specification_mutation(fields: [:image_list])

      update = fn attrs ->
        grumble_post_key(
          q,
          conn,
          :update_resource_specification,
          %{resource_specification: resource_specification_input(Map.put(attrs, "id", spec.id))}
        )["resourceSpecification"]
      end

      assert %{"imageList" => [^first, ^second]} = update.(%{"imageList" => [first, second]})
      assert %{"imageList" => [^third]} = update.(%{"imageList" => [third]})
      assert %{"imageList" => [^third]} = update.(%{})
    end

    test "fail if has been deleted" do
      user = fake_agent!()
      spec = fake_resource_specification!(user)

      q = update_resource_specification_mutation()
      conn = user_conn(user)

      vars = %{
        resource_specification: resource_specification_input(%{"id" => spec.id})
      }

      assert {:ok, _spec} = ResourceSpecifications.soft_delete(spec)

      assert [
               %{
                 "code" => "not_found",
                 "path" => ["updateResourceSpecification"],
                 "status" => 404
               }
             ] = grumble_post_errors(q, conn, vars)
    end
  end

  describe "substitutable" do
    test "is false when not given, and the value it was created with otherwise" do
      user = fake_agent!()
      conn = user_conn(user)
      q = create_resource_specification_mutation(fields: [:substitutable])

      assert default =
               grumble_post_key(
                 q,
                 conn,
                 :create_resource_specification,
                 %{resource_specification: resource_specification_input()}
               )["resourceSpecification"]

      assert default["substitutable"] == false

      assert created =
               grumble_post_key(
                 q,
                 conn,
                 :create_resource_specification,
                 %{
                   resource_specification:
                     resource_specification_input(%{"substitutable" => true})
                 }
               )["resourceSpecification"]

      assert created["substitutable"] == true

      assert fetched =
               grumble_post_key(
                 resource_specification_query(fields: [:substitutable]),
                 conn,
                 :resource_specification,
                 %{id: created["id"]}
               )

      assert fetched["substitutable"] == true
    end

    test "an update changes it, and leaves it when not given" do
      user = fake_agent!()
      conn = user_conn(user)
      spec = fake_resource_specification!(user, %{substitutable: true})
      q = update_resource_specification_mutation(fields: [:substitutable])

      assert updated =
               grumble_post_key(
                 q,
                 conn,
                 :update_resource_specification,
                 %{resource_specification: %{"id" => spec.id, "note" => "a new note"}}
               )["resourceSpecification"]

      assert updated["substitutable"] == true

      assert updated =
               grumble_post_key(
                 q,
                 conn,
                 :update_resource_specification,
                 %{resource_specification: %{"id" => spec.id, "substitutable" => false}}
               )["resourceSpecification"]

      assert updated["substitutable"] == false
    end
  end

  describe "defaultUnitOfEffort" do
    test "can be set on create, changed on update, and left when not given" do
      user = fake_agent!()
      conn = user_conn(user)
      unit = maybe_fake_unit(user)
      other = maybe_fake_unit(user)

      q =
        create_resource_specification_mutation(fields: [default_unit_of_effort: [:id]])

      assert created =
               grumble_post_key(
                 q,
                 conn,
                 :create_resource_specification,
                 %{
                   resource_specification:
                     resource_specification_input(%{"defaultUnitOfEffort" => unit.id})
                 }
               )["resourceSpecification"]

      assert created["defaultUnitOfEffort"]["id"] == unit.id

      assert updated =
               grumble_post_key(
                 update_resource_specification_mutation(fields: [default_unit_of_effort: [:id]]),
                 conn,
                 :update_resource_specification,
                 %{
                   resource_specification: %{
                     "id" => created["id"],
                     "defaultUnitOfEffort" => other.id
                   }
                 }
               )["resourceSpecification"]

      assert updated["defaultUnitOfEffort"]["id"] == other.id

      assert updated =
               grumble_post_key(
                 update_resource_specification_mutation(fields: [default_unit_of_effort: [:id]]),
                 conn,
                 :update_resource_specification,
                 %{resource_specification: %{"id" => created["id"], "note" => "a new note"}}
               )["resourceSpecification"]

      assert updated["defaultUnitOfEffort"]["id"] == other.id
    end
  end

  describe "defaultUnitOfResource" do
    test "can be set on create, changed on update, and left when not given" do
      user = fake_agent!()
      conn = user_conn(user)
      unit = maybe_fake_unit(user)
      other = maybe_fake_unit(user)

      q =
        create_resource_specification_mutation(fields: [default_unit_of_resource: [:id]])

      assert created =
               grumble_post_key(
                 q,
                 conn,
                 :create_resource_specification,
                 %{
                   resource_specification:
                     resource_specification_input(%{"defaultUnitOfResource" => unit.id})
                 }
               )["resourceSpecification"]

      assert created["defaultUnitOfResource"]["id"] == unit.id

      assert fetched =
               grumble_post_key(
                 resource_specification_query(fields: [default_unit_of_resource: [:id]]),
                 conn,
                 :resource_specification,
                 %{id: created["id"]}
               )

      assert fetched["defaultUnitOfResource"]["id"] == unit.id

      assert updated =
               grumble_post_key(
                 update_resource_specification_mutation(
                   fields: [default_unit_of_resource: [:id]]
                 ),
                 conn,
                 :update_resource_specification,
                 %{
                   resource_specification: %{
                     "id" => created["id"],
                     "defaultUnitOfResource" => other.id
                   }
                 }
               )["resourceSpecification"]

      assert updated["defaultUnitOfResource"]["id"] == other.id

      assert updated =
               grumble_post_key(
                 update_resource_specification_mutation(
                   fields: [default_unit_of_resource: [:id]]
                 ),
                 conn,
                 :update_resource_specification,
                 %{resource_specification: %{"id" => created["id"], "note" => "a new note"}}
               )["resourceSpecification"]

      assert updated["defaultUnitOfResource"]["id"] == other.id
    end
  end

  describe "mediumOfExchange" do
    test "is false when not given, and the value it was created with otherwise" do
      user = fake_agent!()
      conn = user_conn(user)
      q = create_resource_specification_mutation(fields: [:medium_of_exchange])

      assert default =
               grumble_post_key(
                 q,
                 conn,
                 :create_resource_specification,
                 %{resource_specification: resource_specification_input()}
               )["resourceSpecification"]

      assert default["mediumOfExchange"] == false

      assert created =
               grumble_post_key(
                 q,
                 conn,
                 :create_resource_specification,
                 %{
                   resource_specification:
                     resource_specification_input(%{"mediumOfExchange" => true})
                 }
               )["resourceSpecification"]

      assert created["mediumOfExchange"] == true

      assert fetched =
               grumble_post_key(
                 resource_specification_query(fields: [:medium_of_exchange]),
                 conn,
                 :resource_specification,
                 %{id: created["id"]}
               )

      assert fetched["mediumOfExchange"] == true
    end

    test "an update changes it, and leaves it when not given" do
      user = fake_agent!()
      conn = user_conn(user)
      spec = fake_resource_specification!(user, %{medium_of_exchange: true})
      q = update_resource_specification_mutation(fields: [:medium_of_exchange])

      assert updated =
               grumble_post_key(
                 q,
                 conn,
                 :update_resource_specification,
                 %{resource_specification: %{"id" => spec.id, "note" => "a new note"}}
               )["resourceSpecification"]

      assert updated["mediumOfExchange"] == true

      assert updated =
               grumble_post_key(
                 q,
                 conn,
                 :update_resource_specification,
                 %{resource_specification: %{"id" => spec.id, "mediumOfExchange" => false}}
               )["resourceSpecification"]

      assert updated["mediumOfExchange"] == false
    end
  end

  describe "deleteResourceSpecification" do
    test "deletes an existing resource specification" do
      user = fake_agent!()
      spec = fake_resource_specification!(user)

      q = delete_resource_specification_mutation()
      conn = user_conn(user)

      assert grumble_post_key(q, conn, :delete_resource_specification, %{
               "id" => spec.id
             })
    end
  end
end
