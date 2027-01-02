"""Generic OpenSpiel adapter for games described by the Prolog engine."""

from __future__ import annotations

import atexit
import json
import os
import re
from functools import lru_cache
from typing import Any, Dict, List, Mapping, Optional, Sequence

import numpy as np
import pyspiel

from python.game_engine import GameEngine

_GAME_TYPES = {}
for _information, _information_name in (
    ("perfect", "perfect"),
    ("imperfect", "imperfect"),
):
    for _chance, _chance_name in (
        ("deterministic", "deterministic"),
        ("stochastic", "stochastic"),
    ):
        _short_name = (
            "prolog_generic"
            if (_information, _chance) == ("perfect", "deterministic")
            else f"prolog_generic_{_information_name}_{_chance_name}"
        )
        _GAME_TYPES[(_information, _chance)] = (
            _short_name,
            pyspiel.GameType(
                short_name=_short_name,
                long_name=f"Generic Prolog Game ({_information}, {_chance})",
                dynamics=pyspiel.GameType.Dynamics.SEQUENTIAL,
                chance_mode=(
                    pyspiel.GameType.ChanceMode.DETERMINISTIC
                    if _chance == "deterministic"
                    else pyspiel.GameType.ChanceMode.EXPLICIT_STOCHASTIC
                ),
                information=(
                    pyspiel.GameType.Information.PERFECT_INFORMATION
                    if _information == "perfect"
                    else pyspiel.GameType.Information.IMPERFECT_INFORMATION
                ),
                utility=pyspiel.GameType.Utility.ZERO_SUM,
                reward_model=pyspiel.GameType.RewardModel.TERMINAL,
                max_num_players=2,
                min_num_players=2,
                provides_information_state_string=True,
                provides_information_state_tensor=False,
                provides_observation_string=True,
                provides_observation_tensor=True,
                parameter_specification={"game_id": ""},
            ),
        )
