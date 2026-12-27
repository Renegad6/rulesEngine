:- module(rule_engine, [
    add_fact/1,
    add_game_players/2,
    add_rule/3,
    active_player/2,
    clear_knowledge_base/0,
    facts/1,
    infer/1,
    remove_fact/1,
    reset_ticks/1,
    tick/1,
    tick_count/2
]).

:- use_module(library(error)).
:- dynamic fact/1.
:- dynamic base_fact/1.
:- dynamic derived_fact/1.
:- dynamic inference_complete/0.
:- dynamic rule/3.
:- dynamic game_players/2.
:- dynamic tick_counter/2.

add_fact(Fact) :-
    must_be(callable, Fact),
    (   ground(Fact)
    ->  (   base_fact(Fact)
        ->  true
        ;   assertz(base_fact(Fact)),
            (   fact(Fact)
            ->  true
            ;   assertz(fact(Fact)),
                fact_added(Fact)
            )
        )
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
    ;   assertz(rule(Name, Head, Premises)),
        invalidate_derived
    ).

clear_knowledge_base :-
    retractall(fact(_)),
    retractall(base_fact(_)),
    retractall(derived_fact(_)),
    retractall(inference_complete),
    retractall(rule(_, _, _)),
    retractall(game_players(_, _)),
    retractall(tick_counter(_, _)).

facts(Facts) :-
    findall(Fact, fact(Fact), Facts).

remove_fact(Fact) :-
    must_be(callable, Fact),
    (   ground(Fact)
    ->  (fact(Fact) -> Changed = true ; Changed = false),
        retractall(base_fact(Fact)),
        retractall(derived_fact(Fact)),
        retractall(fact(Fact)),
        (Changed == true -> fact_removed(Fact) ; true)
    ;   throw(error(instantiation_error, context(remove_fact/1, Fact)))
    ).

infer(Query) :-
    must_be(callable, Query),
    infer_all,
    fact(Query).

infer_all :-
    (   inference_complete
    ->  true
    ;   rebuild_derived_facts
    ).

rebuild_derived_facts :-
    findall(rule(Name, Head, Premises), rule(Name, Head, Premises), Rules),
    stratify_rules(Rules, Strata),
    catch(
        (   maximum_stratum(Strata, Maximum),
            infer_strata(0, Maximum, Rules, Strata),
            assertz(inference_complete)
        ),
        Error,
        (   invalidate_derived,
            throw(Error)
        )
    ).

infer_strata(Stratum, Maximum, _, _) :-
    Stratum > Maximum,
    !.
infer_strata(Stratum, Maximum, Rules, Strata) :-
    (   derive_one_at_stratum(Rules, Strata, Stratum)
    ->  infer_strata(Stratum, Maximum, Rules, Strata)
    ;   NextStratum is Stratum + 1,
        infer_strata(NextStratum, Maximum, Rules, Strata)
    ).

derive_one_at_stratum(Rules, Strata, Stratum) :-
    member(RuleTemplate, Rules),
    copy_term(RuleTemplate, rule(Name, Head, Premises)),
    predicate_indicator(Head, HeadPredicate),
    lookup_stratum(HeadPredicate, Strata, Stratum),
    satisfy(Premises),
    (   ground(Head)
    ->  true
    ;   throw(error(instantiation_error, context(infer/1, unsafe_rule(Name))))
    ),
    \+ fact(Head),
    assertz(fact(Head)),
    assertz(derived_fact(Head)),
    !.

satisfy([]).
satisfy([Premise|Rest]) :-
    (   Premise = test(Goal)
    ->  call(Goal)
    ;   Premise = not(Goal)
    ->  (   ground(Goal)
        ->  \+ fact(Goal)
        ;   throw(error(
                instantiation_error,
                context(infer/1, unsafe_negated_premise(Goal))
            ))
        )
    ;   fact(Premise)
    ),
    satisfy(Rest).

validate_premise(test(Goal)) :-
    !,
    must_be(callable, Goal).
validate_premise(not(Goal)) :-
    !,
    must_be(callable, Goal).
validate_premise(Premise) :-
    must_be(callable, Premise).

stratify_rules(Rules, Strata) :-
    findall(
        Predicate,
        ( member(Rule, Rules),
          rule_predicate(Rule, Predicate)
        ),
        RawPredicates
    ),
    sort(RawPredicates, Predicates),
    maplist(zero_stratum, Predicates, InitialStrata),
    length(Predicates, PredicateCount),
    MaxPasses is PredicateCount + 1,
    refine_strata(Rules, InitialStrata, MaxPasses, Strata).

rule_predicate(rule(_, Head, Premises), Predicate) :-
    (   predicate_indicator(Head, Predicate)
    ;   member(Premise, Premises),
        premise_dependency(Premise, Predicate, _)
    ).

