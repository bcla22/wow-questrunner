---
paths:
  - "QuestRunner/Libs/**"
  - "QuestRunner/NOTICE.md"
---

# Bundled libraries

- `Libs/HereBeDragons-*.lua` is a private, modified copy taken from Questie. It registers as
  `ns.HBD` / `ns.HBDPins`, not through LibStub, so no other addon's copy can replace it.
- It carries the WoW Forever detection fix (the flag block at the top of
  `HereBeDragons-2.0.lua`: detect Forever by interface range, never by `WOW_PROJECT_ID`).
- Don't swap in upstream HereBeDragons or register it with LibStub. LibStub and
  CallbackHandler-1.0 are stock.
- `QuestRunner/NOTICE.md` ships with the addon and must list every bundled third-party file and its
  license.
