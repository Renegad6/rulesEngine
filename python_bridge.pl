:- use_module(library(error)).
:- use_module(library(http/json)).
:- use_module(library(readutil)).
:- use_module(tic_tac_toe).
:- use_module(board_game, [available_actions/2]).
:- use_module(prolog_game_registry).
:- use_module(prolog_game_tic_tac_toe).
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

dispatch_command(create_tic_tac_toe, Args, Result) :-
    argument(Args, game_id, GameId),
    argument(Args, players, Players),
    tic_tac_toe:create_game(GameId, Players),
    Result = _{game_id:GameId, status:active}.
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
dispatch_command(replay_tic_tac_toe, Args, Result) :-
    argument(Args, moves, Moves),
    must_be(list, Moves),
    clear_knowledge_base,
    GameId = openspiel_tic_tac_toe,
    tic_tac_toe:create_game(GameId, [player_0, player_1]),
    maplist(replay_tic_tac_toe_move(GameId), Moves),
    tic_tac_toe:game_status(GameId, Status),
    tic_tac_toe:board(GameId, Cells),
    maplist(board_cell_json, Cells, Board),
    replay_tic_tac_toe_player(Status, GameId, CurrentPlayer),
    available_actions(GameId, Actions),
    maplist(action_json, Actions, LegalActions),
    replay_tic_tac_toe_result(Status, GameId, GameResult),
    Result = _{
        board:Board,
        current_player:CurrentPlayer,
        legal_actions:LegalActions,
        result:GameResult,
        status:Status
    }.
dispatch_command(available_actions, Args, Result) :-
    argument(Args, game_id, GameId),
    available_actions(GameId, Actions),
    maplist(action_json, Actions, Result).
dispatch_command(play, Args, Result) :-
    argument(Args, game_id, GameId),
    argument(Args, cell, Cell),
    tic_tac_toe:play(GameId, Cell),
    tic_tac_toe:game_status(GameId, Status),
    Result = _{status:Status}.
dispatch_command(current_player, Args, Player) :-
    argument(Args, game_id, GameId),
    tic_tac_toe:current_player(GameId, Player).
dispatch_command(board, Args, Result) :-
    argument(Args, game_id, GameId),
    tic_tac_toe:board(GameId, Cells),
    maplist(board_cell_json, Cells, Result).
dispatch_command(game_status, Args, Status) :-
    argument(Args, game_id, GameId),
    tic_tac_toe:game_status(GameId, Status).
dispatch_command(game_result, Args, Result) :-
    argument(Args, game_id, GameId),
    tic_tac_toe:game_result(GameId, GameResult),
    result_json(GameResult, Result).
dispatch_command(reset, _, true) :-
    clear_knowledge_base.
dispatch_command(Command, _, _) :-
    throw(error(domain_error(command, Command),
                context(dispatch/2, 'Unknown game-engine command'))).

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

action_json(play(_, Cell), _{type:play, cell:Cell}) :-
    !.
action_json(Action, _{term:Term}) :-
    term_string(Action, Term).

board_cell_json(cell(Cell, empty), _{cell:Cell, value:empty}).
board_cell_json(cell(Cell, mark(Player)), _{cell:Cell, value:Player}).

result_json(winner(Player), _{outcome:winner, player:Player}).
result_json(draw, _{outcome:draw}).

replay_tic_tac_toe_move(GameId, Cell) :-
    must_be(integer, Cell),
    tic_tac_toe:play(GameId, Cell).

replay_tic_tac_toe_player(active, GameId, Player) :-
    !,
    tic_tac_toe:current_player(GameId, Player).
replay_tic_tac_toe_player(finished, _, null).

replay_tic_tac_toe_result(active, _, null) :-
    !.
replay_tic_tac_toe_result(finished, GameId, Result) :-
    tic_tac_toe:game_result(GameId, GameResult),
    result_json(GameResult, Result).

error_response(Id, Error, _{id:Id, error:Message}) :-
    term_string(Error, Message, [quoted(true)]).

:- initialization(main, main).
