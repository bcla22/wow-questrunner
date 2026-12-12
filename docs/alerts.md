# Alerts

Alerts tell you when something happens along the route, with a message on screen (or in chat)
and a sound. When the route is done, a summary goes to chat.

Settings are on the **Alerts** page (`/qr config alerts`). See the
[settings reference](settings-reference.md#alerts).

## Kinds of alert

Each one has its own switch:

| Alert | When | Example | Setting |
|---|---|---|---|
| **Arrival** | You reach a stop (within the [arrival distance](guidance.md#the-arrow)), or the flight master you should fly from | "Talk to Marshal Dughan to turn in 3 quests", "Fly to Lakeshire" | **I reach a stop or its flight master** |
| **Objective done** | An objective in the route is completed | "Done: Murloc Forager (The Fargodeep Mine)" | **An objective is done** |
| **New next stop** | A re-plan changes which stop is next | "New next stop: Innkeeper Farley" | **A re-plan changes the next stop** |
| **Route done** | The last stop is finished | "Route done." | **The route is done** |
| **Ready for a dungeon** | Everything for the dungeons you [prepare for](route-planning.md#preparing-for-a-dungeon) is picked up and done | "Ready for The Deadmines: 4 quests. Head for the entrance." | **The route is done** |

The "New next stop" alert is skipped when you changed the route yourself: going to a stop next,
skipping or restoring a quest, or ticking one.

## How they look

- **Show alerts in the middle of the screen** (`alertBanner`): on, the message appears in the
  middle of the screen. Off, it goes to chat only.
- **Play a sound with alerts** (`alertSound`).

## Run summary

With **Summary in chat** (`summary`) on, chat gets one line when the route is done:

```
QuestRunner: run summary: 14 quests, 3 objectives, 12,400 xp, 1g 20s in 9m 05s (planned 10 min).
```

The run starts when a route first appears and ends when it's empty, or at a `/reload`. The
summary counts every quest turned in during the run (on the route or not), the objectives done
along the route, the XP and money from those turn-ins, and the time taken against the time the
route was planned to take. With objectives on **Along the way** or **All** the route rarely
empties, so the summary is rare there; the run's totals so far are in the tooltip of the
tracker's title and of the minimap button. The tracker shows the same summary.

## See also

- [Tracker](tracker.md)
- [Settings reference: Alerts](settings-reference.md#alerts)
