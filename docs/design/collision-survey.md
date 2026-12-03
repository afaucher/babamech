# Collision survey (playtest backlog R2.25a, 2026-11-26/27)

Where a mech gets stuck against the world's collision, by collider kind, and what was changed. Environment subagent.
Absorbs R2.19 (low box corners) and R2.23 (stuck on a supply depot).

## How it was measured

- Harness: `scripts/test_support/stuck_probe.gd` (`StuckProbe`, tests only), shared with `tests/test_ramp_stuck.gd`.
  The real mech (`MechSpawn.make`: `MechController`, its capsule, step-up and move_and_slide settings) is stepped by
  hand at 60 Hz (deterministic). From a start point it walks 1 s into a target, rests, lands if it walked off an edge,
  then is driven 0.5 s each way along the two faces' normals (+u, -u, +v, -v) and back toward its start. A way counts as
  free at 0.5 m of progress. **Cornered**: free in fewer than 2 of the 4 ways (a dead-end nook does that). **Pinned**:
  cornered and it cannot even walk back the way it came. Only pins are findings.
- Sweep: `tests/test_collision_survey.gd`. The real stack (`CityStack`, default options) of section seeds 1, 2, 4, 6, 9
  and 22, all 3 decks (curved ring decks), with the real mission on it (`MissionPlan.make`, `CityStack.setup_mission`:
  wave gates and staging bays, air doors, lift doors, flag mast, defend relay; supply depots where
  `MissionDepots.place_on` puts them). Every enabled box / convex collision shape is grouped by kind (district shapes
  carry meta `col_kind`; mission pieces by their body). At each exposed vertical corner (the hull of its footprint turns
  by more than 25 deg, the point just outside it is in no collider, the corner rises 0.35 m or more) the Strider
  (r 2.2, h 8) and the Bulwark (r 3.6, h 8) each walk in from the diagonal, from along each face, and off the top.
  Full survey: up to 80 corners per kind and deck (`BABAMECH_SURVEY=1`); the regression test: seeds 9, 22, 4, up to 10.
- Tram cars are only solid while stopped, so a static copy of a car's box (3 x 3.3 x 9 m) is probed on a clear plaza.
- Street props (trees, lamps, benches, bins, sign posts, roof units) have **no physics collision** (CityProps: they
  topple and are shoved, they never block a mech). Signs (`city_signs.gd`): no collision. Lift doors: no collision (the
  pillar core is solid). The cordon barricades (`life_barriers.gd`) had no collision and are being removed from the game.

## The mechanism

