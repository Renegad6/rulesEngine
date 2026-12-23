:- module(whitechapel_game, [
    circle_adjacent/2,
    create_game/1,
    create_game/2,
    crossing_adjacent/2,
    crossing_circle/2,
    current_player/2,
    game_id/1,
    game_result/2,
    game_status/2,
    investigator_ids/1,
    map/3,
    night_crimes/2,
    observation/3,
    play/2,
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

% Basic rules module for Letters from Whitechapel built on rule_engine.pl +
% board_game.pl (same architecture as tic_tac_toe.pl and cat_mouse_game.pl):
% - 2 logical players: jack vs investigators (controlling i1..i5 internally).
% - 4 nights; night 3 has 2 crimes (all crime spots are distinct across nights).
% - Jack picks a secret fixed hideout on night 1 (never revealed to investigators).
% - Each night Jack has up to 15 moves to reach the hideout.
% - Investigators move across crossings, then each can search an adjacent circle
%   for a clue (whether Jack passed through it this night, without turn number),
%   attempt an arrest on an adjacent circle, or pass.
% - Map geometry (circles, crossings, crime spots) is isolated at the bottom so
%   a full 199-circle Whitechapel board can replace the compact 20-circle graph.
% - Not included in this MVP: coach/alleyway tokens and crossing movement blocks.

game_id(letters_from_whitechapel).

investigator_ids([i1, i2, i3, i4, i5]).

max_nights(4).
max_moves_per_night(15).

night_crimes(1, 1).
night_crimes(2, 1).
night_crimes(3, 2).
night_crimes(4, 1).

% State representation:
% whitechapel_state(
%     Night,                % 1..4
%     Phase,                % choose_hideout | choose_crime_spot | place_investigators
%                           % | jack_move | investigators_move | investigators_action
%     Actor,                % jack | investigators
%     Round,                % 0 before first move of night, 1..15 during escape
%     Hideout,              % unset | Circle (SECRET)
%     JackPos,              % unset | Circle (SECRET)
%     CrimesRemaining,      % remaining crime spots to choose this night
%     UsedCrimeSpots,       % sorted list of crime spots used across all nights
%     NightCrimeSpots,      % sorted list of public crime spots for current night
%     NightTrail,           % sorted list of circles Jack entered this night (SECRET)
%     FoundClues,           % sorted list of circles with confirmed clues this night
%     CheckedNoClue,        % sorted list of circles searched with no clue this night
%     Investigators,        % list of investigator(Id, Crossing)
%     PendingInvestigators, % investigators still to act in current subphase
%     Status                % running | arrested | jack_escaped | jack_trapped
% )

create_game(GameId) :-
    create_game(GameId, [jack, investigators]).

create_game(GameId, Players) :-
    validate_ground(GameId, create_game/2),
    must_be(list, Players),
    (   Players == [jack, investigators]
    ->  true
    ;   throw(error(domain_error(whitechapel_players, Players),
                    context(create_game/2,
                            'Letters from Whitechapel requires players [jack, investigators]')))
    ),
    (   infer(wc_players(GameId, _))
    ->  throw(error(permission_error(create, letters_from_whitechapel, GameId),
                    context(create_game/2, 'Game ID is already in use')))
    ;   true
    ),
    register_rules,
    board_game:create_game(GameId, Players),
    add_fact(wc_players(GameId, Players)),
    forall(hideout_candidate(Circle), add_fact(wc_hideout_candidate(GameId, Circle))),
    forall(crime_spot(Circle), add_fact(wc_crime_spot(GameId, Circle))),
    forall(crossing(Crossing), add_fact(wc_crossing(GameId, Crossing))),
    forall(circle_adjacent(A, B), add_fact(wc_circle_adj(GameId, A, B))),
    forall(crossing_adjacent(A, B), add_fact(wc_crossing_adj(GameId, A, B))),
    forall(crossing_circle(C, Circle), add_fact(wc_crossing_circle(GameId, C, Circle))),
    InitialState = whitechapel_state(
        1, choose_hideout, jack, 0, unset, unset, 1,
        [], [], [], [], [], [], [], running
    ),
    add_fact(wc_state(GameId, 1, InitialState)),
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
    (   once(infer(wc_result(GameId, Turn, Result)))
    ->  true
    ;   throw(error(permission_error(read, game_result, GameId),
                    context(game_result/2, 'Game has not finished')))
    ).

state(GameId, State) :-
    require_game(GameId),
    current_version(GameId, Turn),
    infer(wc_state(GameId, Turn, State)).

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
                    context(letters_from_whitechapel, 'Action is not legal in this state')))
    ),
    add_fact(wc_move_request(GameId, Turn, Actor, Action)),
    once(infer(wc_accepted_move(GameId, Turn, Actor, Action))),
    record_action(GameId, Action),
    NextTurn is Turn + 1,
    (   once(infer(wc_result(GameId, NextTurn, Result)))
    ->  finish_game(GameId, Result)
    ;   advance_turn(GameId)
    ).

