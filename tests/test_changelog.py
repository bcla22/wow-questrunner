"""Tests for tools/changelog.py, the release notes writer. tools/run_tests.py runs them; on their
own: python3 -m unittest discover -s tests -p 'test_changelog.py' (from the repository root)."""
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tools"))
import changelog  # noqa: E402

REPO = "https://github.com/owner/repo"
SHA = "0123456789abcdef0123456789abcdef01234567"


class Parse(unittest.TestCase):
    def test_sections(self):
        self.assertEqual(changelog.parse(SHA, "feat: a")["section"], "feat")
        self.assertEqual(changelog.parse(SHA, "fix: a")["section"], "fix")
        self.assertEqual(changelog.parse(SHA, "perf: a")["section"], "perf")
        self.assertEqual(changelog.parse(SHA, "Feat: a")["section"], "feat")

    def test_left_out(self):
        for subject in ("docs: a", "chore: a", "ci: a", "refactor: a", "test: a",
                        "release: v1.2.0", "Fix the tracker", "feat:", "feat a", "WIP"):
            self.assertIsNone(changelog.parse(SHA, subject), subject)

    def test_scope_and_pr(self):
        e = changelog.parse(SHA, "feat(tracker): add a switch (#6)")
        self.assertEqual((e["scope"], e["desc"], e["pr"]), ("tracker", "add a switch", "6"))
        e = changelog.parse(SHA, "fix: count (#3) of things")
        self.assertEqual((e["scope"], e["desc"], e["pr"]), ("", "count (#3) of things", None))

    def test_breaking(self):
        e = changelog.parse(SHA, "feat(settings)!: rename alerts (#9)")
        self.assertEqual((e["section"], e["note"]), ("breaking", None))
        # Any type can break, through the footer too; the footer runs to a blank line or the next footer.
        e = changelog.parse(SHA, "refactor: move settings",
                            "Body.\n\nBREAKING CHANGE: alert settings\nreset to defaults\nRefs: #4\n\nMore.")
        self.assertEqual((e["section"], e["note"]), ("breaking", "alert settings reset to defaults"))
        e = changelog.parse(SHA, "chore!: drop old saved data", "BREAKING-CHANGE: reset")
        self.assertEqual((e["section"], e["note"]), ("breaking", "reset"))
        e = changelog.parse(SHA, "refactor: move settings", "BREAKING CHANGE:\nalert settings reset")
        self.assertEqual((e["section"], e["note"]), ("breaking", "alert settings reset"))


class Render(unittest.TestCase):
    def entries(self, *subjects):
        return [changelog.parse(SHA, s) for s in subjects]

    def test_sections_in_order(self):
        out = changelog.render(self.entries("perf: faster", "fix(map): b (#2)", "feat: a", "fix: c",
                                            "feat!: d (#5)"), REPO, REPO + "/compare/v1.0.0...v1.1.0")
        self.assertEqual(out, (
            "## Breaking changes\n\n"
            "- d ([#5](https://github.com/owner/repo/pull/5))\n\n"
            "## Features\n\n"
            "- a ([0123456](https://github.com/owner/repo/commit/" + SHA + "))\n\n"
            "## Fixes\n\n"
            "- **map:** b ([#2](https://github.com/owner/repo/pull/2))\n"
            "- c ([0123456](https://github.com/owner/repo/commit/" + SHA + "))\n\n"
            "## Performance\n\n"
            "- faster ([0123456](https://github.com/owner/repo/commit/" + SHA + "))\n\n"
            "**Full Changelog**: https://github.com/owner/repo/compare/v1.0.0...v1.1.0\n"))

    def test_breaking_note(self):
        e = changelog.parse(SHA, "fix!: x (#1)", "BREAKING CHANGE: settings reset")
        self.assertIn("- x ([#1](https://github.com/owner/repo/pull/1)) — settings reset\n",
                      changelog.render([e], REPO, "link"))

    def test_nothing(self):
        self.assertEqual(changelog.render([], REPO, "link"),
                         changelog.NOTHING + "\n\n**Full Changelog**: link\n")


