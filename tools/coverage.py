#!/usr/bin/env python3
"""Line coverage of QuestRunner/ (not Libs/ or Data/) by the solver, Util and addon tests.

Lines that can run at all are those with a bytecode instruction, read from string.dump's output.
Writes build/coverage/report.txt (per-file percentages, never-run lines) and
build/coverage/src/<file>.txt (`>` ran, `!` never ran, blank: no code).
Needs lupa. Usage: python3 tools/coverage.py   (or make coverage)
"""
import sys

from lupa import lua51

import run_tests
from paths import ADDON, REPO
from run_tests import CHUNK_PREFIX

OUT = REPO / "build" / "coverage"

# Installed in each runtime before any test code: marks lines per chunk name in __cov_hits.
# Looking the chunk up on every line (debug.getinfo) is slow, so it is looked up on each call and
# kept on a stack, popped on each return. Every coroutine has its own hook and stack (the planner
# solves in one). pcall and xpcall cut the stack back after an error, which unwinds frames without
# return events.
HOOK = r"""
local hits = {}
__cov_hits = hits
local getinfo, sethook, running = debug.getinfo, debug.sethook, coroutine.running
local select, unpack = select, unpack
local byFunc = setmetatable({}, { __mode = "k" })
local stacks = setmetatable({}, { __mode = "k" }) -- coroutine -> stack; the main one under true

local function newHook(st)
    return function(ev, line)
        if ev == "line" then
            local t = st[st.n]
            if t then t[line] = true end
        elseif ev == "call" then
            local f = getinfo(2, "f").func
            local t = byFunc[f]
            if not t then
                local src = getinfo(2, "S").source
                t = hits[src]
                if not t then t = {}; hits[src] = t end
                byFunc[f] = t
            end
            local n = st.n + 1
            st.n, st[n] = n, t
        elseif st.n > 0 then -- "return", "tail return"
            st[st.n] = nil
            st.n = st.n - 1
        end
    end
end

local function pack(...) return { n = select("#", ...), ... } end
local function protect(raw)
    return function(...)
        local st = stacks[running() or true]
        local n = st and st.n
        local r = pack(raw(...))
        if st then
            -- Cut inline (not in a called function), while this wrapper is the stack's top.
            for i = n + 1, st.n do st[i] = nil end
            st.n = n
        end
        return unpack(r, 1, r.n)
    end
end
pcall, xpcall = protect(pcall), protect(xpcall)

local create = coroutine.create
coroutine.create = function(fn)
    local co = create(fn)
    local st = { n = 0 }
    stacks[co] = st
    sethook(co, newHook(st), "crl")
    return co
end
coroutine.wrap = function(fn)
    local co = coroutine.create(fn)
    return function(...)
        local r = pack(coroutine.resume(co, ...))
        if not r[1] then error(r[2], 2) end
        return unpack(r, 2, r.n)
    end
end
stacks[true] = { n = 0 }
sethook(newHook(stacks[true]), "crl")
"""

runtimes = []


def counting_runtime():
    rt = lua51.LuaRuntime(unpack_returned_tuples=True)
    rt.execute(HOOK)
    runtimes.append(rt)
    return rt


def addon_files():
    for path in run_tests.lua_files():
        rel = path.relative_to(ADDON).as_posix()
        if not (rel.startswith("Libs/") or rel.startswith("Data/")):
            yield rel, path


