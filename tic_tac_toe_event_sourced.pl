:- module(tic_tac_toe_event_sourced, [
    available_actions/2,
    board/2,
    create_game/1,
    create_game/2,
    current_player/2,
    current_turn/3,
    events/2,
    game_result/2,
    game_status/2,
    play/2
]).

:- use_module(library(error)).
:- use_module(rule_engine, [
    add_fact/1,
    add_rule/3,
    facts/1,
    infer/1
]).

create_game(GameId) :-
    create_game(GameId, [player_0, player_1]).

create_game(GameId, Players) :-
    must_be(ground, GameId),
    must_be(list, Players),
    (   Players = [FirstPlayer, SecondPlayer],
        FirstPlayer \== SecondPlayer,
        ground(FirstPlayer),
        ground(SecondPlayer)
    ->  true
    ;   throw(error(
            domain_error(two_distinct_players, Players),
            context(create_game/2, 'Tic-tac-toe needs two distinct ground players')
        ))
    ),
    register_rules,
    (   infer(event_ttt_game(GameId, _))
    ->  throw(error(
            permission_error(create, tic_tac_toe, GameId),
            context(create_game/2, 'Game ID is already in use')
        ))
    ;   true
    ),
    add_fact(event_ttt_game(GameId, Players)),
    add_fact(event_ttt_next_player(GameId, FirstPlayer, SecondPlayer)),
    add_fact(event_ttt_next_player(GameId, SecondPlayer, FirstPlayer)),
    forall(between(1, 9, Cell), add_fact(event_ttt_cell_index(GameId, Cell))),
    maplist(add_winning_line(GameId), [
        line(1, 2, 3), line(4, 5, 6), line(7, 8, 9),
        line(1, 4, 7), line(2, 5, 8), line(3, 6, 9),
        line(1, 5, 9), line(3, 5, 7)
    ]),
    add_fact(game_event(GameId, 0, 0, system, start(FirstPlayer))),
    infer(event_ttt_game_version(GameId, 1)).

current_player(GameId, Player) :-
    current_turn(GameId, _, Player).

current_turn(GameId, Turn, Player) :-
    require_game(GameId),
    current_version(GameId, Version),
    (   infer(event_ttt_turn_started(GameId, Version, Player))
    ->  Turn = Version
    ;   throw(error(
            permission_error(read, current_turn, GameId),
            context(current_turn/3, 'The game has already finished')
        ))
    ).

available_actions(GameId, Actions) :-
    require_game(GameId),
    current_version(GameId, Version),
    (   infer(event_ttt_game_active(GameId, Version))
    ->  infer(event_ttt_turn_started(GameId, Version, Player)),
        findall(
            play(Cell),
            infer(event_ttt_legal_action(GameId, Version, Player, Cell)),
            UnsortedActions
        ),
        sort(UnsortedActions, Actions)
    ;   Actions = []
    ).

board(GameId, Board) :-
    require_game(GameId),
    current_version(GameId, Version),
    findall(
        cell(Cell, Content),
        ( between(1, 9, Cell),
          infer(event_ttt_cell(GameId, Version, Cell, Content))
        ),
        Board
    ).

game_status(GameId, Status) :-
    require_game(GameId),
    current_version(GameId, Version),
    (   infer(event_ttt_result(GameId, Version, _))
    ->  Status = finished
    ;   Status = active
    ).

game_result(GameId, Result) :-
    require_game(GameId),
    current_version(GameId, Version),
    (   infer(event_ttt_result(GameId, Version, Result))
    ->  true
    ;   throw(error(
            permission_error(read, game_result, GameId),
            context(game_result/2, 'The game has not finished')
        ))
    ).

events(GameId, Events) :-
    require_game(GameId),
    facts(Facts),
    findall(
        event(EventId, Turn, Actor, Action),
        member(game_event(GameId, EventId, Turn, Actor, Action), Facts),
        UnsortedEvents
    ),
    sort(UnsortedEvents, Events).

play(GameId, Cell) :-
    require_game(GameId),
    must_be(integer, Cell),
    (   between(1, 9, Cell)
    ->  true
    ;   throw(error(
            domain_error(board_cell, Cell),
            context(play/2, 'Cell must be between 1 and 9')
        ))
    ),
    current_turn(GameId, Turn, Player),
    (   infer(event_ttt_legal_action(GameId, Turn, Player, Cell))
    ->  true
    ;   throw(error(
            permission_error(play, illegal_action, Cell),
            context(play/2, 'The cell is not available')
        ))
    ),
    add_fact(game_event(GameId, Turn, Turn, Player, play(Cell))),
    infer(event_ttt_accepted_play(GameId, Turn, Player, Cell)),
    NextVersion is Turn + 1,
    infer(event_ttt_game_version(GameId, NextVersion)).

