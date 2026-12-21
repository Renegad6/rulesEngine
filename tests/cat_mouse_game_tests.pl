:- begin_tests(cat_mouse_game).

:- use_module('../generic_game_engine').
:- use_module('../cat_mouse_game').

test(game_is_registered_as_imperfect_information) :-
    game_id(cat_mouse),
    game_info(cat_mouse, Definition),
    assertion(Definition.players == [cat, mouse]),
    assertion(Definition.information == imperfect),
    assertion(Definition.dynamics == sequential).

test(cat_observation_does_not_reveal_mouse_location) :-
    initial_state(cat_mouse, State),
    observation(cat_mouse, State, cat, CatObservation),
    observation(cat_mouse, State, mouse, MouseObservation),
    assertion(\+ sub_term(position(mouse, garden), CatObservation)),
    assertion(sub_term(position(mouse, garden), MouseObservation)),
    assertion(sub_term(hint(none), CatObservation)).

test(mouse_move_emits_only_a_sector_hint) :-
    initial_state(cat_mouse, State),
    apply_action(cat_mouse, State, mouse, move(park), AfterMouseMove),
    current_actor(cat_mouse, AfterMouseMove, player(cat)),
    observation(cat_mouse, AfterMouseMove, cat, CatObservation),
    assertion(sub_term(hint(north), CatObservation)),
    assertion(\+ sub_term(position(mouse, park), CatObservation)).

test(cat_wins_by_entering_the_mouse_location) :-
    initial_state(cat_mouse, State0),
    apply_action(cat_mouse, State0, mouse, move(bakery), State1),
    apply_action(cat_mouse, State1, cat, move(bakery), State2),
    is_terminal(cat_mouse, State2),
    game_result(cat_mouse, State2, finished(winner(cat))).

test(mouse_wins_by_reaching_an_exit_before_round_limit) :-
    initial_state(cat_mouse, State0),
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
    initial_state(cat_mouse, State),
    apply_action(cat_mouse, State, mouse, move(tunnel), _).

:- end_tests(cat_mouse_game).
