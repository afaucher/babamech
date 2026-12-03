class_name PlayerTarget
extends CombatTarget
## The player mech as a CombatTarget (docs/design/weapons.md §2, vertical-slice.md S5 bridge):
##   - Component HP: torso 400, leg_l 200, leg_r 200, head 100, each mounted weapon hardpoint 80 (the Strider; another
##     chassis: CHASSIS_COMPONENT_HP, its hit spheres CHASSIS_BODY_SPHERES / CHASSIS_HARDPOINT_SPHERES, its wall probe
##     the catalog capsule; all by the bound model's chassis_id, the same on every machine). The Wasp (hover) has its two
##     lift FANS in the leg slots (leg_l / leg_r: the codec's ids, labels "Left fan" / "Right fan" in the HUD), so a dead
##     fan downs it like a leg; sync_fans() hands the fan / downed state to its controller (can_fly), and its hard
##     landings hit the torso (fall_damage).
##   - Owner-authoritative (owner_peer = local_peer()): the victim's machine decides hits on its own mech.
##   - Bridges knockback impulse onto MechController.velocity, target heat onto MechController.add_heat(),
##     and exposes `component_fractions()` for MechHud + `is_slot_destroyed(hp)` for WeaponRack.
##   - A DESTROYED hardpoint keeps its hit sphere (its wrecked weapon stays on the model, the hit spheres never change in
##     play, so every machine agrees on what a shot struck); damage to it goes to the torso it is mounted on. `damaged`
##     reports the HP removed (no event when nothing was dealt; overkill does not spill).
##   - DOWNED / REVIVE / RESPAWN (docs/design/pacing-director.md "Downed, revive, respawn", numbers in DownedRules; user
##     decision 2026-11-24): torso / head / leg_l / leg_r at 0 HP downs the mech (`disabled`, `player_disabled(cause)`).
##     It stays where it fell, takes no damage and is not hittable (enemies drop it); the owner's input layer stops its
##     movement and weapons (MissionScene / MissionCombat / CrewBot). NO automatic respawn. Then, on the OWNER's machine:
##       revive    a repair drone beaming it: a crewmate's, or its OWN self-revive drone (WeaponRack launches one when
##                 the mech goes down with a charged drone slot; RepairDrone "SELF-REVIVE"). RepairDrone calls revive_tick
##                 on the machine that owns this target, so nobody writes another pilot's mech; a self-revive's beam is
##                 scaled to the catalog self_revive_time. REVIVE_TIME s of beam -> revive(from): stands up in
##                 place, destroyed components at REVIVE_STRUCTURE, every other at least that, heat 0, shutdown cleared,
##                 REVIVE_INVULN s of no damage, `player_revived(by, time_down)`. Beam gone: the bar drains over
##                 REVIVE_DECAY s.
##       respawn   `respawn_held` (the owner's key, set every step by its input layer; bots: `auto_redeploy` after
##                 `revive_wait` s while no revive is in progress) for RESPAWN_HOLD s -> `redeploying` for
##                 RESPAWN_PENALTY s (still disabled: out of the fight) -> every component at RESPAWN_STRUCTURE, heat 0,
##                 `on_respawn` places the mech (DownedCrew: the lead pilot's deck arrival point), `player_respawned`.
##     `disabled`, `redeploying`, `revive_progress` and `aid_charges` (the owner's repair-drone charges, for the crew's
##     "can revive" HUD) ride in the mech snapshot (NetMechCodec); a puppet's target mirrors them.
##     TEST / LAB HOOK: `auto_respawn_delay` >= 0 brings back the old instant respawn (full HP, cold, on_respawn) that
##     many s after going down; default -1 (off).
##   - Fall damage (docs/design/weapons.md "Fall damage"): the bound mech's `hard_landing` above FALL_DAMAGE_SPEED
##     damages both legs (and the torso above FALL_TORSO_SPEED) through apply_damage, src "fall", on the owner's machine
##     only (a puppet's controller never steps, and its landings are ignored here). Landing thrusters avoid it by keeping
##     the impact low; a shut down mech has none. Component HP reaches the crew in the mech snapshots as usual.
##   - REPAIR (heal: the repair drone, 2026-11-26 R2.1): like CombatTarget.heal (most damaged first), but a DESTROYED
##     WEAPON HARDPOINT (never a core component: that is downed, the revive's job) is rebuilt too: it counts as the most
##     damaged (its fraction is the HP banked toward it so far) and the heal it gets is banked (`_rebuild`, owner-only)
##     while its hp stays 0, so it stays destroyed (hits on it still go to the torso) until REBUILD_AT of its max is banked;
##     then hp jumps to that and it is an ordinary damaged component: is_slot_destroyed false, the rack slot usable again
##     (deselected, WeaponRack UNUSABLE SLOTS), the crew sees it through the snapshot's component byte. The threshold keeps
##     a fraction-of-an-HP hardpoint from soaking a whole hit (damage does not spill) and the destroyed / alive state from
##     flickering under a beam.

signal player_component_destroyed(component: String)
signal player_disabled(cause: String)
signal player_revived(by: String, time_down: float)
signal player_respawned(time_down: float, held: bool)

