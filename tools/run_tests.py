#!/usr/bin/env python3
"""Offline checks for QuestRunner: Lua 5.1 syntax of every addon file, the solver and Util tests,
an end-to-end run of the whole addon against a mock client (tests/wow_mock.lua), the Python tests
(tests/test_*.py, such as the release notes writer's), the docs check (docs/settings-reference.md matches
Core/Settings.lua, every link in the docs resolves) and the locales check (Locales/enUS.lua lists every
text in the code, translations keep their placeholders).

Each suite (SUITES below) runs in its own process, as many at once as there are processors.

Needs the `lupa` package (a Lua runtime for Python): pip install lupa
Usage: python3 tools/run_tests.py [suite ...]   (every suite without a name)
"""
import io
import os
import subprocess
import sys
import unittest
from concurrent.futures import ThreadPoolExecutor

try:
    from lupa import lua51
except ImportError:
    sys.exit("lupa is not installed: pip install lupa")

from paths import ADDON, REPO

CHUNK_PREFIX = "@QuestRunner/"  # tests/test_addon.lua names the addon's chunks the same way


def lua_files():
    yield from sorted(ADDON.rglob("*.lua"))


def new_runtime():
    return lua51.LuaRuntime(unpack_returned_tuples=True)


def check_syntax():
    compile_chunk = new_runtime().eval("function(src, name) local f, err = loadstring(src, name); return err end")
    files = list(lua_files())
    bad = 0
    for path in files:
        err = compile_chunk(path.read_text(encoding="utf-8"), "@" + path.relative_to(REPO).as_posix())
        if err:
            bad += 1
            print("SYNTAX:", err)
    print(f"syntax: {len(files)} files, {bad} errors")
    return bad


def run_unit(runtime, module, test, support=None):
    """Loads one addon module on its own (it must need no game API, translations aside) and runs its
    test file on it, with what the support file returns as its second argument."""
    rt = runtime()
    run = rt.eval("""function(localeSrc, localeName, src, name, testSrc, testName, helpers)
        local ns = {}
        assert(loadstring(localeSrc, localeName))("QuestRunner", ns)
        local mod = assert(loadstring(src, name))("QuestRunner", ns)
        return assert(loadstring(testSrc, testName))(mod, helpers)
    end""")
    helpers = rt.execute((REPO / support).read_text(encoding="utf-8")) if support else None
    locale = "Locales/Locale.lua"
    return run((ADDON / locale).read_text(encoding="utf-8"), CHUNK_PREFIX + locale,
               (ADDON / module).read_text(encoding="utf-8"), CHUNK_PREFIX + module,
               (REPO / test).read_text(encoding="utf-8"), "@" + test, helpers)


def toc_files():
    """Files the .toc loads, in order, as paths relative to the addon folder."""
    out = []
    for line in (ADDON / "QuestRunner.toc").read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            out.append(line.replace("\\", "/"))
    return out


def run_addon(runtime):
    # A fresh runtime, so nothing from the other tests leaks in.
    rt = runtime()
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


def check_locales():
    import build_locales
    return build_locales.report()


def solver_suite(path):
    return lambda rt: run_unit(rt, "Core/Solver.lua", path.relative_to(REPO).as_posix(), "tests/solver_support.lua")


# Each returns its number of failures. The Lua ones take the function that makes their Lua runtime.
LUA_SUITES = {
    # solver, solver-limits, ...: one per file, so a new test_solver_*.lua runs too.
    **{p.stem[len("test_"):].replace("_", "-"): solver_suite(p) for p in sorted((REPO / "tests").glob("test_solver*.lua"))},
    "util": lambda rt: run_unit(rt, "Core/Util.lua", "tests/test_util.lua"),
    "addon": run_addon,
}
SUITES = {
    "syntax": check_syntax,
    **{name: lambda run=run: run(new_runtime) for name, run in LUA_SUITES.items()},
    "python": run_python_tests,
    "docs": check_docs,
    "locales": check_locales,
}


def run_lua_tests(runtime):
    """Every Lua suite in this process; tools/coverage.py passes a runtime that counts lines."""
    return sum(run(runtime) for run in LUA_SUITES.values())


def run_apart(name):
    """Runs a suite in a process of its own: (whether it passed, what it printed)."""
    r = subprocess.run([sys.executable, __file__, name], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       encoding="utf-8", errors="replace", env={**os.environ, "PYTHONIOENCODING": "utf-8"})
    return r.returncode == 0, r.stdout


def main():
    names = sys.argv[1:] or list(SUITES)
    unknown = [n for n in names if n not in SUITES]
    if unknown:
        sys.exit(f"no suite {', '.join(unknown)}; there are: {', '.join(SUITES)}")
    if len(names) == 1:
        # Only a count of 0 passes: a test file that returns nothing has lost its result.
        sys.exit(0 if SUITES[names[0]]() == 0 else 1)
    passed = True
    with ThreadPoolExecutor(os.cpu_count()) as pool:
        for name, (ok, output) in zip(names, pool.map(run_apart, names)):
            print(output, end="", flush=True)
            if not ok:
                print(f"FAILED: {name}")
            passed = passed and ok
    sys.exit(0 if passed else 1)


if __name__ == "__main__":
    main()
