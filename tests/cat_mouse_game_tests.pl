:- begin_tests(cat_mouse_game).

:- use_module('../rule_engine').
:- use_module('../board_game', []).
:- use_module('../cat_mouse_game').

test(game_uses_rule_engine_and_board_game, [setup(clear_knowledge_base)]) :-
    game_id(cat_mouse),
    cat_mouse_game:create_game(cm_meta),
    cat_mouse_game:game_status(cm_meta, active),
    cat_mouse_game:current_player(cm_meta, chance),
    board_game:game_players(cm_meta, [cat, mouse]),
    chance_outcomes(cm_meta, Outcomes),
    assertion(memberchk(place_mouse(garden)-0.5, Outcomes)),
    assertion(memberchk(place_mouse(canal)-0.5, Outcomes)).

test(mouse_start_is_sampled_and_hidden_from_cat, [setup(clear_knowledge_base)]) :-
    cat_mouse_game:create_game(cm_start),
    board_game:available_actions(cm_start, StartActions),
    assertion(length(StartActions, 2)),
    assertion(memberchk(place_mouse(garden), StartActions)),
    assertion(memberchk(place_mouse(canal), StartActions)),
    cat_mouse_game:play(cm_start, place_mouse(garden)),
    observation(cm_start, cat, CatObservation),
    observation(cm_start, mouse, MouseObservation),
    assertion(\+ sub_term(position(mouse, garden), CatObservation)),
    assertion(sub_term(position(mouse, garden), MouseObservation)).

test(mouse_cannot_escape_on_its_first_move_from_either_start, [setup(clear_knowledge_base)]) :-
    map(_, Exits),
    forall(
        member(Start, [garden, canal]),
        ( clear_knowledge_base,
          cat_mouse_game:create_game(cm_escape_check),
          cat_mouse_game:play(cm_escape_check, place_mouse(Start)),
          board_game:available_actions(cm_escape_check, Actions),
          assertion(
              forall(
                  member(move(Destination), Actions),
                  \+ memberchk(Destination, Exits)
              )
          )
        )
    ).

test(cat_observation_does_not_reveal_mouse_location, [setup(clear_knowledge_base)]) :-
    started_game(cm_obs),
    observation(cm_obs, cat, CatObservation),
    observation(cm_obs, mouse, MouseObservation),
    assertion(\+ sub_term(position(mouse, garden), CatObservation)),
    assertion(sub_term(position(mouse, garden), MouseObservation)),
    assertion(sub_term(hint(none), CatObservation)).

test(mouse_move_emits_only_a_sector_hint, [setup(clear_knowledge_base)]) :-
    started_game(cm_hint),
    cat_mouse_game:play(cm_hint, move(park)),
    cat_mouse_game:current_player(cm_hint, cat),
    observation(cm_hint, cat, CatObservation),
    assertion(sub_term(hint(north), CatObservation)),
    assertion(\+ sub_term(position(mouse, park), CatObservation)).

test(possible_positions_follow_the_sector_and_movement_graph, [setup(clear_knowledge_base)]) :-
    started_game(cm_belief),
    cat_mouse_game:play(cm_belief, move(park)),
    observation(cm_belief, cat, CatObservation),
    assertion(sub_term(possible_mouse_nodes([attic, park]), CatObservation)),
    assertion(\+ sub_term(position(mouse, park), CatObservation)),
    assert_actual_mouse_is_possible(cm_belief).

test(cat_finds_a_trail_only_after_entering_its_node, [setup(clear_knowledge_base)]) :-
    started_game(cm_trail),
    cat_mouse_game:play(cm_trail, move(park)),
    cat_mouse_game:play(cm_trail, move(market)),
    cat_mouse_game:play(cm_trail, move(square)),
    observation(cm_trail, cat, BeforeFinding),
    assertion(sub_term(found_trails([]), BeforeFinding)),
    cat_mouse_game:play(cm_trail, move(park)),
    observation(cm_trail, cat, AfterFinding),
    assertion(sub_term(found_trails([park]), AfterFinding)),
    assertion(\+ sub_term(position(mouse, square), AfterFinding)),
    cat_mouse_game:state(
        cm_trail,
        cat_mouse_state(_, _, _, MousePosition, _, _, _, BeliefHistories, running)
    ),
    possible_mouse_nodes(BeliefHistories, PossibleNodes),
    assertion(memberchk(MousePosition, PossibleNodes)),
    assertion(PossibleNodes == [square]).

