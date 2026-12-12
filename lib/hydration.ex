if Application.compile_env(:bonfire_api_graphql, :modularity) != :disabled do
  defmodule ValueFlows.Hydration do
    import ValueFlows.Util.GraphQL

    import Bonfire.API.GraphQL,
      only: [parse_cool_scalar: 1, serialize_cool_scalar: 1]

    import Bonfire.API.GraphQL.CommonResolver,
      only: [
        scope_edge: 3,
        current_location_edge: 3,
        # at_location_edge: 3,
        tags_edges: 3
      ]

    alias Bonfire.API.GraphQL.CommonResolver

    def hydrate() do
      agent_fields = %{
        canonical_url: [
          resolve: &CommonResolver.canonical_url_edge/3
        ],
        display_username: [
          resolve: &CommonResolver.display_username_edge/3
        ],
        proposals: [
          resolve: &ValueFlows.Proposal.GraphQL.agent_proposals/3
        ],
        intents: [
          resolve: &ValueFlows.Planning.Intent.GraphQL.agent_intents/3
        ],
        commitments: [
          resolve: &ValueFlows.Planning.Commitment.GraphQL.agent_commitments/3
        ],
        processes: [
          resolve: &ValueFlows.Process.GraphQL.creator_processes/3
        ],
        plans: [
          resolve: &ValueFlows.Plan.GraphQL.agent_plans/3
        ],
        economic_events: [
          resolve: &ValueFlows.EconomicEvent.GraphQL.agent_events/3
        ],
        inventoried_economic_resources: [
          resolve: &ValueFlows.EconomicResource.GraphQL.agent_resources/3
        ]
      }

      %{
        # Type extensions
        uri: [
          parse: &parse_cool_scalar/1,
          serialize: &serialize_cool_scalar/1
        ],
        agent: [
          resolve_type: &__MODULE__.agent_resolve_type/2
        ],
        production_flow_item: [
          resolve_type: &__MODULE__.production_flow_item_resolve_type/2
        ],
        track_trace_item: [
          resolve_type: &__MODULE__.production_flow_item_resolve_type/2
        ],
        accounting_scope: [
          resolve_type: &__MODULE__.resolve_context_type/2
        ],
        has_input_range: [
          resolve_type: &__MODULE__.flow_range_resolve_type/2
        ],
        has_output_range: [
          resolve_type: &__MODULE__.flow_range_resolve_type/2
        ],
        plan_includes_range: [
          resolve_type: &__MODULE__.flow_range_resolve_type/2
        ],
        event_or_commitment: [
          resolve_type: &ValueFlows.Planning.Satisfies.GraphQL.event_or_commitment_resolve_type/2
        ],
        person: agent_fields,
        organization: agent_fields,
        # person: [
        #   is_type_of: &ValueFlows.Agent.GraphQL.person_is_type_of/2
        # ],
        # organization: [
        #   is_type_of: &ValueFlows.Agent.GraphQL.organization_is_type_of/2
        # ],
        # removed: the `ProposedIntent` type, replaced by `Proposal.publishes` and `Proposal.reciprocal`
        # proposed_intent: %{
        #   publishes: [
        #     resolve: &ValueFlows.Proposal.ProposedIntentGraphQL.intent_in_proposal_edge/3
        #   ],
        #   published_in: [
        #     resolve: &ValueFlows.Proposal.ProposedIntentGraphQL.proposal_in_intent_edge/3
        #   ]
        # },
        proposal: %{
          canonical_url: [
            resolve: &CommonResolver.canonical_url_edge/3
          ],
          created: [
            resolve: &ValueFlows.Proposal.GraphQL.fetch_created/3
          ],
          in_scope_of: [
            resolve: &scope_edge/3
          ],
          eligible_location: [
            resolve: &ValueFlows.Proposal.GraphQL.eligible_location_edge/3
          ],
          publishes: [
            resolve: &ValueFlows.Proposal.GraphQL.publishes_edge/3
          ],
          reciprocal: [
            resolve: &ValueFlows.Proposal.GraphQL.reciprocal_edge/3
          ],
          proposed_to: [
            resolve: &ValueFlows.Proposal.GraphQL.proposed_to_edge/3
          ],
          listed_in: [
            resolve: &ValueFlows.Proposal.GraphQL.listed_in_edge/3
          ]
          # creator: [
          #   resolve: &UsersResolver.creator_edge/3
          # ]
        },
        proposal_list: %{
          created: [
            resolve: &ValueFlows.Util.GraphQL.fetch_created/3
          ],
          lists: [
            resolve: &ValueFlows.ProposalList.GraphQL.lists_edge/3
          ],
          proposed_to: [
            resolve: &ValueFlows.Proposal.GraphQL.proposed_to_edge/3
          ]
        },
        # removed: the `ProposedTo` type, replaced by `Proposal.proposedTo`
        # proposed_to: %{
        #   proposed_to: [
        #     resolve: &ValueFlows.Proposal.ProposedToGraphQL.proposed_to_agent/3
        #   ],
        #   fetch_proposed_edge: [
        #     resolve: &ValueFlows.Proposal.ProposedToGraphQL.fetch_proposed_edge/3
        #   ]
        # },
        intent: %{
          canonical_url: [
            resolve: &CommonResolver.canonical_url_edge/3
          ],
          planned_within: [
            resolve: &ValueFlows.Plan.GraphQL.planned_within_edge/3
          ],
          provider: [
            resolve: &fetch_provider_edge/3
          ],
          receiver: [
            resolve: &fetch_receiver_edge/3
          ],
          action: [
            resolve: &ValueFlows.Knowledge.Action.GraphQL.action_edge/3
          ],
          # TODO: `atLocation` is out of the SDL until ValueFlows confirms it keeps it
          # at_location: [
          #   resolve: &at_location_edge/3
          # ],
          in_scope_of: [
            resolve: &scope_edge/3
          ],
          image: [
            resolve: &image_content_url/3
          ],
          image_list: [
            resolve: &image_list_urls/3
          ],
          resource_classified_as: [
            resolve: &fetch_classifications_edge/3
          ],
          tags: [
            resolve: &tags_edges/3
          ],
          published_in: [
            resolve: &ValueFlows.Proposal.GraphQL.published_in_edge/3
          ],
          stage: [
            resolve: &fetch_stage_edge/3
          ],
          resource_conforms_to: [
            resolve: &fetch_resource_conforms_to_edge/3
          ],
          resource_inventoried_as: [
            resolve: &ValueFlows.Planning.Intent.GraphQL.fetch_resource_inventoried_as_edge/3
          ],
          available_quantity: [
            resolve: &available_quantity_edge/3
          ],
          minimum_quantity: [
            resolve: &minimum_quantity_edge/3
          ],
          resource_quantity: [
            resolve: &resource_quantity_edge/3
          ],
          effort_quantity: [
            resolve: &effort_quantity_edge/3
          ],
          input_of: [
            resolve: &ValueFlows.Planning.Intent.GraphQL.fetch_input_of_edge/3
          ],
          output_of: [
            resolve: &ValueFlows.Planning.Intent.GraphQL.fetch_output_of_edge/3
          ],
          satisfied_by: [
            resolve: &ValueFlows.Planning.Satisfies.GraphQL.fetch_satisfied_by_edge/3
          ]
        },
        agreement: %{
          created: [
            resolve: &ValueFlows.Util.GraphQL.fetch_created/3
          ],
          stipulates: [
            resolve: &ValueFlows.Agreement.GraphQL.stipulates_edge/3
          ],
          stipulates_reciprocal: [
            resolve: &ValueFlows.Agreement.GraphQL.stipulates_reciprocal_edge/3
          ],
          realizes: [
            resolve: &ValueFlows.Agreement.GraphQL.realizes_edge/3
          ],
          realizes_reciprocal: [
            resolve: &ValueFlows.Agreement.GraphQL.realizes_reciprocal_edge/3
          ],
          bundled_in: [
            resolve: &ValueFlows.AgreementBundle.GraphQL.bundled_in_edge/3
          ]
        },
        agreement_bundle: %{
          created: [
            resolve: &ValueFlows.Util.GraphQL.fetch_created/3
          ],
          bundles: [
            resolve: &ValueFlows.AgreementBundle.GraphQL.bundles_edge/3
          ]
        },
        plan: %{
          created: [
            resolve: &ValueFlows.Util.GraphQL.fetch_created/3
          ],
          in_scope_of: [
            resolve: &scope_edge/3
          ],
          processes: [
            resolve: &ValueFlows.Plan.GraphQL.processes_edge/3
          ],
          non_process_commitments: [
            resolve: &ValueFlows.Plan.GraphQL.non_process_commitments_edge/3
          ],
          intents: [
            resolve: &ValueFlows.Plan.GraphQL.intents_edge/3
          ],
          independent_demands: [
            resolve: &ValueFlows.Plan.GraphQL.independent_demands_edge/3
          ],
          has_independent_demand: [
            resolve: &ValueFlows.Plan.GraphQL.independent_demands_edge/3
          ],
          plan_includes: [
            resolve: &ValueFlows.Plan.GraphQL.plan_includes_edge/3
          ]
        },
        recipe: %{
          primary_output: [
            resolve: &ValueFlows.Recipe.GraphQL.primary_output_edge/3
          ],
          recipe_includes: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_includes_edge/3
          ]
        },
        recipe_process: %{
          has_duration: [
            resolve: &ValueFlows.Recipe.GraphQL.has_duration_edge/3
          ],
          process_conforms_to: [
            resolve: &ValueFlows.Recipe.GraphQL.process_conforms_to_edge/3
          ],
          process_classified_as: [
            resolve: &fetch_classifications_edge/3
          ],
          image: [
            resolve: &image_content_url/3
          ],
          has_recipe_input: [
            resolve: &ValueFlows.Recipe.GraphQL.has_recipe_input_edge/3
          ],
          has_recipe_output: [
            resolve: &ValueFlows.Recipe.GraphQL.has_recipe_output_edge/3
          ]
        },
        recipe_flow: %{
          action: [
            resolve: &ValueFlows.Knowledge.Action.GraphQL.action_edge/3
          ],
          resource_quantity: [
            resolve: &resource_quantity_edge/3
          ],
          effort_quantity: [
            resolve: &effort_quantity_edge/3
          ],
          resource_conforms_to: [
            resolve: &fetch_resource_conforms_to_edge/3
          ],
          stage: [
            resolve: &fetch_stage_edge/3
          ],
          recipe_input_of: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_input_of_edge/3
          ],
          recipe_output_of: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_output_of_edge/3
          ],
          recipe_clause_of: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_clause_of_edge/3
          ],
          recipe_reciprocal_clause_of: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_reciprocal_clause_of_edge/3
          ]
        },
        recipe_exchange: %{
          recipe_stipulates: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_stipulates_edge/3
          ],
          recipe_stipulates_reciprocal: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_stipulates_reciprocal_edge/3
          ]
        },
        commitment: %{
          planned_within: [
            resolve: &ValueFlows.Plan.GraphQL.planned_within_edge/3
          ],
          independent_demand_of: [
            resolve: &ValueFlows.Plan.GraphQL.independent_demand_of_edge/3
          ],
          action: [
            resolve: &ValueFlows.Knowledge.Action.GraphQL.action_edge/3
          ],
          input_of: [
            resolve: &ValueFlows.Planning.Commitment.GraphQL.fetch_input_of_edge/3
          ],
          output_of: [
            resolve: &ValueFlows.Planning.Commitment.GraphQL.fetch_output_of_edge/3
          ],
          provider: [
            resolve: &fetch_provider_edge/3
          ],
          receiver: [
            resolve: &fetch_receiver_edge/3
          ],
          resource_conforms_to: [
            resolve: &fetch_resource_conforms_to_edge/3
          ],
          resource_inventoried_as: [
            resolve: &ValueFlows.Planning.Commitment.GraphQL.fetch_resource_inventoried_as_edge/3
          ],
          stage: [
            resolve: &fetch_stage_edge/3
          ],
          resource_quantity: [
            resolve: &resource_quantity_edge/3
          ],
          effort_quantity: [
            resolve: &effort_quantity_edge/3
          ],
          created: [
            resolve: &ValueFlows.Util.GraphQL.fetch_created/3
          ],
          in_scope_of: [
            resolve: &scope_edge/3
          ],
          # TODO: `atLocation` is out of the SDL until ValueFlows confirms it keeps it
          # at_location: [
          #   resolve: &at_location_edge/3
          # ],
          tags: [
            resolve: &tags_edges/3
          ],
          satisfies: [
            resolve: &ValueFlows.Planning.Satisfies.GraphQL.fetch_satisfies_edge/3
          ],
          fulfilled_by: [
            resolve: &ValueFlows.Planning.Fulfills.GraphQL.fetch_fulfilled_by_edge/3
          ],
          clause_of: [
            resolve: &ValueFlows.Agreement.GraphQL.clause_of_edge/3
          ],
          reciprocal_clause_of: [
            resolve: &ValueFlows.Agreement.GraphQL.reciprocal_clause_of_edge/3
          ]
        },
        claim: %{
          action: [
            resolve: &ValueFlows.Knowledge.Action.GraphQL.action_edge/3
          ],
          provider: [
            resolve: &fetch_provider_edge/3
          ],
          receiver: [
            resolve: &fetch_receiver_edge/3
          ],
          resource_quantity: [
            resolve: &resource_quantity_edge/3
          ],
          effort_quantity: [
            resolve: &effort_quantity_edge/3
          ],
          resource_conforms_to: [
            resolve: &fetch_resource_conforms_to_edge/3
          ],
          triggered_by: [
            resolve: &ValueFlows.Claim.GraphQL.fetch_triggered_by_edge/3
          ],
          settled_by: [
            resolve: &ValueFlows.Claim.Settles.GraphQL.fetch_settled_by_edge/3
          ],
          in_scope_of: [
            resolve: &scope_edge/3
          ]
          # creator: [
          #   resolve: &UsersResolver.creator_edge/3
          # ]
        },
        economic_event: %{
          satisfies: [
            resolve: &ValueFlows.Planning.Satisfies.GraphQL.fetch_satisfies_edge/3
          ],
          fulfills: [
            resolve: &ValueFlows.Planning.Fulfills.GraphQL.fetch_fulfills_edge/3
          ],
          settles: [
            resolve: &ValueFlows.Claim.Settles.GraphQL.fetch_settles_edge/3
          ],
          realization_of: [
            resolve: &ValueFlows.Agreement.GraphQL.realization_of_edge/3
          ],
          reciprocal_realization_of: [
            resolve: &ValueFlows.Agreement.GraphQL.reciprocal_realization_of_edge/3
          ],
          canonical_url: [
            resolve: &CommonResolver.canonical_url_edge/3
          ],
          provider: [
            resolve: &fetch_provider_edge/3
          ],
          receiver: [
            resolve: &fetch_receiver_edge/3
          ],
          action: [
            resolve: &ValueFlows.Knowledge.Action.GraphQL.action_edge/3
          ],
          resource_conforms_to: [
            resolve: &fetch_resource_conforms_to_edge/3
          ],
          resource_quantity: [
            resolve: &resource_quantity_edge/3
          ],
          effort_quantity: [
            resolve: &effort_quantity_edge/3
          ],
          in_scope_of: [
            resolve: &scope_edge/3
          ],
          input_of: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.fetch_input_of_edge/3
          ],
          output_of: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.fetch_output_of_edge/3
          ],
          resource_inventoried_as: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.fetch_resource_inventoried_as_edge/3
          ],
          to_resource_inventoried_as: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.fetch_to_resource_inventoried_as_edge/3
          ],
          resource_classified_as: [
            resolve: &fetch_classifications_edge/3
          ],
          # TODO: `atLocation` is out of the SDL until ValueFlows confirms it keeps it
          # at_location: [
          #   resolve: &at_location_edge/3
          # ],
          to_location: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.fetch_to_location_edge/3
          ],
          # `triggeredBy` is on Claim only, not on events
          # triggered_by: [
          #   resolve: &ValueFlows.EconomicEvent.GraphQL.fetch_triggered_by_edge/3
          # ],
          corrects: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.fetch_corrects_edge/3
          ],
          created: [
            resolve: &ValueFlows.Util.GraphQL.fetch_created/3
          ],
          tags: [
            resolve: &tags_edges/3
          ],
          trace: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.trace/3
          ],
          track: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.track/3
          ],
          previous: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.previous/3
          ],
          next: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.next/3
          ]
        },
        economic_resource: %{
          canonical_url: [
            resolve: &CommonResolver.canonical_url_edge/3
          ],
          state: [
            resolve: &ValueFlows.EconomicResource.GraphQL.fetch_state_edge/3
          ],
          stage: [
            resolve: &fetch_stage_edge/3
          ],
          in_scope_of: [
            resolve: &scope_edge/3
          ],
          classified_as: [
            resolve: &fetch_classifications_edge/3
          ],
          current_location: [
            resolve: &current_location_edge/3
          ],
          image: [
            resolve: &image_content_url/3
          ],
          image_list: [
            resolve: &image_list_urls/3
          ],
          available_quantity: [
            resolve: &available_quantity_edge/3
          ],
          accounting_quantity: [
            resolve: &accounting_quantity_edge/3
          ],
          onhand_quantity: [
            resolve: &onhand_quantity_edge/3
          ],
          primary_accountable: [
            resolve: &ValueFlows.EconomicResource.GraphQL.fetch_primary_accountable_edge/3
          ],
          unit_of_effort: [
            resolve: &ValueFlows.EconomicResource.GraphQL.fetch_unit_of_effort_edge/3
          ],
          contained_in: [
            resolve: &ValueFlows.EconomicResource.GraphQL.fetch_contained_in_edge/3
          ],
          conforms_to: [
            resolve: &ValueFlows.EconomicResource.GraphQL.fetch_conforms_to_edge/3
          ],
          tags: [
            resolve: &tags_edges/3
          ],
          trace: [
            resolve: &ValueFlows.EconomicResource.GraphQL.trace/3
          ],
          track: [
            resolve: &ValueFlows.EconomicResource.GraphQL.track/3
          ],
          previous: [
            resolve: &ValueFlows.EconomicResource.GraphQL.previous/3
          ],
          next: [
            resolve: &ValueFlows.EconomicResource.GraphQL.next/3
          ]
        },
        process: %{
          canonical_url: [
            resolve: &CommonResolver.canonical_url_edge/3
          ],
          planned_within: [
            resolve: &ValueFlows.Plan.GraphQL.planned_within_edge/3
          ],
          in_scope_of: [
            resolve: &scope_edge/3
          ],
          classified_as: [
            resolve: &fetch_classifications_edge/3
          ],
          tags: [
            resolve: &tags_edges/3
          ],
          # TODO: removed with `track` and `trace` on a process, which vf-graphql's `previous` and `next` replace
          # track: [
          #   resolve: &ValueFlows.Process.GraphQL.track/3
          # ],
          # trace: [
          #   resolve: &ValueFlows.Process.GraphQL.trace/3
          # ],
          previous: [
            resolve: &ValueFlows.Process.GraphQL.previous/3
          ],
          next: [
            resolve: &ValueFlows.Process.GraphQL.next/3
          ],
          intended_inputs: [
            resolve: &ValueFlows.Process.GraphQL.intended_inputs/3
          ],
          intended_outputs: [
            resolve: &ValueFlows.Process.GraphQL.intended_outputs/3
          ],
          committed_inputs: [
            resolve: &ValueFlows.Process.GraphQL.committed_inputs/3
          ],
          committed_outputs: [
            resolve: &ValueFlows.Process.GraphQL.committed_outputs/3
          ],
          observed_inputs: [
            resolve: &ValueFlows.Process.GraphQL.observed_inputs/3
          ],
          observed_outputs: [
            resolve: &ValueFlows.Process.GraphQL.observed_outputs/3
          ],
          has_input: [
            resolve: &ValueFlows.Process.GraphQL.has_input/3
          ],
          has_output: [
            resolve: &ValueFlows.Process.GraphQL.has_output/3
          ],
          unplanned_inputs: [
            resolve: &ValueFlows.Process.GraphQL.unplanned_inputs/3
          ],
          unplanned_outputs: [
            resolve: &ValueFlows.Process.GraphQL.unplanned_outputs/3
          ],
          # TODO: removed with `inputs(action)` and `outputs(action)`, which vf-graphql's `observedInputs` and `observedOutputs` (with `filter`) replace
          # inputs: [
          #   resolve: &ValueFlows.Process.GraphQL.inputs/3
          # ],
          # outputs: [
          #   resolve: &ValueFlows.Process.GraphQL.outputs/3
          # ],
          based_on: [
            resolve: &ValueFlows.Process.GraphQL.fetch_based_on_edge/3
          ]
        },
        resource_specification: %{
          default_unit_of_effort: [
            resolve:
              &ValueFlows.Knowledge.ResourceSpecification.GraphQL.fetch_default_unit_of_effort_edge/3
          ],
          default_unit_of_resource: [
            resolve:
              &ValueFlows.Knowledge.ResourceSpecification.GraphQL.fetch_default_unit_of_resource_edge/3
          ],
          image: [
            resolve: &image_content_url/3
          ],
          image_list: [
            resolve: &image_list_urls/3
          ],
          tags: [
            resolve: &tags_edges/3
          ]
          # conforming_resources: [
          #   resolve: %ValueFlows.Knowledge.ResourceSpecification.GraphQL.fetch_conforming_resources_edge/3
          # ]
        },
        process_specification: %{
          image: [
            resolve: &image_content_url/3
          ],
          resources_currently_at_stage: [
            resolve: &ValueFlows.EconomicResource.GraphQL.resources_at_stage_edge/3
          ],
          commitments_requiring_stage: [
            resolve: &ValueFlows.Planning.Commitment.GraphQL.commitments_requiring_stage_edge/3
          ]
        },
        value_calculation: %{
          value_unit: [
            resolve: &ValueFlows.ValueCalculation.GraphQL.value_unit_edge/3
          ],
          action: [
            resolve: &ValueFlows.Knowledge.Action.GraphQL.action_edge/3
          ],
          value_action: [
            resolve: &ValueFlows.ValueCalculation.GraphQL.value_action_edge/3
          ],
          resource_conforms_to: [
            resolve: &ValueFlows.ValueCalculation.GraphQL.resource_conforms_to_edge/3
          ],
          value_resource_conforms_to: [
            resolve: &ValueFlows.ValueCalculation.GraphQL.value_resource_conforms_to_edge/3
          ],
          in_scope_of: [
            resolve: &scope_edge/3
          ]
        },

        # start Query resolvers
        value_flows_query: %{
          # Agents:
          agents: [
            resolve: &ValueFlows.Agent.GraphQL.agents_connection/2
          ],
          # agents_pages: [
          #   resolve: &ValueFlows.Agent.GraphQL.agents/2
          # ],
          agent: [
            resolve: &ValueFlows.Agent.GraphQL.agent/2
          ],
          my_agent: [
            resolve: &ValueFlows.Agent.GraphQL.my_agent/2
          ],
          person: [
            resolve: &ValueFlows.Agent.GraphQL.person/2
          ],
          people: [
            resolve: &ValueFlows.Agent.GraphQL.people_connection/2
          ],
          # TODO: removed with the `peoplePages` field, which the `people` connection replaces
          # people_pages: [
          #   resolve: &ValueFlows.Agent.GraphQL.people/2
          # ],
          organization: [
            resolve: &ValueFlows.Agent.GraphQL.organization/2
          ],
          organizations: [
            resolve: &ValueFlows.Agent.GraphQL.organizations_connection/2
          ],
          # TODO: removed with the `organizationsPages` field, which the `organizations` connection replaces
          # organizations_pages: [
          #   resolve: &ValueFlows.Agent.GraphQL.organizations/2
          # ],

          # Claim
          claim: [
            resolve: &ValueFlows.Claim.GraphQL.claim/2
          ],
          claims: [
            resolve: &ValueFlows.Claim.GraphQL.claims_connection/2
          ],

          # Value Calculation
          value_calculation: [
            resolve: &ValueFlows.ValueCalculation.GraphQL.value_calculation/2
          ],
          value_calculations: [
            resolve: &ValueFlows.ValueCalculation.GraphQL.value_calculations_connection/2
          ],
          # TODO: removed with the `valueCalculationsPages` field, which the `valueCalculations` connection replaces
          # value_calculations_pages: [
          #   resolve: &ValueFlows.ValueCalculation.GraphQL.value_calculations/2
          # ],

          # Knowledge
          action: [
            resolve: &ValueFlows.Knowledge.Action.GraphQL.action/2
          ],
          actions: [
            resolve: &ValueFlows.Knowledge.Action.GraphQL.all_actions/2
          ],
          resource_specification: [
            resolve: &ValueFlows.Knowledge.ResourceSpecification.GraphQL.resource_spec/2
          ],
          resource_specifications: [
            resolve:
              &ValueFlows.Knowledge.ResourceSpecification.GraphQL.resource_specs_connection/2
          ],
          # TODO: removed with the `resourceSpecificationsPages` field, which the `resourceSpecifications` connection replaces
          # resource_specifications_pages: [
          #   resolve: &ValueFlows.Knowledge.ResourceSpecification.GraphQL.resource_specs/2
          # ],
          process_specification: [
            resolve: &ValueFlows.Knowledge.ProcessSpecification.GraphQL.process_spec/2
          ],
          process_specifications: [
            resolve: &ValueFlows.Knowledge.ProcessSpecification.GraphQL.all_process_specs/2
          ],

          # Observation
          economic_event: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.event/2
          ],
          economic_events: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.events_connection/2
          ],
          # TODO: removed with the `economicEventsPages` field, which the `economicEvents` connection replaces
          # economic_events_pages: [
          #   resolve: &ValueFlows.EconomicEvent.GraphQL.events/2
          # ],
          # TODO: removed with the `economicEventsFiltered` field, which `economicEvents(filter)` replaces
          # economic_events_filtered: [
          #   resolve: &ValueFlows.EconomicEvent.GraphQL.events_filtered/2
          # ],
          economic_resource: [
            resolve: &ValueFlows.EconomicResource.GraphQL.resource/2
          ],
          economic_resources: [
            resolve: &ValueFlows.EconomicResource.GraphQL.resources_connection/2
          ],
          # TODO: removed with the `economicResourcesPages` field, which the `economicResources` connection replaces
          # economic_resources_pages: [
          #   resolve: &ValueFlows.EconomicResource.GraphQL.resources/2
          # ],
          # TODO: removed with the `economicResourcesFiltered` field, for which vf-graphql has no filter params
          # economic_resources_filtered: [
          #   resolve: &ValueFlows.EconomicResource.GraphQL.resources_filtered/2
          # ],
          # processes and tasks (intents) are shown to guests in the web UI, so guests may query them too (still subject to boundaries); the other root queries need a login
          process: [
            meta: [public: true],
            resolve: &ValueFlows.Process.GraphQL.process/2
          ],
          processes: [
            meta: [public: true],
            resolve: &ValueFlows.Process.GraphQL.processes_connection/2
          ],
          # TODO: removed with the `processesPages` field, which the `processes` connection replaces
          # processes_pages: [
          #   meta: [public: true],
          #   resolve: &ValueFlows.Process.GraphQL.processes/2
          # ],

          # Planning
          intent: [
            meta: [public: true],
            resolve: &ValueFlows.Planning.Intent.GraphQL.intent/2
          ],
          intents: [
            meta: [public: true],
            resolve: &ValueFlows.Planning.Intent.GraphQL.intents_connection/2
          ],
          offers: [
            meta: [public: true],
            resolve: &ValueFlows.Proposal.GraphQL.offers_connection/2
          ],
          requests: [
            meta: [public: true],
            resolve: &ValueFlows.Proposal.GraphQL.requests_connection/2
          ],
          # TODO: removed with the `intentsPages`, `offersPages` and `needsPages` fields, which the `intents`, `offers` and `needs` connections replace
          # intents_pages: [
          #   meta: [public: true],
          #   resolve: &ValueFlows.Planning.Intent.GraphQL.intents/2
          # ],
          # offers_pages: [
          #   meta: [public: true],
          #   resolve: &ValueFlows.Planning.Intent.GraphQL.offers/2
          # ],
          # needs_pages: [
          #   meta: [public: true],
          #   resolve: &ValueFlows.Planning.Intent.GraphQL.needs/2
          # ],
          # intents_filtered: [
          #   resolve: &ValueFlows.Planning.Intent.GraphQL.intents_filtered/2
          # ],
          commitment: [
            resolve: &ValueFlows.Planning.Commitment.GraphQL.commitment/2
          ],
          commitments: [
            resolve: &ValueFlows.Planning.Commitment.GraphQL.commitments_connection/2
          ],

          # Agreement
          agreement: [
            resolve: &ValueFlows.Agreement.GraphQL.agreement/2
          ],
          agreements: [
            resolve: &ValueFlows.Agreement.GraphQL.agreements_connection/2
          ],

          # Plan
          plan: [
            resolve: &ValueFlows.Plan.GraphQL.plan/2
          ],
          plans: [
            resolve: &ValueFlows.Plan.GraphQL.plans_connection/2
          ],

          # Recipe
          recipe: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe/2
          ],
          recipes: [
            resolve: &ValueFlows.Recipe.GraphQL.recipes_connection/2
          ],
          recipe_process: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_process/2
          ],
          recipe_processes: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_processes_connection/2
          ],
          recipe_flow: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_flow/2
          ],
          recipe_flows: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_flows_connection/2
          ],
          recipe_exchange: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_exchange/2
          ],
          recipe_exchanges: [
            resolve: &ValueFlows.Recipe.GraphQL.recipe_exchanges_connection/2
          ],

          # Proposal
          proposal: [
            resolve: &ValueFlows.Proposal.GraphQL.proposal/2
          ],
          proposal_list: [
            resolve: &ValueFlows.ProposalList.GraphQL.proposal_list/2
          ],
          agreement_bundle: [
            resolve: &ValueFlows.AgreementBundle.GraphQL.agreement_bundle/2
          ],
          proposals: [
            resolve: &ValueFlows.Proposal.GraphQL.proposals_connection/2
          ]
          # TODO: removed with the `proposalsPages` field, which the `proposals` connection replaces
          # proposals_pages: [
          #   resolve: &ValueFlows.Proposal.GraphQL.proposals/2
          # ],
          # TODO: removed with the `proposalsFiltered` field, which `proposals(filter)` replaces
          # proposals_filtered: [
          #   resolve: &ValueFlows.Proposal.GraphQL.proposals_filtered/2
          # ]
        },

        # end Queries

        # start Mutation resolvers
        value_flows_mutation: %{
          create_agreement: [
            resolve: &ValueFlows.Agreement.GraphQL.create_agreement/2
          ],
          create_plan: [
            resolve: &ValueFlows.Plan.GraphQL.create_plan/2
          ],
          update_plan: [
            resolve: &ValueFlows.Plan.GraphQL.update_plan/2
          ],
          delete_plan: [
            resolve: &ValueFlows.Plan.GraphQL.delete_plan/2
          ],
          create_recipe: [
            resolve: &ValueFlows.Recipe.GraphQL.create_recipe/2
          ],
          update_recipe: [
            resolve: &ValueFlows.Recipe.GraphQL.update_recipe/2
          ],
          delete_recipe: [
            resolve: &ValueFlows.Recipe.GraphQL.delete_recipe/2
          ],
          create_recipe_process: [
            resolve: &ValueFlows.Recipe.GraphQL.create_recipe_process/2
          ],
          update_recipe_process: [
            resolve: &ValueFlows.Recipe.GraphQL.update_recipe_process/2
          ],
          delete_recipe_process: [
            resolve: &ValueFlows.Recipe.GraphQL.delete_recipe_process/2
          ],
          create_recipe_flow: [
            resolve: &ValueFlows.Recipe.GraphQL.create_recipe_flow/2
          ],
          update_recipe_flow: [
            resolve: &ValueFlows.Recipe.GraphQL.update_recipe_flow/2
          ],
          delete_recipe_flow: [
            resolve: &ValueFlows.Recipe.GraphQL.delete_recipe_flow/2
          ],
          create_recipe_exchange: [
            resolve: &ValueFlows.Recipe.GraphQL.create_recipe_exchange/2
          ],
          update_recipe_exchange: [
            resolve: &ValueFlows.Recipe.GraphQL.update_recipe_exchange/2
          ],
          delete_recipe_exchange: [
            resolve: &ValueFlows.Recipe.GraphQL.delete_recipe_exchange/2
          ],
          create_commitment: [
            resolve: &ValueFlows.Planning.Commitment.GraphQL.create_commitment/2
          ],
          update_commitment: [
            resolve: &ValueFlows.Planning.Commitment.GraphQL.update_commitment/2
          ],
          delete_commitment: [
            resolve: &ValueFlows.Planning.Commitment.GraphQL.delete_commitment/2
          ],
          create_intent: [
            resolve: &ValueFlows.Planning.Intent.GraphQL.create_intent/2
          ],
          delete_intent: [
            resolve: &ValueFlows.Planning.Intent.GraphQL.delete_intent/2
          ],
          update_intent: [
            resolve: &ValueFlows.Planning.Intent.GraphQL.update_intent/2
          ],
          create_claim: [
            resolve: &ValueFlows.Claim.GraphQL.create_claim/2
          ],
          create_proposal: [
            resolve: &ValueFlows.Proposal.GraphQL.create_proposal/2
          ],
          # removed: replaced by `publishes` and `reciprocal` on the proposal's create and update params
          # propose_intent: [
          #   resolve: &ValueFlows.Proposal.ProposedIntentGraphQL.propose_intent/2
          # ],
          # removed: replaced by `proposedTo` on the proposal's create and update params
          # propose_to: [
          #   resolve: &ValueFlows.Proposal.ProposedToGraphQL.propose_to/2
          # ],
          create_agreement_bundle: [
            resolve: &ValueFlows.AgreementBundle.GraphQL.create_agreement_bundle/2
          ],
          update_agreement_bundle: [
            resolve: &ValueFlows.AgreementBundle.GraphQL.update_agreement_bundle/2
          ],
          create_proposal_list: [
            resolve: &ValueFlows.ProposalList.GraphQL.create_proposal_list/2
          ],
          update_proposal_list: [
            resolve: &ValueFlows.ProposalList.GraphQL.update_proposal_list/2
          ],
          create_offer: [
            resolve: &ValueFlows.Planning.Intent.GraphQL.create_offer/2
          ],
          create_need: [
            resolve: &ValueFlows.Planning.Intent.GraphQL.create_need/2
          ],
          # create_action: [
          #   resolve: &ValueFlows.Knowledge.Action.GraphQL.create_action/2
          # ],
          update_claim: [
            resolve: &ValueFlows.Claim.GraphQL.update_claim/2
          ],
          update_proposal: [
            resolve: &ValueFlows.Proposal.GraphQL.update_proposal/2
          ],
          update_resource_specification: [
            resolve: &ValueFlows.Knowledge.ResourceSpecification.GraphQL.update_resource_spec/2
          ],
          update_process_specification: [
            resolve: &ValueFlows.Knowledge.ProcessSpecification.GraphQL.update_process_spec/2
          ],
          update_process: [
            resolve: &ValueFlows.Process.GraphQL.update_process/2
          ],
          delete_claim: [
            resolve: &ValueFlows.Claim.GraphQL.delete_claim/2
          ],
          delete_proposal: [
            resolve: &ValueFlows.Proposal.GraphQL.delete_proposal/2
          ],
          delete_resource_specification: [
            resolve: &ValueFlows.Knowledge.ResourceSpecification.GraphQL.delete_resource_spec/2
          ],
          delete_process_specification: [
            resolve: &ValueFlows.Knowledge.ProcessSpecification.GraphQL.delete_process_spec/2
          ],
          delete_process: [
            resolve: &ValueFlows.Process.GraphQL.delete_process/2
          ],
          # removed: replaced by `publishes` and `reciprocal` on the proposal's update params
          # delete_proposed_intent: [
          #   resolve: &ValueFlows.Proposal.ProposedIntentGraphQL.delete_proposed_intent/2
          # ],
          # removed: replaced by `proposedTo` on the proposal's update params
          # delete_proposed_to: [
          #   resolve: &ValueFlows.Proposal.ProposedToGraphQL.delete_proposed_to/2
          # ],
          create_resource_specification: [
            resolve: &ValueFlows.Knowledge.ResourceSpecification.GraphQL.create_resource_spec/2
          ],
          create_process_specification: [
            resolve: &ValueFlows.Knowledge.ProcessSpecification.GraphQL.create_process_spec/2
          ],
          create_process: [
            resolve: &ValueFlows.Process.GraphQL.create_process/2
          ],
          create_economic_event: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.create_event/2
          ],
          update_economic_event: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.update_event/2
          ],
          delete_economic_event: [
            resolve: &ValueFlows.EconomicEvent.GraphQL.delete_event/2
          ],
          update_economic_resource: [
            resolve: &ValueFlows.EconomicResource.GraphQL.update_resource/2
          ],
          create_person: [
            resolve: &ValueFlows.Agent.GraphQL.mutate_person/2
          ],
          update_person: [
            resolve: &ValueFlows.Agent.GraphQL.mutate_person/2
          ],
          delete_person: [
            resolve: &ValueFlows.Agent.GraphQL.mutate_person/2
          ],
          create_organization: [
            resolve: &ValueFlows.Agent.GraphQL.mutate_organization/2
          ],
          update_organization: [
            resolve: &ValueFlows.Agent.GraphQL.mutate_organization/2
          ],
          delete_organization: [
            resolve: &ValueFlows.Agent.GraphQL.mutate_organization/2
          ],
          create_value_calculation: [
            resolve: &ValueFlows.ValueCalculation.GraphQL.create_value_calculation/2
          ],
          update_value_calculation: [
            resolve: &ValueFlows.ValueCalculation.GraphQL.update_value_calculation/2
          ],
          delete_value_calculation: [
            resolve: &ValueFlows.ValueCalculation.GraphQL.delete_value_calculation/2
          ]
        }
      }
    end

    # support for interface type
    @spec agent_resolve_type(%{agent_type: nil | :organization | :person}, any) ::
            :organization | :person
    def agent_resolve_type(%{agent_type: :person}, _), do: :person
    def agent_resolve_type(%{agent_type: :organization}, _), do: :organization

    # def agent_resolve_type(%ValueFlows.Util.org_schema(){}, _), do: :organization
    # def agent_resolve_type(%ValueFlows.Util.user_schema(){}, _), do: :person
    # def agent_resolve_type(_, _), do: :person
    def agent_resolve_type(%{__struct__: type}, _) do
      u = ValueFlows.Util.user_schema()
      o = ValueFlows.Util.org_schema()

      case type do
        ^u ->
          :person

        ^o ->
          :organization

        _ ->
          :person
      end
    end

    # def person_is_type_of(_), do: true
    # def organization_is_type_of(_), do: true

    # def resolve_context_type(%ValueFlows.Util.user_schema(){}, _), do: :person
    # def resolve_context_type(%ValueFlows.Util.org_schema(){}, _), do: :organization
    # def resolve_context_type(%CommonsPub.Communities.Community{}, _), do: :community
    # def resolve_context_type(%CommonsPub.Collections.Collection{}, _), do: :collection
    # def resolve_context_type(_, _), do: :agent
    # TODO: disabled because Intent and Process are not members of the AccountingScope union; before re-enabling, add them to the union in the API schema
    # def resolve_context_type(%ValueFlows.Planning.Intent{}, _), do: :intent
    # def resolve_context_type(%ValueFlows.Process{}, _), do: :process
    def resolve_context_type(scope, _) do
      case Bonfire.Common.Types.object_type(scope, only_schemas: true) do
        Bonfire.Classify.Category ->
          :category

        Bonfire.Tag.Hashtag ->
          :tag

        # a user is a Person, or an Organization when it has a shared user
        _ ->
          scope
          |> ValueFlows.Agent.Agents.add_type()
          |> Map.get(:agent_type)
      end
    end

    def flow_range_resolve_type(%ValueFlows.EconomicEvent{}, _), do: :economic_event
    def flow_range_resolve_type(%ValueFlows.Planning.Commitment{}, _), do: :commitment
    def flow_range_resolve_type(%ValueFlows.Planning.Intent{}, _), do: :intent
    def flow_range_resolve_type(%ValueFlows.Process{}, _), do: :process
    def flow_range_resolve_type(_, _), do: nil

    def production_flow_item_resolve_type(%ValueFlows.EconomicEvent{}, _),
      do: :economic_event

    def production_flow_item_resolve_type(%ValueFlows.EconomicResource{}, _),
      do: :economic_resource

    def production_flow_item_resolve_type(%ValueFlows.Process{}, _),
      do: :process

    def production_flow_item_resolve_type(_, _), do: :economic_event
  end
end
