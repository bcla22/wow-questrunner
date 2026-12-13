#!/usr/bin/env python3
"""Writes tests/forever_api.txt, the names WoW Forever's client has, from an in-game capture.

In game, `/qr apidump` saves the name of every global and of every function in a C_* namespace
to QuestRunnerDB.apiDump. After a /reload or logging out, the game writes it to
WTF/Account/<account>/SavedVariables/QuestRunner.lua; this script reads it from there (or from
--from) and writes one name per line. tools/check_api.py then checks every global QuestRunner
reads against that list. Run `/qr apidump clear` in game afterwards: the list is large.

Needs the `lupa` package (pip install lupa), to read the SavedVariables file.
Usage: python3 tools/build_api.py [--from path/to/QuestRunner.lua]   (make api)
"""
import argparse
import pathlib
import sys

from paths import REPO, WOW

OUT = REPO / "tests" / "forever_api.txt"


def find_saved():
    """The newest QuestRunner SavedVariables file under the game's WTF folder that has a capture."""
    found = sorted(WOW.glob("WTF/Account/*/SavedVariables/QuestRunner.lua"),
                   key=lambda p: p.stat().st_mtime, reverse=True)
    for path in found:
        if "apiDump" in path.read_text(encoding="utf-8", errors="replace"):
            return path
    sys.exit(f"no capture in {WOW / 'WTF/Account/*/SavedVariables/QuestRunner.lua'}: run /qr apidump in game, "
             "then /reload or log out, and try again (or give --from)")


def read_dump(text):
    """apiDump from a SavedVariables file's text: (client, build, interface, [names])."""
    from lupa import LuaRuntime  # only this script needs it

    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(text)
    db = lua.globals().QuestRunnerDB
    dump = db and db.apiDump
    if not dump or not dump.names:
        sys.exit("the file has no QuestRunnerDB.apiDump: run /qr apidump in game first")
    names = sorted({n for n in str(dump.names).split("\n") if n})
    return str(dump.client), str(dump.build), str(dump.interface), names


def render(client, build, interface, names):
    head = [
        "# The names WoW Forever's client has: every global, and every function in a C_* namespace",
        f"# (as C_Name.Function). Captured in game with /qr apidump on client {client} (build {build}),",
        f"# interface {interface}; written by tools/build_api.py (make api). tools/check_api.py checks the",
        "# globals QuestRunner reads against it. Recapture after a client update.",
    ]
    return "\n".join(head + names) + "\n"


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--from", dest="source", help="the QuestRunner.lua SavedVariables file to read")
    args = ap.parse_args(argv)
    path = pathlib.Path(args.source) if args.source else find_saved()
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError as e:
        sys.exit(f"can't read {path}: {e.strerror}")
    client, build, interface, names = read_dump(text)
    OUT.write_text(render(client, build, interface, names), encoding="utf-8")
    print(f"wrote {OUT.relative_to(REPO)}: {len(names)} names from client {client} (build {build}). "
          "Run /qr apidump clear in game to drop the saved list.")


if __name__ == "__main__":
    main()