const CORE_COMPONENTS := ["torso", "head", "leg_l", "leg_r"]
const COMPONENT_HP := {"torso": 400.0, "leg_l": 200.0, "leg_r": 200.0, "head": 100.0}
const WEAPON_HP := 80.0
const REBUILD_AT := 0.25          ## share of max HP a destroyed weapon hardpoint must bank from heal before it works again
const FALL_DAMAGE_SPEED := 20.0   ## m/s down at touchdown: below this no damage (a 9 m drop uncushioned is ~19.9)
const FALL_LEG_PER_MS := 3.0      ## HP to EACH leg per m/s above FALL_DAMAGE_SPEED
const FALL_LEG_MAX := 0.9         ## one fall takes at most this share of a leg's max HP (a healthy mech survives it)
const FALL_TORSO_SPEED := 40.0    ## m/s: extreme falls also hit the torso above this
const FALL_TORSO_PER_MS := 1.5    ## torso HP per m/s above FALL_TORSO_SPEED
## Local-space hit spheres of the Strider (origin at its feet, -z forward; the 11.7 m model at game scale). Refitted
## 2026-11-24 (Strider hit volumes) like the Bulwark's: a greedy cover of its visible meshes in the standing rest pose,
## symmetric, the pilot heads' samples of every catalog head overlaid (one head set fits all five; only the dog's ears
## are CHASSIS_HEAD_EXTRA), numbers in tests/test_chassis_body.gd. The FIRST sphere is the aim centre
## (enemies aim at it), inside the egg hull. Then the hull, back plate, shoulder pods, nose and pelvis (torso, one hull: no
## new component id), the pilot (head), and each reverse-knee leg's thigh / knee, shin, tarsus, heel and toes. The old
## four spheres (torso 4.4 m up r 2.05, head 7.1 m, legs 2.0 m) were sized for an ~8 m model: the upper hull, back plate
## and pilot sat above them (72 % of shots at the visible body passed through).
const BODY_SPHERES := [
	{"component": "torso", "center": Vector3(0.0, 6.94, -0.29), "radius": 1.0},     # the aim centre (inside the hull)
	{"component": "torso", "center": Vector3(0.47, 10.6, 0.4), "radius": 0.5},      # back plate
	{"component": "torso", "center": Vector3(-0.47, 10.6, 0.4), "radius": 0.5},
	{"component": "torso", "center": Vector3(0.52, 9.76, 0.2), "radius": 0.5},
	{"component": "torso", "center": Vector3(-0.52, 9.76, 0.2), "radius": 0.5},
	{"component": "torso", "center": Vector3(0.42, 8.18, 0.2), "radius": 1.25},     # egg hull
	{"component": "torso", "center": Vector3(-0.42, 8.18, 0.2), "radius": 1.25},
	{"component": "torso", "center": Vector3(0.52, 7.17, -0.89), "radius": 1.85},
	{"component": "torso", "center": Vector3(-0.52, 7.17, -0.89), "radius": 1.85},
	{"component": "torso", "center": Vector3(0.41, 7.14, 0.89), "radius": 1.7},
	{"component": "torso", "center": Vector3(-0.41, 7.14, 0.89), "radius": 1.7},
	{"component": "torso", "center": Vector3(2.1, 7.2, 0.36), "radius": 0.9},       # shoulder pods
	{"component": "torso", "center": Vector3(-2.1, 7.2, 0.36), "radius": 0.9},
	{"component": "torso", "center": Vector3(0.0, 6.27, -2.38), "radius": 1.1},     # nose
	{"component": "torso", "center": Vector3(1.58, 5.9, -0.37), "radius": 0.6},     # under the pods
	{"component": "torso", "center": Vector3(-1.58, 5.9, -0.37), "radius": 0.6},
	{"component": "torso", "center": Vector3(1.9, 5.86, -1.3), "radius": 0.4},
	{"component": "torso", "center": Vector3(-1.9, 5.86, -1.3), "radius": 0.4},
	{"component": "torso", "center": Vector3(0.0, 4.93, -0.47), "radius": 0.9},     # pelvis
	{"component": "torso", "center": Vector3(0.0, 4.93, 0.58), "radius": 0.9},
	{"component": "torso", "center": Vector3(0.42, 4.73, 0.11), "radius": 1.0},
	{"component": "torso", "center": Vector3(-0.42, 4.73, 0.11), "radius": 1.0},
	{"component": "torso", "center": Vector3(1.39, 4.64, -0.23), "radius": 0.7},    # hip sockets
	{"component": "torso", "center": Vector3(-1.39, 4.64, -0.23), "radius": 0.7},
	{"component": "head", "center": Vector3(0.0, 10.1, -1.2), "radius": 1.25},      # the pilot on the nose
	{"component": "head", "center": Vector3(0.0, 9.18, -1.18), "radius": 1.0},
	{"component": "head", "center": Vector3(0.0, 9.87, -2.75), "radius": 0.5},      # beak / bill / snout
	{"component": "leg_l", "center": Vector3(-1.51, 3.52, 0.67), "radius": 1.25},   # thigh / knee
	{"component": "leg_l", "center": Vector3(-1.25, 2.34, 1.09), "radius": 0.7},
	{"component": "leg_l", "center": Vector3(-1.31, 1.33, 0.1), "radius": 0.6},     # shin
	{"component": "leg_l", "center": Vector3(-0.66, 1.24, -2.13), "radius": 1.4},   # tarsus / foot
	{"component": "leg_l", "center": Vector3(-1.38, 0.29, -0.46), "radius": 0.7},
	{"component": "leg_l", "center": Vector3(-1.33, -0.03, 0.73), "radius": 0.7},   # heel / spur
	{"component": "leg_l", "center": Vector3(-2.36, 0.47, -1.34), "radius": 0.5},   # outer toe
	{"component": "leg_l", "center": Vector3(-2.42, 0.11, -1.99), "radius": 0.3},
	{"component": "leg_r", "center": Vector3(1.51, 3.52, 0.67), "radius": 1.25},
	{"component": "leg_r", "center": Vector3(1.25, 2.34, 1.09), "radius": 0.7},
	{"component": "leg_r", "center": Vector3(1.31, 1.33, 0.1), "radius": 0.6},
	{"component": "leg_r", "center": Vector3(0.66, 1.24, -2.13), "radius": 1.4},
	{"component": "leg_r", "center": Vector3(1.38, 0.29, -0.46), "radius": 0.7},
	{"component": "leg_r", "center": Vector3(1.33, -0.03, 0.73), "radius": 0.7},
	{"component": "leg_r", "center": Vector3(2.36, 0.47, -1.34), "radius": 0.5},
	{"component": "leg_r", "center": Vector3(2.42, 0.11, -1.99), "radius": 0.3},
]
## The Strider's weapon hardpoint spheres (2026-11-24 refit, one per hardpoint, symmetric; fitted to the default loadout's
## weapons on their mounts: the side guns hang 2.8 m out, 5.9 m up beside the hips, the shoulder pylons carry their
## weapon 9.8 m up, the back mount's equipment rises from 8.2 m behind the back plate).
const HARDPOINT_SPHERES := {
	"side_l": {"center": Vector3(-2.79, 5.94, -0.64), "radius": 1.0},
	"side_r": {"center": Vector3(2.79, 5.94, -0.64), "radius": 1.0},
	"shoulder_l": {"center": Vector3(-2.15, 9.8, 0.62), "radius": 1.2},
	"shoulder_r": {"center": Vector3(2.15, 9.8, 0.62), "radius": 1.2},
	"back": {"center": Vector3(0.0, 10.39, 1.38), "radius": 1.0},
}
## Other chassis' weapon hardpoint spheres (same frame; a chassis not listed uses HARDPOINT_SPHERES). The Bulwark
## (2026-11-24, Bulwark weapons): its side guns pivot 3.57 m out, 6.4 m up, 2.9 m ahead of the origin and reach ~1.5 m
## further forward; its back saddles sit 2.16 m out, 6.8 m up, 2.2 m behind, the mortar rising ~3 m over them.
const CHASSIS_HARDPOINT_SPHERES := {
	"bulwark": {
		"side_l": {"center": Vector3(-3.57, 6.3, -3.7), "radius": 0.9},
		"side_r": {"center": Vector3(3.57, 6.3, -3.7), "radius": 0.9},
		"back_l": {"center": Vector3(-2.16, 7.6, 2.0), "radius": 0.95},
		"back_r": {"center": Vector3(2.16, 7.6, 2.0), "radius": 0.95},
		# PROTOTYPE belly turret (2026-11-25, docs/design/bulwark-effectiveness.md): its gun pivots 2.6 m up, 1.26 m ahead
		# under the keel and reaches ~3 m further forward; the sphere sits on the gun's front half.
		"belly": {"center": Vector3(0.0, 2.6, -2.2), "radius": 0.9},
	},
	# The Wasp (2026-11-28, build step 2; ids are the wire's: side_l / side_r the stub guns, belly the chin turret): the stub
	# guns hang 2.6-3.4 m out, 3 m up, reaching ~3.5 m forward of the mount; the chin gun hangs 0.2-2 m up under the nose.
	"wasp": {
		"side_l": {"center": Vector3(-2.75, 3.0, -1.6), "radius": 1.0},
		"side_r": {"center": Vector3(2.75, 3.0, -1.6), "radius": 1.0},
		"belly": {"center": Vector3(0.0, 1.2, -2.9), "radius": 1.0},
	},
}
## Other chassis' body spheres (same frame; a chassis not listed uses BODY_SPHERES). The FIRST sphere of a list is the
## mech's aim centre (enemies aim at a target's first hit sphere: EnemyBase._target_aim_center), so it sits at the
## body's centre of mass. tests/test_chassis_body.gd measures every list against the real meshes (ray coverage).
## The Bulwark (2026-11-24, fitted by a greedy cover of its visible surface, standing rest pose, symmetric; numbers in
## test_chassis_body): the hull slab and hip pods as 24 overlapping spheres mid-slab (a flat 9 x 7.5 m hull needs a grid:
## a few big spheres stick out metres above and below it), the pilot in its well (4), each leg's hip cup / thigh, knee
## pad, shin, ankle and boot (6 a side). The pods are torso (one hull: no new component id for the codec / HUD).
const CHASSIS_BODY_SPHERES := {
	"bulwark": [
		{"component": "torso", "center": Vector3(0.0, 5.0, 0.2), "radius": 1.1},     # the aim centre (inside the hull)
		{"component": "torso", "center": Vector3(-3.3, 6.07, 0.22), "radius": 1.48},
		{"component": "torso", "center": Vector3(3.3, 6.07, 0.22), "radius": 1.48},
		{"component": "torso", "center": Vector3(-0.6, 5.17, -2.18), "radius": 1.5},
		{"component": "torso", "center": Vector3(0.6, 5.17, -2.18), "radius": 1.5},
		{"component": "torso", "center": Vector3(-0.9, 5.47, 1.72), "radius": 1.53},
		{"component": "torso", "center": Vector3(0.9, 5.47, 1.72), "radius": 1.53},
		{"component": "torso", "center": Vector3(-2.1, 6.07, 2.32), "radius": 1.28},
		{"component": "torso", "center": Vector3(2.1, 6.07, 2.32), "radius": 1.28},
		{"component": "torso", "center": Vector3(-0.9, 4.87, -0.08), "radius": 1.38},
		{"component": "torso", "center": Vector3(0.9, 4.87, -0.08), "radius": 1.38},
		{"component": "torso", "center": Vector3(-3.9, 6.37, -0.38), "radius": 1.22},
		{"component": "torso", "center": Vector3(3.9, 6.37, -0.38), "radius": 1.22},
		{"component": "torso", "center": Vector3(-0.6, 5.77, 2.92), "radius": 1.02},
		{"component": "torso", "center": Vector3(0.6, 5.77, 2.92), "radius": 1.02},
		{"component": "torso", "center": Vector3(-1.8, 6.07, -0.68), "radius": 1.09},
		{"component": "torso", "center": Vector3(1.8, 6.07, -0.68), "radius": 1.09},
		{"component": "torso", "center": Vector3(-3.3, 5.17, 0.22), "radius": 1.29},
		{"component": "torso", "center": Vector3(3.3, 5.17, 0.22), "radius": 1.29},
		{"component": "torso", "center": Vector3(-0.6, 5.47, -2.48), "radius": 1.4},
		{"component": "torso", "center": Vector3(0.6, 5.47, -2.48), "radius": 1.4},
		{"component": "torso", "center": Vector3(-0.6, 4.87, 1.12), "radius": 1.38},
		{"component": "torso", "center": Vector3(0.6, 4.87, 1.12), "radius": 1.38},
		{"component": "torso", "center": Vector3(-3.6, 6.07, 0.22), "radius": 1.42},
		{"component": "torso", "center": Vector3(3.6, 6.07, 0.22), "radius": 1.42},
		{"component": "head", "center": Vector3(0.0, 7.45, -0.85), "radius": 0.95},   # the pilot's head over the coaming
		{"component": "head", "center": Vector3(0.0, 7.45, 0.0), "radius": 0.95},
		{"component": "head", "center": Vector3(0.0, 8.25, -0.4), "radius": 0.75},    # crown / comb
		{"component": "head", "center": Vector3(0.0, 6.4, -0.4), "radius": 0.9},      # neck in the well
		{"component": "leg_l", "center": Vector3(-3.38, 4.2, -0.38), "radius": 1.27},
		{"component": "leg_r", "center": Vector3(3.38, 4.2, -0.38), "radius": 1.27},
		{"component": "leg_l", "center": Vector3(-3.38, 2.7, -1.58), "radius": 1.35},
		{"component": "leg_r", "center": Vector3(3.38, 2.7, -1.58), "radius": 1.35},
		{"component": "leg_l", "center": Vector3(-3.68, 2.7, -2.78), "radius": 0.87},
		{"component": "leg_r", "center": Vector3(3.68, 2.7, -2.78), "radius": 0.87},
		{"component": "leg_l", "center": Vector3(-3.38, 1.2, -0.68), "radius": 1.06},
		{"component": "leg_r", "center": Vector3(3.38, 1.2, -0.68), "radius": 1.06},
		{"component": "leg_l", "center": Vector3(-3.38, 0.6, -0.08), "radius": 1.01},
		{"component": "leg_r", "center": Vector3(3.38, 0.6, -0.08), "radius": 1.01},
		{"component": "leg_l", "center": Vector3(-3.38, 0.3, 0.22), "radius": 0.9},
		{"component": "leg_r", "center": Vector3(3.38, 0.3, 0.22), "radius": 0.9},
	],
	## The Wasp (2026-11-28, build step 2, docs/design/wasp-hover.md section 2; numbers in test_chassis_body): the egg hull
	## (torso; with the hatch rim, fin, fan struts and the mini legs, which are no component of their own: a hit on them is a
	## hit on the hull they hang from), the pilot (head), and the two duct rings with their rotors (the fans: leg_l / leg_r,
	## the leg slots on the wire, so losing a fan downs it like a walker losing a leg). Landed pose (legs standing); in
	## flight the legs tuck up under the hull and the body banks a few degrees, inside the same volumes.
	"wasp": [
		{"component": "torso", "center": Vector3(0.0, 3.0, -0.2), "radius": 1.4},                # the aim centre (inside the hull)
		{"component": "torso", "center": Vector3(-1.0, 2.4, -1.6), "radius": 1.0},               # egg hull: a grid of overlapping spheres
		{"component": "torso", "center": Vector3(1.0, 2.4, -1.6), "radius": 1.0},
		{"component": "torso", "center": Vector3(-1.0, 3.6, -1.6), "radius": 1.0},
		{"component": "torso", "center": Vector3(1.0, 3.6, -1.6), "radius": 1.0},
		{"component": "torso", "center": Vector3(-1.0, 2.4, -0.5), "radius": 1.0},
		{"component": "torso", "center": Vector3(1.0, 2.4, -0.5), "radius": 1.0},
		{"component": "torso", "center": Vector3(-1.0, 3.6, -0.5), "radius": 1.0},
		{"component": "torso", "center": Vector3(1.0, 3.6, -0.5), "radius": 1.0},
		{"component": "torso", "center": Vector3(-1.0, 2.4, 0.6), "radius": 1.0},
		{"component": "torso", "center": Vector3(1.0, 2.4, 0.6), "radius": 1.0},
		{"component": "torso", "center": Vector3(-1.0, 3.6, 0.6), "radius": 1.0},
		{"component": "torso", "center": Vector3(1.0, 3.6, 0.6), "radius": 1.0},
		{"component": "torso", "center": Vector3(-0.7, 2.4, 1.6), "radius": 0.95},               # tail
		{"component": "torso", "center": Vector3(0.7, 2.4, 1.6), "radius": 0.95},
		{"component": "torso", "center": Vector3(-0.7, 3.6, 1.6), "radius": 0.95},
		{"component": "torso", "center": Vector3(0.7, 3.6, 1.6), "radius": 0.95},
		{"component": "torso", "center": Vector3(0.0, 4.2, -1.85), "radius": 0.45},              # hatch front
		{"component": "torso", "center": Vector3(0.0, 3.0, -2.2), "radius": 0.7},                # nose
		{"component": "torso", "center": Vector3(0.0, 2.2, -2.1), "radius": 0.6},                # chin block
		{"component": "torso", "center": Vector3(1.0, 4.75, -0.42), "radius": 0.5},              # hatch rim
		{"component": "torso", "center": Vector3(0.5, 4.75, 0.45), "radius": 0.5},
		{"component": "torso", "center": Vector3(-0.5, 4.75, 0.45), "radius": 0.5},
		{"component": "torso", "center": Vector3(-1.0, 4.75, -0.42), "radius": 0.5},
		{"component": "torso", "center": Vector3(-0.5, 4.75, -1.29), "radius": 0.5},
		{"component": "torso", "center": Vector3(0.5, 4.75, -1.29), "radius": 0.5},
		{"component": "torso", "center": Vector3(0.0, 4.6, 1.3), "radius": 0.5},                 # fin
		{"component": "torso", "center": Vector3(0.0, 5.2, 1.75), "radius": 0.6},
		{"component": "torso", "center": Vector3(0.0, 5.75, 1.95), "radius": 0.4},
		{"component": "torso", "center": Vector3(-1.9, 4.32, 0.43), "radius": 0.4},              # fan struts
		{"component": "torso", "center": Vector3(1.9, 4.32, 0.43), "radius": 0.4},
		{"component": "torso", "center": Vector3(-2.6, 4.32, 0.43), "radius": 0.4},
		{"component": "torso", "center": Vector3(2.6, 4.32, 0.43), "radius": 0.4},
		{"component": "torso", "center": Vector3(-0.95, 1.15, 0.3), "radius": 0.5},              # mini legs: socket / hip / thigh
		{"component": "torso", "center": Vector3(0.95, 1.15, 0.3), "radius": 0.5},
		{"component": "torso", "center": Vector3(-0.97, 0.55, 0.4), "radius": 0.45},             # knee / shin
		{"component": "torso", "center": Vector3(0.97, 0.55, 0.4), "radius": 0.45},
		{"component": "torso", "center": Vector3(-0.95, 0.22, -0.25), "radius": 0.5},            # foot
		{"component": "torso", "center": Vector3(0.95, 0.22, -0.25), "radius": 0.5},
		{"component": "torso", "center": Vector3(-0.95, 0.2, -1.0), "radius": 0.55},             # toes
		{"component": "torso", "center": Vector3(0.95, 0.2, -1.0), "radius": 0.55},
		{"component": "torso", "center": Vector3(-0.35, 0.2, -0.95), "radius": 0.4},
		{"component": "torso", "center": Vector3(0.35, 0.2, -0.95), "radius": 0.4},
		{"component": "torso", "center": Vector3(-1.55, 0.2, -0.95), "radius": 0.4},
		{"component": "torso", "center": Vector3(1.55, 0.2, -0.95), "radius": 0.4},
		{"component": "torso", "center": Vector3(-0.97, 0.6, 0.85), "radius": 0.45},             # knee cap / spur
		{"component": "torso", "center": Vector3(0.97, 0.6, 0.85), "radius": 0.45},
		{"component": "head", "center": Vector3(0.0, 6.3, -0.5), "radius": 1.0},                 # the pilot over the hatch
		{"component": "head", "center": Vector3(0.0, 5.3, -0.3), "radius": 0.85},                # neck
		{"component": "head", "center": Vector3(0.0, 6.1, -1.6), "radius": 0.7},                 # face / beak / wattles
		{"component": "head", "center": Vector3(0.0, 7.3, -0.4), "radius": 0.55},                # crown / comb
		{"component": "leg_l", "center": Vector3(-2.86, 5.05, 0.42), "radius": 0.75},            # left fan: duct ring and rotor
		{"component": "leg_l", "center": Vector3(-3.91, 5.05, 0.42), "radius": 0.58},
		{"component": "leg_l", "center": Vector3(-3.6, 5.05, 1.16), "radius": 0.58},
		{"component": "leg_l", "center": Vector3(-2.86, 5.05, 1.47), "radius": 0.58},
		{"component": "leg_l", "center": Vector3(-2.12, 5.05, 1.16), "radius": 0.58},
		{"component": "leg_l", "center": Vector3(-1.81, 5.05, 0.42), "radius": 0.58},
		{"component": "leg_l", "center": Vector3(-2.12, 5.05, -0.32), "radius": 0.58},
		{"component": "leg_l", "center": Vector3(-2.86, 5.05, -0.63), "radius": 0.58},
		{"component": "leg_l", "center": Vector3(-3.6, 5.05, -0.32), "radius": 0.58},
		{"component": "leg_r", "center": Vector3(2.86, 5.05, 0.42), "radius": 0.75},             # right fan: duct ring and rotor
		{"component": "leg_r", "center": Vector3(3.91, 5.05, 0.42), "radius": 0.58},
		{"component": "leg_r", "center": Vector3(3.6, 5.05, 1.16), "radius": 0.58},
		{"component": "leg_r", "center": Vector3(2.86, 5.05, 1.47), "radius": 0.58},
		{"component": "leg_r", "center": Vector3(2.12, 5.05, 1.16), "radius": 0.58},
		{"component": "leg_r", "center": Vector3(1.81, 5.05, 0.42), "radius": 0.58},
		{"component": "leg_r", "center": Vector3(2.12, 5.05, -0.32), "radius": 0.58},
		{"component": "leg_r", "center": Vector3(2.86, 5.05, -0.63), "radius": 0.58},
		{"component": "leg_r", "center": Vector3(3.6, 5.05, -0.32), "radius": 0.58},
	],
}
## Extra head spheres for a pilot head that sticks out past a chassis' head spheres: chassis -> head id -> spheres (the
## head id is spawn data like the chassis). The Bulwark's head spheres fit the chicken / pickle / corn; the duck's bill
## and the dog's snout and ears reach further.
const CHASSIS_HEAD_EXTRA := {
	"strider": {   # the Strider's head spheres hold every pilot but the dog, whose ears stick out sideways
		"dog": [{"component": "head", "center": Vector3(-1.34, 10.25, -1.12), "radius": 0.5},
			{"component": "head", "center": Vector3(1.34, 10.25, -1.12), "radius": 0.5}],
	},
	"bulwark": {
		"duck": [{"component": "head", "center": Vector3(0.0, 7.35, -1.85), "radius": 0.6}],
		# the corn's leaves stand out sideways past the head spheres (2026-11-25: 6.8 % of head shots missed with the belly
		# gun mounted, which shadows the rays from below and leaves mostly the side shots in the sample)
		"corn": [{"component": "head", "center": Vector3(-1.1, 7.15, -0.25), "radius": 0.6},
			{"component": "head", "center": Vector3(1.1, 7.15, -0.25), "radius": 0.6}],
		"dog": [{"component": "head", "center": Vector3(0.0, 7.35, -1.85), "radius": 0.6},
			{"component": "head", "center": Vector3(-1.15, 7.75, -0.25), "radius": 0.6},
			{"component": "head", "center": Vector3(1.15, 7.75, -0.25), "radius": 0.6}],
	},
	"wasp": {   # the chicken / pickle / duck fit its head spheres; the corn's leaves and the dog's ears and snout stick out
		"corn": [{"component": "head", "center": Vector3(-1.0, 5.8, -0.3), "radius": 0.6},
			{"component": "head", "center": Vector3(1.0, 5.8, -0.3), "radius": 0.6},
			{"component": "head", "center": Vector3(0.0, 5.8, 0.9), "radius": 0.45}],
		"dog": [{"component": "head", "center": Vector3(-1.3, 6.25, -0.4), "radius": 0.55},
			{"component": "head", "center": Vector3(1.3, 6.25, -0.4), "radius": 0.55},
			{"component": "head", "center": Vector3(0.0, 5.8, -2.4), "radius": 0.45}],
	},
}
## Other chassis' component HP (a chassis not listed uses COMPONENT_HP). Same component ids on every chassis (the codec,
## the HUD, the revive / repair logic know them); hardpoints are WEAPON_HP on every chassis. The Bulwark (heavy, 55 t
## vs 38 t): armoured, 2.1x the Strider's core HP (1890 vs 900): the 1.4x it had (torso 600, legs 280, head 100) times
## the 1.5 armour the user picked on 2026-11-25 (docs/design/bulwark-effectiveness.md option C4, measured as every core
## component x1.5, the head included) for a hull and legs that present about twice the Strider's area and are hit 2.5-5x
## as often.
const CHASSIS_COMPONENT_HP := {
	"bulwark": {"torso": 900.0, "leg_l": 420.0, "leg_r": 420.0, "head": 150.0},
	# The Wasp (docs/design/wasp-hover.md section 2, (tune)): leg_l / leg_r are its two lift FANS (the leg slots: losing
	# one downs it, as a walker losing a leg). 580 core against the Strider's 900: it survives by not being hit.
	"wasp": {"torso": 260.0, "leg_l": 110.0, "leg_r": 110.0, "head": 100.0},
}
## Where an enemy looks when a low wall hides a mech's torso (EnemyBase._sight_offset): m from the aim centre (the first
## body sphere) up to the head and down to the legs along the mech's up, and `legs_side` m along its right (the
## Bulwark's legs hang 3.4 m out under its pods: straight down from the hull's centre is the gap between them).
const CHASSIS_SIGHT := {
	"strider": {"head_up": 3.1, "legs_down": 3.4, "legs_side": 1.5},   # head 10 m up; a thigh / knee 3.5 m up, 1.5 m out
	"bulwark": {"head_up": 2.4, "legs_down": 3.8, "legs_side": 3.4},   # head 7.4 m up; a shin 1.2 m up, 3.4 m out
	"wasp": {"head_up": 3.2, "legs_down": -1.95, "legs_side": 2.86},   # head 6.3 m up; its right FAN 5 m up, 2.9 m out
}

