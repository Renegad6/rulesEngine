:- module(generic_game_engine, [
    apply_action/5,
    apply_joint_actions/4,
    apply_chance_action/4,
    available_actions/4,
    chance_outcomes/3,
    current_actor/3,
    game_info/2,
    game_result/3,
    game_ids/1,
    initial_state/2,
    is_terminal/2,
    observation/4,
    sample_chance_action/3
]).

:- use_module(library(error)).
:- use_module(library(random), [random_between/3]).

:- multifile game_definition/2.
:- multifile game_initial_state/2.
:- multifile game_current_actor/3.
:- multifile game_legal_actions/4.
:- multifile game_transition/5.
:- multifile game_chance_outcomes/3.
:- multifile game_observation/4.
:- multifile game_terminal/3.

game_ids(GameIds) :-
    findall(GameId, game_definition(GameId, _), FoundIds),
    sort(FoundIds, GameIds).

game_info(GameId, Definition) :-
    require_definition(GameId, Definition).

initial_state(GameId, State) :-
    require_definition(GameId, _),
    (   once(game_initial_state(GameId, State))
    ->  must_be(ground, State)
    ;   throw(error(existence_error(game_initial_state, GameId),
                    context(initial_state/2, 'Game provider has no initial state')))
    ),
    validate_next_state(GameId, State).

current_actor(GameId, State, Actor) :-
    require_state(State, current_actor/3),
    require_definition(GameId, Definition),
    require_ongoing(GameId, State),
    (   once(game_current_actor(GameId, State, Actor))
    ->  validate_actor(Definition, Actor)
    ;   throw(error(existence_error(game_current_actor, GameId-State),
                    context(current_actor/3, 'Game provider has no current actor')))
    ).

available_actions(GameId, State, Actor, Actions) :-
    require_state(State, available_actions/4),
    require_definition(GameId, Definition),
    current_actor(GameId, State, CurrentActor),
    validate_requested_actor(Definition, CurrentActor, Actor),
    (   Actor == chance
    ->  chance_outcomes(GameId, State, Outcomes),
        pairs_keys(Outcomes, Actions)
    ;   once(game_legal_actions(GameId, State, Actor, Actions))
    ->  validate_actions(Actions)
    ;   throw(error(existence_error(game_legal_actions, GameId-State-Actor),
                    context(available_actions/4, 'Game provider has no legal actions')))
    ).

apply_action(GameId, State, Player, Action, NextState) :-
    require_state(State, apply_action/5),
    require_definition(GameId, _),
    current_actor(GameId, State, Actor),
    (   Actor = player(Player)
    ->  true
    ;   throw(error(permission_error(act, Player, GameId),
                    context(apply_action/5, 'It is not this player turn')))
    ),
    available_actions(GameId, State, player(Player), Actions),
    require_legal_action(Action, Actions, GameId),
    apply_transition(GameId, State, player(Player), Action, NextState),
    validate_next_state(GameId, NextState).

apply_joint_actions(GameId, State, JointActions, NextState) :-
    require_state(State, apply_joint_actions/4),
    require_definition(GameId, _),
    current_actor(GameId, State, Actor),
    (   Actor = players(Players)
    ->  true
    ;   throw(error(permission_error(apply, simultaneous_actions, GameId),
                    context(apply_joint_actions/4,
                            'The current state does not request simultaneous actions')))
    ),
    validate_joint_actions(Players, JointActions),
    maplist(validate_joint_action(GameId, State), JointActions),
    apply_transition(GameId, State, simultaneous, JointActions, NextState),
    validate_next_state(GameId, NextState).

apply_chance_action(GameId, State, Action, NextState) :-
    require_state(State, apply_chance_action/4),
    current_actor(GameId, State, chance),
    chance_outcomes(GameId, State, Outcomes),
    pairs_keys(Outcomes, Actions),
    require_legal_action(Action, Actions, GameId),
    apply_transition(GameId, State, chance, Action, NextState),
    validate_next_state(GameId, NextState).

sample_chance_action(GameId, State, Action) :-
    current_actor(GameId, State, chance),
    chance_outcomes(GameId, State, Outcomes),
    random_between(0, 1000000000, RandomInteger),
    RandomValue is RandomInteger / 1000000001,
    sample_outcome(Outcomes, RandomValue, Action).

observation(GameId, State, Viewer, Observation) :-
    require_state(State, observation/4),
    require_definition(GameId, Definition),
    validate_viewer(Definition, Viewer),
    (   once(game_observation(GameId, State, Viewer, Observation))
    ->  must_be(ground, Observation)
    ;   throw(error(existence_error(game_observation, GameId-State-Viewer),
                    context(observation/4, 'Game provider has no observation')))
    ).

