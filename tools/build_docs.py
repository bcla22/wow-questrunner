#!/usr/bin/env python3
"""Keeps docs/ honest.

- Writes the settings tables in docs/settings-reference.md from QuestRunner/Core/Settings.lua,
  between the `<!-- BEGIN GENERATED: settings -->` and `<!-- END GENERATED -->` markers. The text
  around the markers is hand-written and kept.
- Checks every relative link and image in README.md and docs/*.md: the file must exist, and a
  `#anchor` must match a heading in the target Markdown file.

Needs the `lupa` package (pip install lupa).
Usage: python3 tools/build_docs.py           regenerate, then check links
       python3 tools/build_docs.py --check   change nothing; exit 1 if stale or a link is broken
"""
import argparse
import pathlib
import re
import sys

from paths import ADDON, REPO

DOCS = REPO / "docs"
REFERENCE = DOCS / "settings-reference.md"
BEGIN = "<!-- BEGIN GENERATED: settings -->"
END = "<!-- END GENERATED -->"


# Settings reference ---------------------------------------------------------------------------

def load_settings():
    """Runs Core/Settings.lua with a stub namespace and returns its pages as plain Python data."""
    try:
        from lupa import lua51
    except ImportError:
        sys.exit("lupa is not installed: pip install lupa")
    rt = lua51.LuaRuntime(unpack_returned_tuples=True)
    load = rt.eval("""function(src)
        local ns = { L = setmetatable({}, { __index = function(_, k) return k end }) } -- English
        assert(loadstring(src, "@Core/Settings.lua"))("QuestRunner", ns)
        return ns.Settings
    end""")
    S = load((ADDON / "Core/Settings.lua").read_text(encoding="utf-8"))

    def lst(t):
        return [t[i] for i in range(1, len(t) + 1)] if t is not None else []

    pages = []
    for p in lst(S.pages):
        page = {"key": p.key, "name": p.name, "desc": p.desc, "sections": []}
        for sec in lst(p.sections):
            defs = []
            for d in lst(sec.defs):
                defs.append({
                    "key": d.key, "type": d.type, "default": d.default, "label": d.label,
                    "tip": d.tip, "parent": d.parent, "min": d.min, "max": d.max, "step": d.step,
                    "choices": [(c.value, c.label) for c in lst(d.choices)],
                })
            page["sections"].append({"name": sec.name, "empty": sec.empty, "defs": defs})
        pages.append(page)
    return pages


def fmt_num(v):
    return ("%g" % v) if isinstance(v, float) else str(v)


def cell(text):
    return (text or "").replace("|", "\\|").replace("\n", " ")


def render_reference(pages):
    by_key = {d["key"]: d for p in pages for s in p["sections"] for d in s["defs"]}

    def parent_note(key):
        parent = by_key[key]
        state = "is on" if parent["type"] == "bool" else "is not `off`"
        return f"*Used only while \"{cell(parent['label'])}\" {state}.*"

    out = []
    for p in pages:
        out.append(f"## {p['name']}")
        out.append("")
        out.append(f"{p['desc']} In game: `/qr config {p['key']}`.")
        for s in p["sections"]:
            out.append("")
            out.append(f"### {p['name']}: {s['name']}")
            out.append("")
            if not s["defs"]:
                out.append(f"*{s['empty']}*")
                continue
            out.append("| Setting | Key | Default | Values | What it does |")
            out.append("|---|---|---|---|---|")
            for d in s["defs"]:
                if d["type"] == "bool":
                    default = "on" if d["default"] else "off"
                    values = "on, off"
                elif d["type"] == "number":
                    default = fmt_num(d["default"])
                    values = f"{fmt_num(d['min'])} to {fmt_num(d['max'])}, steps of {fmt_num(d['step'])}"
                else:
                    default = f"`{d['default']}`"
                    values = "<br>".join(f"`{v}`: {cell(lbl)}" for v, lbl in d["choices"])
                what = " ".join(x for x in (cell(d["tip"]), d["parent"] and parent_note(d["parent"])) if x)
                out.append(f"| {cell(d['label'])} | `{d['key']}` | {default} | {values} | {what} |")
        out.append("")
    return "\n".join(out).rstrip() + "\n"