var mech: MechController
var model: MechModel
var world: CombatWorld
var disabled := false             ## downed (or redeploying): a core component destroyed, out of the fight
var disable_cause := ""
var redeploying := false          ## held to respawn: the penalty runs (still disabled; streamed)
var revive_progress := 0.0        ## s of drone beam toward DownedRules.REVIVE_TIME (streamed: the crew's revive bar)
var aid_charges := 0              ## repair-drone charges left on this mech (the owner's DownedCrew writes it; streamed)
var respawn_held := false         ## the owner's respawn key this step (MissionScene input; tests set it)
var respawn_hold := 0.0           ## s the key has been held while downed
var redeploy_left := 0.0          ## s of the penalty left while redeploying
var down_time := 0.0              ## s since going down (through the penalty)
var invuln_left := 0.0            ## s of no damage left after a revive
var auto_redeploy := false        ## bots (no key): take the respawn path after revive_wait s downed
var revive_wait: Callable         ## () -> float: s a bot waits for a revive (DownedCrew); invalid = DownedRules.BOT_ALONE_WAIT
var revived_by := ""              ## the shooter whose drone beam is reviving / revived it
var auto_respawn_delay := -1.0    ## TEST / LAB HOOK: >= 0 = the old instant respawn this many s after going down
var on_respawn: Callable
var chassis := "strider"          ## the bound mech's chassis (its hit spheres, component HP, sight offsets come from it)
var sight_head_up := 3.1          ## CHASSIS_SIGHT of the chassis (EnemyBase._sight_offset)
var sight_legs_down := 3.4
var sight_legs_side := 1.5
var _respawn_left := -1.0
var _beamed := false              ## a drone beam reached it since the last tick (one beam per step counts)
var _rebuild: Dictionary = {}     ## destroyed weapon hardpoint -> HP banked toward its rebuild (heal; owner only)
## TIGHT HITBOXES (MechFit.hit_parts; user 2026-11-29 "Lets do jolt+tight"): DIRECT hits (CombatWorld._target_hit hands them to
## fit_hit) test one tight shape per part of the bound model, posed from the model's own nodes, so they follow the walk
## cycle, the Wasp's legs / fans / bank, the head and the guns' aim. The hit spheres stay for everything else (the aim
## centre, splash, enemy sight, bots). Posed locally on every machine from what it shows; the victim's machine decides
## hits on its own mech (CombatWorld.decides), so the deciding pose is always the owner's own: nothing new is streamed.
var fit_on := false
var _fit_parts: Array = []        ## [{comp, frame: Node3D, group, key, shape (frame space)}]
var _fit_world: Array = []        ## the parts posed now: [{comp, group, key, shape (world)}]
var _fit_stamp := -1              ## the frame _fit_world was posed in
var _fit_bound_c := Vector3.ZERO  ## mech-local sphere holding every part in any pose (CombatWorld's broad phase)
var _fit_bound_r := -1.0
const FIT_STRIDE_PAD := 3.0       ## m added to the rest-pose bound: a foot's swing, a gun's turn, a fan's tilt


