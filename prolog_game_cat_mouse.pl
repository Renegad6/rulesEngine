:- module(prolog_game_cat_mouse, []).

:- use_module(generic_game_engine, []).
:- use_module(cat_mouse_game, []).

:- multifile prolog_game_registry:game_metadata/2.
:- multifile prolog_game_registry:game_snapshot/4.

prolog_game_registry:game_metadata(
    cat_mouse,
    _{
        game_id:cat_mouse,
        dynamics:sequential,
        chance_mode:stochastic,
        information:imperfect,
        utility:zero_sum,
        reward_model:terminal,
        num_players:2,
        min_num_players:2,
        max_num_players:2,
        max_chance_outcomes:6,
        min_utility: -1.0,
        max_utility:1.0,
        utility_sum:0.0,
        max_game_length:17,
        num_distinct_actions:12,
        observation_shape:[222],
        players:[cat, mouse]
    }
).

prolog_game_registry:game_snapshot(cat_mouse, InstanceId, Moves, Snapshot) :-
    generic_game_engine:initial_state(cat_mouse, InitialState),
    replay_moves(Moves, InitialState, State),
    encode_observation(State, cat, CatObservation),
    encode_observation(State, mouse, MouseObservation),
    current_player_index(State, CurrentPlayer),
    legal_action_ids(State, LegalActions),
    chance_action_probabilities(State, ChanceOutcomes),
    game_returns(State, Returns, Terminal),
    Snapshot = _{
        game_id:cat_mouse,
        instance_id:InstanceId,
        observation:CatObservation,
        observations:[CatObservation, MouseObservation],
        current_player:CurrentPlayer,
        legal_actions:LegalActions,
        chance_outcomes:ChanceOutcomes,
        terminal:Terminal,
        returns:Returns
    }.

replay_moves([], State, State).
replay_moves([ActionId|Moves], State, FinalState) :-
    must_be(integer, ActionId),
    generic_game_engine:current_actor(cat_mouse, State, Actor),
    replay_action(Actor, State, ActionId, NextState),
    replay_moves(Moves, NextState, FinalState).

replay_action(chance, State, ActionId, NextState) :-
    action_term(ActionId, place_mouse(Node)),
    generic_game_engine:apply_chance_action(
        cat_mouse, State, place_mouse(Node), NextState
    ).
replay_action(player(Player), State, ActionId, NextState) :-
    action_term(ActionId, move(Node)),
    generic_game_engine:apply_action(
        cat_mouse, State, Player, move(Node), NextState
    ).

action_term(ActionId, move(Node)) :-
    between(0, 11, ActionId),
    node_at(ActionId, Node).
action_term(ActionId, place_mouse(Node)) :-
    starting_nodes(StartingNodes),
    nth0(ActionId, StartingNodes, Node).

action_id(move(Node), ActionId) :-
    node_index(Node, ActionId).
action_id(place_mouse(Node), ActionId) :-
    starting_nodes(StartingNodes),
    nth0(ActionId, StartingNodes, Node).

starting_nodes([garden, park, bridge, canal, mill, square]).

node_index(Node, Index) :-
    cat_mouse_game:map(Nodes, _),
    nth0(Index, Nodes, node(Node, _)).

node_at(Index, Node) :-
    cat_mouse_game:map(Nodes, _),
    nth0(Index, Nodes, node(Node, _)).

current_player_index(State, -4) :-
    generic_game_engine:is_terminal(cat_mouse, State),
    !.
current_player_index(State, Index) :-
    generic_game_engine:current_actor(cat_mouse, State, Actor),
    actor_index(Actor, Index).

actor_index(chance, -1).
actor_index(player(Player), Index) :-
    player_index(Player, Index).
player_index(cat, 0).
player_index(mouse, 1).

legal_action_ids(State, []) :-
    generic_game_engine:is_terminal(cat_mouse, State),
    !.
legal_action_ids(State, ActionIds) :-
    generic_game_engine:current_actor(cat_mouse, State, Actor),
    generic_game_engine:available_actions(cat_mouse, State, Actor, Actions),
    maplist(action_id, Actions, ActionIdsUnsorted),
    sort(ActionIdsUnsorted, ActionIds).

chance_action_probabilities(State, Outcomes) :-
    generic_game_engine:is_terminal(cat_mouse, State),
    !,
    Outcomes = [].
