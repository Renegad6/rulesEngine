import importlib.util
import shutil
import unittest
from unittest.mock import patch


@unittest.skipUnless(
    importlib.util.find_spec("pyspiel") and shutil.which("swipl"),
    "PySpiel and SWI-Prolog are required",
)
class GenericOpenSpielGameTests(unittest.TestCase):
    def test_snapshot_cache_reuses_only_identical_requests(self) -> None:
        from python.openspiel_game import _cached_snapshot

        class FakeEngine:
            def __init__(self) -> None:
                self.calls = 0

            def replay_game(self, game_id, instance_id, moves):
                self.calls += 1
                return {
                    "game_id": game_id,
                    "instance_id": instance_id,
                    "moves": list(moves),
                }

        fake_engine = FakeEngine()
        _cached_snapshot.cache_clear()
        self.addCleanup(_cached_snapshot.cache_clear)

        with patch("python.openspiel_game._engine", return_value=fake_engine):
            first = _cached_snapshot("game", "instance", (0, 1))
            second = _cached_snapshot("game", "instance", (0, 1))
            other_instance = _cached_snapshot("game", "other", (0, 1))
            other_history = _cached_snapshot("game", "instance", (0, 2))

        self.assertEqual(first, second)
        self.assertNotEqual(first["instance_id"], other_instance["instance_id"])
        self.assertNotEqual(first["moves"], other_history["moves"])
        self.assertEqual(fake_engine.calls, 3)
        self.assertEqual(_cached_snapshot.cache_info().hits, 1)

    def test_engine_metadata_registers_a_simulatable_game(self) -> None:
        import pyspiel

        from python import GameEngine
        from python.openspiel_game import register_game

        with GameEngine() as engine:
            metadata = engine.game_info(engine.available_games()[0])

        game = pyspiel.load_game(register_game(metadata))
        state = game.new_initial_state()
        self.assertEqual(state.legal_actions(), list(range(9)))
        self.assertEqual(len(state.observation_tensor()), 27)

        for action in (0, 3, 1, 4, 2):
            state.apply_action(action)
        self.assertTrue(state.is_terminal())
        self.assertEqual(state.returns(), [1.0, -1.0])

        pyspiel.random_sim_test(game, num_sims=10, serialize=False, verbose=False)


if __name__ == "__main__":
    unittest.main()