_TERMINAL_PLAYER = pyspiel.PlayerId.TERMINAL
_CHANCE_PLAYER = pyspiel.PlayerId.CHANCE
_ENGINE: Optional[GameEngine] = None
_ENGINE_PID: Optional[int] = None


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
        "utility": "zero_sum",
        "reward_model": "terminal",
    }
    for property_name, expected in required_alpha_zero_properties.items():
        if result.get(property_name) != expected:
            raise ValueError(
                f"AlphaZero requires {property_name}={expected!r}; "
                f"game {game_id} declares {result.get(property_name)!r}"
            )

    if result.get("chance_mode") not in ("deterministic", "stochastic"):
        raise ValueError(
            f"Unsupported chance mode for {game_id}: {result.get('chance_mode')!r}"
        )
    if result.get("information") not in ("perfect", "imperfect"):
        raise ValueError(
            f"Unsupported information type for {game_id}: "
            f"{result.get('information')!r}"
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
    """Validate metadata and choose the matching PySpiel game type."""
    metadata = _validate_metadata(metadata)
    game_name, _ = _GAME_TYPES[
        (metadata["information"], metadata["chance_mode"])
    ]
    return f'{game_name}(game_id={metadata["game_id"]})'


class PrologGame(pyspiel.Game):
    """A PySpiel game whose descriptor and transitions come from Prolog."""

    game_type: pyspiel.GameType

    def __init__(self, params: Optional[Dict[str, Any]] = None) -> None:
        params = params or {}
        game_id = params.get("game_id")
        if not isinstance(game_id, str):
            raise ValueError("The Prolog game requires a string game_id parameter")
        metadata = _validate_metadata(_engine().game_info(game_id))
        expected_type = _GAME_TYPES[
            (metadata["information"], metadata["chance_mode"])
        ][1]
        if expected_type.short_name != self.game_type.short_name:
            raise ValueError(
                f"Game {game_id} does not match PySpiel type "
                f"{self.game_type.short_name!r}"
            )
        game_info = pyspiel.GameInfo(
            num_distinct_actions=metadata["num_distinct_actions"],
            max_chance_outcomes=metadata["max_chance_outcomes"],
            num_players=metadata["num_players"],
            min_utility=metadata["min_utility"],
            max_utility=metadata["max_utility"],
            utility_sum=metadata["utility_sum"],
            max_game_length=metadata["max_game_length"],
        )
        super().__init__(self.game_type, game_info, params)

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
        metadata = _validate_metadata(
            _engine().game_info(self.get_parameters()["game_id"])
        )
        return PrologObserver(metadata["observation_shape"], params)


class PrologPerfectDeterministicGame(PrologGame):
    game_type = _GAME_TYPES[("perfect", "deterministic")][1]


class PrologPerfectStochasticGame(PrologGame):
    game_type = _GAME_TYPES[("perfect", "stochastic")][1]


class PrologImperfectDeterministicGame(PrologGame):
    game_type = _GAME_TYPES[("imperfect", "deterministic")][1]


class PrologImperfectStochasticGame(PrologGame):
    game_type = _GAME_TYPES[("imperfect", "stochastic")][1]


@lru_cache(maxsize=None)
def _supports_incremental(game_id: str) -> bool:
    """Whether a game exposes the incremental state-list API."""
    engine = _engine()
    try:
        metadata = _validate_metadata(engine.game_info(game_id))
        if (
            metadata["information"] != "perfect"
            or metadata["chance_mode"] != "deterministic"
        ):
            return False
        state = engine.initial_state(game_id)
        engine.state_snapshot(game_id, state)
    except Exception:
        return False
    return True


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
        self._incremental = _supports_incremental(self._game_id)
        self._state_list: Optional[List[str]] = None
        if self._incremental:
            self._state_list = _engine().initial_state(self._game_id)
            for i, move in enumerate(self._moves):
                player = self._player_for_index(i)
                self._state_list = _engine().apply_move(
                    self._game_id, self._state_list, player, move + 1
                )
        self._refresh()

    def _player_for_index(self, index: int) -> str:
        # Moves are 0-indexed actions; players alternate starting with player_0
        return "player_0" if index % 2 == 0 else "player_1"

    def current_player(self) -> int:
        if self._snapshot["terminal"]:
            return _TERMINAL_PLAYER
        return self._snapshot["current_player"]

    def _legal_actions(self, player: int) -> List[int]:
        if self._snapshot["terminal"] or player != self.current_player():
            return []
        return list(self._snapshot["legal_actions"])

    def chance_outcomes(self) -> List[tuple[int, float]]:
        return [
            (outcome["action"], float(outcome["probability"]))
            for outcome in self._snapshot.get("chance_outcomes", [])
        ]

    def _apply_action(self, action: int) -> None:
        if action not in self._snapshot["legal_actions"]:
            raise ValueError(f"Illegal action: {action}")
        if self._incremental and self._state_list is not None:
            player = self._player_for_index(len(self._moves))
            self._state_list = _engine().apply_move(
                self._game_id, self._state_list, player, action + 1
            )
        self._moves.append(action)
        self._refresh()

    def _action_to_string(self, player: int, action: int) -> str:
        del player
        return f"action({action})"

    def _information_state_string(self, player: int) -> str:
        if self._metadata["information"] == "perfect":
            return f"player={player}; moves={self._moves}"
        return self._private_information_history(player)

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
        return {
            "observation": np.asarray(
                self._observation_for_player(self._snapshot, player),
                dtype=np.float32,
            )
        }

    def _observation_for_player(
        self, snapshot: Mapping[str, Any], player: int
    ) -> Sequence[float]:
        observations = snapshot.get("observations")
        if observations is None:
            return snapshot["observation"]
        if not 0 <= player < len(observations):
            raise ValueError(f"Invalid observation player index: {player}")
        return observations[player]

    def _private_information_history(self, player: int) -> str:
        history = []
        for prefix_length in range(len(self._moves) + 1):
            prefix = tuple(self._moves[:prefix_length])
            snapshot = _cached_snapshot(
                self._game_id,
                self._instance_id,
                prefix,
            )
            if snapshot["terminal"] or snapshot["current_player"] != player:
                continue
            decision = {
                "observation": list(self._observation_for_player(snapshot, player))
            }
            if prefix_length < len(self._moves):
                action = self._moves[prefix_length]
                if action in snapshot["legal_actions"]:
                    decision["action"] = action
            history.append(decision)
        return json.dumps(
            {"player": player, "history": history},
            separators=(",", ":"),
        )

    def _refresh(self) -> None:
        if self._incremental and self._state_list is not None:
            snapshot = _engine().state_snapshot(self._game_id, self._state_list)
            # Add game_id and instance_id for compatibility
            snapshot = dict(snapshot)
            snapshot["game_id"] = self._game_id
            snapshot["instance_id"] = self._instance_id
        else:
            snapshot = _cached_snapshot(
                self._game_id,
                self._instance_id,
                tuple(self._moves),
            )
        observation_size = int(np.prod(self._metadata["observation_shape"]))
        observations = snapshot.get("observations")
        if self._metadata["information"] == "imperfect":
            if (
                not isinstance(observations, list)
                or len(observations) != self._metadata["num_players"]
            ):
                raise ValueError(
                    f"Game {self._game_id} must return one observation per player"
                )
        if observations is None:
            observations = [snapshot["observation"]]
        for observation in observations:
            if (
                not isinstance(observation, list)
                or len(observation) != observation_size
            ):
                raise ValueError(
                    f"Game {self._game_id} returned an invalid observation "
                    f"tensor; expected {observation_size} values"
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
        chance_outcomes = snapshot.get("chance_outcomes", [])
        if not isinstance(chance_outcomes, list):
            raise ValueError(
                f"Game {self._game_id} returned invalid chance outcomes"
            )
        if snapshot["current_player"] == _CHANCE_PLAYER:
            if not chance_outcomes:
                raise ValueError(
                    f"Game {self._game_id} has a chance node without outcomes"
                )
            chance_actions = []
            probabilities = []
            for outcome in chance_outcomes:
                if not isinstance(outcome, dict):
                    raise ValueError(
                        f"Game {self._game_id} returned an invalid chance outcome"
                    )
                action = outcome.get("action")
                probability = outcome.get("probability")
                if (
                    not isinstance(action, int)
                    or action not in snapshot["legal_actions"]
                    or not isinstance(probability, (int, float))
                    or probability < 0
                ):
                    raise ValueError(
                        f"Game {self._game_id} returned an invalid chance outcome"
                    )
                chance_actions.append(action)
                probabilities.append(float(probability))
            if len(set(chance_actions)) != len(chance_actions) or not np.isclose(
                sum(probabilities), 1.0
            ):
                raise ValueError(
                    f"Game {self._game_id} returned an invalid chance distribution"
                )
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
        values = np.asarray(
            state._observation_for_player(state._snapshot, player),
            dtype=np.float32,
        )
        if values.size != self._size:
            raise ValueError("The Prolog engine returned an invalid observation tensor")
        self.dict["observation"][...] = values.reshape(self._shape)

    def string_from(self, state: PrologState, player: int) -> str:
        observation = state._observation_for_player(state._snapshot, player)
        return str(observation)


for _key, _class in (
    (("perfect", "deterministic"), PrologPerfectDeterministicGame),
    (("perfect", "stochastic"), PrologPerfectStochasticGame),
    (("imperfect", "deterministic"), PrologImperfectDeterministicGame),
    (("imperfect", "stochastic"), PrologImperfectStochasticGame),
):
    pyspiel.register_game(_GAME_TYPES[_key][1], _class)
