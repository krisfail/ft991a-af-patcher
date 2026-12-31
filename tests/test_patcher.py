"""Patcher tests.  Tests that need the official firmware ZIPs look for them next to the patcher (or in its parent folder)
and are skipped when absent; the others are self-contained."""

import base64
import hashlib
import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

PATCHER = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PATCHER))
spec = importlib.util.spec_from_file_location("apply_patch", PATCHER / "apply_patch.py")
apply_patch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(apply_patch)
import lang  # noqa: E402
import tui  # noqa: E402

NEEDED = ("FT-991A_MAIN_V0207.zip", "TFW_V0200.zip", "FT-991A_FW-DSP_V0112.zip")
OFFICIAL = next((d for d in (PATCHER, PATCHER.parent) if all((d / n).is_file() for n in NEEDED)), None)


def recipes():
    return [json.loads(p.read_text(encoding="utf-8")) for p in sorted((PATCHER / "recipes").glob("*.json"))]


class ReferenceTests(unittest.TestCase):
    def test_every_relative_link_and_docs_path_exists(self):
        import re
        missing = []
        for path in PATCHER.rglob("*"):
            # third_party keeps the upstream files verbatim, including links into the upstream repository.
            if path.suffix not in (".md", ".py") or "__pycache__" in path.parts or "third_party" in path.parts:
                continue
            text = path.read_text(encoding="utf-8")
            targets = re.findall(r"\]\(([^)#\s]+)\)", text) if path.suffix == ".md" else []
            targets += re.findall(r"\bdocs/[\w.-]+\.md", text)
            for target in targets:
                # LICENSE sits at the repository root, outside the patcher folder
                if not target.startswith(("http://", "https://")) and target != "LICENSE" and not (
                        (path.parent / target).exists() or (PATCHER / target).exists()):
                    missing.append(f"{path.relative_to(PATCHER)}: {target}")
        self.assertEqual(missing, [])


