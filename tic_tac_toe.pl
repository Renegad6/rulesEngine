:- module(tic_tac_toe, [
    apply_move/4,
    board/2,
    create_game/2,
    current_player/2,
    game_result/2,
    game_status/2,
    initial_state/1,
    play/2
]).

:- use_module(library(error)).
:- use_module(board_game, [
    advance_turn/1,
    finish_game/2,
    record_action/2,
    start_game/1
]).
:- use_module(rule_engine, [add_fact/1, add_rule/3, infer/1]).

create_game(GameId, Players) :-
    validate_ground(GameId, create_game/2),
    must_be(list, Players),
    (   Players = [PlayerOne, PlayerTwo]
    ->  true
    ;   throw(error(domain_error(two_players, Players),
                    context(create_game/2, 'Tic-tac-toe requires exactly two players')))
    ),
    maplist(validate_player, Players),
    (   PlayerOne == PlayerTwo
    ->  throw(error(domain_error(distinct_players, Players),
                    context(create_game/2, 'Players must be distinct')))
    ;   true
    ),
    (   infer(ttt_players(GameId, _))
    ->  throw(error(permission_error(create, tic_tac_toe, GameId),
                    context(create_game/2, 'Game ID is already in use')))
    ;   true
    ),
    register_rules,
    board_game:create_game(GameId, Players),
    add_fact(ttt_players(GameId, Players)),
    add_fact(ttt_turn(GameId, 1, PlayerOne)),
    maplist(add_initial_cell(GameId), [1,2,3,4,5,6,7,8,9]),
    maplist(add_winning_line(GameId), [
        line(1,2,3), line(4,5,6), line(7,8,9),
        line(1,4,7), line(2,5,8), line(3,6,9),
        line(1,5,9), line(3,5,7)
    ]),
    start_game(GameId).

board(GameId, Cells) :-
    require_game(GameId),
    current_position(GameId, Turn, _),
    findall(cell(Cell, Content),
            ( between(1, 9, Cell),
              infer(ttt_cell(GameId, Turn, Cell, Content))
            ),
            Cells).

current_player(GameId, Player) :-
    require_game(GameId),
    board_game:current_player(GameId, Player).

game_status(GameId, Status) :-
    require_game(GameId),
    board_game:game_status(GameId, Status).

game_result(GameId, Result) :-
    require_game(GameId),
    current_position(GameId, Turn, _),
    (   once(infer(ttt_winner(GameId, Turn, Winner)))
    ->  Result = winner(Winner)
    ;   once(infer(ttt_full_board(GameId, Turn)))
    ->  Result = draw
    ;   throw(error(permission_error(read, game_result, GameId),
                    context(game_result/2, 'Game has not finished')))
    ).

play(GameId, Cell) :-
    require_game(GameId),
    must_be(integer, Cell),
    (   between(1, 9, Cell)
    ->  true
    ;   throw(error(domain_error(board_cell, Cell),
                    context(play/2, 'Cell must be between 1 and 9')))
    ),
    (   board_game:game_status(GameId, active)
    ->  true
    ;   throw(error(permission_error(play, finished_game, GameId),
                    context(play/2, 'No moves are allowed after the game ends')))
    ),
    board_game:current_turn(GameId, Turn),
    board_game:current_player(GameId, Player),
    board_game:available_actions(GameId, AvailableActions),
    (   memberchk(play(GameId, Cell), AvailableActions)
    ->  true
    ;   throw(error(permission_error(play, occupied_cell, Cell),
                    context(play/2, 'Cell is not available')))
    ),
    add_fact(ttt_move_request(GameId, Turn, Player, Cell)),
    once(infer(ttt_accepted_move(GameId, Turn, Player, Cell))),
    record_action(GameId, mark(Cell)),
    NextTurn is Turn + 1,
    (   once(infer(ttt_winner(GameId, NextTurn, Winner)))
    ->  finish_game(GameId, winner(Winner))
    ;   once(infer(ttt_full_board(GameId, NextTurn)))
    ->  finish_game(GameId, draw)
    ;   advance_turn(GameId)
    ).

