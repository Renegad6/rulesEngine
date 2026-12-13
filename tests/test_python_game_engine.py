import shutil
import unittest

from python import GameEngine, PrologEngineError


@unittest.skipUnless(shutil.which("swipl"), "SWI-Prolog is required")
class GameEngineTests(unittest.TestCase):
    def test_create_query_and_play(self) -> None:
        with GameEngine() as engine:
            engine.create_tic_tac_toe("python_test", ["alice", "bob"])

            actions = engine.available_actions("python_test")
            self.assertEqual(
                actions,
                [{"cell": cell, "type": "play"} for cell in range(1, 10)],
            )

            engine.play("python_test", 5)

            self.assertEqual(engine.current_player("python_test"), "bob")
            board = engine.board("python_test")
            self.assertEqual(board[4], {"cell": 5, "value": "alice"})

    def test_prolog_errors_are_raised_in_python_and_session_survives(self) -> None:
        with GameEngine() as engine:
            engine.create_tic_tac_toe("python_error_test", ["alice", "bob"])

            with self.assertRaises(PrologEngineError):
                engine.play("python_error_test", 10)

            self.assertEqual(len(engine.available_actions("python_error_test")), 9)


if __name__ == "__main__":
    unittest.main()