chance_action_probabilities(State, Outcomes) :-
    generic_game_engine:current_actor(cat_mouse, State, Actor),
    (   Actor == chance
    ->  generic_game_engine:chance_outcomes(
            cat_mouse, State, ActionProbabilities
        ),
        maplist(chance_outcome_json, ActionProbabilities, Outcomes)
    ;   Outcomes = []
    ).

chance_outcome_json(Action-Probability, _{
    action:ActionId,
    probability:Probability
}) :-
    action_id(Action, ActionId).

game_returns(State, Returns, Terminal) :-
    generic_game_engine:game_result(cat_mouse, State, Result),
    (   Result == ongoing
    ->  Returns = [0.0, 0.0],
        Terminal = false
    ;   Result = finished(GameResult),
        result_returns(GameResult, Returns),
        Terminal = true
    ).

result_returns(winner(cat), [1.0, -1.0]).
result_returns(winner(mouse), [-1.0, 1.0]).
result_returns(draw, [0.0, 0.0]).

encode_observation(
    cat_mouse_state(
        Round, Actor, CatPosition, MousePosition, Hint, _, FoundTrails,
        BeliefHistories, _
    ),
    Viewer,
    Observation
) :-
    viewer_features(Viewer, ViewerFeatures),
    node_features(CatPosition, CatFeatures),
    visible_mouse_features(Viewer, MousePosition, MouseFeatures),
    hint_features(Hint, HintFeatures),
    found_trail_features(FoundTrails, TrailFeatures),
    cat_mouse_game:possible_mouse_nodes(BeliefHistories, PossibleNodes),
    possible_position_features(PossibleNodes, BeliefFeatures),
    round_features(Round, RoundFeatures),
    exit_features(ExitFeatures),
    adjacency_features(AdjacencyFeatures),
    actor_features(Actor, ActorFeatures),
    append(
        [
            ViewerFeatures,
            CatFeatures,
            MouseFeatures,
            HintFeatures,
            TrailFeatures,
            BeliefFeatures,
            RoundFeatures,
            ExitFeatures,
            AdjacencyFeatures,
            ActorFeatures
        ],
        Observation
    ).

viewer_features(cat, [1.0, 0.0]).
viewer_features(mouse, [0.0, 1.0]).
viewer_features(public, [0.0, 0.0]).

visible_mouse_features(mouse, MousePosition, Features) :-
    !,
    node_features(MousePosition, Features).
visible_mouse_features(_, _, Features) :-
    length(Features, 12),
    maplist(=(0.0), Features).

node_features(Node, Features) :-
    findall(
        Value,
        ( between(0, 11, Index),
          ( node_index(Node, Index) -> Value = 1.0 ; Value = 0.0 )
        ),
        Features
    ).

hint_features(Hint, Features) :-
    findall(
        Value,
        ( member(Sector, [none, north, central, west, east]),
          ( Sector == Hint -> Value = 1.0 ; Value = 0.0 )
        ),
        Features
    ).

found_trail_features(FoundTrails, Features) :-
    findall(
        Value,
        ( between(0, 11, Index),
          node_at(Index, Node),
          ( memberchk(Node, FoundTrails) -> Value = 1.0 ; Value = 0.0 )
        ),
        Features
    ).

possible_position_features(PossibleNodes, Features) :-
    findall(
        Value,
        ( between(0, 11, Index),
          node_at(Index, Node),
          ( memberchk(Node, PossibleNodes) -> Value = 1.0 ; Value = 0.0 )
        ),
        Features
    ).

round_features(Round, Features) :-
    findall(
        Value,
        ( between(1, 8, ValueRound),
          ( Round =:= ValueRound -> Value = 1.0 ; Value = 0.0 )
        ),
        Features
    ).

exit_features(Features) :-
    cat_mouse_game:map(_, Exits),
    findall(
        Value,
        ( between(0, 11, Index),
          node_at(Index, Node),
          ( memberchk(Node, Exits) -> Value = 1.0 ; Value = 0.0 )
        ),
        Features
    ).

adjacency_features(Features) :-
    findall(
        Value,
        ( between(0, 11, FirstIndex),
          between(0, 11, SecondIndex),
          node_at(FirstIndex, First),
          node_at(SecondIndex, Second),
          ( cat_mouse_game:adjacent(First, Second)
          -> Value = 1.0
          ;  Value = 0.0
          )
        ),
        Features
    ).

actor_features(chance, [0.0, 0.0, 1.0]) :-
    !.
actor_features(mouse, [1.0, 0.0, 0.0]) :-
    !.
actor_features(cat, [0.0, 1.0, 0.0]) :-
    !.
actor_features(_, [0.0, 0.0, 0.0]).
