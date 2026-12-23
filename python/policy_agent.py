"""Inference agent for a saved direct-policy training run."""

import json
from pathlib import Path
from typing import Any, Mapping

from flax import serialization
import jax
import jax.numpy as jnp
import numpy as np

from python.policy_training import PolicyNetwork, masked_action_probabilities


class DirectPolicyAgent:
    def __init__(
        self,
        network: PolicyNetwork,
        parameters: Any,
        seed: int,
    ) -> None:
        self._network = network
        self._parameters = parameters
        self._rng = np.random.default_rng(seed)

    @classmethod
    def load(
        cls,
        game: Any,
        weights_path: Path,
        metadata: Mapping[str, Any],
        seed: int | None = None,
    ) -> "DirectPolicyAgent":
        weights_path = weights_path.expanduser().resolve()
        config_path = weights_path / "training_config.json"
        if not config_path.is_file():
            raise FileNotFoundError(f"Training config not found: {config_path}")
        weights_file = weights_path / "policy.msgpack"
        if not weights_file.is_file():
            raise FileNotFoundError(f"Policy weights not found: {weights_file}")

        config = json.loads(config_path.read_text(encoding="utf-8"))
        if config.get("algorithm") != "reinforce":
            raise ValueError(
                f"Unsupported direct-policy algorithm: {config.get('algorithm')!r}"
            )
        trained_metadata = config.get("game_metadata")
        if not isinstance(trained_metadata, dict):
            raise ValueError("Training config has no game metadata")
        if trained_metadata.get("game_id") != metadata.get("game_id"):
            raise ValueError(
                f"Policy is for {trained_metadata.get('game_id')!r}, "
                f"not {metadata.get('game_id')!r}"
            )
        if trained_metadata.get("observation_shape") != metadata.get(
            "observation_shape"
        ):
            raise ValueError("Policy observation shape does not match the game")
        if trained_metadata.get("num_distinct_actions") != metadata.get(
            "num_distinct_actions"
        ):
            raise ValueError("Policy action count does not match the game")

        observation_size = int(np.prod(metadata["observation_shape"]))
        if int(np.prod(game.observation_tensor_shape())) != observation_size:
            raise ValueError("OpenSpiel observation shape does not match the policy")
        num_actions = metadata["num_distinct_actions"]
        if game.num_distinct_actions() != num_actions:
            raise ValueError("OpenSpiel action count does not match the policy")

        network = PolicyNetwork(
            num_actions=num_actions,
            hidden_size=config["hidden_size"],
        )
        parameters_template = network.init(
            jax.random.PRNGKey(config["seed"]),
            jnp.zeros((1, observation_size), dtype=jnp.float32),
        )["params"]
        parameters = serialization.from_bytes(
            parameters_template,
            weights_file.read_bytes(),
        )
        return cls(
            network,
            parameters,
            config["seed"] if seed is None else seed,
        )

    def choose_action(self, state: Any, player: int) -> int:
        if state.is_terminal():
            raise ValueError("Cannot choose an action in a terminal state")
        if state.current_player() != player:
            raise ValueError("The requested player does not own the current turn")

        observation = np.asarray(
            state.observation_tensor(player),
            dtype=np.float32,
        )
        legal_actions = state.legal_actions()
        logits = np.asarray(
            self._network.apply(
                {"params": self._parameters},
                jnp.asarray(observation),
            )
        )
        probabilities = masked_action_probabilities(logits, legal_actions)
        return int(self._rng.choice(legal_actions, p=probabilities))
