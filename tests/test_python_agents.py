import importlib.util
import shutil
import unittest
from typing import Any, Sequence
from unittest.mock import patch

from python.agents import GameTurn


class MinimaxTranspositionTests(unittest.TestCase):
    class GraphEngine:
        def __init__(
            self,
            snapshots: dict[tuple[int, ...], dict[str, Any]],
        ) -> None:
            self.snapshots = snapshots
            self.calls = 0

        def replay_game(
            self,
            game_id: str,
            instance_id: str,
            moves: Sequence[int],
        ) -> dict[str, Any]:
            del game_id, instance_id
            self.calls += 1
            return self.snapshots[tuple(moves)]

    def test_reuses_a_position_reached_by_different_move_histories(self) -> None:
        from python.agents import MinimaxAgent

        engine = self.GraphEngine(
            {
                (0,): {
                    "observation": [1.0],
                    "current_player": 1,
                    "legal_actions": [2],
                    "terminal": False,
                    "returns": [0.0, 0.0],
                },
                (1,): {
                    "observation": [1.0],
                    "current_player": 1,
                    "legal_actions": [2],
                    "terminal": False,
                    "returns": [0.0, 0.0],
                },
                (0, 2): {
                    "observation": [2.0],
                    "current_player": -4,
                    "legal_actions": [],
                    "terminal": True,
                    "returns": [0.0, 0.0],
                },
                (1, 2): {
                    "observation": [2.0],
                    "current_player": -4,
                    "legal_actions": [],
                    "terminal": True,
                    "returns": [0.0, 0.0],
                },
            }
        )
        root = {
            "observation": [0.0],
            "current_player": 0,
            "legal_actions": [0, 1],
            "terminal": False,
            "returns": [0.0, 0.0],
        }
        agent = MinimaxAgent()
        action = agent.choose_action(
            GameTurn(
                engine=engine,
                game_id="prolog_tic_tac_toe",
                instance_id="transposition_test",
                moves=[],
                snapshot=root,
            )
        )

        self.assertEqual(action, 0)
        self.assertEqual(agent.cache_hits, 1)
        self.assertEqual(engine.calls, 3)
        entry = agent._transpositions[(1.0,), 1]
        self.assertEqual(entry.lower, entry.upper)

    def test_alpha_beta_bound_is_researched_when_the_window_is_wider(self) -> None:
        from python.agents import MinimaxAgent

        snapshot = {
            "observation": [1.0],
            "current_player": 1,
            "legal_actions": [0],
            "terminal": False,
            "returns": [0.0, 0.0],
        }
        engine = self.GraphEngine(
            {
                (0,): {
                    "observation": [2.0],
                    "current_player": -4,
                    "legal_actions": [],
                    "terminal": True,
                    "returns": [-1.0, 1.0],
                }
            }
        )
        agent = MinimaxAgent()
        turn = GameTurn(
            engine=engine,
            game_id="prolog_tic_tac_toe",
            instance_id="bound_test",
            moves=[],
            snapshot=snapshot,
        )

        value, action = agent._search(turn, [], snapshot, 0, 0.0, 1.0)
        key = agent._transposition_key(turn.game_id, snapshot)
        self.assertEqual((value, action), (-1.0, 0))
        self.assertIsNotNone(key)
        if key is None:
            self.fail("Expected a transposition key")
        self.assertEqual(agent._transpositions[key].upper, -1.0)

        value, action = agent._search(turn, [], snapshot, 0, -2.0, 2.0)

        self.assertEqual((value, action), (-1.0, 0))
        self.assertEqual(agent._transpositions[key].lower, -1.0)
        self.assertEqual(agent._transpositions[key].upper, -1.0)
        self.assertEqual(engine.calls, 2)


@unittest.skipUnless(
    importlib.util.find_spec("pyspiel") and shutil.which("swipl"),
    "PySpiel and SWI-Prolog are required",
)
class PrologAgentTests(unittest.TestCase):
    def setUp(self) -> None:
        from python import GameEngine

        self.engine = GameEngine()
        self.game_id = "prolog_tic_tac_toe"
        self.instance_id = "minimax_test"

    def tearDown(self) -> None:
        self.engine.close()

    def _turn(self, moves: list[int]) -> GameTurn:
        snapshot = self.engine.replay_game(
            self.game_id,
            self.instance_id,
            moves,
        )
        return GameTurn(
            engine=self.engine,
            game_id=self.game_id,
            instance_id=self.instance_id,
            moves=moves,
            snapshot=snapshot,
        )

    def test_minimax_takes_an_immediate_win(self) -> None:
        from python.agents import MinimaxAgent

        agent = MinimaxAgent()
        action = agent.choose_action(self._turn([0, 3, 1, 4]))

        self.assertEqual(action, 2)
        self.assertGreater(agent.cache_hits, 0)

    def test_minimax_blocks_an_immediate_loss(self) -> None:
        from python.agents import MinimaxAgent

        agent = MinimaxAgent()
        action = agent.choose_action(self._turn([0, 3, 8]))

        self.assertEqual(action, 4)

    def test_human_agent_retries_invalid_input(self) -> None:
        from python.agents import HumanAgent

        with patch("builtins.input", side_effect=["invalid", "10", "4"]):
            with patch("builtins.print"):
                action = HumanAgent().choose_action(self._turn([]))

        self.assertEqual(action, 4)


if __name__ == "__main__":
    unittest.main()
