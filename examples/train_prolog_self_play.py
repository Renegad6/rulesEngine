import argparse
import json
from pathlib import Path
from typing import Any, Callable, Mapping, Sequence

from flax import serialization
from flax import linen as nn
import jax
import jax.numpy as jnp
import numpy as np
import optax

from python import GameEngine

_NUM_ACTIONS = 9
_OBSERVATION_SIZE = 18
_PLAYER_NAMES = ("player_0", "player_1")


class PolicyValueNetwork(nn.Module):
    """Policy and value model used by both players during self-play."""

    width: int = 64

    @nn.compact
    def __call__(self, observation: jax.Array) -> tuple[jax.Array, jax.Array]:
        hidden = nn.tanh(nn.Dense(self.width)(observation))
        hidden = nn.tanh(nn.Dense(self.width)(hidden))
        logits = nn.Dense(_NUM_ACTIONS)(hidden)
        value = nn.tanh(nn.Dense(1)(hidden))[..., 0]
        return logits, value


def _encode_observation(
    board: Sequence[Mapping[str, Any]], player: str
) -> np.ndarray:
    observation = np.zeros(_OBSERVATION_SIZE, dtype=np.float32)
    for cell in board:
        index = cell["cell"] - 1
        if not 0 <= index < _NUM_ACTIONS:
            raise ValueError(f"Invalid board cell: {cell['cell']!r}")

        mark = cell["value"]
        if mark == player:
            observation[index] = 1
        elif mark != "empty":
            if mark not in _PLAYER_NAMES:
                raise ValueError(f"Invalid board mark: {mark!r}")
            observation[_NUM_ACTIONS + index] = 1
    return observation


def _legal_action_mask(actions: Sequence[Mapping[str, Any]]) -> np.ndarray:
    mask = np.zeros(_NUM_ACTIONS, dtype=np.bool_)
    for action in actions:
        index = action["cell"] - 1
        if not 0 <= index < _NUM_ACTIONS:
            raise ValueError(f"Invalid legal action cell: {action['cell']!r}")
        mask[index] = True
    if not mask.any():
        raise ValueError("An active game must have at least one legal action")
    return mask


def _action_probabilities(logits: np.ndarray, legal_mask: np.ndarray) -> np.ndarray:
    logits = np.asarray(logits, dtype=np.float64)
    legal_mask = np.asarray(legal_mask, dtype=np.bool_)
    if logits.shape != (_NUM_ACTIONS,) or legal_mask.shape != (_NUM_ACTIONS,):
        raise ValueError("Expected nine policy logits and a nine-cell legal mask")
    if not legal_mask.any():
        raise ValueError("Cannot sample an action without legal cells")
    if not np.isfinite(logits[legal_mask]).all():
        raise ValueError("Policy produced non-finite logits for legal cells")

    probabilities = np.zeros(_NUM_ACTIONS, dtype=np.float64)
    legal_logits = logits[legal_mask]
    weights = np.exp(legal_logits - np.max(legal_logits))
    probabilities[legal_mask] = weights / weights.sum()
    return probabilities


def _self_play_episode(
    engine: GameEngine,
    model: PolicyValueNetwork,
    params: Any,
    rng: np.random.Generator,
    game_id: str,
) -> tuple[list[tuple[np.ndarray, np.ndarray, int, str]], str]:
    engine.reset()
    engine.create_tic_tac_toe(game_id, _PLAYER_NAMES)

    decisions: list[tuple[np.ndarray, np.ndarray, int, str]] = []
    while engine.game_status(game_id) == "active":
        player = engine.current_player(game_id)
        board = engine.board(game_id)
        legal_mask = _legal_action_mask(engine.available_actions(game_id))
        observation = _encode_observation(board, player)
        logits, _ = model.apply(
            {"params": params},
            jnp.asarray(observation[None, :]),
        )
        probabilities = _action_probabilities(
            np.asarray(logits[0]),
            legal_mask,
        )
        action_index = int(rng.choice(_NUM_ACTIONS, p=probabilities))
        decisions.append((observation, legal_mask, action_index, player))
        engine.play(game_id, action_index + 1)

    result = engine.game_result(game_id)
    if result["outcome"] == "draw":
        winner = None
        outcome = "draw"
    elif result["outcome"] == "winner" and result["player"] in _PLAYER_NAMES:
        winner = result["player"]
        outcome = winner
    else:
        raise RuntimeError(f"Unexpected Prolog game result: {result!r}")

    experiences = [
        (
            observation,
            legal_mask,
            action_index,
            0.0 if winner is None else (1.0 if player == winner else -1.0),
        )
        for observation, legal_mask, action_index, player in decisions
    ]
    return experiences, outcome


