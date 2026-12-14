#!/usr/bin/env python3
"""Release notes for QuestRunner, written from the Conventional Commits since the last release.

  python3 tools/changelog.py                  # preview: the commits since the last vX.Y.Z tag
  python3 tools/changelog.py --version 1.2.0  # the notes for releasing 1.2.0 (what CI runs)

Only changes players notice are listed, newest first, under these headings (an empty one is left
out):

  Breaking changes   any type marked with `!` (`feat!: ...`) or a `BREAKING CHANGE:` footer
  Features           feat
  Fixes              fix
  Performance        perf

docs, chore, ci, refactor, test, release and messages that don't follow the format are left out;
the "Full Changelog" link at the bottom shows every commit, under a link to the documentation site. A subject ending in "(#N)", as a
squash-merged pull request's does, links that pull request; any other links its commit.

The Release workflow puts this in the release PR's body, as a preview of the notes at the time the
PR is opened, and the Publish workflow writes them again on merge for the GitHub Release, so
anything merged in between is included. Only the standard library.
"""
import argparse
import os
import re
import subprocess
import sys

from paths import REPO

SECTIONS = (
    ("breaking", "Breaking changes"),
    ("feat", "Features"),
    ("fix", "Fixes"),
    ("perf", "Performance"),
)
NOTHING = "No new features or fixes in this release."
DOCS_URL = "https://bcla22.github.io/wow-questrunner/"

SUBJECT_RE = re.compile(r"^(?P<type>[A-Za-z]+)(?:\((?P<scope>[^()]*)\))?(?P<bang>!)?:\s*(?P<desc>\S.*)$")
PR_RE = re.compile(r"\s*\(#(\d+)\)$")
# The footer's text starts on its line or the next, and runs to a blank line or the next footer
# ("Token: ..." or "Token #...").
BREAKING_RE = re.compile(r"^BREAKING[ -]CHANGE:[ \t]*\n?(.+(?:\n(?![\w-]+(?:: | #)).+)*)", re.M)
GITHUB_RE = re.compile(r"github\.com[:/](?P<repo>[^/]+/[^/]+?)(?:\.git)?/?$")


def parse(sha, subject, body=""):
    """One commit -> {section, scope, desc, pr, sha, note}, or None if it doesn't go in the notes."""
    m = SUBJECT_RE.match(subject.strip())
    if not m:
        return None
    footer = BREAKING_RE.search(body or "")
    kind = m["type"].lower()
    if m["bang"] or footer:
        section = "breaking"
    elif kind in ("feat", "fix", "perf"):
        section = kind
    else:
        return None
    desc = m["desc"].strip()
    pr = PR_RE.search(desc)
    if pr:
        desc = desc[:pr.start()]
    return {
        "section": section,
        "scope": (m["scope"] or "").strip(),
        "desc": desc,
        "pr": pr and pr[1],
        "sha": sha,
        "note": footer and " ".join(footer[1].split()),
    }


def entry_line(e, repo):
    if e["pr"]:
        link = f"[#{e['pr']}]({repo}/pull/{e['pr']})"
    else:
        link = f"[{e['sha'][:7]}]({repo}/commit/{e['sha']})"
    scope = f"**{e['scope']}:** " if e["scope"] else ""
    note = f" — {e['note']}" if e["note"] else ""
    return f"- {scope}{e['desc']} ({link}){note}"


def render(entries, repo, full_changelog):
    """Markdown notes for parsed entries (newest first), ending with the docs and Full Changelog links."""
    blocks = [] if entries else [NOTHING]
    for key, title in SECTIONS:
        lines = [entry_line(e, repo) for e in entries if e["section"] == key]
        if lines:
            blocks.append(f"## {title}\n\n" + "\n".join(lines))
    blocks.append(f"**Documentation**: {DOCS_URL}")
    blocks.append(f"**Full Changelog**: {full_changelog}")
    return "\n\n".join(blocks) + "\n"


def git(*args, cwd=REPO, check=True):
    """git's output, stripped. With check=False, None if git fails."""
    r = subprocess.run(["git", *args], cwd=cwd, check=check, capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else None


def previous_tag(cwd=REPO):
    """The newest vX.Y.Z tag before HEAD (not on it), or None before the first release."""
    return git("describe", "--tags", "--abbrev=0", "--match", "v[0-9]*", "HEAD^", cwd=cwd, check=False)


def commits(since, cwd=REPO):
    """(sha, subject, body) for each non-merge commit after `since` up to HEAD, newest first."""
    rev = f"{since}..HEAD" if since else "HEAD"
    out = git("log", "--no-merges", "--format=%H%x00%s%x00%b%x1e", rev, cwd=cwd)
    for record in out.split("\x1e"):
        if record.strip():
            sha, subject, body = record.strip("\n").split("\x00", 2)
            yield sha, subject, body


def repo_url(cwd=REPO):
    """https://github.com/OWNER/REPO: from GitHub Actions' environment, else the origin remote."""
    if os.environ.get("GITHUB_REPOSITORY"):
        server = os.environ.get("GITHUB_SERVER_URL", "https://github.com")
        return f"{server}/{os.environ['GITHUB_REPOSITORY']}"
    m = GITHUB_RE.search(git("remote", "get-url", "origin", cwd=cwd, check=False) or "")
    if not m:
        sys.exit("the origin remote is not on GitHub: pass --repo https://github.com/OWNER/REPO")
    return f"https://github.com/{m['repo']}"


def notes(version=None, repo=None, cwd=REPO):
    """Notes for the commits since the last release. Without a version (a preview, before the
    release is tagged) the Full Changelog link ends at HEAD's commit instead of vX.Y.Z."""
    since = previous_tag(cwd)
    repo = repo or repo_url(cwd)
    entries = [e for e in (parse(*c) for c in commits(since, cwd)) if e]
    head = f"v{version}" if version else git("rev-parse", "HEAD", cwd=cwd)
    full = f"{repo}/compare/{since}...{head}" if since else f"{repo}/commits/{head}"
    return render(entries, repo, full)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--version", help="X.Y.Z being released (default: a preview, linking to HEAD)")
    ap.add_argument("--repo", help="https://github.com/OWNER/REPO for links (default: GITHUB_REPOSITORY or origin)")
    args = ap.parse_args(argv)
    sys.stdout.write(notes(args.version, args.repo))


if __name__ == "__main__":
    main()
