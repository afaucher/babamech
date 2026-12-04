# The spine, the tram and the bulkhead doors

Status: design proposal 2026-11-25; **built on the 40 m plan 2026-11-27**: Missions' SectionPlan has the 10 | 14 | 6 |
10 spine, road / tram door gates and the ramp slope runs; section 3 (lane directions and markings), section 4 (bulkhead
doors, R2.11a), section 5 (tram, station) and the ramp-end rule (R2.17, "Ramp ends" below) are in on it. Environment leads the geometry; Missions owns the section plan
(lanes, gate kinds, entry, extraction). Replaces the spine / portal parts of `mission-section.md` §3, §6, §8 and
`city-ramps-and-stack.md` §9 (extraction portal) once built.

## 1. Fiction (user, 2026-11-25)
- The crew's ship docked with the station, perhaps by force. Between habitat sections are docking and cargo areas
  behind sealable blast doors, so each section can be locked down. The docking area is **not built**.
- The doors are normally open and traffic flows through. They close in an emergency, like a boarding: every **road**
  door is shut for the whole mission.
- The crew comes in through one road door and leaves through another.
- The tram normally runs round the whole ring. It has its own door, too narrow for a mech. **The train runs only while
  its own door is open**; that door can stay open in a lockdown.
- "The station is NOT designed for our game": doors, station and signs are civic fittings. No mission state on them.
- No blue curtain anywhere.

## 2. Spine cross-section: 50 m -> 40 m
Today: `ramp_a 10 | avenue 18 | rail 12 | ramp_b 10` = 50 m, a four-lane highway with two tracks, on every deck.

Proposed (same lane ids, new widths; west to east):

```
        ramp_a 10        |        avenue 14         |  rail 6  |      ramp_b 10
  service road, 2-way    |  main road, 2-way        |  tram    |  service road, 2-way
 |0.5| 4.5 v | 4.5 ^ |0.5|1| 4 v |  4 median | 4 ^ |1|1.5|3|1.5|0.5| 4.5 v | 4.5 ^ |0.5|
                                    (turn pocket)       track
   v = traffic towards +s (drives in the -x half of its road: right-hand traffic, as LifeTraffic)
   ^ = traffic towards -s
```

- **Main road, 14 m**: one lane each way (4 m), a 4 m centre strip, 1 m edges. The centre strip is the planted median
  between junctions and becomes a painted left-turn pocket for the last 28 m before each junction. 14 m is the
  arterial width, so **the spine's bulkhead door is the ordinary road door** (12.8 x 9 m clear) and the 48.8 x 14 m
  spine gates go.