func _init() -> void:
	super._init()
	team = "player"
	mass_class = "mech"
	armored = true                # weapons.md §3.10: flak's armor_mult applies to mechs
	probe_height = 4.0
	body_radius = 2.2
	add_to_group("player_target")
	_setup_components({})


func net_fields() -> Dictionary:
	var f := super.net_fields()
	f.merge({"mech": Net.LOCAL, "model": Net.LOCAL, "world": Net.LOCAL, "disabled": Net.OWNER, "disable_cause": Net.OWNER,
		"redeploying": Net.OWNER, "revive_progress": Net.OWNER, "aid_charges": Net.OWNER, "respawn_held": Net.LOCAL,
		"respawn_hold": Net.PRIVATE, "redeploy_left": Net.PRIVATE, "down_time": Net.PRIVATE, "invuln_left": Net.PRIVATE,
		"auto_redeploy": Net.SPAWN, "revive_wait": Net.LOCAL, "revived_by": Net.PRIVATE,
		"auto_respawn_delay": Net.SPAWN, "on_respawn": Net.LOCAL, "_respawn_left": Net.PRIVATE, "_beamed": Net.PRIVATE, "_rebuild": Net.PRIVATE,
		"chassis": Net.SPAWN, "sight_head_up": Net.SPAWN, "sight_legs_down": Net.SPAWN, "sight_legs_side": Net.SPAWN,
		"fit_on": Net.SPAWN, "_fit_parts": Net.LOCAL, "_fit_world": Net.LOCAL, "_fit_stamp": Net.LOCAL,
		"_fit_bound_c": Net.LOCAL, "_fit_bound_r": Net.LOCAL})
	return f


