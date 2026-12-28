:- module(prolog_game_whitechapel, []).

:- use_module(library(error)).
:- use_module(board_game, [available_actions/2]).
:- use_module(rule_engine, [clear_knowledge_base/0]).
:- use_module(whitechapel_game, []).

:- multifile prolog_game_registry:game_metadata/2.
:- multifile prolog_game_registry:game_snapshot/4.

prolog_game_registry:game_metadata(
    letters_from_whitechapel,
    _{
        game_id:letters_from_whitechapel,
        dynamics:sequential,
        chance_mode:deterministic,
        information:imperfect,
        utility:zero_sum,
        reward_model:terminal,
        num_players:2,
        min_num_players:2,
        max_num_players:2,
        max_chance_outcomes:0,
        min_utility: -1.0,
        max_utility:1.0,
        utility_sum:0.0,
        max_game_length:671,
        num_distinct_actions:390,
        observation_shape:[1022],
        players:[jack, investigators]
    }
).

prolog_game_registry:game_snapshot(
    letters_from_whitechapel,
    InstanceId,
    Moves,
    Snapshot
) :-
    normalize_instance_id(InstanceId, GameId),
    clear_knowledge_base,
    whitechapel_game:create_game(GameId),
    maplist(replay_action(GameId), Moves),
    whitechapel_game:game_status(GameId, Status),
    encode_observation(GameId, jack, JackObservation),
    encode_observation(GameId, investigators, InvestigatorObservation),
    current_player_index(Status, GameId, CurrentPlayer),
    legal_action_ids(Status, GameId, LegalActions),
    game_returns(Status, GameId, Returns, Terminal),
    Snapshot = _{
        game_id:letters_from_whitechapel,
        instance_id:InstanceId,
        observation:JackObservation,
        observations:[JackObservation, InvestigatorObservation],
        current_player:CurrentPlayer,
        legal_actions:LegalActions,
        chance_outcomes:[],
        terminal:Terminal,
        returns:Returns
    }.

normalize_instance_id(InstanceId, GameId) :-
    (   atom(InstanceId)
    ->  GameId = InstanceId
    ;   string(InstanceId)
    ->  atom_string(GameId, InstanceId)
    ;   throw(error(
            type_error(atom_or_string, InstanceId),
            context(game_snapshot/4, 'Instance ID must be an atom or string')
        ))
    ).

replay_action(GameId, ActionId) :-
    must_be(integer, ActionId),
    whitechapel_game:current_player(GameId, Actor),
    action_term(Actor, ActionId, Action),
    whitechapel_game:play(GameId, Action).

action_term(jack, ActionId, choose_hideout(Circle)) :-
    between(0, 19, ActionId),
    Circle is ActionId + 1.
action_term(jack, ActionId, choose_crime_spot(Circle)) :-
    between(20, 39, ActionId),
    Circle is ActionId - 19.
action_term(investigators, ActionId, place_investigator(Id, Crossing)) :-
    between(40, 99, ActionId),
    Offset is ActionId - 40,
    InvestigatorIndex is Offset // 12,
    CrossingIndex is Offset mod 12,
    investigator_at(InvestigatorIndex, Id),
    crossing_at(CrossingIndex, Crossing).
action_term(jack, ActionId, move_jack(Circle)) :-
    between(100, 119, ActionId),
    Circle is ActionId - 99.
action_term(investigators, ActionId, stay(Id)) :-
    between(120, 124, ActionId),
    InvestigatorIndex is ActionId - 120,
    investigator_at(InvestigatorIndex, Id).
action_term(investigators, ActionId, move_investigator(Id, Crossing)) :-
    between(125, 184, ActionId),
    Offset is ActionId - 125,
    InvestigatorIndex is Offset // 12,
    CrossingIndex is Offset mod 12,
    investigator_at(InvestigatorIndex, Id),
    crossing_at(CrossingIndex, Crossing).
action_term(investigators, ActionId, search_clue(Id, Circle)) :-
    between(185, 284, ActionId),
    Offset is ActionId - 185,
    InvestigatorIndex is Offset // 20,
    CircleIndex is Offset mod 20,
    investigator_at(InvestigatorIndex, Id),
    Circle is CircleIndex + 1.
action_term(investigators, ActionId, arrest(Id, Circle)) :-
    between(285, 384, ActionId),
    Offset is ActionId - 285,
    InvestigatorIndex is Offset // 20,
    CircleIndex is Offset mod 20,
    investigator_at(InvestigatorIndex, Id),
    Circle is CircleIndex + 1.
action_term(investigators, ActionId, pass(Id)) :-
    between(385, 389, ActionId),
    InvestigatorIndex is ActionId - 385,
    investigator_at(InvestigatorIndex, Id).

