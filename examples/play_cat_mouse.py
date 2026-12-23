"""Play the Prolog cat-and-mouse game against a trained direct policy."""

import argparse
import sys
from pathlib import Path
from typing import Any, Callable, Optional, Sequence


_NODE_NAMES = (
    "attic",
    "garden",
    "park",
    "market",
    "square",
    "clock",
    "bakery",
    "bridge",
    "canal",
    "mill",
    "harbor",
    "tunnel",
)
_HINT_NAMES = ("none", "north", "central", "west", "east")
_CAT_FEATURE_START = 2
_MOUSE_FEATURE_START = 14
_HINT_FEATURE_START = 26
_TRAIL_FEATURE_START = 31
_POSSIBLE_POSITION_FEATURE_START = 43
_ROUND_FEATURE_START = 55
_EXIT_FEATURE_START = 63
_ADJACENCY_FEATURE_START = 75


def _one_hot_node(observation: Sequence[float], start: int) -> str:
    for index, value in enumerate(observation[start : start + 12]):
        if value > 0.5:
            return _NODE_NAMES[index]
    return "unknown"


def _nodes_from_features(observation: Sequence[float], start: int) -> list[str]:
    return [
        _NODE_NAMES[index]
        for index, value in enumerate(observation[start : start + 12])
        if value > 0.5
    ]


def _render_board(observation: Sequence[float], player: int) -> None:
    cat_position = _one_hot_node(observation, _CAT_FEATURE_START)
    mouse_position = (
        _one_hot_node(observation, _MOUSE_FEATURE_START) if player == 1 else None
    )
    trails = set(_nodes_from_features(observation, _TRAIL_FEATURE_START))
    possible_mouse_nodes = set(
        _nodes_from_features(observation, _POSSIBLE_POSITION_FEATURE_START)
    )
    exits = set(_nodes_from_features(observation, _EXIT_FEATURE_START))

    print("Mapa (conexiones): C=gato, M=ratón, ?=posible ratón, *=rastro, E=salida")
    for node_index, node_name in enumerate(_NODE_NAMES):
        if node_name == cat_position:
            marker = "C"
        elif node_name == mouse_position:
            marker = "M"
        elif node_name in trails:
            marker = "*"
        elif node_name in possible_mouse_nodes:
            marker = "?"
        elif node_name in exits:
            marker = "E"
        else:
            marker = " "

        neighbors = [
            _NODE_NAMES[neighbor_index]
            for neighbor_index in range(len(_NODE_NAMES))
            if neighbor_index != node_index
            and observation[
                _ADJACENCY_FEATURE_START
                + node_index * len(_NODE_NAMES)
                + neighbor_index
            ]
            > 0.5
        ]
        exit_label = " (salida)" if node_name in exits else ""
        print(
            f"[{marker}] {node_name}{exit_label} -> "
            f"{', '.join(neighbors) if neighbors else 'sin conexiones'}"
        )


def _render_turn(state: Any, player: int) -> None:
    observation = state.observation_tensor(player)
    cat_position = _one_hot_node(observation, _CAT_FEATURE_START)
    print(f"Gato: {cat_position}")
    if player == 1:
        print(
            "Tu posición (ratón): "
            f"{_one_hot_node(observation, _MOUSE_FEATURE_START)}"
        )
    else:
        print("Ratón: posición oculta")

    hint = next(
        (
            name
            for name, value in zip(
                _HINT_NAMES,
                observation[_HINT_FEATURE_START : _HINT_FEATURE_START + 5],
            )
            if value > 0.5
        ),
        "none",
    )
    if hint != "none":
        print(f"Pista de sector: {hint}")
    trails = _nodes_from_features(observation, _TRAIL_FEATURE_START)
    possible_mouse_nodes = _nodes_from_features(
        observation, _POSSIBLE_POSITION_FEATURE_START
    )
    print(f"Rastros descubiertos: {', '.join(trails) if trails else 'ninguno'}")
    print(
        "Posiciones posibles del ratón: "
        f"{', '.join(possible_mouse_nodes) if possible_mouse_nodes else 'ninguna'}"
    )
    _render_board(observation, player)
    round_number = next(
        (
            index + 1
            for index, value in enumerate(
                observation[_ROUND_FEATURE_START : _ROUND_FEATURE_START + 8]
            )
            if value > 0.5
        ),
        0,
    )
    print(f"Ronda: {round_number}")


def _choose_human_action(
    legal_actions: Sequence[int],
    input_fn: Optional[Callable[[str], str]] = None,
) -> int:
    while True:
        read = input if input_fn is None else input_fn
        choice = read("Destino (número o nombre): ").strip().casefold()
        if choice.isdecimal():
            menu_index = int(choice) - 1
            if 0 <= menu_index < len(legal_actions):
                return legal_actions[menu_index]
        else:
            for action in legal_actions:
                if choice == _NODE_NAMES[action]:
                    return action
        print("Destino no válido; elige una de las acciones legales.")


def main(argv: Optional[Sequence[str]] = None) -> None:
    parser = argparse.ArgumentParser(
        description="Play cat and mouse against the trained neural policy."
    )
    parser.add_argument(
        "--human-player",
        choices=("cat", "mouse"),
        default="cat",
        help="Role controlled by the human; the network controls the other role.",
    )
    parser.add_argument(
        "--weights",
        type=Path,
        default=Path("checkpoints/prolog_openspiel/cat_mouse"),
        help="Directory containing policy.msgpack and training_config.json.",
    )
    parser.add_argument("--seed", type=int, default=1)
    args = parser.parse_args(argv)

    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    import pyspiel

    from python import GameEngine
    from python.openspiel_game import register_game
    from python.policy_agent import DirectPolicyAgent

    with GameEngine() as engine:
        metadata = engine.game_info("cat_mouse")
    game = pyspiel.load_game(register_game(metadata))
    human_player = metadata["players"].index(args.human_player)
    policy = DirectPolicyAgent.load(
        game,
        args.weights,
        metadata,
        seed=args.seed,
    )

    import numpy as np

    rng = np.random.default_rng(args.seed)
    state = game.new_initial_state()
    chance_actions, chance_probabilities = zip(*state.chance_outcomes())
    state.apply_action(
        int(rng.choice(chance_actions, p=chance_probabilities))
    )

    print(
        f"Partida: humano={args.human_player}, "
        f"red={metadata['players'][1 - human_player]}."
    )
    while not state.is_terminal():
        player = state.current_player()
        legal_actions = state.legal_actions()
        if player == human_player:
            print(f"\nTu turno ({args.human_player})")
            _render_turn(state, player)
            for menu_index, action in enumerate(legal_actions, start=1):
                print(f"{menu_index}) {_NODE_NAMES[action]}")
            action = _choose_human_action(legal_actions)
        else:
            action = policy.choose_action(state, player)
            print("\nLa red ha realizado su movimiento.")
        state.apply_action(action)

    returns = state.returns()
    if returns[0] == returns[1]:
        print(f"\nPartida terminada en empate. Retornos: {returns}")
    else:
        winner = metadata["players"][returns.index(max(returns))]
        print(f"\nPartida terminada. Gana: {winner}. Retornos: {returns}")


if __name__ == "__main__":
    main()