func bind(w: CombatWorld, m: MechController, mm: MechModel = null, id: String = "player1", peer: int = 1) -> void:
	world = w
	if mech != null and is_instance_valid(mech) and mech.hard_landing.is_connected(_on_hard_landing):
		mech.hard_landing.disconnect(_on_hard_landing)
	mech = m
	if mech != null:
		mech.hard_landing.connect(_on_hard_landing)
	model = mm
	target_id = id
	owner_peer = maxi(peer, 1)
	var loadout: Dictionary = mm.loadout if mm != null else {}
	_setup_components(loadout, mm.chassis_id if mm != null else "strider", mm.head_id if mm != null else "")
	_fit_setup()
	if mech != null and mech.is_inside_tree():
		global_transform = mech.global_transform
		up = mech.up()


## The weapon hardpoint spheres of a chassis (CHASSIS_HARDPOINT_SPHERES, else the Strider's HARDPOINT_SPHERES).
static func hardpoint_spheres(chassis_id: String) -> Dictionary:
	return CHASSIS_HARDPOINT_SPHERES.get(chassis_id, HARDPOINT_SPHERES)


## The body spheres of a chassis (CHASSIS_BODY_SPHERES, else the Strider's BODY_SPHERES); the first is the aim centre.
static func body_spheres(chassis_id: String) -> Array:
	return CHASSIS_BODY_SPHERES.get(chassis_id, BODY_SPHERES)


