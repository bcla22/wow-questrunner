"""Tests for tools/curseforge.py, the CurseForge uploader. Nothing here talks to CurseForge.
tools/run_tests.py runs them; on their own:
python3 -m unittest discover -s tests -p 'test_curseforge.py' (from the repository root)."""
import json
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tools"))
import curseforge  # noqa: E402

ENV = {"CURSEFORGE_API_TOKEN": "t", "CURSEFORGE_PROJECT_ID": "42", "CURSEFORGE_GAME_VERSIONS": "101, 102"}


class GameVersionIds(unittest.TestCase):
    def test_ids(self):
        self.assertEqual(curseforge.game_version_ids("17053"), [17053])
        self.assertEqual(curseforge.game_version_ids(" 101, 102 ,"), [101, 102])

    def test_refuses_names_and_empty(self):
        for value in ("1.60.1", "101,WoW Forever", " , "):
            with self.assertRaises(SystemExit, msg=value):
                curseforge.game_version_ids(value)


class Upload(unittest.TestCase):
    def test_multipart(self):
        body, ctype = curseforge.multipart([("metadata", '{"a": 1}', "application/json", None),
                                            ("file", b"PK\x03\x04zip", "application/zip", "QuestRunner-1.2.0.zip")])
        boundary = ctype.split("boundary=", 1)[1]
        self.assertTrue(ctype.startswith("multipart/form-data; "))
        parts = body.split(f"--{boundary}".encode())
        self.assertEqual(parts[0], b"")
        self.assertEqual(parts[-1], b"--\r\n")
        self.assertIn(b'name="metadata"', parts[1])
        self.assertEqual(json.loads(parts[1].split(b"\r\n\r\n", 1)[1].rstrip(b"\r\n")), {"a": 1})
        self.assertIn(b'name="file"; filename="QuestRunner-1.2.0.zip"', parts[2])
        self.assertTrue(parts[2].endswith(b"\r\n\r\nPK\x03\x04zip\r\n"))

    def run_main(self, tmp, changelog="## Fixes\n- b\n", env=ENV):
        zip_path = pathlib.Path(tmp, "QuestRunner-1.2.0.zip")
        zip_path.write_bytes(b"PK")
        notes = pathlib.Path(tmp, "notes.md")
        notes.write_text(changelog, encoding="utf-8")
        with mock.patch.dict("os.environ", env), \
                mock.patch.object(curseforge, "request", return_value={"id": 7}) as req, \
                mock.patch("sys.stdout"):
            curseforge.main([str(zip_path), "--name", "QuestRunner 1.2.0", "--changelog", str(notes)])
        return req

    def test_main_uploads(self):
        with tempfile.TemporaryDirectory() as tmp:
            req = self.run_main(tmp)
        req.assert_called_once()
        self.assertEqual(req.call_args.args, ("/projects/42/upload-file", "t"))
        body = req.call_args.kwargs["data"]
        meta = json.loads(body.split(b"\r\n\r\n", 1)[1].split(b"\r\n--", 1)[0])
        self.assertEqual(meta, {"displayName": "QuestRunner 1.2.0", "changelog": "## Fixes\n- b",
                                "changelogType": "markdown", "gameVersions": [101, 102],
                                "releaseType": "release", "isMarkedForManualRelease": False,
                                "relations": {"projects": [
                                    {"slug": "questie", "type": "requiredDependency"},
                                    {"slug": "questiedb", "type": "requiredDependency"},
                                    {"slug": "shortest-path-forever", "type": "optionalDependency"}]}})

    def test_main_refuses_empty_changelog(self):
        with tempfile.TemporaryDirectory() as tmp, self.assertRaises(SystemExit):
            self.run_main(tmp, changelog="\n")

    def test_main_refuses_missing_settings(self):
        for key in ENV:
            with tempfile.TemporaryDirectory() as tmp, self.assertRaises(SystemExit, msg=key):
                self.run_main(tmp, env={**ENV, key: ""})

    def test_main_refuses_missing_file(self):
        with mock.patch.dict("os.environ", ENV), mock.patch.object(curseforge, "request") as req:
            with self.assertRaises(SystemExit):
                curseforge.main(["missing.zip", "--name", "QuestRunner 1.2.0", "--changelog", "n.md"])
            req.assert_not_called()


if __name__ == "__main__":
    unittest.main()
