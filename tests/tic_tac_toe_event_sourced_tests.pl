:- begin_tests(tic_tac_toe_event_sourced).

:- use_module('../rule_engine').
:- use_module('../tic_tac_toe_event_sourced').

test(start_event_derives_first_turn_and_empty_board,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base)]) :-
    create_game(events_game, [alice, bob]),
    game_status(events_game, active),
    current_turn(events_game, 1, alice),
    available_actions(events_game, Actions),
    assertion(Actions == [
        play(1), play(2), play(3), play(4), play(5),
        play(6), play(7), play(8), play(9)
    ]),
    board(events_game, Board),
    assertion(Board == [
        cell(1, empty), cell(2, empty), cell(3, empty),
        cell(4, empty), cell(5, empty), cell(6, empty),
        cell(7, empty), cell(8, empty), cell(9, empty)
    ]),
    events(events_game, [
        event(0, 0, system, start(alice))
    ]).

test(play_event_cascades_to_next_turn_and_win,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base)]) :-
    create_game(events_game, [alice, bob]),
    maplist(play_action(events_game), [1, 4, 2, 5, 3]),
    game_status(events_game, finished),
    game_result(events_game, winner(alice)),
    board(events_game, Board),
    assertion(memberchk(cell(1, mark(alice)), Board)),
    assertion(memberchk(cell(2, mark(alice)), Board)),
    assertion(memberchk(cell(3, mark(alice)), Board)),
    events(events_game, Events),
    assertion(length(Events, 6)),
    assertion(memberchk(event(3, 3, alice, play(2)), Events)),
    assertion(memberchk(event(5, 5, alice, play(3)), Events)),
    catch(
        current_turn(events_game, _, _),
        error(permission_error(read, current_turn, events_game), _),
        TurnReadRejected = true
    ),
    assertion(TurnReadRejected == true),
    assertion(available_actions(events_game, [])).

test(draw_is_derived_from_the_full_board_and_no_winner,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base)]) :-
    create_game(events_game, [alice, bob]),
    maplist(play_action(events_game), [1, 2, 3, 5, 4, 6, 8, 7, 9]),
    game_status(events_game, finished),
    game_result(events_game, draw).

test(illegal_play_does_not_append_an_event,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base),
      throws(error(permission_error(play, illegal_action, 1), _))]) :-
    create_game(events_game, [alice, bob]),
    play(events_game, 1),
    play(events_game, 1).

play_action(GameId, Cell) :-
    play(GameId, Cell).

:- end_tests(tic_tac_toe_event_sourced).
