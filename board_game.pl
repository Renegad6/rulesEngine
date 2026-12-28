:- module(board_game, [
    actions/2,
    advance_turn/1,
    available_actions/2,
    create_game/2,
    current_player/2,
    current_round/2,
    current_turn/2,
    finish_game/2,
    game_players/2,
    game_status/2,
    record_action/2,
    start_game/1
]).

:- use_module(library(error)).
:- use_module(library(pairs)).
:- use_module(library(lists)).
:- use_module(rule_engine, [
    add_fact/1,
    add_game_players/2,
    facts/1,
    infer/1,
    record_game_event/3,
    remove_fact/1,
    reset_ticks/1,
    tick/1,
    tick_count/2
]).

create_game(GameId, Players) :-
    validate_ground(GameId, create_game/2),
    must_be(list, Players),
    maplist(validate_ground_player, Players),
    length(Players, PlayerCount),
    sort(Players, UniquePlayers),
    length(UniquePlayers, UniqueCount),
    (   PlayerCount >= 2,
        PlayerCount =:= UniqueCount
    ->  true
    ;   throw(error(domain_error(distinct_players, Players),
                    context(create_game/2, 'A game needs at least two distinct players')))
    ),
    (   infer(board_game(GameId, _))
    ->  throw(error(permission_error(create, board_game, GameId),
                    context(create_game/2, 'Game ID is already in use')))
    ;   true
    ),
    add_game_players(GameId, Players),
    reset_ticks(GameId),
    add_fact(board_game(GameId, Players)),
    add_fact(game_status(GameId, waiting)),
    record_game_event(GameId, game_created, Players).

start_game(GameId) :-
    require_status(GameId, waiting, start_game/1),
    add_fact(turn_number(GameId, 1)),
    replace_status(GameId, active),
    record_game_event(GameId, game_started, true).

game_players(GameId, Players) :-
    require_game(GameId),
    infer(board_game(GameId, Players)).

game_status(GameId, Status) :-
    require_game(GameId),
    infer(game_status(GameId, Status)).

current_player(GameId, Player) :-
    require_status(GameId, active, current_player/2),
    infer(turn_number(GameId, Turn)),
    (   infer(game_turn_actor(GameId, Turn, Actor))
    ->  Player = Actor
    ;   infer(board_game(GameId, Players)),
        length(Players, PlayerCount),
        PlayerIndex is ((Turn - 1) mod PlayerCount) + 1,
        nth1(PlayerIndex, Players, Player)
    ).

current_turn(GameId, Turn) :-
    require_status(GameId, active, current_turn/2),
    infer(turn_number(GameId, Turn)).

current_round(GameId, Round) :-
    require_status(GameId, active, current_round/2),
    infer(turn_number(GameId, Turn)),
    infer(board_game(GameId, Players)),
    length(Players, PlayerCount),
    Round is ((Turn - 1) // PlayerCount) + 1.

advance_turn(GameId) :-
    require_status(GameId, active, advance_turn/1),
    infer(turn_number(GameId, Turn)),
    NextTurn is Turn + 1,
    remove_fact(turn_number(GameId, Turn)),
    add_fact(turn_number(GameId, NextTurn)),
    record_game_event(GameId, turn_advanced, turn(Turn, NextTurn)).

record_action(GameId, Action) :-
    validate_ground(Action, record_action/2),
    require_status(GameId, active, record_action/2),
    infer(turn_number(GameId, Turn)),
    current_player(GameId, Player),
    findall(Sequence,
            infer(game_action(GameId, Turn, Sequence, _, _)),
            Sequences),
    (   Sequences = []
    ->  Sequence = 1
    ;   max_list(Sequences, LastSequence),
        Sequence is LastSequence + 1
    ),
    tick(GameId),
    add_fact(game_action(GameId, Turn, Sequence, Player, Action)),
    record_game_event(
        GameId,
        action_recorded,
        action(Turn, Sequence, Player, Action)
    ).

actions(GameId, Actions) :-
    require_game(GameId),
    findall(Turn-Sequence-action(Turn, Sequence, Player, Action),
            infer(game_action(GameId, Turn, Sequence, Player, Action)),
            KeyedActions),
    keysort(KeyedActions, SortedActions),
    pairs_values(SortedActions, Actions).

available_actions(GameId, AvailableActions) :-
    require_game(GameId),
    infer(game_status(GameId, Status)),
    (   Status == active
    ->  current_turn(GameId, Turn),
        current_player(GameId, Player),
        findall(Action,
                infer(legal_action(GameId, Turn, Player, Action)),
                AvailableActions)
    ;   Status == finished
    ->  AvailableActions = []
    ;   throw(error(permission_error(active, game, GameId),
                    context(available_actions/2, 'Game has not started')))
    ).

finish_game(GameId, Result) :-
    require_status(GameId, active, finish_game/2),
    validate_result(GameId, Result),
    replace_status(GameId, finished),
    add_fact(game_result(GameId, Result)),
    record_game_event(GameId, game_finished, Result).

validate_result(_, draw) :-
    !.
validate_result(GameId, winner(Player)) :-
    !,
    game_players(GameId, Players),
    (   memberchk(Player, Players)
    ->  true
    ;   throw(error(domain_error(game_player, Player),
                    context(finish_game/2, 'Winner must be a player in this game')))
    ).
validate_result(_, Result) :-
    throw(error(domain_error(game_result, Result),
                context(finish_game/2, 'Expected winner(Player) or draw'))).

replace_status(GameId, NewStatus) :-
    infer(game_status(GameId, OldStatus)),
    remove_fact(game_status(GameId, OldStatus)),
    add_fact(game_status(GameId, NewStatus)).

require_game(GameId) :-
    validate_ground(GameId, require_game/1),
    (   infer(board_game(GameId, _))
    ->  true
    ;   throw(error(existence_error(board_game, GameId),
                    context(board_game, 'Game does not exist')))
    ).

require_status(GameId, ExpectedStatus, Context) :-
    require_game(GameId),
    infer(game_status(GameId, Status)),
    (   Status == ExpectedStatus
    ->  true
    ;   throw(error(permission_error(ExpectedStatus, game, GameId),
                    context(Context, 'Operation is not allowed in the current game status')))
    ).

validate_ground(Value, Context) :-
    (   ground(Value)
    ->  true
    ;   throw(error(instantiation_error, context(Context, Value)))
    ).

validate_ground_player(Player) :-
    validate_ground(Player, create_game/2).

run_game_until_finished(GameId, Ticks) :-
    require_game(GameId),
    tick_count(GameId, InitialTick),
    % Primer tick para estabilizar inference_complete tras create_game
    tick(GameId),
    run_ticks_loop(GameId, InitialTick, Ticks).

run_ticks_loop(GameId, InitialTick, Ticks) :-
    game_status(GameId, Status),
    (   Status == finished
    ->  tick_count(GameId, CurrentTick),
        Ticks is CurrentTick - InitialTick
    ;   facts(FactsBefore),
        tick(GameId),
        facts(FactsAfter),
        (   subtract(FactsAfter, FactsBefore, NewFacts),
            NewFacts \== []
        ->  run_ticks_loop(GameId, InitialTick, Ticks)
        ;   tick_count(GameId, CurrentTick),
            Ticks is CurrentTick - InitialTick
        )
    ).
