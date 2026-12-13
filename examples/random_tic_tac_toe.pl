:- use_module('../tic_tac_toe').
:- use_module('../board_game', [available_actions/2]).
:- use_module('../rule_engine', [clear_knowledge_base/0]).
:- use_module(library(random), [random_member/2]).

main :-
    clear_knowledge_base,
    GameId = random_match,
    create_game(GameId, [random_agent_x, random_agent_o]),
    play_until_finished(GameId).

play_until_finished(GameId) :-
    game_status(GameId, active),
    !,
    current_player(GameId, Player),
    available_actions(GameId, Actions),
    choose_and_play(Player, Actions),
    play_until_finished(GameId).
play_until_finished(GameId) :-
    game_result(GameId, Result),
    board(GameId, Board),
    format('Resultado: ~w~n', [Result]),
    format('Tablero final: ~w~n', [Board]).

choose_and_play(Player, Actions) :-
    (   Actions = [_|_]
    ->  random_member(Action, Actions),
        format('~w juega: ~w~n', [Player, Action]),
        call(Action)
    ;   throw(error(domain_error(available_actions, Actions),
                    context(play_until_finished/1, 'Active game has no legal actions')))
    ).

:- initialization(main, main).