action_id(choose_hideout(Circle), ActionId) :-
    ActionId is Circle - 1.
action_id(choose_crime_spot(Circle), ActionId) :-
    ActionId is Circle + 19.
action_id(place_investigator(Id, Crossing), ActionId) :-
    investigator_index(Id, InvestigatorIndex),
    crossing_index(Crossing, CrossingIndex),
    ActionId is 40 + InvestigatorIndex * 12 + CrossingIndex.
action_id(move_jack(Circle), ActionId) :-
    ActionId is Circle + 99.
action_id(stay(Id), ActionId) :-
    investigator_index(Id, InvestigatorIndex),
    ActionId is 120 + InvestigatorIndex.
action_id(move_investigator(Id, Crossing), ActionId) :-
    investigator_index(Id, InvestigatorIndex),
    crossing_index(Crossing, CrossingIndex),
    ActionId is 125 + InvestigatorIndex * 12 + CrossingIndex.
action_id(search_clue(Id, Circle), ActionId) :-
    investigator_index(Id, InvestigatorIndex),
    ActionId is 185 + InvestigatorIndex * 20 + Circle - 1.
action_id(arrest(Id, Circle), ActionId) :-
    investigator_index(Id, InvestigatorIndex),
    ActionId is 285 + InvestigatorIndex * 20 + Circle - 1.
action_id(pass(Id), ActionId) :-
    investigator_index(Id, InvestigatorIndex),
    ActionId is 385 + InvestigatorIndex.

investigator_at(Index, Id) :-
    whitechapel_game:investigator_ids(Ids),
    nth0(Index, Ids, Id).

investigator_index(Id, Index) :-
    whitechapel_game:investigator_ids(Ids),
    nth0(Index, Ids, Id).

crossing_at(Index, Crossing) :-
    whitechapel_game:map(_, Crossings, _),
    nth0(Index, Crossings, Crossing).

crossing_index(Crossing, Index) :-
    whitechapel_game:map(_, Crossings, _),
    nth0(Index, Crossings, Crossing).

current_player_index(finished, _, -4) :-
    !.
current_player_index(active, GameId, Index) :-
    whitechapel_game:current_player(GameId, Actor),
    actor_index(Actor, Index).

actor_index(jack, 0).
actor_index(investigators, 1).

legal_action_ids(finished, _, []) :-
    !.
legal_action_ids(active, GameId, ActionIds) :-
    available_actions(GameId, Actions),
    maplist(action_id, Actions, ActionIdsUnsorted),
    sort(ActionIdsUnsorted, ActionIds).

game_returns(active, _, [0.0, 0.0], false) :-
    !.
game_returns(finished, GameId, Returns, true) :-
    whitechapel_game:game_result(GameId, Result),
    result_returns(Result, Returns).

result_returns(winner(jack), [1.0, -1.0]).
result_returns(winner(investigators), [-1.0, 1.0]).
result_returns(draw, [0.0, 0.0]).

encode_observation(GameId, jack, Observation) :-
    whitechapel_game:observation(
        GameId,
        jack,
        observation(
            jack,
            night(Night),
            phase(Phase),
            actor(Actor),
            round(Round),
            hideout(Hideout),
            position(jack, JackPosition),
            crimes_remaining(CrimesRemaining),
            used_crime_spots(UsedCrimeSpots),
            night_crime_spots(NightCrimeSpots),
            night_trail(NightTrail),
            found_clues(FoundClues),
            checked_no_clue(CheckedNoClue),
            investigators(Investigators),
            pending_investigators(Pending),
            status(_),
            _
        )
    ),
    encode_features(
        jack, Night, Phase, Actor, Round, Hideout, JackPosition,
        CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
        FoundClues, CheckedNoClue, Investigators, Pending, Observation
    ).
encode_observation(GameId, investigators, Observation) :-
    whitechapel_game:observation(
        GameId,
        investigators,
        observation(
            investigators,
            night(Night),
            phase(Phase),
            actor(Actor),
            round(Round),
            crimes_remaining(CrimesRemaining),
            used_crime_spots(UsedCrimeSpots),
            night_crime_spots(NightCrimeSpots),
            found_clues(FoundClues),
            checked_no_clue(CheckedNoClue),
            investigators(Investigators),
            pending_investigators(Pending),
            status(_),
            _
        )
    ),
    encode_features(
        investigators, Night, Phase, Actor, Round, unset, unset,
        CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, [], FoundClues,
        CheckedNoClue, Investigators, Pending, Observation
    ).

