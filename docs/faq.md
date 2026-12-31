# FAQ

Short answers to the questions players ask most, each with a link to the page that has the
details. If something isn't working, [Troubleshooting](troubleshooting.md) walks through it step
by step.

## Installing and other addons

### Do I need Questie?

Yes. QuestRunner ships no quest data of its own: every quest, NPC, object and spawn position comes
from Questie's QuestieDB database, read while you play. Without Questie, QuestRunner says so once
in chat and plans nothing. A bonus: updating Questie also updates QuestRunner's data. See
[Where the quest data comes from](quest-data.md#why-read-it-from-questie).

### Does the CurseForge app install Questie for me?

Yes. Installing QuestRunner with the CurseForge app also installs Questie and its QuestieDB
database, and the app keeps all of them up to date. If chat still says "Questie is not loaded,
and QuestRunner reads its quest data from Questie", install or enable Questie from CurseForge
too, then `/reload`. See
[Installation](installation.md#with-the-curseforge-app).

### Does it work alongside Questie's own tracker and map icons?

Yes. QuestRunner only reads Questie's database; Questie's tracker and map icons stay as they are,
and QuestRunner draws its own tracker, arrow and route. The one overlap is turning quests in: if
Questie's auto-complete is also on, both try, and QuestRunner warns you in chat a few seconds
after login. Turn one of them off. See
[Auto turn-in: Questie's own auto-complete](auto-turn-in.md#questies-own-auto-complete).

### What do TomTom, OpenMap and Shortest Path Forever add?

All three are optional, and QuestRunner finds them by itself.

- **TomTom:** its arrow points to the next stop in place of QuestRunner's small built-in one. Set
  **Arrow source** to **Always built-in** to keep QuestRunner's arrow. See
  [Guidance: the arrow](guidance.md#the-arrow).
- **OpenMap:** the route is drawn on its stitched map, and the flight points it has recorded for
  your character are imported at login. See
  [Maps: OpenMap's stitched map](maps.md#openmaps-stitched-map).
- **Shortest Path Forever:** real walking distances and paths around mountains, walls and water
  instead of straight lines, for the route, the map line and the arrow. Only its walking
  estimates are used; its own guidance stays as it is. See
  [Travel: walking paths](travel.md#walking-paths-from-shortest-path-forever).

### Does it slow the game down?

It's built not to. Route planning runs in small slices: each frame it works for about 4 ms and
then lets the game carry on, so a big route is spread over several frames instead of freezing the
screen. The one-time scans of Questie's data after login run in the background at 4 ms a frame,
and their results are saved, so they only run again when Questie or its database is updated. A kill that
only moves a counter (4/10 to 5/10) refreshes the tracker without planning again. See
[How the solver works: never freezing the game](route-solver.md#never-freezing-the-game).

### Is it available in other languages?

Not yet. QuestRunner's own messages, tracker text and settings are in English only. Quest, NPC
and dungeon names come from Questie.

## What's in the route

### Why is a quest missing from the route?

Look at the notes at the bottom of the tracker: each one says why its quests were left out, and
clicking it offers the fix. The usual reasons are that the quest is unticked in the world map's
quest list, you skipped it from a menu, its objectives are too far off the route for **Along the
way** ("too far (+N min)"), it's an elite, group, dungeon, raid or PvP quest, its finisher is on
another continent or inside a dungeon, or Questie's data has no location for it. Reputation and
spell objectives can't be routed at all, since there's no place to send you. See
[Troubleshooting: a quest is missing](troubleshooting.md#a-quest-is-missing-from-the-route).

### What's the difference between Turn-ins, Along the way and All?

**Turn-ins** (`off`) routes only quests ready to hand in. **Along the way** (`along`, the default)
adds an open quest's objectives when they cost at most **Most detour per quest** minutes of extra
travel (3 by default), or, with the **Pick Along the way quests by XP** experiment on, unless they give much less XP for their time
than your other open quests. **All** (`all`) routes every open quest with a known location, however far.
Switch with the three buttons under the tracker's title, or `/qr objectives off|along|all`. See
[Route planning: open quest objectives](route-planning.md#open-quest-objectives).

### The tracker says no open quest is close enough. What now?

With **Along the way** and nothing to turn in, the route starts where you stand, so every open
quest further than the detour limit is left out. Click the green note at the bottom of the
tracker to route them anyway (it switches to **All**), raise **Most detour per quest**, or type
`/qr objectives all`. See [Tracker: what it shows](tracker.md#what-it-shows).

### How do I leave a quest out, and bring it back?

Untick it in the world map's quest list to leave it out until you tick it again. Or right-click
its stop or quest in the tracker (or a map pin) and choose Skip: that lasts until you `/reload`.
`/qr unskip` brings back every quest you skipped. See
[Route planning: leaving quests out](route-planning.md#leaving-quests-out).

### Does it pick up new quests for me?

When you quest in a zone or prepare for a dungeon. Questing in a zone (`/qr zone here`, or
**Quest in a zone** in the route menu) adds a stop at each quest giver there with quests in your
level range, then does those quests. Preparing for a dungeon adds that dungeon's quests and the
quests that lead to them. Otherwise it routes the quests already in your log, and Questie shows
where to pick up new ones. See [Route planning: questing in a zone](route-planning.md#questing-in-a-zone)
and [preparing for a dungeon](route-planning.md#preparing-for-a-dungeon).

### Why does the route go somewhere that looks wrong, or skip the closest stop?

The route minimises the total time of the whole route, not the distance to the next stop, so
the nearest stop isn't always first. NPCs and mobs with several spawn points get whichever spot
fits the whole route best, and a flight or your hearthstone can make a far stop quicker than a
near one. Hover the stop in the tracker to see the reasoning, or click it (or choose **Go here
next**) to go there first. See [Tracker: using it](tracker.md#using-it).

## Travel

### Does it use flight paths I haven't learned?

No. The route only uses flight points this character knows. The game only shows an addon your
flight points while a flight master's map is open, so open any flight master once on each
continent; until then the route walks there. If a character really has every flight point, turn
on **Assume all flight points are known**. See
[Travel: how flight points are learned](travel.md#how-flight-points-are-learned).

### Does it count boats and zeppelins?

Yes, always, whether flights are on or not. Going to another continent always goes through one,
and the arrow and tracker send you to the dock. The route is planned again when you step off at
the far end. See [Travel: boats and zeppelins](travel.md#boats-and-zeppelins).

### Does it use the Deeprun Tram?

Yes, on Alliance characters, when it's quicker than running, or at least 2 minutes quicker than flying. See
[Travel: the Deeprun Tram](travel.md#the-deeprun-tram).

### Does it use the portal to Darnassus?

Yes, both ways. See [Travel: the Darnassus portal](travel.md#the-darnassus-portal).

### Does it know about my hearthstone and its cooldown?

Yes. The route uses your hearthstone at most once, where it saves the most time, and only when
it's in your bags and off cooldown. QuestRunner never guesses where it goes: bind at an innkeeper
or hearth once so it learns the spot. `/qr debug` says why the hearth isn't used, for example
`hearth: not used - on cooldown (23 min)`. See [Travel: hearthstone](travel.md#hearthstone).

### Why does it walk when flying looks quicker?

Usually it hasn't learned that continent's flight points yet: open a flight master there once.
Walks are also measured in straight lines times the **Ground path factor**, so raise it (try 1.5)
or install Shortest Path Forever. See
[Troubleshooting: the route walks when it should fly](troubleshooting.md#the-route-walks-when-it-should-fly).

## Turning in

### How does auto turn-in pick my reward?

By default it takes the reward that sells to a vendor for the most. Set **Reward choice** to
**Item-level upgrade, else sell price** to take the biggest item-level gain over what you wear,
or to **I choose** to stop at the reward window and pick yourself. Chat says which reward was
taken and why. See [Auto turn-in: rewards](auto-turn-in.md#rewards).

### How do I turn a quest in myself, or stop auto turn-in?

Hold **Shift** while you open the NPC: automation stays off until you close that NPC's windows.
The key can be changed to Ctrl or Alt under **Hold to skip automation**. To stop it for good, turn
off **Auto turn-in when you talk to a finisher** (`/qr set autoTurnIn off`). Quests that cost
money are never turned in automatically. See
[Auto turn-in: doing it yourself](auto-turn-in.md#doing-it-yourself).

## Settings and the screen

### How do I move, resize or hide the tracker?

Drag its title to move it, and drag the bottom-right grip to resize it; right-click the grip to
restore the default size. **Lock tracker position** stops it moving. `/qr list` (or a key
binding, or left-clicking the minimap button) shows and hides it, and **Compact tracker** shows
only the next three stops. See [Tracker: using it](tracker.md#using-it).

### How do I hide the other parts?

Every part has its own switch in `/qr config`: the arrow, the route line and pins on the world
map, the minimap pins and line, the minimap button, alerts and sounds, tooltips and nameplate
icons. `/qr off` turns QuestRunner off entirely. See [Configuration](configuration.md) and the
[settings reference](settings-reference.md).

### How do I reset my settings?

`/qr reset`, or **Reset everything** on the main options page, restores every setting to its
default. Each options page also has **Reset this page**. Resetting doesn't forget your learned
flight points or hearth location. See [Configuration: resetting](configuration.md#resetting).

### Where are my settings saved? Are they per character?

They're in the game's `WTF` folder, so updating QuestRunner never resets them. By default all
characters on the account share one set; turn on **Use character-specific settings** to give a
character its own. Flight points, hearth location and first-login tips are always kept per
character. See
[Configuration: account and per-character settings](configuration.md#account-and-per-character-settings).

## Where it works

### Does it work in dungeons?

Inside a dungeon, raid or battleground the game gives no map position, so QuestRunner keeps the
old route and plans again when you come out. Outside, a finisher who stands inside a dungeon is
routed to the dungeon's entrance, and you can prepare for dungeons with `/qr dungeon <name>`. See
[Route planning: other continents and dungeons](route-planning.md#other-continents-and-dungeons).

### Does it work in a group?

Yes, for your own quest log. `/qr announce`, or **Announce the route to your group** in the route
menu, posts your stops and the time they take to party or raid chat. Elite and group quests are
left out by default; turn off **Skip elite and group quests** to route them. See
[Commands](commands.md#commands).

### Does it plan while I'm on a flight?

No. While you fly, the arrow and tracker show where you'll land, and the route is planned again
when you land. See [Travel: while flying](travel.md#while-flying).

## Problems

### No route appears. What should I check?

Check QuestRunner is on (`/qr on`), Questie is installed and has finished loading, you're not
inside an instance or on a flight, and there's something to route (try `/qr objectives all`).
`/qr debug` says what it's waiting for. See
[Troubleshooting: no route appears](troubleshooting.md#no-route-appears).

### How do I report a bug?

Type `/qr report`, copy what the window shows, and paste it into a new issue on
[GitHub](https://github.com/bcla22/wow-questrunner/issues/new/choose) under **Bug report**. A wrong NPC position, spawn or quest finisher comes from Questie's data, so report
those to [Questie](https://github.com/Questie/Questie/issues). What to include is in
[Troubleshooting: reporting a problem](troubleshooting.md#reporting-a-problem).

## See also

- [Troubleshooting](troubleshooting.md)
- [Commands and key bindings](commands.md)
- [Settings reference](settings-reference.md)