% --- Declarative rule_engine rules ---

register_rules :-
    add_rule(wc_turn_actor_rule,
             game_turn_actor(GameId, Turn, Actor),
             [
                 turn_number(GameId, Turn),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_actor(State, Actor))
             ]),
    add_rule(wc_legal_choose_hideout_rule,
             legal_action(GameId, Turn, jack, choose_hideout(Circle)),
             [
                 turn_number(GameId, Turn),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_phase(State, choose_hideout)),
                 test(whitechapel_game:state_actor(State, jack)),
                 wc_hideout_candidate(GameId, Circle)
             ]),
    add_rule(wc_legal_choose_crime_spot_rule,
             legal_action(GameId, Turn, jack, choose_crime_spot(Circle)),
             [
                 turn_number(GameId, Turn),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_phase(State, choose_crime_spot)),
                 test(whitechapel_game:state_actor(State, jack)),
                 wc_crime_spot(GameId, Circle),
                 test(whitechapel_game:crime_spot_available(State, Circle))
             ]),
    add_rule(wc_legal_place_investigator_rule,
             legal_action(GameId, Turn, investigators, place_investigator(Id, Crossing)),
             [
                 turn_number(GameId, Turn),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_phase(State, place_investigators)),
                 test(whitechapel_game:state_next_investigator(State, Id)),
                 wc_crossing(GameId, Crossing),
                 test(whitechapel_game:can_place_investigator(State, Crossing))
             ]),
    add_rule(wc_legal_move_jack_rule,
             legal_action(GameId, Turn, jack, move_jack(Destination)),
             [
                 turn_number(GameId, Turn),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_phase(State, jack_move)),
                 test(whitechapel_game:state_actor(State, jack)),
                 test(whitechapel_game:state_jack_pos(State, JackPos)),
                 wc_circle_adj(GameId, JackPos, Destination)
             ]),
    add_rule(wc_legal_stay_investigator_rule,
             legal_action(GameId, Turn, investigators, stay(Id)),
             [
                 turn_number(GameId, Turn),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_phase(State, investigators_move)),
                 test(whitechapel_game:state_next_investigator(State, Id))
             ]),
    add_rule(wc_legal_move_investigator_rule,
             legal_action(GameId, Turn, investigators, move_investigator(Id, Destination)),
             [
                 turn_number(GameId, Turn),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_phase(State, investigators_move)),
                 test(whitechapel_game:state_next_investigator(State, Id)),
                 test(whitechapel_game:state_investigator_crossing(State, Id, CurrentCrossing)),
                 wc_crossing_adj(GameId, CurrentCrossing, Destination),
                 test(whitechapel_game:crossing_unoccupied(State, Destination))
             ]),
    add_rule(wc_legal_search_clue_rule,
             legal_action(GameId, Turn, investigators, search_clue(Id, Circle)),
             [
                 turn_number(GameId, Turn),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_phase(State, investigators_action)),
                 test(whitechapel_game:state_next_investigator(State, Id)),
                 test(whitechapel_game:state_investigator_crossing(State, Id, Crossing)),
                 wc_crossing_circle(GameId, Crossing, Circle)
             ]),
    add_rule(wc_legal_arrest_rule,
             legal_action(GameId, Turn, investigators, arrest(Id, Circle)),
             [
                 turn_number(GameId, Turn),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_phase(State, investigators_action)),
                 test(whitechapel_game:state_next_investigator(State, Id)),
                 test(whitechapel_game:state_investigator_crossing(State, Id, Crossing)),
                 wc_crossing_circle(GameId, Crossing, Circle)
             ]),
    add_rule(wc_legal_pass_rule,
             legal_action(GameId, Turn, investigators, pass(Id)),
             [
                 turn_number(GameId, Turn),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_phase(State, investigators_action)),
                 test(whitechapel_game:state_next_investigator(State, Id))
             ]),
    add_rule(wc_accept_move_rule,
             wc_accepted_move(GameId, Turn, Actor, Action),
             [
                 turn_number(GameId, Turn),
                 wc_move_request(GameId, Turn, Actor, Action),
                 legal_action(GameId, Turn, Actor, Action)
             ]),
    add_rule(wc_next_state_rule,
             wc_state(GameId, NextTurn, NextState),
             [
                 turn_number(GameId, Turn),
                 wc_accepted_move(GameId, Turn, Actor, Action),
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:transition_state(State, Actor, Action, NextState)),
                 test(NextTurn is Turn + 1)
             ]),
    add_rule(wc_winner_arrested_rule,
             wc_result(GameId, Turn, winner(investigators)),
             [
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_status(State, arrested))
             ]),
    add_rule(wc_winner_trapped_rule,
             wc_result(GameId, Turn, winner(investigators)),
             [
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_status(State, jack_trapped))
             ]),
    add_rule(wc_winner_escaped_rule,
             wc_result(GameId, Turn, winner(jack)),
             [
                 wc_state(GameId, Turn, State),
                 test(whitechapel_game:state_status(State, jack_escaped))
             ]).