def updated_reference(text, pages):
    start, end = text.find(BEGIN), text.find(END)
    if start < 0 or end < start:
        sys.exit(f"{REFERENCE.relative_to(REPO)}: the {BEGIN} / {END} markers are missing")
    return text[:start + len(BEGIN)] + "\n\n" + render_reference(pages) + "\n" + text[end:]


# Link check -----------------------------------------------------------------------------------

LINK = re.compile(r"!?\[[^\]]*\]\(\s*<?([^)\s>]+)>?(?:\s+\"[^\"]*\")?\s*\)")
HTML_REF = re.compile(r"""<(?:img|a)\b[^>]*?\b(?:src|href)=["']([^"']+)["']""", re.I)
FENCE = re.compile(r"^\s*(```|~~~)")


def strip_code(text, inline=True):
    """Text with fenced code blocks (and inline code, unless inline=False) blanked out, so
    examples aren't checked."""
    lines, fenced = [], False
    for line in text.splitlines():
        if FENCE.match(line):
            fenced = not fenced
            lines.append("")
            continue
        lines.append("" if fenced else (re.sub(r"`[^`]*`", "", line) if inline else line))
    return "\n".join(lines)


def slug(heading):
    """GitHub's heading anchor: lowercase, punctuation dropped, spaces become hyphens."""
    h = re.sub(r"`([^`]*)`", r"\1", heading.strip())
    h = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", h)
    h = h.lower()
    h = re.sub(r"[^\w\- ]", "", h)
    return h.replace(" ", "-")


def anchors(path, cache={}):
    if path not in cache:
        seen, found = {}, set()
        for line in strip_code(path.read_text(encoding="utf-8"), inline=False).splitlines():
            m = re.match(r"^#{1,6}\s+(.*?)\s*#*\s*$", line)
            if not m:
                continue
            s = slug(m.group(1))
            n = seen.get(s, 0)
            seen[s] = n + 1
            found.add(s if n == 0 else f"{s}-{n}")
        cache[path] = found
    return cache[path]


def check_links(files):
    problems = []
    for f in files:
        body = strip_code(f.read_text(encoding="utf-8"))
        for target in LINK.findall(body) + HTML_REF.findall(body):
            if re.match(r"^[a-z][a-z0-9+.-]*:", target, re.I):  # http:, https:, mailto:
                continue
            file_part, _, anchor = target.partition("#")
            dest = (f.parent / file_part).resolve() if file_part else f
            where = f"{f.relative_to(REPO)}: {target}"
            if not dest.exists():
                problems.append(f"{where} (no such file)")
            elif anchor and dest.suffix == ".md" and anchor not in anchors(dest):
                problems.append(f"{where} (no heading for #{anchor})")
    return problems


def doc_files():
    return [REPO / "README.md"] + sorted(DOCS.glob("*.md"))


def check_summary():
    """docs/SUMMARY.md is the site's table of contents: a page it leaves out isn't published."""
    listed = set(LINK.findall((DOCS / "SUMMARY.md").read_text(encoding="utf-8")))
    return [f"docs/SUMMARY.md: {p.name} is not listed"
            for p in sorted(DOCS.glob("*.md")) if p.name != "SUMMARY.md" and p.name not in listed]


def check(pages):
    """Problems as a list of strings; empty when the docs are current and every link resolves."""
    problems = []
    text = REFERENCE.read_text(encoding="utf-8")
    if updated_reference(text, pages) != text:
        problems.append(f"{REFERENCE.relative_to(REPO)} is out of date with Core/Settings.lua: run make docs")
    return problems + check_links(doc_files()) + check_summary()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true", help="change nothing; exit 1 if anything is stale or broken")
    args = ap.parse_args()
    pages = load_settings()
    if not args.check:
        text = REFERENCE.read_text(encoding="utf-8")
        new = updated_reference(text, pages)
        if new != text:
            REFERENCE.write_text(new, encoding="utf-8")
            print(f"wrote {REFERENCE.relative_to(REPO)}")
    sys.exit(1 if report(pages) else 0)


def report(pages=None):
    """Prints the problems and a summary line; returns the number of problems."""
    pages = pages or load_settings()
    problems = check(pages)
    for p in problems:
        print("DOCS:", p)
    n = sum(len(s["defs"]) for p in pages for s in p["sections"])
    print(f"docs: {len(doc_files())} files, {n} settings, {len(problems)} problems")
    return len(problems)


if __name__ == "__main__":
    main()
