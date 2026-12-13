#!/usr/bin/env python3
"""Upload a release zip to CurseForge, through its upload API.

  python3 tools/curseforge.py QuestRunner-1.2.0.zip --name "QuestRunner 1.2.0" --changelog notes.md
  python3 tools/curseforge.py --list-versions forever   # find the game version id to upload under

The file is released as a "release" (not alpha/beta), named --name, with the changelog as
Markdown. It goes public as soon as CurseForge approves it, and carries the dependencies in
RELATIONS (a file uploaded through the API gets none unless the upload names them, and
CurseForge doesn't carry them over from the previous file). The token, project id and game
version ids come from the CURSEFORGE_API_TOKEN, CURSEFORGE_PROJECT_ID and
CURSEFORGE_GAME_VERSIONS environment variables: docs/releasing.md (CurseForge) says what each
is and where to get it.

The Publish workflow (.github/workflows/publish.yml) runs this after it creates the GitHub
Release, with that Release's zip, title and notes. Only the standard library.
"""
import argparse
import json
import os
import pathlib
import sys
import urllib.error
import urllib.request
import uuid

API = "https://wow.curseforge.com/api"
USER_AGENT = "wow-questrunner-release/1.0"
TIMEOUT = 120

# The CurseForge projects QuestRunner depends on, by slug (the name in the project's address,
# curseforge.com/wow/addons/<slug>). Keep in step with ## Dependencies / ## OptionalDeps in
# QuestRunner.toc and the requirements in docs/installation.md.
RELATIONS = [
    {"slug": "questie", "type": "requiredDependency"},
    {"slug": "questiedb", "type": "requiredDependency"},
    {"slug": "shortest-path-forever", "type": "optionalDependency"},
]


def send(path, token, data=None, content_type=None, accept=None):
    """One API call; returns the reply's text. Any error ends the script with its message."""
    headers = {"X-Api-Token": token, "User-Agent": USER_AGENT}
    if accept:
        headers["Accept"] = accept
    if content_type:
        headers["Content-Type"] = content_type
    req = urllib.request.Request(API + path, data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
            return resp.read().decode("utf-8")
    except (OSError, ValueError) as e:  # HTTP errors, no connection, a timeout, a reply that isn't text
        fail(req.get_method(), path, data, e)


def fail(method, path, data, e):
    if isinstance(e, urllib.error.HTTPError):
        detail = f"HTTP {e.code} {e.reason}: {e.read().decode('utf-8', 'replace').strip()[:500]}"
    elif isinstance(e, urllib.error.URLError):
        detail = str(e.reason)
    else:
        detail = str(e)
        if data:
            detail += " (the upload may have gone through: check the project's files before retrying)"
    sys.exit(f"CurseForge {method} {path.split('?')[0]} failed: {detail}")


def request(path, token, data=None, content_type=None):
    """One API call; returns the decoded JSON reply."""
    text = send(path, token, data, content_type, accept="application/json")
    try:
        return json.loads(text or "null")
    except ValueError as e:
        fail("POST" if data else "GET", path, data, e)


def game_version_ids(value):
    """CURSEFORGE_GAME_VERSIONS ("17053" or "17053,17054") -> [17053, ...]."""
    items = [v.strip() for v in value.split(",") if v.strip()]
    if not items or not all(v.isdigit() for v in items):
        sys.exit(f"CURSEFORGE_GAME_VERSIONS needs game version ids, got {value!r} (find them with --list-versions)")
    return [int(v) for v in items]


def multipart(fields):
    """(body bytes, content type) for multipart/form-data. fields: (name, value as str or bytes,
    content type or None, filename or None) each."""
    boundary = uuid.uuid4().hex
    parts = []
    for name, value, ctype, filename in fields:
        head = f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"'
        if filename:
            head += f'; filename="{filename}"'
        if ctype:
            head += f"\r\nContent-Type: {ctype}"
        parts += [(head + "\r\n\r\n").encode("utf-8"), value if isinstance(value, bytes) else value.encode("utf-8"),
                  b"\r\n"]
    parts.append(f"--{boundary}--\r\n".encode("utf-8"))
    return b"".join(parts), f"multipart/form-data; boundary={boundary}"


def need(name):
    value = os.environ.get(name, "").strip()
    if not value:
        sys.exit(f"{name} is not set (see docs/releasing.md, CurseForge)")
    return value


def project_id():
    value = need("CURSEFORGE_PROJECT_ID")
    if not value.isdigit():
        sys.exit("CURSEFORGE_PROJECT_ID must be the project's numeric id")
    return value


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("zip", nargs="?", type=pathlib.Path, help="the release zip to upload")
    ap.add_argument("--name", help='the file\'s name on CurseForge, such as "QuestRunner 1.2.0"')
    ap.add_argument("--changelog", type=pathlib.Path, help="Markdown file with the release notes")
    ap.add_argument("--list-versions", nargs="?", const="", metavar="TEXT",
                    help="list the game versions (and their ids) whose name or type contains TEXT, then stop")
    ap.add_argument("--dry-run", action="store_true", help="show what would be uploaded, upload nothing")
    args = ap.parse_args(argv)

    token = need("CURSEFORGE_API_TOKEN")

    if args.list_versions is not None:
        text = args.list_versions.lower()
        try:  # /game/version-types isn't in CurseForge's upload API docs: without it, show type ids
            types = {t["id"]: t["name"] for t in request("/game/version-types", token)}
        except SystemExit:
            types = {}
        for v in request("/game/versions", token):
            kind = types.get(v["gameVersionTypeID"]) or f"type {v['gameVersionTypeID']}"
            if text in f"{v['name']} {v['slug']} {kind}".lower():
                print(f"{v['id']:>6}  {v['name']:<20} {kind}")
        return

    if not (args.zip and args.name and args.changelog):
        ap.error("give the zip, --name and --changelog")
    try:
        payload = args.zip.read_bytes()
        changelog = args.changelog.read_text(encoding="utf-8").strip()
    except OSError as e:
        sys.exit(f"can't read {e.filename}: {e.strerror}")
    if not changelog:
        sys.exit(f"the changelog {args.changelog} is empty")

    project = project_id()
    meta = {
        "displayName": args.name,
        "changelog": changelog,
        "changelogType": "markdown",
        "gameVersions": game_version_ids(need("CURSEFORGE_GAME_VERSIONS")),
        "releaseType": "release",
        # Public as soon as CurseForge approves it: the API's side of the upload form's "make
        # public after approval" box. The docs give no default, so say it outright.
        "isMarkedForManualRelease": False,
        "relations": {"projects": RELATIONS},
    }

    if args.dry_run:
        print(f"would upload {args.zip} to project {project}:")
        print(json.dumps(meta, indent=2))
        return

    body, content_type = multipart([("metadata", json.dumps(meta), "application/json", None),
                                    ("file", payload, "application/zip", args.zip.name)])
    reply = request(f"/projects/{project}/upload-file", token, data=body, content_type=content_type)
    file_id = reply.get("id") if isinstance(reply, dict) else None
    if not file_id:
        sys.exit(f"CurseForge accepted the upload but returned no file id: {reply!r}")
    print(f"uploaded {args.name} to CurseForge project {project} (file id {file_id})")


if __name__ == "__main__":
    main()