class Reader:
    """Lua 5.1 bytecode (string.dump) reader, for the line of every instruction."""

    def __init__(self, data):
        self.d, self.i = data, 12
        assert data[:4] == b"\x1bLua" and data[4] == 0x51, "not Lua 5.1 bytecode"
        self.order = "little" if data[6] == 1 else "big"
        self.int_size, self.size_t, self.instr, self.num = data[7], data[8], data[9], data[10]

    def take(self, n):
        b = self.d[self.i:self.i + n]
        self.i += n
        return b

    def uint(self, size):
        return int.from_bytes(self.take(size), self.order)

    def int(self):
        return self.uint(self.int_size)

    def string(self):
        n = self.uint(self.size_t)
        return self.take(n) if n else None

    def function(self, lines):
        """Reads one function (and those nested in it) into lines; returns its upvalue count."""
        self.string()                      # source
        self.int()                         # linedefined
        last_defined = self.int()
        nups = self.take(4)[0]             # nups, numparams, is_vararg, maxstacksize
        code = [self.uint(self.instr) for _ in range(self.int())]
        for _ in range(self.int()):        # constants
            t = self.take(1)[0]
            if t == 1:
                self.take(1)
            elif t == 3:
                self.take(self.num)
            elif t == 4:
                self.string()
        protos = [self.function(lines) for _ in range(self.int())]
        info = [self.int() for _ in range(self.int())]
        for _ in range(self.int()):        # locals
            self.string()
            self.int()
            self.int()
        for _ in range(self.int()):        # upvalue names
            self.string()

        # Instructions the interpreter never runs on their own, so the line hook never sees them:
        # the jump after a test or a generic for's loop (done inside that instruction), a closure's
        # upvalue list and a SETLIST's extra operand.
        skip = set()
        for i, ins in enumerate(code):
            op = ins & 0x3F
            if op in INLINE_JUMP:
                skip.add(i + 1)
            elif op == OP_CLOSURE:
                skip.update(range(i + 1, i + 1 + protos[ins >> 14]))
            elif op == OP_SETLIST and (ins >> 14) & 0x1FF == 0:
                skip.add(i + 1)
        # The last instruction is the implicit `return` at the closing `end`; it only runs when a
        # function falls off its end, so it isn't counted unless other code shares that line.
        last = len(info) - 1 if info and (last_defined == 0 or info[-1] == last_defined) else len(info)
        lines.update(line for i, line in enumerate(info) if i < last and i not in skip)
        return nups


# Lua 5.1 opcodes (lopcodes.h): EQ, LT, LE, TEST, TESTSET and TFORLOOP run the JMP after them.
INLINE_JUMP = {23, 24, 25, 26, 27, 33}
OP_SETLIST, OP_CLOSURE = 34, 36


def executable_lines(dump, src, name):
    lines = set()
    Reader(dump(src, name)).function(lines)
    lines.discard(0)
    return lines


def ranges(nums):
    out, start, prev = [], None, None
    for n in sorted(nums):
        if start is None:
            start = prev = n
        elif n == prev + 1:
            prev = n
        else:
            out.append((start, prev))
            start = prev = n
    if start is not None:
        out.append((start, prev))
    return ", ".join(str(a) if a == b else f"{a}-{b}" for a, b in out)


def main():
    failures = run_tests.run_lua_tests(counting_runtime)
    if failures:
        print(f"coverage: the tests failed ({failures}); the numbers below are from a failing run")

    hits = {}
    for rt in runtimes:
        for src, lines in (rt.globals().__cov_hits or {}).items():
            if not isinstance(src, str) or not src.startswith(CHUNK_PREFIX):
                continue
            hits.setdefault(src[len(CHUNK_PREFIX):], set()).update(lines.keys())

    dump = lua51.LuaRuntime(encoding=None).eval(
        "function(src, name) return string.dump(assert(loadstring(src, name))) end")
    rows, total_run, total_exec = [], 0, 0
    for rel, path in addon_files():
        src = path.read_text(encoding="utf-8")
        exe = executable_lines(dump, src.encode("utf-8"), (CHUNK_PREFIX + rel).encode())
        ran = hits.get(rel, set()) & exe
        missed = exe - ran
        total_run += len(ran)
        total_exec += len(exe)
        rows.append((rel, len(ran), len(exe), missed))
        listing = []
        for n, text in enumerate(src.splitlines(), 1):
            mark = ">" if n in ran else ("!" if n in missed else " ")
            listing.append(f"{mark} {n:4d}  {text}")
        dest = OUT / "src" / (rel + ".txt")
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text("\n".join(listing) + "\n", encoding="utf-8")

    def pct(a, b):
        return 100.0 * a / b if b else 100.0

    lines = ["QuestRunner line coverage (solver, Util and addon tests)", "",
             f"{'file':32} {'lines':>7} {'run':>7} {'cover':>7}"]
    for rel, run, exe, _ in rows:
        lines.append(f"{rel:32} {exe:7d} {run:7d} {pct(run, exe):6.1f}%")
    lines.append(f"{'total':32} {total_exec:7d} {total_run:7d} {pct(total_run, total_exec):6.1f}%")
    summary = "\n".join(lines)
    lines += ["", "Never run (line numbers; annotated sources in build/coverage/src/):", ""]
    for rel, _, _, missed in rows:
        if missed:
            lines.append(f"{rel}: {ranges(missed)}")
    (OUT / "report.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(summary)
    print(f"\nreport: {(OUT / 'report.txt').relative_to(REPO)}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
