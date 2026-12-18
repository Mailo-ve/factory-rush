# Factory Rush: notes for Claude Code

Multiplayer Roblox tycoon by a CS student (UTEP). Players queue in a lobby, get a plot in a shared
fenced field, build and upgrade machines to earn money, and the first to the win amount takes the
match. Server-authoritative. Mid-match world events add chaos.

## Goals right now
1. **Finish a game that engages players and earns some Robux.** The foundation (matches, economy,
   events, purchases) is done. The focus is the map and visuals, bots so lobbies are never empty,
   engagement hooks (daily rewards, progression, cosmetics, events), and a polished game page.
2. **It is still a resume project.** Keep the code clean and the architecture rules below intact so
   the owner can explain it in an interview. Do not pile hacks on top of the structure.

## How to work with me
I want to move fast and still keep learning. Do the work, but teach as you go.
- **Small and medium changes: just do them**, then give a short report: what changed, why, and what
  to check in the diff. One or two sentences of reasoning per change is enough.
- **Ask first, with the plan, for:** a new system or manager, anything that changes gameplay rules
  or balance, anything touching purchases, Robux prices, saved data (DataStore shape), or the
  Studio objects listed below, and any deletion. Describe the approach and the files, then wait.
- When you use a Luau or Roblox concept that is not obvious (a metatable, a race condition, a
  service), add a 1-3 line explanation. Skip anything I have already seen in this repo.
- End bigger tasks with "what I would review": the 2-3 files or functions worth reading carefully.
- No emojis in code, UI text, or commit messages.
- If a request is ambiguous, ask one short question instead of guessing.
- Tell me when something I asked for is a bad idea, and say why.

## Git
- Commit locally in small steps. **Never push.** I review and push myself.
- Conventional Commits: `feat:`, `fix:`, `refactor:`, `docs:`, `chore:`. Short subject, say what and why.
- Do not commit binaries or place files. `tools/` holds a Rojo binary; leave it alone.

## Tech and layout
- Luau, Roblox Studio, **Rojo 7.7** (`default.project.json`), GitHub repo `Mailo-ve/factory-rush`.
- Rojo syncs `src/Server` -> ServerScriptService.Server, `src/Shared` -> ReplicatedStorage.Shared,
  `src/Client` -> StarterPlayer.StarterPlayerScripts.Client.
- **World geometry lives in the .rbxl place file, not in git.** Rojo only syncs scripts. Never
  overwrite scripts through the Studio connection; edit script files in the repo.
- If a change does not show up in Studio, Rojo is probably not connected or not serving. Check that
  first before debugging the code.
- `src/Server`: `Managers/` (Match, Queue, Plot, Modifier, WinCondition, Event), `Services/`
  (Economy, Machine, MachineSpawn, Pad, Resource, Data, PlayerData, Inventory, Purchase, Shop,
  KeyMachine, Notification, PlotSetup, Statue, Overdrive, MatchStats, Progression, Leaderboard, ScrapCrate, Title,
  Floor, ScrapVendor, Sabotage, Overclock,
  AnalyticsLogger, PlayerMilestones, Guide, Settings, Museum, StatueHall, BadgeAward, VictoryEffect), `Util/` (SignPlate, CosmeticStore),
  `Network/` (RemoteEvent
  setup and handlers),
  `Packages/` (vendored third-party code: ProfileStore, Apache 2.0, license in `docs/third-party/`;
  do not edit it, replace the file to upgrade).
- Saves: ProfileStore with session locking. `DataService` owns the store and the save template
  (add new saved fields there); `PlayerDataService` owns the per-player sessions. Mutate the
  table from `PlayerDataService.get()` and call `save()`; Robux receipts use `saveAndConfirm()`.
- `src/Shared`: `Config/` (all tunable numbers), `State/`, `Classes/` (Machine, Plot), `Types/`.
- `tools/generators/`: world generators. Rojo syncs the folder to `ServerStorage.Generators`; run one
  from the command bar with `require(game.ServerStorage.Generators.<Name>:Clone())`. Each file ends
  with `return true`. New generators sync without restarting Rojo.
- `src/Client`: `UIBuilder.lua`, `Services/UIService.lua`, `Controllers/`.

## Architecture rules (keep these)
- **Server decides everything.** The client displays and requests; it never decides money,
  queue membership, match start/end, plots, rewards, or purchases. Validate every RemoteEvent on the
  server.
