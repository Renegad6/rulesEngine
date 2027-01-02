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

    def test_incremental_state_api_matches_replay(self) -> None:
        with GameEngine() as engine:
            moves = [0, 3, 1, 4, 2]
            state = engine.initial_state("prolog_tic_tac_toe")
            self.assertEqual(state, ["empty"] * 9)
            for index, action in enumerate(moves):
                player = "player_0" if index % 2 == 0 else "player_1"
                state = engine.apply_move(
                    "prolog_tic_tac_toe", state, player, action + 1
                )

            incremental = engine.state_snapshot("prolog_tic_tac_toe", state)
            replay = engine.replay_game(
                "prolog_tic_tac_toe", "incremental_api_test", moves
            )

            self.assertEqual(incremental["observation"], replay["observation"])
            self.assertEqual(incremental["legal_actions"], replay["legal_actions"])
            self.assertEqual(incremental["terminal"], replay["terminal"])
            self.assertEqual(incremental["returns"], replay["returns"])
            expected_current_player = (
                -4 if replay["terminal"] else replay["current_player"]
            )
            self.assertEqual(incremental["current_player"], expected_current_player)

    def test_incremental_move_validation_keeps_session_usable(self) -> None:
        with GameEngine() as engine:
            initial = engine.initial_state("prolog_tic_tac_toe")
            invalid_calls = [
                ("prolog_tic_tac_toe", initial, "player_0", 0),
                ("prolog_tic_tac_toe", initial, "player_0", 10),
                ("prolog_tic_tac_toe", initial, "player_2", 1),
                ("prolog_tic_tac_toe", initial[:8], "player_0", 1),
            ]
            for args in invalid_calls:
                with self.assertRaises(PrologEngineError):
                    engine.apply_move(*args)

            snapshot = engine.state_snapshot("prolog_tic_tac_toe", initial)
            self.assertEqual(snapshot["legal_actions"], list(range(9)))

    def test_incremental_api_is_optional(self) -> None:
        with GameEngine() as engine:
            with self.assertRaises(PrologEngineError):
                engine.initial_state("letters_from_whitechapel")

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
