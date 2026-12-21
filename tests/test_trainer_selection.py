import unittest

from python.trainer_selection import ALPHA_ZERO, DIRECT_POLICY, select_trainer


class TrainerSelectionTests(unittest.TestCase):
    def setUp(self) -> None:
        self.metadata = {
            "dynamics": "sequential",
            "num_players": 2,
            "min_num_players": 2,
            "max_num_players": 2,
            "utility": "zero_sum",
            "reward_model": "terminal",
            "information": "perfect",
            "chance_mode": "deterministic",
        }

    def test_selects_alpha_zero_for_perfect_deterministic_games(self) -> None:
        self.assertEqual(select_trainer(self.metadata), ALPHA_ZERO)

    def test_selects_direct_policy_for_imperfect_stochastic_games(self) -> None:
        self.metadata["information"] = "imperfect"
        self.metadata["chance_mode"] = "stochastic"

        self.assertEqual(select_trainer(self.metadata), DIRECT_POLICY)

    def test_rejects_games_without_supported_dynamics(self) -> None:
        self.metadata["dynamics"] = "simultaneous"

        with self.assertRaisesRegex(ValueError, "sequential dynamics"):
            select_trainer(self.metadata)


if __name__ == "__main__":
    unittest.main()
