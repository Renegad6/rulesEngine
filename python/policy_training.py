"""Direct self-play policy-gradient training for Prolog-backed OpenSpiel games."""

import json
import logging
from pathlib import Path
from typing import Any, Mapping, Sequence

from flax import linen as nn
from flax import serialization
import jax
import jax.numpy as jnp
import numpy as np
import optax

from python.openspiel_game import register_game


LOGGER = logging.getLogger(__name__)


class PolicyNetwork(nn.Module):
    num_actions: int
    hidden_size: int

    @nn.compact
    def __call__(self, observations: jax.Array) -> jax.Array:
        values = nn.relu(nn.Dense(self.hidden_size)(observations))
        return nn.Dense(self.num_actions)(values)


def masked_action_probabilities(
    logits: Sequence[float] | np.ndarray,
    legal_actions: Sequence[int],
) -> np.ndarray:
    """Return a normalized policy over legal actions only."""
    values = np.asarray(logits, dtype=np.float64)
    legal = np.asarray(legal_actions, dtype=np.int64)
    if values.ndim != 1 or legal.ndim != 1 or legal.size == 0:
        raise ValueError("Logits must be 1D and at least one action must be legal")
    if np.any(legal < 0) or np.any(legal >= values.size):
        raise ValueError("A legal action is outside the policy output range")
    legal_logits = values[legal]
    if not np.all(np.isfinite(legal_logits)):
        raise ValueError("Legal-action logits must be finite")
    probabilities = np.exp(legal_logits - np.max(legal_logits))
    probabilities /= probabilities.sum()
    return probabilities


def _play_episode(
    game: Any,
    network: PolicyNetwork,
    parameters: Any,
    rng: np.random.Generator,
    num_actions: int,
    observation_size: int,
) -> tuple[list[tuple[np.ndarray, np.ndarray, int, int]], np.ndarray]:
    import pyspiel

    state = game.new_initial_state()
    decisions: list[tuple[np.ndarray, np.ndarray, int, int]] = []
    for _ in range(game.max_game_length()):
        if state.is_terminal():
            break
        player = state.current_player()
        if player == pyspiel.PlayerId.CHANCE:
            outcomes = state.chance_outcomes()
            actions = np.asarray([action for action, _ in outcomes], dtype=np.int64)
            probabilities = np.asarray(
                [probability for _, probability in outcomes], dtype=np.float64
            )
            state.apply_action(int(rng.choice(actions, p=probabilities)))
            continue
        if not 0 <= player < 2:
            raise RuntimeError(f"Unexpected current player: {player}")

        observation = np.asarray(
            state.observation_tensor(player), dtype=np.float32
        )
        if observation.shape != (observation_size,):
            raise ValueError(
                f"Expected observation shape {(observation_size,)}, "
                f"received {observation.shape}"
            )
        legal_actions = state.legal_actions()
        logits = np.asarray(
            network.apply(
                {"params": parameters},
                jnp.asarray(observation),
            )
        )
        probabilities = masked_action_probabilities(logits, legal_actions)
        action = int(rng.choice(legal_actions, p=probabilities))
        legal_mask = np.zeros(num_actions, dtype=np.bool_)
        legal_mask[legal_actions] = True
        decisions.append((observation, legal_mask, action, player))
        state.apply_action(action)
    if not state.is_terminal():
        raise RuntimeError(
            f"Game did not terminate within {game.max_game_length()} actions"
        )

    returns = np.asarray(state.returns(), dtype=np.float32)
    if returns.shape != (2,) or not np.all(np.isfinite(returns)):
        raise ValueError(f"Expected two finite terminal returns, got {returns!r}")
    return decisions, returns