class FromGit(unittest.TestCase):
    """notes() against a throwaway repository."""

    def setUp(self):
        # No outside git state (a hook's GIT_INDEX_FILE, the user's config) and no Actions repo.
        env = mock.patch.dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
        env.start()
        self.addCleanup(env.stop)
        for var in [v for v in os.environ if v.startswith("GIT_") and not v.startswith("GIT_CONFIG")]:
            del os.environ[var]
        os.environ.pop("GITHUB_REPOSITORY", None)
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = self.tmp.name
        self.git("init", "-q", "-b", "main")
        self.git("remote", "add", "origin", "git@github.com:owner/repo.git")

    def git(self, *args):
        return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", *args],
                              cwd=self.dir, check=True, capture_output=True, text=True).stdout

    def commit(self, message):
        self.git("commit", "-q", "--allow-empty", "-m", message)

    def notes(self, version=None):
        return changelog.notes(version, cwd=self.dir)

    def test_first_release(self):
        self.commit("feat: first")
        self.commit("release: v1.0.0")
        out = self.notes("1.0.0")
        self.assertIn("## Features\n\n- first (", out)
        self.assertTrue(out.endswith("**Full Changelog**: https://github.com/owner/repo/commits/v1.0.0\n"))

    def test_since_last_tag(self):
        self.commit("feat: old")
        self.git("tag", "v1.0.0")
        self.commit("fix(tracker): new (#7)")
        self.commit("docs: guide")
        self.commit("feat: shiny\n\nBREAKING CHANGE: reset")
        self.git("checkout", "-q", "-b", "side")
        self.commit("perf: quick (#8)")
        self.git("checkout", "-q", "main")
        self.git("merge", "-q", "--no-ff", "-m", "Merge branch 'side'", "side")
        self.commit("release: v1.1.0")
        out = self.notes("1.1.0")
        self.assertNotIn("old", out)
        self.assertNotIn("guide", out)
        self.assertNotIn("Merge", out)
        self.assertIn("## Breaking changes\n\n- shiny (", out)
        self.assertIn(") — reset\n", out)
        self.assertIn("- **tracker:** new ([#7](https://github.com/owner/repo/pull/7))", out)
        self.assertIn("- quick ([#8](https://github.com/owner/repo/pull/8))", out)
        self.assertTrue(out.endswith("compare/v1.0.0...v1.1.0\n"))

    def test_preview(self):
        # No version yet: the link ends at HEAD's commit.
        self.commit("feat: old")
        self.git("tag", "v1.0.0")
        self.commit("chore: tidy")
        head = self.git("rev-parse", "HEAD").strip()
        out = self.notes()
        self.assertEqual(out, changelog.NOTHING + "\n\n**Full Changelog**: "
                         f"https://github.com/owner/repo/compare/v1.0.0...{head}\n")

    def test_a_tagged_release(self):
        # Notes for a release that is already tagged, as when HEAD is the release commit.
        self.commit("feat: old")
        self.git("tag", "v1.0.0")
        self.commit("fix: new")
        self.git("tag", "v1.0.1")
        out = self.notes("1.0.1")
        self.assertIn("## Fixes\n\n- new (", out)
        self.assertNotIn("old", out)
        self.assertTrue(out.endswith("compare/v1.0.0...v1.0.1\n"), out)

    def test_no_origin(self):
        self.git("remote", "remove", "origin")
        with self.assertRaises(SystemExit) as cm:
            changelog.repo_url(self.dir)
        self.assertIn("--repo", str(cm.exception.code))

    def test_repo_from_actions(self):
        env = {"GITHUB_REPOSITORY": "someone/fork", "GITHUB_SERVER_URL": "https://github.com"}
        with mock.patch.dict(os.environ, env):
            self.assertEqual(changelog.repo_url(self.dir), "https://github.com/someone/fork")


if __name__ == "__main__":
    unittest.main()
