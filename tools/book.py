#!/usr/bin/env python3
"""The documentation site: an mdBook preprocessor and a link check of the built pages.

docs/ is written to be read on GitHub, so it links to code outside docs/ and to README.md. The
preprocessor points those links at GitHub and at the book's index page; the files don't change.
BOOK_REF is the branch, tag or commit the GitHub links name (default: main).

Usage: python3 tools/book.py preprocess   run by mdBook (book.toml)
       python3 tools/book.py check        every internal link and anchor in build/book resolves
"""
import json
import os
import pathlib
import posixpath
import re
import sys
from html.parser import HTMLParser
from urllib.parse import unquote, urlsplit

from paths import REPO

DOCS = "docs"
BOOK = REPO / "build" / "book"
GITHUB = "https://github.com/bcla22/wow-questrunner"

# A code span (left alone), or the start of a link or image target.
TARGET = re.compile(r"""(`[^`]*`)|(\]\(\s*<?|<(?:a|img)\b[^>]*?\b(?:href|src)=["'])([^)\s>"']+)""")
FENCE = re.compile(r"^\s*(```|~~~)")


def rewrite_target(target, page_dir, ref):
    """The target to use in the book for `target`, written in a page in docs/<page_dir>."""
    if target.startswith("#") or re.match(r"^[a-z][a-z0-9+.-]*:", target, re.I):
        return target
    path, sep, anchor = target.partition("#")
    full = posixpath.normpath(posixpath.join(DOCS, page_dir, path))
    # SUMMARY.md is the table of contents, not a page of the book.
    if not full.startswith(DOCS + "/") or full == f"{DOCS}/SUMMARY.md":
        kind = "tree" if (REPO / full).is_dir() else "blob"
        return f"{GITHUB}/{kind}/{ref}/{'' if full == '.' else full}{sep}{anchor}"
    if posixpath.basename(path) == "README.md":
        path = path[:-len("README.md")] + "index.md"
    return path + sep + anchor


def rewrite(text, page_dir, ref):
    def sub(m):
        return m.group(1) or m.group(2) + rewrite_target(m.group(3), page_dir, ref)

    lines, fenced = [], False
    for line in text.split("\n"):
        if FENCE.match(line):
            fenced = not fenced
        elif not fenced:
            line = TARGET.sub(sub, line)
        lines.append(line)
    return "\n".join(lines)


def walk(items, ref):
    for item in items:
        chapter = item.get("Chapter") if isinstance(item, dict) else None
        if chapter:
            page_dir = posixpath.dirname(chapter.get("path") or "")
            chapter["content"] = rewrite(chapter["content"], page_dir, ref)
            walk(chapter["sub_items"], ref)


def preprocess():
    _, book = json.load(sys.stdin)
    walk(book["items"], os.environ.get("BOOK_REF") or "main")
    json.dump(book, sys.stdout)


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.ids, self.links = set(), []
        self.feed(path.read_text(encoding="utf-8"))

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if attrs.get("id"):
            self.ids.add(attrs["id"])
        link = attrs.get("href") if tag in ("a", "link") else attrs.get("src")
        if link:
            self.links.append(link)


def check(book=BOOK):
    """Problems as a list of strings, and the number of pages checked."""
    # 404.html resolves its links against site-url, so they only work on the server.
    pages = {p.resolve(): Page(p) for p in sorted(book.rglob("*.html")) if p.name != "404.html"}
    problems = []
    for path, page in pages.items():
        for link in page.links:
            url = urlsplit(link)
            if url.scheme or url.netloc:
                continue
            dest = (path.parent / unquote(url.path)).resolve() if url.path else path
            where = f"{path.relative_to(book.resolve())}: {link}"
            if not dest.exists():
                problems.append(f"{where} (no such file)")
            elif url.fragment and dest in pages and unquote(url.fragment) not in pages[dest].ids:
                problems.append(f"{where} (no such anchor)")
    return problems, len(pages)


def main():
    args = sys.argv[1:]
    if args[:1] == ["preprocess"]:
        if args[1:2] != ["supports"]:
            preprocess()
    elif args == ["check"]:
        problems, count = check()
        for p in problems:
            print("BOOK:", p)
        print(f"book: {count} pages, {len(problems)} problems")
        sys.exit(1 if problems or not count else 0)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
