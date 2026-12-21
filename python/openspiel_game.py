"""Generic OpenSpiel adapter for games described by the Prolog engine."""

from __future__ import annotations

import atexit
import os
import re
from functools import lru_cache
from typing import Any, Dict, List, Mapping, Optional, Sequence

import numpy as np
import pyspiel
from open_spiel.python.observation import IIGObserverForPublicInfoGame

from python.game_engine import GameEngine

_GAME_NAME = "prolog_generic"
_TERMINAL_PLAYER = pyspiel.PlayerId.TERMINAL
_ENGINE: Optional[GameEngine] = None
_ENGINE_PID: Optional[int] = None

_GAME_TYPE = pyspiel.GameType(
    short_name=_GAME_NAME,
    long_name="Generic Prolog Game",
    dynamics=pyspiel.GameType.Dynamics.SEQUENTIAL,
    chance_mode=pyspiel.GameType.ChanceMode.DETERMINISTIC,
    information=pyspiel.GameType.Information.PERFECT_INFORMATION,
    utility=pyspiel.GameType.Utility.ZERO_SUM,
    reward_model=pyspiel.GameType.RewardModel.TERMINAL,
    max_num_players=2,
    min_num_players=2,
    provides_information_state_string=True,
    provides_information_state_tensor=False,
    provides_observation_string=True,
    provides_observation_tensor=True,
    parameter_specification={"game_id": ""},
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


@lru_cache(maxsize=4096)
def _cached_snapshot(
    game_id: str,
    instance_id: str,
    moves: tuple[int, ...],
) -> Dict[str, Any]:
    return _engine().replay_game(game_id, instance_id, moves)


def _validate_metadata(metadata: Mapping[str, Any]) -> Dict[str, Any]:
    result = dict(metadata)
    game_id = result.get("game_id")
    if not isinstance(game_id, str) or not re.fullmatch(
        r"[a-z][a-z0-9_]*", game_id
    ):
        raise ValueError(f"Invalid Prolog game ID: {game_id!r}")

    required_alpha_zero_properties = {
        "dynamics": "sequential",
        "chance_mode": "deterministic",
        "information": "perfect",
        "utility": "zero_sum",
        "reward_model": "terminal",
    }
    for property_name, expected in required_alpha_zero_properties.items():
        if result.get(property_name) != expected:
            raise ValueError(
                f"AlphaZero requires {property_name}={expected!r}; "
                f"game {game_id} declares {result.get(property_name)!r}"
            )

    if result.get("num_players") != 2:
        raise ValueError(f"AlphaZero requires two players; game {game_id} does not")
    if result.get("min_num_players") != 2 or result.get("max_num_players") != 2:
        raise ValueError(f"Game {game_id} must have exactly two players")

    observation_shape = result.get("observation_shape")
    if (
        not isinstance(observation_shape, list)
        or not observation_shape
        or any(
            not isinstance(dimension, int) or dimension < 1
            for dimension in observation_shape
        )
    ):
        raise ValueError(
            f"Invalid observation shape for {game_id}: {observation_shape!r}"
        )

    num_actions = result.get("num_distinct_actions")
    if not isinstance(num_actions, int) or num_actions < 1:
        raise ValueError(f"Invalid action count for {game_id}: {num_actions!r}")

    for key in (
        "max_chance_outcomes",
        "max_game_length",
        "min_utility",
        "max_utility",
        "utility_sum",
    ):
        if key not in result:
            raise ValueError(f"Game {game_id} is missing metadata field {key!r}")
    return result


def register_game(metadata: Mapping[str, Any]) -> str:
    """Validate engine metadata and return the parameterized PySpiel game name."""
    metadata = _validate_metadata(metadata)
    return f'{_GAME_NAME}(game_id={metadata["game_id"]})'


class PrologGame(pyspiel.Game):
    """A PySpiel game whose descriptor and transitions come from Prolog."""

    def __init__(self, params: Optional[Dict[str, Any]] = None) -> None:
        params = params or {}
        game_id = params.get("game_id")
        if not isinstance(game_id, str):
            raise ValueError("The Prolog game requires a string game_id parameter")
        metadata = _validate_metadata(_engine().game_info(game_id))
        game_info = pyspiel.GameInfo(
            num_distinct_actions=metadata["num_distinct_actions"],
            max_chance_outcomes=metadata["max_chance_outcomes"],
            num_players=metadata["num_players"],
            min_utility=metadata["min_utility"],
            max_utility=metadata["max_utility"],
            utility_sum=metadata["utility_sum"],
            max_game_length=metadata["max_game_length"],
        )
        super().__init__(_GAME_TYPE, game_info, params)

    def new_initial_state(self, state: Any = None) -> PrologState:
        moves: Sequence[int] = []
        if state is not None:
            if isinstance(state, pyspiel.StateStruct):
                state = state.to_dict()
            moves = state["moves"]
        return PrologState(self, moves)

    def make_py_observer(
        self,
        iig_obs_type: Any = None,
        params: Optional[Dict[str, Any]] = None,
    ) -> Any:
        if iig_obs_type is None or (
            iig_obs_type.public_info and not iig_obs_type.perfect_recall
        ):
            metadata = _validate_metadata(
                _engine().game_info(self.get_parameters()["game_id"])
            )
            return PrologObserver(metadata["observation_shape"], params)
        return IIGObserverForPublicInfoGame(iig_obs_type, params)


class PrologState(pyspiel.State):
    """An OpenSpiel state reconstructed by the Prolog game provider."""

    def __init__(
        self,
        game: PrologGame,
        moves: Optional[Sequence[int]] = None,
    ) -> None:
        super().__init__(game)
        self._game_id = game.get_parameters()["game_id"]
        self._instance_id = f"{self._game_id}_openspiel"
        self._metadata = _validate_metadata(_engine().game_info(self._game_id))
        self._moves = list(moves or [])
        self._refresh()

    def current_player(self) -> int:
        if self._snapshot["terminal"]:
            return _TERMINAL_PLAYER
        return self._snapshot["current_player"]

    def _legal_actions(self, player: int) -> List[int]:
        if self._snapshot["terminal"] or player != self.current_player():
            return []
        return list(self._snapshot["legal_actions"])

    def _apply_action(self, action: int) -> None:
        if action not in self._snapshot["legal_actions"]:
            raise ValueError(f"Illegal action: {action}")
        self._moves.append(action)
        self._refresh()

    def _action_to_string(self, player: int, action: int) -> str:
        del player
        return f"action({action})"

    def _information_state_string(self, player: int) -> str:
        return f"player={player}; moves={self._moves}"

    def is_terminal(self) -> bool:
        return self._snapshot["terminal"]

    def returns(self) -> List[float]:
        return list(self._snapshot["returns"])

    def __str__(self) -> str:
        return str(self._snapshot["observation"])

    def _to_struct(self) -> Dict[str, Any]:
        return {
            "game_id": self._game_id,
            "moves": list(self._moves),
        }

    def _action_to_struct(self, player: int, action: int) -> Dict[str, int]:
        del player
        return {"action_id": action}

    def _struct_to_actions(self, action_dict: Dict[str, int]) -> List[int]:
        return [action_dict["action_id"]]

    def _to_observation_struct(self, player: int) -> Dict[str, Any]:
        del player
        return {
            "observation": np.asarray(
                self._snapshot["observation"],
                dtype=np.float32,
            )
        }

    def _refresh(self) -> None:
        snapshot = _cached_snapshot(
            self._game_id,
            self._instance_id,
            tuple(self._moves),
        )
        observation_size = int(np.prod(self._metadata["observation_shape"]))
        if len(snapshot["observation"]) != observation_size:
            raise ValueError(
                f"Game {self._game_id} returned {len(snapshot['observation'])} "
                f"observation values; expected {observation_size}"
            )
        if len(snapshot["returns"]) != self._metadata["num_players"]:
            raise ValueError(
                f"Game {self._game_id} returned an invalid player utility vector"
            )
        num_actions = self._metadata["num_distinct_actions"]
        if any(
            not isinstance(action, int) or not 0 <= action < num_actions
            for action in snapshot["legal_actions"]
        ):
            raise ValueError(f"Game {self._game_id} returned invalid legal actions")
        self._snapshot = snapshot


class PrologObserver:
    """Observation tensor backed by the engine's encoded numeric features."""

    def __init__(
        self,
        observation_shape: Sequence[int],
        params: Optional[Dict[str, Any]],
    ) -> None:
        if params:
            raise ValueError(f"Observation parameters not supported: {params}")
        self._shape = tuple(observation_shape)
        self._size = int(np.prod(self._shape))
        self.tensor = np.zeros(self._size, dtype=np.float32)
        self.dict = {"observation": self.tensor.reshape(self._shape)}

    def set_from(self, state: PrologState, player: int) -> None:
        del player
        values = np.asarray(state._snapshot["observation"], dtype=np.float32)
        if values.size != self._size:
            raise ValueError("The Prolog engine returned an invalid observation tensor")
        self.dict["observation"][...] = values.reshape(self._shape)

    def string_from(self, state: PrologState, player: int) -> str:
        del player
        return str(state)


pyspiel.register_game(_GAME_TYPE, PrologGame)
