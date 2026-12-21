:- begin_tests(generic_game_engine).

:- use_module('../generic_game_engine').

:- multifile generic_game_engine:game_definition/2.
:- multifile generic_game_engine:game_initial_state/2.
:- multifile generic_game_engine:game_current_actor/3.
:- multifile generic_game_engine:game_legal_actions/4.
:- multifile generic_game_engine:game_transition/5.
:- multifile generic_game_engine:game_chance_outcomes/3.
:- multifile generic_game_engine:game_observation/4.
:- multifile generic_game_engine:game_terminal/3.

generic_game_engine:game_definition(
    generic_demo,
    _{
        players:[alice, bob],
        dynamics:sequential,
        chance_mode:deterministic,
        information:perfect,
        mechanics:[board_graph, resources, phases]
    }
).

generic_game_engine:game_initial_state(
    generic_demo,
    demo(
        alice,
        phase(movement),
        position(alice, station),
        resources(alice, 2),
        edges([station-park, park-docks])
    )
).

generic_game_engine:game_current_actor(
    generic_demo,
    demo(alice, _, _, _, _),
    player(alice)
).
generic_game_engine:game_current_actor(
    generic_demo,
    demo(bob, _, _, _, _),
    player(bob)
).

generic_game_engine:game_legal_actions(
    generic_demo,
    demo(alice, phase(movement), position(alice, station),
         _, edges(Edges)),
    player(alice),
    Actions
) :-
    findall(move(To), member(station-To, Edges), Actions).

generic_game_engine:game_transition(
    generic_demo,
    demo(alice, phase(movement), position(alice, station),
         resources(alice, Count), Edges),
    player(alice),
    move(park),
    demo(
        bob,
        phase(investigation),
        position(alice, park),
        resources(alice, Remaining),
        Edges
    )
) :-
    Remaining is Count - 1.

generic_game_engine:game_observation(
    generic_demo,
    State,
    public,
    State
).

generic_game_engine:game_observation(
    generic_demo,
    State,
    Player,
    view(Player, State)
).

generic_game_engine:game_terminal(generic_demo, demo(done, _, _, _, _), finished(draw)).
generic_game_engine:game_terminal(generic_demo, _, ongoing).

generic_game_engine:game_definition(
    simultaneous_demo,
    _{
        players:[alice, bob],
        dynamics:simultaneous,
        chance_mode:deterministic,
        information:imperfect
    }
).

generic_game_engine:game_initial_state(simultaneous_demo, simultaneous_state(waiting)).
generic_game_engine:game_current_actor(
    simultaneous_demo,
    simultaneous_state(waiting),
    players([alice, bob])
).
generic_game_engine:game_legal_actions(
    simultaneous_demo,
    simultaneous_state(waiting),
    player(_),
    [choose(left), choose(right)]
).
generic_game_engine:game_transition(
    simultaneous_demo,
    simultaneous_state(waiting),
    simultaneous,
    JointActions,
    simultaneous_state(resolved(JointActions))
).
generic_game_engine:game_observation(
    simultaneous_demo,
    State,
    Player,
    observation(Player, State)
).
generic_game_engine:game_terminal(
    simultaneous_demo,
    simultaneous_state(resolved(_)),
    finished(draw)
).
generic_game_engine:game_terminal(simultaneous_demo, _, ongoing).

generic_game_engine:game_definition(
    chance_demo,
    _{
        players:[alice, bob],
        dynamics:mixed,
        chance_mode:stochastic,
        information:perfect
    }
).

generic_game_engine:game_initial_state(chance_demo, chance_state(draw)).
generic_game_engine:game_current_actor(chance_demo, chance_state(draw), chance).
generic_game_engine:game_chance_outcomes(
    chance_demo,
    chance_state(draw),
    [face(1)-0.25, face(2)-0.75]
).
generic_game_engine:game_transition(
    chance_demo,
    chance_state(draw),
    chance,
    Face,
    chance_state(result(Face))
).
generic_game_engine:game_observation(chance_demo, State, public, State).
generic_game_engine:game_terminal(chance_demo, chance_state(result(_)), finished(draw)).
generic_game_engine:game_terminal(chance_demo, _, ongoing).

test(sequential_game_supports_phases_graphs_and_resources) :-
    initial_state(generic_demo, State),
    available_actions(generic_demo, State, player(alice), [move(park)]),
    apply_action(generic_demo, State, alice, move(park), NextState),
    current_actor(generic_demo, NextState, player(bob)),
    observation(generic_demo, NextState, public, Observation),
    assertion(Observation = demo(bob, phase(investigation), _, resources(alice, 1), _)).

test(simultaneous_actions_are_validated_and_applied_together) :-
    initial_state(simultaneous_demo, State),
    available_actions(
        simultaneous_demo,
        State,
        player(alice),
        [choose(left), choose(right)]
    ),
    apply_joint_actions(
        simultaneous_demo,
        State,
        [alice-choose(left), bob-choose(right)],
        NextState
    ),
    assertion(
        NextState ==
            simultaneous_state(resolved([alice-choose(left), bob-choose(right)]))
    ).

test(simultaneous_action_requires_each_active_player_once,
     [throws(error(domain_error(joint_actions, _), _))]) :-
    initial_state(simultaneous_demo, State),
    apply_joint_actions(
        simultaneous_demo,
        State,
        [alice-choose(left)],
        _
    ).

test(chance_states_validate_and_sample_outcomes) :-
    initial_state(chance_demo, State),
    available_actions(
        chance_demo,
        State,
        chance,
        [face(1), face(2)]
    ),
    sample_chance_action(chance_demo, State, SampledAction),
    assertion(memberchk(SampledAction, [face(1), face(2)])),
    apply_chance_action(chance_demo, State, face(1), NextState),
    assertion(NextState == chance_state(result(face(1)))).

test(imperfect_information_returns_player_specific_observations) :-
    initial_state(simultaneous_demo, State),
    observation(
        simultaneous_demo,
        State,
        alice,
        observation(alice, simultaneous_state(waiting))
    ),
    observation(
        simultaneous_demo,
        State,
        bob,
        observation(bob, simultaneous_state(waiting))
    ).

test(terminal_state_is_reported) :-
    is_terminal(generic_demo, demo(done, phase(finished), none, none, none)),
    game_result(
        generic_demo,
        demo(done, phase(finished), none, none, none),
        finished(draw)
    ).

test(illegal_actions_are_rejected,
     [throws(error(permission_error(apply, illegal_action, _), _))]) :-
    initial_state(generic_demo, State),
    apply_action(generic_demo, State, alice, move(docks), _).

:- end_tests(generic_game_engine).
