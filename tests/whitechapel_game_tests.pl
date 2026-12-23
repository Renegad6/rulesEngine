:- begin_tests(whitechapel_game).

:- use_module('../rule_engine').
:- use_module('../board_game', []).
:- use_module('../whitechapel_game').

test(game_uses_rule_engine_and_board_game, [setup(clear_knowledge_base)]) :-
    game_id(letters_from_whitechapel),
    whitechapel_game:create_game(wc_meta),
    whitechapel_game:game_status(wc_meta, active),
    whitechapel_game:current_player(wc_meta, jack),
    board_game:game_players(wc_meta, [jack, investigators]),
    board_game:available_actions(wc_meta, Actions),
    assertion(memberchk(choose_hideout(14), Actions)),
    assertion(\+ memberchk(choose_hideout(1), Actions)).

test(hideout_and_jack_trail_stay_hidden_from_investigators_and_public,
     [setup(clear_knowledge_base)]) :-
    night1_ready_game(wc_obs),
    whitechapel_game:play(wc_obs, move_jack(2)),
    observation(wc_obs, jack, JackObs),
    observation(wc_obs, investigators, InvObs),
    observation(wc_obs, public, PubObs),
    assertion(sub_term(hideout(14), JackObs)),
    assertion(sub_term(position(jack, 2), JackObs)),
    assertion(sub_term(night_trail([2]), JackObs)),
    assertion(\+ sub_term(hideout(_), InvObs)),
    assertion(\+ sub_term(position(jack, _), InvObs)),
    assertion(\+ sub_term(night_trail(_), InvObs)),
    assertion(\+ sub_term(hideout(_), PubObs)),
    assertion(\+ sub_term(position(jack, _), PubObs)),
    assertion(\+ sub_term(night_trail(_), PubObs)),
    assertion(sub_term(night_crime_spots([1]), InvObs)),
    assertion(sub_term(night_crime_spots([1]), PubObs)).

test(crime_spot_cannot_be_chosen_as_hideout,
     [setup(clear_knowledge_base),
      throws(error(permission_error(apply, illegal_action, _), _))]) :-
    whitechapel_game:create_game(wc_bad_hideout),
    whitechapel_game:play(wc_bad_hideout, choose_hideout(1)).

test(investigators_cannot_start_adjacent_to_crime_spot_or_overlap,
     [setup(clear_knowledge_base)]) :-
    whitechapel_game:create_game(wc_place),
    whitechapel_game:play(wc_place, choose_hideout(14)),
    whitechapel_game:play(wc_place, choose_crime_spot(1)),
    board_game:available_actions(wc_place, Actions1),
    assertion(\+ memberchk(place_investigator(i1, c1), Actions1)),
    assertion(memberchk(place_investigator(i1, c2), Actions1)),
    whitechapel_game:play(wc_place, place_investigator(i1, c2)),
    board_game:available_actions(wc_place, Actions2),
    assertion(\+ memberchk(place_investigator(i2, c2), Actions2)).

test(search_clue_finds_visited_circle_and_marks_empty_circle,
     [setup(clear_knowledge_base)]) :-
    night1_ready_game(wc_clue),
    whitechapel_game:play(wc_clue, move_jack(2)),
    all_investigators_stay(wc_clue),
    whitechapel_game:play(wc_clue, search_clue(i1, 2)),
    whitechapel_game:play(wc_clue, search_clue(i2, 4)),
    pass_remaining_investigators(wc_clue),
    observation(wc_clue, investigators, InvObs),
    assertion(sub_term(found_clues([2]), InvObs)),
    assertion(sub_term(checked_no_clue([4]), InvObs)),
    assertion(\+ sub_term(position(jack, _), InvObs)),
    assertion(\+ sub_term(night_trail(_), InvObs)),
    whitechapel_game:current_player(wc_clue, jack).

test(failed_arrest_does_not_end_game_or_mark_clue,
     [setup(clear_knowledge_base)]) :-
    night1_ready_game(wc_miss),
    whitechapel_game:play(wc_miss, move_jack(2)),
    all_investigators_stay(wc_miss),
    whitechapel_game:play(wc_miss, arrest(i1, 3)),
    whitechapel_game:game_status(wc_miss, active),
    observation(wc_miss, investigators, InvObs),
    assertion(sub_term(found_clues([]), InvObs)),
    assertion(sub_term(checked_no_clue([]), InvObs)).

test(correct_arrest_wins_immediately_for_investigators,
     [setup(clear_knowledge_base)]) :-
    night1_ready_game(wc_arrest),
    whitechapel_game:play(wc_arrest, move_jack(2)),
    all_investigators_stay(wc_arrest),
    whitechapel_game:play(wc_arrest, arrest(i1, 2)),
    whitechapel_game:game_status(wc_arrest, finished),
    whitechapel_game:game_result(wc_arrest, winner(investigators)).

test(non_adjacent_jack_move_is_rejected,
     [setup(clear_knowledge_base),
      throws(error(permission_error(apply, illegal_action, _), _))]) :-
    night1_ready_game(wc_illegal),
    whitechapel_game:play(wc_illegal, move_jack(14)).

