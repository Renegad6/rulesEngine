:- use_module('../board_game').
:- use_module('../rule_engine', [add_rule/3, clear_knowledge_base/0, infer/1]).

main :-
    clear_knowledge_base,
    create_game(chess, [alice, bob]),
    start_game(chess),
    record_action(chess, move(e2, e4)),
    advance_turn(chess),
    record_action(chess, move(e7, e5)),
    add_rule(player_made_a_move, moved_in(GameId, Player), [
        game_action(GameId, _, _, Player, move(_, _))
    ]),
    findall(Player, infer(moved_in(chess, Player)), Players),
    current_player(chess, CurrentPlayer),
    actions(chess, Actions),
    format('Jugadores que movieron: ~w~n', [Players]),
    format('Jugador del turno actual: ~w~n', [CurrentPlayer]),
    format('Acciones: ~w~n', [Actions]).

:- initialization(main, main).
