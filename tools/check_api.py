#!/usr/bin/env python3
"""Fails on a global or C_* function the addon reads that WoW Forever's client lacks
(tests/forever_api.txt, make api), less tests/api_fallbacks.txt. Skipped until the list exists.
Needs luacheck. Usage: python3 tools/check_api.py
"""
import os
import re
import shutil
import subprocess
import sys

from paths import ADDON, REPO

API = REPO / "tests" / "forever_api.txt"
FALLBACKS = REPO / "tests" / "api_fallbacks.txt"
CONFIG = REPO / "build" / "api.luacheckrc"
# Other addons' globals QuestRunner reads: the optional integrations are only in a capture taken
# with them loaded, and are never the client's to provide.
OTHER_ADDONS = ["Questie", "QuestieLoader", "GetLibQuestieDB", "LibQuestieDB", "LibStub", "TomTom",
                "OpenMapAPI", "OpenMapCharDB", "ShortestPathForever"]
IDENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
WARNING = re.compile(r"^(?P<file>[^:]+):(?P<line>\d+):\d+: \(W1[14]3\) accessing undefined "
                     r"(?:variable '(?P<var>[^']+)'|field '(?P<field>[^']+)' of global '(?P<of>[^']+)')")


def read_list(path):
    """Names in a list file: one per line, the first word; # starts a comment."""
    out = set()
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.split("#", 1)[0].strip()
        if line:
            out.add(line.split()[0])
    return out


def addon_globals():
    """The `globals = { ... }` names in .luacheckrc: what the addon may set (and so read)."""
    text = (REPO / ".luacheckrc").read_text(encoding="utf-8")
    m = re.search(r"^globals\s*=\s*\{(.*?)^\}", text, re.S | re.M)
    return re.findall(r'"([^"]+)"', m.group(1)) if m else []


def luacheck_excludes():
    """The `exclude_files` of .luacheckrc, which --config replaces."""
    text = (REPO / ".luacheckrc").read_text(encoding="utf-8")
    m = re.search(r"^exclude_files\s*=\s*\{(.*?)^\}", text, re.S | re.M)
    return re.findall(r'"([^"]+)"', m.group(1)) if m else []


def config(names, extra):
    """A luacheck config where only `names` (and `extra`) exist; C_X.F names become fields of C_X."""
    plain, fields = set(extra), {}
    for n in names:
        ns, dot, fn = n.partition(".")
        if dot:
            if IDENT.match(ns) and IDENT.match(fn):
                fields.setdefault(ns, set()).add(fn)
        elif IDENT.match(n):
            plain.add(n)
    lines = ['std = "lua51"', "read_globals = {"]
    for n in sorted(plain - set(fields)):
        lines.append(f'    "{n}",')
    for ns in sorted(fields):
        listed = ", ".join(f'"{f}"' for f in sorted(fields[ns]))
        lines.append(f"    {ns} = {{ fields = {{ {listed} }} }},")
    lines.append("}")
    return "\n".join(lines) + "\n"


def missing(output):
    """{name: [file:line, ...]} from luacheck's plain output; C_X.F for a namespace's field."""
    found = {}
    for line in output.splitlines():
        m = WARNING.match(line.strip())
        if not m:
            continue
        name = m.group("var") or f"{m.group('of')}.{m.group('field')}"
        where = f"{m.group('file')}:{m.group('line')}"
        if where not in found.setdefault(name, []):
            found[name].append(where)
    return found


def main():
    if not API.exists():
        print("api: no tests/forever_api.txt yet (capture it in game: /qr apidump, then make api); skipped")
        return 0
    luacheck = shutil.which(os.environ.get("LUACHECK") or "luacheck")
    if not luacheck:
        print("api: luacheck is not installed (or set LUACHECK=path)")
        return 1
    names = read_list(API)
    fallbacks = read_list(FALLBACKS) if FALLBACKS.exists() else set()
    CONFIG.parent.mkdir(exist_ok=True)
    CONFIG.write_text(config(names, addon_globals() + OTHER_ADDONS), encoding="utf-8")
    exclude = [p + "*" for p in luacheck_excludes() if p.startswith("QuestRunner/")]
    result = subprocess.run(
        [luacheck, "--config", str(CONFIG), "--only", "113", "143", "--codes", "--formatter", "plain",
         "--no-color", "--exclude-files", *exclude, "--",
         str(ADDON.relative_to(REPO))],
        cwd=REPO, capture_output=True, text=True)
    if result.returncode > 1:  # 1 is "warnings found"; above that luacheck itself failed
        print(result.stdout + result.stderr)
        print("api: luacheck failed")
        return 1
    found = missing(result.stdout)
    problems = 0
    for name in sorted(found):
        if name in fallbacks:
            continue
        problems += 1
        where = ", ".join(found[name][:3]) + (" ..." if len(found[name]) > 3 else "")
        print(f"api: {name} isn't in WoW Forever's client ({where}). Use what the client has, or "
              "feature-detect it and list it in tests/api_fallbacks.txt with the reason.")
    for name in sorted(fallbacks):
        if name in names:
            print(f"api: {name} is in tests/api_fallbacks.txt but the client has it: take it off the list")
            problems += 1
        elif name not in found:
            print(f"api: {name} is in tests/api_fallbacks.txt but the addon no longer reads it: take it off the list")
            problems += 1
    print(f"api: {len(names)} client names, {len(fallbacks)} fallbacks, {problems} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