- **Tram strip, 6 m**: one track on its centre line (car 3 m, 1.5 m clear each side). Only the tram deck has track; on
  every other deck the strip is a planted verge (the boulevard's tree line), broken at junctions.
- **Service roads, 10 m** (9 m between the lines the ramp parapets continue): a two-way road that carries the ramps.
  A deck has a service road in a ramp lane only if that lane has a ramp mouth on that deck (a cut going down or a
  ramp landing from above). Otherwise the lane is a **promenade**: paved, no lane lines. On the top deck `ramp_b` has
  no ramp, so its east side is promenade: that is where the station goes.
- Service roads stop 20 m short of a bulkhead wall (hatched end, no door behind it): only the main road meets a door.

Why 40 and not less: the two ramp lanes are fixed by the 9 m ramps, and the open width is where four mechs fight.
Cost: every block east or west of the spine moves 5 m, so every plan and city checksum is re-pinned once (the gate
kinds change them anyway).

### Ramp ends stay out of junctions (playtest R2.17; built 2026-11-27, see "Ramp ends" under "As built: spine markings")
Today a ramp spans whole rows, so its mouth and its parapets end on a cross line: inside the junction, on the
crosswalk. Rule: **the sloped part and its parapets end at least 8 m short of the junction box at both ends** (clear of
the zebra at 1.8-4.8 m and the stop line at 5.6-6 m, with 2 m to spare). The 8 m of flat service road between the ramp
end and the box carries the stop line and the zebra like any other approach. The plan keeps whole-row ramp spans;
the slope is fitted inside the span minus 16 m, and the plan picks enough rows that this shorter run still meets
`ramp_grade` (3 rows of 90 m: 48 m over 254 m = 0.189, so the grade limit or the row count moves: Missions' call).
A test checks every ramp end against every junction over the seed range.

## 3. Lane directions and markings
Rule everywhere: right-hand traffic, two-way roads, one lane per direction. Markings follow data the plan already has
(road kind, lane rect, junction lines, ramp rects); no new plan fields.

| Where | Marking |
|---|---|
| Main road, between junctions | solid edge lines; planted median 3 m wide in the 4 m centre strip |
| Main road, last 28 m before a junction | median ends; left-turn pocket with a left arrow; through lane with a straight + right arrow; stop line across pocket and lane; zebra behind the stop line |
| Service road | dashed centre line (as on the ramp), solid edges; straight + right arrow before each junction; stop line; no left turns (they would cross the main road's approach) |
| Service road at a ramp mouth | the ramp's own lines run on; a down arrow in the descending lane 12 m before the cut |
| Service road end at a bulkhead | diagonal hatch over the last 20 m, merge arrows towards the cross street before it |
| Cross street meeting the spine | stop line on its approach half, zebra; one combined arrow |
| Junction box | bare, except the tram track with a yellow keep-clear hatch 6 m wide, and dashed guide lines carrying the main road's edges across |
| Lift door on the spine | hatched keep-clear apron the width of the door, to the service road's edge |
| Road door (bulkhead) | hatched keep-clear box the width of the door (as today), stop line 8 m before it |
| Promenade | no road markings |

Junction, plan view (north = +s):

```
      svc_a      main road      tram  svc_b
     | v | ^ |  | v |[L]| ^ |   |T|  | v | ^ |
     |===|   |  |=======|   |   |T|  |===|   |      stop lines on the approach halves
  ---+-------+--+-----------+---+T+--+-------+---   zebra
                                 T                  cross street (two-way) runs through the box;
  ---+-------+--+-----------+---+T+--+-------+---   tram keep-clear hatch across it
     |   |===|  |   |=======|   |T|  |   |===|
     | v | ^ |  | v |[L]| ^ |   |T|  | v | ^ |      [L] = left-turn pocket
```

Life traffic: the avenue pods keep their loop on the main road with the new lane offsets; walkers cross on the drawn
zebras (today they cross on the street centre line); the rail crossing rule stays, on the tram deck only.

## 4. Doors in the bulkheads
One road door type, everywhere; two specials.

| Door | Size (clear) | Where | Mission state |
|---|---|---|---|
| Road door | 12.8 x 9 m (13.0 x 13 m since W1.6; 11.0 x 13 in a 12 m gate) | every road that meets an end wall, the spine's main road included | shut (lockdown). Wave gates open from the far side as today; crews may walk into their bays |
| Cargo door (W1.6) | 13.0 x 13.0 m | the spine's entry and exit doors (role entry / exit) | the crew's way in and out; every chassis walks through, no ducking |
| Entry / exit road door | same door | spine main road: entry on the top deck's s0 wall, exit on the lowest deck (as the portals today) | entry opens at release; exit opens when the hold completes |
| Tram door | 3.8 x 4.6 m | tram deck only, both end walls, on the track | open; the train runs through it |
| Air door | 12 x 6 m at 21 m | unchanged | unchanged |

- **Low tram door** (user, 2026-11-26): the tram door is tram-sized, 3.8 m wide and 4.6 m high (car 3 x 3.2 m),
  beside the 9 m road door. A Strider's 4.4 m capsule does not fit by width, and no mech fits by height.
- Road doors look and move like the wave gates the user picked (bunker frame, sliding ribbed leaves, siren and lamps
  only while moving). No lock lamps, no progress display.
- **Entry and exit bays**: behind each is the standard bay (20 m wide inside, 26 m deep, floor, roof), closed at the
  back by a static inner blast door: the docking side. The crew spawns inside the entry bay (two columns 10 m apart,
  rows at 10 m and 18 m; as built since R2.31 a larger entry bay, slots along its walls: "As built: bulkhead doors") and walks out when the door opens. Missions decides when it shuts again (proposal: once the
  bay is empty) and when the exit opens; the win volume is the exit bay.
- **Tram tunnel**: a 3.8 m wide, 4.6 m high, 40 m deep dark recess with walls, floor, roof and a back plate; the cars run on
  through the plate out of sight. The map stays sealed with the door open (`test_map_sealed` sweeps it).
- "collapsed" stays a shut road door that never opens. The `portal` kind, `MissionProps.Portal`, the curtain,
  `set_portal` and `portal_event` are removed.

## 5. Tram and station (built 2026-11-27, see the end of this section)
- **One deck**: the top deck (deck 0). Its `ramp_b` lane is free of ramps, so track and station sit east of the main
  road without touching a ramp.
- **One track, one direction**: a ring line. A train comes in through the s0 door, stops at the station (20 s), leaves
  through the s1 door, and the next one arrives a fixed period later (proposal 120 s). No turning back, no second
  track.
- **Door link**: the train moves towards a tram door only while that door is open. Shut ahead: it brakes and waits
  5 m short. Shut behind (the door it would arrive through): no train arrives. Door changes are host events with a
  time on the shared clock; the train's position stays a pure function of plan + clock + those events (the existing
  halt episodes), so every machine agrees. Missions default: both doors open. The lab can shut either.
- **Station**: one platform on the promenade side of the track, 32 x 3.5 m, 0.35 m high, in the spine segment nearest
  the deck's middle. Existing street lamps and benches in a row, a small low back wall and a station name sign (pick:
  cell 7), placed from the plan seed, part of the layout checksum. Solid and low: a mech steps onto the platform and walks through nothing.
- **In a fight**: cars are solid cover as today; the crush rule stays (60 per leg, once per pass). Damageable cars are
  not in this pass.
- Other decks: no track, no tram, no rail crossing rule.

**Built 2026-11-27 (Environment, R2.11; tram + station, uncommitted).** Everything above is in; details in
`ambient-life.md` "Tram (R2.11)" and `city-props.md` "Station".
- `LifeTram` (`scripts/world/life/life_tram.gd`): deck 0 only (`make` returns null elsewhere and on a district on its
  own), on the centre line of `lane_x("rail")` (width-agnostic). One way: a train starts hidden 10 m behind the s0
  tunnel's back plate (40 m behind the door plane) at 14 m/s, stops 20 s with its middle car at the platform's centre,
  leaves into the s1 tunnel and parks once wholly behind its plate. Pass 78.8 s on the default deck (540 m), so the
  period is 120 s (`period = max(PERIOD 120, ceil(pass + GAP 20))`). One train at a time: a slot that comes while the
  previous train has not parked is skipped.
- Door link: `AmbientLife.set_tram_door(end: String, open: bool, at: float)` (end "s0" | "s1"; no call: both open)
  -> `LifeDeck.set_tram_door` (host / offline; a client's call does nothing) -> `LifeTram.set_door(end, open, at) -> bool`,
  sent to the crew as `life.door` {end, open, t, deck}, in the life snapshot (`LifeTram` snapshot version 2). A door is
  usable 3.0 s (`DOOR_OPEN`) after it starts opening. Shut ahead: brake (1.2 m/s^2, up to 2.5 if it must) and wait with
  the nose 5 m short of the plane; shut behind: the next train waits in the tunnel behind it (out of sight), so none
  comes in; reopened: it comes in once the door is fully open. A train too close to stop when a door shuts in front of it
  runs through (committed): MissionWorld should shut a tram door only when `AmbientLife.tram_door_clear(end)`.
  Queries: `AmbientLife.tram()`, `tram_door_open(end)`, `tram_door_clear(end)`.
- Station: `CityStation` (`scripts/world/city/city_station.gd`): platform against the rail lane's east edge in the
  `ramp_b` lane, in the spine segment nearest the deck's middle with 8 m to both junction boxes, clear of cuts, ramps and
  kept-clear ground; a 0.8 m back wall (top 1.15 m over the street); 4 street lamps and 4 benches (the existing props,
  appended last to `CityPropLayout.layout`, so in its checksum); a name board (the deck signs' dark panel, a name from
  the cosmetic seed in CitySigns' stencil letters) standing on the wall. Collision: platform and wall boxes per floor
  facet, a rounded box for the board, meta `col_kind` "station".
- Collision: the cars are `CityGeo.rounded_box`es (the collision survey no longer lists `tram_car` as known).
- Not built: walkers waiting on the platform (no walk edge reaches it; the crowd only uses block / park / plaza
  benches). On the 40 m plan the rail lane is 6 m, so the platform edge is 1.5 m from the car side.

## 6. What changes where
- **Missions (SectionPlan)**: lane widths 10 / 14 / 6 / 10 (`SPINE_W` 40); rail strips only on deck 0 (kind `verge`
  elsewhere); gate kinds `road_door` (with `role` entry / exit / none) and `tram_door` replacing `portal`; spine-end
  gate width 14; entry / exit / arrival / departure in front of the road doors; extraction zone = exit bay front.
- **Environment** (file layout of 2026-11-26): `scripts/world/city/`: `CityStreets` (spine drawing, all markings,
  verge, ramp ends), `CityWalls` (road door and tram door openings, tram tunnel), `CityDistrict` (collision),
  `CityStack` (spawn in the bay), `CityProps` / `CityPropLayout` (station fittings), `CitySigns`.
  `scripts/mission/world/`: `MissionWorld` + `MissionGateDoor` (entry / exit doors and bays, tram door state);
  `MissionPortal` is deleted. `scripts/world/life/`: `LifeTram` / `LifeTramCars` / `LifePlan` / `LifeDeck` /
  `AmbientLife` (one deck, one-way, door link). Tests and docs.
- **Engine**: spawn points, bot "hold then walk out", `test_tram_portal`.

## 7. Open questions for the user
1. ~~Tram door height.~~ **Decided: low tram-sized door, 3.8 x 4.6 m**, road door 9 m (user, 2026-11-26).
2. ~~40 m spine as above, or keep 50 m and only repaint?~~ **Decided: 40 m** (user, 2026-11-26).
3. ~~Tram door look.~~ **Decided: "match the existing design"** (user, 2026-11-26; grid `city-spine/grid_tram_door.png`,
   closest cell 1): a scaled-down road door: the same projecting concrete bunker frame and the same sliding ribbed
   leaves, so it opens and shuts. No new style. Its state drives the train. To be exact (user): the same door as the
   road doors, "just a different size" (3.8 x 4.6 m): same frame, leaves, materials, siren and lamp behaviour; nothing
   else from the grid cell is used.
4. ~~Station look.~~ **Decided: cell 7** of `city-spine/grid_station.png` (open, kerb platform; user, 2026-11-26),
   the simplest: "7 is just some basic lights and benches. Both of which we have. Just arranged with a small wall."
   Built from existing props only: the street lamps and benches we have, along a raised kerb platform with a small
   low wall, plus a station name sign. No canopy, no glass shelters, no new prop kit, no ticket machine.

## As built: spine markings (R2.11 / R2.17, 2026-11-27)
Built on today's plan (`ramp_a 10 | avenue 18 | rail 12 | ramp_b 10`) from `section.lane_x()` and the spine road's
`lanes` only, so the same code draws the 40 m spine when Missions changes the widths (nothing hard-codes a position).
Code: `CityStreets.spine_layout(plan)` lays every marking out as data, `CityStreets._spine` draws it
(`scripts/world/city/city_streets.gd`, "The transit spine"); shared numbers in `CityDims` (`city_dims.gd`).

**Main road split** (`CityDims.avenue_split(w)`): 1 m edges, the rest lane | centre strip | lane in 1 : 1 : 1 with the
lanes capped at 4.5 m and the surplus going to the centre strip: 14 m -> 1 | 4 | 4 | 4 | 1, 18 m -> 1 | 4.5 | 7 | 4.5 | 1.
`CityDims.avenue_lanes(av)` gives the two lane centres; the paint and `LifeTraffic._make_avenue_loop` both read it. The
planted median is at most 3 m wide (`avenue_median`), so bots and spawn columns that keep 1.5 m off the centre line hold.

| Where | As drawn |
|---|---|
| Main road | solid edge lines and centre-strip lines; median from 28 m after one box to 28 m before the next (a white hatched nose where the pockets meet instead); per approach: stop line across lane + pocket 5.6-6 m before the box, zebra 1.8-4.8 m, a straight + right arrow in the lane and a left arrow in the pocket 11.5 m before the box; dashed guide lines carry the edge lines across every box |
| Road door | stop line 8 m before the end wall across the door-bound half, as far as the door reaches (the hatched box is `CityWalls._gate`'s, the door's width) |
| Tram strip, deck 0 (`CityDims.has_track`: deck 0 and the spine road's rail lane of kind "rail", `CityPlan` copying `SectionPlan.lane_kind` onto each lane) | one track on the strip's centre line through everything, ballast 4.4 m (less on a narrow strip), a yellow keep-clear hatch over the strip in every box |
| Tram strip, other decks | planted verge (the median's slab and lawn), 7 m clear of each box, a tree line on it (as the median's) |
| Service road (a ramp lane with a ramp part on the deck) | gutter on the spine's outer edge, the ramp's own edge lines (0.9 m in) and dashed centre line on every stretch the ramp does not take; per free approach: stop line on the approach half, zebra, a straight + right arrow; **down** arrow instead in the descending lane before the junction the ramp leaves from; **merge** (bend right) arrow instead before the last junction ahead of an end wall; over its last 20 m before an end wall (the 8 m between the perimeter road and wall + 20 m) a white hatch closed by a bar, no stop line, zebra or arrow there |
| Promenade (a ramp lane without one) | sidewalk paving with bands, no markings (the station stands on deck 0's) |
| Cross street meeting the spine | its own stop line and zebra (`_road`, unchanged) plus one combined arrow in its approach lane |
| Lift door facing the spine | yellow hatched apron on the sidewalk / plaza, the door's 10 m wide, from the door face to the curb |

Zebras are per roadway: only on the main road and the service roads (none over the track, the verge or a promenade).
Arrows are flat glyphs (`CityStreets.arrow` / `arrow_polys`: straight, left, right, straight_right, combined, down,
merge; 3-12 triangles each), split at the deck's facets like every marking; they stay in the ground mesh at every quality
level. Life: avenue pods on `avenue_lanes`; walkers cross the spine on the +s zebra beside each inner junction (the -s
one when that would cross a cut or kept-clear ground; `LifePlan._spine_zebras`); the rail crossing rule only on the deck
with track. Shots (seed 4, deck 0 = tram deck + promenade, deck 1 = two service roads + verge): `city-spine/spine_top_d0.png`,
`spine_top_d1.png`, `spine_cross_d0.png`, `spine_cross_d1.png`, `spine_ramp_mouth.png`, `spine_door.png` (lab cameras
`spine_top`, `spine_cross`, `spine_ramp`, `spine_door`). Test: `tests/test_spine_markings.gd`.

**Ramp ends (R2.17), as built 2026-11-27 on the 40 m plan.** The plan fits each ramp's slope inside its whole-row span:
connector `run_top` / `run_foot` (angles), `SectionPlan.ramp_end_inset(j)` = that cross road's half width +
`RAMP_END_PAST_BOX` 6 m from the cross line centre at each end (13 m on a 14 m cross road, 12 m at a perimeter road),
grade limit 0.20 on the run (steepest fitted 0.1956). So **every slope and its parapets end 6.0 m past the junction box at
both ends** (test_ramp_walk prints it: 6.00 m on every ramp of seeds 1, 2, 4, 9), clear of the zebra (1.8-4.8 m) and
level with the stop line (5.6-6 m): 6 m of flat service road between box and slope, not the 8 m proposed above.
- `CityPlan._make_ramps` slopes over the run (was: cross line centre to centre, the floor cut starting at the run left a
  ~1.4 m lip at every mouth); every `CityPlan.ramps` part carries `run_top` / `run_foot` in its deck's s, so its
  `s_top` / `s_foot` lie on the run and every reader of them (drawing, `CityDistrict._ramp_collision` with its end
  pylons, the raised mouth parapets (`CityStreets.mouth_guard`) and `_parapet_points`, `CityGraphs.court_open`, `floor_cuts`,
  `bridge_allowed` / `_bridged` / `bridge_clearance`, `CitySigns` hung ramp signs, the lab ramp cameras, `CityStation`,
  `BannerPlan`, `SiteFit`, `MissionAirDoors`, and the enemy / bot readers of `CityPlan.ramps`) follows with no code of
  its own. `CityDims.RAMP_INSET` and `ramp_part` are gone; `CityDims.ramp_run(plan, r)` returns the part's run.
- The mouth is the floor cut's plain open edge 6 m past the box; `floor_cuts()` no longer reaches into the cross road, so
  the cross road keeps its full edge (walk / road graph edges across it come back).
- Probed with physics (`tests/test_ramp_walk.gd`, seeds 1, 2, 4, 9, every ramp): rays down the lane across the mouth and
  the foot hit the floor then the slope with no lip or gap (0.15 m tolerance); a real Strider and a real Bulwark walk
  from 20 m before the mouth down to 16 m past the foot and back up, never stuck 2 s, never under the slope, deck changing
  once. The drawn ribbon's ends, the parts' ends and the floor cut's mouth are asserted equal (test_ramp_walk,
  test_spine_markings). test_city_stack / test_city_stack_walk measure the slope from `run_top` / `run_foot`.
- **Visible ramp guards (R2.30a, 2026-11-28).** What a pilot sees at a ramp end is what collides (they were invisible
  posts / walls over a 1.3 m end block and the 1 m parapet). Plain concrete, curb-coloured coping, no markings:
  - **End pylon** at each parapet's end (both ends of every ramp: a top part's mouth, a bottom part's foot): the old end
    block's footprint (0.8 m across, flush with the ramp's side, 1.2 m along the ribbon from its road end), now one box
    `CityStreets.END_H` 6.8 m over the ribbon (from 0.3 m below it), concrete with a curb-coloured top, 0.3 m over the
    raised parapet that meets it. It stands inside the ramp's footprint: its inner face 0.8 m in, the lane's edge line
    0.9 m in; its road face at the slope's end, 6 m past the junction box, so the lanes, zebra and stop line stay clear.
  - **Raised mouth parapet** on a sinking ramp (top part): over each parapet from the pylon to where the ribbon is
    `MOUTH_DROP` 0.8 m below the deck (about 4.2 m from the mouth on a 0.19 grade, so ~3 m of wall past the pylon), a
    0.5 m wall (the parapet's width, its faces continuing the parapet's) with a level top `MOUTH_TOP` 6.5 m over the deck,
    meeting the pylon's side; it ends in a square step down to the ordinary 1 m parapet.
  - Collision is built from the same numbers (`end_shaft_center` / `end_shaft_size`, `mouth_guard` with
    `_parapet_points`): one box per pylon, a convex prism per raised parapet (from the mouth; its first 1.2 m inside the
    pylon). Kinds `ramp_end`, `ramp_mouth` in the collision survey; shape counts unchanged. Tried and dropped, each
    PINNING a Strider in tests/test_ramp_stuck.gd where the plain box never did: a rounded shaft
    (`CityGeo.rounded_box`: 6 starts at pylon corners, seeds 1, 4, 6, 9) and a 0.3 m pyramid cap as a convex prism
    (seed 1, deck 0, x -65 s 167). The ordinary parapet's guard (2.5 m over the ribbon, `PARAPET_GUARD`) is still
    invisible above the drawn 1 m (not part of R2.30a).
  - tests/test_ramp_mouth_guard.gd: a Strider and a Bulwark hopping at the raised parapet (thrust to 3 m while pushing
    at it, apex 3.6-4.7 m over the deck, well over the ordinary guard) from the lane and from the deck land on the side
    they started; with the guard lowered to the ordinary parapet the same hops cross (34 failures). Height is limited by
    heat alone: a longer burn clears 6.5 m (a 3.5 m cut already peaks at 6.5-6.6 m from the deck), as it did the
    invisible guard.
    Shots `city-spine/ramp_guard_before.png` / `_after.png` (camera `spine_ramp`), `_close` (new camera
    `spine_ramp_close`: the mouth from the service road's approach at 7 m) and `_foot` (`ramp_foot`, deck 1).

**Spine trees (2026-11-27, done):** `CityPropLayout._spine_trees` puts a tree line down the middle of every rect of
`CityDims.spine_planted` (medians and, on decks without track, the tram strip's verges), 2 m in from each end, about 15 m
apart (as the avenue median's), from their own generator (`props_seed() + 3`), after the roof units and before the
station fittings; the old 12 m-after-the-box median trees are gone on a section (their generator draws are kept, so the
blocks, lots, alleys and forms lay out as before; stand-alone districts unchanged). No street prop stands on a lift door's
apron (`CityDims.lift_aprons`, which `CityStreets` paints). `test_spine_markings` checks every prop against the paint.

## As built: bulkhead doors (2026-11-27, R2.11a)
- Works with today's plan (50 m spine, `portal` / `blast_door` spine gates, no tram doors) and with Missions' coming one
  (`road_door` with a role, `tram_door`): `CityWalls.section_gates` (through `CityPlan.boundary()`) makes every spine-end
  gate a 14 m road door (12.8 x 9 m clear) on the avenue lane's centre, the rest plain wall; deck 0 gets a tram door in
  both arc-end walls on the rail lane's centre when the plan names none. Widths come from the plan / lanes, never 50.
- Road doors, entry / exit doors, tram doors: one class (`MissionGateDoor`), the tram door scaled (`tram_config`). No
  marking of role on any door; no curtain; `MissionPortal`, `portal_event` gone; `set_portal` a deprecated stub.
- Entry / exit bays, crew spawn in the entry bay (once the mission world is set up), `ENTRY_OPEN_DEFAULT`, `bay_contains`,
  `shut_source`, no-jump re-orders, moving leaves never solid, tram tunnel (40 m, sealed), `set_tram_door` ->
  `AmbientLife.set_tram_door`: `city-ramps-and-stack.md` §9 "Bulkhead doors".
- Tight spine (40 m plan, verified 2026-11-27 on the real plan, seeds 1-30, `tests/test_door_fit.gd`): the road door and
  the tram door stand 1.7 m apart clear-to-clear. Their frames meet as one pier, the road door's sign pier moves to its
  free side, both road-door leaves slide to the free side (open, clear of the opening, their pockets clear of the tram
  tunnel), and the entry bay (22 m inside, 20 m usable) moves 5.8 m sideways off the tram tunnel (`MissionWorld.door_fit`,
  `plan_bay_span`). The plan's `road_door` / `tram_door` gates reach `CityWalls.section_gates` as they are (no derived
  doubles); other spine ends (`blast_door`, role "none") are ordinary 12.8 x 9 m wave gates.
- Entry bay and crew slots (R2.31, 2026-11-28, the user's pick: the SHALLOW bay; was: two columns 7.4 m apart, rows 11.6
  / 20.4 m, which left a back-row pilot no way past idle front-row mechs; a deep 56 m bay with straight walk-outs was
  proposed and turned down). Rule: from every slot a pilot can steer out of the bay past idle mechs (AFK, unflown) of the
  widest chassis standing in all the other slots, every gap on the way at least `MissionWorld.SLOT_GAP` 7.8 m (a Bulwark
  + 0.6 m), for crews of 1-4 and any chassis mix; nobody starts more than 25 m behind the door.
  - **Entry bay** `ENTRY_BAY_W` **42 m** wide x `ENTRY_BAY_DEPTH` 30 m deep inside (2026-12-03, the user's decision, to
    seat four with four ways out; was 32 since R2.31, 22 x 26 before), the tram-side wall on the tunnel's side plate
    (frame X +6.9 on the 40 m plan, W1.6), widened to the free side (`plan_entry_span`: **X -36.8 .. +6.9, 43.7 m**; was
    -26.8); roof `BAY_H` 18 m, sealed plates, inner blast door at the back, beacons and the sign pier on the door's frame,
    all built from the span as before (`MissionGateDoor`, `bay_depth`, `use_to()`); the 13 x 13 m cargo door unchanged.
    The deck's corners and the other gates are 47 m and more away on every seed. Wave-gate and exit bays unchanged. Air
    doors did not move (their rule reads the standard span); 4 of them (seeds 1-30) stand over the entry bay's widened
    part, 21 m up: floor plate (19.8 m) above all the bay's plates (19.7 m), `test_door_fit`.
  - **Slots** (`MissionWorld.entry_points` / `slot_layout`; frame X with the door centre 0 and + toward the tunnel,
    depth behind the door plane; the same on seeds 1-30; every size from `CrewBody`: the widest shell `widest_box`,
    nose 4.73 / back 4.14 / half-width 5.03 today; shells >= 0.5 m apart, 0.3 m off the walls; every way out >=
    `slot_gap()` 10.66 m past idle shells in ALL the other seats): 1: (0, 11.13) straight out. 2: (-0.9, 24.1), (-15, 18)
    (re-laid 2026-12-03: seat 0 was (1.1, 21.1), which squeezed seat 1's way between its nose and the throat's corner to
    5.35 m a side; now 6.4). 3: (1.0, 22.4), (-12, 23.4), (-20, 13) (unchanged; 5.4 m a side). Crews 2 and 3 face
    mid-door, at most `SLOT_TURN` 30 deg off straight out. **Crew 4** (`entry_row`, derived from `CrewBody`): four
    shells abreast along the back wall facing straight out, 25 m behind the door (`ENTRY_DEEPEST`: nobody starts deeper;
    0.86 m off the back wall), the end shells 0.3 m off the side walls, the spare width shared out (0.95 m between
    shells): (1.57, 25), (-9.44, 25), (-20.46, 25), (-31.47, 25). Each walks straight out of the row into the 15 m of
    open floor in front of it and along it to the door; the widest way past the three idle others keeps 5.56 / 5.95 /
    5.95 / 5.60 m a side (needs 5.33). **No seat is ever boxed in** (was: crew 4's seat 2, boxed when seats 1 and 3 both
    stood idle, in the 33.7 m bay). Seat order: nearest the centre line first. A bay pushed the other way mirrors them;
    one they do not fit gets the grid. (Before 2026-12-03: 4: (1.4, 22.7), (-9.4, 24.3), (-20.4, 22.2), (-21.2, 11.6).
    Before 2026-11-30: 2: (0.6, 18), (-15, 18). 3: (0.6, 22), (-12, 22), (-21.6, 11.8). 4: (0.6, 24.4), (-9, 24.4), (-21,
    21.4), (-21.6, 11.8): for 3.6 m capsules.)
  - Exit bay (unchanged, 22 x 20 m on deck 2, re-checked 2026-12-03): four widest shells apart (rows `bay_rows()`
    11.13 / 20.59 m, columns `bay_columns()` 10.56 m); a crew walking in fills the back row first and each reaches its
    slot past those already standing (`test_bay_walkout` `EXIT_FILL`); the last (front +X) finds the door closed by the
    front -X shell, as before. Lift cars hold four widest shells clear since 2026-12-03 ("As built: lift cars").
  - Tests: `tests/test_bay_walkout.gd` (seeds 1-30, crews 1-4: the widest shell at every slot fits and keeps 0.5 m off
    the others; idle shells in ALL the other slots; for each slot the widest route on a 0.25 m grid of the bay floor for a
    disc of each chassis' half-width + 0.3 m, then each chassis' real collider (capsule + shell boxes) walked along it,
    turned 3 m ahead, past idle Striders, Bulwarks and Wasps in turn; per seat the least clearance over the seeds is
    printed; the exit bay's shells, apart, filled back row first), `tests/test_bay_bots.gd` (a CrewBot / MissionBot
    Strider walks out from every slot of crews 1-4 past an idle Bulwark and static Bulwarks: 10 of 10 out in at most
    3.6 s of game time), `test_door_fit` (the entry span vs tunnel, other bays, air doors; the slots fit, <= 25 m, facing),
    `test_mission_world` (bay size, `bay_contains` in the corners / past both walls / other decks), `test_map_sealed`.
    Shots: `city-spine/entry_bay_top.png` (straight down, roof hidden: the four slots and their facings),
    `entry_bay_inside.png` (`tests/test_visual_entry_bay.gd`), `door_entry_open.png`; the widened bay:
    `bay4_before_{bay,exit}.png` / `bay4_after_{bay,exit}.png` (`tests/test_visual_crew_fit.gd`: the widest shell at
    every slot of crew 4, straight down, everything over 16 m clipped).
- **Cargo door (W1.6 / W1.6a, 2026-11-28; the user: "no ducking needed, we just need a large enough door for all the
  mechs to walk in").** Every 9 m crew door was too low for every chassis (visible tops: Strider 11.81 m, Bulwark 10.29,
  Wasp at its 3 m hover hold 11.34, 12.0 at 3.5 m; widths Bulwark 9.44 walking, 12.98 strafing with a 0.5 m margin, Wasp
  9.56 across its fans: `tests/test_mech_envelope.gd`). The entry and exit road doors (role entry / exit) are now one
  larger **cargo door, 13.0 m clear wide x 13.0 m clear high** (to the lintel's underside), and since crews also walk
  into wave bays (MissionBays holds a door open while a crew mech is in its doorway or bay) **every road door** is the
  same: 13 m high, 13.0 m clear in a 14 m gate (the spine's role-none door, arterial cross lines), 11.0 m in a 12 m
  perimeter gate (the agreed floor: a walking Bulwark 9.44 m + 0.78 m a side):
  - The height is the plan's gate `h` (SectionPlan, Missions: `CARGO_DOOR_W` 14 x `CARGO_DOOR_H` 13 for role entry /
    exit, `ROAD_DOOR_H` 13 for every other blast_door gate). Nothing in the world copies it: `CityWalls.section_gates`
    passes the plan's `h` for every gate, `MissionGateDoor.build` / `road_config(h)`, the wall cut
    (`MissionWorld._cut_wall`), the over-gate sign (`CitySigns._over_gate`, its clearance scaled with the frame), the farm
    walls round a gate all read it.
  - Width: the gate in the wall keeps the plan's width; every road door's jambs' reveal goes 0.6 -> 0.5 m
    (`CityWalls.reveal`: `CARGO_REVEAL` for kind blast_door / collapsed, `clear_half`), so 13.0 m clear in a 14 m gate
    (the open leaves' inner edge already stood at +-6.5). An air door keeps its 0.6 m (`REVEAL`).
  - Look: the same door 1.44 times taller (`road_config`: `sc` = h / 9 scales jambs, buttress feet, lintel, leaves' ribs
    and hazard band, lamps, beacons; the throat, leaves, siren, wall cut and sealed bars follow the height). Its depth
    into the street stays `FRAME_OUT` 2 m (the street and the walk-out geometry keep theirs); the beacons stand on the
    lintel's middle. Lintel collider: the same flat box, its underside on the drawn underside.
  - Entry bay tunnel side: the tram tunnel had pushed the bay's tunnel-side wall to frame X 5.2, 1.3 m inside the jamb
    line (11.6 m clear from the bay, off centre), and its collider stood 1 m proud of the drawn step (an invisible lip in
    the throat). Now the wall stands on the tunnel's own side plate (`MissionWorld._cargo_tunnel_side`: frame X +6.9,
    beyond the jamb line 6.5; the bay's plate and the tunnel's are the same box), and a side wall inside the throat's line
    and its closing block start exactly on the drawn step at the wall's back face (`MissionGateDoor._build_collision`,
    `MissionWorld._door_walls`; every door). Entry bay X -26.8 .. +6.9 (33.7 m wide; -36.8 .. +6.9 since 2026-12-03); the slots (`ENTRY_SLOTS`) were
    unchanged (1.7 m more room by the tunnel). Every road door's bay gets the same tunnel rule (the exit door, the
    spine's role-none door beside the s1 tram door); the bays' roof (18 m, 16.9 m clear over the risen floor) and depth
    were enough.
  - Measured as built (`tests/test_crew_door_clearance.gd`, seeds 1, 7, 22, 72245, every deck, 86 openings: a door built
    in every blast_door gate, arc-end and side-wall, and a car on every lift pillar; collision rays and the drawn
    triangles): cargo door 13.00 x 12.99 m (collision) / 13.00 x 12.96 m (drawn); wave doors in 14 m gates 13.00 x 12.96 m;
    lift doorway 11.50 x 12.97 m (the deck's facets take up to 4 cm off a flat frame's 13 m). No 12 m gate stands on
    those seeds (the rule and the 11.0 m floor are asserted wherever one does, also in `test_door_fit`).
  - Checkpoints (`LifeBarriers`): ground dressing only, no collision, nothing overhead (arms 1 m, booths 2.3 m): no
    clearance limit on a crew lane (a mech's legs pass through an arm: a look matter).
  - Shots (lab `--city site=stack,seed=72245,deck=0,mission=doors,mission_phase=open,camera=<entry_door|exit_door|entry_bay|mission_lift>`):
    `city-spine/cargo_before_{entry,exit,bay,lift}.png` and `cargo_after_{entry,exit,bay,lift}.png`.
  - Not changed (known follow-ups): bridges over ramps (9.5 m clear), the bays' inner back blast doors (drawn only, 12 m),
    tram doors (3.8 x 4.6 m, not a crew route); downtown arcade galleries (9.75 m clear, 8 m between columns) and roofs
    under the ceiling (12 m clearance) are under 13 m but no door.
- Shots: `city-spine/door_entry_shut.png`, `door_entry_opening.png`, `door_entry_open.png`, `door_exit_shut.png`,
  `door_tram_open.png`, `door_tram_shut.png` (lab `--city site=stack,seed=1,deck=0,mission=doors,mission_phase=<shut|open>,camera=<entry_door|exit_door|tram_door>`).

## As built: lift cars (2026-11-27, R2.22)
- Every freight lift door (critical lifts beside the spine and the express lift) opens on a real car in a mission: **22 m
  wide x 22 m deep** x 14 m high inside (2026-12-03, the user's decision; was 16 x 18.5 m, one widest crew shell clear;
  enemy staging 14 x 19.5 x 13.6 m), a hollow in the pillar core (cores are 25.1-25.7 x 28 m on every lift of seeds 1..200, so
  1.57 m of core stays beside the car and 6 m behind it: the core, its doorway, the floor and the buildings round it are
  unchanged, no plan or checksum change). It holds **four widest crew shells** (`CrewBody`) two abreast in two rows, 0.5 m
  apart and >= 0.3 m off every wall: `MissionWorld._car_slots` (columns `car_columns` 10.66 m, rows `car_rows` 6.13 /
  15.60 m, facing out or in; `tests/test_mission_world.gd` `_car_shells` asserts the gaps, the walls and a physics
  query of each shell). Doorway 11.5 x 13 m (W1.6, 2026-11-28; was 10 x 9 m, too low for every chassis and 0.35 m
  narrow for a walking Bulwark), unchanged. Without a mission the core stays solid with its doors baked shut. Enemy
  staging (R2.22, Missions' `BayFormation` / `MissionBays`) reads the car from `source_bay`: `depth_to` 21 (was 17.5),
  `half_width` kept at 7 (`MissionLiftDoor.STAGE_HALF`): a load staged up to 9.9 m off centre got stuck on the front
  wall beside the doorway (its roll-out walks straight to the doorway's lane, `BayFormation.exit_path`), so the staging
  width waits for Missions to steer round that wall. Shots: `city-spine/liftcar_before_{car,door}.png` /
  `liftcar_after_{car,door}.png` (`tests/test_visual_crew_fit.gd`: four widest shells in `bay_slots(lift, 4)` from
  above, two from the plaza).
- No countdown lamps or green "go" row any more (the station is a real place): a plain call panel on the jamb; the doors'
  motion is the tell.
- Details, API and tests: `city-ramps-and-stack.md` §9 "Lift cars". Shots: `city-spine/lift_shut.png`, `lift_open.png`
  (lab `--city site=stack,seed=1,deck=1,mission=doors,mission_phase=<shut|open>,camera=mission_lift`).
