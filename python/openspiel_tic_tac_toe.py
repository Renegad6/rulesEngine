"""OpenSpiel adapter for the Prolog tic-tac-toe rules engine.

Importing this module registers ``prolog_tic_tac_toe`` with PySpiel.
"""

from __future__ import annotations

import atexit
import os
from typing import Any, Dict, List, Optional, Sequence

import numpy as np
from open_spiel.python.observation import IIGObserverForPublicInfoGame
import pyspiel

from python.game_engine import GameEngine

GAME_NAME = "prolog_tic_tac_toe"
_NUM_PLAYERS = 2
_NUM_CELLS = 9
_NUM_ROWS = 3
_NUM_COLS = 3
_ENGINE: Optional[GameEngine] = None
_ENGINE_PID: Optional[int] = None

_GAME_TYPE = pyspiel.GameType(
    short_name=GAME_NAME,
    long_name="Prolog Tic-Tac-Toe",
    dynamics=pyspiel.GameType.Dynamics.SEQUENTIAL,
    chance_mode=pyspiel.GameType.ChanceMode.DETERMINISTIC,
    information=pyspiel.GameType.Information.PERFECT_INFORMATION,
    utility=pyspiel.GameType.Utility.ZERO_SUM,
    reward_model=pyspiel.GameType.RewardModel.TERMINAL,
    max_num_players=_NUM_PLAYERS,
    min_num_players=_NUM_PLAYERS,
    provides_information_state_string=True,
    provides_information_state_tensor=False,
    provides_observation_string=True,
    provides_observation_tensor=True,
    parameter_specification={},
)
_GAME_INFO = pyspiel.GameInfo(
    num_distinct_actions=_NUM_CELLS,
    max_chance_outcomes=0,
    num_players=_NUM_PLAYERS,
    min_utility=-1.0,
    max_utility=1.0,
    utility_sum=0.0,
    max_game_length=_NUM_CELLS,
)


def _engine() -> GameEngine:
    global _ENGINE, _ENGINE_PID
    process_id = os.getpid()
    if _ENGINE is None or _ENGINE_PID != process_id:
        _ENGINE = GameEngine()
        _ENGINE_PID = process_id
    return _ENGINE


def _close_engine() -> None:
    if _ENGINE is not None and _ENGINE_PID == os.getpid():
        _ENGINE.close()


atexit.register(_close_engine)


class PrologTicTacToeGame(pyspiel.Game):
    """Two-player sequential game whose rules are evaluated in Prolog."""

    def __init__(self, params: Optional[Dict[str, Any]] = None) -> None:
        super().__init__(_GAME_TYPE, _GAME_INFO, params or {})

    def new_initial_state(self, state: Any = None) -> PrologTicTacToeState:
        if state is not None:
            if isinstance(state, pyspiel.StateStruct):
                state = state.to_dict()
            state = state["moves"]
        return PrologTicTacToeState(self, state)

    def make_py_observer(
        self, iig_obs_type: Any = None, params: Optional[Dict[str, Any]] = None
    ) -> Any:
        if iig_obs_type is None or (
            iig_obs_type.public_info and not iig_obs_type.perfect_recall
        ):
            return BoardObserver(params)
        return IIGObserverForPublicInfoGame(iig_obs_type, params)


class PrologTicTacToeState(pyspiel.State):
    """A PySpiel state backed by Prolog-inferred board snapshots."""

    def __init__(
        self,
        game: PrologTicTacToeGame,
        moves: Optional[Sequence[int]] = None,
    ) -> None:
        super().__init__(game)
        self._moves = list(moves or [])
        self._refresh(self._moves)

    def current_player(self) -> int:
        if self._is_terminal:
            return pyspiel.PlayerId.TERMINAL
        return self._current_player

    def _legal_actions(self, player: int) -> List[int]:
        if self._is_terminal or player != self._current_player:
            return []
        return list(self._legal_action_ids)

    def _apply_action(self, action: int) -> None:
        if action not in self._legal_action_ids:
            raise ValueError(f"Illegal action: {action}")
        next_moves = [*self._moves, action + 1]
        self._refresh(next_moves)
        self._moves = next_moves

    def _action_to_string(self, player: int, action: int) -> str:
        del player
        row, col = divmod(action, _NUM_COLS)
        return f"play({row},{col})"

    def _information_state_string(self, player: int) -> str:
        return f"player={player}\n{self}"

    def is_terminal(self) -> bool:
        return self._is_terminal

    def returns(self) -> List[float]:
        return list(self._returns)

    def __str__(self) -> str:
        symbols = {"empty": ".", "player_0": "x", "player_1": "o"}
        rows = [
            "".join(
                symbols[self._board[row * _NUM_COLS + col]]
                for col in range(_NUM_COLS)
            )
            for row in range(_NUM_ROWS)
        ]
        return "\n".join(rows)

    def _to_struct(self) -> Dict[str, Any]:
        return {
            "current_player": "Terminal"
            if self._is_terminal
            else ("x" if self._current_player == 0 else "o"),
            "board": [
                {"empty": ".", "player_0": "x", "player_1": "o"}[cell]
                for cell in self._board
            ],
            "moves": list(self._moves),
        }

    def _action_to_struct(self, player: int, action: int) -> Dict[str, int]:
        del player
        row, col = divmod(action, _NUM_COLS)
        return {"row": row, "col": col}

    def _struct_to_actions(self, action_dict: Dict[str, int]) -> List[int]:
        return [action_dict["row"] * _NUM_COLS + action_dict["col"]]

    def _to_observation_struct(self, player: int) -> Dict[str, Any]:
        del player
        return self._to_struct()

    def _refresh(self, moves: Sequence[int]) -> None:
        snapshot = _engine().replay_tic_tac_toe(moves)
        self._board = [cell["value"] for cell in snapshot["board"]]
        self._is_terminal = snapshot["status"] == "finished"
        self._legal_action_ids = [
            action["cell"] - 1 for action in snapshot["legal_actions"]
        ]
        if self._is_terminal:
            result = snapshot["result"]
            if result["outcome"] == "draw":
                self._returns = [0.0, 0.0]
            else:
                winner = 0 if result["player"] == "player_0" else 1
                self._returns = [1.0, -1.0] if winner == 0 else [-1.0, 1.0]
            self._current_player = pyspiel.PlayerId.TERMINAL
        else:
            self._current_player = (
                0 if snapshot["current_player"] == "player_0" else 1
            )
            self._returns = [0.0, 0.0]


class BoardObserver:
    """Observation tensor with one plane per mark and one for empty cells."""

    def __init__(self, params: Optional[Dict[str, Any]]) -> None:
        if params:
            raise ValueError(f"Observation parameters not supported: {params}")
        shape = (1 + _NUM_PLAYERS, _NUM_ROWS, _NUM_COLS)
        self.tensor = np.zeros(np.prod(shape), dtype=np.float32)
        self.dict = {"observation": self.tensor.reshape(shape)}

    def set_from(self, state: PrologTicTacToeState, player: int) -> None:
        del player
        observation = self.dict["observation"]
        observation.fill(0)
        plane_by_cell = {"empty": 0, "player_0": 1, "player_1": 2}
        for cell, value in enumerate(state._board):
            row, col = divmod(cell, _NUM_COLS)
            observation[plane_by_cell[value], row, col] = 1

    def string_from(self, state: PrologTicTacToeState, player: int) -> str:
        del player
        return str(state)


pyspiel.register_game(_GAME_TYPE, PrologTicTacToeGame)
