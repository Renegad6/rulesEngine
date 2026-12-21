"""Automatic trainer selection for games exposed by the Prolog registry."""

from typing import Any, Mapping


ALPHA_ZERO = "alpha_zero"
DIRECT_POLICY = "direct_policy"


def validate_game_metadata(metadata: Mapping[str, Any]) -> None:
    """Validate the game characteristics supported by the available trainers."""
    game_id = metadata.get("game_id", "<unknown>")
    if metadata.get("dynamics") != "sequential":
        raise ValueError(f"Game {game_id} must have sequential dynamics")
    if metadata.get("num_players") != 2:
        raise ValueError(f"Game {game_id} must have exactly two players")
    if metadata.get("min_num_players") != 2 or metadata.get("max_num_players") != 2:
        raise ValueError(f"Game {game_id} must have exactly two players")
    if metadata.get("utility") != "zero_sum":
        raise ValueError(f"Game {game_id} must be zero-sum")
    if metadata.get("reward_model") != "terminal":
        raise ValueError(f"Game {game_id} must use terminal rewards")
    if metadata.get("information") not in ("perfect", "imperfect"):
        raise ValueError(f"Game {game_id} has an unsupported information model")
    if metadata.get("chance_mode") not in ("deterministic", "stochastic"):
        raise ValueError(f"Game {game_id} has an unsupported chance mode")


def select_trainer(metadata: Mapping[str, Any]) -> str:
    """Choose a trainer supported by the game's metadata."""
    validate_game_metadata(metadata)
    if (
        metadata["information"] == "perfect"
        and metadata["chance_mode"] == "deterministic"
    ):
        return ALPHA_ZERO
    return DIRECT_POLICY
