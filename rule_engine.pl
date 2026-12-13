:- module(rule_engine, [
    add_fact/1,
    add_rule/3,
    clear_knowledge_base/0,
    facts/1,
    infer/1,
    remove_fact/1
]).

:- use_module(library(error)).
:- dynamic fact/1.
:- dynamic rule/3.

add_fact(Fact) :-
    must_be(callable, Fact),
    (   ground(Fact)
    ->  (fact(Fact) -> true ; assertz(fact(Fact)))
    ;   throw(error(instantiation_error, context(add_fact/1, Fact)))
    ).

add_rule(Name, Head, Premises) :-
    must_be(atom, Name),
    must_be(callable, Head),
    must_be(list, Premises),
    maplist(validate_premise, Premises),
    (   rule(Name, ExistingHead, ExistingPremises),
        ExistingHead =@= Head,
        ExistingPremises =@= Premises
    ->  true
    ;   assertz(rule(Name, Head, Premises))
    ).

clear_knowledge_base :-
    retractall(fact(_)),
    retractall(rule(_, _, _)).

facts(Facts) :-
    findall(Fact, fact(Fact), Facts).

remove_fact(Fact) :-
    must_be(callable, Fact),
    (   ground(Fact)
    ->  retractall(fact(Fact))
    ;   throw(error(instantiation_error, context(remove_fact/1, Fact)))
    ).

infer(Query) :-
    must_be(callable, Query),
    infer_all,
    fact(Query).

infer_all :-
    (   derive_one
    ->  infer_all
    ;   true
    ).

derive_one :-
    rule(Name, Head, Premises),
    satisfy(Premises),
    (   ground(Head)
    ->  true
    ;   throw(error(instantiation_error, context(infer/1, unsafe_rule(Name))))
    ),
    \+ fact(Head),
    assertz(fact(Head)),
    !.

satisfy([]).
satisfy([Premise|Rest]) :-
    (   Premise = test(Goal)
    ->  call(Goal)
    ;   fact(Premise)
    ),
    satisfy(Rest).

validate_premise(test(Goal)) :-
    !,
    must_be(callable, Goal).
validate_premise(Premise) :-
    must_be(callable, Premise).
