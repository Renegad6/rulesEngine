:- module(prolog_game_registry, [
    available_games/1,
    game_apply_move/5,
    game_info/2,
    game_initial_state/2,
    game_state_snapshot/3,
    replay_game/4,
    replay_game/5
]).

:- use_module(library(error)).

:- multifile game_metadata/2.
:- multifile game_snapshot/4.
:- multifile initial_state/2.
:- multifile apply_move/5.
:- multifile state_snapshot/3.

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

replay_game(GameId, InstanceId, Moves, ViewerValue, Snapshot) :-
    replay_game(GameId, InstanceId, Moves, FullSnapshot),
    normalize_viewer(ViewerValue, Viewer),
    game_info(GameId, Metadata),
    get_dict(players, Metadata, Players),
    (   nth0(ViewerIndex, Players, Viewer)
    ->  true
    ;   throw(error(domain_error(game_viewer, Viewer),
                    context(replay_game/5, 'Viewer must be a game player')))
    ),
    (   get_dict(observations, FullSnapshot, Observations)
    ->  nth0(ViewerIndex, Observations, Observation),
        del_dict(observations, FullSnapshot, _, PlayerSnapshot)
    ;   get_dict(observation, FullSnapshot, Observation)
    ->  PlayerSnapshot = FullSnapshot
    ),
    Snapshot = PlayerSnapshot.put(_{
        observation:Observation,
        viewer:Viewer
    }).


game_initial_state(GameIdValue, State) :-
    normalize_game_id(GameIdValue, GameId),
    game_info(GameId, _),
    (   once(initial_state(GameId, State))
    ->  true
    ;   throw(error(existence_error(initial_state, GameId),
                    context(game_initial_state/2, 'Game provider does not support initial_state')))
    ).

game_apply_move(GameIdValue, State, Player, Cell, NewState) :-
    normalize_game_id(GameIdValue, GameId),
    game_info(GameId, _),
    must_be(list, State),
    (   once(apply_move(GameId, State, Player, Cell, NewState))
    ->  true
    ;   throw(error(existence_error(apply_move, GameId-State),
                    context(game_apply_move/5, 'Game provider could not apply move')))
    ).

game_state_snapshot(GameIdValue, State, Snapshot) :-
    normalize_game_id(GameIdValue, GameId),
    game_info(GameId, _),
    must_be(list, State),
    (   once(state_snapshot(GameId, State, Snapshot))
    ->  true
    ;   throw(error(existence_error(state_snapshot, GameId-State),
                    context(game_state_snapshot/3, 'Game provider does not support state_snapshot')))
    ).

normalize_viewer(Viewer, Viewer) :-
    atom(Viewer),
    !.
normalize_viewer(ViewerString, Viewer) :-
    string(ViewerString),
    !,
    atom_string(Viewer, ViewerString).
normalize_viewer(Viewer, _) :-
    throw(error(type_error(atom, Viewer),
                context(replay_game/5, 'Viewer must be a player name'))).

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
