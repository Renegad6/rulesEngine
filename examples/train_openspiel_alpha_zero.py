import argparse
import json
import sys
from pathlib import Path
from typing import Optional, Sequence

import optax


def _install_optax_compat() -> None:
    if not hasattr(optax.tree_utils, "tree_norm"):
        def tree_norm(tree, ord=2, squared=False):
            if ord != 2:
                raise ValueError("Only ord=2 is supported")
            return optax.tree_utils.tree_l2_norm(tree, squared=squared)

        optax.tree_utils.tree_norm = tree_norm


def main(argv: Optional[Sequence[str]] = None) -> None:
    parser = argparse.ArgumentParser(
        description=(
            "Train AlphaZero with OpenSpiel on a game provided by the Prolog engine."
        )
    )
    parser.add_argument("--steps", type=int, default=10)
    parser.add_argument(
        "--game-id",
        help="Registered Prolog game ID. If only one game is registered, uses it.",
    )
    parser.add_argument(
        "--list-games",
        action="store_true",
        help="Query Prolog and list registered games without starting training.",
    )
    parser.add_argument(
        "--resume-checkpoint",
        type=int,
        help="Load an existing checkpoint from --path before training.",
    )
    parser.add_argument(
        "--path",
        type=Path,
        default=Path("checkpoints/prolog_openspiel_alpha_zero"),
    )
    args = parser.parse_args(argv)
    if args.steps < 1:
        parser.error("--steps must be positive")
    if args.resume_checkpoint is not None and args.resume_checkpoint < 0:
        parser.error("--resume-checkpoint must be non-negative")
    _install_optax_compat()

    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    from python import GameEngine
    from python.openspiel_game import register_game

    with GameEngine() as engine:
        game_ids = engine.available_games()
        if args.list_games:
            print(
                json.dumps(
                    [engine.game_info(game_id) for game_id in game_ids],
                    indent=2,
                )
            )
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
        if metadata["information"] != "perfect":
            parser.error(
                "The AlphaZero trainer requires perfect information; "
                f"game {args.game_id!r} declares "
                f"information={metadata['information']!r}"
            )
        if metadata["chance_mode"] != "deterministic":
            parser.error(
                "The AlphaZero trainer requires deterministic games; "
                f"game {args.game_id!r} declares "
                f"chance_mode={metadata['chance_mode']!r}"
            )

    game_name = register_game(metadata)
    game_path = (args.path.expanduser().resolve() / metadata["game_id"])
    game_path.mkdir(parents=True, exist_ok=True)

    import pyspiel
    from open_spiel.python.algorithms.alpha_zero import alpha_zero
    from open_spiel.python.utils import spawn

    pyspiel.load_game(game_name)
    (game_path / "game_metadata.json").write_text(
        json.dumps(metadata, indent=2) + "\n",
        encoding="utf-8",
    )
    config = alpha_zero.Config(
        game=game_name,
        path=str(game_path),
        learning_rate=1e-3,
        weight_decay=1e-4,
        decouple_weight_decay=False,
        train_batch_size=32,
        replay_buffer_size=256,
        replay_buffer_reuse=4,
        max_steps=args.steps,
        checkpoint_freq=1,
        actors=1,
        evaluators=1,
        evaluation_window=10,
        eval_levels=2,
        uct_c=1.41,
        max_simulations=8,
        policy_alpha=1.0,
        policy_epsilon=0.25,
        temperature=1.0,
        temperature_drop=2,
        nn_model="mlp",
        nn_width=64,
        nn_depth=2,
        observation_shape=metadata["observation_shape"],
        output_size=metadata["num_distinct_actions"],
        verbose=False,
        quiet=True,
        nn_api_version="linen",
    )
    if args.resume_checkpoint is not None:
        initialize_model = alpha_zero._init_model_from_config
        resume_checkpoint = args.resume_checkpoint

        def initialize_from_checkpoint(model_config):
            model = initialize_model(model_config)
            model.load_checkpoint(resume_checkpoint)
            return model

        alpha_zero._init_model_from_config = initialize_from_checkpoint

    try:
        with spawn.main_handler():
            alpha_zero.alpha_zero(config)
    finally:
        if args.resume_checkpoint is not None:
            alpha_zero._init_model_from_config = initialize_model


if __name__ == "__main__":
    main()