% --- State accessors & guards ---

state_phase(whitechapel_state(_, Phase, _, _, _, _, _, _, _, _, _, _, _, _, running), Phase).
state_actor(whitechapel_state(_, _, Actor, _, _, _, _, _, _, _, _, _, _, _, running), Actor).
state_jack_pos(whitechapel_state(_, _, _, _, _, JackPos, _, _, _, _, _, _, _, _, _), JackPos).
state_status(whitechapel_state(_, _, _, _, _, _, _, _, _, _, _, _, _, _, Status), Status).
state_next_investigator(
    whitechapel_state(_, _, _, _, _, _, _, _, _, _, _, _, _, [Id|_], running), Id
).
state_investigator_crossing(
    whitechapel_state(_, _, _, _, _, _, _, _, _, _, _, _, Investigators, _, _),
    Id,
    Crossing
) :-
    memberchk(investigator(Id, Crossing), Investigators).

crime_spot_available(
    whitechapel_state(_, _, _, _, _, _, CrimesRemaining, UsedCrimeSpots, _, _, _, _, _, _, _),
    Circle
) :-
    CrimesRemaining > 0,
    \+ memberchk(Circle, UsedCrimeSpots).

can_place_investigator(
    whitechapel_state(_, _, _, _, _, _, _, _, NightCrimeSpots, _, _, _, Investigators, _, _),
    Crossing
) :-
    \+ occupied_crossing(Crossing, Investigators),
    \+ adjacent_to_any_circle(Crossing, NightCrimeSpots).

