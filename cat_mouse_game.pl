:- module(cat_mouse_game, [
    adjacent/2,
    chance_outcomes/2,
    create_game/1,
    create_game/2,
    current_player/2,
    game_id/1,
    game_result/2,
    game_status/2,
    map/2,
    observation/3,
    play/2,
    possible_mouse_nodes/2,
    state/2
]).

:- use_module(library(error)).
:- use_module(board_game, [
    advance_turn/1,
    finish_game/2,
    record_action/2,
    start_game/1
]).
:- use_module(rule_engine, [add_fact/1, add_rule/3, infer/1]).

game_id(cat_mouse).

starting_nodes([garden, canal]).

create_game(GameId) :-
    create_game(GameId, [cat, mouse]).

create_game(GameId, Players) :-
    validate_ground(GameId, create_game/2),
    must_be(list, Players),
    (   Players == [cat, mouse]
    ->  true
    ;   throw(error(domain_error(cat_mouse_players, Players),
                    context(create_game/2, 'Cat and Mouse requires players [cat, mouse]')))
    ),
    (   infer(cm_players(GameId, _))
    ->  throw(error(permission_error(create, cat_mouse, GameId),
                    context(create_game/2, 'Game ID is already in use')))
    ;   true
    ),
    register_rules,
    board_game:create_game(GameId, Players),
    add_fact(cm_players(GameId, Players)),
    starting_nodes(StartingNodes),
    forall(member(Node, StartingNodes), add_fact(cm_starting_node(GameId, Node))),
    forall(adjacent(First, Second), add_fact(cm_adjacent(GameId, First, Second))),
    InitialState = cat_mouse_state(
        1, chance, clock, unset, none, [], [], [], running
    ),
    add_fact(cm_state(GameId, 1, InitialState)),
    start_game(GameId).

current_player(GameId, Player) :-
    require_game(GameId),
    board_game:current_player(GameId, Player).

game_status(GameId, Status) :-
    require_game(GameId),
    board_game:game_status(GameId, Status).

game_result(GameId, Result) :-
    require_game(GameId),
    current_version(GameId, Turn),
    (   once(infer(cm_result(GameId, Turn, Result)))
    ->  true
    ;   throw(error(permission_error(read, game_result, GameId),
                    context(game_result/2, 'Game has not finished')))
    ).

state(GameId, State) :-
    require_game(GameId),
    current_version(GameId, Turn),
    infer(cm_state(GameId, Turn, State)).

chance_outcomes(GameId, Outcomes) :-
    require_game(GameId),
    current_version(GameId, Turn),
    findall(
        Action-Probability,
        infer(cm_chance_outcome(GameId, Turn, Action, Probability)),
        RawOutcomes
    ),
    sort(RawOutcomes, Outcomes).

observation(GameId, Viewer, Observation) :-
    validate_viewer(Viewer),
    state(GameId, State),
    build_observation(State, Viewer, Observation).

play(GameId, Action) :-
    require_game(GameId),
    validate_ground(Action, play/2),
    (   board_game:game_status(GameId, active)
    ->  true
    ;   throw(error(permission_error(play, finished_game, GameId),
                    context(play/2, 'No moves are allowed after the game ends')))
    ),
    board_game:current_turn(GameId, Turn),
    board_game:current_player(GameId, Actor),
    board_game:available_actions(GameId, AvailableActions),
    (   memberchk(Action, AvailableActions)
    ->  true
    ;   throw(error(permission_error(apply, illegal_action, Action),
                    context(cat_mouse, 'Action is not legal in this state')))
    ),
    add_fact(cm_move_request(GameId, Turn, Actor, Action)),
    once(infer(cm_accepted_move(GameId, Turn, Actor, Action))),
    record_action(GameId, Action),
    NextTurn is Turn + 1,
    (   once(infer(cm_result(GameId, NextTurn, Result)))
    ->  finish_game(GameId, Result)
    ;   advance_turn(GameId)
    ).

% --- Declarative rule_engine rules ---

