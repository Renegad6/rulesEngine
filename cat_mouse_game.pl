:- module(cat_mouse_game, [
    map/2,
    game_id/1,
    possible_mouse_nodes/2
]).

:- use_module(generic_game_engine, []).

:- multifile generic_game_engine:game_definition/2.
:- multifile generic_game_engine:game_initial_state/2.
:- multifile generic_game_engine:game_current_actor/3.
:- multifile generic_game_engine:game_legal_actions/4.
:- multifile generic_game_engine:game_transition/5.
:- multifile generic_game_engine:game_observation/4.
:- multifile generic_game_engine:game_terminal/3.

game_id(cat_mouse).

generic_game_engine:game_definition(
    cat_mouse,
    _{
        players:[cat, mouse],
        dynamics:sequential,
        chance_mode:stochastic,
        information:imperfect,
        mechanics:[board_graph, phases, hidden_information, cheese_trails],
        max_rounds:8,
        trail_lifetime_mouse_moves:2,
        exits:[harbor, tunnel]
    }
).

generic_game_engine:game_initial_state(
    cat_mouse,
    cat_mouse_state(
        1,
        chance,
        clock,
        unset,
        none,
        [],
        [],
        [],
        running
    )
).

generic_game_engine:game_current_actor(
    cat_mouse,
    cat_mouse_state(_, chance, _, _, _, _, _, _, running),
    chance
).

generic_game_engine:game_current_actor(
    cat_mouse,
    cat_mouse_state(_, Actor, _, _, _, _, _, _, running),
    player(Actor)
) :-
    Actor \== chance.

generic_game_engine:game_chance_outcomes(
    cat_mouse,
    cat_mouse_state(_, chance, _, _, _, _, _, _, running),
    Outcomes
) :-
    starting_nodes(StartingNodes),
    length(StartingNodes, Count),
    Probability is 1.0 / Count,
    maplist(chance_outcome(Probability), StartingNodes, Outcomes).

chance_outcome(Probability, Node, place_mouse(Node)-Probability).

starting_nodes([garden, park, bridge, canal, mill, square]).

generic_game_engine:game_transition(
    cat_mouse,
    cat_mouse_state(
        Round, chance, CatPosition, unset, Hint, Trails, FoundTrails, _, running
    ),
    chance,
    place_mouse(MousePosition),
    NextState
) :-
    initial_belief_histories(BeliefHistories),
    NextState = cat_mouse_state(
        Round, mouse, CatPosition, MousePosition, Hint,
        Trails, FoundTrails, BeliefHistories, running
    ).

generic_game_engine:game_legal_actions(
    cat_mouse,
    cat_mouse_state(_, mouse, _, MousePosition, _, _, _, _, running),
    player(mouse),
    Actions
) :-
    findall(
        move(Destination),
        adjacent(MousePosition, Destination),
        Actions
    ).

generic_game_engine:game_legal_actions(
    cat_mouse,
    cat_mouse_state(_, cat, CatPosition, _, _, _, _, _, running),
    player(cat),
    Actions
) :-
    findall(move(Destination), adjacent(CatPosition, Destination), Actions).

generic_game_engine:game_transition(
    cat_mouse,
    cat_mouse_state(
        Round, mouse, CatPosition, MousePosition, _, Trails,
        FoundTrails, BeliefHistories, running
    ),
    player(mouse),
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

generic_game_engine:game_transition(
    cat_mouse,
    cat_mouse_state(
        Round, cat, _, MousePosition, Hint, Trails,
        FoundTrails, BeliefHistories, running
    ),
    player(cat),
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
        context(game_transition/5, Context)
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

generic_game_engine:game_observation(
    cat_mouse,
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

generic_game_engine:game_observation(
    cat_mouse,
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

generic_game_engine:game_observation(
    cat_mouse,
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

generic_game_engine:game_terminal(
    cat_mouse,
    cat_mouse_state(_, _, _, _, _, _, _, _, running),
    ongoing
).
generic_game_engine:game_terminal(
    cat_mouse,
    cat_mouse_state(_, _, _, _, _, _, _, _, captured),
    finished(winner(cat))
).
generic_game_engine:game_terminal(
    cat_mouse,
    cat_mouse_state(_, _, _, _, _, _, _, _, escaped),
    finished(winner(mouse))
).
generic_game_engine:game_terminal(
    cat_mouse,
    cat_mouse_state(_, _, _, _, _, _, _, _, timeout),
    finished(winner(cat))
).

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
    [harbor, tunnel]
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
