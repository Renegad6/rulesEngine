import argparse
import sys
from pathlib import Path
from typing import Optional, Sequence


def _render(metadata: dict, snapshot: dict) -> None:
    if metadata["game_id"] == "prolog_tic_tac_toe":
        observation = snapshot["observation"]
        symbols = []
        for cell in range(9):
            if observation[9 + cell]:
                symbols.append("X")
            elif observation[18 + cell]:
                symbols.append("O")
            else:
                symbols.append(str(cell + 1))
        for row in range(3):
            print(" | ".join(symbols[row * 3 : row * 3 + 3]))
            if row < 2:
                print("--+---+--")
        return
    print(f"Observación: {snapshot['observation']}")
    print(f"Acciones legales: {snapshot['legal_actions']}")


def main(argv: Optional[Sequence[str]] = None) -> None:
    parser = argparse.ArgumentParser(
        description="Play a Prolog-defined game against Python agents."
    )
    parser.add_argument("--game-id")
    parser.add_argument(
        "--player-0",
        choices=("human", "minimax", "alphazero"),
        default="human",
    )
    parser.add_argument(
        "--player-1",
        choices=("human", "minimax", "alphazero"),
        default="minimax",
    )
    parser.add_argument(
        "--weights",
        type=Path,
        help="Directory containing config.json and AlphaZero checkpoints.",
    )
    parser.add_argument("--checkpoint", default="-1")
    args = parser.parse_args(argv)

    if "alphazero" in (args.player_0, args.player_1) and args.weights is None:
        parser.error("--weights is required when a player uses alphazero")

    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    from python import GameEngine
    from python.agents import (
        AlphaZeroAgent,
        GameTurn,
        HumanAgent,
        MinimaxAgent,
    )

    weights_path = args.weights.expanduser().resolve() if args.weights else None
    with GameEngine() as engine:
        game_ids = engine.available_games()
        if args.game_id is None:
            if len(game_ids) != 1:
                parser.error(
                    "--game-id is required when the engine has zero or multiple "
                    f"registered games (available: {', '.join(game_ids) or 'none'})"
                )
            game_id = game_ids[0]
        else:
            game_id = args.game_id
        if game_id not in game_ids:
            parser.error(
                f"Unknown --game-id {game_id!r}; available: "
                f"{', '.join(game_ids) or 'none'}"
            )

        metadata = engine.game_info(game_id)
        if metadata["num_players"] != 2:
            parser.error("This CLI currently supports exactly two-player games")
        if metadata["chance_mode"] != "deterministic":
            parser.error("This CLI currently requires deterministic games")
        if "minimax" in (args.player_0, args.player_1) and any(
            metadata[property_name] != expected
            for property_name, expected in (
                ("dynamics", "sequential"),
                ("information", "perfect"),
                ("utility", "zero_sum"),
                ("reward_model", "terminal"),
            )
        ):
            parser.error(
                "Minimax requires sequential, perfect-information, zero-sum "
                "games with terminal rewards"
            )
        instance_id = "python_match"
        moves: list[int] = []
        snapshot = engine.replay_game(game_id, instance_id, moves)

        spiel_game = None
        spiel_game_name = None
        spiel_state = None
        agents = []
        for player_type in (args.player_0, args.player_1):
            if player_type == "human":
                agents.append(HumanAgent())
            elif player_type == "minimax":
                agents.append(MinimaxAgent())
            else:
                if spiel_game is None:
                    import pyspiel

                    from python.openspiel_game import register_game

                    spiel_game_name = register_game(metadata)
                    spiel_game = pyspiel.load_game(spiel_game_name)
                    spiel_state = spiel_game.new_initial_state()
                assert weights_path is not None
                assert spiel_game_name is not None
                agents.append(
                    AlphaZeroAgent.load(
                        spiel_game,
                        weights_path,
                        args.checkpoint,
                        spiel_game_name,
                    )
                )

        while not snapshot["terminal"]:
            player = snapshot["current_player"]
            print(f"\nTurno de {metadata['players'][player]}")
            _render(metadata, snapshot)
            turn = GameTurn(
                engine=engine,
                game_id=game_id,
                instance_id=instance_id,
                moves=moves,
                snapshot=snapshot,
                spiel_state=spiel_state,
            )
            if isinstance(agents[player], MinimaxAgent):
                print("Minimax está calculando...")
            action = agents[player].choose_action(turn)
            if action not in snapshot["legal_actions"]:
                raise RuntimeError(
                    f"Agent selected illegal action {action} for player {player}"
                )
            if spiel_state is not None:
                spiel_state.apply_action(action)
            moves.append(action)
            snapshot = engine.replay_game(game_id, instance_id, moves)

            if isinstance(agents[player], MinimaxAgent):
                print(
                    f"Minimax examinó {agents[player].visited_states} estados y "
                    f"reutilizó {agents[player].cache_hits} posiciones."
                )

        print("\nPartida terminada.")
        _render(metadata, snapshot)
        print(f"Resultado (retornos por jugador): {snapshot['returns']}")


if __name__ == "__main__":
    main()