register_rules :-
    add_rule(ttt_legal_move_rule,
             legal_action(GameId, Turn, Player, play(GameId, Cell)),
             [
                 ttt_turn(GameId, Turn, Player),
                 ttt_cell(GameId, Turn, Cell, empty)
             ]),
    add_rule(ttt_accept_move_rule,
             ttt_accepted_move(GameId, Turn, Player, Cell),
             [
                 ttt_move_request(GameId, Turn, Player, Cell),
                 legal_action(GameId, Turn, Player, play(GameId, Cell))
             ]),
    add_rule(ttt_place_mark_rule,
             ttt_cell(GameId, NextTurn, Cell, mark(Player)),
             [
                 ttt_accepted_move(GameId, Turn, Player, Cell),
                 test(NextTurn is Turn + 1)
             ]),
    add_rule(ttt_copy_cell_rule,
             ttt_cell(GameId, NextTurn, OtherCell, Content),
             [
                 ttt_accepted_move(GameId, Turn, Player, Cell),
                 ttt_cell(GameId, Turn, OtherCell, Content),
                 test(OtherCell \== Cell),
                 test(NextTurn is Turn + 1)
             ]),
    add_rule(ttt_next_player_rule,
             ttt_next_player(GameId, Player, NextPlayer),
             [
                 ttt_players(GameId, [Player, NextPlayer]),
                 test(Player \== NextPlayer)
             ]),
    add_rule(ttt_next_player_rule,
             ttt_next_player(GameId, Player, NextPlayer),
             [
                 ttt_players(GameId, [NextPlayer, Player]),
                 test(Player \== NextPlayer)
             ]),
    add_rule(ttt_next_turn_rule,
             ttt_turn(GameId, NextTurn, NextPlayer),
             [
                 ttt_accepted_move(GameId, Turn, Player, _),
                 ttt_next_player(GameId, Player, NextPlayer),
                 test(NextTurn is Turn + 1)
             ]),
    add_rule(ttt_winner_rule,
             ttt_winner(GameId, Turn, Player),
             [
                 ttt_winning_line(GameId, A, B, C),
                 ttt_cell(GameId, Turn, A, mark(Player)),
                 ttt_cell(GameId, Turn, B, mark(Player)),
                 ttt_cell(GameId, Turn, C, mark(Player))
             ]),
    add_rule(ttt_full_board_rule,
             ttt_full_board(GameId, Turn),
             [
                 ttt_cell(GameId, Turn, 1, mark(_)),
                 ttt_cell(GameId, Turn, 2, mark(_)),
                 ttt_cell(GameId, Turn, 3, mark(_)),
                 ttt_cell(GameId, Turn, 4, mark(_)),
                 ttt_cell(GameId, Turn, 5, mark(_)),
                 ttt_cell(GameId, Turn, 6, mark(_)),
                 ttt_cell(GameId, Turn, 7, mark(_)),
                 ttt_cell(GameId, Turn, 8, mark(_)),
                 ttt_cell(GameId, Turn, 9, mark(_))
             ]).

current_position(GameId, Turn, Player) :-
    findall(Version, infer(ttt_turn(GameId, Version, _)), Versions),
    max_list(Versions, Turn),
    infer(ttt_turn(GameId, Turn, Player)).

require_game(GameId) :-
    validate_ground(GameId, tic_tac_toe),
    (   infer(ttt_players(GameId, _))
    ->  true
    ;   throw(error(existence_error(tic_tac_toe, GameId),
                    context(tic_tac_toe, 'Game does not exist')))
    ).

add_initial_cell(GameId, Cell) :-
    add_fact(ttt_cell(GameId, 1, Cell, empty)).

add_winning_line(GameId, line(A, B, C)) :-
    add_fact(ttt_winning_line(GameId, A, B, C)).

validate_player(Player) :-
    validate_ground(Player, create_game/2).

validate_ground(Value, Context) :-
    (   ground(Value)
    ->  true
    ;   throw(error(instantiation_error, context(Context, Value)))
    ).

initial_state(State) :-
    State = [
        cell(1, empty), cell(2, empty), cell(3, empty),
        cell(4, empty), cell(5, empty), cell(6, empty),
        cell(7, empty), cell(8, empty), cell(9, empty)
    ].

apply_move(State, Player, Cell, NewState) :-
    must_be(list, State),
    must_be(integer, Cell),
    must_be(ground, Player),
    (   member(cell(Cell, empty), State)
    ->  maplist(place_or_copy(Cell, Player), State, NewState)
    ;   throw(error(permission_error(play, occupied_cell, Cell),
                    context(apply_move/4, 'Cell is not empty')))
    ).

place_or_copy(Cell, Player, cell(Cell, empty), cell(Cell, mark(Player))) :- !.
place_or_copy(_, _, cell(Other, Content), cell(Other, Content)).
