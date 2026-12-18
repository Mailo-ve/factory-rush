# PvP: Freeze and Break (spec)

Status: Freeze, Break, the Chaos Console window and bots built, switched off in the live game by
`SabotageConfig.ENABLED` (on in Studio only). Release planned as its own update after launch data
(January 2027). All numbers live in `src/Shared/Config/SabotageConfig.lua`; the values below are the
starting point and will change in playtests.

## Why
Feedback after the first playtests: matches are five players building side by side with no reason to
look at each other. PvP should give a reason to watch rivals and a way to slow the leader, without
letting anyone ruin someone else's match.

## The two moves

| | Freeze | Break |
|---|---|---|
| Where | From your own Chaos Console (a window, no walking) | At the rival's plot: hold E on their machine |
| Hits | Every machine of one type on the target plot, plus the target's character for a moment | Every machine of one type on the target plot |
| Lasts | Wears off on its own (8 s). The owner can thaw early (hold E on a frozen machine) | Until the owner repairs each machine (the normal broken-machine repair) |
| Cooldown | 40 s | 90 s |
| Feel | Quick, constant pressure | A bigger, riskier move: you leave your factory and the owner sees you coming |

Freeze is temporary and remote; Break costs travel time and lasts until repaired. That difference is
what keeps them from being the same thing.

## Limits (both moves)
- **Free.** Match cash is not a real limit (the win is on money earned, spending never sets you back),
  so cooldowns and travel time are the limits.
- **Never Robux.** No paid freezes, no Disaster Key cost (keys can be bought), nothing that buys an
  advantage over another player. Freeze styles (ice, slime, electric) can be sold as cosmetics later.
- **Locked for the first 90 s** of a match, so everyone gets a start.
- **Shield after being hit:** 45 s where nobody can hit that player again. Shown on the target list.
- **Last place cannot be hit.** Nobody gets kicked while down.
- **Character freeze is short (2.5 s)** and skipped while a hazard event (evacuation, Floor Is Lava)
  is running, so a freeze can never cause a death.
- The server checks everything: in a match, attacker at their own Chaos Console (Freeze) or at the machine (Break), target in the match,
  cooldown, shield, lock, last place, and that the target has that machine type running.

## Freeze details (step 1, built)
- A frozen machine type earns nothing until it thaws: its efficiency counts as 0 in
  `MachineService.recalculateIncome`. A frozen Assembler also stops boosting Harvesters.
- The machines keep their efficiency and decay as normal; a broken machine stays broken.
- The owner thaws early by holding E on any frozen machine of that type (the Service prompt reads
  "Thaw" while frozen). That thaws the whole type.
- Everyone sees it: frozen machines and the held character get the `SabotageFrozen` tag (ice tint,
  frost; machine gears stop).
- The target gets a notice naming the attacker and the machine type; the attacker gets a confirmation.

## Break details (built)
- Every machine gets a Break prompt (hold E, 2.5 s). Each player sees it only on rivals' machines,
  and sees Service and Upgrade only on their own (`RivalPromptController`, a local `Enabled` change).
- Starting the hold warns the owner ("X is breaking your Harvesters!"), at most every 4 s.
- Finishing it breaks down every running machine of that type; the owner repairs them as usual.
  Breaking a frozen type thaws it first.

## Chaos Console window
The plot's `KeyMachine` part is shown to players as the Chaos Console (`SabotageConfig.CONSOLE_NAME`).
With PvP on, its prompt opens a window instead of using a key straight away:
- **KEYS tab:** every key item the player owns (from `ItemConfig`, anything with
  `usedAt = "KeyMachine"`), each with a USE button. New key items show up with no UI work.
- **FREEZE tab:** each rival with their machine types; shields, last place, your Freeze cooldown and
  your Break cooldown are shown.
With PvP off, the prompt works exactly as before (Insert Key).

## Overclock (built, OVERCLOCK tab)
The console's third tab, and the one that needs no rival: push one of your own machine types past
its limits. +50% income from that type and x1.3 walk and sprint speed for 15 s, 60 s cooldown
(`OverclockConfig`, `OverclockService`). The price comes after: those machines lose 20 efficiency and
each has a 25% chance to burn out (break down). Machines glow orange and their gears race
(`OverclockController`, `MachineGearController`); the speed is the `SpeedBoost` player attribute that
`SprintController` multiplies by. A frozen type cannot be overclocked. Bots do not use it yet.

## Bots (built)
Most launch matches are one or two people plus bots, so bots must take part:
- Hard bots attack every 35-60 s, aiming at the leader they are allowed to hit. About a third of
  attacks are a Break: the bot walks to the machine and holds it like a player (same warning, same
  wait). The rest are Freezes from its own console. Normal bots never attack.
- Bots never target a player in their first few matches (same rule as Hard bots: 10+ wins).
- Bots thaw their own machines after a short reaction delay.

## Later ideas (not agreed yet)
- **Specific event keys** (Blackout Key, Lava Key...): `ItemConfig` already supports
  `effect = { type = "triggerEvent", eventId = ... }`; they would appear in the KEYS tab by themselves.
- **Key chests** that give a random key, random being common. Fine as a free reward (wins, daily streak,
  level road). **A chest bought with Robux is a paid random item**: it needs a PolicyService check, the
  odds shown before buying, and the owner's approval before it is built.
- Defences on your own plot (a short anti-freeze shield you can trigger), traps, freeze styles.

## Build order
1. Freeze on the server: rules, income, thaw, character freeze. Chaos Console window. (done)
2. Break at the rival's plot. (done)
3. Bots. (done)
4. Playtest and tune with real players, recheck the content questionnaire, then release.

## Files
- `Shared/Config/SabotageConfig.lua`: switch and every number.
- `Server/Services/SabotageService.lua`: the rules and freeze state for the current match.
- `Server/Services/KeyMachineService.lua`: the prompt opens the window; keys and freeze requests.
- `Server/Services/MachineSpawnService.lua`: the Break prompt on every machine.
- `Server/Managers/BotManager.lua`: bot attacks and thawing (`findAttack`, `findThaw`).
- `Client/Controllers/ChaosConsoleController.lua`: the window.
- `Client/Controllers/FreezeController.lua`: the ice look on machines and characters.
- `Client/Controllers/RivalPromptController.lua`: which machine prompts each player sees.
