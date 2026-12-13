:- use_module('../tic_tac_toe').
:- use_module('../board_game', [available_actions/2]).
:- use_module('../rule_engine', [clear_knowledge_base/0]).

main :-
    clear_knowledge_base,
    create_game(classic, [alice, bob]),
    available_actions(classic, Available),
    format('Jugadas legales: ~w~n', [Available]),
    play(classic, 10),
    current_player(classic, Player),
    board(classic, Board),
    format('Siguiente jugador: ~w~n', [Player]),
    format('Tablero: ~w~n', [Board]).

:- initialization(main, main).
