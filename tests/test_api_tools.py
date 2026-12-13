"""Tests for tools/build_api.py and tools/check_api.py (the client's API list) and
tools/translations.py (CurseForge's translation tool). Nothing here talks to CurseForge or runs
luacheck. tools/run_tests.py runs them; on their own:
python3 -m unittest discover -s tests -p 'test_api_tools.py' (from the repository root)."""
import json
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tools"))
import build_api  # noqa: E402
import check_api  # noqa: E402
import translations  # noqa: E402

ENV = {"CURSEFORGE_API_TOKEN": "t", "CURSEFORGE_PROJECT_ID": "42"}


class BuildApi(unittest.TestCase):
    SAVED = ('QuestRunnerDB = {\n["apiDump"] = {\n["client"] = "1.60.1",\n["build"] = "12345",\n'
             '["interface"] = 16001,\n["names"] = "CreateFrame\\nC_Item\\nC_Item.GetItemInfo\\nCreateFrame",\n},\n}\n')

    def test_reads_the_capture(self):
        try:
            import lupa  # noqa: F401
        except ImportError:
            self.skipTest("needs lupa")
        client, build, interface, names = build_api.read_dump(self.SAVED)
        self.assertEqual((client, build, interface), ("1.60.1", "12345", "16001"))
        self.assertEqual(names, ["C_Item", "C_Item.GetItemInfo", "CreateFrame"])

    def test_refuses_a_file_without_a_capture(self):
        try:
            import lupa  # noqa: F401
        except ImportError:
            self.skipTest("needs lupa")
        with self.assertRaises(SystemExit):
            build_api.read_dump("QuestRunnerDB = {}\n")

    def test_render(self):
        text = build_api.render("1.60.1", "12345", "16001", ["A", "C_X.F"])
        self.assertTrue(text.startswith("# "))
        self.assertIn("client 1.60.1 (build 12345)", text)
        self.assertEqual(text.splitlines()[-2:], ["A", "C_X.F"])
        with tempfile.TemporaryDirectory() as tmp:
            p = pathlib.Path(tmp) / "api.txt"
            p.write_text(text, encoding="utf-8")
            self.assertEqual(sorted(check_api.read_list(p)), ["A", "C_X.F"])


class CheckApi(unittest.TestCase):
    def test_config_puts_namespace_functions_in_fields(self):
        cfg = check_api.config({"CreateFrame": "", "C_Item": "", "C_Item.GetItemInfo": "", "C_Map.GetMapInfo": "",
                                "not an identifier": ""}, ["QuestRunnerDB"])
        self.assertIn('"CreateFrame",', cfg)
        self.assertIn('"QuestRunnerDB",', cfg)
        self.assertIn('C_Item = { fields = { "GetItemInfo" } },', cfg)
        self.assertIn('C_Map = { fields = { "GetMapInfo" } },', cfg)
        self.assertNotIn('"C_Item",', cfg)
        self.assertNotIn("not an identifier", cfg)

    def test_missing_reads_luachecks_output(self):
        out = "\n".join([
            "QuestRunner/Auto/TurnIn.lua:113:16: (W113) accessing undefined variable 'GetItemInfo'",
            "QuestRunner/Auto/TurnIn.lua:113:30: (W113) accessing undefined variable 'GetItemInfo'",
            "QuestRunner/Core/Hearth.lua:14:5: (W143) accessing undefined field 'GetItemCount' of global 'C_Item'",
            "QuestRunner/UI/Report.lua:3:1: (W113) accessing undefined variable 'QuestRunnerReportFrame'",
            "Total: 3 warnings / 0 errors in 2 files",
        ])
        self.assertEqual(check_api.missing(out), {
            "GetItemInfo": ["QuestRunner/Auto/TurnIn.lua:113"],
            "C_Item.GetItemCount": ["QuestRunner/Core/Hearth.lua:14"],
        })

    def test_addon_globals_come_from_luacheckrc(self):
        self.assertIn("QuestRunnerDB", check_api.addon_globals())
        self.assertIn("SlashCmdList", check_api.addon_globals())


