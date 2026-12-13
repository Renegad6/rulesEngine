import random

from python import GameEngine


def main() -> None:
    game_id = "python_match"
    players = ["python_agent_x", "python_agent_o"]

    with GameEngine() as engine:
        engine.create_tic_tac_toe(game_id, players)
        while engine.game_status(game_id) == "active":
            player = engine.current_player(game_id)
            actions = engine.available_actions(game_id)
            action = random.choice(actions)
            print(f"{player} juega en la casilla {action['cell']}")
            engine.play(game_id, action["cell"])

        print(f"Resultado: {engine.game_result(game_id)}")
        print(f"Tablero final: {engine.board(game_id)}")


if __name__ == "__main__":
    main()
