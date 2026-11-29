# Getting started

QuestRunner works on its own once it's installed: it plans a route from your quest log and
keeps it up to date as you play. This page covers the two things to do once per character so
the route can use flights and your hearthstone, and what a route looks like.

## On your first login

About ten seconds after a character first logs in with QuestRunner, a few tips appear in chat.
They are tailored to what that character still needs. Type `/qr tips` to see them again.

The route plans itself a few seconds after login, once Questie has finished loading.

## Two things to do once per character

### Open a flight master on each continent

The game only tells an addon which flight points you know while a flight master's map is open,
and only for that continent. Until you open one, the route walks everywhere on that continent.
The tracker shows a note, and chat says:

> no Kalimdor flight points known for this character yet. ... open any flight master on Kalimdor
> once and the route will use them.

Talk to any flight master once in the Eastern Kingdoms and once in Kalimdor. QuestRunner
remembers your flight points from then on, and learns new ones each time you open a flight map.
If OpenMap is installed, the flight points it has already recorded are imported at login.

### Bind your hearthstone (or use it once)

QuestRunner never guesses where your hearthstone goes. It learns the spot when you **bind at an
innkeeper**, or when you **arrive somewhere by hearthstone**. After that, the route uses your
hearthstone whenever doing so saves time. See [Travel](travel.md#hearthstone).

## Your first route

<!-- screenshot: images/first-route.png (tracker and world map with a short route) -->

With quests in your log, you'll see:

- **The tracker**, a list of stops in order with a line under the title saying what to do next,
  such as "Fly Stormwind to Lakeshire" or "Kill Murloc Forager 4/10". See [Tracker](tracker.md).
- **An arrow** pointing at the next stop, or at the flight master if the next leg is a flight.
  See [Guidance](guidance.md).
- **The route on the world map** as numbered pins joined by a line, and on the minimap. See
  [Maps and minimap](maps.md).

Follow the arrow, do each objective, and talk to each NPC the route takes you to: the quests are
turned in for you and a reward is picked. See [Auto turn-in](auto-turn-in.md). Hold **Shift**
while opening an NPC to do it yourself.

When the route is done, the tracker and chat show a summary: quests turned in, XP and money
earned, and how long it took compared with the plan.

## Choosing what the route includes

By default the route takes in the quests you're ready to turn in, plus the objectives of open
quests that are on the way (adding at most 3 minutes of travel each). Change this with
`/qr objectives`:

| Command | Route contains |
|---|---|
| `/qr objectives off` | Only quests ready to turn in |
| `/qr objectives along` | Turn-ins, plus open quests' objectives that are close to the route (the default) |
| `/qr objectives all` | Every open quest's objectives and its turn-in |

Typing `/qr objectives` with no word cycles through the three. The tracker title's right-click
menu has the same choice. See [Route planning](route-planning.md#open-quest-objectives).

## Worth setting up

- **Key bindings:** under Key Bindings > AddOns > QuestRunner you can bind keys to target the
  next NPC, use the next stop's quest item, re-plan, and show or hide the tracker. See
  [Commands and key bindings](commands.md#key-bindings).
- **Leaving a quest out:** untick it in the world map's quest list, or right-click its stop and
  choose Skip. See [Route planning](route-planning.md#leaving-quests-out).
- **Everything else:** `/qr config` opens the options. Every feature can be switched off on its
  own. See [Configuration](configuration.md).

## See also

- [Commands and key bindings](commands.md)
- [Troubleshooting](troubleshooting.md): when no route appears