def _make_train_step(
    model: PolicyValueNetwork,
    optimizer: optax.GradientTransformation,
    entropy_weight: float,
) -> Callable[..., tuple[Any, Any, Any]]:
    @jax.jit
    def train_step(
        params: Any,
        optimizer_state: Any,
        observations: jax.Array,
        legal_masks: jax.Array,
        actions: jax.Array,
        returns: jax.Array,
    ) -> tuple[Any, Any, Any]:
        def loss_fn(parameters: Any) -> tuple[jax.Array, jax.Array]:
            logits, values = model.apply({"params": parameters}, observations)
            masked_logits = jnp.where(
                legal_masks,
                logits,
                jnp.finfo(logits.dtype).min,
            )
            log_probabilities = jax.nn.log_softmax(masked_logits, axis=-1)
            probabilities = jax.nn.softmax(masked_logits, axis=-1)
            chosen_log_probabilities = jnp.take_along_axis(
                log_probabilities,
                actions[:, None],
                axis=-1,
            )[:, 0]
            advantages = returns - jax.lax.stop_gradient(values)
            policy_loss = -jnp.mean(chosen_log_probabilities * advantages)
            value_loss = jnp.mean(jnp.square(values - returns))
            entropy = -jnp.mean(
                jnp.sum(
                    jnp.where(legal_masks, probabilities * log_probabilities, 0),
                    axis=-1,
                )
            )
            loss = policy_loss + value_loss - entropy_weight * entropy
            metrics = jnp.stack((loss, policy_loss, value_loss, entropy))
            return loss, metrics

        (_, metrics), gradients = jax.value_and_grad(loss_fn, has_aux=True)(params)
        updates, optimizer_state = optimizer.update(
            gradients,
            optimizer_state,
            params,
        )
        params = optax.apply_updates(params, updates)
        return params, optimizer_state, metrics

    return train_step


def main(argv: Sequence[str] | None = None) -> None:
    parser = argparse.ArgumentParser(
        description="Train one neural policy by self-play on the Prolog tic-tac-toe game."
    )
    parser.add_argument("--steps", type=int, default=10)
    parser.add_argument("--games-per-step", type=int, default=16)
    parser.add_argument("--learning-rate", type=float, default=1e-3)
    parser.add_argument("--entropy-weight", type=float, default=0.01)
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument(
        "--path",
        type=Path,
        default=Path("checkpoints/prolog_self_play"),
    )
    args = parser.parse_args(argv)
    if args.steps < 1:
        parser.error("--steps must be positive")
    if args.games_per_step < 1:
        parser.error("--games-per-step must be positive")
    if args.learning_rate <= 0:
        parser.error("--learning-rate must be positive")
    if args.entropy_weight < 0:
        parser.error("--entropy-weight must be non-negative")
    if args.seed < 0:
        parser.error("--seed must be non-negative")

    output_path = args.path.expanduser().resolve()
    output_path.mkdir(parents=True, exist_ok=True)
    model = PolicyValueNetwork()
    params = model.init(
        jax.random.PRNGKey(args.seed),
        jnp.zeros((1, _OBSERVATION_SIZE), dtype=jnp.float32),
    )["params"]
    optimizer = optax.chain(
        optax.clip_by_global_norm(1.0),
        optax.adam(args.learning_rate),
    )
    optimizer_state = optimizer.init(params)
    train_step = _make_train_step(model, optimizer, args.entropy_weight)
    rng = np.random.default_rng(args.seed)

    config = {
        "steps": args.steps,
        "games_per_step": args.games_per_step,
        "learning_rate": args.learning_rate,
        "entropy_weight": args.entropy_weight,
        "seed": args.seed,
        "game": "Prolog tic-tac-toe",
        "players": "shared policy/value network self-play",
    }
    (output_path / "config.json").write_text(
        json.dumps(config, indent=2) + "\n",
        encoding="utf-8",
    )

    metrics_path = output_path / "metrics.jsonl"
    with GameEngine() as engine, metrics_path.open("w", encoding="utf-8") as metrics_file:
        for step in range(1, args.steps + 1):
            batch: list[tuple[np.ndarray, np.ndarray, int, float]] = []
            outcomes: list[str] = []
            for episode in range(args.games_per_step):
                experiences, outcome = _self_play_episode(
                    engine,
                    model,
                    params,
                    rng,
                    f"self_play_{episode}",
                )
                batch.extend(experiences)
                outcomes.append(outcome)

            observations = jnp.asarray(
                np.stack([experience[0] for experience in batch]),
                dtype=jnp.float32,
            )
            legal_masks = jnp.asarray(
                np.stack([experience[1] for experience in batch]),
                dtype=jnp.bool_,
            )
            actions = jnp.asarray(
                [experience[2] for experience in batch],
                dtype=jnp.int32,
            )
            returns = jnp.asarray(
                [experience[3] for experience in batch],
                dtype=jnp.float32,
            )
            params, optimizer_state, step_metrics = train_step(
                params,
                optimizer_state,
                observations,
                legal_masks,
                actions,
                returns,
            )
            loss, policy_loss, value_loss, entropy = map(
                float,
                np.asarray(step_metrics),
            )
            if not np.isfinite((loss, policy_loss, value_loss, entropy)).all():
                raise RuntimeError(f"Training produced non-finite metrics at step {step}")

            result_counts = {
                "player_0_wins": outcomes.count("player_0"),
                "player_1_wins": outcomes.count("player_1"),
                "draws": outcomes.count("draw"),
            }
            metrics = {
                "step": step,
                "loss": loss,
                "policy_loss": policy_loss,
                "value_loss": value_loss,
                "entropy": entropy,
                "games": len(outcomes),
                "positions": len(batch),
                **result_counts,
            }
            metrics_file.write(json.dumps(metrics) + "\n")
            metrics_file.flush()
            print(
                f"step {step}/{args.steps}: loss={loss:.3f} "
                f"p0_wins={result_counts['player_0_wins']} "
                f"p1_wins={result_counts['player_1_wins']} "
                f"draws={result_counts['draws']}"
            )

            temporary_checkpoint = output_path / "model.msgpack.tmp"
            temporary_checkpoint.write_bytes(serialization.to_bytes(params))
            temporary_checkpoint.replace(output_path / "model.msgpack")

    print(f"Training complete. Model and metrics saved to {output_path}")


if __name__ == "__main__":
    main()