register_rules :-
    add_rule(event_ttt_start_turn_rule,
             event_ttt_turn_started(GameId, 1, FirstPlayer),
             [
                 game_event(GameId, 0, 0, system, start(FirstPlayer))
             ]),
    add_rule(event_ttt_start_version_rule,
             event_ttt_game_version(GameId, 1),
             [
                 game_event(GameId, 0, 0, system, start(_))
             ]),
    add_rule(event_ttt_start_active_rule,
             event_ttt_game_active(GameId, 1),
             [
                 game_event(GameId, 0, 0, system, start(_))
             ]),
    add_rule(event_ttt_start_cell_rule,
             event_ttt_cell(GameId, 1, Cell, empty),
             [
                 game_event(GameId, 0, 0, system, start(_)),
                 event_ttt_cell_index(GameId, Cell)
             ]),
    add_rule(event_ttt_legal_action_rule,
             event_ttt_legal_action(GameId, Turn, Player, Cell),
             [
                 event_ttt_game_active(GameId, Turn),
                 event_ttt_turn_started(GameId, Turn, Player),
                 event_ttt_cell(GameId, Turn, Cell, empty)
             ]),
    add_rule(event_ttt_accept_play_rule,
             event_ttt_accepted_play(GameId, Turn, Player, Cell),
             [
                 game_event(GameId, Turn, Turn, Player, play(Cell)),
                 event_ttt_legal_action(GameId, Turn, Player, Cell)
             ]),
    add_rule(event_ttt_place_mark_rule,
             event_ttt_cell(GameId, NextVersion, Cell, mark(Player)),
             [
                 event_ttt_accepted_play(GameId, Turn, Player, Cell),
                 test(NextVersion is Turn + 1)
             ]),
    add_rule(event_ttt_copy_cell_rule,
             event_ttt_cell(GameId, NextVersion, OtherCell, Content),
             [
                 event_ttt_accepted_play(GameId, Turn, Player, Cell),
                 event_ttt_cell(GameId, Turn, OtherCell, Content),
                 test(OtherCell \== Cell),
                 test(NextVersion is Turn + 1)
             ]),
    add_rule(event_ttt_advance_version_rule,
             event_ttt_game_version(GameId, NextVersion),
             [
                 event_ttt_accepted_play(GameId, Turn, _, _),
                 test(NextVersion is Turn + 1)
             ]),
    add_rule(event_ttt_winner_rule,
             event_ttt_winner(GameId, Version, Player),
             [
                 event_ttt_winning_line(GameId, A, B, C),
                 event_ttt_cell(GameId, Version, A, mark(Player)),
                 event_ttt_cell(GameId, Version, B, mark(Player)),
                 event_ttt_cell(GameId, Version, C, mark(Player))
             ]),
    add_rule(event_ttt_full_board_rule,
             event_ttt_full_board(GameId, Version),
             [
                 event_ttt_cell(GameId, Version, 1, mark(_)),
                 event_ttt_cell(GameId, Version, 2, mark(_)),
                 event_ttt_cell(GameId, Version, 3, mark(_)),
                 event_ttt_cell(GameId, Version, 4, mark(_)),
                 event_ttt_cell(GameId, Version, 5, mark(_)),
                 event_ttt_cell(GameId, Version, 6, mark(_)),
                 event_ttt_cell(GameId, Version, 7, mark(_)),
                 event_ttt_cell(GameId, Version, 8, mark(_)),
                 event_ttt_cell(GameId, Version, 9, mark(_))
             ]),
    add_rule(event_ttt_win_result_rule,
             event_ttt_result(GameId, Version, winner(Player)),
             [
                 event_ttt_winner(GameId, Version, Player)
             ]),
    add_rule(event_ttt_draw_result_rule,
             event_ttt_result(GameId, Version, draw),
             [
                 event_ttt_full_board(GameId, Version),
                 test(tic_tac_toe_event_sourced:no_winner(GameId, Version))
             ]),
    add_rule(event_ttt_next_turn_rule,
             event_ttt_turn_started(GameId, NextVersion, NextPlayer),
             [
                 event_ttt_accepted_play(GameId, Turn, Player, _),
                 event_ttt_next_player(GameId, Player, NextPlayer),
                 event_ttt_cell(GameId, NextVersion, _, empty),
                 test(NextVersion is Turn + 1),
                 test(tic_tac_toe_event_sourced:no_winner(GameId, NextVersion))
             ]),
    add_rule(event_ttt_next_active_rule,
             event_ttt_game_active(GameId, NextVersion),
             [
                 event_ttt_turn_started(GameId, NextVersion, _)
             ]).

no_winner(GameId, Version) :-
    facts(Facts),
    \+ member(event_ttt_winner(GameId, Version, _), Facts).

current_version(GameId, Version) :-
    findall(
        FoundVersion,
        infer(event_ttt_game_version(GameId, FoundVersion)),
        Versions
    ),
    max_list(Versions, Version).

require_game(GameId) :-
    must_be(ground, GameId),
    (   infer(event_ttt_game(GameId, _))
    ->  true
    ;   throw(error(
            existence_error(tic_tac_toe, GameId),
            context(tic_tac_toe_event_sourced, 'Game does not exist')
        ))
    ).

add_winning_line(GameId, line(A, B, C)) :-
    add_fact(event_ttt_winning_line(GameId, A, B, C)).
