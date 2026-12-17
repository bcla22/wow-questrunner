# Auto turn-in

When you talk to a quest finisher, QuestRunner turns in the ready quests and picks a reward for
you. You still open the NPC yourself: the game requires a real click or key press for that. From
there it does the rest.

Settings are on the **Auto turn-in** page (`/qr config turnin`). See the
[settings reference](settings-reference.md#auto-turn-in).

## What it does

When you open an NPC (their chat window or quest list), QuestRunner:

1. picks a completed quest that's allowed (see below),
2. completes it,
3. picks a reward if there's a choice, and takes it,
4. moves on to the next completed quest at the same NPC, until none are left.

A quest that fails to complete isn't retried in the same conversation, so it never gets stuck in
a loop.

## Which quests

**Which quests** (`autoTurnInScope`):

| Choice | Turns in |
|---|---|
| **Only quests in the route** (`route`, default) | Quests that are in the current route, and those left out only because their stops are in [another zone](route-planning.md#only-the-zone-youre-in) |
| **Any completed quest** (`any`) | Every completed quest the NPC takes, routed or not |

It never auto-completes:

- quests and NPCs on **Questie's auto turn-in blocklists**, which Questie keeps for its own
  auto-complete (used when the installed Questie provides them),
- a quest that **costs money** to complete. Chat says "not auto-completing a quest that costs
  money."

## Doing it yourself

Hold **Shift** (or the key set in **Hold to skip automation**, `skipModifier`: Shift, Ctrl, Alt
or None) while opening the NPC. Automation stays off until you close that NPC's windows.

## Rewards

**Reward choice** (`rewardRule`):

| Choice | Picks |
|---|---|
| **Highest sell price** (`vendor`, default) | The reward that sells to a vendor for the most |
| **Item-level upgrade, else sell price** (`upgrade`) | The reward with the biggest item level gain over what you have equipped in that slot (the weaker of two for rings, trinkets and one-handers), if any is an upgrade and usable by you. Otherwise the highest sell price. |
| **I choose** (`manual`) | Stops at the reward window and lets you pick. Quests without a choice are still completed. |

Chat says which reward was taken and why, for example
`reward: [Fargodeep Pickaxe] (upgrade, +4 item level)`. If the item information hasn't loaded
after a couple of seconds, QuestRunner says "could not read reward info; choose the reward
yourself."

> [!NOTE]
> Item level is a rough guide for upgrades. It doesn't weigh stats, armour type or your spec. Use
> **I choose** if you care about the details.

## Questie's own auto-complete

If Questie's auto-complete is also turned on, both addons try to turn in, and QuestRunner warns
you in chat a few seconds after login:

> Questie's auto-complete is also on; both will try to turn in. Turn one off (or disable this
> warning in /qr config).

Turn off one of them, or turn off **Warn if Questie's auto-complete is also on** (`questieWarn`)
if you want both.

## See also

- [Guidance: soft targeting](guidance.md#interact-key-soft-targeting): talk to NPCs with the
  Interact key
- [Settings reference: Auto turn-in](settings-reference.md#auto-turn-in)