Measured with single shapes on a plaza of a real deck (tops in m over the mech's feet):

| shape | Strider | Bulwark |
| --- | --- | --- |
| box, top 0.8 - 2.2 | 0 pins | 0 |
| box, top 2.4 - 5.8 | pins (all 4 ways and back: 0.0 m) | pins at 3.6 - 4.4 |
| box, top 6.2 and up | 0 | 0 |
| same box, vertical edges rounded with true cylinders (r 0.15 - 0.6) | 0 | 0 |
| same box, edges filleted as a convex polygon (1-3 facets, r 0.15 / 0.4) | pins (as many or more) | pins |
| any top edge level with the capsule's equator (its radius over the feet, +-0.05 m) | pins, rounded or not | pins |

1. **The pin band.** A capsule walking round a vertical box corner whose top lies on the capsule's straight
   (cylindrical) side is pinned there: Strider 2.2 - 5.8 m, Bulwark 3.6 - 4.4 m over its feet. (The ramp-end work
   estimated 1.25 m as the lower bound; 1.4 - 2.2 m boxes pinned nothing here.) Polygon facets do not help, true
   cylinders do.
2. **The equator edge.** A top edge exactly at the capsule's radius over its feet (2.2 m Strider, 3.6 m Bulwark) pins it
   whatever the corner shape. Found once in the world (sinking ramp parapets, below).
3. **Off the top.** A mech that jumped onto a narrow top (a relay cabinet, a podium edge) can perch or drop into a gap
   narrower than its capsule. These need a jump to reach.

## Findings by kind (full survey, 6 seeds, both capsules)

"Before" is the original collision (the first pass, pinned = cornered in fewer than 2 ways, so dead-end nooks counted
too; the second pass with the back-way rule is in brackets where it differs). "After" is with every fix below.

| kind | corners (full) | probes after | pinned before | pinned after | cause | example (seed / deck / corner x, s) |
| --- | --- | --- | --- | --- | --- | --- |
| tier_upper (roof bulkheads, setbacks) | 2994 | 4465 + 2638 off top | 156 (124) | 1 + 2 off top | pin band on a roof | 1 / 0 / (-7.8, 241.4) |
| tier_ground (building bases, podiums) | 3814 | 4463 + 1210 off top | 62 (14) | 7 walking, 7 off top; 0 walking since R2.30c | gaps 4.0-4.2 m between buildings (narrower than the Strider): closed by the plan since 2026-11-28 ("Layout", below); drops off 6.5 m podiums | 2 / 1 / (117.7, 123.6) |
| depot | 124 | 744 + 248 off top | 22 (13) | 0 | pin band (4.35 m box); fixed by Missions | 2 / 0 / (-99.5, 28.0) |
| solid_column (arcade, portico) | 360 | 3963 | 12 (10) | 0 | Bulwark wedged on box column corners | 2 / 2 / (-14.4, -192.7) |
| tram_car (synthetic) | 24 | 72 | not swept | 5 | pin band (3.3 m box); not fixed | 2 / 0 / (10.5, 67.1) |
| relay | 16-48 | 193 + 55 off top | 1, +3 of 28 synthetic | 0 walking, 2 off top | pin band (5.2 m box), 0.5-0.7 m past drawn | 22 / 1 / (-99.1, -260.9) |
| parapet (sinking ramp mouths) | 4178 | 2480 | 0 full, 1 in the regression sample | 0 | top edge at the Strider's equator | 9 / 0 / (-70.0, 176.0) |
| solid_skylight | 1352 | 2257 (ledges) | 6 (1), all off top beside bulkheads | 0 | (the bulkheads) | 1 / 1 / (-97.0, 269.9) |
| pier | 1056 | 752 | 4 (0) | 0 | dead-end nooks under a ramp, not pins | 1 / 1 / (-64.0, -35.7) |
| flag_mast | 128-384 | 936 | 0 | 0 | base 1 m past drawn (a) | - |
| gate, air_door, ramp_end, ramp_deck, hole_curb, column (park) | 212-4850 each | 42-2480 each | 0 | 0 | - | - |

Counts differ between passes where the corner rule changed (convex shapes' tops) and fixed shapes add corners (a
rounded box's two boxes); "probes" is approaches that met the corner. Residuals after the fixes: tier_upper 1 (seed 1,
deck 2, (100.3, 302.3) on a roof at 15.5 m: it creeps 0.3 - 0.5 m every way, slow rather than held), the tier_ground gap
wedges and the off-the-top pins (below), and the tram car.

### Per kind

- **Roof bulkheads and setbacks (`tier_upper`)**: the worst. A roof's 2.4 m plant room, an apartment's 2.8 m stair
  bulkhead, a 3.2 m one-floor setback: tops in the Strider's band over the roof it stands on. Example: seed 1, deck 0,
  corner (-7.8, 241.4), roof at 19.7 m, top 22.1 m: a Strider walking into it rests at (-8.19, 239.10) and moves 0.0 m
  every way. Collision matches the mesh; the shape is the problem. **Fixed** (rounded edges).
- **Supply depots (`depot`)**: the 6 x 4 x 4.35 m box, top in both bands (R2.23). Example: seed 2, deck 0, corner
  (-99.5, 28.0). **Fixed by Missions** (their own probe, `tests/test_supply_depot.gd` G): one convex shape over the
  visible footprint with a flat top at 6.2 m. Now 0.
- **Arcade / portico columns (`solid_column`)**: a Bulwark squeezing past an arcade's 1.2 m box columns (8 m clear
  between, its capsule 7.2 m) wedged on a column corner and could not back out. Example: seed 2, deck 2, corner
  (-14.4, -192.7), rests (-10.80, -194.01), free only +v 1.26 m. **Fixed** (rounded edges).
- **Building bases (`tier_ground`)**: walking round, 7 pins, all at the mouth of a gap between two buildings 4.0 - 4.2 m
  wide, narrower than the Strider's 4.4 m capsule: it walks into the mouth and wedges between the two corners (seed 2,
  deck 1: buildings at s 113.1-123.6 and 127.9-142.3, x 96.5-118, a Strider at (118.18, 125.74) free only one way;
  seed 1, deck 0: s 238.2 / 242.2 at x 79.5-102, 4.0 m). Collision matches the mesh; the layout makes the slot. Off the
  top of 6.5 m podiums: mechs dropping into such gaps (7). **Fixed in the plan (R2.30c, 2026-11-28)**: see "Layout".
- **Defend relay (`relay`)**: one 4.2 x 5.4 x 4.2 m box: 0.5 - 0.7 m past the drawn cabinet above the 1 m plinth
  (finding a), its corners' 5.2 m top in the Strider's band (b): the synthetic probe pinned 3 of 28 approaches.
  **Fixed**: plinth box (top 1.0) + the cabinet at its cap's outline (3.2 m, to 4.25 m) with rounded edges. Left: a
  Strider that jumps onto the 3.2 m cabinet top can perch there (off the top, see "Off the top").
- **Flag mast (`flag_mast`)**: no pins, but its base was one 3.6 x 1.6 m box standing up to 1 m past the drawn upper
  steps (a). **Fixed**: the three drawn steps (each under 0.6 m) and the pole.
- **Sinking ramp parapets (`parapet`)**: where a ramp sinks into a floor hole, the parapet guard (2.5 m over the ribbon)
  has its top edge pass 2.2 m over the deck beside it: the equator edge. Seed 9, deck 0, ramp x -70..-60, s 180 (mouth):
  a Strider on the deck at (-72.2, 178.3) next to the 0.5 m hole curb was pinned (only one way free, not back).
  **Fixed**: a mouth guard over each parapet, END_GUARD (6.5 m) tall like the end blocks, from the mouth until the
  ribbon is 0.8 m below the deck (the crossing is inside it; its end face is 1.7 m over the deck). **Visible since
  2026-11-28 (R2.30a)**: the guard is a drawn raised parapet (`CityStreets.MOUTH_TOP` 6.5 m over the deck, to
  `MOUTH_DROP` 0.8 m; kind `ramp_mouth`) and the end blocks are drawn end pylons (`CityStreets.END_H` 6.8 m boxes;
  kind `ramp_end`), collision from the same numbers (docs/design/city-spine.md "Visible ramp guards").
