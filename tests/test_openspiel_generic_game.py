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
                    "cat_mouse",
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

    def test_cat_mouse_uses_private_observations_and_chance_setup(self) -> None:
        import pyspiel

        from python import GameEngine
        from python.openspiel_game import register_game

        with GameEngine() as engine:
            metadata = engine.game_info("cat_mouse")

        game = pyspiel.load_game(register_game(metadata))
        self.assertEqual(
            game.get_type().information,
            pyspiel.GameType.Information.IMPERFECT_INFORMATION,
        )
        self.assertEqual(
            game.get_type().chance_mode,
            pyspiel.GameType.ChanceMode.EXPLICIT_STOCHASTIC,
        )

        state = game.new_initial_state()
        self.assertEqual(state.current_player(), pyspiel.PlayerId.CHANCE)
        outcomes = state.chance_outcomes()
        self.assertEqual(len(outcomes), 2)
        self.assertAlmostEqual(sum(probability for _, probability in outcomes), 1.0)

        state.apply_action(0)
        self.assertEqual(state.current_player(), 1)
        state.apply_action(2)
        self.assertEqual(state.current_player(), 0)

        cat_observation = list(state.observation_tensor(0))
        mouse_observation = list(state.observation_tensor(1))
        self.assertEqual(cat_observation[14:26], [0.0] * 12)
        self.assertEqual(mouse_observation[14 + 2], 1.0)
        self.assertEqual(cat_observation[26 + 1], 1.0)
        self.assertEqual(
            cat_observation[43:55],
            [1.0, 0.0, 1.0] + [0.0] * 9,
        )

        other_state = game.new_initial_state()
        other_state.apply_action(0)
        other_state.apply_action(0)
        self.assertEqual(
            state.information_state_string(0),
            other_state.information_state_string(0),
        )

        state.apply_action(3)
        state.apply_action(4)
        state.apply_action(2)
        self.assertEqual(state.observation_tensor(0)[33], 1.0)
        self.assertEqual(state.observation_tensor(0)[43 + 4], 1.0)

        pyspiel.random_sim_test(game, num_sims=10, serialize=False, verbose=False)


if __name__ == "__main__":
    unittest.main()
