:- module(prolog_game_tic_tac_toe, []).

:- use_module(library(error)).
:- use_module(board_game, [available_actions/2]).
:- use_module(rule_engine, [clear_knowledge_base/0]).
:- use_module(tic_tac_toe).

:- multifile prolog_game_registry:game_metadata/2.
:- multifile prolog_game_registry:game_snapshot/4.

prolog_game_registry:game_metadata(
    prolog_tic_tac_toe,
    _{
        game_id:prolog_tic_tac_toe,
        dynamics:sequential,
        chance_mode:deterministic,
        information:perfect,
        utility:zero_sum,
        reward_model:terminal,
        num_players:2,
        min_num_players:2,
        max_num_players:2,
        max_chance_outcomes:0,
        min_utility: -1.0,
        max_utility:1.0,
        utility_sum:0.0,
        max_game_length:9,
        num_distinct_actions:9,
        observation_shape:[3, 3, 3],
        players:[player_0, player_1]
    }
).

prolog_game_registry:game_snapshot(
    prolog_tic_tac_toe,
    InstanceId,
    Moves,
    Snapshot
) :-
    atom_string(GameId, InstanceId),
    clear_knowledge_base,
    tic_tac_toe:create_game(GameId, [player_0, player_1]),
    maplist(replay_action(GameId), Moves),
    tic_tac_toe:game_status(GameId, Status),
    tic_tac_toe:board(GameId, Board),
    board_observation(Board, Observation),
    current_player_index(Status, GameId, CurrentPlayerIndex),
    available_actions(GameId, Actions),
    maplist(action_index, Actions, LegalActions),
    game_returns(Status, GameId, Returns),
    (Status == finished -> Terminal = true ; Terminal = false),
    Snapshot = _{
        game_id:prolog_tic_tac_toe,
        instance_id:InstanceId,
        observation:Observation,
        current_player:CurrentPlayerIndex,
        legal_actions:LegalActions,
        terminal:Terminal,
        returns:Returns
    }.

replay_action(GameId, ActionIndex) :-
    must_be(integer, ActionIndex),
    (   between(0, 8, ActionIndex)
    ->  Cell is ActionIndex + 1,
        tic_tac_toe:play(GameId, Cell)
    ;   throw(error(domain_error(action_id, ActionIndex),
                    context(replay_action/2, 'Action ID must be between 0 and 8')))
    ).

action_index(play(_, Cell), ActionIndex) :-
    ActionIndex is Cell - 1.

current_player_index(active, GameId, 0) :-
    tic_tac_toe:current_player(GameId, player_0),
    !.
current_player_index(active, GameId, 1) :-
    tic_tac_toe:current_player(GameId, player_1),
    !.
current_player_index(finished, _, -4).

game_returns(active, _, [0.0, 0.0]) :-
    !.
game_returns(finished, GameId, Returns) :-
    tic_tac_toe:game_result(GameId, Result),
    result_returns(Result, Returns).

result_returns(draw, [0.0, 0.0]).
result_returns(winner(player_0), [1.0, -1.0]).
result_returns(winner(player_1), [-1.0, 1.0]).

board_observation(Board, Observation) :-
    findall(Value,
            ( between(0, 2, Plane),
              between(1, 9, Cell),
              observation_value(Board, Plane, Cell, Value)
            ),
            Observation).

observation_value(Board, Plane, Cell, Value) :-
    memberchk(cell(Cell, Content), Board),
    (   Content == empty
    ->  CellPlane = 0
    ;   Content == mark(player_0)
    ->  CellPlane = 1
    ;   Content == mark(player_1)
    ->  CellPlane = 2
    ),
    (Plane =:= CellPlane -> Value = 1.0 ; Value = 0.0).
prolog_game_registry:initial_state(
    prolog_tic_tac_toe,
    State
) :-
    tic_tac_toe:initial_state(State).

prolog_game_registry:apply_move(
    prolog_tic_tac_toe,
    State,
    Player,
    Cell,
    NewState
) :-
    tic_tac_toe:apply_move(State, Player, Cell, NewState).

prolog_game_registry:state_snapshot(
    prolog_tic_tac_toe,
    State,
    Snapshot
) :-
    tic_tac_toe:state_snapshot(State, Snapshot).
