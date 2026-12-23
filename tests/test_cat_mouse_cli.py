from contextlib import redirect_stdout
from io import StringIO
import unittest
from unittest.mock import patch

from examples.play_cat_mouse import _choose_human_action, _render_turn


class CatMouseCliTests(unittest.TestCase):
    def test_human_can_select_a_legal_move_by_menu_number_or_name(self) -> None:
        self.assertEqual(
            _choose_human_action([2, 4], input_fn=lambda _: "2"),
            4,
        )
        self.assertEqual(
            _choose_human_action([2, 4], input_fn=lambda _: "square"),
            4,
        )

    def test_human_input_retries_until_a_legal_move_is_selected(self) -> None:
        with patch("builtins.print") as print_mock:
            with patch("builtins.input", side_effect=["attic", "park"]):
                action = _choose_human_action([2, 4])

        self.assertEqual(action, 2)
        print_mock.assert_called_once()

    def test_cat_view_does_not_render_the_hidden_mouse_position(self) -> None:
        observation = [0.0] * 222
        observation[2] = 1.0
        observation[43 + 1] = 1.0
        observation[63 + 10] = 1.0
        observation[75 + 1] = 1.0
        observation[75 + 11] = 1.0
        observation[14 + 10] = 1.0

        class FakeState:
            def observation_tensor(self, player: int) -> list[float]:
                del player
                return observation

        output = StringIO()
        with redirect_stdout(output):
            _render_turn(FakeState(), 0)

        self.assertIn("Ratón: posición oculta", output.getvalue())
        self.assertIn("[C] attic", output.getvalue())
        self.assertIn("[?] garden", output.getvalue())
        self.assertIn("[E] harbor (salida)", output.getvalue())
        self.assertIn("[C] attic -> garden", output.getvalue())
        self.assertNotIn("[M] harbor", output.getvalue())

    def test_mouse_view_marks_its_position_and_discovered_trails(self) -> None:
        observation = [0.0] * 222
        observation[2 + 3] = 1.0
        observation[14 + 4] = 1.0
        observation[31 + 1] = 1.0
        observation[75 + 3 * 12 + 4] = 1.0

        class FakeState:
            def observation_tensor(self, player: int) -> list[float]:
                del player
                return observation

        output = StringIO()
        with redirect_stdout(output):
            _render_turn(FakeState(), 1)

        self.assertIn("[C] market", output.getvalue())
        self.assertIn("[M] square", output.getvalue())
        self.assertIn("[*] garden", output.getvalue())
        self.assertIn("[C] market -> square", output.getvalue())


if __name__ == "__main__":
    unittest.main()
