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

test(negative_dependency_cycle_is_rejected,
     [throws(error(domain_error(stratified_rules, negative_dependency_cycle), _))]) :-
    clear_knowledge_base,
    add_rule(p_from_q_rule, p(X), [q(X)]),
    add_rule(q_not_p_rule, q(X), [not(p(X))]),
    infer(p(_)).

:- end_tests(rule_engine).
