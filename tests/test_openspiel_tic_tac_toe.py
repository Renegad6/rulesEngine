import importlib.util
import shutil
import unittest


@unittest.skipUnless(
    importlib.util.find_spec("pyspiel") and shutil.which("swipl"),
    "PySpiel and SWI-Prolog are required",
)
class OpenSpielTicTacToeTests(unittest.TestCase):
    def test_registered_game_supports_random_simulations_and_cloning(self) -> None:
        import pyspiel

        from python import openspiel_tic_tac_toe

        game = pyspiel.load_game(openspiel_tic_tac_toe.GAME_NAME)
        state = game.new_initial_state()
        self.assertEqual(state.legal_actions(), list(range(9)))
        state.apply_action(0)
        clone = state.clone()
        clone.apply_action(1)
        self.assertEqual(state.legal_actions(), list(range(1, 9)))
        self.assertEqual(clone.legal_actions(), list(range(2, 9)))

        pyspiel.random_sim_test(game, num_sims=10, serialize=False, verbose=False)


if __name__ == "__main__":
    unittest.main()