is_terminal(GameId, State) :-
    game_result(GameId, State, Result),
    Result \== ongoing.

game_result(GameId, State, Result) :-
    require_state(State, game_result/3),
    require_definition(GameId, _),
    (   once(game_terminal(GameId, State, Result))
    ->  validate_result(Result)
    ;   throw(error(existence_error(game_terminal, GameId-State),
                    context(game_result/3, 'Game provider has no terminal status')))
    ).

require_definition(GameId, Definition) :-
    must_be(ground, GameId),
    (   once(game_definition(GameId, Definition))
    ->  validate_definition(GameId, Definition)
    ;   throw(error(existence_error(game_definition, GameId),
                    context(game_info/2, 'Game is not registered')))
    ).

validate_definition(GameId, Definition) :-
    must_be(dict, Definition),
    (   get_dict(players, Definition, Players)
    ->  validate_players(Players)
    ;   throw(error(existence_error(key, players),
                    context(game_definition/2, GameId)))
    ),
    (   get_dict(dynamics, Definition, Dynamics),
        memberchk(Dynamics, [sequential, simultaneous, mixed])
    ->  true
    ;   throw(error(domain_error(game_dynamics, Definition),
                    context(game_definition/2, GameId)))
    ),
    (   get_dict(chance_mode, Definition, ChanceMode),
        memberchk(ChanceMode, [deterministic, stochastic])
    ->  true
    ;   throw(error(domain_error(game_chance_mode, Definition),
                    context(game_definition/2, GameId)))
    ),
    (   get_dict(information, Definition, Information),
        memberchk(Information, [perfect, imperfect])
    ->  true
    ;   throw(error(domain_error(game_information, Definition),
                    context(game_definition/2, GameId)))
    ).

validate_players(Players) :-
    must_be(list, Players),
    (   Players \= [],
        maplist(ground, Players),
        sort(Players, UniquePlayers),
        same_length(Players, UniquePlayers)
    ->  true
    ;   throw(error(domain_error(distinct_players, Players),
                    context(game_definition/2, 'Players must be non-empty and distinct')))
    ).

validate_actor(Definition, player(Player)) :-
    !,
    get_dict(players, Definition, Players),
    (   memberchk(Player, Players)
    ->  true
    ;   throw(error(domain_error(game_player, Player),
                    context(game_current_actor/3, 'Unknown current player')))
    ),
    get_dict(dynamics, Definition, Dynamics),
    (   memberchk(Dynamics, [sequential, mixed])
    ->  true
    ;   throw(error(domain_error(actor_for_dynamics, player(Player)-Dynamics),
                    context(game_current_actor/3, 'Player actor is invalid for this game')))
    ).
validate_actor(Definition, players(ActivePlayers)) :-
    !,
    validate_players(ActivePlayers),
    get_dict(players, Definition, Players),
    (   forall(member(Player, ActivePlayers), memberchk(Player, Players))
    ->  true
    ;   throw(error(domain_error(game_players, ActivePlayers),
                    context(game_current_actor/3, 'Unknown simultaneous player')))
    ),
    get_dict(dynamics, Definition, Dynamics),
    (   memberchk(Dynamics, [simultaneous, mixed])
    ->  true
    ;   throw(error(domain_error(actor_for_dynamics, players(ActivePlayers)-Dynamics),
                    context(game_current_actor/3, 'Simultaneous actor is invalid for this game')))
    ).
validate_actor(Definition, chance) :-
    !,
    get_dict(chance_mode, Definition, ChanceMode),
    (   ChanceMode == stochastic
    ->  true
    ;   throw(error(domain_error(actor_for_chance_mode, chance-ChanceMode),
                    context(game_current_actor/3, 'Chance actor requires stochastic chance')))
    ).
validate_actor(_, Actor) :-
    throw(error(domain_error(game_actor, Actor),
                context(game_current_actor/3, 'Expected player/1, players/1 or chance'))).

validate_requested_actor(_, chance, chance) :-
    !.
validate_requested_actor(Definition, player(Player), player(Player)) :-
    !,
    validate_actor(Definition, player(Player)).
validate_requested_actor(Definition, players(ActivePlayers), players(ActivePlayers)) :-
    !,
    validate_actor(Definition, players(ActivePlayers)).
validate_requested_actor(Definition, players(ActivePlayers), player(Player)) :-
    !,
    validate_actor(Definition, players(ActivePlayers)),
    (   memberchk(Player, ActivePlayers)
    ->  true
    ;   throw(error(permission_error(act, Player, simultaneous_turn),
                    context(available_actions/4,
                            'Player has no action in the current simultaneous turn')))
    ).
