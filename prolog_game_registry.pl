:- module(prolog_game_registry, [
    available_games/1,
    game_info/2,
    replay_game/4
]).

:- use_module(library(error)).

:- multifile game_metadata/2.
:- multifile game_snapshot/4.

available_games(GameIds) :-
    findall(GameId, game_metadata(GameId, _), FoundIds),
    sort(FoundIds, GameIds).

game_info(GameIdValue, Metadata) :-
    normalize_game_id(GameIdValue, GameId),
    (   once(game_metadata(GameId, Metadata))
    ->  true
    ;   throw(error(existence_error(game_id, GameId),
                    context(game_info/2, 'Game ID is not registered')))
    ).

replay_game(GameIdValue, InstanceId, Moves, Snapshot) :-
    normalize_game_id(GameIdValue, GameId),
    must_be(ground, InstanceId),
    must_be(list, Moves),
    game_info(GameId, _),
    (   once(game_snapshot(GameId, InstanceId, Moves, Snapshot))
    ->  true
    ;   throw(error(existence_error(game_snapshot, GameId-Moves),
                    context(replay_game/4, 'Game provider could not replay moves')))
    ).

normalize_game_id(GameId, GameId) :-
    atom(GameId),
    !.
normalize_game_id(GameIdString, GameId) :-
    string(GameIdString),
    !,
    atom_string(GameId, GameIdString).
normalize_game_id(GameId, _) :-
    throw(error(type_error(atom, GameId),
                context(game_info/2, 'Game ID must be an atom or string'))).
