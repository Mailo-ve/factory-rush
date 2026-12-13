# Statues: design spec (v1)

Players spend Scrap (the soft currency from daily rewards and matches) on statues. One statue is
displayed on the player's plot (the existing statue spot), and it grants a small bonus. This gives
players a reason to come back daily, something to collect, and something to show off, without
hurting match fairness.

Status: phases 1-5 built (shop, bonuses, reveal, models, match Scrap). The lobby gallery is still to do. Per CLAUDE.md, this adds a new system and a
saved-data field, so propose the plan and wait for a yes before phase 1.

## Decisions and reasons

1. **Whole statues, not parts (v1).** Part collecting needs drop sources, a partial-inventory UI
   and more saved data, and it delays the first payoff. Whole statues ship faster. If we want the
   long-term "build it up" feel later, add upgrade tiers per statue (an integer per owned statue)
   instead of loose parts.
2. **One statue spot = one active statue.** The single spot is a natural cap: only one bonus is
   active at a time, so stacking cannot break balance, and choosing which statue to display is a
   real (small) decision.
3. **Two kinds of bonus.**
   - *Match bonuses*: small, hard-capped at +/-5% (income for ONE machine type, slower maintenance
     decay, faster construction). They never decide a match on their own.
   - *Meta bonuses*: affect progression only (more Scrap from matches, more Scrap from the daily
     reward, later XP). These can be larger (10-20%) because they do not change who wins.
   Most statues should be meta or cosmetic; only a few touch the match.
4. **Scrap is earn-only.** Never sell Scrap or statues-with-match-bonuses for Robux. If a statue is
   sold for Robux, it must have no match bonus (cosmetic only, or meta only). This keeps the game
   fair and avoids pay-to-win. Revenue comes from cosmetic statues and keys.
   This rule is up to discussion, let's have it in mind but not feel chained by it.*
5. **Bonuses are locked in at match start.** Snapshot each human's equipped statue when the match
   starts. Changing the equipped statue mid-match (in the lobby, or by dying/respawning) only
   affects the next match.
6. **Bots have no statues.** Bots are filler; they use the same systems but get no cosmetic or
   bonus. Use `ParticipantService.isBot` to skip them.
   Or, better yet, give them a bot statue of a robot, and a default power.
7. **Server decides everything.** Buying, equipping, bonus lookup and spawning the model are all
   server-side. The client only shows the shop and sends requests.

## Starter catalog (all numbers are tunable in config; prices raised about 2.5x in December 2026)

| Id | Name | Rarity | Cost (Scrap) | Bonus |
|----|------|--------|--------------|-------|
| RivetRob | Rivet Rob | Common | 400 | +5% Scrap from matches |
| ChimneyGargoyle | Chimney Gargoyle | Common | 500 | -5% maintenance decay rate |
| HarvesterIdol | Harvester Idol | Uncommon | 1000 | +5% Harvester income |
| AssemblerIdol | Assembler Idol | Uncommon | 1250 | +5% Assembler income |
| FabricatorIdol | Fabricator Idol | Uncommon | 1500 | +5% Fabricator income |
| FoundryForeman | Foundry Foreman | Uncommon | 1750 | -5% breakdown chance (a cost or time bonus came too late, since most buying happens before the reveal) |
| TeslaSentinel | Tesla Sentinel | Rare | 3750 | +15% Scrap from matches, +10% from daily reward |
| LuckyCog | Lucky Cog | Rare | 3000 | +10% resource cache payout (its own 10% cap) |
| GildedGearIdol | Gilded Gear Idol | Legendary | 10000 | +50% Scrap from the daily reward (meta only) |

Names are placeholders. Keep them industrial and a little ominous to match the lobby art direction.
The statues stand on the `VictoryMachine` part in `workspace.PlotTemplate`. The bot statue is `ScrapBot` (cosmetic, not for sale). Caps are per effect type: `StatueConfig.EFFECT_CAPS`.

## Scrap economy (starting values, put in config)

- The daily reward table in `DailyRewardConfig` averages about 135 Scrap per day, so a Common
  statue is reachable in about 2 days and a Legendary in about a month of casual play.
- Add Scrap from matches so players who miss a day still progress: a small amount for finishing a
  match and a larger amount for winning. Matches with no other human (bots only) give same amount.
- Watch for inflation: Scrap needs sinks. Statues are the first sink; cosmetics are the next.

## Data

Add to the saved player data (`DataService.getDefaultData` and the `PlayerDataService.initPlayer`
fill-missing-fields path):

```lua
statues = {
    owned    = {},      -- map of statueId -> true
    equipped = false,   -- statueId or false (use false, never nil, so the key is kept)
},
```

Changing the saved data shape needs my approval first (see CLAUDE.md). A single
`PlayerDataService.save` at the end of each action, as `CurrencyService` already expects.

## Config: `src/Shared/Config/StatueConfig.lua`

One entry per statue, same pattern as `ModifierConfig` (an `effects` list), so new bonuses need no
code changes unless they introduce a genuinely new effect type.

