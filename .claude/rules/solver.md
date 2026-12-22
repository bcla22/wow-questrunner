---
paths:
  - "QuestRunner/Core/Solver.lua"
  - "QuestRunner/Core/Util.lua"
  - "tests/test_solver*.lua"
  - "tests/solver_support.lua"
  - "tests/test_util.lua"
---

# Solver and Util: pure Lua

- `Core/Solver.lua` and `Core/Util.lua` must not call any game API or WoW global (`strjoin`,
  `wipe`, `C_Timer`, ...). That is what lets `tests/test_solver.lua` and `tests/test_util.lua`
  run them under plain Lua 5.1.
- Keep game-specific logic out of the solver. Pass everything in through the input table: stops,
  candidates, `after` precedence lists, hearth, continent cost.
- Costs are seconds, distances world yards, speeds yards per second.
- Long solves yield through `Solver.Yield`. Route runs the solver in a coroutine with a per-frame
  budget and `Route.SOLVE_LIMIT_MS`, and seeds each solve with the last route's order.
- A change to `Core/Solver.lua` adds a test in `tests/test_solver.lua` (or `test_solver_limits.lua`,
  `test_solver_seed.lua` for slow ones), and a change to
  `Core/Util.lua` adds one in `tests/test_util.lua`.
- Developer docs to keep current: `docs/route-solver.md`.
