# Mission section: macro layout

> **2026-11-27: spine / doors re-pin (city-spine.md phase b):** 40 m spine, rail lane `verge` below deck 0, gate kinds
> `road_door` / `tram_door`, ramp slope runs ending 6 m past the junction boxes (`run_top` / `run_foot`), grade 0.20 on the run; every checksum moved.
>
> **Status: resumed 2026-11-21 (late), still a proposal.** The city generator is building whole decks from this plan
> (`docs/design/city-section-mode.md`); the names it reads are frozen (see §11). Added since the pause:
> `SectionPlan.deck_view(k)`; a lift's footprint is its 22 m platform on every deck. The defaults below are
> **provisional** until playtested; the user answered the open points on 2026-11-22 (§13: size by playtest, straight
> ramps, pillar density fine, no hull shafts yet, boundary walls fine for now). Nothing is committed.

Status: **proposal, built as a planner** (2026-11-21). Open points are in §13. Parent: [game-design.md](game-design.md) §3
(world), §7 (enemies), §8 (rescue). This is generator pass 1 and the top half of pass 2 (§3.5): the section's cross-section,
the district plan of every deck, the pillars and the transit that ties them together. Building geometry is pass 3 (the city
generator, `scripts/world/city/`).

Code: `scripts/world/section/section_plan.gd` (`SectionPlan`, the planner and the plan data),
`section_map.gd` (`SectionMap`, the 2D view), `section_lab.gd` (lab subject `section`: `.\lab.ps1 section`).
Tests: `tests/test_section_plan.gd`.

## 1. What a section is

A mission attacks one **arc segment of the ring**, not the whole ring (user decision, 2026-11-21). The segment is walled
on all four sides on every deck (§8): two walls across the spin direction (the ends of the arc) and two across the axis
(the sides). Beyond the end walls lie the docking and cargo areas between habitat sections; the roads pass into them
through sealable blast doors, which are normally open and are all shut in an emergency such as a boarding. The crew's
ship has docked; the mechs come in through one road door and leave through another (§3, §8). Inside are **several decks**,
loaded as one scene. The ring radius is a free parameter: it is chosen for the curve and the scale, since the map never
has to close the circle.