validate_requested_actor(Definition, Actor, RequestedActor) :-
    (   Actor == RequestedActor
    ->  validate_actor(Definition, Actor)
    ;   throw(error(permission_error(act, RequestedActor, Actor),
                    context(available_actions/4, 'Requested actor is not active')))
    ).

validate_joint_actions(Players, JointActions) :-
    must_be(list, JointActions),
    (   maplist(valid_player_action, JointActions),
        pairs_keys(JointActions, ChosenPlayers),
        msort(ChosenPlayers, SortedChosen),
        msort(Players, SortedPlayers),
        SortedChosen == SortedPlayers
    ->  true
    ;   throw(error(domain_error(joint_actions, JointActions),
                    context(apply_joint_actions/4,
                            'Submit exactly one action for every active player')))
    ).

valid_player_action(Player-Action) :-
    ground(Player-Action).

validate_joint_action(GameId, State, Player-Action) :-
    available_actions(GameId, State, player(Player), Actions),
    require_legal_action(Action, Actions, GameId).

chance_outcomes(GameId, State, Outcomes) :-
    (   once(game_chance_outcomes(GameId, State, Outcomes))
    ->  validate_chance_outcomes(Outcomes)
    ;   throw(error(existence_error(game_chance_outcomes, GameId-State),
                    context(chance_outcomes/3, 'Game provider has no chance outcomes')))
    ).

validate_chance_outcomes(Outcomes) :-
    must_be(list, Outcomes),
    (   Outcomes \= [],
        maplist(valid_chance_outcome, Outcomes),
        pairs_keys(Outcomes, Actions),
        sort(Actions, UniqueActions),
        same_length(Actions, UniqueActions),
        pairs_values(Outcomes, Probabilities),
        sum_list(Probabilities, Total),
        abs(Total - 1.0) =< 1.0e-9
    ->  true
    ;   throw(error(domain_error(chance_distribution, Outcomes),
                    context(game_chance_outcomes/3,
                            'Probabilities must be unique, non-negative and sum to 1')))
    ).

valid_chance_outcome(Action-Probability) :-
    ground(Action),
    number(Probability),
    Probability >= 0.

sample_outcome([Action-Probability|_], RandomValue, Action) :-
    RandomValue < Probability,
    !.
sample_outcome([_-Probability|Rest], RandomValue, Action) :-
    NextValue is RandomValue - Probability,
    !,
    sample_outcome(Rest, NextValue, Action).
sample_outcome(Outcomes, _, Action) :-
    reverse(Outcomes, Reversed),
    member(Action-Probability, Reversed),
    Probability > 0,
    !.

apply_transition(GameId, State, Actor, Action, NextState) :-
    (   once(game_transition(GameId, State, Actor, Action, NextState))
    ->  must_be(ground, NextState)
    ;   throw(error(existence_error(game_transition, GameId-State-Action),
                    context(game_transition/5, 'Game provider rejected the transition')))
    ).

validate_next_state(GameId, State) :-
    game_result(GameId, State, Result),
    (   Result == ongoing
    ->  current_actor(GameId, State, _)
    ;   true
    ).

require_legal_action(Action, Actions, GameId) :-
    (   memberchk(Action, Actions)
    ->  true
    ;   throw(error(permission_error(apply, illegal_action, Action),
                    context(GameId, 'Action is not legal in this state')))
    ).

validate_viewer(_, public) :-
    !.
validate_viewer(Definition, Player) :-
    get_dict(players, Definition, Players),
    (   memberchk(Player, Players)
    ->  true
    ;   throw(error(domain_error(game_viewer, Player),
                    context(observation/4, 'Viewer must be public or a game player')))
    ).

validate_result(ongoing) :-
    !.
validate_result(finished(Result)) :-
    !,
    must_be(ground, Result).
validate_result(Result) :-
    throw(error(domain_error(game_terminal_status, Result),
                context(game_terminal/3, 'Expected ongoing or finished(Result)'))).

require_ongoing(GameId, State) :-
    game_result(GameId, State, Result),
    (   Result == ongoing
    ->  true
    ;   throw(error(permission_error(act, finished_game, GameId),
                    context(current_actor/3, 'Game has already finished')))
    ).

require_state(State, Context) :-
    (   ground(State)
    ->  true
    ;   throw(error(instantiation_error, context(Context, State)))
    ).

validate_actions(Actions) :-
    must_be(list, Actions),
    maplist(must_be(ground), Actions),
    sort(Actions, UniqueActions),
    same_length(Actions, UniqueActions).

pairs_keys([], []).
pairs_keys([Key-_|Pairs], [Key|Keys]) :-
    pairs_keys(Pairs, Keys).

pairs_values([], []).
pairs_values([_-Value|Pairs], [Value|Values]) :-
    pairs_values(Pairs, Values).