- Managers / Services / EventHandlers each have one clear owner. No duplicate sources of truth.
  Do not put matchmaking or game logic in `Main.server.lua`; it only wires `init()` calls in order.
- **No hardcoded gameplay numbers.** Values live in `src/Shared/Config/*`. Read the config files
  for current values; do not copy numbers into other files or this document.
- Match flow: WAITING -> COUNTDOWN -> PLAYING -> ENDING -> WAITING. One match per server.
- Developer products: `ProcessReceipt` is set once in `PurchaseService.init()`. Record the purchase
  ID before granting the item so receipts stay idempotent.
- Anything new that grants value (daily reward, cosmetic, spin) must be granted by the server and
  saved through the existing data services, and must be safe against double-claiming.

## Luau gotchas I have hit repeatedly
- `local` is not hoisted: define a function before the code that calls it.
- Setting a table key to `nil` deletes it. Use `false` when you need an "empty" marker.
- `task.cancel` on the currently running thread errors. Guard with `coroutine.running() ~= thread`.
- Circular `require`s: use a lazy getter function, not a top-level require.
- `ScreenGui` uses `.Enabled`; `Frame` uses `.Visible`.
- `WaitForChild` on something that never exists does not error. It yields forever with one warning
  ("Infinite yield possible"), which silently blocks everything after it. Watch for leftovers.
- ProximityPrompt `RequiresLineOfSight` defaults to true. Set it false for machine prompts.
- A `.server.lua` file cannot be `require`d. Shared code must be a ModuleScript.
- Studio DataStore needs "Enable Studio Access to API Services" turned on.

## Studio objects the code depends on (names must stay exact)
- `workspace.Lobby` containing `Spawn`, `QueueArea` (has the queue ProximityPrompt), `KeyVendor`
  (ShopService attaches the Buy prompt to it), `DailyRewardBooth` (DailyRewardService attaches
  the Daily Reward prompt to it), `StatueVendor` (StatueService attaches the statue shop prompt to it).
- `workspace.Plots` and a plot template with 8 plots; each plot has `KeyMachine` (a part).
  Pads are named like `HarvesterPad1`. Only parts named `Platform` count for Floor Is Lava.
  `VictoryMachine` (a part) is the statue pedestal at the back of each plot.
- `ServerStorage.MachineModels.<MachineType>` (model with PrimaryPart).
- `ReplicatedStorage.StatueModels.<model>` (model with PrimaryPart; optional, a placeholder is used
  when missing). In ReplicatedStorage because the shop previews them on the client.
- `workspace.ResourceSpawnPoints`, `PowerSupplyA`, `PowerSupplyB`, `SafeZone` (events).
  `SafeZone` is a long flat strip. The evacuation check is a rectangle in the part's local space.
- Do not rename, delete, or reparent these without asking.

## The world: lobby and field
- Match field: wire-fenced, spans about x +-203.5, z +-123.5, centered at the origin. Players
  outside the fence can watch a match but not enter.
- Lobby: center about (360, 0), 160 x 144 studs, east of the field. Spawn and the PLAY queue gate
  sit together on the west side; feature kiosks ring the Tesla coil. West street runs to the field
  fence; east street leads to the open city. Everything decorative is generated by
  `tools/generators/BuildLobby_v2.lua` (run once from the Studio command bar) into `workspace.LobbyScenery`:
  Boards (`LeaderboardWins`, `LeaderboardMoney`), `Slots` (empty markers: `Slot_Keys`,
  `Slot_Cosmetics`, `Slot_Daily`, `Slot_Roulette`), plus buildings, Tesla coil, queue gate.
  The `Slot_Cosmetics` kiosk is live and sells statues (titled STATUES).
- Field decor is generated the same way by `tools/generators/BuildField.lua` into `workspace.FieldScenery`
  (paving, walkways, junk piles, fire barrels, street lamps). It also restyles the material and
  color of `Baseplate`, `SafeZone` and `PlotTemplate.Platform` (never their size or name).
  Unused decor ideas are kept in `docs/FIELD_DECOR_IDEAS.md`.