class Translations(unittest.TestCase):
    def test_upload_text_drops_the_context(self):
        self.assertEqual(translations.upload_text(["no route.", "%ds [silver]"]),
                         'L["no route."] = "no route."\nL["%ds [silver]"] = "%ds"\n')

    def test_parse_export_keeps_real_translations_of_known_keys(self):
        export = "\n".join([
            'L["no route."] = "keine Route."',
            'L["%ds [silver]"] = "%ds"',          # same as the English: nothing to keep
            'L["gone from the code"] = "weg"',
            'L["empty"] = ""',
            'L["a \\"quote\\""] = "ein \\"Zitat\\""',
            '-- L["commented"] = "x"',
            'L["not a string"] = true',
        ])
        known = {"no route.", "%ds [silver]", "empty", 'a \\"quote\\"', "commented", "not a string"}
        self.assertEqual(translations.parse_export(export, known),
                         [("no route.", "keine Route."), ('a \\"quote\\"', 'ein \\"Zitat\\"')])

    def test_locale_file(self):
        text = translations.locale_file("deDE", [("no route.", "keine Route.")])
        self.assertIn('local L = ns.NewLocale("deDE")', text)
        self.assertTrue(text.endswith('L["no route."] = "keine Route."\n'))

    def test_toc_lists_exactly_the_translated_locales_after_english(self):
        toc = "Core\\Init.lua\nLocales\\Locale.lua\nLocales\\enUS.lua\nLocales\\ruRU.lua\nData\\Flights.lua\n"
        self.assertEqual(translations.toc_with(toc, {"frFR", "deDE"}),
                         "Core\\Init.lua\nLocales\\Locale.lua\nLocales\\enUS.lua\nLocales\\deDE.lua\n"
                         "Locales\\frFR.lua\nData\\Flights.lua\n")
        self.assertEqual(translations.toc_with(toc, set()),
                         "Core\\Init.lua\nLocales\\Locale.lua\nLocales\\enUS.lua\nData\\Flights.lua\n")

    def test_fetch_writes_files_and_the_toc(self):
        with tempfile.TemporaryDirectory() as tmp:
            locales = pathlib.Path(tmp)
            (locales / "enUS.lua").write_text('L["no route."] = true\nL["tracker"] = true\n', encoding="utf-8")
            toc = locales / "QuestRunner.toc"
            toc.write_text("Locales\\Locale.lua\nLocales\\enUS.lua\nLocales\\ruRU.lua\n", encoding="utf-8")
            (locales / "ruRU.lua").write_text(translations.GENERATED + " old", encoding="utf-8")
            (locales / "frFR.lua").write_text("-- made by hand", encoding="utf-8")

            def reply(path, token, data=None, content_type=None):
                return 'L["no route."] = "keine Route."\n' if "lang=deDE" in path else ""

            with mock.patch.dict("os.environ", ENV), \
                    mock.patch.object(translations, "LOCALES", locales), \
                    mock.patch.object(translations, "ENUS", locales / "enUS.lua"), \
                    mock.patch.object(translations, "TOC", toc), \
                    mock.patch.object(translations, "call", side_effect=reply) as call, \
                    mock.patch("builtins.print"):
                translations.fetch("t", dry_run=False)
            self.assertEqual(call.call_count, len(translations.LANGUAGES))
            self.assertTrue(call.call_args_list[0].args[0].startswith("/projects/42/localization/export?lang="))
            self.assertIn("unlocalized=Ignore", call.call_args_list[0].args[0])
            self.assertIn('L["no route."] = "keine Route."', (locales / "deDE.lua").read_text(encoding="utf-8"))
            self.assertFalse((locales / "ruRU.lua").exists(), "a language with nothing translated has no file")
            self.assertEqual((locales / "frFR.lua").read_text(encoding="utf-8"), "-- made by hand",
                             "a translation made by hand is left alone")
            self.assertEqual(toc.read_text(encoding="utf-8"),
                             "Locales\\Locale.lua\nLocales\\enUS.lua\nLocales\\deDE.lua\nLocales\\frFR.lua\n")

    def test_upload_sends_the_english_texts(self):
        with tempfile.TemporaryDirectory() as tmp:
            enus = pathlib.Path(tmp) / "enUS.lua"
            enus.write_text('L["no route."] = true\n', encoding="utf-8")
            with mock.patch.dict("os.environ", ENV), mock.patch.object(translations, "ENUS", enus), \
                    mock.patch.object(translations, "call", return_value="") as call, mock.patch("builtins.print"):
                translations.upload("t", dry_run=False)
        path = call.call_args.args[0]
        body = call.call_args.kwargs["data"].decode("utf-8")
        self.assertEqual(path, "/projects/42/localization/import")
        self.assertTrue(call.call_args.kwargs["content_type"].startswith("multipart/form-data; boundary="))
        self.assertIn('name="metadata"\r\n\r\n' + json.dumps(
            {"language": "enUS", "formatType": "TableAdditions", "missing-phrase-handling": "DoNothing"}), body)
        self.assertIn('name="localizations"\r\n\r\nL["no route."] = "no route."\n', body)

    def test_call_stops_on_an_error_reply(self):
        class Reply:
            def __init__(self, text):
                self.text = text

            def read(self):
                return self.text.encode("utf-8")

            def __enter__(self):
                return self

            def __exit__(self, *a):
                return False

        with mock.patch("urllib.request.urlopen", return_value=Reply('{"errorCode": 1, "errorMessage": "no"}')):
            with self.assertRaises(SystemExit):
                translations.call("/projects/42/localization/export?lang=deDE", "t")
        with mock.patch("urllib.request.urlopen", return_value=Reply('L["a"] = "b"\n')):
            self.assertEqual(translations.call("/x", "t"), 'L["a"] = "b"\n')


if __name__ == "__main__":
    unittest.main()
