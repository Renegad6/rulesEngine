:- use_module('../rule_engine').

main :-
    clear_knowledge_base,
    add_fact(customer(alice)),
    add_fact(purchase_total(alice, 120)),
    add_fact(customer(bob)),
    add_fact(purchase_total(bob, 40)),
    add_rule(high_value_customer, high_value(Customer), [
        customer(Customer),
        purchase_total(Customer, Amount),
        test(Amount >= 100)
    ]),
    add_rule(vip_customer, vip(Customer), [high_value(Customer)]),
    findall(Customer, infer(vip(Customer)), Customers),
    format('Clientes VIP: ~w~n', [Customers]).

:- initialization(main, main).
