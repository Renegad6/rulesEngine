import argparse
import sys
from pathlib import Path
from typing import Optional, Sequence


def main(argv: Optional[Sequence[str]] = None) -> None:
    parser = argparse.ArgumentParser(
        description=(
            "Train AlphaZero with OpenSpiel algorithms on this project's "
            "Prolog tic-tac-toe game."
        )
    )
    parser.add_argument("--steps", type=int, default=10)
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

    args.path = args.path.expanduser().resolve()
    args.path.mkdir(parents=True, exist_ok=True)

    import pyspiel
    from open_spiel.python.algorithms.alpha_zero import alpha_zero
    from open_spiel.python.utils import spawn

    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    from python import openspiel_tic_tac_toe

    game_name = openspiel_tic_tac_toe.GAME_NAME
    game = pyspiel.load_game(game_name)
    config = alpha_zero.Config(
        game=game_name,
        path=str(args.path),
        learning_rate=1e-3,
        weight_decay=1e-4,
        decouple_weight_decay=False,
        train_batch_size=32,
        replay_buffer_size=256,
        replay_buffer_reuse=4,
        max_steps=args.steps,
        checkpoint_freq=5,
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
        observation_shape=game.observation_tensor_shape(),
        output_size=game.num_distinct_actions(),
        verbose=False,
        quiet=True,
        nn_api_version="linen",
    )
    if args.resume_checkpoint is not None:
        initialize_model = alpha_zero._init_model_from_config

        def initialize_from_checkpoint(config):
            model = initialize_model(config)
            model.load_checkpoint(args.resume_checkpoint)
            return model

        alpha_zero._init_model_from_config = initialize_from_checkpoint

    with spawn.main_handler():
        alpha_zero.alpha_zero(config)


if __name__ == "__main__":
    main()
