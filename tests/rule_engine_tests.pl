:- begin_tests(rule_engine).

:- use_module('../rule_engine').

test(chained_rules_infer_facts) :-
    clear_knowledge_base,
    add_fact(parent(alice, bob)),
    add_fact(parent(bob, carol)),
    add_rule(child_rule, child(Parent, Child), [parent(Parent, Child)]),
    add_rule(grandparent_rule, grandparent(Grandparent, Grandchild), [
        child(Grandparent, Parent),
        parent(Parent, Grandchild)
    ]),
    once(infer(grandparent(alice, carol))).

test(comparison_conditions_filter_facts) :-
    clear_knowledge_base,
    add_fact(purchase_total(alice, 120)),
    add_fact(purchase_total(bob, 40)),
    add_rule(high_value_rule, high_value(Customer), [
        purchase_total(Customer, Amount),
        test(Amount >= 100)
    ]),
    findall(Customer, infer(high_value(Customer)), Customers),
    assertion(Customers == [alice]).

test(non_ground_facts_are_rejected, [throws(error(instantiation_error, _))]) :-
    add_fact(person(_)).

test(stratified_negation_updates_after_fact_removal) :-
    clear_knowledge_base,
    add_fact(person(alice)),
    add_fact(person(bob)),
    add_fact(has_pass(alice)),
    add_rule(can_enter_rule, can_enter(Person), [
        person(Person),
        not(has_pass(Person))
    ]),
    once(infer(can_enter(bob))),
    assertion(\+ infer(can_enter(alice))),
    remove_fact(has_pass(alice)),
    once(infer(can_enter(alice))).

test(retracting_base_fact_rebuilds_all_derived_facts) :-
    clear_knowledge_base,
    add_fact(source(a)),
    add_fact(alternate_source(a)),
    add_rule(derived_from_source_rule, derived(a), [source(a)]),
    add_rule(derived_from_alternate_rule, derived(a), [alternate_source(a)]),
    add_rule(result_rule, result(a), [derived(a)]),
    once(infer(result(a))),
    remove_fact(source(a)),
    once(infer(result(a))),
    remove_fact(alternate_source(a)),
    assertion(\+ infer(result(a))).

test(base_fact_mutations_are_logged_per_game,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base), nondet]) :-
    add_game_players(history_game, [alice, bob]),
    reset_ticks(history_game),
    add_fact(game_value(history_game, initial)),
    tick(history_game),
    remove_fact(game_value(history_game, initial)),
    game_events(history_game, Events),
    assertion(once(member(
        event(0, _, fact_added, game_value(history_game, initial)),
        Events
    ))),
    assertion(once(member(
        event(1, _, fact_removed, game_value(history_game, initial)),
        Events
    ))).

test(game_events_are_available_to_rules_and_derived_facts_are_logged,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base)]) :-
    add_game_players(history_game, [alice, bob]),
    reset_ticks(history_game),
    add_rule(
        derived_from_history_rule,
        history_action(history_game, Player),
        [engine_event(history_game, _, _, action_recorded, Player)]
    ),
    record_game_event(history_game, action_recorded, alice),
    once(infer(history_action(history_game, alice))),
    add_rule(
        derived_fact_rule,
        derived_value(history_game),
        [source_value(history_game)]
    ),
    add_fact(source_value(history_game)),
    once(infer(derived_value(history_game))),
    game_events(history_game, Events),
    assertion(once(member(event(0, _, action_recorded, alice), Events))),
    assertion(once(member(
        event(_, _, fact_derived, history_action(history_game, alice)),
        Events
    ))),
    assertion(once(member(
        event(_, _, fact_derived, derived_value(history_game)),
        Events
    ))).

test(derived_events_are_available_to_rules,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base)]) :-
    add_game_players(history_game, [alice, bob]),
    reset_ticks(history_game),
    add_fact(source_value(history_game)),
    add_rule(
        derived_fact_rule,
        derived_value(history_game),
        [source_value(history_game)]
    ),
    add_rule(
        derived_from_derived_rule,
        derived_marker(history_game),
        [engine_event(history_game, _, _, fact_derived, _)]
    ),
    once(infer(derived_marker(history_game))),
    assertion(infer(derived_value(history_game))),
    assertion(infer(derived_marker(history_game))).

test(rules_can_match_events_from_the_previous_tick,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base), nondet]) :-
    add_game_players(history_game, [alice, bob]),
    reset_ticks(history_game),
    record_game_event(history_game, action_recorded, first),
    tick(history_game),
    record_game_event(history_game, action_recorded, second),
    add_rule(
        previous_tick_action_rule,
        previous_tick_action(history_game, Earlier, Later),
        [
            engine_event(history_game, EarlierTick, _, action_recorded, Earlier),
            engine_event(history_game, LaterTick, _, action_recorded, Later),
            test(LaterTick is EarlierTick + 1)
        ]
    ),
    once(infer(previous_tick_action(history_game, first, second))),
    catch(
        reset_ticks(history_game),
        error(permission_error(reset, game_clock, history_game), _),
        ResetRejected = true
    ),
    assertion(ResetRejected == true).

test(negative_dependency_cycle_is_rejected,
     [throws(error(domain_error(stratified_rules, negative_dependency_cycle), _))]) :-
    clear_knowledge_base,
    add_rule(p_from_q_rule, p(X), [q(X)]),
    add_rule(q_not_p_rule, q(X), [not(p(X))]),
    infer(p(_)).

:- end_tests(rule_engine).
