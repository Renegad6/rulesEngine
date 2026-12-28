:- begin_tests(board_game).

:- use_module('../board_game').
:- use_module('../rule_engine', [
    add_fact/1,
    add_rule/3,
    clear_knowledge_base/0,
    infer/1,
    game_events/2,
    tick_count/2
]).

test(turns_rounds_and_action_history,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base)]) :-
    create_game(checkers, [alice, bob]),
    game_status(checkers, waiting),
    start_game(checkers),
    current_player(checkers, alice),
    current_round(checkers, 1),
    record_action(checkers, move(1, 2)),
    record_action(checkers, move(3, 4)),
    advance_turn(checkers),
    current_player(checkers, bob),
    current_round(checkers, 1),
    advance_turn(checkers),
    current_player(checkers, alice),
    current_round(checkers, 2),
    actions(checkers, [
        action(1, 1, alice, move(1, 2)),
        action(1, 2, alice, move(3, 4))
    ]).

test(simulation_ticks_advance_on_actions_not_turn_changes,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base)]) :-
    create_game(checkers, [alice, bob]),
    start_game(checkers),
    tick_count(checkers, 0),
    record_action(checkers, move(1, 2)),
    tick_count(checkers, 1),
    game_events(checkers, Events),
    assertion(member(
        event(1, _, action_recorded, action(1, 1, alice, move(1, 2))),
        Events
    )),
    current_turn(checkers, 1),
    advance_turn(checkers),
    tick_count(checkers, 1),
    current_turn(checkers, 2),
    record_action(checkers, move(3, 4)),
    tick_count(checkers, 2),
    current_turn(checkers, 2).

test(custom_rules_can_infer_from_game_actions,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base)]) :-
    create_game(chess, [alice, bob]),
    start_game(chess),
    record_action(chess, move(e2, e4)),
    add_rule(player_made_a_move, moved_in(GameId, Player), [
        game_action(GameId, _, _, Player, move(_, _))
    ]),
    once(infer(moved_in(chess, alice))).

test(finishing_records_winner_and_rejects_more_turns,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base)]) :-
    create_game(go, [alice, bob]),
    start_game(go),
    finish_game(go, winner(bob)),
    game_status(go, finished),
    once(infer(game_result(go, winner(bob)))),
    catch(advance_turn(go), error(permission_error(active, game, go), _), Caught = true),
    assertion(Caught == true).

test(duplicate_players_are_rejected,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base),
      throws(error(domain_error(distinct_players, _), _))]) :-
    create_game(invalid, [alice, alice]).

test(available_actions_are_inferred_without_game_specific_hooks,
     [setup(clear_knowledge_base), cleanup(clear_knowledge_base), nondet]) :-
    create_game(generic, [alice, bob]),
    add_fact(action_option(generic, 1, alice, choose(first))),
    add_fact(action_option(generic, 2, bob, choose(second))),
    add_rule(generic_action_rule,
             legal_action(GameId, Turn, Player, Action),
             [action_option(GameId, Turn, Player, Action)]),
    start_game(generic),
    available_actions(generic, [choose(first)]),
    advance_turn(generic),
    available_actions(generic, [choose(second)]).

:- end_tests(board_game).