register_rules :-
    add_rule(cm_turn_actor_rule,
             game_turn_actor(GameId, Turn, Actor),
             [
                 turn_number(GameId, Turn),
                 cm_state(GameId, Turn, State),
                 test(cat_mouse_game:state_actor(State, Actor))
             ]),
    add_rule(cm_chance_outcome_rule,
             cm_chance_outcome(GameId, Turn, place_mouse(Node), Probability),
             [
                 turn_number(GameId, Turn),
                 cm_state(GameId, Turn, State),
                 test(cat_mouse_game:state_actor(State, chance)),
                 cm_starting_node(GameId, Node),
                 test(cat_mouse_game:starting_probability(Probability))
             ]),
    add_rule(cm_legal_chance_action_rule,
             legal_action(GameId, Turn, chance, Action),
             [
                 turn_number(GameId, Turn),
                 cm_chance_outcome(GameId, Turn, Action, _)
             ]),
    add_rule(cm_legal_mouse_move_rule,
             legal_action(GameId, Turn, mouse, move(Destination)),
             [
                 turn_number(GameId, Turn),
                 cm_state(GameId, Turn, State),
                 test(cat_mouse_game:state_actor(State, mouse)),
                 test(cat_mouse_game:state_mouse_pos(State, MousePosition)),
                 cm_adjacent(GameId, MousePosition, Destination)
             ]),
    add_rule(cm_legal_cat_move_rule,
             legal_action(GameId, Turn, cat, move(Destination)),
             [
                 turn_number(GameId, Turn),
                 cm_state(GameId, Turn, State),
                 test(cat_mouse_game:state_actor(State, cat)),
                 test(cat_mouse_game:state_cat_pos(State, CatPosition)),
                 cm_adjacent(GameId, CatPosition, Destination)
             ]),
    add_rule(cm_accept_move_rule,
             cm_accepted_move(GameId, Turn, Actor, Action),
             [
                 turn_number(GameId, Turn),
                 cm_move_request(GameId, Turn, Actor, Action),
                 legal_action(GameId, Turn, Actor, Action)
             ]),
    add_rule(cm_next_state_rule,
             cm_state(GameId, NextTurn, NextState),
             [
                 turn_number(GameId, Turn),
                 cm_accepted_move(GameId, Turn, Actor, Action),
                 cm_state(GameId, Turn, State),
                 test(cat_mouse_game:transition_state(State, Actor, Action, NextState)),
                 test(NextTurn is Turn + 1)
             ]),
    add_rule(cm_winner_cat_captured_rule,
             cm_result(GameId, Turn, winner(cat)),
             [
                 cm_state(GameId, Turn, State),
                 test(cat_mouse_game:state_status(State, captured))
             ]),
    add_rule(cm_winner_cat_timeout_rule,
             cm_result(GameId, Turn, winner(cat)),
             [
                 cm_state(GameId, Turn, State),
                 test(cat_mouse_game:state_status(State, timeout))
             ]),
    add_rule(cm_winner_mouse_escaped_rule,
             cm_result(GameId, Turn, winner(mouse)),
             [
                 cm_state(GameId, Turn, State),
                 test(cat_mouse_game:state_status(State, escaped))
             ]).

% --- State accessors & transitions ---

state_actor(cat_mouse_state(_, Actor, _, _, _, _, _, _, running), Actor).
state_cat_pos(cat_mouse_state(_, _, CatPosition, _, _, _, _, _, _), CatPosition).
state_mouse_pos(cat_mouse_state(_, _, _, MousePosition, _, _, _, _, _), MousePosition).
state_status(cat_mouse_state(_, _, _, _, _, _, _, _, Status), Status).

starting_probability(Probability) :-
    starting_nodes(StartingNodes),
    length(StartingNodes, Count),
    Probability is 1.0 / Count.

transition_state(
    cat_mouse_state(
        Round, chance, CatPosition, unset, Hint, Trails, FoundTrails, _, running
    ),
    chance,
    place_mouse(MousePosition),
    cat_mouse_state(
        Round, mouse, CatPosition, MousePosition, Hint,
        Trails, FoundTrails, BeliefHistories, running
    )
) :-
    initial_belief_histories(BeliefHistories).

transition_state(
    cat_mouse_state(
        Round, mouse, CatPosition, MousePosition, _, Trails,
        FoundTrails, BeliefHistories, running
    ),
    mouse,
    move(Destination),
    NextState
) :-
    advance_trails(Trails, AgedTrails),
    leave_trail(MousePosition, AgedTrails, NextTrails),
    (   Destination == CatPosition
    ->  NextState = cat_mouse_state(
            Round, cat, CatPosition, Destination, none,
            NextTrails, FoundTrails, BeliefHistories, captured
        )
    ;   exit(Destination)
    ->  NextState = cat_mouse_state(
            Round, cat, CatPosition, Destination, none,
            NextTrails, FoundTrails, BeliefHistories, escaped
        )
    ;   sector(Destination, Sector),
        update_belief_after_mouse_move(
            BeliefHistories, CatPosition, Sector, NextBeliefHistories
        ),
        NextState = cat_mouse_state(
            Round, cat, CatPosition, Destination, Sector,
            NextTrails, FoundTrails, NextBeliefHistories, running
        )
    ).