test(investigators_cannot_move_into_occupied_crossing,
     [setup(clear_knowledge_base)]) :-
    night1_ready_game(wc_block),
    whitechapel_game:play(wc_block, move_jack(2)),
    board_game:available_actions(wc_block, Actions),
    assertion(\+ memberchk(move_investigator(i1, c3), Actions)),
    assertion(memberchk(move_investigator(i1, c1), Actions)),
    assertion(memberchk(stay(i1), Actions)).

test(jack_wins_after_surviving_all_four_nights_with_double_crime_on_night_three,
     [setup(clear_knowledge_base)]) :-
    whitechapel_game:create_game(wc_win),
    whitechapel_game:play(wc_win, choose_hideout(8)),
    % Night 1: crime 1 -> 2 -> 3 -> 8
    whitechapel_game:play(wc_win, choose_crime_spot(1)),
    place_default_investigators(wc_win),
    jack_turn_to(wc_win, [2, 3]),
    whitechapel_game:play(wc_win, move_jack(8)),
    observation(wc_win, public, N2Obs),
    assertion(sub_term(night(2), N2Obs)),
    assertion(sub_term(crimes_remaining(1), N2Obs)),
    assertion(sub_term(found_clues([]), N2Obs)),
    assertion(sub_term(night_crime_spots([]), N2Obs)),
    % Night 2: crime 5 -> 4 -> 3 -> 8
    board_game:available_actions(wc_win, N2Crimes),
    assertion(\+ memberchk(choose_crime_spot(1), N2Crimes)),
    whitechapel_game:play(wc_win, choose_crime_spot(5)),
    jack_turn_to(wc_win, [4, 3]),
    whitechapel_game:play(wc_win, move_jack(8)),
    observation(wc_win, public, N3Obs),
    assertion(sub_term(night(3), N3Obs)),
    assertion(sub_term(crimes_remaining(2), N3Obs)),
    % Night 3: TWO distinct crimes (11, 15) -> 14 -> 13 -> 8
    whitechapel_game:play(wc_win, choose_crime_spot(11)),
    observation(wc_win, public, N3MidObs),
    assertion(sub_term(phase(choose_crime_spot), N3MidObs)),
    assertion(sub_term(crimes_remaining(1), N3MidObs)),
    board_game:available_actions(wc_win, N3SecondCrimes),
    assertion(\+ memberchk(choose_crime_spot(11), N3SecondCrimes)),
    whitechapel_game:play(wc_win, choose_crime_spot(15)),
    jack_turn_to(wc_win, [14, 13]),
    whitechapel_game:play(wc_win, move_jack(8)),
    observation(wc_win, public, N4Obs),
    assertion(sub_term(night(4), N4Obs)),
    assertion(sub_term(crimes_remaining(1), N4Obs)),
    % Night 4: crime 19 -> 14 -> 13 -> 8
    whitechapel_game:play(wc_win, choose_crime_spot(19)),
    jack_turn_to(wc_win, [14, 13]),
    whitechapel_game:play(wc_win, move_jack(8)),
    whitechapel_game:game_status(wc_win, finished),
    whitechapel_game:game_result(wc_win, winner(jack)).

test(jack_loses_if_hideout_not_reached_within_15_moves,
     [setup(clear_knowledge_base)]) :-
    night1_ready_game(wc_timeout),
    jack_turn_to(wc_timeout, [2, 3, 2, 3, 2, 3, 2, 3, 2, 3, 2, 3, 2, 3]),
    whitechapel_game:game_status(wc_timeout, active),
    whitechapel_game:play(wc_timeout, move_jack(2)),
    whitechapel_game:game_status(wc_timeout, finished),
    whitechapel_game:game_result(wc_timeout, winner(investigators)).

% --- Test helpers ---

night1_ready_game(GameId) :-
    whitechapel_game:create_game(GameId),
    whitechapel_game:play(GameId, choose_hideout(14)),
    whitechapel_game:play(GameId, choose_crime_spot(1)),
    place_default_investigators(GameId).

place_default_investigators(GameId) :-
    maplist(whitechapel_game:play(GameId), [
        place_investigator(i1, c2),
        place_investigator(i2, c3),
        place_investigator(i3, c4),
        place_investigator(i4, c10),
        place_investigator(i5, c12)
    ]).

all_investigators_stay(GameId) :-
    investigator_ids(Ids),
    maplist(stay_action(GameId), Ids).

stay_action(GameId, Id) :-
    whitechapel_game:play(GameId, stay(Id)).

pass_remaining_investigators(GameId) :-
    whitechapel_game:current_player(GameId, Actor),
    (   Actor == jack
    ->  true
    ;   whitechapel_game:state(
            GameId,
            whitechapel_state(_, investigators_action, _, _, _, _, _, _, _, _, _, _, _, [Id|_], running)
        ),
        whitechapel_game:play(GameId, pass(Id)),
        pass_remaining_investigators(GameId)
    ).

jack_turn_to(_, []) :-
    !.
jack_turn_to(GameId, [Dest|Rest]) :-
    whitechapel_game:play(GameId, move_jack(Dest)),
    all_investigators_stay(GameId),
    pass_remaining_investigators(GameId),
    jack_turn_to(GameId, Rest).

:- end_tests(whitechapel_game).