## The body spheres of a chassis flown by pilot head `head_id`: body_spheres plus CHASSIS_HEAD_EXTRA's for that head.
static func body_spheres_for(chassis_id: String, head_id: String) -> Array:
	var extra: Array = (CHASSIS_HEAD_EXTRA.get(chassis_id, {}) as Dictionary).get(head_id, [])
	return body_spheres(chassis_id) if extra.is_empty() else body_spheres(chassis_id) + extra


## The core component HP of a chassis (CHASSIS_COMPONENT_HP, else the Strider's COMPONENT_HP).
static func component_hp(chassis_id: String) -> Dictionary:
	return CHASSIS_COMPONENT_HP.get(chassis_id, COMPONENT_HP)


## The enemy sight offsets of a chassis {head_up, legs_down} (CHASSIS_SIGHT, else the Strider's).
static func sight(chassis_id: String) -> Dictionary:
	return CHASSIS_SIGHT.get(chassis_id, CHASSIS_SIGHT["strider"])


## The vertical capsule round a chassis' body spheres: {r: the farthest sphere edge from the up axis, hi: the highest
## sphere top} (m). BotFireGuard's crew capsule for every chassis (the Strider: r 3.6, top 11.35 m).
static func body_extent(chassis_id: String) -> Dictionary:
	var r := 0.0
	var hi := 0.0
	for s: Dictionary in body_spheres(chassis_id):
		var c: Vector3 = s["center"]
		r = maxf(r, Vector2(c.x, c.z).length() + float(s["radius"]))
		hi = maxf(hi, c.y + float(s["radius"]))
	return {"r": r, "hi": hi}


## The hardpoint ids of a chassis that carry back equipment (MechCatalog mount "back": the Strider's "back", the
## Bulwark's back_l / back_r), in catalog order.
static func back_hardpoints(chassis_id: String) -> Array[String]:
	var out: Array[String] = []
	for hp: Dictionary in MechCatalog.entry(chassis_id)["hardpoints"]:
		if "back" in MechCatalog.hardpoint_mounts(hp):
			out.append(str(hp["id"]))
	return out


func _setup_components(loadout: Dictionary, chassis_id: String = "strider", head_id: String = "") -> void:
	chassis = chassis_id
	var caps := component_hp(chassis_id).duplicate()
	var mv := MechCatalog.movement(chassis_id, true)   # drafts: the id comes from a built model (the Wasp's own capsule)
	probe_height = float(mv["capsule_height"]) * 0.5   # the capsule's centre (Strider 4, Wasp 2.5)
	var sg := sight(chassis_id)
	sight_head_up = float(sg["head_up"])
	sight_legs_down = float(sg["legs_down"])
	sight_legs_side = float(sg.get("legs_side", 0.0))
	hit_shapes.clear()
	for s: Dictionary in body_spheres_for(chassis_id, head_id):
		add_hit_sphere(str(s["component"]), s["center"] as Vector3, float(s["radius"]))
	# The walking capsule's radius (Strider 2.2, Bulwark 3.6, Wasp 2.2): Knockback's wall probe. Enemy sight no longer
	# reads it: EnemyBase._check_los excludes the target mech's own body (capsule and body boxes) from the sight ray.
	body_radius = float(mv["capsule_radius"])
	var spheres := hardpoint_spheres(chassis_id)
	for hp_id: String in spheres:
		if str(loadout.get(hp_id, "")) != "":
			caps[hp_id] = WEAPON_HP
			var sp: Dictionary = spheres[hp_id]
			add_hit_sphere(hp_id, sp["center"] as Vector3, float(sp["radius"]))
	set_max_hp(caps)
	_rebuild.clear()
	_clear_down()
	invuln_left = 0.0
	sync_fans()


## The world-space offsets from the aim centre an enemy tries when low cover hides the torso, in order: [head, the leg
## (the Wasp: the fan) on the side facing `eye`, the other one]. The Strider: up * 3.1 (its pilot's head), -up * 3.4 +-
## right * 1.5 (a thigh). Without `eye` the right leg comes first (EnemyBase calls it with no eye today: an enemy on
## the left then finds the right leg's ray blocked by the body and takes the left). The head point stays on the head
## sphere (it is also where the shots go: a point over the body boxes would aim over the mech); the sight ray ignores
## the mech's own collider (EnemyBase._check_los excludes its body).
func sight_offsets(eye: Variant = null) -> Array:
	var right := global_basis.x.normalized() if is_inside_tree() else transform.basis.x.normalized()
	var side := 1.0
	if eye is Vector3:
		var at := global_position if is_inside_tree() else position
		side = -1.0 if ((eye as Vector3) - at).dot(right) < 0.0 else 1.0
	var leg := -up * sight_legs_down
	return [up * sight_head_up, leg + right * sight_legs_side * side, leg - right * sight_legs_side * side]


## Tight fit: take the bound model's hit parts (MechFit.hit_parts) and the mech-local bound that holds them in any pose.
func _fit_setup() -> void:
	fit_on = model != null and is_instance_valid(model) and mech != null   # a bound model (labs without one: the spheres)
	_fit_parts = MechFit.hit_parts(model) if fit_on else []
	_fit_world = []
	_fit_stamp = -1
	_fit_bound_r = -1.0
	if not fit_on or _fit_parts.is_empty():
		fit_on = false
		return
	var bb := AABB()
	var first := true
	for p: Dictionary in _fit_parts:
		var b := MechFit.shape_aabb(MechFit.shape_xf(p["shape"], MechFit.rel(p["frame"], mech)))
		bb = b if first else bb.merge(b)
		first = false
	_fit_bound_c = bb.get_center()
	_fit_bound_r = bb.size.length() * 0.5 + FIT_STRIDE_PAD
	shapes_rev += 1   # the broad-phase bound grows (refresh_world_cache)
	CombatTarget.shapes_epoch += 1


## Tight fit: the hit parts posed now, in world space ([{comp, group, key, shape}]): re-posed once per frame (`force`: now,
## for a pose set by hand), re-taken from the model when it was rebuilt (a reconfigure frees its nodes).
func fit_world_shapes(force: bool = false) -> Array:
	if not fit_on:
		return []
	var stamp := Engine.get_physics_frames() * 100003 + Engine.get_process_frames()
	if stamp == _fit_stamp and not force:
		return _fit_world
	if not is_instance_valid(_fit_parts[0]["frame"]) or not model.is_ancestor_of(_fit_parts[0]["frame"]):
		_fit_setup()
		if not fit_on:
			return []
	_fit_stamp = stamp
	var _t0 := Time.get_ticks_usec() if PerfProbe.on else 0
	_fit_world = []
	var inside := mech.is_inside_tree()
	for p: Dictionary in _fit_parts:
		var fr := p["frame"] as Node3D
		var xf := fr.global_transform if inside else global_transform * MechFit.rel(fr, mech)
		_fit_world.append({"comp": p["comp"], "group": p["group"], "key": p["key"], "shape": MechFit.shape_xf(p["shape"], xf)})
	if PerfProbe.on:
		PerfProbe.add("tf.hitbox_pose", Time.get_ticks_usec() - _t0)
	return _fit_world