transition_state(
    cat_mouse_state(
        Round, cat, _, MousePosition, Hint, Trails,
        FoundTrails, BeliefHistories, running
    ),
    cat,
    move(Destination),
    NextState
) :-
    discover_trail(
        Destination, Trails, FoundTrails, NextTrails,
        NextFoundTrails, FoundEvents
    ),
    (   Destination == MousePosition
    ->  NextState = cat_mouse_state(
            Round, mouse, Destination, MousePosition, Hint,
            NextTrails, NextFoundTrails, BeliefHistories, captured
        )
    ;   Round >= 8
    ->  NextState = cat_mouse_state(
            Round, mouse, Destination, MousePosition, Hint,
            NextTrails, NextFoundTrails, BeliefHistories, timeout
        )
    ;   NextRound is Round + 1,
        filter_beliefs_by_found_trails(
            BeliefHistories, FoundEvents, TrailFilteredBeliefs
        ),
        filter_beliefs_away_from(
            Destination, TrailFilteredBeliefs, NextBeliefHistories
        ),
        NextState = cat_mouse_state(
            NextRound, mouse, Destination, MousePosition, Hint,
            NextTrails, NextFoundTrails, NextBeliefHistories, running
        )
    ).

% --- Belief & trail helpers ---

initial_belief_histories(BeliefHistories) :-
    starting_nodes(StartingNodes),
    maplist(singleton_history, StartingNodes, BeliefHistories).

singleton_history(Node, [Node]).

update_belief_after_mouse_move(BeliefHistories, CatPosition, Sector, Updated) :-
    findall(
        History,
        ( member(PreviousHistory, BeliefHistories),
          PreviousHistory = [PreviousPosition|_],
          adjacent(PreviousPosition, Destination),
          sector(Destination, Sector),
          Destination \== CatPosition,
          \+ exit(Destination),
          extend_history(Destination, PreviousHistory, History)
        ),
        Histories
    ),
    sort(Histories, Updated),
    require_belief(Updated, mouse_movement).

extend_history(Node, PreviousHistory, History) :-
    take_history(4, [Node|PreviousHistory], History).

take_history(0, _, []) :-
    !.
take_history(_, [], []) :-
    !.
take_history(Count, [Node|Nodes], [Node|History]) :-
    NextCount is Count - 1,
    take_history(NextCount, Nodes, History).

filter_beliefs_by_found_trails(BeliefHistories, [], BeliefHistories) :-
    !.
filter_beliefs_by_found_trails(BeliefHistories, FoundTrails, Updated) :-
    findall(
        History,
        ( member(History, BeliefHistories),
          history_matches_found_trails(History, FoundTrails)
        ),
        Histories
    ),
    sort(Histories, Updated),
    require_belief(Updated, found_trail).

history_matches_found_trails(_, []).
history_matches_found_trails(History, FoundTrails) :-
    History = [_|PastPositions],
    history_matches_found_nodes(PastPositions, FoundTrails).

history_matches_found_nodes(_, []).
history_matches_found_nodes(PastPositions, [Node|Nodes]) :-
    memberchk(Node, PastPositions),
    history_matches_found_nodes(PastPositions, Nodes).

filter_beliefs_away_from(Node, BeliefHistories, Updated) :-
    findall(
        History,
        ( member(History, BeliefHistories),
          History = [PossiblePosition|_],
          PossiblePosition \== Node
        ),
        Histories
    ),
    sort(Histories, Updated),
    require_belief(Updated, cat_movement).

require_belief([_|_], _) :-
    !.
require_belief([], Context) :-
    throw(error(
        domain_error(non_empty_mouse_belief, []),
        context(cat_mouse_game, Context)
    )).

possible_mouse_nodes(BeliefHistories, PossibleNodes) :-
    findall(Node, member([Node|_], BeliefHistories), Nodes),
    sort(Nodes, PossibleNodes).

advance_trails([], []).
advance_trails([trail(Node, Remaining)|Trails], UpdatedTrails) :-
    NextRemaining is Remaining - 1,
    advance_trails(Trails, RemainingTrails),
    (   NextRemaining >= 0
    ->  UpdatedTrails = [trail(Node, NextRemaining)|RemainingTrails]
    ;   UpdatedTrails = RemainingTrails
    ).