```lua
{
    id          = "HarvesterIdol",
    name        = "Harvester Idol",
    description = "...",
    rarity      = "Uncommon",
    cost        = 400,
    model       = "HarvesterIdol",     -- ReplicatedStorage.StatueModels.<model>
    effects     = {
        { type = "incomeMultiplier", machineType = "Harvester", value = 1.03 },
    },
}
```

Effect types: `incomeMultiplier` (needs machineType), `maintenanceMultiplier`,
`breakdownMultiplier`, `resourceMultiplier`, `scrapMatchMultiplier`, `scrapDailyMultiplier`.
Reserve a name for `xpMultiplier` for later. Put the caps (max in-match bonus) and the match Scrap
amounts in config too. No numbers in code.

## Server: `StatueService` (new, single owner of statue state)

Exposes roughly: `getOwned`, `getEquipped`, `buy(player, id)`, `equip(player, id)`,
`lockForMatch(players)`, `release(player)`, `getMultiplier(player, effectType, machineType)`,
`spawnOnPlot(player, plotModel)`, `init()`.

- `buy`: id must exist in config, not already owned, enough Scrap. Deduct and grant in memory, then
  one save. Must be safe against a double-click or duplicate request (check ownership first).
- `equip`: must be owned. Equipping is a lobby action. It applies at the next match start.
- `lockForMatch` snapshots each human's equipped statue's effects. `getMultiplier` returns 1 for
  bots, for players with no statue, and for any effect the statue does not have.
- Missing piece: `CurrencyService` can only `add`. Add `spend(player, currencyId, amount)` that
  returns false if the balance is too low and never goes negative.

Integration points (each reads `StatueService.getMultiplier`, nothing else knows about statues):
- `MachineService.recalculateIncome`: multiply per machine type, alongside the existing
  `ModifierManager` multipliers.
- Maintenance decay (`PadService.decayAllPads`) and the construction timer: multiply.
- `ResourceService` cache payout: multiply.
- `MatchManager` end of match: grant match Scrap, scaled by `scrapMatchMultiplier`.
- `DailyRewardService`: scale the claim's Scrap by `scrapDailyMultiplier`.
- `MatchManager.startMatch` calls `lockForMatch`; cleanup calls `release` and removes the model.

## Spawning the statue

- The plot already has a designated statue spot
- On match start, clone `ReplicatedStorage.StatueModels.<model>` to the spot. Models need a
  PrimaryPart. If nothing is equipped, show an empty pedestal or nothing.
- Spectators outside the fence should be able to see statues, so make them look good from a
  distance (silhouette, color, a faint glow for rarer ones).
- If you can, give them a little spawn animation or something. 
- Idea: Making them spawn a minute into the game to emphasize their existance would be good. Maybe displaying a message with the animation.
This way we can give better statues a better animation, like lightning or something. Give feedback and thoughts on this idea.

## Client and UI

- Use the existing patterns: `UIBuilder` creates the elements, a controller/service connects them.
- **Statue shop** opens from a world interaction (ProximityPrompt) at the lobby's cosmetics stall
  (`Slot_Cosmetics` in `LobbyScenery.Slots`). Replace the shuttered cosmetics stall with a live one.
  Show a grid of cards: name, rarity, cost, bonus text, and a ViewportFrame preview of the model.
  Unowned statues the player cannot afford yet show as dim cards; show the Scrap balance.
- Buttons: Buy, Equip. Use the existing `NotifyEvent` toast for results ("Not enough Scrap").
- Nice to have: a statue gallery in the lobby that shows owned statues and silhouettes of unowned
  ones, with a collection count. This is a cheap retention hook.
- Remote: one `StatueEvent` with actions like `REQUEST_STATE`, `BUY`, `EQUIP`. The server validates
  everything and replies with state. Never trust ids, prices or ownership sent by the client.
- We can work on the gallery/display room later.

## Studio work needed

- A `ReplicatedStorage.StatueModels` folder (ReplicatedStorage so the shop can preview them) with one model per statue (PrimaryPart set). 
  Start placeholder statues generated by a script (like `BuildLobby_v2.lua`), replace with
  nicer ones if they are not cool enough. (I will have to find somewhere to get them)
- The cosmetics stall: a named part in `workspace.Lobby` for the vendor prompt. Do it Claude pls.

## Out of scope for v1

- Statue parts, upgrade tiers, set bonuses, Robux-sold statues, trading, a second statue slot,
  XP (no XP system exists yet), a post-match bonus wheel.

## Build order (commit each step; tell me what to test)

1. Config, saved data, `CurrencyService.spend`, `StatueService` buy/equip. Test by script/prints.
2. Lock at match start, apply bonuses, spawn the model on the plot, clean up at match end.
3. Shop UI at the cosmetics stall with previews.
4. Placeholder models and the lobby gallery.
5. Match Scrap rewards and the daily-reward multiplier.

## Test checklist

- Buy with enough Scrap, with too little, twice quickly, an unknown id, an already-owned id.
- Equip, rejoin, and confirm the equipped statue and owned set persist.
- Bonus applies in the match it was locked for, and not if swapped mid-match.
- Bots get no bonus and no statue.
- The model appears on the plot at match start and is gone at match end.
- Meta bonuses change Scrap rewards only, and match bonuses stay within the config caps.
