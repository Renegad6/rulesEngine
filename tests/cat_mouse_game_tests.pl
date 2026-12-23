:- begin_tests(cat_mouse_game).

:- use_module('../generic_game_engine').
:- use_module('../cat_mouse_game').

test(game_is_registered_as_imperfect_information) :-
    game_id(cat_mouse),
    game_info(cat_mouse, Definition),
    assertion(Definition.players == [cat, mouse]),
    assertion(Definition.information == imperfect),
    assertion(Definition.dynamics == sequential),
    assertion(Definition.chance_mode == stochastic),
    assertion(Definition.trail_lifetime_mouse_moves == 2),
    assertion(memberchk(cheese_trails, Definition.mechanics)).

test(mouse_start_is_sampled_and_hidden_from_cat) :-
    initial_state(cat_mouse, SetupState),
    available_actions(cat_mouse, SetupState, chance, StartActions),
    assertion(length(StartActions, 2)),
    assertion(memberchk(place_mouse(garden), StartActions)),
    assertion(memberchk(place_mouse(canal), StartActions)),
    apply_chance_action(
        cat_mouse, SetupState, place_mouse(garden), State
    ),
    observation(cat_mouse, State, cat, CatObservation),
    observation(cat_mouse, State, mouse, MouseObservation),
    assertion(\+ sub_term(position(mouse, garden), CatObservation)),
    assertion(sub_term(position(mouse, garden), MouseObservation)).

test(mouse_cannot_escape_on_its_first_move_from_either_start) :-
    map(_, Exits),
    forall(
        member(Start, [garden, canal]),
        ( initial_state(cat_mouse, SetupState),
          apply_chance_action(
              cat_mouse, SetupState, place_mouse(Start), State
          ),
          available_actions(cat_mouse, State, player(mouse), Actions),
          assertion(
              forall(
                  member(move(Destination), Actions),
                  \+ memberchk(Destination, Exits)
              )
          )
        )
    ).

test(cat_observation_does_not_reveal_mouse_location) :-
    started_state(State),
    observation(cat_mouse, State, cat, CatObservation),
    observation(cat_mouse, State, mouse, MouseObservation),
    assertion(\+ sub_term(position(mouse, garden), CatObservation)),
    assertion(sub_term(position(mouse, garden), MouseObservation)),
    assertion(sub_term(hint(none), CatObservation)).

test(mouse_move_emits_only_a_sector_hint) :-
    started_state(State),
    apply_action(cat_mouse, State, mouse, move(park), AfterMouseMove),
    current_actor(cat_mouse, AfterMouseMove, player(cat)),
    observation(cat_mouse, AfterMouseMove, cat, CatObservation),
    assertion(sub_term(hint(north), CatObservation)),
    assertion(\+ sub_term(position(mouse, park), CatObservation)).

test(possible_positions_follow_the_sector_and_movement_graph) :-
    started_state(State0),
    apply_action(cat_mouse, State0, mouse, move(park), State1),
    observation(cat_mouse, State1, cat, CatObservation),
    assertion(
        sub_term(
            possible_mouse_nodes([attic, park]),
            CatObservation
        )
    ),
    assertion(\+ sub_term(position(mouse, park), CatObservation)),
    assert_actual_mouse_is_possible(State1).

test(cat_finds_a_trail_only_after_entering_its_node) :-
    started_state(State0),
    apply_action(cat_mouse, State0, mouse, move(park), State1),
    apply_action(cat_mouse, State1, cat, move(market), State2),
    apply_action(cat_mouse, State2, mouse, move(square), State3),
    observation(cat_mouse, State3, cat, BeforeFinding),
    assertion(sub_term(found_trails([]), BeforeFinding)),
    apply_action(cat_mouse, State3, cat, move(park), State4),
    observation(cat_mouse, State4, cat, AfterFinding),
    assertion(sub_term(found_trails([park]), AfterFinding)),
    assertion(\+ sub_term(position(mouse, square), AfterFinding)),
    State4 = cat_mouse_state(
        _, _, _, MousePosition, _, _, _, BeliefHistories, running
    ),
    possible_mouse_nodes(BeliefHistories, PossibleNodes),
    assertion(memberchk(MousePosition, PossibleNodes)),
    assertion(PossibleNodes == [square]).

test(trail_survives_two_following_mouse_moves) :-
    State0 = cat_mouse_state(
        3, mouse, park, attic, north, [trail(garden, 1)], [],
        [[attic, garden]], running
    ),
    apply_action(cat_mouse, State0, mouse, move(garden), State1),
    apply_action(cat_mouse, State1, cat, move(garden), State2),
    observation(cat_mouse, State2, cat, CatObservation),
    assertion(sub_term(found_trails([garden]), CatObservation)).

test(expired_trail_is_not_discovered) :-
    State0 = cat_mouse_state(
        3, mouse, park, attic, north, [trail(garden, 0)], [],
        [[attic, garden]], running
    ),
    apply_action(cat_mouse, State0, mouse, move(garden), State1),
    apply_action(cat_mouse, State1, cat, move(garden), State2),
    observation(cat_mouse, State2, cat, CatObservation),
    assertion(sub_term(found_trails([]), CatObservation)).

test(cat_wins_by_entering_the_mouse_location) :-
    started_state(State0),
    apply_action(cat_mouse, State0, mouse, move(bakery), State1),
    apply_action(cat_mouse, State1, cat, move(bakery), State2),
    is_terminal(cat_mouse, State2),
    game_result(cat_mouse, State2, finished(winner(cat))).

test(mouse_wins_by_reaching_an_exit_before_round_limit) :-
    started_state(State0),
    apply_action(cat_mouse, State0, mouse, move(attic), State1),
    apply_action(cat_mouse, State1, cat, move(market), State2),
    apply_action(cat_mouse, State2, mouse, move(garden), State3),
    apply_action(cat_mouse, State3, cat, move(clock), State4),
    apply_action(cat_mouse, State4, mouse, move(park), State5),
    apply_action(cat_mouse, State5, cat, move(harbor), State6),
    apply_action(cat_mouse, State6, mouse, move(square), State7),
    apply_action(cat_mouse, State7, cat, move(tunnel), State8),
    apply_action(cat_mouse, State8, mouse, move(bridge), State9),
    apply_action(cat_mouse, State9, cat, move(mill), State10),
    apply_action(cat_mouse, State10, mouse, move(canal), State11),
    apply_action(cat_mouse, State11, cat, move(square), State12),
    apply_action(cat_mouse, State12, mouse, move(mill), State13),
    apply_action(cat_mouse, State13, cat, move(market), State14),
    apply_action(cat_mouse, State14, mouse, move(tunnel), FinalState),
    is_terminal(cat_mouse, FinalState),
    game_result(cat_mouse, FinalState, finished(winner(mouse))).

test(non_adjacent_moves_are_rejected,
     [throws(error(permission_error(apply, illegal_action, _), _))]) :-
    started_state(State),
    apply_action(cat_mouse, State, mouse, move(tunnel), _).

started_state(State) :-
    initial_state(cat_mouse, SetupState),
    apply_chance_action(
        cat_mouse, SetupState, place_mouse(garden), State
    ).

assert_actual_mouse_is_possible(
    cat_mouse_state(_, _, _, MousePosition, _, _, _, BeliefHistories, running)
) :-
    possible_mouse_nodes(BeliefHistories, PossibleNodes),
    assertion(memberchk(MousePosition, PossibleNodes)).

:- end_tests(cat_mouse_game).
