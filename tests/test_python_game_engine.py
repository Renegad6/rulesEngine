import shutil
import unittest

from python import GameEngine, PrologEngineError


@unittest.skipUnless(shutil.which("swipl"), "SWI-Prolog is required")
class GameEngineTests(unittest.TestCase):
    def test_prolog_errors_are_raised_in_python_and_session_survives(self) -> None:
        with GameEngine() as engine:
            with self.assertRaises(PrologEngineError):
                engine.replay_game(
                    "prolog_tic_tac_toe",
                    "python_error_test",
                    [99],
                )

            snapshot = engine.replay_game(
                "prolog_tic_tac_toe",
                "python_error_test",
                [],
            )
            self.assertEqual(len(snapshot["legal_actions"]), 9)

    def test_many_requests_keep_the_prolog_session_usable(self) -> None:
        with GameEngine() as engine:
            for _ in range(1_000):
                engine.reset()

            snapshot = engine.replay_game(
                "prolog_tic_tac_toe",
                "python_many_requests",
                [0, 3, 1, 4, 2],
            )
            self.assertTrue(snapshot["terminal"])
            self.assertEqual(snapshot["returns"], [1, -1])

    def test_generic_game_catalog_and_snapshots(self) -> None:
        with GameEngine() as engine:
            game_ids = engine.available_games()
            self.assertEqual(
                game_ids,
                [
                    "letters_from_whitechapel",
                    "prolog_tic_tac_toe",
                ],
            )

            metadata = engine.game_info("prolog_tic_tac_toe")
            self.assertEqual(metadata["game_id"], "prolog_tic_tac_toe")
            self.assertEqual(metadata["observation_shape"], [3, 3, 3])
            self.assertEqual(metadata["num_distinct_actions"], 9)

            initial = engine.replay_game(
                "prolog_tic_tac_toe", "generic_engine_test", []
            )
            self.assertEqual(initial["current_player"], 0)
            self.assertFalse(initial["terminal"])
            self.assertEqual(initial["legal_actions"], list(range(9)))
            self.assertEqual(len(initial["observation"]), 27)

            terminal = engine.replay_game(
                "prolog_tic_tac_toe",
                "generic_engine_test",
                [0, 3, 1, 4, 2],
            )
            self.assertTrue(terminal["terminal"])
            self.assertEqual(terminal["returns"], [1, -1])


if __name__ == "__main__":
    unittest.main()
