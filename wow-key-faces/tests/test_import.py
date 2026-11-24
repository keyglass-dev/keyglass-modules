import base64
from io import BytesIO
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from PIL import Image

from import_myslot import import_layout
from myslot import ExportError, Face, decode_export

FIXTURE = Path(__file__).parent / "fixtures/forever-mage.txt"


class ImportTests(unittest.TestCase):
    def test_binds_spells_and_items_to_the_exported_keys(self):
        export = decode_export(FIXTURE.read_text())
        self.assertEqual(export.game_version, "1.60.1")
        self.assertEqual(
            export.faces,
            (
                Face("KC_1", 0, "spell", 133),
                Face("KC_F2", 0, "spell", 116),
                Face("KC_Q", 0, "spell", 116),
                Face("KC_Q", 2, "spell", 1459),
                Face("KC_R", 5, "item", 6948),
            ),
        )
        # The gamepad press and macro do not produce faces or commands.
        self.assertEqual(export.skipped, 2)

    def test_a_bad_checksum_never_replaces_an_existing_import(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            module = root / "wow-key-faces"
            with patch("import_myslot._fetch", side_effect=OSError("offline")):
                import_layout(FIXTURE, module)
            before = (module / "data/layout.json").read_bytes()
            encoded = "".join(
                line
                for line in FIXTURE.read_text().splitlines()
                if not line.startswith("#")
            )
            corrupt = bytearray(base64.b64decode(encoded))
            corrupt[-1] ^= 1
            bad = root / "bad.txt"
            bad.write_bytes(base64.b64encode(corrupt))
            with self.assertRaisesRegex(ExportError, "checksum mismatch"):
                import_layout(bad, module)
            self.assertEqual((module / "data/layout.json").read_bytes(), before)

    def test_import_installs_portable_faces_and_reuses_cached_icons(self):
        art = BytesIO()
        Image.new("RGB", (56, 56), (32, 128, 192)).save(art, format="JPEG")

        def fetch(url):
            if "/tooltip/" in url:
                return b'{"name":"An Ability","icon":"ability_icon"}'
            return art.getvalue()

        with tempfile.TemporaryDirectory() as d:
            module = Path(d) / "wow-key-faces"
            with patch("import_myslot._fetch", side_effect=fetch):
                result = import_layout(FIXTURE, module)
            self.assertEqual(
                (result["flavor"], result["faces"], result["icons"]), ("forever", 5, 5)
            )
            self.assertTrue((module / "module.toml").is_file())
            self.assertTrue((module / "script.lua").is_file())
            layout = json.loads((module / "data/layout.json").read_text())
            paths = {f["icon"] for f in layout["faces"]}
            self.assertEqual(len(paths), 4)
            self.assertTrue(
                all((module / "data/icons" / name).is_file() for name in paths)
            )
            self.assertIn(
                {
                    "key": "KC_Q",
                    "mods": 2,
                    "name": "An Ability",
                    "icon": "forever-spell-1459.png",
                },
                layout["faces"],
            )
            with Image.open(module / "data/icons/forever-spell-1459.png") as icon:
                alpha = icon.getchannel("A")
                center = icon.width // 2
                # The rendered square spans 81% of the key. Sample its horizontal centerline
                # at the full-opacity region, partway through the fade, and past the edge.
                full, feather, clear = (
                    center + int(icon.width * portion / 2 / 0.81)
                    for portion in (0.48, 0.60, 0.72)
                )
                self.assertEqual(alpha.getpixel((full, center)), 255)
                self.assertTrue(0 < alpha.getpixel((feather, center)) < 255)
                self.assertLess(
                    alpha.getpixel((feather, feather)),
                    alpha.getpixel((feather, center)),
                )
                self.assertEqual(alpha.getpixel((clear, center)), 0)
            with patch(
                "import_myslot._fetch",
                side_effect=AssertionError("assets should be cached"),
            ):
                self.assertEqual(import_layout(FIXTURE, module)["icons"], 5)

    def test_missing_icon_leaves_a_label_not_a_broken_asset(self):
        with tempfile.TemporaryDirectory() as d:
            module = Path(d) / "wow-key-faces"
            with patch("import_myslot._fetch", side_effect=OSError("offline")):
                self.assertEqual(import_layout(FIXTURE, module)["icons"], 0)
            layout = json.loads((module / "data/layout.json").read_text())
            self.assertIn(
                {"key": "KC_Q", "mods": 0, "name": "Spell 116"}, layout["faces"]
            )
            self.assertTrue(all("icon" not in face for face in layout["faces"]))


if __name__ == "__main__":
    unittest.main()
