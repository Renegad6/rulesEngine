:- module(rule_engine, [
    add_fact/1,
    add_game_players/2,
    add_rule/3,
    active_player/2,
    clear_knowledge_base/0,
    facts/1,
    game_events/2,
    infer/1,
    record_game_event/3,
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
:- dynamic event_sequence/2.
:- dynamic new_derived_event/0.

add_fact(Fact) :-
    must_be(callable, Fact),
    (   is_engine_event(Fact)
    ->  throw(error(permission_error(add, engine_event, Fact),
                    context(add_fact/1, 'Use record_game_event/3')))
    ;   true
    ),
    (   ground(Fact)
    ->  (   base_fact(Fact)
        ->  true
        ;   assertz(base_fact(Fact)),
            (   fact(Fact)
            ->  true
            ;   assertz(fact(Fact)),
                fact_added(Fact)
            ),
            record_fact_event(Fact, fact_added)
        )
    ;   throw(error(instantiation_error, context(add_fact/1, Fact)))
    ).

add_rule(Name, Head, Premises) :-
    must_be(atom, Name),
    must_be(callable, Head),
    (   is_engine_event(Head)
    ->  throw(error(permission_error(derive, engine_event, Head),
                    context(add_rule/3, 'Engine events are immutable')))
    ;   true
    ),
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
    retractall(new_derived_event(_)),
    retractall(rule(_, _, _)),
    retractall(game_players(_, _)),
    retractall(tick_counter(_, _)),
    retractall(event_sequence(_, _)).

facts(Facts) :-
    findall(Fact, fact(Fact), Facts).

game_events(GameId, Events) :-
    must_be(atom, GameId),
    findall(
        event(Tick, Sequence, Type, Data),
        fact(engine_event(GameId, Tick, Sequence, Type, Data)),
        Events
    ).

record_game_event(GameId, Type, Data) :-
    must_be(atom, GameId),
    must_be(atom, Type),
    must_be(ground, Data),
    (   game_players(GameId, _)
    ->  true
    ;   throw(error(existence_error(board_game, GameId),
                    context(record_game_event/3, 'Game is not registered')))
    ),
    tick_count(GameId, Tick),
    next_event_sequence(GameId, Sequence),
    Event = engine_event(GameId, Tick, Sequence, Type, Data),
    assertz(base_fact(Event)),
    assertz(fact(Event)),
    fact_added(Event).

remove_fact(Fact) :-
    must_be(callable, Fact),
    (   is_engine_event(Fact)
    ->  throw(error(permission_error(remove, engine_event, Fact),
                    context(remove_fact/1, 'Game events are immutable')))
    ;   true
    ),
    (   ground(Fact)
    ->  (base_fact(Fact) -> BaseChanged = true ; BaseChanged = false),
        (fact(Fact) -> Changed = true ; Changed = false),
        retractall(base_fact(Fact)),
        retractall(derived_fact(Fact)),
        retractall(fact(Fact)),
        (Changed == true -> fact_removed(Fact) ; true),
        (BaseChanged == true -> record_fact_event(Fact, fact_removed) ; true)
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
        (   retractall(new_derived_event(_)),
            maximum_stratum(Strata, Maximum),
            infer_strata(0, Maximum, Rules, Strata),
            log_all_derived_facts,
            (   new_derived_event(_),
                rule_uses_engine_event
            ->  invalidate_derived,
                retractall(inference_complete),
                rebuild_derived_facts
            ;   assertz(inference_complete)
            )
        ),
        Error,
        (   invalidate_derived,
            throw(Error)
        )
    ).

log_all_derived_facts :-
    findall(Fact, derived_fact(Fact), Facts),
    forall(member(Fact, Facts), record_derived_fact(Fact)).

record_derived_fact(Fact) :-
    (   game_id_in_fact(Fact, GameId)
    ->  (   fact(engine_event(GameId, _, _, fact_derived, Fact))
        ->  true
        ;   tick_count(GameId, Tick),
            next_event_sequence(GameId, Sequence),
            Event = engine_event(GameId, Tick, Sequence, fact_derived, Fact),
            assertz(base_fact(Event)),
            assertz(fact(Event)),
            assertz(new_derived_event(_))
        )
    ;   true
    ).

rule_uses_engine_event :-
    rule(_, _, Premises),
    member(Premise, Premises),
    premise_uses_engine_event(Premise),
    !.

premise_uses_engine_event(Premise) :-
    (   Premise = engine_event(_, _, _, _, _)
    ;   Premise = test(Goal),
        Goal = engine_event(_, _, _, _, _)
    ;   Premise = not(Goal),
        Goal = engine_event(_, _, _, _, _)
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

next_event_sequence(GameId, Sequence) :-
    (   retract(event_sequence(GameId, Previous))
    ->  Sequence is Previous + 1
    ;   Sequence = 1
    ),
    assertz(event_sequence(GameId, Sequence)).

record_fact_event(Fact, Type) :-
    (   game_id_in_fact(Fact, GameId)
    ->  record_game_event(GameId, Type, Fact)
    ;   true
    ).

game_id_in_fact(Fact, GameId) :-
    compound(Fact),
    arg(1, Fact, GameId),
    game_players(GameId, _),
    !.

is_engine_event(Fact) :-
    compound(Fact),
    functor(Fact, engine_event, 5).

reset_ticks(GameId) :-
    (   event_sequence(GameId, _)
    ->  throw(error(permission_error(reset, game_clock, GameId),
                    context(reset_ticks/1, 'Cannot reset a clock with event history')))
    ;   true
    ),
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
    Index is (Tick mod N) + 1,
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
