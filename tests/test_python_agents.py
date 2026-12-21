import importlib.util
import shutil
import unittest
from unittest.mock import patch

from python.agents import GameTurn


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

    def test_minimax_blocks_an_immediate_loss(self) -> None:
        from python.agents import MinimaxAgent

        agent = MinimaxAgent()
        action = agent.choose_action(self._turn([0, 3, 8]))

        self.assertEqual(action, 4)

    def test_human_agent_retries_invalid_input(self) -> None:
        from python.agents import HumanAgent

        with patch("builtins.input", side_effect=["invalid", "10", "5"]):
            with patch("builtins.print"):
                action = HumanAgent().choose_action(self._turn([]))

        self.assertEqual(action, 4)


if __name__ == "__main__":
    unittest.main()
