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
            self.assertEqual(
                engine.available_games(),
                [
                    "letters_from_whitechapel",
                    "prolog_tic_tac_toe",
                ],
            )
            metadata = engine.game_info("prolog_tic_tac_toe")

        game = pyspiel.load_game(register_game(metadata))
        state = game.new_initial_state()
        self.assertEqual(state.legal_actions(), list(range(9)))
        self.assertEqual(len(state.observation_tensor()), 27)

        for action in (0, 3, 1, 4, 2):
            state.apply_action(action)
        self.assertTrue(state.is_terminal())
        self.assertEqual(state.returns(), [1.0, -1.0])

        pyspiel.random_sim_test(game, num_sims=10, serialize=False, verbose=False)

    def test_incremental_and_replay_paths_agree(self) -> None:
        import pyspiel

        from python import GameEngine
        from python.openspiel_game import (
            _cached_snapshot,
            _supports_incremental,
            register_game,
        )

        with GameEngine() as engine:
            metadata = engine.game_info("prolog_tic_tac_toe")

        self.assertTrue(_supports_incremental("prolog_tic_tac_toe"))
        self.assertFalse(_supports_incremental("letters_from_whitechapel"))

        game = pyspiel.load_game(register_game(metadata))
        moves = (0, 3, 1, 4, 2)
        incremental_state = game.new_initial_state()
        for action in moves:
            incremental_state.apply_action(action)

        with patch(
            "python.openspiel_game._supports_incremental",
            return_value=False,
        ):
            _cached_snapshot.cache_clear()
            replay_state = game.new_initial_state()
            for action in moves:
                replay_state.apply_action(action)

        self.assertTrue(replay_state.is_terminal())
        self.assertEqual(
            list(incremental_state.observation_tensor(0)),
            list(replay_state.observation_tensor(0)),
        )
        self.assertEqual(incremental_state.returns(), replay_state.returns())
        self.assertEqual(
            list(incremental_state.legal_actions()),
            list(replay_state.legal_actions()),
        )

    def test_whitechapel_is_registered_with_private_observations(self) -> None:
        import pyspiel

        from python import GameEngine
        from python.openspiel_game import register_game
        from python.trainer_selection import DIRECT_POLICY, select_trainer

        with GameEngine() as engine:
            metadata = engine.game_info("letters_from_whitechapel")
            self.assertEqual(select_trainer(metadata), DIRECT_POLICY)

        game = pyspiel.load_game(register_game(metadata))
        self.assertEqual(game.num_distinct_actions(), 390)
        state = game.new_initial_state()
        self.assertEqual(state.current_player(), 0)
        self.assertEqual(len(state.legal_actions()), 14)
        self.assertEqual(len(state.observation_tensor(0)), 1022)
        self.assertEqual(len(state.observation_tensor(1)), 1022)

        hideout_14 = game.new_initial_state()
        hideout_16 = game.new_initial_state()
        hideout_14.apply_action(13)
        hideout_16.apply_action(15)
        jack_observation = list(hideout_14.observation_tensor(0))
        investigator_observation_14 = list(hideout_14.observation_tensor(1))
        investigator_observation_16 = list(hideout_16.observation_tensor(1))
        self.assertEqual(jack_observation[28 + 13], 1.0)
        self.assertEqual(investigator_observation_14[28:68], [0.0] * 40)
        self.assertEqual(investigator_observation_14, investigator_observation_16)
        self.assertEqual(
            hideout_14.information_state_string(1),
            hideout_16.information_state_string(1),
        )

        state.apply_action(13)
        self.assertIn(20, state.legal_actions())
        state.apply_action(20)
        self.assertEqual(state.current_player(), 1)
        self.assertTrue(all(40 <= action < 100 for action in state.legal_actions()))
        state.apply_action(state.legal_actions()[0])
        self.assertEqual(state.current_player(), 1)
        self.assertTrue(all(40 <= action < 100 for action in state.legal_actions()))


if __name__ == "__main__":
    unittest.main()