def train_direct_policy(
    metadata: Mapping[str, Any],
    episodes: int,
    output_root: Path,
    seed: int = 1,
    learning_rate: float = 1e-3,
    hidden_size: int = 64,
) -> Path:
    """Train one shared REINFORCE policy through self-play and save its weights."""
    if episodes < 1:
        raise ValueError("episodes must be positive")
    if hidden_size < 1:
        raise ValueError("hidden_size must be positive")
    if learning_rate <= 0:
        raise ValueError("learning_rate must be positive")

    import pyspiel

    from python.trainer_selection import validate_game_metadata

    validate_game_metadata(metadata)
    game_name = register_game(metadata)
    game = pyspiel.load_game(game_name)
    observation_size = int(np.prod(metadata["observation_shape"]))
    num_actions = metadata["num_distinct_actions"]
    network = PolicyNetwork(num_actions=num_actions, hidden_size=hidden_size)
    parameters = network.init(
        jax.random.PRNGKey(seed),
        jnp.zeros((1, observation_size), dtype=jnp.float32),
    )["params"]
    optimizer = optax.adam(learning_rate)
    optimizer_state = optimizer.init(parameters)

    @jax.jit
    def update(
        current_parameters: Any,
        current_optimizer_state: Any,
        observations: jax.Array,
        legal_masks: jax.Array,
        actions: jax.Array,
        outcomes: jax.Array,
    ) -> tuple[Any, Any, jax.Array]:
        def loss_function(policy_parameters: Any) -> jax.Array:
            logits = network.apply({"params": policy_parameters}, observations)
            masked_logits = jnp.where(
                legal_masks,
                logits,
                jnp.finfo(logits.dtype).min,
            )
            log_probabilities = jax.nn.log_softmax(masked_logits, axis=-1)
            selected = jnp.take_along_axis(
                log_probabilities, actions[:, None], axis=-1
            )[:, 0]
            return -jnp.mean(outcomes * selected)

        loss, gradients = jax.value_and_grad(loss_function)(current_parameters)
        updates, next_optimizer_state = optimizer.update(
            gradients, current_optimizer_state, current_parameters
        )
        next_parameters = optax.apply_updates(current_parameters, updates)
        return next_parameters, next_optimizer_state, loss

    rng = np.random.default_rng(seed)
    wins = [0, 0]
    draws = 0
    last_loss = 0.0
    for episode in range(1, episodes + 1):
        decisions, returns = _play_episode(
            game,
            network,
            parameters,
            rng,
            num_actions,
            observation_size,
        )
        if not decisions:
            raise RuntimeError("The game ended without any player decisions")
        observations = jnp.asarray(np.stack([item[0] for item in decisions]))
        legal_masks = jnp.asarray(np.stack([item[1] for item in decisions]))
        actions = jnp.asarray([item[2] for item in decisions], dtype=jnp.int32)
        outcomes = jnp.asarray(
            [returns[item[3]] for item in decisions],
            dtype=jnp.float32,
        )
        parameters, optimizer_state, loss = update(
            parameters,
            optimizer_state,
            observations,
            legal_masks,
            actions,
            outcomes,
        )
        last_loss = float(loss)
        if returns[0] > 0:
            wins[0] += 1
        elif returns[1] > 0:
            wins[1] += 1
        else:
            draws += 1
        if episode == 1 or episode % 100 == 0 or episode == episodes:
            LOGGER.info(
                "self-play episode=%d/%d player_0_wins=%d player_1_wins=%d draws=%d "
                "policy_loss=%.4f",
                episode,
                episodes,
                wins[0],
                wins[1],
                draws,
                last_loss,
            )

    game_dir = output_root.expanduser().resolve() / metadata["game_id"]
    game_dir.mkdir(parents=True, exist_ok=True)
    weights_path = game_dir / "policy.msgpack"
    weights_path.write_bytes(serialization.to_bytes(parameters))
    config = {
        "algorithm": "reinforce",
        "episodes": episodes,
        "game_metadata": dict(metadata),
        "hidden_size": hidden_size,
        "learning_rate": learning_rate,
        "seed": seed,
    }
    (game_dir / "training_config.json").write_text(
        json.dumps(config, indent=2) + "\n",
        encoding="utf-8",
    )
    LOGGER.info("Saved direct policy weights to %s", weights_path)
    return weights_path