crossing_unoccupied(
    whitechapel_state(_, _, _, _, _, _, _, _, _, _, _, _, Investigators, _, _),
    Crossing
) :-
    \+ occupied_crossing(Crossing, Investigators).

% --- Transitions ---

transition_state(
    whitechapel_state(
        Night, choose_hideout, jack, Round, unset, unset, CrimesRemaining,
        UsedCrimeSpots, NightCrimeSpots, NightTrail, FoundClues, CheckedNoClue,
        Investigators, Pending, running
    ),
    jack,
    choose_hideout(Hideout),
    whitechapel_state(
        Night, choose_crime_spot, jack, Round, Hideout, unset, CrimesRemaining,
        UsedCrimeSpots, NightCrimeSpots, NightTrail, FoundClues, CheckedNoClue,
        Investigators, Pending, running
    )
).

transition_state(
    whitechapel_state(
        Night, choose_crime_spot, jack, Round, Hideout, _, CrimesRemaining,
        UsedCrimeSpots, NightCrimeSpots, NightTrail, FoundClues, CheckedNoClue,
        Investigators, _, running
    ),
    jack,
    choose_crime_spot(CrimeCircle),
    NextState
) :-
    NextRemaining is CrimesRemaining - 1,
    sort([CrimeCircle|UsedCrimeSpots], NextUsed),
    sort([CrimeCircle|NightCrimeSpots], NextNightCrimeSpots),
    (   NextRemaining > 0
    ->  NextState = whitechapel_state(
            Night, choose_crime_spot, jack, Round, Hideout, CrimeCircle,
            NextRemaining, NextUsed, NextNightCrimeSpots, NightTrail,
            FoundClues, CheckedNoClue, Investigators, [], running
        )
    ;   Night =:= 1,
        Investigators == []
    ->  investigator_ids(Ids),
        NextState = whitechapel_state(
            Night, place_investigators, investigators, Round, Hideout,
            CrimeCircle, 0, NextUsed, NextNightCrimeSpots, NightTrail,
            FoundClues, CheckedNoClue, [], Ids, running
        )
    ;   NextState = whitechapel_state(
            Night, jack_move, jack, Round, Hideout, CrimeCircle, 0, NextUsed,
            NextNightCrimeSpots, NightTrail, FoundClues, CheckedNoClue,
            Investigators, [], running
        )
    ).

transition_state(
    whitechapel_state(
        Night, place_investigators, investigators, Round, Hideout, JackPos,
        CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
        FoundClues, CheckedNoClue, Investigators, [Id|Rest], running
    ),
    investigators,
    place_investigator(Id, Crossing),
    NextState
) :-
    append(Investigators, [investigator(Id, Crossing)], NextInvestigators),
    (   Rest == []
    ->  NextState = whitechapel_state(
            Night, jack_move, jack, Round, Hideout, JackPos, CrimesRemaining,
            UsedCrimeSpots, NightCrimeSpots, NightTrail, FoundClues,
            CheckedNoClue, NextInvestigators, [], running
        )
    ;   NextState = whitechapel_state(
            Night, place_investigators, investigators, Round, Hideout, JackPos,
            CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
            FoundClues, CheckedNoClue, NextInvestigators, Rest, running
        )
    ).

