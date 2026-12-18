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

    def test_many_requests_keep_the_prolog_session_usable(self) -> None:
        with GameEngine() as engine:
            for _ in range(1_000):
                engine.reset()

            snapshot = engine.replay_tic_tac_toe([1, 4, 2, 5, 3])
            self.assertEqual(snapshot["status"], "finished")
            self.assertEqual(
                snapshot["result"],
                {"outcome": "winner", "player": "player_0"},
            )

    def test_generic_game_catalog_and_snapshots(self) -> None:
        with GameEngine() as engine:
            game_ids = engine.available_games()
            self.assertEqual(game_ids, ["prolog_tic_tac_toe"])

            metadata = engine.game_info(game_ids[0])
            self.assertEqual(metadata["game_id"], game_ids[0])
            self.assertEqual(metadata["observation_shape"], [3, 3, 3])
            self.assertEqual(metadata["num_distinct_actions"], 9)

            initial = engine.replay_game(game_ids[0], "generic_engine_test", [])
            self.assertEqual(initial["current_player"], 0)
            self.assertFalse(initial["terminal"])
            self.assertEqual(initial["legal_actions"], list(range(9)))
            self.assertEqual(len(initial["observation"]), 27)

            terminal = engine.replay_game(
                game_ids[0],
                "generic_engine_test",
                [0, 3, 1, 4, 2],
            )
            self.assertTrue(terminal["terminal"])
            self.assertEqual(terminal["returns"], [1, -1])

    def test_replay_returns_terminal_state_and_resets_between_snapshots(self) -> None:
        with GameEngine() as engine:
            won = engine.replay_tic_tac_toe([1, 4, 2, 5, 3])
            self.assertEqual(won["status"], "finished")
            self.assertEqual(
                won["result"],
                {"outcome": "winner", "player": "player_0"},
            )
            self.assertEqual(won["legal_actions"], [])

            initial = engine.replay_tic_tac_toe([])
            self.assertEqual(initial["status"], "active")
            self.assertEqual(len(initial["legal_actions"]), 9)


if __name__ == "__main__":
    unittest.main()