- **Piers under ramps (`pier`)**: 4 cornered spots (seeds 1, 2, 4, deck 1, beside a pier near a ramp foot, under the
  soffit) in the first pass; all walk back out: dead-end nooks, not pins.
- **Skylights (`solid_skylight`)**: 0.4 m curbs, never pinned walking round; the off-the-top pins were mechs on roofs
  next to bulkheads (fixed with those).
- **Ramp ends, gates and staging bays, air doors, hole curbs, park columns and rings, ramp decks**: 0 pins.
- **Tram cars (`tram_car`, synthetic)**: the 3 x 3.3 x 9 m box, top in the Strider's band: 2 pins of 24-46 approaches
  per run. Not fixed (not my file): see "For other owners".

### Collision past the drawn mesh (finding a)

- Relay: fixed (above). Flag base: fixed (above). The relay cabinet's collision follows the cap (3.2 m), 0.2 m outside
  the drawn 2.8 m cabinet under the cap's overhang.
- Ramp parapets (2.5 m over the 1 m drawn) are invisible on purpose (a mech must not step over a parapet). The end blocks
  and mouth guards (6.5 m over the 1.3 m / 1 m drawn) were too, until R2.30a (2026-11-28) drew them as tall as they
  collide: end pylons and raised mouth parapets. A rounded pylon shaft (`rounded_box`) was tried there and pinned a
  Strider at 6 test_ramp_stuck starts (pylon foot / mouth corners, seeds 1, 4, 6, 9) where the plain box never did, so
  the pylon keeps a box shaft: rounding is not a pin cure everywhere. A sloped 0.3 m cap over the box (convex prism)
  pinned one too (seed 1, deck 0, x -65 s 167: the capsule's upper hemisphere under the slope); the pylon is one 6.8 m box.
- Building tiers, solids, gables, columns, walls, gate frames: built from the same numbers as their meshes (no
  overhang found). The rounded edges cut at most 4 cm (r 0.15) off a drawn corner's diagonal.

## Fixes (collision only: meshes, plans, checksums and geometry digests unchanged)

- `scripts/world/city/city_geo.gd`: `PIN_LOW`, `PIN_HIGH`, `ROUND_R`, `rounded_box()` (two crossing boxes and a cylinder
  in each corner: flush with the box's faces), `in_pin_band()`.
- `scripts/world/city/city_district.gd`: building tiers whose top is in the pin band over the ground or roof they stand
  on, and every `column` solid, use `rounded_box` (`_rounded`); sinking ramps get a mouth guard (`SUNK_DROP`; drawn since R2.30a: `CityStreets.MOUTH_TOP` / `MOUTH_DROP`); every
  collision shape carries meta `col_kind` (the survey's grouping; nothing reads it at runtime).
- `scripts/mission/world/mission_relay_asset.gd`: plinth box + rounded cabinet (was one 4.2 x 5.4 x 4.2 box).
- `scripts/mission/world/mission_flag_mast.gd`: the stepped base as drawn (was one 3.6 x 1.6 x 3.6 box).
- No change needed in `mission_gate_door.gd`, `mission_lift_door.gd`, `mission_props.gd`, `city_props.gd`,
  `city_signs.gd`, `city_walls.gd`, `city_streets.gd`.

Rounding vs full height (Missions measured rounded corners WORSE on their depot, 73 traps vs 17): on the stack's curved
decks this harness found rounded tiers remove the pins (tier_upper walking round: 120 of 6681 probes before, 1 of 4465
after, full survey; the regression sample with the rounding switched off pinned 7 of 264, with it 0; arcade columns
10 of 2010 before, 0 of 3963 after), and rounded boxes stayed at 0 on every height tried except the
equator edge. A likely difference: rounded corners still pin wherever a top edge sits at a capsule's radius over its
feet, which a 4.35 m roof on a sidewalk-high pad is close to for the Bulwark (3.6 m + feet). Full height was not used for
tiers because a 2.4 m roof bulkhead would need an invisible column to 8 m over a roof.

## Needs sign-off

None of the fixes changes what is drawn or the shape of play. Two invisible-collision additions, in the spirit of the
existing END_GUARD: the mouth guards (6.5 m posts over the first metres of a sinking ramp's parapets: a mech can no
longer jump over the parapet there into the hole, which the 2.5 m guard nearly prevented already). Signed off as
"make them visible" (R2.30a): since 2026-11-28 both are drawn (end pylons, raised mouth parapets); END_GUARD and
SUNK_DROP are gone (tests/test_ramp_mouth_guard.gd keeps the no-hop-over rule).

## For Missions

- Depots: fixed on your side (0 pins of 992 / 512 probes). Nothing more.
- Placement could keep objective sites and depots off narrow plaza nooks, but the survey found no pin caused by
  placement.

## For other owners

- **Tram cars** (`scripts/world/life/life_tram_cars.gd`, whoever owns ambient life): the car's box (3 x 3.3 x 9 m) has
  its top in the Strider's band: a Strider walking round a stopped car's corner is pinned (2 of 24 approaches per seed
  in the synthetic probe). Proposed fix: build the car's collision with `CityGeo.rounded_box(body, IDENTITY,
  Vector3(0, CAR_H * 0.5 + 0.1, 0), Vector3(CAR_W, CAR_H, CAR_L))` (drawn car is a rounded loft anyway), then drop
  `tram_car` from `KNOWN` in `tests/test_collision_survey.gd`. Note `_touching` / `_blocked` query the car shape; they
  would take the 6 shapes or keep a box for queries.
- **Mech (R2.25b, the controller's stuck safety net)**: what collision alone cannot remove: perching on a jump-only top
  (the relay cabinet's 3.2 m top, podium edges) and a Bulwark dropping into a gap between buildings narrower than its
  capsule (layout: alleys and setback gaps under 7.2 m), and any equator edge. Counted in the test as `<kind>_top`
  (known, not failed).
- **Layout (Environment): resolved 2026-11-28 (R2.30c, user rule "close building gaps under about 5 m")**: see "Layout"
  below. A Bulwark can still wedge in a 5 - 7.2 m gap (left as they are by the user's rule): `<kind>_gap_wide`, known
  (the controller's stuck safety net, R2.25b).

## Layout: building gaps (R2.30c, 2026-11-28, Environment subagent)

The plan rule (docs/design/city-variety.md "No building gap between 3 and 5 m"): no gap between two buildings has a
width in [3, 5) m anywhere over the height they share; the plan closes such gaps on the lots (slit 1.0 m, or a 2.4 m
footpath where the slot runs through) and between upper tiers, or opens one to 5 m where it cannot close. Measured over
section seeds 1-100 (every deck) and stand-alone 1-20: 22633 facing tier pairs in the band before, 0 after
(tests/gap_survey_probe.gd). Tested in `tests/test_collision_survey.gd`: the plan assertion over those 320 plans (GapCheck,
and CityPlan.building_gaps), a Strider pinned in a gap narrower than its capsule (`<kind>_gap`) now fails, and on the swept
stacks the Strider walks into the mouths of closed gaps (`gap_mouth`, up to 12 a deck) from the street: regression sample
52 probes, 0 pinned, no `tier_ground` pin and no `<kind>_gap` line at all.

Full survey after the rule (BABAMECH_SURVEY=1, the 6 seeds, up to 80 corners a kind and deck): `tier_ground` 4328 probes
walking, 0 pinned (was 7), 1177 off the top, 0; `gap_mouth` 126 probes, 0 pinned; no `<kind>_gap` / `<kind>_gap_wide`
line. Left in the full run (not in the regression sample; spots that moved with the layout, not gap wedges by
GapCheck): `tier_upper` 1 of 4596 (seed 6, deck 1, corner (-106.8, 233.4): a sage penthouse that the grown lot now makes
big enough (13 m) for its setback, its corner against the office wall across a 1.3 m slit, on a 3 m roof ledge over a
13 m roof; the earlier residual at seed 1 deck 2 is gone) and `solid_skylight_ledge` 3 of 2342, mechs walking off a roof
past a skylight curb: two Bulwarks into 5.6 - 7 m gaps (the known Bulwark case: kept by the user's rule), one Strider
(seed 22, deck 1, from the sage roof at 13 m by (-62.7, -236.2)) held at 8.3 m at the corner where a 7 m gap meets a
2.4 m footpath. For the Mech session's stuck safety net (R2.25b) / a later layout pass.

## Ceiling cover (W1.5, 2026-11-28, Environment subagent)

Playtest: the chase camera saw through the deck ceiling (the underside of the slab above) when a mech flew or thrusted
up near it. The camera stops on the collision (`ChaseCamera`: rays, every layer, 0.75 m margin), so wherever something is
drawn under or through the ceiling with no collision at or below it, the camera ends inside that geometry or above it,
looking into the empty slab.

**Audit** (`tests/ceiling_cover_probe.gd`, not in -TestAll): whole stacks of section seeds 1, 7, 22, 72245 (3 decks), the
drawn triangles in the band from 4 m under each deck's ceiling to the deck above's floor as a trimesh on a layer of its
own; from a 1 m grid 3.5 m under the ceiling a ray up (first down-facing drawn face against the first collider hit), and
from inside each through-hole horizontal rays outward every metre through the slab. Before the fix (seed 1, 2 m grid):

| what | where | worst gap |
| --- | --- | --- |
| (b) ceiling parts hanging under the 1 m ceiling slab with no solid: girders, service ducts, light strips with their ribs, ribs, hatches | everywhere: ~45 % of all up rays | duct 1.94 m, girder 1.84, strip 1.40, rib 0.80, hatch 0.07 |
| (b) an opening's rim beam and rim light | round every ceiling opening | 2.43 m |
| (b) capitals: a pillar's / downtown tower's flare and drop panel, a park column's branches and head | round every pillar, tower, column | 3.5 m |
| (a) the soffit between the deck above's floor cut and the ceiling opening (cut back to whole panels), and bridges over ramp cuts | every opening, up to 7 m (x) / 12 m (s) wide | 6.95 m (the deck above's floor collider was 1 m thick, the slab drawn 8 m) |
| (a) the sides of every through-hole between 1 m over the ceiling and 1 m under the floor above | every ramp cut and shaft | open: no collider within 16 m |
| (c) slab thickness | the ceiling slab 1 m, the deck above's floor 1 m | (rays never slipped through; a 7.5 m deep slab opened 1.5 cm slivers at facet breaks, fixed below) |
| (d) layers | every district solid is on layer 1 (StaticBody3D default), the camera's rays use every layer | no mismatch |

**Fix** (collision only; meshes, plans, checksums and geometry digests unchanged):
- `CityDistrict._col_floor`: the deck's floor slab is `CitySite.slab` (8 m) thick, as drawn: its underside is the deck
  below's ceiling plane where that deck's own ceiling is cut back round an opening (the soffit, 5 cm above it), and the
  sides of every floor cut are solid all the way down. Facet boxes are lengthened by the splay at the slab's bottom
  (thick x facet angle) where they meet the next facet.
- `CityStreets.ceiling_range(..., cols)` hands every hanging part to `CityDistrict._col_ceiling` (new chunks "shapes
  ceiling 1-4/4") as the box it is drawn as: girders and ducts per drawn piece, hatches, ribs as one box per run along
  x, each strip with its rib in pieces of at most 12.2 m (level at the middle: at most ~5 cm below the faceted strip at
  the ends, never above), the rim beam (with its light) in facet pieces; each reaches 0.3 m up into the slab. The ~2500
  boxes a deck go into closed-box trimeshes (`ConcavePolygonShape3D`, both faces solid, meta `col_kind`
  "ceiling_parts"), one per 48 m of arc (~12 a deck): as ~2500 box shapes they made every physics query in the space
  ~60 % dearer (a ray + a sphere query at street level 11.8 -> 18.7 us); as trimeshes no measurable change at street
  level (queries within 10 m of the ceiling ~7 us dearer: they now meet geometry).
- `CityBuildings.capital_solids` / `column_solids` (from capital() / column()'s numbers): drop panel box and flare hull
  per pillar core and downtown tower shaft, branches and head hulls per park column (`_col_buildings`).
- **Left out of the drawing over low ramps** (follow-on, 2026-11-29): a light strip or a rib drawn where a mech walking a
  ramp would pass through it (less than `CityPlan.BRIDGE_CLEAR`, 9.5 m, between the ramp and the part's underside, over
  the ramp's width + `CityStreets.LOW_RAMP_PAD` 0.5 m a side; `CityStreets.ramp_low`, `_low_over_ramp`, `_low_ramp_x`) is
  not drawn and not collided: the strip lines that run along an opening's +x edge (strip lines and opening edges both
  sit on the 7 m panel grid, so the strip hangs half over the hole and over the ramp's parapet) and the rib on an
  opening's +s edge, half over the hole where the ramp is still high. Section seeds 1-40 x 2 / 3 / 5 decks
  (`tests/rim_cut_probe.gd`): 457 strip facet pieces and 298 rib pieces over 118 ramp parts; a cut rib ends in a capped
  box end, a strip piece is a whole box. Rim beams, girders and ducts always leave a ramp 9.5 m (0 of 431 openings):
  the rim-beam case reported first (seed 4, ramp 0) was a misreading, the parts that stopped the walking mechs there
  were these ribs and strips. `CityDistrict.over_ramp` stays as a guard (`ceil_open_over_ramps`, 0).
- **Park columns** (follow-on): the trunk collides as its drawn octagon tapering to the split (was a box `half` x 2 wide
  to the ceiling whose corners stood 0.8 m clear of the drawn trunk: a dropship's hull held on one, test_enemy_dropship
  seed 7, deck 0), then the branches and head; `CityBuildings.column_solids`.- **Left as wall relief**: a farm wall's top band (1.4 m deep, 0.5 m proud) and fin haunches (to 0.75 m proud) stand in
  front of the wall's flat collision slab, as every wall kind's relief does (CityWalls); the audit's only remaining up
  hits (within 0.3 m of the wall). The deck lettering's hanger rods (CitySigns, cosmetic, no collision).
- The pillar's collar (7.5 m under the ceiling, 0.8 m proud) is left to the core box: its underside edge would sit in the
  pin band over a roof beside the core.

After: the probe's only misses are the farm wall relief (within 0.3 m of the wall) and the sign rods.
`tests/test_ceiling_cover.gd` asserts it (seeds 1 x 3 decks, 72245 x 2 decks; up rays under every girder, duct and strip
line and on a grid, side rays through every through-hole; 1 m wall band left out).

For the camera side (Mech): every one of these solids is on layer 1 (the district's one StaticBody3D, default layer /
mask). The ceiling slab is 1 m (boxes) with the deck above's 8 m floor slab over it; the hanging parts are closed boxes
in trimeshes, the smallest a hatch (0.37 m deep, backed by the slab), so a ray or a 0.5 m sphere probe cannot slip
through anywhere over a reachable point except within ~0.75 m of a farm wall (its relief). Both faces of the
trimeshes are solid, so a ray that starts inside a hanging part reports its inside face.

## Overhead clearance (2026-11-29, Environment subagent)

User ruling: "We already decided that these should leave clearance. This was already a problem." Nothing overhead lower
than the **crew clearance**, 13.0 m, above any surface a mech walks or hovers on: the crew doors' clear height (road /
cargo doors, lift doorways, W1.6). The tallest visible chassis tops (`tests/test_mech_envelope.gd`): Strider 11.81 m
walking, Bulwark 10.29, Wasp about 12.0 at a 3.5 m hover; the full-body colliders (Mech, in flight 2026-11-29: capsule +
body_shapes; the Wasp + a 3.5 m hold) reach 11.85 / 10.28 / 11.57 m: 1.15 m to spare at worst (the Strider's comb).
One constant: `SectionPlan.BRIDGE_CLEARANCE` (Missions), aliased on the city side as `CityPlan.CREW_CLEAR`;
`CityPlan.BRIDGE_CLEAR` reads it.

**Audit** (`tests/overhead_probe.gd`, not in -TestAll; OH_SEEDS / OH_DECKS / OH_STEP / OH_CLEAR, OH_DETAIL to list
points): whole stacks, every drawn triangle of a deck and of the deck above as a trimesh on its own layer; on a 2 m grid,
rays down through the collision find every walkable surface in the column, and from each, 0.3 m over it, a ray up to
13 m against the collision and one against the drawn trimesh (front faces only: a ray starting inside something standing
on the floor does not count its own top). Points are classed by what they stand on: the floor where SiteFit's reach
flood (Strider capsule, from the deck's arrival) puts a mech's body over it, a ramp's surface, the floor under a ramp's
raised stretch (open between the piers; the reach mask leaves ramps out), roofs. Sections 1-12 x 3 decks, 1/4/9/13/17/21
x 2, 2/5/11/19/27/33 x 5 (36 + 12 + 30 decks); before = against the build at 9.5 m.

| category | under 13 m before | worst | fix | after |
| --- | --- | --- | --- | --- |
| bridges over ramps (cross roads over a ramp's cut) | 0 | lowest kept bridge 23.3 m; the removed first line 5.7-6.0 m | rule at 13 m (Missions' section side + `CityPlan.BRIDGE_CLEAR`): no bridge changes, no line between 9.5 and 13 | 0 |
| a ramp under the deck above's / its own deck's slab | 0 | every sample over the ribbon has the slab 13.6 m or more over it, or the cut open | none needed | 0 (asserted) |
| ceiling ribs / light strips over a ramp's high end | 2 points, 1 deck (10/3 deck 2, x -27.8 s -71.5) | rib 12.64 m | `CityStreets.ramp_low` reads the constant: 597 strip facet pieces + 416 rib pieces left out over 118 ramp parts (were 457 + 298); girders, ducts, hatches, rim beams never low (`tests/rim_cut_probe.gd`) | 0 |
| hung deck signs over a ramp's cut / past its foot (no collision) | 25 points, 5 decks | 10.00 m (3/3 deck 2, x 56.2 s 110.5) | `CitySigns.HANG_BOTTOM` = CREW_CLEAR + 0.5 (13.5 m) | 0 |
| string lights over pedestrian streets | 70 points, ~20 decks | bulbs 4.80 m (8/3 deck 2) | posts `CityStreets.STRING_H` = CREW_CLEAR + 0.7 + sag and bulb (15.1 m, were 6.2): lowest bulb 13.7 m | 0 |
| door / gate headers (13 m road doors) | 1352 points at 12.93-13.00 | 12.93 m (the flat lintel over the ring's curved floor) | confirmed 13 m (W1.6); the 7 cm is the floor's facet rise | unchanged |
| tram door (3.8 x 4.6 m, no mech fits) / closed baked blast-door leaf (stack without a mission; MissionWorld replaces it) | 72 / 42 points | 4.60 / 6.65 m | not a mech route | unchanged |
| on a ramp, inside its parapets (dense pass `OH_RAMPS=1`: every 0.5 m across, 1 m along every part's whole run) | the rib above | - | - | 0 over 157233 samples; the built ribbon sits where the plan puts it (collided +0.01 m, drawn +0.05: the decals) |
| **beside a ramp's bottom part**: 0-1.5 m past the parapets' outer faces, above the 1 m parapet, as the ramp rises into the ceiling opening (the deck above's floor hole is exactly the ribbon's width, x0..x1) | ~10700 points (the collided slab edge alone); every deck with a bottom part (30 of 30) | 1.32-1.45 m over the ribbon: the deck above's slab edge (`Collision:deck`, its soffit), the opening's rim beam and rim light, ribs, the ceiling panels; e.g. 1/3 deck 1 x -66.5 s 133.4 (0.5 m past x0 -66, ribbon 38.6 m), 10/3 deck 2 x -36.5 s -133.3, 2/5 deck 4 x -36.5 s -179.9, 4/2 deck 1 x 35.5 s 119.4 | **held back** (plan: Missions) | unchanged |
| beside a ramp's top part (past the parapets) | - | the cut's face: a wall at x0 / x1 from the floor down, not an overhead (a body wider than the ribbon's 11 m between parapets meets it side-on) | - | - |
| downtown arcade galleries | 8940 points (collided `tier_upper`), 24 decks | 9.39 m (10/3 deck 0) | **held back** | unchanged |
| floor under a ramp's raised stretch (soffit, edge beams, pier heads) | ~2100 points, 13 of 36 decks (3/12, 14/30) | 1.59 m (1/3 deck 1, x -55.8 s -67.1) | **held back** | unchanged |
| wall-mounted facade relief (awnings, canopies, balconies, cornices, lane wall lamps and hanging signs, alley hoods and pipe runs, shop blade signs) | ~25000 points, every deck | 2.3-3.0 m (awnings, canopies, first balconies); 9.4-12.9 m (upper balconies, cornices) | **held back** | unchanged |
| knockable street furniture (CityProps: lamp arms, tree canopies; not in the probe) | every street: 2768 lamps and 5208 street trees over the test's 5 sections (16 decks) | lamp arm 1.02 m over the carriageway at 6.4 m; street-tree canopy 0.47-0.78 m over it at 1.8-5.5 m | **held back** | unchanged |
| standing objects (fountain bowl, station platform lip and name board, planters) | - | - | obstacles on the floor, not overheads | - |
| roofs under the ceiling (a mech can thrust onto a roof) | report only | 11 m to the ceiling over 29 m roofs; girders 7.95 m and ducts 9.1 m over the highest roofs; an upper tier 3.25 m over a terrace | report only, not changed | - |

**What a mech on a ramp passes under** (the playtest report): nothing over the ribbon itself (bridges 23.3 m and more,
the slabs, the ceiling parts all clear 13 m since the strip / rib cut reads 13 m; at 9.5 m one rib, 12.64 m). What does
reach a body is **beside** the ribbon on a bottom part: the deck above's floor hole is cut exactly to the ramp's outer
faces, so its slab edge (from the lower deck's ceiling plane up), the opening's rim beam (2.4 m deep) and rim light, and
the ribs ending at the edge stand right over the parapet line while the ribbon rises the last ~13-15 m into the opening
(the slab edge under 13 m over the ribbon from 27 m up, the rim beam from 24.6 m: about 70-80 m of run per ramp). The
ribbon is 12 m wide, 11 m between its parapets; bodies wider than their capsule lean past the parapet over the 1 m
guard: the full-body colliders (Mech, in flight) reach 0.9 m (Strider box 3.6 m half width, capsule 2.2), 0.7 m (Bulwark
4.82 / 3.6) and 2.1 m (Wasp fans 4.84 / 2.2) past the parapet's outer face for a mech against the parapet, at 2-10 m
over the ribbon. So a mech hugging a side as it climbs into the opening meets the slab edge and rim beam overhead (and,
with the new colliders, snags on them). Options: (a) cut the deck above's floor hole (connector rect / `floor_cuts`) and
the lower deck's ceiling opening 2.5 m wider each side than the ribbon along a ramp's bottom part (the upper deck's
spine lanes lose that floor; Missions' plan, every reader of the cut moves with it); (b) a guard rail line inside the
ribbon (2.5 m in from each parapet, 1 m high + collider) on that stretch, narrowing the walkable ribbon to 6 m there
(too narrow for a Bulwark's 9.6 m collider: not viable); (c) raise the parapets to 13 m along that stretch (a walled
trench into the opening). (a) is the clean one.

**Held back** (each a large visual or cross-owner change; options for the user):
- **Arcades.** Every downtown deck's arcade gallery is 9.75 m clear (band 1 at 13 m less a storey); at 13 m `arcade_ok`
  fails on 296 of 296 downtown decks of sections 1-40 x 2/3/5 (`tests/arcade_probe.gd`): every arcade would turn into
  another base. `CityPlan.ARCADE_CLEAR` keeps the old 9.5 m until the user decides. Options: (a) accept losing arcades;
  (b) a two-storey arcade (gallery roof at the 16.25 m storey line, 13 m clear: a giant-order colonnade; plan + mesh);
  (c) keep them and close the gallery to mechs (planters between the columns + a collider), so it is not a route.
- **Under a ramp's raised stretch.** The bottom part stands on piers from `CityStreets.PIER_MIN` (ribbon 3 m up) and the
  space under it is open; the soffit and edge beams are 2-2.3 m under the ribbon, so a mech walking under is clipped until
  the ribbon is about 15.3 m up (about 63 m of run per ramp at the default grade). The section lets vehicles (and the
  walk / road graphs) under a ramp once it is `SectionPlan.VEHICLE_CLEARANCE` 6 m high. Options: (a) embankment (solid
  sides to the floor) until the soffit clears 13 m (`PIER_MIN` from CREW_CLEAR + RAMP_THICK + CROSS_D), with
  `VEHICLE_CLEARANCE` raised to match (Missions: cross segments under it become cuts); (b) a barrier (railing + collider)
  along both sides of that stretch, the roads under it cut the same way. Shot: `city-spine/ramp_under_low.png`.
- **Facade relief.** Wall-mounted pieces stand up to 2.2 m proud of a facade from 2.5 m up; a mech hugging a wall has its
  body under them. Options: (a) collide the relief's footprint up to 13 m (sidewalks and alleys narrower for mechs; alleys
  would fall under their 7 m spec); (b) cap relief depth under 13 m (a look change across every style); (c) accept.
- **Street furniture.** Lamps stand 0.95 m in from the curb with a 1.9 m arm toward the road; street trees 0.95 m in;
  both topple when a mech walks into them. Options: (a) lamps set back to 2.1 m (arm over the sidewalk; clashes with
  office door canopies, 2.2 m deep at 3.0-3.35 m); (b) 13.5 m mech-scale lamps; (c) trees inset to 1.75 m (canopies meet
  shop awnings); (d) accept: knockable furniture is in the way by design.

**Test**: `tests/test_overhead_clearance.gd` (plan data, sections 1/3, 3/3, 7/2, 10/3, 2/5): every ramp part sampled every
metre along its whole run and across its width (+ `LOW_RAMP_PAD`) against its own deck's slab (bridges), the deck above's
slab, every hanging ceiling part and the hung signs; kept / removed bridges against the rule; hung signs; string lights;
the constant is the section's and the crew doors'; every chassis' collider top 1 m under it. Arcades only against
`ARCADE_CLEAR` (held back); the held-back furniture counts are printed. Shots: `city-spine/ramp_foot_before.png` /
`_after.png` (hung sign), `string_lights_before.png` / `_after.png`, `bridge_before.png` / `_after.png`.

## Jolt + tight collider (2026-11-30, Environment subagent)

With Jolt and the tight collider (walking capsule + shell boxes, `MechCatalog.body_box`: Strider top 12.33, Bulwark 10.27)
the survey pinned solid_column 54, tier_ground 9, pier 6, tier_upper_top 6, relay_top 4, air_door 3, flag_mast 2,
tier_upper 2, tier_ground_top 1 (regression sample). **No world collision was at fault**: the deck slab (8 m), its facet
boxes and the column / capital solids are where they are drawn (columns stand on the floor, bottom 0.0-0.15 m; facet
tops on the drawn floor).

- **solid_column (and tier_ground, pier, tier_upper_top, air_door): the harness.** `StuckProbe.stand` checked only the
  capsule, so starts landed where the shell does not fit: under a downtown arcade's gallery (seed 9 deck 2, column at
  (-86.0, -318.2): the upper floor's underside at 9.95 m, the Strider's shell 2.4 m into it), under a ramp's raised stretch
  (pier: the ramp deck 7.7 m up), on a roof under the ceiling parts, beside an air door. Jolt resolves the shell out of
  the overhead by pushing the whole body down, the capsule into the floor slab (h -1.56), where it stays. Minimal repro,
  flat world (8 m floor box, a slab overhead from y = L, mech placed standing, 60 steps still): Strider feet -0.19 / -0.66
  / -0.92 m at L = 11.5 / 10.5 / 9.95, Bulwark -0.9 m at L = 8; a mech walking at an overhang edge is stopped by the
  edge face and backs out (Strider 3.7 m, Bulwark 1.8 m at L 9.75). So walking never gets a mech under; the sink is the
  controller's answer to an impossible placement (Mech's floor guard, tests/test_mech_floor_guard.gd). Fix:
  `StuckProbe.whole_body` (fits() tests every shape of the collider), set by the survey; a start that does not fit backs
  off up to `BACK_OFF` 4 m away from its target (the starts are spaced for the capsule).
- **The pinned rule.** Cornered spots where one way takes the mech 1.5 m or more (`StuckProbe.ESCAPE`) are nooks, not
  pins: turning round on the spot to walk back snaps the wide, asymmetric shell into what it rests against (a capsule
  never noticed), and a mech that never left its start is judged by its ways alone. Printed as "nooks".
- **After** (regression sample): 0 pinned in every checked kind; tier_ground_top 1 (Bulwark dropping off a 6.55 m
  podium, seed 22 deck 0 (84.6, 144.2): known, off the top).
- **Left as nooks, body width against the layout** (one way out, for the layout / plan owners): a Strider between two
  building corners 5.6 m apart diagonally by the flag mast (seed 22 deck 2, (-94.3, -261.6)); a Bulwark at an arcade
  column with its top under the gallery edge (seed 4 deck 1 (120.0, -31.1), deck 2 (22.0, -98.7)); a Bulwark at the
  mouth of a 6.8 m gap (seed 4 deck 0 (90.4, 46.4)). The gap rule (no gap in [3, 5) m, R2.30c) was sized for the 4.4 m
  capsule; the shells are 6.4 - 7.7 m (Strider) and 9.5 - 10 m (Bulwark) wide.
- **Roofs under the ceiling parts.** `CityPlan.stand_limit()` is ceiling - `clearance` (12 m): a 26.19 m roof under a
  40 m ceiling has the ceiling parts' underside 11.9 m over it, under the Strider's 12.33 top (seed 9 deck 0, (30.67,
  -197.78): the body grazes a girder and stops; one way out). Fix for the plan owner: `clearance` >= the deepest hanging
  part (rim beam 2.4 m) + the crew clearance 13 m (about 15.4), which lowers every standable roof cap (a layout change).
- **Arcades** (held back above) are now lower than every walking chassis: no mech fits under a 9.75 m gallery.