transition_state(
    whitechapel_state(
        Night, jack_move, jack, Round, Hideout, _, CrimesRemaining,
        UsedCrimeSpots, NightCrimeSpots, NightTrail, FoundClues, CheckedNoClue,
        Investigators, _, running
    ),
    jack,
    move_jack(Destination),
    NextState
) :-
    NextRound is Round + 1,
    (   Destination == Hideout
    ->  max_nights(MaxNights),
        (   Night >= MaxNights
        ->  NextState = whitechapel_state(
                Night, jack_move, jack, NextRound, Hideout, Destination,
                CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
                FoundClues, CheckedNoClue, Investigators, [], jack_escaped
            )
        ;   NextNight is Night + 1,
            night_crimes(NextNight, NextCrimes),
            NextState = whitechapel_state(
                NextNight, choose_crime_spot, jack, 0, Hideout, unset,
                NextCrimes, UsedCrimeSpots, [], [], [], [],
                Investigators, [], running
            )
        )
    ;   max_moves_per_night(MaxMoves),
        NextRound >= MaxMoves
    ->  sort([Destination|NightTrail], NextTrail),
        NextState = whitechapel_state(
            Night, jack_move, jack, NextRound, Hideout, Destination,
            CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NextTrail,
            FoundClues, CheckedNoClue, Investigators, [], jack_trapped
        )
    ;   sort([Destination|NightTrail], NextTrail),
        investigator_ids(Ids),
        NextState = whitechapel_state(
            Night, investigators_move, investigators, NextRound, Hideout,
            Destination, CrimesRemaining, UsedCrimeSpots, NightCrimeSpots,
            NextTrail, FoundClues, CheckedNoClue, Investigators, Ids, running
        )
    ).

transition_state(
    whitechapel_state(
        Night, investigators_move, investigators, Round, Hideout, JackPos,
        CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
        FoundClues, CheckedNoClue, Investigators, [Id|Rest], running
    ),
    investigators,
    Action,
    NextState
) :-
    apply_investigator_move(Action, Id, Investigators, NextInvestigators),
    (   Rest == []
    ->  investigator_ids(Ids),
        NextState = whitechapel_state(
            Night, investigators_action, investigators, Round, Hideout, JackPos,
            CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
            FoundClues, CheckedNoClue, NextInvestigators, Ids, running
        )
    ;   NextState = whitechapel_state(
            Night, investigators_move, investigators, Round, Hideout, JackPos,
            CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
            FoundClues, CheckedNoClue, NextInvestigators, Rest, running
        )
    ).

transition_state(
    whitechapel_state(
        Night, investigators_action, investigators, Round, Hideout, JackPos,
        CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
        FoundClues, CheckedNoClue, Investigators, [Id|Rest], running
    ),
    investigators,
    Action,
    NextState
) :-
    (   Action = arrest(Id, Circle),
        Circle == JackPos
    ->  NextState = whitechapel_state(
            Night, investigators_action, investigators, Round, Hideout, JackPos,
            CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
            FoundClues, CheckedNoClue, Investigators, [], arrested
        )
    ;   apply_clue_action(
            Action, NightTrail, FoundClues, CheckedNoClue,
            NextFoundClues, NextCheckedNoClue
        ),
        (   Rest == []
        ->  NextState = whitechapel_state(
                Night, jack_move, jack, Round, Hideout, JackPos,
                CrimesRemaining, UsedCrimeSpots, NightCrimeSpots, NightTrail,
                NextFoundClues, NextCheckedNoClue, Investigators, [], running
            )
        ;   NextState = whitechapel_state(
                Night, investigators_action, investigators, Round, Hideout,
                JackPos, CrimesRemaining, UsedCrimeSpots, NightCrimeSpots,
                NightTrail, NextFoundClues, NextCheckedNoClue, Investigators,
                Rest, running
            )
        )
    ).

apply_investigator_move(stay(Id), Id, Investigators, Investigators).
apply_investigator_move(
    move_investigator(Id, Destination), Id, Investigators, NextInvestigators
) :-
    update_investigator(Investigators, Id, Destination, NextInvestigators).

update_investigator([], _, _, []).
update_investigator(
    [investigator(Id, _)|Rest], Id, Destination,
    [investigator(Id, Destination)|Rest]
) :-
    !.
update_investigator(
    [Entry|Rest], Id, Destination, [Entry|UpdatedRest]
) :-
    update_investigator(Rest, Id, Destination, UpdatedRest).

