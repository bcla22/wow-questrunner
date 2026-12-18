---
paths:
  - "tests/**"
---

# Tests

- `tests/test_addon.lua` runs the real addon files against `tests/wow_mock.lua` and plays a
  session end to end. Extend the scenario when a feature is added.
- Every event the addon registers must be fired somewhere in the scenario (a check at its end
  fails otherwise), with realistic state and a check of what the handler does.
- The mock errors on widget methods it doesn't know: add a new one to `tests/wow_mock.lua`.
- The fake Questie/QuestieDB holds invented data. Never copy real Questie data into the tests.
- `tests/forever_api.txt` is captured in game (`make api`). Don't hand-edit it. A deliberate,
  feature-detected fallback for a global Forever lacks goes in `tests/api_fallbacks.txt` with the
  reason.
- Passing tests show the code paths run and the logic is right, not real API behaviour, textures
  or layout. `make coverage` shows lines no test runs.