| | Default | Range (lab) | Why |
|---|---|---|---|
| Decks | **3** | 2–5 | 30 min ≈ 10 min a deck. The MVP is 2. |
| Arc length (top deck) | **540 m** | 300–900 | One crossing ≈ 1–1.5 min at a run (13 m/s) before any fighting |
| Axial width | **270 m** | 160–450 | Three district columns: room to flank, never far from the spine |
| Top deck radius | **400 m** | 150–1200 | The section spans ~77° of ring; the floor climbs to the ceiling line ~180 m ahead, so the curved horizon caps sightlines along the arc and the end walls stand visibly "uphill" |
| Deck pitch | **48 m** | fixed | 40 m clear (D4's ceiling) + 8 m of deck slab |
| District cell | **90 m** | 60–140 | 3 × 6 cells a deck by default |

Decks are **concentric**: deck 0 is the top (nearest the axis), "down" is outward, and each deck is longer than the one
above it (same angle, bigger radius: 540 / 605 / 670 m by default). Anything that must line up between decks is therefore
stored as an **angle**, not an arc length.

## 2. The two views

- **Cross-section** (the in-game map and the level-design view): a slice across the axis. Decks are concentric arcs, the
  top deck innermost, the floor curving up at both ends. It shows what matters for the mission: decks, where they
  connect, and the route. Zones and pillars are those of one district column; connections and routes are projected onto
  the slice.
- **Deck plans**: each deck unrolled flat (arc across, axis up), for layout work.

The lab shows both beside a 3D block-out with a cutaway.

## 3. Entry, extraction and the critical path

The route is a **switchback**: it crosses each deck from end to end, and each deck is crossed the opposite way to the one
above. In the cross-section it reads as a zigzag.

```
 IN ─► deck 0 ─────────────────────────────► ▼ way down
       ▼ way down ◄───────────────────────── deck 1
       deck 2 ─────────────────────────────► OUT
```

- **Fiction** (user, 2026-11-25; docs/design/city-spine.md §1): the crew's ship has docked with the station, perhaps by
  force. Between habitat sections are docking and cargo areas behind sealable blast doors (not built), so each section
  can be locked down. The doors are normally open and traffic flows through; in an emergency, like a boarding, every
  road door is shut for the whole mission. The mechs come in through one road door and leave through another. The tram
  runs round the ring on a single track on the top deck, stops at a small station there and passes each end wall
  through its own low door, which can stay open in a lockdown. The station is a real place: doors, station and signs
  are civic fittings with no mission state on them, and the doors the occupiers send waves through are ordinary blast
  doors like every other.
- **Entry**: the **entry road door** on the spine's main road in the bulkhead at one end of the **top deck**. The crew
  waits in the docking bay behind it and walks out when it opens (the release).
- **Extraction**: the **exit road door** on the main road at the far end of the **lowest deck's** crossing; the crew
  leaves into the bay behind it once it opens. Both look exactly like every other road door.
- **The way down** from each deck is at the far end of its crossing, so the whole deck lies between arriving and
  leaving. There is exactly one guaranteed, vehicle-capable way down per deck (§6), and the occupiers hold it (§9).
- **Optional branches**: the district columns away from the spine; the "backwater" behind each arrival (under the ramp, or
  between the lift and the bulkhead); the civilian holding site of each deck, placed as far from the route as the deck
  allows (§9); the locked express lift (§6).
- **Shortcuts** (mechs only): open-air shafts mid-deck drop straight to the deck below, skipping half of each crossing.
  The mech route with shafts is about 30 % shorter than the vehicle route. The price is leaving the vehicles to drive
  around, which is the escort tension of §8.

## 4. Pacing along one deck

Every deck is zoned along its crossing so the rhythm of §3.1 comes out of the layout:

| Stretch | Zones | Play |
|---|---|---|
| Arrival (first third) | Transit station, then **urban** | Tight streets, ambushes, rooftop routes |
| Middle | **Park**, **open-air shaft** | Long sightlines, indirect fire, the look down to the next deck, the shortcut |
| Way down (last cell) | **Transit** head: ramp mouth or lift lobby | A chokepoint with a heavy checkpoint |
| Edges, around lifts | **Industrial** | Freight yards, gantries, cover-rich detours |

Deeper decks get more industry (freight and plant sit toward the hull); the top deck is the most residential.

## 5. Districts: the cell grid

Each deck is a grid of **district cells** bounded by roads, like a planned city: **key areas joined by roads, recreation
between them**.

- **Longitudinal lines** run along the arc at constant x: the two perimeter roads inside the side bulkheads, arterials
  between columns, and one line that is the **transit spine** (§6).
- **Cross lines** run along the axis at constant angle: a perimeter road inside each end bulkhead, cross streets between
  rows. Cross lines are at the same angle on every deck.
- A **cell** is the buildable ground between four roads. Every cell has one zone; neighbouring cells of one zone form a
  **region**, the unit the city generator fills.

Zone rules, in order:
1. **Transit** where the route enters, leaves or changes deck: the entry and extraction stations, the cell at every ramp
   mouth and ramp foot, every lift stop.
2. **Open air** where a shaft is cut; the cell under a shaft is a **park** (clear landing ground, marked keep-clear).
3. Everything else is rolled along the crossing from the zone mix (urban / park / industrial weights), biased by the
   pacing of §4, by depth, and by the neighbours already placed so districts clump instead of speckling. Parks grow
   around shafts; industry gathers at the edges and beside lifts.
4. Every deck has at least one park.

## 6. Transit

**The spine** is one 40 m corridor running the whole arc of every deck, at the same x on all of them (`SPINE_LANES`,
`SPINE_W`; 50 m until 2026-11-27, city-spine.md §2):

| Lane | Width | |
|---|---|---|
| Ramp lane A | 10 m | Ramps of even deck changes dive out of / land in this lane. Drawn as a two-way service road on a deck where a ramp part lies in it, else a paved promenade (`city-spine.md` "As built: spine markings") |
| Avenue | 14 m | The main road: one lane each way (1 m edges, 4 m lanes, a 4 m centre strip: planted median, left-turn pockets for the last 28 m before each junction). Its end-wall doors are the ordinary 14 m road door |
| Rail | 6 m | One tram track on its centre line on the tram deck (deck 0): lane kind `rail`; on every other deck the strip is a planted verge: lane kind `verge` (`lane_kind(k, lane)`) |
| Ramp lane B | 10 m | Ramps of odd deck changes; service road or promenade as lane A |

Alternating lanes means a ramp arriving from above and the ramp leaving for below never fight for the same ground, however
their lengths overlap.

**Roads** form a full grid on every deck (spine 40 m, arterials 14 m, perimeter 12 m), so every district touches a road and
vehicles can reach any cell. Paths and minor streets inside a region are the city generator's.

**Traffic rule.** Every road line is **two-way, right-hand traffic**; the plan has no one-way lines and carries no
direction data. Ramps are two-way within their 10 m lane. The tram runs only on the top deck: one track, one way, in
through the tram door in one end wall and out through the one in the other (city-spine.md §5). Ambient traffic
(`docs/design/ambient-life.md`) builds its lanes from `road_graph(false)`, `node_pos` and the spine lanes (`lane_x`).

**Between decks:**

| | Who | Shape | Rules |
|---|---|---|---|
| **Ramp** | Everyone, both ways | A straight descent in a spine ramp lane, from the far end of the deck back toward the middle, landing on the deck below already heading the new way | Spans whole rows (cross line to cross line) but its **slope run** starts and ends `RAMP_END_PAST_BOX` (6 m) past the junction box at both ends: inset = that cross road's half width + 6 m from the cross line (13 m on a 14 m cross road, 12 m on a perimeter road; `ramp_end_inset(j)`), so it ends clear of the junction and its zebra (1.8-4.8 m past the box), at the stop line (R2.17): flat service road there. The run is in the plan (`run_top` / `run_foot`). The row count is the fewest whose fitted run meets the grade (default 20 % → 3 rows: ~270 m span, ~244 m run on deck 0, 0.197). On the upper deck it is a long **cut** from `run_top` (a look-down ledge, bridged by the cross streets that leave `BRIDGE_CLEARANCE` 13 m from the ramp's surface to the road's slab bottom at the bridge's edge nearer the head, the doors' height (2026-11-29; was 9.5 m); at the default grade the first past the head does not, and the cut runs on under it: `bridge_lines`); on the lower deck a viaduct coming down from the ceiling to `run_foot`, which blocks a cross street only where it passes under it lower than 6 m |
| **Freight lift** | Everyone, both ways | A 22 m platform inside a **lift pillar** in the cell beside the spine | The pillar is a lift tower on the decks it serves; the lobby faces the spine |
| **Shaft** | Mechs, down only | An opening up to 40 m square in the middle of an open-air cell | Mid-crossing; lands in a park; shafts may stack into an atrium through several decks, but never as the only walkable way to the deck it passes (hop-only rule below) |
| **Express lift** | Everyone, **locked** | One lift pillar mid-section stopping on every deck | A branch: sealed by the occupiers, a light checkpoint on every deck. Opening it is an objective hook (a fast way back up for a loaded convoy) |

Each deck change gets a ramp when one fits (rolled, and biased to alternate with lifts so a section shows both), otherwise a
lift. The lift is the fallback that always fits.

**Walkable connectors: the hop-only rule (2026-11-24).** Every deck k+1 must be reachable from deck k by a mech that walks,
hops at most 6 m and cannot glide (the Bulwark chassis), without a lift (lifts do not carry mechs yet: `LIFTS_RIDE` in
`MissionRules`). Allowed: walking the deck, a ramp (down or up), and dropping off the edge of a shaft from deck k whose
drop **lands on deck k+1's floor** (one deck: `pitch`, 48 m floor to floor; the automatic landing burn brakes it to
16 m/s, under fall damage's 20 m/s; uncushioned it would be ~46 m/s: 78 HP to each leg of 200, 9 to the torso, survivable).
Not allowed as the only way to a deck: a lift, a glide, a climb over 6 m, or a shaft stacked over the next shaft down in the
same cell (an atrium: the drop goes on through deck k+1's hole to k+2, and only a glide over that hole reaches k+1; seed 9
had exactly that, its deck 1 unreachable for a Bulwark). `SectionPlan.walkable_down(k)` / `walkable_down_connector(k)`
(a ramp first, else a shaft that lands: `shaft_lands(ci)`) and `validate()` state the rule; the planner guarantees it by
construction in `_ensure_walkable_down`, which touches only the pairs that break it (every other plan is byte-identical):
1. **A ramp** k -> k+1 where a critical ramp goes (far end of deck k, its alternating spine lane, else the other lane),
   when the grade fits the grid, no other ramp shares its footprint and no shaft cuts its head / foot station. It becomes
   the pair's **critical** connector (departure / arrival / checkpoint move to it); the lift it replaces turns **branch**.
2. Else **the stacked shaft below moves**: the shaft of deck k+1 under the drop goes to the first free cell (middle half
   of the crossing first, grid order, `_place_shafts`' rules, stacked with no other shaft), so the drop lands.
3. Else **a new shaft** from deck k is cut in such a cell (only when the section has no shaft there: e.g. `shafts` 0 with
   a grade no ramp fits).
Measured over seeds 1-300 at the defaults: 0 / 15 / 80 plans repaired at 2 / 3 / 5 decks (every one a stacked atrium as
the only drop, with a lift as the critical way down); 85 ramps, 12 restacks. **Walking back up** needs a ramp (shafts are
one way): 150 of 300 / 282 of 600 / 517 of 1200 deck pairs have none (with the rule above), so it is NOT enforced
(it would re-plan far more than a third of the sections; the user decides). `walkable_up(k)` reports it.

**Routing.** Vehicles and civilians: the road grid + ramps + lifts (`road_graph`). Mechs: every cell + ramps + lifts +
shafts as one-way drops (`mech_graph`). The planner computes the shortest route for each from entry to extraction and
stores it; the tests prove both exist, that vehicles can drive back up, and that every cell is reachable.

## 7. Pillars

The decks hang on **columns that run unbroken from the hull to the top deck**. Spin gravity loads every deck outward, so a
pillar on one deck must stand exactly over the pillar on the deck below: same angle, same x, on every deck.

- **One pillar per cell**, near its centre (seeded offset up to 6 m, shared by all decks). Spacing is therefore one cell
  (~90 m): close enough that no sightline along a deck runs more than a couple of cells without a column in it, wide
  enough for a mech fight between them.
- **Never in a road**: pillars stay inside their cell on every deck, so roads, the spine and ramps are column-free.
- **Look by zone** (§3.1), per deck, since one column passes through different districts: urban → the core of the
  tallest building (9 m half-width; the city generator wraps a tower around it); park → slim tree-like column (2.5 m);
  industrial → steel truss (5 m); transit → 7 m; a **lift pillar** → 14 m tower holding the platform.
- **Long-span bays**: a cell with a shaft has **no pillar on any deck** (the hole would cut the column). Two such bays
  never share an edge, so no span exceeds two cells.
- **Connections keep 4 m clear** of every pillar they are not housed in.

## 8. Boundaries: the walls and how the city meets them (`plan.boundaries`)

Every deck has four walls, floor to ceiling, 6 m thick, standing just outside the section's ground: `s0` and `s1` close
the ends of the arc, `x0` and `x1` the sides.

| Wall kind | What it is | Beyond it |
|---|---|---|
| **Bulkhead** | A structural frame of the habitat: solid, ribbed, the city built up to it | Nothing visible |
| **Window** | A pressure wall with tall windows between its ribs | The **backdrop**: the rest of the ring in low detail, still curving upward, so the habitat reads as continuing (`backdrop = true`) |

The ends of the arc are windows more often than the sides (65 % against 25 %): looking along the spin direction is where
the curve shows. A wall the crew passes through is always a bulkhead, so the entry and exit doors are gates in a solid
wall.

**Gates** are where a road meets a wall. The bulkheads are the section's lockdown doors (fiction: §3, city-spine.md §1):
every road door is shut for the whole mission, and they all look the same (the bunker-framed sliding door; siren and
lamps only while it opens; nothing marks its role).

| Gate (`kind`, `role`) | Where | |
|---|---|---|
| **Road door** (`blast_door`, role `""`; 14 m gate, 12.8 x 9 m clear, `h` 9) | Every road that meets an end wall; about a third of the cross streets at the side walls; a spine end that is neither entry nor exit (role `"none"`, on the avenue lane) | Shut (lockdown). Waves come through some of them from the far side (a staging bay behind). A `cordon` hook stands in front of each |
| **Entry / exit road door** (`road_door`, role `entry` / `exit`; 14 m, `h` 9) | The spine's main road (centred on the avenue lane): entry in the top deck's s0 wall, exit in the lowest deck's wall at the end of its crossing | The same door. A docking bay behind (20 m wide, 26 m deep, the inner blast door at its back). The crew spawns in the entry bay and walks out when it opens; the exit opens when the hold is done. Never a wave source |
| **Tram door** (`tram_door`, role `""`; 3.8 m, `h` 4.6) | Top deck only, both end walls, centred on the rail lane | The same door, smaller (too narrow for a mech). Open: the train runs through it into a 40 m dark tunnel. The train runs only while its door is open. Never a wave source |
| **Collapsed** (`collapsed`, role `"none"`) | Some spine ends (rolled 40 % where the spine end is neither entry nor exit) | Built as a shut road door that never opens |
| (none) | The remaining cross streets | The street ends in a T at the perimeter road |

On the spine only the main road meets a door; the rest of the spine's 40 m is plain wall (the service roads stop short of
it). The 48.8 m spine-wide gates are gone (2026-11-27).

**How the city transitions into a wall:**
- A **perimeter road** (12 m) runs along the inside of every wall: the last ring of circulation for vehicles and patrols,
  and the gap that keeps the wall readable as a wall. Cells stop at it.
- **Against a bulkhead** the far side of the perimeter road is the wall itself: ribs at every road line, service
  galleries and pipe runs between them, lean-to structures (sheds, substations, stairs) as wall dressing. Not walkable
  above the gallery level; it is the map's hard edge.
- **Against a window wall** the perimeter road is a promenade: low sill, windows, the backdrop beyond.
- **Ways down sit next to the end walls**: the critical ramp mouth or lift is in the last row before the wall (§3), so
  the chokepoint fight has the wall at its back and the route never dead-ends.
- **The spine** runs wall to wall on every deck; its main road ends at a road door; on the top deck the tram runs on
  through its own door and tunnel.
- **The backdrop** is the city generator's or the scene's: a low-detail continuation of the deck and ceiling beyond
  window walls, and nothing beyond bulkheads.

## 9. Enemy placement hooks (`plan.hooks`)

The planner marks positions; the gameplay pass decides what stands there.

| Hook | Where | Intent |
|---|---|---|
| `checkpoint` heavy | The head of every way down | The chokepoint fight of each deck; cordons, barriers, turrets |
| `checkpoint` light | The express lift on every deck | Guards on the locked lift |
| `patrol` | A loop on the roads around every park | Patrols with long sightlines across open ground; the park is where they see you |
| `holding` | The built-up cell farthest from the route, one per deck | Where civilians are held: the optional branch worth the detour |
| `station` | Every transit region | Vehicles (motor pool at the entry), rail, resupply |
| `cordon` | In front of every sealed blast door | A small guard post; reinforcements could arrive through the door later. Its barrier-block dressing (`LifeBarriers`) was removed 2026-11-26 by user decision; the hook and its encounter site remain |

Squad spawns, relays and spotters (§7 of the game design) come later and should key off the same graph: relays on the
spine, spotters on park edges and shaft rims.

## 10. Occupation dressing hooks

`banner` at every transit region (station fronts are where the occupier's signage hangs; banners are destructible),
`pylon` along the spine at every other cross street (surveillance over the main road), cordons at checkpoints and
sealed blast doors (§8). The city generator and the dressing pass place the props.

## 11. The plan format (for the city generator and gameplay passes)

`SectionPlan.make({"seed": n, ...})` returns plain data; `checksum()` covers all of it. Coordinates are **per-deck arc
coordinates** `(x, s)`: x along the axis with 0 on the section's centre line, s along the spin direction with 0 at the
middle of the section, in metres on that deck. Shared things carry an **angle** `theta`; `s = theta * radius_of(k)`.

| | |
|---|---|
| `deck_count`, `cols`, `rows`, `span` | Grid size; `span` = the section's angle |
| `radius_of(k)`, `clear_height()`, `arc_of(k)` | Deck k's floor radius, the 40 m clear height, its arc length |
| `ring(k)`, `deck_offset(k)`, `to_world(k, x, s, h)` | A `RingFrame` for deck k and the offset that puts every deck on one axis |
| `decks[k].zones[row][col]`, `zone(k, c, r)` | urban / park / industrial / open / transit |
| `decks[k].regions` | `{kind, cells, rect}`: joined cells of one zone |
| `decks[k].keep_clear` | Rects that must stay unbuilt (shaft landings) |
| `cell_rect(k, c, r)` | The buildable ground of a cell (roads excluded) |
| `roads`, `col_x`, `row_theta`, `line_width()`, `lane_x()` | The road lines and the spine's lanes |
| `pillars` | `{id, col, row, x, theta, lift, stops}`; `pillar_point(k, id)`, `pillar_style(k, id)`, `pillar_radius(k, id)` |
| `connectors` | `{kind, role, from, to, stops, vehicles, two_way, locked, x0, x1, theta0, theta1, col, row, pillar, top, bottom, …}`; a ramp's theta0 / theta1 are its whole-row span, and it also carries `run_top` / `run_foot`: the ANGLES (radians, like theta0) where its slope starts (`ramp_end_inset` past the top cross line, measured on the upper deck) and ends (as far short of the foot cross line, on the lower deck); `ramp_run(ci, k)` gives them as s on deck k. `connector_rect(ci, k)` (the floor cut / landing) of a ramp is its run, `is_hole(ci, k)` |
| `entry`, `extraction`, `route` | Road crossings and cells; `route.vehicle`, `route.mech` |
| `road_graph()`, `mech_graph()`, `walk()` | The graphs behind the route, for AI and vehicle routing |
| `boundaries` | Four per deck: `{deck, edge: s0/s1/x0/x1, kind: bulkhead/window, backdrop, gates: [{kind: road_door/blast_door/collapsed/tram_door, role: entry/exit/none/"", axis, line, x, s, width, h}]}` (§8); `boundary(k, edge)`, `boundary_rect(k, edge)` |
| `hooks` | §9, §10 |
| `deck_view(k)` | One deck in one Dictionary, in that deck's `(x, s)`: `extent`, `blocks` (cell rect, zone, region, pillar), `pillars`, `road_strips` (the spine split into its four lanes; a strip's `kind` is perimeter / arterial / cross / avenue / rail / verge / ramp_lane: the rail lane is `rail` on deck 0, `verge` elsewhere), `connectors` (part: hole / landing / stop), `ceiling_openings` (the holes of the deck above), `keep_clear`, `walls`. Read-only; the strips and blocks tile the deck exactly. A ramp hole crosses the cross-street strips: cut it out of each, or bridge it |
| `spine_lanes(k)`, `lane_kind(k, lane)` | The spine's lanes on deck k, west to east: `[{lane, a, b, kind}]` with `kind` avenue / rail / verge / ramp_lane |

**What the city generator should take from it:** build inside `cell_rect` / region rects only; put a pillar tower exactly
at each `pillar_point` with at least `pillar_radius`, styled by `pillar_style`; leave `keep_clear` and connector
footprints unbuilt; cut the floor where `is_hole`; treat the plan's roads as given and add only streets inside regions; build each wall at `boundary_rect` in its kind, with
its gates, and a low-detail backdrop beyond the walls whose `backdrop` is true.

## 12. Networking

The section is static world data: the host sends the mission seed and planner params (`Net.SPAWN`), every
machine runs the planner and compares `checksum()` (rule 4, §3.5). No global randomness; looks use `cosmetic_seed()`.

## 13. Decisions and open points

Answered by the user (2026-11-22):

1. **Section size: to be settled by playtest.** Target mission length is **30 minutes or less, probably nearer 15**. The
   single demo district currently clears in about 2 minutes. The 3 decks x 540 m x 270 m default stays provisional
   until a multi-deck section can be played.
2. **Mission end: "finish the mission"**, not yet defined. The top-in, bottom-out route (in by the entry road door, out by the exit road door) stays as
   the provisional shape; out-and-back is not adopted. What finishing means is an objectives question (game design §8).
3. **Pillar density: fine as seen in the demo city** (one per ~90 m cell).
4. **Ramps: straight only for now.** Spiral ramps are a later consideration.
5. **Lowest deck: no shafts or windows to the hull yet.**
6. **Ring radius: free** (the map is an arc segment; 400 m default, tune in the lab).

7. **Boundary walls: fine for now** (2026-11-22), as shown: the section plan's wall kinds and gates, the city
   generator's bulkhead with a blast door and its window wall, and the current bulkhead / window mix.

Open: nothing waiting on the user. Still to settle by playtest: section size (item 1); still undefined: what finishing the
mission means (item 2).

## 14. Demo objective and end conditions (co-op demo, 2026-11-22)

> **Revive and the crew-wipe loss are deferred** (user, 2026-11-22: "Don't do revive yet"). The win side below stands. The
> loss rule is built in `MissionRules` but **off by default** (`make(sec, {"wipe": true})` turns it on): until revive
> exists a disabled mech still respawns on its own, and the mission cannot be lost. The loss text below describes what
> switches on with revive.

The smallest mission that uses the section: **clear every deck, then reach the exit road door.** It stands in for
"finish the mission" (§13 item 2) until real objectives are designed (game design §8).

**Objectives**, in order, derived from the plan on every machine (nothing is sent):

| id | Done when | |
|---|---|---|
| `clear_k` (one per deck) | No enemy that spawned on deck k is alive | Latches: stays done |
| `extract` | Every `clear_k` is done and a standing crew mech is inside the extraction zone | The zone is the spine's width, 40 m deep, in front of the exit road door on the lowest deck. Optional (`extract: false` makes the win "all enemies down") |

**Won**: every objective done. **Lost**: every crew mech still in the mission is downed at the same time (solo: downed is
lost at once). A downed mech stays down until a teammate revives it: no respawn, no bleed-out. The outcome latches; a win
is checked before a loss.

The loss has a **1 s grace** (`wipe_grace`): everyone must stay downed for that long on the shared clock. The host reads
other machines' downed flags with link delay, so a revive that lands as the last teammate falls must not end the mission.

**Who does what** (the fourth shape of AGENTS.md rule 6: host-arbitrated world state):

- `MissionRules` (`scripts/world/section/mission_rules.gd`) is a pure evaluator: no nodes, no network, no randomness.
  `MissionRules.make(section, overrides)` builds the objective list.
- The **host** feeds it facts a few times a second: `evaluate({"t": shared-clock seconds, "enemies": [alive per deck], "crew": [{peer,
  downed, deck, x, s}]})`. When it returns true the host broadcasts `state()` (`{outcome, reason, done, left, current}`) as one reliable
  event; clients call `apply_state(d)`. On `won` / `lost` the mission flow ends the mission and returns to the hangar.
- The HUD reads `text()` ("Clear deck 2: 5 hostiles left", "Reach the extraction portal") and `marker()` (`{deck, x, s}`
  of the extraction zone once the decks are clear).
- "Downed" is the mech's own decision: `PlayerTarget.disabled`, set by its owner and mirrored to the host's puppets by
  the mech stream. The revive verb belongs to combat (`docs/design/weapons.md`; starting numbers: within 12 m, a 4 s hold,
  back at half HP on every component, cold heat), applied by the downed mech's owner. The evaluator only reads the flag.

Agreed with Engine (wiring, HUD, `mission.state` event, extract on for the first demo, each enemy carries its
`spawn_deck`) and Weapons (downed flag, no auto-respawn in crew missions, the grace) on 2026-11-22.

Enemies stay on the deck they spawn on in the demo, so "spawn deck" and "where it is" are the same thing; if that changes,
the count still goes by spawn deck.

## 15. Finding the last enemies (research, 2026-11-22)

Playtest problem (user): "If you can't find the last enemies on a level you can get stuck." A clear-every-deck objective
has this built in: the last 5 % of enemies cost as much time as the first 50 %. How other games deal with it:

| Technique | Who does it | What it costs | Fit for babamech |
|---|---|---|---|
| **Remaining count on the HUD** | Warframe Exterminate (count under the minimap), Helldivers 2 Eradicate (kill total), wave shooters generally | Nothing; but a count alone tells you *that* you are stuck, not where to go. Warframe players complained for years about "looking for that last enemy before running to extraction" | Already there (`MissionRules.text()`); necessary, not sufficient |
| **Markers on the targets** | Armored Core 6 marks every required target and the mission ends when the marked ones are down; Deep Rock Galactic shows Dreadnought cocoons as large red dots on the terrain scanner; Warframe's waypoints lead back to stragglers; Halo Firefight has an enemy-waypoint setting | Removes the hunt entirely if always on; fine when the fight, not the search, is the game | Yes, but **late**: only for the last few, after a delay, so exploring still matters early |
| **Enemies come to you** (hunt-out) | Left 4 Dead's Director sends mobs at the survivors rather than waiting to be found; Killing Floor's tougher zeds enrage when they are among the last few; many wave shooters make the last enemies rush | Needs pathing that works everywhere; static enemies (turrets) can't do it | Yes for mobile enemies: antigravity's rule |
| **Kill quota instead of kill-all** | Helldivers 2 Eradicate (kill N, enemies keep arriving); Warframe now spawns more enemies than the required kills, so the quota is reachable without finding everyone | Needs respawning enemies or a surplus; "clear" no longer means empty | Not now (fixed spawns per deck); it is the fallback if hunt-out + markers still leave people stuck |
| **Objective is a few named targets, not everyone** | Deep Rock Galactic Elimination (2-3 Dreadnoughts), Armored Core 6 (the warships, the artillery), MechWarrior 5 assassination | The level can stay populated; needs boss-grade targets | Later: a heavy checkpoint or a siege tank per deck as the real objective (the hooks in §9 exist for this) |
| **Arena lock with respawning fodder** | Doom Eternal: the doors open when the required demons are dead; fodder keeps respawning as a resource and does not count | Hand-built arenas; no search because the space is closed | No: the decks are open districts |
| **Final wave / reinforcements** | Helldivers 2 and Deep Rock Galactic swarms, Halo Firefight rounds | Spawning in sight lines, pacing work | Later, as the climax of a deck; it also ends a deck on a fight instead of a search |
| **A scan ability** | Deep Rock Galactic's terrain scanner, Armored Core 6's scan (also opens doors), radar in most mech games | A button and a cooldown; makes finding things a player skill | Later, as back equipment (`docs/design/back-equipment.md`) |
| **A safety valve** | (What is missing where it goes wrong: MechWarrior 5 has long-standing reports of a last enemy stuck on a hilltop or never deploying, with "reload the mission" as the fix) | A rule that an enemy nobody can reach stops counting | Yes: cheap insurance against a soft-lock |

Sources: Warframe wiki and forums (Exterminate; "Lost enemies in exterminate missions"; update 19.11 notes), Deep Rock
Galactic wiki and Gamepressure guide (Elimination), Helldivers wiki (Eradicate), Push Square and Fextralife (Armored Core 6
missions), Steam and GOG forums (MechWarrior 5 stuck missions; Doom Eternal arenas), Destructoid (Killing Floor 2 patch
notes), Giant Bomb (Halo Firefight settings), Valve's "AI systems of Left 4 Dead". The Earth Defense Force, Destiny and
Battlefield / Call of Duty lookups found nothing specific; nothing here leans on them.

### Recommendation: escalate per deck, cheapest help first

The count is always shown. Then, **per deck**, as the deck runs down:

1. **Hunt-out** (antigravity, in progress). When few mobile enemies are left on a deck (suggest 3 or fewer) **or** the deck
   has been quiet for a while (suggest 30 s with no enemy on that deck alerted, firing or damaged), the remaining mobile
   enemies leave cover and go for the nearest crew mech. Telegraph rule still applies (0.3 s minimum).
2. **Reveal.** Enemies that cannot come (turrets), and any hunter that still has not reached a fight 20 s after hunting
   began, are **revealed**: a marker on the HUD and the map for every crew member, with distance. Revealed stays on until
   the enemy dies. This is the Armored Core / Deep Rock answer, applied only to the tail.
3. **Safety valve.** A revealed enemy that has taken no damage and dealt none for 120 s is removed by the host and counts
   as destroyed (stuck in geometry, fell out of the world, unreachable roof). Nobody should ever need to restart.

Say it out loud: one comms line and a ping sound when a deck's stragglers are revealed ("Last hostiles marked"), so the
crew knows why markers appeared.

Not now: a kill quota, a final wave, a scan ability, named targets. Named targets (one heavy per deck as the objective,
the rest optional) is the better long-term shape and the one to try when objectives get designed; the quota is the fallback
if playtests still stall.

**What changes where.** `MissionRules` needs nothing: it counts alive enemies per deck, however they die. Enemies (host)
own the hunt and the `revealed` flag; the enemy stream carries the flag to every machine; the HUD draws a marker for each
revealed enemy and already shows the count.

## 16. Encounter pacing along a deck (2026-11-22)

Playtest problem (user): the enemies are almost all clustered around the crew's start on the first deck. The rule:

**Each deck is a sequence of encounters from where the crew arrives to where it leaves**, not a population scattered
around the spawn.

| Stretch of the deck | What is there |
|---|---|
| **Arrival bubble** (70 m around the arrival point) | Nothing. The crew gets its bearings; on lower decks this is the ramp foot or the lift lobby, so nobody is shot while still on the ramp |
| **First contact** (about 110 m in, on the avenue) | One light group: a scout pair, a drone. Teaches the deck's enemy mix before it matters |
| **The crossing** | Groups at the plan's landmarks, light to medium: stations, patrol loops in parks, holding areas, cordons at sealed gates, the landing under a shaft, the locked express lift's stop |
| **Departure** (the ramp head or lift down; on the lowest deck, the exit road door) | The deck's heavy group: the checkpoint holding the way down. The climax of the deck |

Rules of thumb for the spawner:

- **Budget rises along the deck.** A site's share of the deck's enemy budget is its weight (light 1, medium 2, heavy 4)
  times `0.6 + 0.8 x progress`, normalised over the deck. Roughly a fifth of the deck's enemies sit in the first third.
- **No two groups closer than 40 m**; sites that close are one encounter.
- **Deeper decks are heavier** (§4): scale the deck's whole budget, not just the last group.
- **Static enemies sit at the heavy sites** (turrets on roofs overlooking the departure checkpoint), mobile ones at the
  light and medium ones, so the hunt-out rule of §15 has something that can move.
- A branch (the express lift stop, a holding area off the route) gets a group too: going off the route should find
  something, but never the deck's heaviest fight.

**From the plan** (derived, deterministic, not part of the checksum): `arrival(k)` and `departure(k)` give the two ends
of deck k's crossing (`{deck, kind, x, s, connector}`); `encounter_sites(k)` gives the ordered list
(`{deck, kind, x, s, progress, dist, weight, share, safe}`), with the bubble flagged `safe` and the shares already
computed. The spawner snaps each site to real ground and roofs in that deck's city plan; the plan knows districts and
roads, not buildings.

**Known limit (2026-11-22).** A ramp is about 270 m long and lands part-way along the deck below, so on a deck entered by
ramp the crossing from arrival to departure can be short (169 m on seed 1's middle deck; as little as 40 m with very
large cells) and a large part of the deck lies *behind* the arrival. Those sites get `progress` 0 and the lowest shares:
they play as side encounters off the route. If playtests show half a deck going unused, the fix is in the planner (land
ramps nearer the end wall, or route the next way down at the far end), not in the spawner.
