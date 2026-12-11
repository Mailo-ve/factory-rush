# Map layout

Blueprint: [`map-layout.svg`](map-layout.svg), drawn to scale in world studs, north (-Z) up.
Solid shapes are built; dashed shapes are proposals. Built so far: the field, the lobby, the ring
road, the edge with its distant skyline, the Machine Museum and the Statue Hall.

## Goals
- The area around the match field should feel full, not like an empty baseplate.
- Players can walk all the way around the field. No building may block the loop.
- Feature buildings are things to see between matches, close enough to reach quickly.
- A clear edge to the world, so players never wander onto empty baseplate, and a world that looks
  like it keeps going past that edge.

## Structure, from the inside out
1. **Match field**: 407 x 247, fence plus the 50-tall `FieldBarrier`.
2. **Ring road** (built): a 24-wide road all around the fence, with lamps. It is the main walking
   loop, and players walk 1.5x faster on it (`WorldConfig.ROADS`, `SprintController`). The east
   side widens into the **east corridor** between the fence and the lobby, which joins the lobby's
   west street. That corridor must stay open.
3. **Feature band**: about 138 deep, between the ring road (|z| 158) and the edge buildings
   (|z| 296). It holds the five feature buildings, with ruined city blocks filling the gaps. Every
   door faces the field, and there is room to walk behind every building.
4. **Edge** (built): see below.

## The edge
Built by `tools/generators/BuildBounds.lua` into `workspace.BoundsScenery`. The lines are in
`WorldConfig.BOUNDARY`: x -400 to 340, z -320 to 320, plus the lobby to the east.
- **Edge buildings**: three detailed designs repeat along the line with small changes in size and
  color, so the edge never looks like one copied block:
  - *Brick mill*: brick body, stone pilasters, tall glass bays, rusted sawtooth roof.
  - *Concrete works*: ribbon windows (some lit), floor ledges, fire escape, water tank, rebar.
  - *Gas shed*: corroded metal, roller doors with hazard headers, pipes, lattice tower with a
    red beacon.
  Only the side players see is detailed.
- A **smokestack** at each corner, so players always know where the edge is.
- An **invisible wall** (100 tall) 2 studs outside the buildings, so nobody climbs out.
- The lobby's own buildings close it in to the east. Its **east street** ends at a "ROAD CLOSED"
  barricade (burned tram, sandbags).
- **Distant skyline**: two rows of plain tower silhouettes outside the west, north and south edges
  (no collision, no shadows). The fog fades them, so the city seems to keep going. The lobby's own
  skyline covers the east, and it skips anything inside the edge.

Playable area: 740 x 640 studs plus the lobby. Walking speed is 16 studs/second (26 sprinting) and
1.5x on the ring road, so the museum is about 10 seconds from spawn and the far west building about
35 seconds walking (about 22 sprinting).

## Feature buildings
| # | Name | Where | What players do |
|---|------|-------|-----------------|
| 1 | Machine Museum (built) | north band, top of the east corridor | Every machine at every tier and upgrade, with placards. |
| 2 | Statue Hall (built) | south band, top of the east corridor (mirrors the museum) | Every buyable statue on a pedestal with its rarity, effect and Scrap price, the rarest on a dais, and a counter that opens the statue shop. |
| 3 | Disaster Lab | north band, west | One glass test cell per world event, each with a small looping demo and a placard. Teaches events before a match. |
| 4 | Scrapyard | south band, west | A junk-pile climb (light parkour) to a rooftop, with an easter egg at the top. |
| 5 | Grandstand | west band | Raised seats facing east over the field, to watch live matches between rounds. |

The Statue Hall and the Disaster Lab swapped places from the first draft: the Statue Hall sells
the lobby's statue shop, so it sits close to the lobby.

Easter egg spots (stars on the blueprint) are only candidates. The roadmap already plans
one-time rewards saved per player; that system gets designed and approved separately.

## Build order (each step asks first)
1. Ring road and edge. Done.
2. Move the museum. Done.
3. Feature buildings one at a time. The Statue Hall and Disaster Lab need small server services
   (like `MuseumService`); the Scrapyard and Grandstand are geometry only.
4. Fill the city blocks (reuse lobby building pieces).

## Performance (measured December 2026)
Measured in Play with `SceneAnalysisService` at four player-height views, shadows excluded.
The usual reference is about 800k triangles and 600 draw calls for 60 fps on most devices.

| View | Triangles | Draw calls |
|------|-----------|------------|
| North road, looking at the edge | 6k | 21 |
| Spawn, looking at the field | 331k | 91 |
| Far west corner, looking east | 493k | 103 |
| Museum door, looking south over the field | 730k | 176 |

- The edge buildings and skyline are cheap: plain parts batch well.
- About 700k of the heaviest view is the **field's wire fence**: 136 chain-link meshes (two mesh
  assets, about 3.7k triangles each) plus 136 unions. Swapping the chain-link meshes for flat
  parts with a chain-link texture would cut that view by roughly two thirds.
- Draw calls are far below the reference everywhere.
- Instances in the place: about 8,500.

## Budget
Edge and ring road came to about 1,300 parts (the skyline is 160 of them). Each feature building
should stay around 150-250 parts, city blocks about 400 in total. Lights stay under about 60 in
this area. Measure again after the city blocks.
