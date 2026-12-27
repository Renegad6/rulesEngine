import unittest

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


if __name__ == "__main__":
    unittest.main()