- Map edge and ring road: `tools/generators/BuildBounds.lua` builds `workspace.BoundsScenery` (ring road around
  the fence, boundary buildings, corner smokestacks, east street barricade, invisible walls, and a
  distant skyline outside the edge). The edge itself is `WorldConfig.BOUNDARY`; the lobby skyline
  skips anything inside it. The road
  rectangles live in `WorldConfig.ROADS`; `SprintController` gives a speed boost on them.
  Layout plan: `docs/MAP_LAYOUT.md` and `docs/map-layout.svg`.
- Machine Museum: `tools/generators/BuildMuseum.lua` builds the hall into `workspace.MuseumScenery`, on the
  north side of the ring road (its back wall is part of the boundary). It is geometry plus empty markers
  (`Exhibits`: plinths and placards with `MachineType`/`Stage` attributes); `MuseumService` fills
  them at server start from `MachineModels`, `MachineConfig` and `UpgradeConfig`. Display only.
  Upgrade looks (branch accent colors) live in `MachineLookConfig`, applied by `Shared/Util/MachineLook`.
- Machine animations (client only, moved by code): `MachineAnimationController` draws building, upgrading,
  breaking and repairing; `MachineGearController` turns the gears of working machines. Both follow attributes
  that `MachineSpawnService` sets. Looks, limits and the on/off switch are in `MachineAnimConfig`. A new machine
  model needs an entry there (parts that fly off, gears). Scripts inside machine models are removed at spawn.
- PvP (built, off in the live game until `SabotageConfig.ENABLED` is true): `SabotageService` owns the rules,
  Freeze and Break. Players see the plot's `KeyMachine` part as the Chaos Console; with PvP on its prompt opens
  `ChaosConsoleController` (KEYS, FREEZE and OVERCLOCK tabs; Overclock is `OverclockService`). `FreezeController` draws the ice, `RivalPromptController`
  shows the Break prompt only on rivals' machines, and Hard bots attack too. Design: `docs/PVP_SPEC.md`.
- Statue Hall: `tools/generators/BuildStatueHall.lua` builds `workspace.StatueHallScenery` on the
  south side of the east corridor (mirrors the museum). `StatueHallService` fills its pedestals at
  server start from `StatueConfig` (rarest on the dais) and puts the statue shop prompt on
  `Exhibits.ShopCounter` through `StatueService.attachShopPrompt`. Museum and hall signs share
  `Server/Util/SignPlate`.
- Placeholder lots: `tools/generators/BuildConstruction.lua` builds `workspace.ConstructionScenery`, fenced
  construction sites (Disaster Lab, Scrapyard, Grandstand) and repair sites (city blocks) on the empty
  lots from `docs/MAP_LAYOUT.md`. Remove a site from its `SITES` list and re-run once the real building is in.
- Street props: `tools/generators/BuildStreetProps.lua` builds `workspace.StreetPropsScenery` (parked cars,
  bins, crates, drums, roadworks) on clear ground. Run it last, after the other generators. It also makes
  `StreetPropsScenery.CrateSpots`, the markers where `ScrapCrateService` spawns Scrap crates (daily cap per player).
- Scrap dealer: `tools/generators/BuildScrapVendor.lua` builds `workspace.ScrapVendorScenery` (cardboard-box home,
  cart, crate counter, optional NPC "Rusty" via `CONFIG.SHOW_NPC`) outside the lobby's west arch.
  `ScrapVendorService` puts the "Buy Scrap" prompt on its `VendorCounter` part (keep that name); the bundles
  are `ProductConfig` entries with `shop = "ScrapVendor"`.
- The script deletes and rebuilds `LobbyScenery` and tagged Lighting objects each run. Tweak its
  CONFIG block and re-run for lobby changes instead of hand-editing generated parts, unless I ask.
- Art direction: destroyed industrial city where people ran experiments and there is a war.
  References: Peaky Blinders (smoky brick, iron girder bridges, fog) and COD Zombies maps
  (ruined halls, embers, electrical experiments). Foggy blue-gray dusk, warm firelight and lamps,
  blue Tesla-coil accents. Machines evolve toward industrial-futuristic (neon accents) as upgraded.
- Planned lobby features: cosmetics shop, roulette/casino, daily rewards, leaderboards,
  easter eggs. Unfinished ones are shuttered "coming soon" stalls.

## Working through the Studio connection (Roblox_Studio MCP)
- Tell me what you will change before changing anything outside `LobbyScenery`. Never delete parts
  you did not create. Do not touch the gameplay-critical objects above beyond what I ask.
