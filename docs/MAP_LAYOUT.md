# Map layout (draft)

Blueprint: [`map-layout.svg`](map-layout.svg), drawn to scale in world studs, north (-Z) up.
Solid shapes exist today; dashed shapes are proposals. Nothing here is built yet except
the field, the lobby and the Machine Museum.

## Goals
- The area around the match field should feel full, not like an empty baseplate.
- Players can walk all the way around the field. No building may block the loop.
- Feature buildings are things to see between matches, close enough to reach quickly.
- A clear edge to the world, so players never wander onto empty baseplate.

## Structure, from the inside out
1. **Match field** (exists): 407 x 247, fence plus the 50-tall `FieldBarrier`.
2. **Ring road** (new): a 24-wide road all around the fence, with lamps and benches.
   It is the main walking loop. The east side widens into the **east corridor** between the
   fence and the lobby, which joins the lobby's west street. That corridor must stay open,
   which is why the museum has to move.
3. **Feature band** (new): about 84 deep, between the ring road and the boundary. It holds the
   five feature buildings, with ruined city blocks filling the gaps. Every door faces the field.
4. **Boundary** (new): see below.

## The boundary
Most tycoons use plain tall walls. The plan does the same but dresses it for the art direction:
- A continuous ring of **tall ruined building facades** (40-70 studs), only detailed on the side
  players see, with lower rubble walls in a few gaps so the skyline is not flat.
- A **smokestack** at each corner, so players always know where the edge is.
- An **invisible wall** (100 tall, CanCollide on) on the same line, so nobody climbs out.
- The lobby's own north and south buildings already close it in. Its **east street** gets a
  "ROAD CLOSED" barricade (burned tram, sandbags), and the existing city skyline stays visible beyond it.
- Everything outside the line is unreachable baseplate. Later it can get cheap fog or flat
  backdrop buildings, but no detail.

Playable area: about 620 x 510 studs plus the lobby (boundary at x -330, z +-255). Walking speed is 16
studs/second, and 1.5x on the ring road (`WorldConfig.ROAD_SPEED_MULTIPLIER`), so the museum is about
13 seconds from spawn and the far west building about 30.

## Feature buildings
| # | Name | Where | What players do |
|---|------|-------|-----------------|
| 1 | Machine Museum (built) | north band, east | Moved here, door on the ring road. Its back wall is part of the boundary. |
| 2 | Statue Hall | north band, west | Every statue on a pedestal; ones you do not own shown as dark silhouettes, with their Scrap price. Sells the statue shop. |
| 3 | Disaster Lab | south band, east | One glass test cell per world event, each with a small looping demo (lava floor tile, sparking power supply) and a placard. Teaches events before a match. |
| 4 | Scrapyard | south band, west | A junk-pile climb (light parkour) to a rooftop, with an easter egg at the top. |
| 5 | Grandstand | west band | Raised seats facing east over the field, to watch live matches between rounds. |

Easter egg spots (stars on the blueprint) are only candidates. The roadmap already plans
one-time rewards saved per player; that system gets designed and approved separately.

## Build order (each step asks first)
1. Ring road and boundary (geometry only, one generator `tools/BuildBounds.lua`).
2. Move the museum (change `CONFIG.CENTER` and `CONFIG.YAW` in `BuildMuseum.lua`, re-run).
3. Fill the city blocks (reuse lobby building pieces).
4. Feature buildings one at a time. The Statue Hall and Disaster Lab need small server services
   (like MuseumService); the Scrapyard and Grandstand are geometry only.

## Budget
Rough target: boundary and ring road about 300 parts, each feature building about 150-200,
city blocks about 400. Total new about 1,700, similar to the lobby (about 1,270). Lights stay
under about 60 in this area. Worth checking on a phone after steps 1 and 3.
