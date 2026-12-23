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
            self.assertEqual(game_ids, ["cat_mouse", "prolog_tic_tac_toe"])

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

    def test_cat_mouse_snapshot_keeps_observations_private(self) -> None:
        with GameEngine() as engine:
            metadata = engine.game_info("cat_mouse")
            setup = engine.replay_game("cat_mouse", "cat_mouse_test", [])
            started = engine.replay_game(
                "cat_mouse", "cat_mouse_test", [0]
            )
            after_mouse_move = engine.replay_game(
                "cat_mouse", "cat_mouse_test", [0, 2]
            )
            after_trail_found = engine.replay_game(
                "cat_mouse", "cat_mouse_test", [0, 2, 3, 4, 2]
            )
            cat_view = engine.replay_game_for_player(
                "cat_mouse", "cat_mouse_test", [0, 2], "cat"
            )
            mouse_view = engine.replay_game_for_player(
                "cat_mouse", "cat_mouse_test", [0, 2], "mouse"
            )

        self.assertEqual(metadata["information"], "imperfect")
        self.assertEqual(metadata["observation_shape"], [222])
        self.assertEqual(metadata["max_chance_outcomes"], 2)
        self.assertEqual(set(setup["legal_actions"]), {0, 1})
        self.assertEqual(setup["current_player"], -1)
        self.assertEqual(started["current_player"], 1)
        self.assertEqual(after_mouse_move["current_player"], 0)
        self.assertEqual(after_mouse_move["observations"][0][14:26], [0.0] * 12)
        self.assertEqual(after_mouse_move["observations"][1][16], 1.0)
        self.assertEqual(after_mouse_move["observations"][0][31:43], [0.0] * 12)
        self.assertEqual(
            after_mouse_move["observations"][0][43:55],
            [1.0, 0.0, 1.0] + [0.0] * 9,
        )
        self.assertEqual(after_trail_found["observations"][0][33], 1.0)
        self.assertNotIn("observations", cat_view)
        self.assertEqual(cat_view["viewer"], "cat")
        self.assertEqual(cat_view["observation"][14:26], [0.0] * 12)
        self.assertEqual(
            cat_view["observation"][43:55],
            [1.0, 0.0, 1.0] + [0.0] * 9,
        )
        self.assertNotIn("observations", mouse_view)
        self.assertEqual(mouse_view["viewer"], "mouse")
        self.assertEqual(mouse_view["observation"][16], 1.0)

if __name__ == "__main__":
    unittest.main()
