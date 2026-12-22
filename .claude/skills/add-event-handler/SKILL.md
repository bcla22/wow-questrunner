---
description: Checklist for handling a new WoW game event or internal message in QuestRunner (registration, client API check, mock scenario). Use when code starts listening to an event it didn't before.
---

# Handle a new event

1. **Register** through `ns.RegisterEvent(event, fn)`, or `ns.RegisterPlayerEvent` for a `UNIT_*`
   event about the player. Never call `frame:RegisterEvent` directly: an event the client doesn't
   have raises an error, and the wrapper skips it quietly and contains handler errors.
   Internal messages use `ns.On(msg, fn)` / `ns.Fire(msg, ...)`; a new message is listed in
   `AGENTS.md` under Architecture and in `docs/architecture.md`.
2. **Check the client has it.** Any new `C_*` function or global must be in
   `tests/forever_api.txt` (`make check` runs `tools/check_api.py`). If it is a deliberate,
   feature-detected fallback for another client, add it to `tests/api_fallbacks.txt` with the reason.
   No check here covers event names: that file doesn't list them, and the wrapper skips an unknown
   or misspelt event without an error. Tell the user the event name is unconfirmed until it fires
   in game.
3. **Guard client quirks** in the handler: secret values (`issecretvalue`, `ns.Plain`), combat
   lockdown before anything protected, no protected calls from the handler itself.
4. **Fire it in the mock.** In `tests/test_addon.lua`, set up realistic state, fire the event, and
   check what the handler did. The scenario fails at its end if a registered event is never fired.
   Add any new widget method or API the handler uses to `tests/wow_mock.lua`.
5. Run `make test`, and tell the user what to do in game to make the event fire and what they
   should see.
