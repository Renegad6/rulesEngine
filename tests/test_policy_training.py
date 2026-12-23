import importlib.util
import json
import shutil
import tempfile
import unittest
from pathlib import Path

from python.policy_training import masked_action_probabilities


class PolicyActionMaskTests(unittest.TestCase):
    def test_probabilities_are_normalized_over_legal_actions_only(self) -> None:
        probabilities = masked_action_probabilities(
            [1.0, 1000.0, 2.0, -1000.0],
            [0, 2],
        )

        self.assertAlmostEqual(float(probabilities.sum()), 1.0)
        self.assertTrue((probabilities > 0).all())
        self.assertEqual(probabilities.shape, (2,))

    def test_rejects_empty_or_out_of_range_legal_actions(self) -> None:
        with self.assertRaisesRegex(ValueError, "at least one action"):
            masked_action_probabilities([0.0, 1.0], [])
        with self.assertRaisesRegex(ValueError, "outside the policy output"):
            masked_action_probabilities([0.0, 1.0], [2])


@unittest.skipUnless(
    all(
        importlib.util.find_spec(module)
        for module in ("flax", "jax", "optax", "pyspiel")
    )
    and shutil.which("swipl"),
    "JAX, Flax, Optax, PySpiel and SWI-Prolog are required",
)
class DirectPolicyTrainingTests(unittest.TestCase):
    def test_saved_policy_can_choose_for_both_players(self) -> None:
        from python import GameEngine
        from python.openspiel_game import register_game
        from python.policy_agent import DirectPolicyAgent
        from python.policy_training import train_direct_policy

        import pyspiel

        with GameEngine() as engine:
            metadata = engine.game_info("cat_mouse")
        with tempfile.TemporaryDirectory() as temporary_directory:
            weights_path = train_direct_policy(
                metadata,
                episodes=1,
                output_root=Path(temporary_directory),
                seed=7,
                hidden_size=8,
            )

            self.assertTrue(weights_path.is_file())
            config = json.loads(
                weights_path.with_name("training_config.json").read_text(
                    encoding="utf-8"
                )
            )
            self.assertEqual(config["algorithm"], "reinforce")
            self.assertEqual(config["episodes"], 1)

            game = pyspiel.load_game(register_game(metadata))
            policy = DirectPolicyAgent.load(
                game,
                weights_path.parent,
                metadata,
                seed=2,
            )
            state = game.new_initial_state()
            state.apply_action(state.chance_outcomes()[0][0])
            mouse_action = policy.choose_action(state, 1)
            self.assertIn(mouse_action, state.legal_actions())
            state.apply_action(mouse_action)
            cat_action = policy.choose_action(state, 0)
            self.assertIn(cat_action, state.legal_actions())


if __name__ == "__main__":
    unittest.main()
