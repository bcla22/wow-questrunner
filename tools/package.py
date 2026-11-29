#!/usr/bin/env python3
"""Package QuestRunner for sharing: bump the version, check, zip, verify.

  python3 tools/package.py              # patch bump: 1.1.0 -> 1.1.1
  python3 tools/package.py --minor      # 1.1.0 -> 1.2.0
  python3 tools/package.py --major      # 1.1.0 -> 2.0.0
  python3 tools/package.py --set 1.4.2  # exact version
  python3 tools/package.py --current    # no bump: package the version already in the .toc
  python3 tools/package.py --dry-run    # show what would happen, change nothing
  python3 tools/package.py --out DIR    # where the zip goes (default: dist/)

Steps:
  1. Read the current version from QuestRunner.toc and work out the next one.
  2. Run tools/run_tests.py (syntax check, solver and Util tests, the end-to-end addon run in the
     mock client) if `lupa` is installed; stop on failure.
     Without lupa the checks are skipped with a warning (--require-tests makes that an error).
  3. Write the new version into QuestRunner.toc.
  4. Zip QuestRunner-X.Y.Z.zip with the QuestRunner/ folder (plus the repository's LICENSE copied
     into it) as its only top-level entry, the layout CurseForge and manual installs both expect.
  5. Re-open the zip and check every file QuestRunner.toc lists, LICENSE and NOTICE.md are in it.
If anything fails after step 3, the old version is written back.

Only the Python standard library is needed (plus `lupa` for the checks).
"""
import argparse
import pathlib
import re
import subprocess
import sys
import zipfile

from paths import ADDON, DIST, REPO

SHIPPED = (ADDON,)                                   # addon folders that go in the zip
TOCS = [ADDON / "QuestRunner.toc"]
LICENSE = REPO / "LICENSE"                   # GPLv3 text, shipped inside QuestRunner/
LICENSE_ARC = "QuestRunner/LICENSE"
NOTICE_ARC = "QuestRunner/NOTICE.md"         # third-party licenses; must ship with the addon

# Left out of the package: hidden files and OS/editor leftovers.
SKIP_FILES = {"Thumbs.db", ".DS_Store"}
SKIP_SUFFIXES = {".pyc", ".zip", ".bak", ".tmp"}

VERSION_RE = re.compile(r"^## Version:\s*(\d+)\.(\d+)\.(\d+)\s*$", re.M)


def read_version(toc):
    m = VERSION_RE.search(toc.read_text(encoding="utf-8"))
    if not m:
        sys.exit(f"no '## Version: X.Y.Z' line in {toc}")
    return tuple(int(x) for x in m.groups())


def next_version(cur, args):
    if args.current:
        return cur
    if args.set:
        if not re.fullmatch(r"\d+\.\d+\.\d+", args.set):
            sys.exit(f"--set needs X.Y.Z, got {args.set!r}")
        new = tuple(int(x) for x in args.set.split("."))
        if new <= cur and not args.force:
            sys.exit(f"{args.set} is not newer than {'.'.join(map(str, cur))} (use --force to allow)")
        return new
    major, minor, patch = cur
    if args.major:
        return (major + 1, 0, 0)
    if args.minor:
        return (major, minor + 1, 0)
    return (major, minor, patch + 1)


def run_checks(require):
    try:
        import lupa  # noqa: F401
    except ImportError:
        msg = "checks skipped: `lupa` is not installed (pip install lupa)"
        if require:
            sys.exit(msg)
        print("WARNING:", msg)
        return
    print("running checks...")
    r = subprocess.run([sys.executable, str(REPO / "tools" / "run_tests.py")], capture_output=True, text=True)
    print("  " + (r.stdout.strip() or r.stderr.strip()).replace("\n", "\n  "))
    if r.returncode != 0:
        sys.exit("checks failed: nothing was changed")


