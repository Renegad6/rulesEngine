"""Select and run a compatible trainer for a Prolog-backed OpenSpiel game."""

import argparse
import json
import logging
import sys
from pathlib import Path
from typing import Optional, Sequence


LOGGER = logging.getLogger(__name__)


def main(argv: Optional[Sequence[str]] = None) -> None:
    parser = argparse.ArgumentParser(
        description="Automatically select a trainer for a Prolog/OpenSpiel game."
    )
    parser.add_argument("--game-id", help="Registered Prolog game ID.")
    parser.add_argument(
        "--list-games",
        action="store_true",
        help="List registered games and the trainer selected for each.",
    )
    parser.add_argument("--episodes", type=int, default=1000)
    parser.add_argument("--steps", type=int, default=10)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument(
        "--path",
        type=Path,
        default=Path("checkpoints/prolog_openspiel"),
        help="Root directory for game-specific model outputs.",
    )
    args = parser.parse_args(argv)
    if args.episodes < 1:
        parser.error("--episodes must be positive")
    if args.steps < 1:
        parser.error("--steps must be positive")

    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    from python import GameEngine
    from python.trainer_selection import ALPHA_ZERO, select_trainer

    with GameEngine() as engine:
        game_ids = engine.available_games()
        if args.list_games:
            games = []
            for game_id in game_ids:
                metadata = engine.game_info(game_id)
                games.append(
                    {
                        **metadata,
                        "selected_trainer": select_trainer(metadata),
                    }
                )
            print(json.dumps(games, indent=2))
            return
        if args.game_id is None:
            if len(game_ids) != 1:
                parser.error(
                    "--game-id is required when the engine has zero or multiple "
                    f"registered games (available: {', '.join(game_ids) or 'none'})"
                )
            args.game_id = game_ids[0]
        elif args.game_id not in game_ids:
            parser.error(
                f"Unknown --game-id {args.game_id!r}; available: "
                f"{', '.join(game_ids) or 'none'}"
            )
        metadata = engine.game_info(args.game_id)
        try:
            trainer = select_trainer(metadata)
        except ValueError as exc:
            parser.error(str(exc))

    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
    )
    trainer_label = (
        "AlphaZero"
        if trainer == ALPHA_ZERO
        else "política directa REINFORCE"
    )
    LOGGER.info(
        "Entrenador seleccionado: %s (juego=%s, información=%s, azar=%s)",
        trainer_label,
        metadata["game_id"],
        metadata["information"],
        metadata["chance_mode"],
    )

    if trainer == ALPHA_ZERO:
        from examples.train_openspiel_alpha_zero import main as train_alpha_zero

        train_alpha_zero(
            [
                "--game-id",
                metadata["game_id"],
                "--steps",
                str(args.steps),
                "--path",
                str(args.path),
            ]
        )
        return

    from python.policy_training import train_direct_policy

    train_direct_policy(
        metadata,
        episodes=args.episodes,
        output_root=args.path,
        seed=args.seed,
    )


if __name__ == "__main__":
    main()
