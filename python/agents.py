from __future__ import annotations

import json
import math
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, List, Mapping, Protocol, Sequence


@dataclass(frozen=True)
class _TranspositionEntry:
    lower: float
    upper: float
    action: int | None


class SnapshotProvider(Protocol):
    def replay_game(
        self,
        game_id: str,
        instance_id: str,
        moves: Sequence[int],
    ) -> Dict[str, Any]: ...


@dataclass
class GameTurn:
    engine: SnapshotProvider
    game_id: str
    instance_id: str
    moves: List[int]
    snapshot: Dict[str, Any]
    spiel_state: Any = None


class Agent(Protocol):
    def choose_action(self, turn: GameTurn) -> int: ...


class HumanAgent:
    def choose_action(self, turn: GameTurn) -> int:
        legal_actions = turn.snapshot["legal_actions"]
        while True:
            if turn.game_id == "prolog_tic_tac_toe":
                prompt = "Elige casilla (1-9): "
            else:
                prompt = f"Elige una acción legal {legal_actions}: "
            try:
                chosen = int(input(prompt))
            except ValueError:
                print("Introduce un número.")
                continue
            action = chosen - 1 if turn.game_id == "prolog_tic_tac_toe" else chosen
            if action in legal_actions:
                return action
            print("Esa acción no es legal.")


class MinimaxAgent:
    """Exact alpha-beta search whose states and legal moves come from Prolog."""

    def __init__(self) -> None:
        self.visited_states = 0
        self.cache_hits = 0
        self._transpositions: dict[
            tuple[tuple[Any, ...], int], _TranspositionEntry
        ] = {}

    def choose_action(self, turn: GameTurn) -> int:
        if turn.snapshot["terminal"]:
            raise ValueError("Cannot choose an action in a terminal state")

        self.visited_states = 0
        self.cache_hits = 0
        self._transpositions.clear()
        root_player = turn.snapshot["current_player"]
        _, action = self._search(
            turn,
            turn.moves,
            turn.snapshot,
            root_player,
            -math.inf,
            math.inf,
        )
        if action is None:
            raise RuntimeError("Minimax found no action in a non-terminal state")
        return action

    def _search(
        self,
        turn: GameTurn,
        moves: Sequence[int],
        snapshot: Mapping[str, Any],
        root_player: int,
        alpha: float,
        beta: float,
    ) -> tuple[float, int | None]:
        self.visited_states += 1
        if snapshot["terminal"]:
            return float(snapshot["returns"][root_player]), None

        key = self._transposition_key(turn.game_id, snapshot)
        entry = self._transpositions.get(key) if key is not None else None
        if entry is not None:
            self.cache_hits += 1
            if entry.lower == entry.upper:
                return entry.lower, entry.action
            if entry.lower >= beta:
                return entry.lower, entry.action
            if entry.upper <= alpha:
                return entry.upper, entry.action
            alpha = max(alpha, entry.lower)
            beta = min(beta, entry.upper)
        search_alpha, search_beta = alpha, beta

        maximizing = snapshot["current_player"] == root_player
        best_value = -math.inf if maximizing else math.inf
        best_action: int | None = None
        actions = list(snapshot["legal_actions"])
        if turn.game_id == "prolog_tic_tac_toe":
            priority = {
                action: index
                for index, action in enumerate((4, 0, 2, 6, 8, 1, 3, 5, 7))
            }
            actions.sort(key=lambda action: priority[action])

        for action in actions:
            child_moves = [*moves, action]
            child_snapshot = turn.engine.replay_game(
                turn.game_id,
                f"{turn.instance_id}_minimax",
                child_moves,
            )
            value, _ = self._search(
                turn,
                child_moves,
                child_snapshot,
                root_player,
                alpha,
                beta,
            )
            if maximizing:
                if value > best_value:
                    best_value, best_action = value, action
                alpha = max(alpha, best_value)
            else:
                if value < best_value:
                    best_value, best_action = value, action
                beta = min(beta, best_value)
            if beta <= alpha:
                break

        if key is not None:
            previous = self._transpositions.get(key)
            lower = previous.lower if previous is not None else -math.inf
            upper = previous.upper if previous is not None else math.inf
            if best_value <= search_alpha:
                upper = min(upper, best_value)
            elif best_value >= search_beta:
                lower = max(lower, best_value)
            else:
                lower = best_value
                upper = best_value
            if lower > upper:
                raise RuntimeError("Minimax transposition bounds are inconsistent")
            self._transpositions[key] = _TranspositionEntry(
                lower,
                upper,
                best_action,
            )

        return best_value, best_action

    @staticmethod
    def _transposition_key(
        game_id: str,
        snapshot: Mapping[str, Any],
    ) -> tuple[tuple[Any, ...], int] | None:
        if game_id != "prolog_tic_tac_toe":
            return None
        return (
            tuple(snapshot["observation"]),
            snapshot["current_player"],
        )


class AlphaZeroAgent:
    def __init__(self, bot: Any) -> None:
        self._bot = bot

    @classmethod
    def load(
        cls,
        game: Any,
        weights_path: Path,
        checkpoint: str,
        game_name: str,
    ) -> AlphaZeroAgent:
        weights_path = weights_path.expanduser().resolve()
        config_path = weights_path / "config.json"
        if not config_path.is_file():
            raise FileNotFoundError(f"Training config not found: {config_path}")
        config = json.loads(config_path.read_text(encoding="utf-8"))
        if config["game"] != game_name:
            raise ValueError(
                f"Checkpoint is for {config['game']!r}, not {game_name!r}"
            )
        if config["observation_shape"] != list(game.observation_tensor_shape()):
            raise ValueError("Checkpoint observation shape does not match the game")
        if config["output_size"] != game.num_distinct_actions():
            raise ValueError("Checkpoint action count does not match the game")
        checkpoint_path = weights_path / f"checkpoint-{checkpoint}"
        if not checkpoint_path.is_dir():
            raise FileNotFoundError(f"Checkpoint not found: {checkpoint_path}")

        from open_spiel.python.algorithms import mcts
        from open_spiel.python.algorithms.alpha_zero import evaluator, utils

        model = utils.api_selector(config["nn_api_version"]).Model.build_model(
            config["nn_model"],
            config["observation_shape"],
            config["output_size"],
            config["nn_width"],
            config["nn_depth"],
            config["weight_decay"],
            config["learning_rate"],
            str(weights_path),
            decouple_weight_decay=config["decouple_weight_decay"],
        )
        model.load_checkpoint(checkpoint)
        az_evaluator = evaluator.AlphaZeroEvaluator(game, model)
        bot = mcts.MCTSBot(
            game,
            config["uct_c"],
            config["max_simulations"],
            az_evaluator,
            solve=True,
            dont_return_chance_node=True,
        )
        return cls(bot)

    def choose_action(self, turn: GameTurn) -> int:
        if turn.spiel_state is None:
            raise RuntimeError("AlphaZero requires an OpenSpiel state")
        return self._bot.step(turn.spiel_state)