def package_files():
    for folder in SHIPPED:
        for p in sorted(folder.rglob("*")):
            rel = p.relative_to(folder.parent)
            hidden = any(part.startswith(".") for part in rel.parts)
            if p.is_dir() or hidden or p.name in SKIP_FILES or p.suffix in SKIP_SUFFIXES:
                continue
            yield p, rel.as_posix()


def toc_files(toc_text, folder):
    for line in toc_text.splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            yield f"{folder}/{line.replace(chr(92), '/')}"


def verify(zip_path, root):
    with zipfile.ZipFile(zip_path) as z:
        names = set(z.namelist())
        bad = z.testzip()
        if bad:
            raise RuntimeError(f"corrupt entry in zip: {bad}")
        missing = [n for n in (root + LICENSE_ARC, root + NOTICE_ARC) if n not in names]
        for toc in TOCS:
            if toc.parent not in SHIPPED:
                continue
            folder = toc.parent.name
            toc_name = f"{root}{folder}/{toc.name}"
            if toc_name not in names:
                missing.append(toc_name)
                continue
            for f in toc_files(z.read(toc_name).decode("utf-8"), folder):
                if root + f not in names:
                    missing.append(root + f)
        if missing:
            raise RuntimeError("files listed in .toc but missing from zip: " + ", ".join(missing))
        return len(names)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    bump = ap.add_mutually_exclusive_group()
    bump.add_argument("--major", action="store_true", help="bump the major version")
    bump.add_argument("--minor", action="store_true", help="bump the minor version")
    bump.add_argument("--set", metavar="X.Y.Z", help="use this exact version")
    bump.add_argument("--current", action="store_true",
                      help="no bump: package the version already in the .toc (used by CI to publish)")
    ap.add_argument("--force", action="store_true", help="allow --set to a version that is not newer")
    ap.add_argument("--out", help="folder for the zip (default: dist/)")
    ap.add_argument("--dry-run", action="store_true", help="show what would happen, change nothing")
    ap.add_argument("--require-tests", action="store_true", help="fail if the checks cannot run")
    args = ap.parse_args()

    cur = read_version(TOCS[0])
    for toc in TOCS[1:]:
        if read_version(toc) != cur:
            print(f"note: {toc.name} has {'.'.join(map(str, read_version(toc)))}; both will be set")
    new = next_version(cur, args)
    old_s, new_s = ".".join(map(str, cur)), ".".join(map(str, new))
    out_dir = pathlib.Path(args.out) if args.out else DIST
    zip_path = out_dir / f"QuestRunner-{new_s}.zip"
    root = ""  # the addon folder sits at the top of the zip
    files = list(package_files())

    print(f"version: {old_s} -> {new_s}")
    print(f"package: {zip_path} ({len(files) + 1} files)")
    if args.dry_run:
        for arc in [LICENSE_ARC] + [arc for _, arc in files]:
            print("   ", arc)
        print("dry run: nothing changed")
        return
    if zip_path.exists() and not args.force:
        sys.exit(f"{zip_path} already exists (use --force to overwrite)")

    run_checks(args.require_tests)

    originals = {toc: toc.read_text(encoding="utf-8") for toc in TOCS}
    try:
        for toc, text in originals.items():
            toc.write_text(VERSION_RE.sub(f"## Version: {new_s}", text, count=1), encoding="utf-8", newline="")
        out_dir.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
            z.write(LICENSE, root + LICENSE_ARC)
            for path, arc in package_files():   # re-read: the .toc files now carry the new version
                z.write(path, root + arc)
        count = verify(zip_path, root)
    except BaseException as err:
        for toc, text in originals.items():
            toc.write_text(text, encoding="utf-8", newline="")
        if zip_path.exists():
            zip_path.unlink()
        sys.exit(f"packaging failed, version left at {old_s}: {err}")

    print(f"done: {zip_path} ({zip_path.stat().st_size // 1024} KB, {count} files, verified)")


if __name__ == "__main__":
    main()
