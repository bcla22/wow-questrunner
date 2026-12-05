#!/usr/bin/env python3
"""Offline checks for QuestRunner: Lua 5.1 syntax of every addon file, the solver and Util tests,
an end-to-end run of the whole addon against a mock client (tests/wow_mock.lua), the Python tests
(tests/test_*.py, such as the release notes writer's) and the docs check (docs/settings-reference.md matches
Core/Settings.lua, every link in the docs resolves).

Needs the `lupa` package (a Lua runtime for Python): pip install lupa
Usage: python3 tools/run_tests.py
"""
import io
import sys
import unittest

try:
    from lupa import lua51
except ImportError:
    sys.exit("lupa is not installed: pip install lupa")

from paths import ADDON, REPO


def lua_files():
    yield from sorted(ADDON.rglob("*.lua"))


def main():
    rt = lua51.LuaRuntime(unpack_returned_tuples=True)
    compile_chunk = rt.eval("function(src, name) local f, err = loadstring(src, name); return err end")
    bad = 0
    for path in lua_files():
        err = compile_chunk(path.read_text(encoding="utf-8"), "@" + path.relative_to(REPO).as_posix())
        if err:
            bad += 1
            print("SYNTAX:", err)
    print(f"syntax: {sum(1 for _ in lua_files())} files, {bad} errors")

    run = rt.eval("""function(solverSrc, testSrc)
        local solver = assert(loadstring(solverSrc, "@Core/Solver.lua"))("QuestRunner", {})
        return assert(loadstring(testSrc, "@tests/test_solver.lua"))(solver)
    end""")
    failures = run((ADDON / "Core/Solver.lua").read_text(encoding="utf-8"),
                   (REPO / "tests/test_solver.lua").read_text(encoding="utf-8"))

    run_util = rt.eval("""function(utilSrc, testSrc)
        local util = assert(loadstring(utilSrc, "@Core/Util.lua"))("QuestRunner", {})
        return assert(loadstring(testSrc, "@tests/test_util.lua"))(util)
    end""")
    failures += run_util((ADDON / "Core/Util.lua").read_text(encoding="utf-8"),
                         (REPO / "tests/test_util.lua").read_text(encoding="utf-8"))

    failures += run_addon()
    failures += run_python_tests()
    failures += check_docs()
    sys.exit(1 if bad or failures else 0)


def toc_files():
    """Files the .toc loads, in order, as paths relative to the addon folder."""
    out = []
    for line in (ADDON / "QuestRunner.toc").read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            out.append(line.replace("\\", "/"))
    return out


def run_addon():
    # A fresh runtime, so nothing from the other tests leaks in.
    rt = lua51.LuaRuntime(unpack_returned_tuples=True)
    mock = rt.execute((REPO / "tests/wow_mock.lua").read_text(encoding="utf-8"))
    files = rt.table_from([rt.table_from([p, (ADDON / p).read_text(encoding="utf-8")]) for p in toc_files()])
    test = rt.eval("""function(src) return assert(loadstring(src, "@tests/test_addon.lua")) end""")(
        (REPO / "tests/test_addon.lua").read_text(encoding="utf-8"))
    try:
        return test(mock, files) or 0
    except Exception as e:  # a Lua error escaping the addon's own error handling
        print("ERROR:", e)
        return 1


def run_python_tests():
    suite = unittest.defaultTestLoader.discover(str(REPO / "tests"), pattern="test_*.py")
    out = io.StringIO()
    result = unittest.TextTestRunner(stream=out, verbosity=0).run(suite)
    failed = len(result.failures) + len(result.errors)
    if failed:
        print(out.getvalue())
    print(f"python: {result.testsRun} tests, {failed} failures")
    return failed


def check_docs():
    import build_docs
    problems = build_docs.check()
    for p in problems:
        print("DOCS:", p)
    print(f"docs: {len(build_docs.doc_files())} files, {len(problems)} problems")
    return len(problems)


if __name__ == "__main__":
    main()
