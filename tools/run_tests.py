#!/usr/bin/env python3
"""Offline checks for QuestRunner: Lua 5.1 syntax of every addon file, the solver and Util tests,
an end-to-end run of the whole addon against a mock client (tests/wow_mock.lua), the Python tests
(tests/test_*.py, such as the release notes writer's), the docs check (docs/settings-reference.md matches
Core/Settings.lua, every link in the docs resolves) and the locales check (Locales/enUS.lua lists every
text in the code, translations keep their placeholders).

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

CHUNK_PREFIX = "@QuestRunner/"  # tests/test_addon.lua names the addon's chunks the same way


def lua_files():
    yield from sorted(ADDON.rglob("*.lua"))


def new_runtime():
    return lua51.LuaRuntime(unpack_returned_tuples=True)


def main():
    rt = new_runtime()
    compile_chunk = rt.eval("function(src, name) local f, err = loadstring(src, name); return err end")
    bad = 0
    for path in lua_files():
        err = compile_chunk(path.read_text(encoding="utf-8"), "@" + path.relative_to(REPO).as_posix())
        if err:
            bad += 1
            print("SYNTAX:", err)
    print(f"syntax: {sum(1 for _ in lua_files())} files, {bad} errors")

    failures = run_lua_tests()
    failures += run_python_tests()
    failures += check_docs()
    failures += check_locales()
    sys.exit(1 if bad or failures else 0)


def run_lua_tests(runtime=new_runtime):
    """runtime makes each test's Lua runtime; tools/coverage.py passes one that counts lines."""
    return run_unit(runtime, "Core/Solver.lua", "tests/test_solver.lua") \
        + run_unit(runtime, "Core/Util.lua", "tests/test_util.lua") + run_addon(runtime)


def run_unit(runtime, module, test):
    """Loads one addon module on its own (it must need no game API, translations aside) and runs its
    test file on it."""
    rt = runtime()
    run = rt.eval("""function(localeSrc, localeName, src, name, testSrc, testName)
        local ns = {}
        assert(loadstring(localeSrc, localeName))("QuestRunner", ns)
        local mod = assert(loadstring(src, name))("QuestRunner", ns)
        return assert(loadstring(testSrc, testName))(mod)
    end""")
    locale = "Locales/Locale.lua"
    return run((ADDON / locale).read_text(encoding="utf-8"), CHUNK_PREFIX + locale,
               (ADDON / module).read_text(encoding="utf-8"), CHUNK_PREFIX + module,
               (REPO / test).read_text(encoding="utf-8"), "@" + test)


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


if __name__ == "__main__":
    main()
