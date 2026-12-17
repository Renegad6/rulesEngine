import unittest

import numpy as np

from examples.train_prolog_self_play import (
    _action_probabilities,
    _encode_observation,
    _legal_action_mask,
)


class PrologSelfPlayTests(unittest.TestCase):
    def test_observation_is_encoded_from_the_current_players_perspective(self) -> None:
        board = [
            {"cell": 1, "value": "player_0"},
            {"cell": 2, "value": "player_1"},
            *[
                {"cell": cell, "value": "empty"}
                for cell in range(3, 10)
            ],
        ]

        observation = _encode_observation(board, "player_0")

        np.testing.assert_array_equal(
            observation,
            np.array([1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]),
        )

    def test_policy_probabilities_exclude_illegal_cells(self) -> None:
        legal_mask = _legal_action_mask([{"cell": 2}, {"cell": 9}])

        probabilities = _action_probabilities(np.zeros(9), legal_mask)

        self.assertEqual(probabilities[0], 0)
        self.assertEqual(probabilities[1], 0.5)
        self.assertEqual(probabilities[8], 0.5)
        self.assertEqual(probabilities.sum(), 1)


if __name__ == "__main__":
    unittest.main()
