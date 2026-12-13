"""Tests for tools/build_locales.py: the placeholder check on translations, and that enUS.lua lists
every key in the code. Run by make test (tools/run_tests.py)."""
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tools"))
import build_locales  # noqa: E402


class Placeholders(unittest.TestCase):
    def test_counts_kinds(self):
        self.assertEqual(build_locales.placeholders("%s at %d, %.1f%%"), {1: "s", 2: "d", 3: "f"})

    def test_positional_counts_by_kind(self):
        self.assertEqual(build_locales.placeholders("%2$s an %1$s"), build_locales.placeholders("%s to %s"))

    def test_order_matters(self):
        self.assertNotEqual(build_locales.placeholders("%d von %s"), build_locales.placeholders("%s, %d"))
        self.assertEqual(build_locales.placeholders("%2$d von %1$s"), build_locales.placeholders("%s, %d"))


class Translations(unittest.TestCase):
    def check(self, body):
        with tempfile.TemporaryDirectory() as d:
            path = pathlib.Path(d) / "deDE.lua"
            path.write_text('local L = ns.NewLocale("deDE")\nif not L then return end\n' + body, encoding="utf-8")
            old, build_locales.LOCALES = build_locales.LOCALES, pathlib.Path(d)
            old_repo, build_locales.REPO = build_locales.REPO, pathlib.Path(d)
            try:
                return build_locales.check_translations(["Fly %s to %s", "no route."])
            finally:
                build_locales.LOCALES, build_locales.REPO = old, old_repo

    def test_good(self):
        self.assertEqual(self.check('L["Fly %s to %s"] = "Flieg von %s nach %s"\nL["no route."] = "keine Route."\n'), [])

    def test_missing_placeholder(self):
        problems = self.check('L["Fly %s to %s"] = "Flieg nach %s"\n')
        self.assertEqual(len(problems), 1)
        self.assertIn("placeholders", problems[0])

    def test_unknown_key(self):
        problems = self.check('L["gone"] = "weg"\n')
        self.assertEqual(len(problems), 1)
        self.assertIn("no key", problems[0])


class English(unittest.TestCase):
    def test_every_code_key_is_listed(self):
        text = build_locales.ENUS.read_text(encoding="utf-8")
        for key in build_locales.code_keys():
            self.assertIn('L["%s"] = true' % build_locales.escape(key), text)


if __name__ == "__main__":
    unittest.main()