- Wrap larger edits in `ChangeHistoryService` waypoints so Ctrl+Z undoes them in one step.
- Work one zone at a time. Take a screenshot after a finished piece, not after every tweak.
  Screenshots and large scene dumps use the most of my usage allowance (I am on a $20 plan).
  Prefer small queries.
- After running a script, read the Studio output for errors before saying it worked.
- Keep generated parts reasonable (mobile players matter). Mention if a change adds a lot of parts.

## Monetization and engagement
- Disaster Key is a Developer Product that grants an item; players also earn one every 5 wins.
  It is a paid random item under Roblox policy (`paidRandom` in `ProductConfig`): `ShopService` checks
  `PolicyService` and `KeyShopController` shows the odds before the purchase. Keep the odds in sync with
  `EventManager.triggerRandomEvent` (equal chances) if that ever changes.
  Keys are used at the per-plot `KeyMachine` and trigger a random world event.
- No trading or gifting exists (the product is declared as having none). If that ever changes,
  Roblox price-level checks must be added first.
- Roblox has rules about paid random items. A free daily spin is safe; **do not add any Robux-paid
  random reward without checking current Roblox policy and asking me first.**
- Keep rewards fair: cosmetics and chaos items are fine to sell, direct match-winning advantages
  are not.

## Roadmap (rough order)
1. Finish the lobby and open-city map.
2. Bots so a lobby can always start a match (design agreed in conversation; see below).
3. Daily rewards with a streak (done: Scrap currency + key on day 7). XP/levels and win titles
   (done: `ProgressionService`, level road panel from the badge; level rewards are defined once
   in `Progression.rewardsForLevel`, extra ones go in `ProgressionConfig.MILESTONES`).
   Statues (done: Scrap shop at the lobby kiosk, one per plot, small capped bonuses; see
   `docs/STATUES_SPEC.md`). Matches pay Scrap too.
4. Cosmetics, in this order. Each one is earned with Scrap or unlocked on the level road:
   1. **Plot decor** (priority): flags, lamps, barrels, banners placed on your plot.
      Plot floors are in (`FloorService`, `FloorConfig`, COSMETICS button): Scrap floors are saved in
      `floors.owned`; Robux floors are Game Passes, owned on Roblox's side and never saved.
   2. **Victory effects** (built, off in the live game until `VictoryEffectConfig.ENABLED` is true):
      `VictoryEffectService` picks the winner's effect, `VictoryEffectController` draws it on each client
      before the results open. Buying and equipping is `Server/Util/CosmeticStore`; use it for new
      cosmetics, and move `FloorService` onto it after launch. New kinds get a tab in `CosmeticsController`.
   3. **Choosable titles** (done: `TitleService`, `TitleConfig`, TITLES window next to SETTINGS;
      unlocks are computed from saved stats, never stored as a list).
   4. Later: trails, nameplate styles, and machine skins (most art per item, so last).
   Then lobby vendors for them.
5. Leaderboard boards wired to real data (done: `LeaderboardService`, all-time wins and lifetime
   earnings; weekly boards later, once there are enough players to fill them).
6. Weekly rotating modifiers and seasonal events; game page icon, thumbnails and description.
7. Balance pass (upgrade Branch A vs B) and a full end-to-end playtest of the whole loop.

## Next up (agreed order, December 2026)
1. **Sound and music**: lobby and match music, ambient city sound, sound effects for building,
   upgrading, events, money and winning. Audio comes from the Creator Store (licensed for use).
2. **Fill the map**: shrink the walkable area with a ring of tall ruined buildings plus invisible
   walls, fill the space with city blocks in the lobby's style, a statue hall that shows every
   statue, and hidden easter eggs (one-time rewards, saved per player).
3. **Plot decor** cosmetics (roadmap 4.1).
4. **Going public**: thumbnails, icon, description, content questionnaire, genre, devices,
   Disaster Key icon and price, then switch the game to public.
Keep playtesting full matches in between; the first-match guide and analytics need a real match.

## Bots (decided direction, details to be designed before building)
- Two or three AI "players" with different strategies, used to fill a match when too few humans
  queue. They go through the same server systems as players (plots, economy, machines) so there is
  one source of truth. Design questions (when they fill, whether they count toward progression, how
  they are labeled) get settled with me before implementation.
