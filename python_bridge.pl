:- use_module(library(error)).
:- use_module(library(http/json)).
:- use_module(library(readutil)).
:- use_module(board_game, [available_actions/2]).
:- use_module(prolog_game_registry).
:- use_module(prolog_game_tic_tac_toe).
:- use_module(prolog_game_whitechapel).
:- use_module(rule_engine, [clear_knowledge_base/0]).

main :-
    json_loop.

json_loop :-
    repeat,
    read_line_to_string(user_input, Line),
    (   Line == end_of_file
    ->  !
    ;   once(handle_line(Line)),
        fail
    ).

handle_line(Line) :-
    catch(
        (   parse_request(Line, Request),
            request_response(Request, Response)
        ),
        Error,
        error_response(null, Error, Response)
    ),
    json_write_dict(user_output, Response, [width(0)]),
    nl(user_output),
    flush_output(user_output).

parse_request(Line, Request) :-
    setup_call_cleanup(
        open_string(Line, Stream),
        json_read_dict(Stream, Request),
        close(Stream)),
    must_be(dict, Request).

request_response(Request, Response) :-
    request_id(Request, Id),
    catch(
        (   dispatch(Request, Result),
            Response = _{id:Id, result:Result}
        ),
        Error,
        error_response(Id, Error, Response)
    ).

request_id(Request, Id) :-
    (   get_dict(id, Request, Id)
    ->  true
    ;   Id = null
    ).

dispatch(Request, Result) :-
    get_dict(command, Request, CommandValue),
    command_atom(CommandValue, Command),
    (   get_dict(args, Request, Args)
    ->  must_be(dict, Args)
    ;   throw(error(existence_error(key, args),
                    context(dispatch/2, 'Request must include args')))
    ),
    dispatch_command(Command, Args, Result).

dispatch_command(available_games, _, Result) :-
    available_games(Result).
dispatch_command(game_info, Args, Result) :-
    argument(Args, game_id, GameId),
    game_info(GameId, Result).
dispatch_command(replay_game, Args, Result) :-
    argument(Args, game_id, GameId),
    argument(Args, instance_id, InstanceId),
    argument(Args, moves, Moves),
    replay_game(GameId, InstanceId, Moves, Result).
dispatch_command(initial_state, Args, Result) :-
    argument(Args, game_id, GameId),
    prolog_game_registry:game_initial_state(GameId, Result).
dispatch_command(apply_move, Args, Result) :-
    argument(Args, game_id, GameId),
    argument(Args, state, State),
    argument(Args, player, Player),
    argument(Args, cell, Cell),
    maplist(string_to_atom_safe, State, AtomState),
    string_to_atom_safe(Player, AtomPlayer),
    prolog_game_registry:game_apply_move(GameId, AtomState, AtomPlayer, Cell, AtomResult),
    maplist(atom_to_string_safe, AtomResult, Result).
dispatch_command(state_snapshot, Args, Result) :-
    argument(Args, game_id, GameId),
    argument(Args, state, State),
    maplist(string_to_atom_safe, State, AtomState),
    prolog_game_registry:game_state_snapshot(GameId, AtomState, Snapshot),
    result_dict(Snapshot, Result).
dispatch_command(replay_game_for_player, Args, Result) :-
    argument(Args, game_id, GameId),
    argument(Args, instance_id, InstanceId),
    argument(Args, moves, Moves),
    argument(Args, viewer, Viewer),
    replay_game(GameId, InstanceId, Moves, Viewer, Result).
dispatch_command(available_actions, Args, Result) :-
    argument(Args, game_id, GameId),
    available_actions(GameId, Actions),
    maplist(action_json, Actions, Result).
dispatch_command(reset, _, true) :-
    clear_knowledge_base.
dispatch_command(Command, _, _) :-
    throw(error(domain_error(command, Command),
                context(dispatch/2, 'Unknown game-engine command'))).

result_dict(Dict, Result) :-
    (   is_dict(Dict)
    ->  Dict = Result
    ;   throw(error(type_error(dict, Dict), context(result_dict/2, 'Expected a dict snapshot')))
    ).

argument(Args, Key, Value) :-
    (   get_dict(Key, Args, Value)
    ->  true
    ;   throw(error(existence_error(key, Key),
                    context(dispatch/2, 'Missing command argument')))
    ).

command_atom(Value, Command) :-
    (   atom(Value)
    ->  Command = Value
    ;   string(Value)
    ->  atom_string(Command, Value)
    ;   throw(error(type_error(string, Value),
                    context(dispatch/2, 'Command must be a string')))
    ).

action_json(Action, _{term:Term}) :-
    term_string(Action, Term).

error_response(Id, Error, _{id:Id, error:Message}) :-
    term_string(Error, Message, [quoted(true)]).

:- initialization(main, main).

string_to_atom_safe(S, A) :- ( atom(S) -> A = S ; atom_string(A, S) ).
atom_to_string_safe(A, S) :- ( atom(A) -> atom_string(A, S) ; S = A ).
