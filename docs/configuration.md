# Configuration

Every QuestRunner feature can be switched off or tuned on its own. Changes apply straight away,
with no `/reload`. This page covers where settings are, how they're organised, and account versus
per-character settings. Every individual setting is listed in the
[settings reference](settings-reference.md).

## The options panel

Open it with `/qr config`, or from **Options > AddOns > QuestRunner**, or with **Settings** in the
route menu. It has a main page and one sub-page per topic:

| Page | `/qr config ...` | Covers |
|---|---|---|
| QuestRunner | *(none)* | The master switch, per-character settings, debug output. Buttons: **Re-plan route now**, **Show tips in chat**, **Reset everything**. |
| Route planning | `route` | Which quests go in the route, and how travel is priced. See [Route planning](route-planning.md) and [Travel](travel.md). |
| Tracker | `tracker` | What the tracker shows and how it looks. See [Tracker](tracker.md). |
| Map and minimap | `map` | The route on the world map, minimap and flight map, and the minimap button. See [Maps and minimap](maps.md). |
| Guidance | `guidance` | The arrow, target key, quest item button, tooltips and nameplates. See [Guidance](guidance.md). |
| Alerts | `alerts` | On-screen messages, sounds and the run summary. See [Alerts](alerts.md). |
| Auto turn-in | `turnin` | Turning in at finishers and choosing rewards. See [Auto turn-in](auto-turn-in.md). |
| Experiments | `experiments` | New features still being tried out, each off until you turn it on. See [Experiments](#experiments). |

<!-- screenshot: images/options.png (the Route planning options page) -->

Some settings sit **under a switch**. They're indented below it and greyed out while it's off,
because they have no effect then. For example, **Line colour** is under **Draw the route line**.

Each sub-page has a **Reset this page** button.

## From chat

Every setting has a key, shown in the [settings reference](settings-reference.md) and by
`/qr get`:

```
/qr get                     every setting, page by page
/qr get tracker             one page
/qr get objectiveDetour     one setting
/qr set objectiveDetour 5   change it
```

Values:

- **On/off settings:** `on`, `off`, `true`, `false`, `yes`, `no`, `1`, `0`.
- **Choices:** the value in the reference, such as `along` or `epic`. `/qr get` lists them in
  brackets.
- **Numbers:** anything in range. Values outside it are clamped, and values between steps are
  rounded to the nearest step.

Keys are case-sensitive.

## Account and per-character settings

By default every character on the account shares one set of settings. Turn on **Use
character-specific settings** (`perCharacter`, on the main page) to give the current character its
own set. The first time you do, the account's current settings are copied into it. From then on,
changes on that character stay on that character. Turn it off to go back to the shared settings.
The character's own set is kept in case you turn it on again.

Some things are always per character, whatever this setting says: the flight points the
character knows, its hearthstone location, and whether its first-login tips were shown.

## Resetting

| How | Resets |
|---|---|
| **Reset this page** (any sub-page) | That page's settings, in the active profile |
| **Reset everything** (main page), or `/qr reset` | Every setting in the active profile. The per-character switch itself is kept. |

"Active profile" means the character's own settings when **Use character-specific settings** is
on, and the shared account settings otherwise. Resetting doesn't forget learned flight points or
the hearth location. To clear those too, delete the `QuestRunner.lua` saved variable files: see
[Installation](installation.md#where-settings-are-saved).

## Experiments

New features sometimes ship as **experiments** first, so they can be tried in real play before
everyone gets them. Each one is a switch on the **Experiments** page (`/qr config experiments`),
and each is off until you turn it on. An experiment can change, misbehave or be removed in a later
version. If it works out, it moves to its normal page as an ordinary setting, and stays on for you
if you had turned it on.

**Allow experiments** (`experiments`) at the top of the page turns every experiment off at once,
without forgetting which ones you picked. Try that first if something odd starts after you turn an
experiment on. `/qr get experiments` lists them all, and `/qr debug` and `/qr report` say which
are on, so please keep that line when you report a problem.

When a version has nothing to try, the page says so.

## Turning QuestRunner off

`/qr off`, `/qr` (which toggles), or **Enable QuestRunner** on the main page. Off hides the
tracker, arrow, map drawing and buttons, and stops planning and auto turn-in. Disabling the addon
in the AddOns list does the same, but needs a `/reload`.

## See also

- [Settings reference](settings-reference.md)
- [Commands and key bindings](commands.md)
