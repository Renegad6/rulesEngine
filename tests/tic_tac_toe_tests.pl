:- begin_tests(tic_tac_toe).

:- use_module('../tic_tac_toe').
:- use_module('../board_game', [available_actions/2]).
:- use_module('../rule_engine', [
    clear_knowledge_base/0,
    tick/1,
    tick_count/2,
    game_events/2
]).

test(legal_moves_are_inferred_and_play_updates_the_board,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base), nondet]) :-
    create_game(game, [alice, bob]),
    available_actions(game, [
        play(game, 1), play(game, 2), play(game, 3),
        play(game, 4), play(game, 5), play(game, 6),
        play(game, 7), play(game, 8), play(game, 9)
    ]),
    play(game, 5),
    current_player(game, bob),
    board(game, [
        cell(1, empty), cell(2, empty), cell(3, empty),
        cell(4, empty), cell(5, mark(alice)), cell(6, empty),
        cell(7, empty), cell(8, empty), cell(9, empty)
    ]),
    available_actions(game, [
        play(game, 1), play(game, 2), play(game, 3),
        play(game, 4), play(game, 6), play(game, 7),
        play(game, 8), play(game, 9)
    ]).

test(derived_board_facts_are_logged,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base)]) :-
    create_game(game, [alice, bob]),
    play(game, 5),
    board(game, _),
    game_events(game, Events),
    assertion(member(
        event(_, _, fact_derived, ttt_cell(game, 2, 5, mark(alice))),
        Events
    )).

test(simulation_tick_does_not_change_the_current_player,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base), nondet]) :-
    create_game(game, [alice, bob]),
    tick(game),
    current_player(game, alice),
    tick_count(game, 1),
    play(game, 5),
    current_player(game, bob),
    tick_count(game, 2).

test(winning_line_finishes_game,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base), nondet]) :-
    create_game(game, [alice, bob]),
    play(game, 1),
    play(game, 4),
    play(game, 2),
    play(game, 5),
    play(game, 3),
    game_status(game, finished),
    game_result(game, winner(alice)),
    available_actions(game, []),
    catch(play(game, 6),
          error(permission_error(play, finished_game, game), _),
          FinishedGameRejected = true),
    assertion(FinishedGameRejected == true).

test(full_board_without_winner_is_a_draw,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base), nondet]) :-
    create_game(game, [alice, bob]),
    play(game, 1),
    play(game, 2),
    play(game, 3),
    play(game, 5),
    play(game, 4),
    play(game, 6),
    play(game, 8),
    play(game, 7),
    play(game, 9),
    game_status(game, finished),
    game_result(game, draw),
    available_actions(game, []).

test(occupied_cell_is_rejected_without_changing_the_turn,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base), nondet]) :-
    create_game(game, [alice, bob]),
    play(game, 1),
    catch(play(game, 1),
          error(permission_error(play, occupied_cell, 1), _),
          OccupiedCellRejected = true),
    assertion(OccupiedCellRejected == true),
    current_player(game, bob),
    board(game, [cell(1, mark(alice))|_]).

test(rules_are_reused_for_independent_games,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base), nondet]) :-
    create_game(first_game, [alice, bob]),
    create_game(second_game, [carol, dave]),
    play(first_game, 9),
    current_player(second_game, carol),
    available_actions(second_game, [
        play(second_game, 1), play(second_game, 2), play(second_game, 3),
        play(second_game, 4), play(second_game, 5), play(second_game, 6),
        play(second_game, 7), play(second_game, 8), play(second_game, 9)
    ]).

test(game_requires_two_distinct_players,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base),
      throws(error(domain_error(distinct_players, [alice, alice]), _))]) :-
    create_game(game, [alice, alice]).

:- end_tests(tic_tac_toe).