leave_trail(Node, Trails, [trail(Node, 2)|OtherTrails]) :-
    remove_trails_at(Node, Trails, OtherTrails).

remove_trails_at(_, [], []).
remove_trails_at(Node, [trail(Node, _)|Trails], OtherTrails) :-
    !,
    remove_trails_at(Node, Trails, OtherTrails).
remove_trails_at(Node, [Trail|Trails], [Trail|OtherTrails]) :-
    remove_trails_at(Node, Trails, OtherTrails).

discover_trail(
    Node, Trails, FoundTrails, RemainingTrails, UpdatedFoundTrails, FoundNodes
) :-
    remove_trails_at(Node, Trails, RemainingTrails),
    (   memberchk(trail(Node, _), Trails)
    ->  FoundNodes = [Node],
        sort([Node|FoundTrails], UpdatedFoundTrails)
    ;   FoundNodes = [],
        UpdatedFoundTrails = FoundTrails
    ).

% --- Observations ---

build_observation(
    cat_mouse_state(
        Round, Actor, CatPosition, MousePosition, Hint, _, FoundTrails,
        BeliefHistories, Status
    ),
    mouse,
    observation(
        mouse,
        Round,
        Actor,
        position(mouse, MousePosition),
        position(cat, CatPosition),
        hint(Hint),
        found_trails(FoundTrails),
        possible_mouse_nodes(PossibleNodes),
        Status,
        Map,
        Exits
    )
) :-
    possible_mouse_nodes(BeliefHistories, PossibleNodes),
    map(Map, Exits).

build_observation(
    cat_mouse_state(
        Round, Actor, CatPosition, _, Hint, _, FoundTrails,
        BeliefHistories, Status
    ),
    cat,
    observation(
        cat,
        Round,
        Actor,
        position(cat, CatPosition),
        hint(Hint),
        found_trails(FoundTrails),
        possible_mouse_nodes(PossibleNodes),
        Status,
        Map,
        Exits
    )
) :-
    possible_mouse_nodes(BeliefHistories, PossibleNodes),
    map(Map, Exits).

build_observation(
    cat_mouse_state(
        Round, Actor, CatPosition, _, Hint, _, FoundTrails,
        BeliefHistories, Status
    ),
    public,
    observation(
        public,
        Round,
        Actor,
        position(cat, CatPosition),
        hint(Hint),
        found_trails(FoundTrails),
        possible_mouse_nodes(PossibleNodes),
        Status
    )
) :-
    possible_mouse_nodes(BeliefHistories, PossibleNodes).

% --- Validation helpers ---

current_version(GameId, Turn) :-
    findall(Version, infer(cm_state(GameId, Version, _)), Versions),
    max_list(Versions, Turn).

require_game(GameId) :-
    validate_ground(GameId, cat_mouse_game),
    (   infer(cm_players(GameId, _))
    ->  true
    ;   throw(error(existence_error(cat_mouse, GameId),
                    context(cat_mouse_game, 'Game does not exist')))
    ).

validate_viewer(Viewer) :-
    (   memberchk(Viewer, [cat, mouse, public])
    ->  true
    ;   throw(error(domain_error(game_viewer, Viewer),
                    context(observation/3, 'Viewer must be public, cat, or mouse')))
    ).

validate_ground(Value, Context) :-
    (   ground(Value)
    ->  true
    ;   throw(error(instantiation_error, context(Context, Value)))
    ).

% --- Map definition ---

map(
    [
        node(attic, north),
        node(garden, north),
        node(park, north),
        node(market, central),
        node(square, central),
        node(clock, central),
        node(bakery, central),
        node(bridge, west),
        node(canal, west),
        node(mill, west),
        node(harbor, east),
        node(tunnel, east)
    ],
    [market, tunnel]
).

adjacent(First, Second) :-
    road(First, Second).
adjacent(First, Second) :-
    road(Second, First).

road(attic, garden).
road(garden, park).
road(park, square).
road(park, market).
road(market, square).
road(market, clock).
road(clock, bakery).
road(bakery, square).
road(garden, bakery).
road(square, bridge).
road(bridge, canal).
road(canal, mill).
road(mill, tunnel).
road(tunnel, harbor).
road(harbor, clock).
road(bridge, market).
road(mill, square).
road(harbor, bakery).

sector(Node, Sector) :-
    map(Nodes, _),
    memberchk(node(Node, Sector), Nodes).

exit(Node) :-
    map(_, Exits),
    memberchk(Node, Exits).
