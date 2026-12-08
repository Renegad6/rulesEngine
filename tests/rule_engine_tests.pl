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

:- end_tests(rule_engine).
