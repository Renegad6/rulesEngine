:- module(cat_mouse_game, [
    map/2,
    game_id/1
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
        mechanics:[board_graph, phases, hidden_information],
        max_rounds:8,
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
        running
    )
).

generic_game_engine:game_current_actor(
    cat_mouse,
    cat_mouse_state(_, chance, _, _, _, running),
    chance
).

generic_game_engine:game_current_actor(
    cat_mouse,
    cat_mouse_state(_, Actor, _, _, _, running),
    player(Actor)
) :-
    Actor \== chance.

generic_game_engine:game_chance_outcomes(
    cat_mouse,
    cat_mouse_state(_, chance, _, _, _, running),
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
    cat_mouse_state(Round, chance, CatPosition, unset, Hint, running),
    chance,
    place_mouse(MousePosition),
    cat_mouse_state(Round, mouse, CatPosition, MousePosition, Hint, running)
).

generic_game_engine:game_legal_actions(
    cat_mouse,
    cat_mouse_state(_, mouse, _, MousePosition, _, running),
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
    cat_mouse_state(_, cat, CatPosition, _, _, running),
    player(cat),
    Actions
) :-
    findall(move(Destination), adjacent(CatPosition, Destination), Actions).

generic_game_engine:game_transition(
    cat_mouse,
    cat_mouse_state(Round, mouse, CatPosition, _, _, running),
    player(mouse),
    move(Destination),
    NextState
) :-
    (   Destination == CatPosition
    ->  NextState = cat_mouse_state(
            Round, cat, CatPosition, Destination, none, captured
        )
    ;   exit(Destination)
    ->  NextState = cat_mouse_state(
            Round, cat, CatPosition, Destination, none, escaped
        )
    ;   sector(Destination, Sector),
        NextState = cat_mouse_state(
            Round, cat, CatPosition, Destination, Sector, running
        )
    ).

generic_game_engine:game_transition(
    cat_mouse,
    cat_mouse_state(Round, cat, _, MousePosition, Hint, running),
    player(cat),
    move(Destination),
    NextState
) :-
    (   Destination == MousePosition
    ->  NextState = cat_mouse_state(
            Round, mouse, Destination, MousePosition, Hint, captured
        )
    ;   Round >= 8
    ->  NextState = cat_mouse_state(
            Round, mouse, Destination, MousePosition, Hint, timeout
        )
    ;   NextRound is Round + 1,
        NextState = cat_mouse_state(
            NextRound, mouse, Destination, MousePosition, Hint, running
        )
    ).

generic_game_engine:game_observation(
    cat_mouse,
    cat_mouse_state(Round, Actor, CatPosition, MousePosition, Hint, Status),
    mouse,
    observation(
        mouse,
        Round,
        Actor,
        position(mouse, MousePosition),
        position(cat, CatPosition),
        hint(Hint),
        Status,
        Map,
        Exits
    )
) :-
    map(Map, Exits).

generic_game_engine:game_observation(
    cat_mouse,
    cat_mouse_state(Round, Actor, CatPosition, _, Hint, Status),
    cat,
    observation(
        cat,
        Round,
        Actor,
        position(cat, CatPosition),
        hint(Hint),
        Status,
        Map,
        Exits
    )
) :-
    map(Map, Exits).

generic_game_engine:game_observation(
    cat_mouse,
    cat_mouse_state(Round, Actor, CatPosition, _, Hint, Status),
    public,
    observation(
        public,
        Round,
        Actor,
        position(cat, CatPosition),
        hint(Hint),
        Status
    )
).

generic_game_engine:game_terminal(
    cat_mouse,
    cat_mouse_state(_, _, _, _, _, running),
    ongoing
).
generic_game_engine:game_terminal(
    cat_mouse,
    cat_mouse_state(_, _, _, _, _, captured),
    finished(winner(cat))
).
generic_game_engine:game_terminal(
    cat_mouse,
    cat_mouse_state(_, _, _, _, _, escaped),
    finished(winner(mouse))
).
generic_game_engine:game_terminal(
    cat_mouse,
    cat_mouse_state(_, _, _, _, _, timeout),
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