apply_clue_action(
    search_clue(_, Circle), NightTrail, FoundClues, CheckedNoClue,
    NextFoundClues, NextCheckedNoClue
) :-
    !,
    (   memberchk(Circle, NightTrail)
    ->  sort([Circle|FoundClues], NextFoundClues),
        NextCheckedNoClue = CheckedNoClue
    ;   NextFoundClues = FoundClues,
        sort([Circle|CheckedNoClue], NextCheckedNoClue)
    ).
apply_clue_action(_, _, FoundClues, CheckedNoClue, FoundClues, CheckedNoClue).

% --- Observations (strict imperfect information) ---

build_observation(
    whitechapel_state(
        Night, Phase, Actor, Round, Hideout, JackPos, CrimesRemaining,
        UsedCrimeSpots, NightCrimeSpots, NightTrail, FoundClues, CheckedNoClue,
        Investigators, Pending, Status
    ),
    jack,
    observation(
        jack,
        night(Night),
        phase(Phase),
        actor(Actor),
        round(Round),
        hideout(Hideout),
        position(jack, JackPos),
        crimes_remaining(CrimesRemaining),
        used_crime_spots(UsedCrimeSpots),
        night_crime_spots(NightCrimeSpots),
        night_trail(NightTrail),
        found_clues(FoundClues),
        checked_no_clue(CheckedNoClue),
        investigators(Investigators),
        pending_investigators(Pending),
        status(Status),
        Map
    )
) :-
    map(Circles, Crossings, CrimeSpots),
    Map = map(Circles, Crossings, CrimeSpots).

build_observation(
    whitechapel_state(
        Night, Phase, Actor, Round, _, _, CrimesRemaining,
        UsedCrimeSpots, NightCrimeSpots, _, FoundClues, CheckedNoClue,
        Investigators, Pending, Status
    ),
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
        status(Status),
        Map
    )
) :-
    map(Circles, Crossings, CrimeSpots),
    Map = map(Circles, Crossings, CrimeSpots).

build_observation(
    whitechapel_state(
        Night, Phase, Actor, Round, _, _, CrimesRemaining,
        UsedCrimeSpots, NightCrimeSpots, _, FoundClues, CheckedNoClue,
        Investigators, Pending, Status
    ),
    public,
    observation(
        public,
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
        status(Status)
    )
).

% --- Validation helpers ---

current_version(GameId, Turn) :-
    findall(Version, infer(wc_state(GameId, Version, _)), Versions),
    max_list(Versions, Turn).

require_game(GameId) :-
    validate_ground(GameId, whitechapel_game),
    (   infer(wc_players(GameId, _))
    ->  true
    ;   throw(error(existence_error(letters_from_whitechapel, GameId),
                    context(whitechapel_game, 'Game does not exist')))
    ).

validate_viewer(Viewer) :-
    (   memberchk(Viewer, [jack, investigators, public])
    ->  true
    ;   throw(error(domain_error(game_viewer, Viewer),
                    context(observation/3, 'Viewer must be public, jack, or investigators')))
    ).

validate_ground(Value, Context) :-
    (   ground(Value)
    ->  true
    ;   throw(error(instantiation_error, context(Context, Value)))
    ).

occupied_crossing(Crossing, Investigators) :-
    memberchk(investigator(_, Crossing), Investigators).

adjacent_to_any_circle(Crossing, Circles) :-
    member(Circle, Circles),
    crossing_circle(Crossing, Circle),
    !.

% --- Decoupled Whitechapel map (compact 20-circle, 12-crossing grid) ---
%
%   1 --  2 --  3 --  4 --  5
%   |  c1 |  c2 |  c3 |  c4 |
%   6 --  7 --  8 --  9 -- 10
%   |  c5 |  c6 |  c7 |  c8 |
%  11 -- 12 -- 13 -- 14 -- 15
%   |  c9 | c10 | c11 | c12 |
%  16 -- 17 -- 18 -- 19 -- 20

map(Circles, Crossings, CrimeSpots) :-
    Circles = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10,
               11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
    Crossings = [c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12],
    CrimeSpots = [1, 5, 11, 15, 17, 19].