## Tight fit: CombatWorld._target_hit's test for this target (direct hits): the first posed part segment a -> b (inflated
## by r) enters before `best_f`, as a first_hit result ({} = none). A part of an empty hardpoint (its mount) is the torso.
func fit_hit(a: Vector3, b: Vector3, r: float, best_f: float) -> Dictionary:
	var best := {}
	for p: Dictionary in fit_world_shapes():
		var f := MechFit.shape_ray(p["shape"], a, b, r)
		if f >= 0.0 and f < best_f:
			best_f = f
			var at := a.lerp(b, f)
			var comp := str(p["comp"])
			best = {"target": self, "component": comp if hp.has(comp) else "torso", "point": at,
				"normal": MechFit.shape_normal(p["shape"], at), "frac": f, "color": LowPolyPalette.GREY}
	return best


## The sphere cache (CombatTarget), its broad-phase bound grown to hold the tight parts in any pose (a function of `xf`
## alone, like the spheres': CombatWorld's packed bounds stay valid).
func refresh_world_cache(xf: Transform3D) -> void:
	super.refresh_world_cache(xf)
	if not fit_on or _fit_bound_r < 0.0:
		return
	var c := xf * _fit_bound_c
	var r := _fit_bound_r * xf.basis.get_scale().x
	if wc_bound_r < 0.0:
		wc_bound_c = c
		wc_bound_r = r
		return
	var d := c.distance_to(wc_bound_c)
	if d + r <= wc_bound_r:
		return
	if d + wc_bound_r <= r:
		wc_bound_c = c
		wc_bound_r = r
		return
	var nr := (d + r + wc_bound_r) * 0.5
	wc_bound_c = wc_bound_c + (c - wc_bound_c) * ((nr - wc_bound_r) / maxf(d, 1e-6))
	wc_bound_r = nr * 1.0001 + 0.01


func is_hittable() -> bool:
	return not disabled


## Downed and waiting (not redeploying): a drone beam can revive it.
func revivable() -> bool:
	return disabled and not redeploying


func is_slot_destroyed(hp_id: String) -> bool:
	return hp.has(hp_id) and float(hp[hp_id]) <= 0.0


func component_fractions() -> Dictionary:
	var out := {}
	for k: String in max_hp:
		var cap := maxf(float(max_hp[k]), 0.001)
		out[k] = clampf(float(hp.get(k, 0.0)) / cap, 0.0, 1.0)
	return out


func apply_damage(amount: float, component: String, src: String) -> void:
	if amount <= 0.0 or hp.is_empty() or disabled or invuln_left > 0.0:
		return
	var c := component if hp.has(component) else "torso"
	if not c in CORE_COMPONENTS and float(hp[c]) <= 0.0:
		c = "torso"      # a destroyed hardpoint: its wreck stays on the model (and its sphere), the hull it hangs on takes it
	var before := float(hp[c])
	var dealt := minf(amount, before)   # `damaged` reports the HP removed; overkill does not spill
	if dealt <= 0.0:
		return
	hp[c] = before - dealt
	damaged.emit(dealt, c, src)
	if float(hp[c]) <= 0.0:
		player_component_destroyed.emit(c)
		if c in CORE_COMPONENTS and not disabled:
			_clear_down()
			disabled = true
			disable_cause = c
			_respawn_left = auto_respawn_delay
			player_disabled.emit(c)
	sync_fans()


## A hover chassis (the Wasp): its bound controller's fans follow this target (docs/design/wasp-hover.md section 2):
## `fans_alive` = the fan components (leg_l / leg_r) above 0 HP, `downed` = disabled. A dead fan is a destroyed core
## component, so the mech is downed and can_fly() is false: in the air it drops onto its legs where it is (downed mechs
## take no damage, the drop is free); revived or redeployed, the fans are back and it can lift off. The model shows each
## dead fan (MechModel.set_fans_broken: bent guard, jammed rotor), puppets too (MechPuppet calls this). The mech's own verb
## on its own body (this target IS that mech's damage model); no effect on a walker.
func sync_fans() -> void:
	if mech == null or not is_instance_valid(mech) or not mech.hover_mode:
		return
	var n := 0
	for c: String in ["leg_l", "leg_r"]:
		if float(hp.get(c, 0.0)) > 0.0:
			n += 1
	mech.fans_alive = n
	mech.downed = disabled
	if model != null and is_instance_valid(model):
		model.set_fans_broken(float(hp.get("leg_l", 1.0)) <= 0.0, float(hp.get("leg_r", 1.0)) <= 0.0)   # the look: bent guard, jammed rotor


## Damage from a touchdown at `speed` m/s down: {"leg": HP to each leg, "torso": HP} (zeros at or below the threshold).
## The FALL_* rates are the Strider's (legs 200, torso 400); another chassis loses the same SHARE of its own component HP
## (component_hp(chassis_id)) for the same impact speed, capped at FALL_LEG_MAX of its own leg. A hover chassis (the Wasp)
## has no fall-damage legs (its leg slots are its fans): the share a walker's leg would lose goes to its TORSO instead
## ("leg" 0, "torso" = that share of its torso HP, capped at FALL_LEG_MAX, plus the extreme-fall torso damage).
static func fall_damage(speed: float, chassis_id: String = "strider") -> Dictionary:
	var caps := component_hp(chassis_id)
	var leg_max := float(caps["leg_l"])
	var leg_k := leg_max / float(COMPONENT_HP["leg_l"])
	var torso_k := float(caps["torso"]) / float(COMPONENT_HP["torso"])
	var leg := minf(maxf(speed - FALL_DAMAGE_SPEED, 0.0) * FALL_LEG_PER_MS * leg_k, leg_max * FALL_LEG_MAX)
	var torso := maxf(speed - FALL_TORSO_SPEED, 0.0) * FALL_TORSO_PER_MS * torso_k
	if MechCatalog.is_hover(chassis_id):
		var share := minf(maxf(speed - FALL_DAMAGE_SPEED, 0.0) * FALL_LEG_PER_MS / float(COMPONENT_HP["leg_l"]), FALL_LEG_MAX)
		return {"leg": 0.0, "torso": share * float(caps["torso"]) + torso}
	return {"leg": leg, "torso": torso}


## MechController.hard_landing: the owner's own mech hit the ground hard (no thrust cushion, or not enough).
func _on_hard_landing(speed: float, _severity: float) -> void:
	if mech == null or mech.puppet or disabled:
		return
	var d := fall_damage(speed, chassis)
	if float(d["leg"]) <= 0.0 and float(d["torso"]) <= 0.0:
		return
	if float(d["leg"]) > 0.0:
		apply_damage(float(d["leg"]), "leg_l", "fall")
		apply_damage(float(d["leg"]), "leg_r", "fall")
	apply_damage(float(d["torso"]), "torso", "fall")


func apply_impulse(dv: Vector3, src: String) -> void:
	var m := mass_factor()
	if m <= 0.0:
		return
	var kick := dv * m
	if mech != null:
		mech.velocity += kick
	if world != null and kick.length() > 0.2:
		world.shake.emit(minf(kick.length() * 0.45, 3.0), global_position)
	if knock.add(kick):
		staggered_by.emit(src)


func apply_heat(amount: float, _src: String) -> void:
	if amount <= 0.0:
		return
	if mech != null:
		mech.add_heat(amount)
	else:
		heat.add(amount)


