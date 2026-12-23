import random

from python import GameEngine


def main() -> None:
    game_id = "prolog_tic_tac_toe"
    instance_id = "python_match"
    moves: list[int] = []

    with GameEngine() as engine:
        metadata = engine.game_info(game_id)
        snapshot = engine.replay_game(game_id, instance_id, moves)
        while not snapshot["terminal"]:
            player = metadata["players"][snapshot["current_player"]]
            action = random.choice(snapshot["legal_actions"])
            print(f"{player} ejecuta la acción {action}")
            moves.append(action)
            snapshot = engine.replay_game(game_id, instance_id, moves)

        print(f"Resultado (retornos): {snapshot['returns']}")
        print(f"Observación final: {snapshot['observation']}")


if __name__ == "__main__":
    main()
