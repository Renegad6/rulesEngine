import importlib.util
import shutil
import unittest


@unittest.skipUnless(
    importlib.util.find_spec("pyspiel") and shutil.which("swipl"),
    "PySpiel and SWI-Prolog are required",
)
class GenericOpenSpielGameTests(unittest.TestCase):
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