func tick(dt: float, _space: PhysicsDirectSpaceState3D = null) -> void:
	# Follow the live MechController transform; knockback is already forwarded to MechController.velocity.
	if mech != null and is_instance_valid(mech):
		if mech.is_inside_tree() and is_inside_tree():
			global_transform = mech.global_transform
		up = mech.up()
		sync_fans()
	knock.step(dt, global_position if is_inside_tree() else position, 0.0, null, probe_height, body_radius, up)
	knock.velocity = Vector3.ZERO
	if invuln_left > 0.0:
		invuln_left = maxf(invuln_left - dt, 0.0)
	if not disabled:
		_beamed = false
		return
	down_time += dt
	if auto_respawn_delay >= 0.0 and _respawn_left >= 0.0:   # the test / lab hook: the old instant respawn
		_respawn_left -= dt
		if _respawn_left <= 0.0:
			var t := down_time
			repair_all()
			vent_heat()
			if on_respawn.is_valid():
				on_respawn.call()
			player_respawned.emit(t, false)
		return
	if redeploying:
		redeploy_left -= dt
		if redeploy_left <= 0.0:
			_finish_redeploy()
		return
	if not _beamed and revive_progress > 0.0:
		revive_progress = maxf(revive_progress - dt * DownedRules.decay_rate(), 0.0)
	_beamed = false
	if respawn_held:
		respawn_hold += dt
		if respawn_hold >= DownedRules.RESPAWN_HOLD - 1e-6:
			start_redeploy()
			return
	else:
		respawn_hold = 0.0
	if auto_redeploy and revive_progress <= 0.0:
		var wait := float(revive_wait.call()) if revive_wait.is_valid() else DownedRules.BOT_ALONE_WAIT
		if down_time >= wait - 1e-6:
			start_redeploy()


# --- Downed: revive and respawn (the OWNER's machine only: these are verbs on its own mech) ----------------------------

## A repair drone's beam reached this downed mech for `dt` s (RepairDrone, on the machine that owns this target). One beam
## per step counts (two drones don't stack); REVIVE_TIME s of it revive the mech.
func revive_tick(dt: float, from: String) -> void:
	if not revivable() or dt <= 0.0 or _beamed:
		return
	_beamed = true
	revived_by = from
	revive_progress = minf(revive_progress + dt, DownedRules.REVIVE_TIME)
	if revive_progress >= DownedRules.REVIVE_TIME - 1e-6:
		revive(from)


## Stand the downed mech up IN PLACE (the revive): destroyed components at REVIVE_STRUCTURE, every other at least that,
## heat 0, shutdown cleared, REVIVE_INVULN s of no damage. Ammo unchanged. Not a death.
func revive(from: String) -> void:
	if not revivable():
		return
	var t := down_time
	_set_structure(DownedRules.REVIVE_STRUCTURE, true)
	_clear_down()
	vent_heat()
	invuln_left = DownedRules.REVIVE_INVULN
	revived_by = from
	sync_fans()
	player_revived.emit(from, t)


## The respawn path starts (the hold completed, or a bot's wait ran out): RESPAWN_PENALTY s redeploying.
func start_redeploy() -> void:
	if not revivable():
		return
	redeploying = true
	redeploy_left = DownedRules.RESPAWN_PENALTY
	respawn_hold = 0.0
	revive_progress = 0.0


## The penalty is over: every component at RESPAWN_STRUCTURE (full, R2.12), heat 0; on_respawn (DownedCrew, which has
## the rack) rearms and places the mech. A death.
func _finish_redeploy() -> void:
	var t := down_time
	_set_structure(DownedRules.RESPAWN_STRUCTURE, false)
	_clear_down()
	vent_heat()
	sync_fans()
	if on_respawn.is_valid():
		on_respawn.call()
	player_respawned.emit(t, true)


## Every component to `fraction` of its max (`at_least`: only those below it are raised; destroyed ones are rebuilt
## either way).
func _set_structure(fraction: float, at_least: bool) -> void:
	_rebuild.clear()
	for c: String in hp:
		var v := float(max_hp.get(c, 0.0)) * fraction
		hp[c] = maxf(float(hp[c]), v) if at_least else v


func _clear_down() -> void:
	disabled = false
	disable_cause = ""
	redeploying = false
	revive_progress = 0.0
	respawn_hold = 0.0
	redeploy_left = 0.0
	down_time = 0.0
	_respawn_left = -1.0
	_beamed = false


func repair_all() -> void:
	reset_state()
	_rebuild.clear()
	_clear_down()
	invuln_left = 0.0
	sync_fans()


## The repair drone's heal (see REPAIR in the header): CombatTarget.heal's most-damaged-first spend, plus destroyed
## weapon hardpoints rebuilt through the REBUILD_AT bank. Nothing while disabled (the revive's job). Returns the HP
## restored (banked HP counts); emits healed per spend.
func heal(amount: float, src: String) -> float:
	if amount <= 0.0 or hp.is_empty() or destroyed() or not is_hittable():
		return 0.0
	var left := amount
	var done := 0.0
	while left > 1e-9:
		var best := ""
		var best_f := 2.0
		for c: String in hp:
			var cap := float(max_hp.get(c, 0.0))
			var v := float(hp[c])
			if cap <= 0.0 or v >= cap:
				continue
			var f := v / cap
			if v <= 0.0:
				if c in CORE_COMPONENTS:
					continue
				f = float(_rebuild.get(c, 0.0)) / cap   # a destroyed weapon hardpoint: what is banked toward it
			if f < best_f:
				best_f = f
				best = c
		if best == "":
			break
		var cap_b := float(max_hp[best])
		var add := 0.0
		if float(hp[best]) <= 0.0:
			var need := cap_b * REBUILD_AT
			var banked := float(_rebuild.get(best, 0.0))
			add = minf(left, need - banked)
			banked += add
			if banked >= need - 1e-6:
				_rebuild.erase(best)
				hp[best] = need                       # rebuilt: an ordinary damaged component from here
			else:
				_rebuild[best] = banked
		else:
			add = minf(left, cap_b - float(hp[best]))
			hp[best] = float(hp[best]) + add
		left -= add
		done += add
		healed.emit(add, best, src)
	return done


# --- Resupply verbs (the owner only, on its own mech: a supply depot's power core, MissionDepots) -------------------

## Every SURVIVING component (hp > 0) gets `fraction` of its missing HP back. Nothing while disabled. Returns the HP
## restored (emits healed per component).
func repair_fraction(fraction: float, src: String) -> float:
	if disabled or fraction <= 0.0:
		return 0.0
	var done := 0.0
	for c: String in hp:
		var cap := float(max_hp.get(c, 0.0))
		var v := float(hp[c])
		if v <= 0.0 or v >= cap:
			continue
		var add := (cap - v) * clampf(fraction, 0.0, 1.0)
		hp[c] = v + add
		done += add
		healed.emit(add, c, src)
	return done


## Every DESTROYED component (hp 0) is rebuilt at `fraction` of its max HP (a weapon on it works again: WeaponRack reads
## is_slot_destroyed). Nothing while disabled (a core does not revive a downed mech). Returns the rebuilt components.
func rebuild_destroyed(fraction: float, src: String) -> Array[String]:
	var out: Array[String] = []
	if disabled or fraction <= 0.0:
		return out
	for c: String in hp:
		var cap := float(max_hp.get(c, 0.0))
		if float(hp[c]) <= 0.0 and cap > 0.0:
			hp[c] = cap * clampf(fraction, 0.0, 1.0)
			_rebuild.erase(c)
			out.append(c)
			healed.emit(float(hp[c]), c, src)
	return out


## Heat to zero and any heat shutdown cleared, on the bound mech's gauge (and this target's own). Through the mech's verb
## MechController.reset_heat (ends a shutdown with `rebooted`, so the HUD / audio / bot see the reboot).
func vent_heat() -> void:
	heat.reset()
	if mech != null and is_instance_valid(mech):
		mech.reset_heat()