test(trail_survives_two_following_mouse_moves, [setup(clear_knowledge_base)]) :-
    cat_mouse_game:create_game(cm_survive),
    cat_mouse_game:play(cm_survive, place_mouse(garden)),
    cat_mouse_game:play(cm_survive, move(attic)),
    cat_mouse_game:play(cm_survive, move(market)),
    cat_mouse_game:play(cm_survive, move(garden)),
    cat_mouse_game:play(cm_survive, move(park)),
    cat_mouse_game:play(cm_survive, move(attic)),
    cat_mouse_game:play(cm_survive, move(garden)),
    observation(cm_survive, cat, CatObservation),
    assertion(sub_term(found_trails([garden]), CatObservation)).

test(expired_trail_is_not_discovered, [setup(clear_knowledge_base)]) :-
    cat_mouse_game:create_game(cm_expire),
    cat_mouse_game:play(cm_expire, place_mouse(garden)),
    % Mouse: garden (leaves trail garden:2) -> park
    cat_mouse_game:play(cm_expire, move(park)),
    cat_mouse_game:play(cm_expire, move(market)),
    % Mouse: park (garden:1, park:2) -> square
    cat_mouse_game:play(cm_expire, move(square)),
    cat_mouse_game:play(cm_expire, move(clock)),
    % Mouse: square (garden:0, park:1, square:2) -> bridge
    cat_mouse_game:play(cm_expire, move(bridge)),
    cat_mouse_game:play(cm_expire, move(bakery)),
    % Mouse: bridge (garden EXPIRED, park:0, square:1, bridge:2) -> canal
    cat_mouse_game:play(cm_expire, move(canal)),
    % Cat enters garden after its trail expired
    cat_mouse_game:play(cm_expire, move(garden)),
    observation(cm_expire, cat, CatObservation),
    assertion(sub_term(found_trails([]), CatObservation)).

test(cat_wins_by_entering_the_mouse_location, [setup(clear_knowledge_base)]) :-
    started_game(cm_capture),
    cat_mouse_game:play(cm_capture, move(bakery)),
    cat_mouse_game:play(cm_capture, move(bakery)),
    cat_mouse_game:game_status(cm_capture, finished),
    cat_mouse_game:game_result(cm_capture, winner(cat)).

test(mouse_wins_by_reaching_an_exit_before_round_limit, [setup(clear_knowledge_base)]) :-
    started_game(cm_escape),
    maplist(cat_mouse_game:play(cm_escape), [
        move(attic), move(market),
        move(garden), move(clock),
        move(park), move(harbor),
        move(square), move(tunnel),
        move(bridge), move(mill),
        move(canal), move(square),
        move(mill), move(market),
        move(tunnel)
    ]),
    cat_mouse_game:game_status(cm_escape, finished),
    cat_mouse_game:game_result(cm_escape, winner(mouse)).

test(non_adjacent_moves_are_rejected,
     [setup(clear_knowledge_base),
      throws(error(permission_error(apply, illegal_action, _), _))]) :-
    started_game(cm_illegal),
    cat_mouse_game:play(cm_illegal, move(tunnel)).

started_game(GameId) :-
    cat_mouse_game:create_game(GameId),
    cat_mouse_game:play(GameId, place_mouse(garden)).

assert_actual_mouse_is_possible(GameId) :-
    cat_mouse_game:state(
        GameId,
        cat_mouse_state(_, _, _, MousePosition, _, _, _, BeliefHistories, running)
    ),
    possible_mouse_nodes(BeliefHistories, PossibleNodes),
    assertion(memberchk(MousePosition, PossibleNodes)).

:- end_tests(cat_mouse_game).