class SyntheticTests(unittest.TestCase):
    def make(self):
        stock = bytes(range(256)) * 4
        patched = stock[:100] + b"\xaa\xbb\xcc" + stock[104:] + b"tail"
        recipe = {"version": 1, "input_size": len(stock), "input_sha256": hashlib.sha256(stock).hexdigest(),
                  "output_sha256": hashlib.sha256(patched).hexdigest(),
                  "hunks": [{"at": 100, "delete": 4, "insert": base64.b64encode(b"\xaa\xbb\xcc").decode()},
                            {"at": len(stock), "delete": 0, "insert": base64.b64encode(b"tail").decode()}]}
        return stock, patched, recipe

    def test_apply_reproduces_the_expected_output(self):
        stock, patched, recipe = self.make()
        self.assertEqual(apply_patch.apply(stock, recipe), patched)

    def test_apply_rejects_other_input_and_bad_output(self):
        stock, _, recipe = self.make()
        with self.assertRaises(ValueError):
            apply_patch.apply(stock[:-1] + b"\x00", recipe)
        recipe["output_sha256"] = "0" * 64
        with self.assertRaises(ValueError):
            apply_patch.apply(stock, recipe)

    def make_build_inputs(self, folder):
        sources, recipes = {}, {}
        for name, output_name in (("MAIN", "main.out"), ("TFT", "tft.out"), ("EDSP", "dsp.out")):
            stock = f"{name} stock".encode()
            source = Path(folder) / f"{name}.bin"
            source.write_bytes(stock)
            sources[name] = source
            recipes[name] = {
                "version": 1,
                "member": "firmware.bin",
                "input_size": len(stock),
                "input_sha256": apply_patch.sha256(stock),
                "hunks": [],
                "output_sha256": apply_patch.sha256(stock),
                "output_name": output_name,
                "label": name,
            }
        return sources, recipes

    def test_build_late_input_failure_leaves_output_empty_and_can_retry(self):
        with tempfile.TemporaryDirectory() as tmp:
            sources, recipes = self.make_build_inputs(tmp)
            out = Path(tmp) / "out"
            sources["EDSP"].write_bytes(b"wrong EDSP")

            with patch.object(apply_patch, "recipe_for", side_effect=lambda name, *_args: recipes[name]):
                with self.assertRaisesRegex(ValueError, "EDSP"):
                    apply_patch.build(sources, out, say=lambda _message: None)
                self.assertEqual(list(out.iterdir()), [])

                sources["EDSP"].write_bytes(b"EDSP stock")
                apply_patch.build(sources, out, say=lambda _message: None)

            self.assertEqual(sorted(path.name for path in out.iterdir()), ["dsp.out", "main.out", "tft.out"])

    def test_menu_rejects_a_wrong_file_and_finds_nothing_in_an_empty_folder(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad = Path(tmp) / "x.bin"
            bad.write_bytes(b"not firmware")
            self.assertIsNotNone(tui.check(bad, "TFT"))
            self.assertEqual({n: p for n, p in tui.scan(tmp).items() if p}, {})

    def test_menu_switches_between_english_and_japanese(self):
        before = lang.current
        self.addCleanup(lang.set, before)
        lang.set("en")
        with tempfile.TemporaryDirectory() as tmp:
            for keys, expected in ((["q"], "Scan folder again"), (["8", "q"], "フォルダを再検索"), (["8", "q"], "Scan folder again")):
                answers, lines = iter(keys), []
                tui.run(tmp, ask=lambda _prompt: next(answers), say=lines.append)
                self.assertIn(expected, lines[-1])

    def test_recipes_are_consistent(self):
        for recipe in recipes():
            self.assertEqual(recipe["version"], 1)
            end = 0
            for hunk in recipe["hunks"]:
                self.assertGreaterEqual(hunk["at"], end, recipe["output_name"])
                end = hunk["at"] + hunk["delete"]
            self.assertLessEqual(end, recipe["input_size"])


@unittest.skipUnless(OFFICIAL, "official ZIPs missing")
class OfficialFileTests(unittest.TestCase):
    def stock(self, recipe):
        return apply_patch.load_input(OFFICIAL / recipe["member"].split(":")[0], recipe["member"])

    def test_every_recipe_reproduces_its_output_from_the_official_zip(self):
        for recipe in recipes():
            data = apply_patch.apply(self.stock(recipe), recipe)
            self.assertEqual(apply_patch.sha256(data), recipe["output_sha256"], recipe["output_name"])

    def test_a_modified_input_is_rejected(self):
        recipe = recipes()[0]
        stock = bytearray(self.stock(recipe))
        stock[len(stock) // 2] ^= 1
        with self.assertRaises(ValueError):
            apply_patch.apply(bytes(stock), recipe)

    def test_recipes_do_not_copy_stock_bytes_beyond_padding(self):
        # each inserted run must differ from the stock bytes it replaces (same-length hunks), except zero padding
        for recipe in recipes():
            stock = self.stock(recipe)
            for hunk in recipe["hunks"]:
                data = base64.b64decode(hunk["insert"])
                if len(data) == hunk["delete"] and len(data) > 32:
                    same = sum(a == b and a != 0 for a, b in zip(data, stock[hunk["at"]:hunk["at"] + len(data)]))
                    self.assertLess(same, len(data) // 8, recipe["output_name"])

    def test_text_menu_finds_the_official_files_and_builds_them(self):
        found = tui.scan(OFFICIAL)
        self.assertTrue(all(found.values()), found)
        with tempfile.TemporaryDirectory() as tmp:
            answers = iter(["4", "5", "6", str(Path(tmp) / "out"), "r"])
            self.assertEqual(tui.run(OFFICIAL, ask=lambda prompt: next(answers), say=lambda line: None), 0)
            built = sorted(p.name for p in (Path(tmp) / "out").iterdir())
            self.assertEqual(len(built), 3)
            for name, kwargs in (("EDSP", {"dnr": True}), ("MAIN", {"rf_gain": True}), ("TFT", {"rf_gain": True})):
                recipe = apply_patch.recipe_for(name, **kwargs)
                self.assertEqual(apply_patch.sha256((Path(tmp) / "out" / recipe["output_name"]).read_bytes()),
                                 recipe["output_sha256"], name)


if __name__ == "__main__":
    unittest.main()