encode_features(
    Viewer, Night, Phase, Actor, Round, Hideout, JackPosition,
    CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
    FoundClues, CheckedNoClue, Investigators, Pending, Observation
) :-
    viewer_features(Viewer, ViewerFeatures),
    phase_features(Phase, PhaseFeatures),
    one_hot(Night, 1, 4, NightFeatures),
    one_hot(Round, 0, 15, RoundFeatures),
    circle_feature(Hideout, HideoutFeatures),
    circle_feature(JackPosition, JackPositionFeatures),
    one_hot(CrimesRemaining, 0, 2, CrimesRemainingFeatures),
    circle_set_features(UsedCrimeSpots, UsedCrimeFeatures),
    circle_set_features(NightCrimeSpots, NightCrimeFeatures),
    circle_set_features(NightTrail, NightTrailFeatures),
    circle_set_features(FoundClues, FoundClueFeatures),
    circle_set_features(CheckedNoClue, CheckedNoClueFeatures),
    investigator_features(Investigators, InvestigatorFeatures),
    pending_features(Pending, PendingFeatures),
    circle_adjacency_features(CircleAdjacencyFeatures),
    crossing_adjacency_features(CrossingAdjacencyFeatures),
    crossing_circle_features(CrossingCircleFeatures),
    actor_features(Actor, ActorFeatures),
    append(
        [
            ViewerFeatures,
            PhaseFeatures,
            NightFeatures,
            RoundFeatures,
            HideoutFeatures,
            JackPositionFeatures,
            CrimesRemainingFeatures,
            UsedCrimeFeatures,
            NightCrimeFeatures,
            NightTrailFeatures,
            FoundClueFeatures,
            CheckedNoClueFeatures,
            InvestigatorFeatures,
            PendingFeatures,
            CircleAdjacencyFeatures,
            CrossingAdjacencyFeatures,
            CrossingCircleFeatures,
            ActorFeatures
        ],
        Observation
    ).

viewer_features(jack, [1.0, 0.0]).
viewer_features(investigators, [0.0, 1.0]).

phase_features(Phase, Features) :-
    findall(
        Value,
        ( member(PhaseValue, [
              choose_hideout,
              choose_crime_spot,
              place_investigators,
              jack_move,
              investigators_move,
              investigators_action
          ]),
          (Phase == PhaseValue -> Value = 1.0 ; Value = 0.0)
        ),
        Features
    ).

one_hot(Value, Min, Max, Features) :-
    findall(
        EncodedValue,
        ( between(Min, Max, Candidate),
          (Value =:= Candidate -> EncodedValue = 1.0 ; EncodedValue = 0.0)
        ),
        Features
    ).

circle_feature(unset, Features) :-
    !,
    length(Features, 20),
    maplist(=(0.0), Features).
circle_feature(Circle, Features) :-
    circle_set_features([Circle], Features).

circle_set_features(Circles, Features) :-
    findall(
        Value,
        ( between(1, 20, Circle),
          (memberchk(Circle, Circles) -> Value = 1.0 ; Value = 0.0)
        ),
        Features
    ).

investigator_features(Investigators, Features) :-
    whitechapel_game:investigator_ids(Ids),
    maplist(investigator_feature(Investigators), Ids, PlayerFeatures),
    append(PlayerFeatures, Features).

investigator_feature(Investigators, Id, Features) :-
    (   memberchk(investigator(Id, Crossing), Investigators)
    ->  crossing_index(Crossing, Position),
        one_hot(Position, 0, 11, Features)
    ;   length(Features, 12),
        maplist(=(0.0), Features)
    ).

pending_features(Pending, Features) :-
    whitechapel_game:investigator_ids(Ids),
    maplist(pending_feature(Pending), Ids, Features).

pending_feature(Pending, Id, Value) :-
    (memberchk(Id, Pending) -> Value = 1.0 ; Value = 0.0).

circle_adjacency_features(Features) :-
    findall(
        Value,
        ( between(1, 20, First),
          between(1, 20, Second),
          (whitechapel_game:circle_adjacent(First, Second)
          -> Value = 1.0
          ;  Value = 0.0)
        ),
        Features
    ).

crossing_adjacency_features(Features) :-
    findall(
        Value,
        ( between(0, 11, FirstIndex),
          between(0, 11, SecondIndex),
          crossing_at(FirstIndex, First),
          crossing_at(SecondIndex, Second),
          (whitechapel_game:crossing_adjacent(First, Second)
          -> Value = 1.0
          ;  Value = 0.0)
        ),
        Features
    ).

crossing_circle_features(Features) :-
    findall(
        Value,
        ( between(0, 11, CrossingIndex),
          crossing_at(CrossingIndex, Crossing),
          between(1, 20, Circle),
          (whitechapel_game:crossing_circle(Crossing, Circle)
          -> Value = 1.0
          ;  Value = 0.0)
        ),
        Features
    ).

actor_features(jack, [1.0, 0.0]).
actor_features(investigators, [0.0, 1.0]).