premise_dependency(test(_), _, _) :-
    !,
    fail.
premise_dependency(not(Goal), Predicate, 1) :-
    !,
    predicate_indicator(Goal, Predicate).
premise_dependency(Goal, Predicate, 0) :-
    predicate_indicator(Goal, Predicate).

zero_stratum(Predicate, Predicate-0).

refine_strata(_, Strata, 0, _) :-
    throw(error(
        domain_error(stratified_rules, negative_dependency_cycle),
        context(infer/1, Strata)
    )).
refine_strata(Rules, Strata, RemainingPasses, FinalStrata) :-
    update_rule_strata(Rules, Strata, UpdatedStrata),
    (   UpdatedStrata == Strata
    ->  FinalStrata = Strata
    ;   NextPass is RemainingPasses - 1,
        refine_strata(Rules, UpdatedStrata, NextPass, FinalStrata)
    ).

update_rule_strata([], Strata, Strata).
update_rule_strata(
    [rule(_, Head, Premises)|Rules],
    CurrentStrata,
    FinalStrata
) :-
    predicate_indicator(Head, HeadPredicate),
    lookup_stratum(HeadPredicate, CurrentStrata, CurrentLevel),
    required_rule_stratum(Premises, CurrentStrata, 0, RequiredLevel),
    NextLevel is max(CurrentLevel, RequiredLevel),
    replace_stratum(
        HeadPredicate,
        NextLevel,
        CurrentStrata,
        UpdatedStrata
    ),
    update_rule_strata(Rules, UpdatedStrata, FinalStrata).

required_rule_stratum([], _, Required, Required).
required_rule_stratum([Premise|Premises], Strata, Current, Required) :-
    (   premise_dependency(Premise, Predicate, Weight)
    ->  lookup_stratum(Predicate, Strata, BodyLevel),
        Candidate is BodyLevel + Weight,
        Next is max(Current, Candidate)
    ;   Next = Current
    ),
    required_rule_stratum(Premises, Strata, Next, Required).

lookup_stratum(Predicate, [Predicate-Level|_], Level) :-
    !.
lookup_stratum(Predicate, [_|Strata], Level) :-
    lookup_stratum(Predicate, Strata, Level).

replace_stratum(Predicate, Level, [Predicate-_|Strata], [Predicate-Level|Strata]) :-
    !.
replace_stratum(Predicate, Level, [Entry|Strata], [Entry|UpdatedStrata]) :-
    replace_stratum(Predicate, Level, Strata, UpdatedStrata).

predicate_indicator(Goal, Name/Arity) :-
    functor(Goal, Name, Arity).

maximum_stratum([], 0).
maximum_stratum(Strata, Maximum) :-
    findall(Level, member(_-Level, Strata), Levels),
    max_list(Levels, Maximum).

invalidate_derived :-
    findall(Fact, derived_fact(Fact), DerivedFacts),
    retractall(derived_fact(_)),
    forall(
        member(Fact, DerivedFacts),
        (   base_fact(Fact)
        ->  true
        ;   retractall(fact(Fact))
        )
    ),
    retractall(inference_complete).

fact_added(Fact) :-
    (   predicate_used_negatively(Fact)
    ->  invalidate_derived
    ;   predicate_used(Fact)
    ->  retractall(inference_complete)
    ;   true
    ).

fact_removed(Fact) :-
    (   predicate_used(Fact)
    ->  invalidate_derived
    ;   true
    ).

add_game_players(GameId, Players) :-
    must_be(atom, GameId),
    must_be(list, Players),
    (   game_players(GameId, _)
    ->  true
    ;   assertz(game_players(GameId, Players))
    ).

reset_ticks(GameId) :-
    retractall(tick_counter(GameId, _)),
    assertz(tick_counter(GameId, 0)).

tick(GameId) :-
    infer_all,
    (   tick_counter(GameId, N)
    ->  N1 is N + 1, retractall(tick_counter(GameId, _)), assertz(tick_counter(GameId, N1))
    ;   assertz(tick_counter(GameId, 1))
    ).

tick_count(GameId, N) :-
    (   tick_counter(GameId, N)
    ->  true
    ;   N = 0
    ).

active_player(GameId, Player) :-
    game_players(GameId, Players),
    length(Players, N),
    (   tick_counter(GameId, Tick)
    ->  true
    ;   Tick = 0
    ),
    Index is ((Tick) mod N) + 1,
    nth1(Index, Players, Player).

predicate_used(Fact) :-
    predicate_indicator(Fact, Predicate),
    rule(_, _, Premises),
    member(Premise, Premises),
    premise_dependency(Premise, Predicate, _),
    !.

predicate_used_negatively(Fact) :-
    predicate_indicator(Fact, Predicate),
    rule(_, _, Premises),
    member(Premise, Premises),
    premise_dependency(Premise, Predicate, 1),
    !.