crossing(Crossing) :-
    map(_, Crossings, _),
    member(Crossing, Crossings).

crime_spot(Circle) :-
    map(_, _, CrimeSpots),
    member(Circle, CrimeSpots).

hideout_candidate(Circle) :-
    map(Circles, _, CrimeSpots),
    member(Circle, Circles),
    \+ memberchk(Circle, CrimeSpots).

circle_adjacent(A, B) :- circle_road(A, B).
circle_adjacent(A, B) :- circle_road(B, A).

% Horizontal circle roads
circle_road(1, 2).   circle_road(2, 3).   circle_road(3, 4).   circle_road(4, 5).
circle_road(6, 7).   circle_road(7, 8).   circle_road(8, 9).   circle_road(9, 10).
circle_road(11, 12). circle_road(12, 13). circle_road(13, 14). circle_road(14, 15).
circle_road(16, 17). circle_road(17, 18). circle_road(18, 19). circle_road(19, 20).

% Vertical circle roads
circle_road(1, 6).   circle_road(2, 7).   circle_road(3, 8).   circle_road(4, 9).   circle_road(5, 10).
circle_road(6, 11).  circle_road(7, 12).  circle_road(8, 13).  circle_road(9, 14).  circle_road(10, 15).
circle_road(11, 16). circle_road(12, 17). circle_road(13, 18). circle_road(14, 19). circle_road(15, 20).

crossing_adjacent(A, B) :- crossing_road(A, B).
crossing_adjacent(A, B) :- crossing_road(B, A).

% Horizontal crossing roads
crossing_road(c1, c2).  crossing_road(c2, c3).   crossing_road(c3, c4).
crossing_road(c5, c6).  crossing_road(c6, c7).   crossing_road(c7, c8).
crossing_road(c9, c10). crossing_road(c10, c11). crossing_road(c11, c12).

% Vertical crossing roads
crossing_road(c1, c5). crossing_road(c5, c9).
crossing_road(c2, c6). crossing_road(c6, c10).
crossing_road(c3, c7). crossing_road(c7, c11).
crossing_road(c4, c8). crossing_road(c8, c12).

% Circles adjacent to each crossing
crossing_circle(c1, 1).   crossing_circle(c1, 2).   crossing_circle(c1, 6).   crossing_circle(c1, 7).
crossing_circle(c2, 2).   crossing_circle(c2, 3).   crossing_circle(c2, 7).   crossing_circle(c2, 8).
crossing_circle(c3, 3).   crossing_circle(c3, 4).   crossing_circle(c3, 8).   crossing_circle(c3, 9).
crossing_circle(c4, 4).   crossing_circle(c4, 5).   crossing_circle(c4, 9).   crossing_circle(c4, 10).
crossing_circle(c5, 6).   crossing_circle(c5, 7).   crossing_circle(c5, 11).  crossing_circle(c5, 12).
crossing_circle(c6, 7).   crossing_circle(c6, 8).   crossing_circle(c6, 12).  crossing_circle(c6, 13).
crossing_circle(c7, 8).   crossing_circle(c7, 9).   crossing_circle(c7, 13).  crossing_circle(c7, 14).
crossing_circle(c8, 9).   crossing_circle(c8, 10).  crossing_circle(c8, 14).  crossing_circle(c8, 15).
crossing_circle(c9, 11).  crossing_circle(c9, 12).  crossing_circle(c9, 16).  crossing_circle(c9, 17).
crossing_circle(c10, 12). crossing_circle(c10, 13). crossing_circle(c10, 17). crossing_circle(c10, 18).
crossing_circle(c11, 13). crossing_circle(c11, 14). crossing_circle(c11, 18). crossing_circle(c11, 19).
crossing_circle(c12, 14). crossing_circle(c12, 15). crossing_circle(c12, 19). crossing_circle(c12, 20).
