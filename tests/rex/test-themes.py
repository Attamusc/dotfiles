"""Check the Ghostty-format palettes imported into Rex."""
from pathlib import Path
import unittest

THEMES = Path(__file__).resolve().parents[2] / "dot_config/ghostty/themes"


def luminance(color):
    rgb = [int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    linear = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in rgb]
    return sum(v * w for v, w in zip(linear, (0.2126, 0.7152, 0.0722)))


class HyruleThemes(unittest.TestCase):
    def test_terminal_palettes(self):
        for name in ("hyrule-dawn", "hyrule-twilight"):
            with self.subTest(theme=name):
                colors = {}
                for line in (THEMES / name).read_text().splitlines():
                    if not line or line.startswith("#"):
                        continue
                    key, value = line.split(" = ", 1)
                    if key == "palette":
                        index, value = value.split("=")
                        key = f"ansi-{index}"
                    self.assertNotIn(key, colors)
                    self.assertRegex(value, r"^#[0-9a-f]{6}$")
                    colors[key] = luminance(value)
                ansi = {f"ansi-{i}" for i in range(16)}
                self.assertEqual(set(colors), ansi | {"background", "foreground", "cursor-color", "selection-background"})
                light = name == "hyrule-dawn"
                self.assertEqual(colors["background"] > 0.8, light)
                text = {"foreground", "cursor-color"} | (ansi if light else set())
                for bg in ("background", "selection-background"):
                    for fg in text:
                        low, high = sorted((colors[fg], colors[bg]))
                        self.assertGreaterEqual((high + 0.05) / (low + 0.05), 4.5, (fg, bg))


if __name__ == "__main__":
    unittest.main()
