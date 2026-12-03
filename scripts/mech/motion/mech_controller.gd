class_name MechController
extends CharacterBody3D
## The mech's body in the world: a kinematic character (no rigid bodies, so motion can be replayed) whose "up" follows
## the ring's gravity at its position (RingFrame). It turns, walks/runs and strafes from an input vector, falls along
## local gravity, and keeps its basis upright to the local floor every physics frame.
##
## Stepping up: a ledge no higher than `max_step_up` above the feet is climbed, not a wall. When a move is blocked by
## an edge that low, the body rises along local up (at `climb_speed`) and retries the move, so it rides over the edge
## instead of popping onto it. Anything taller blocks: use the thrusters. The origin is at the feet.
##
## Thrusters (S2): `thrust_input` (Space) pushes along local up at `thrust_accel` (more than gravity, so it lifts),
## costing heat. On a long fall an automatic landing burn fires as late as is safe (a "suicide burn", AUTO_LAND_ON) and
## brakes only to `auto_land_speed` (16 m/s): the touchdown is a heavy `hard_landing` (camera dip, audio, rig) but below
## PlayerTarget's fall-damage speed (20). The touchdown point is swept with the capsule's bottom under the feet and ahead
## along the ground-plane velocity (landing_distance), so roof edges and lower roofs count. Shut down (or overheating
## mid-burn) = no burn: the fall is uncushioned (leg damage, docs/design/weapons.md "Fall damage"). Heat is the primary limit: thrust, walking and running heat, the frame cools; at `heat_cap` the mech
## SHUTS DOWN (no move, no thrust), cools to `reboot_heat`, then reboots after `reboot_time` spent at or under it (heat
## climbing back over `reboot_heat` while shut down, from add_heat or anything else, restarts that countdown).
##
## Blocked motion: vertical velocity is reconciled with the motion move_and_slide achieved (_reconcile), a body jammed in
## the air is zeroed and nudged free (_unstick), and speed is capped at MAX_SPEED, so gravity never piles up while the
## mech cannot move (no fling, no false hard landing).
##
## Per chassis (apply_chassis, from MechCatalog's "movement" block; MechSpawn applies it on every machine): speeds, turn,
## accel, thrust, heat, landing thresholds and the capsule. Height is limited by heat alone: the Bulwark's pilot thrust
## heats much faster (`thrust_heat`) than its automatic landing burn (`auto_burn_heat`), so it can push a climb but
## pays for it, and the safety burn is not starved (user playtest 2026-11-25: no artificial hop ceiling).
##
## Input comes from whoever drives it (player, lab bot, later the network for puppets): set `move_input`, `turn_input`,
## `running` and `thrust_input`. Heat from outside goes through the verbs `add_heat()` and `reset_heat()` (the controller
## is the only writer of heat / shutdown on the owner's machine).
##
## Networking: the owner's machine runs this; position, velocity and facing (engine properties) will be streamed by the
## mech codec in S7. Remote copies will be interpolated puppets, not simulated.
##
## HOVER BRANCH (docs/design/wasp-hover.md; the Wasp, MechCatalog entry "move" "hover": `hover_mode`, set by
## apply_chassis): step() runs _step_hover() instead, the biped path is untouched. No gravity while it flies: move_input
## moves it at walk_speed (cruise) / run_speed (`running` = boost) the same forward and sideways, accel toward the wanted
## velocity and, with no move input, a drift that eases to a stop (hover_drag x speed + hover_brake). `climb_input`
## (-1..1: Space / Ctrl) climbs / descends at climb_rate (eased at climb_accel; the descent slows near the surface, so it
## settles gently; the climb eases to a stop HEAD_MARGIN under the slab above). HEIGHT HOLD (Wasp playtest W1.1 / W1.2,
## 2026-11-28): with no climb input it holds its SET HEIGHT, a height above the DECK FLOOR (deck_height(): the floor of the
## deck it is in, from the ring geometry, see _level), not above the surface under it. Releasing the climb / descent sets
## it to where braking stops it (a take-off released within hover_height of the ground sets hover_height); only
## climb_input changes it (set_height()). Over an obstacle the hold only rises enough to keep hover_height over it
## (_surface_alt: the capsule's footprint swept down under the feet, and under where its ground-plane velocity takes it in
## hover_ahead s, swept from as high as the deck above allows, so a roof ahead lifts it before it gets there, not into
## its edge, and a ledge behind it is only left once the footprint is clear of it), then drops back to the set height.
## Over a shaft or a ramp's hole it keeps the set height (it never sinks into them by itself). The set height is kept as
## an absolute level (above the lowest deck's floor), so passing a deck's floor line in a shaft or on a ramp re-bases it
## onto the new deck's floor without any jump. CEILING: the automatic hold keeps `cam_room` m of free air above the feet
## for the chase camera (ChaseCamera.hold_clearance: its pivot height + a margin; a release under the slab sets the height
## there), except that an obstacle's hover_height clearance may take it up to HEAD_MARGIN under the slab; the pilot's
## climb may go up to HEAD_MARGIN. No altitude cap:
## only collision stops it, so it flies through ceiling openings and shafts. Touching a walkable floor (floor_max_angle)
## while descending, falling or with a hard impact LANDS it (grounded(): on its legs, zero velocity, it turns but does
## not move; climb_input > 0 lifts off); a steeper face never lands it, it slides down along it. Shut down or with a
## dead fan (can_fly() false) it falls under gravity onto its legs (hard_landing as for walkers) and, rebooted, stays
## landed until climb_input lifts it off. Heat: hovering in place costs nothing, moving walk_heat .. run_heat by speed
## like a walker, climbing up to run_heat (the larger of the two), cooling x landed_cooling while landed. thrust_input,
## auto_burn and the step-up are not used. Hooks for every chassis: can_fly(), working_fans(), altitude(), headroom(),
## deck_height(); hover only: set_height().
##
## THE BODY (user 2026-11-29: "Lets do jolt+tight"; MechFit, MechCatalog "THE COLLIDER"): the collider is the walking
## capsule fitted to the lower body (the feet, stepping, floor snap, slopes, the landing probe and altitude() are the
## capsule's) plus the SHELL: one box per rigid part ("Body_<i>" children, BoxShape3D: hull, nose, pods, mounts, the
## pilot's head, the fans, the back items), each riding its part's node (pose_shell(), after every rig pose: the walking
## body's lean / sway / bob, the Wasp's bank and fan tilt), so the body never passes through the world; legs, twisting
## hips and the guns stay outside. Derived from the art on every machine (puppets too), refitted when the model's head or
## loadout changes (_shell_sync); nothing streamed. move_and_slide, move_and_collide (the nudges, the step-up's rise, the
## landed settle) and the overlap test take every shape. The envelope's public accessors: body_box() (its standing
## bounds in the local frame, this mech's head and loadout), body_top(), body_half_width(), body_reach() (as posed now);
## MechCatalog.body_box(id) / body_reach(id) are the worst case over heads, back items and poses. headroom() is the free
## rise of the whole body, landing_distance() includes a box landing first, and the hover hold's path probe, ceiling and
## camera room use the body's top.

var ring: RingFrame                  ## the deck this mech stands on; null = flat world (+Y up)
var walk_speed := 12.0               ## m/s
var run_speed := 22.0                ## m/s
var strafe_scale := 1.0              ## sideways speed as a fraction of forward speed (full-speed strafe for clean dodging)
var accel := 30.0                    ## m/s^2 toward the wanted velocity (walk in 0.4 s, run in 0.7 s)
var turn_rate := 1.8                 ## rad/s at full turn input
var gravity := 22.0                  ## m/s^2 along local down (mechs fall heavy)
var max_step_up := 0.0               ## highest ledge (m above the feet) the legs step onto; 0 = none
var climb_speed := 10.0              ## m/s the body rises while stepping up (keeps pace with the walk)
var thrust_accel := 34.0             ## m/s^2 along local up while thrusting (gravity is subtracted)
var air_control := 0.35              ## share of `accel` available while airborne
var thrust_heat := 24.0              ## heat per second of the pilot's thrust
var auto_burn_heat := 24.0           ## heat per second of the automatic landing burn at full throttle
var walk_heat := 2.5                 ## heat/s walking at walk_speed (scales with ground speed; docs/design/weapons.md)
var run_heat := 9.0                  ## heat/s running at run_speed (lerps from walk_heat above walk_speed)
var cooling := 9.0                   ## heat shed per second
var heat_cap := 100.0                ## overheat: shutdown
var reboot_heat := 35.0              ## cooled to this, the reboot starts
var reboot_time := 1.2               ## seconds of reboot before control returns
var auto_burn := true                ## emergency burn on long falls
var safe_land_speed := 10.0          ## m/s down: landings at or below this are soft
var hard_land_speed := 18.0          ## m/s down: landings at this or more are the worst hard landing
var auto_land_speed := 16.0          ## m/s down: the automatic burn brakes a fall only to this (a heavy landing, below
                                     ## PlayerTarget.FALL_DAMAGE_SPEED 20 with headroom: tests/test_auto_land.gd)
var chassis_id := "strider"          ## the MechCatalog chassis whose movement block was applied (apply_chassis)
## Hover chassis only (apply_chassis, from the movement block's MechCatalog.HOVER_KEYS; a biped never reads them):
var hover_mode := false              ## the chassis flies (MechCatalog entry "move" "hover"): step() takes the hover branch
var climb_rate := 9.0                ## m/s up / down at full climb_input
var climb_accel := 18.0              ## m/s^2 toward the wanted vertical speed (climb, descend, height hold)
var hover_drag := 0.6                ## 1/s: with no move input the drift slows by this share of its speed per second ...
var hover_brake := 3.0               ## m/s^2 ... plus this constant brake (it eases to a stop, does not stop dead)
var hover_height := 3.0              ## m: the lowest height it holds above the surface under it
var hover_ahead := 1.6               ## s of ground-plane velocity it looks ahead for a rising surface
var landed_cooling := 1.5            ## cooling multiplier while landed
var cam_room := 0.0                  ## m of free air above the feet the automatic hold keeps under a slab (the chase
                                     ## camera's pivot + margin: ChaseCamera.hold_clearance, set by apply_chassis; 0 = none)

signal hard_landing(speed: float, severity: float)   ## severity 0..1 above safe_land_speed
signal overheated
signal rebooted

var move_input := Vector2.ZERO       ## x = strafe right, y = forward; length <= 1
var turn_input := 0.0                ## -1 left .. +1 right
var running := false
var thrust_input := false
var climb_input := 0.0               ## hover: -1 descend .. +1 climb (Ctrl / Space); bipeds ignore it (they thrust)
var fans_alive := 2                  ## hover: working lift fans (2 = all). PlayerTarget writes it from the fan components
                                     ## (leg_l / leg_r on the wire) every tick; working_fans()
var downed := false                  ## hover: the pilot is downed (PlayerTarget.disabled, written by it): the fans stop

var heat := 0.0                      ## 0..heat_cap
var shutdown := false                ## overheated: no control until rebooted
var thrusting := false               ## thrust applied this step (player or emergency burn)
var emergency := false               ## the thrust this step is the automatic burn
var last_impact := 0.0               ## m/s down at the last touchdown

## Co-op (docs/networking.md, mech snapshots): the crew peer whose machine drives this mech (0 = nobody's: labs, solo
## before MechSpawn sets it). A PUPPET is another machine's mech shown here: it runs no step() (no input, no physics);
## the game (scripts/mission/sync/mech_puppet.gd) writes its transform, velocity, heat and thrust state from the owner's
## snapshots, and `puppet_grounded` stands in for the floor test, so MechRig / ThrusterFx pose it as they pose your own.
var owner_peer := 0
var puppet := false
var puppet_grounded := true          ## a puppet's grounded(): the owner's, from its snapshot

var _climbing := false               ## rising over a ledge this step (counts as grounded)
var _reboot_t := 0.0
var _was_grounded := true
var _fall_speed := 0.0               ## m/s down, last airborne step
var _wedge_t := 0.0                  ## s of consecutive wedged steps (see _unstick)
var _wedge_nudge := 0.0              ## m nudged free in this wedge episode
var _burn_throttle := 1.0            ## share of thrust_accel the automatic burn uses this step (heat scales with it)
var _probe: SphereShape3D            ## the landing probe: the capsule's bottom (radius x PROBE_SHRINK); null = a ray
var _landed := true                  ## hover: on its legs (grounded()); a hover body starts landed
var _settle := false                 ## hover: placed landed (set_landed(true)): the next landed step drops it up to SETTLE_DROP onto the floor
var _hold := 0.0                     ## hover: the set height, as a level (_level: m above the lowest deck's floor)
var _hold_free := true               ## hover: the hold is not set (climbing, falling, placed): take it anew
var _takeoff := false                ## hover: this climb started from landed (a release low sets hover_height)
var _climb_capped := false           ## hover: this step's climb is held back under the slab (HEAD_MARGIN): not stuck
var _body_probe: CapsuleShape3D      ## hover: the body's path probe (_body_free)
var _stuck_t := 0.0                  ## s pushing without moving, not into a plain wall (_stuck_guard)
var _stuck_tries := 0                ## stuck nudges tried in this push (STUCK_TRIES at most)
var unstuck_count := 0               ## stuck nudges that moved the body (diagnostics, tests)
var _stuck_normals: Array[Vector3] = []   ## the faces touched in this slow stretch (_stuck_guard)
## The shell (_build_body_shapes, from MechFit.shell at spawn: derived, the same on every machine).
var _body_box := AABB()              ## the whole collider's standing bounds in the local frame (body_box())
var _path: Array = []                ## per shell box [node, path probe (PATH_SHRINK smaller a side), up / down probe
                                     ## (PATH_SHRINK smaller in x and z only), the part's node path under the model, its
                                     ## unscale (MechFit.shell), the part's node (bound late)]: sweeps never start in a graze
var _roof: Array = []                ## the _path entries whose top no higher shape covers (headroom sweeps these)
var _floors: Array = []              ## the _path entries whose bottom no lower shape covers (landing_distance sweeps these)
var _shell_key := ""                 ## the chassis / head / loadout the shell was fitted to (_shell_sync)

const MAX_SPEED := 150.0             ## m/s backstop (a 3-deck free fall is ~80, a long thrust climb less)
const RECONCILE_SLACK := 0.5         ## m/s of vertical speed the achieved motion may lag before it is cut back
const WEDGE_MIN_SINK := 0.2          ## m/s down asked of the body before a step can count as wedged
const WEDGE_SINK_SHARE := 0.4        ## share of the asked sink a wedged step makes at most
const WEDGE_TIME := 0.25             ## s of wedged steps before the velocity is zeroed and the nudge starts
const WEDGE_NUDGE_SPEED := 3.0       ## m/s the nudge moves the body
const WEDGE_NUDGE_MAX := 6.0         ## m of nudge per wedge episode (a slot it cannot leave keeps it, at rest)
## Automatic landing burn: it starts when braking to auto_land_speed by the touchdown point needs AUTO_LAND_ON of the
## full braking (thrust_accel - gravity), then throttles to exactly the braking still needed (about 95 % thrust), and
## lets go if that need drops under AUTO_LAND_OFF (the ground fell away). The rest of the braking is the margin that
## absorbs step size, a ramp rising ahead and a roof edge appearing late.
const AUTO_LAND_ON := 0.9
const AUTO_LAND_OFF := 0.5
const PROBE_SHRINK := 0.9            ## landing probe radius / capsule radius (a narrower graze slides off, no floor)
const PROBE_AHEAD_PAD := 0.3         ## s added to the burn time when looking ahead along the ground-plane velocity
const PROBE_AHEAD_MAX := 3.0         ## s, cap of the look-ahead time
## Stuck guard (_stuck_guard, R2.25b) and the shared collision-checked nudge (_nudge).
const STUCK_SPEED := 0.5             ## m/s: moving slower than this while pushing counts as not moving
const STUCK_TIME := 1.0              ## s of pushing without moving before a nudge (and between nudges)
const STUCK_TRIES := 4               ## nudges per push before it gives up (until the input is released or it moves)
const STUCK_WALL_SPREAD := 0.5236    ## rad (30 deg): contacts this close to their mean are one face
const STUCK_HEAD_ON := 0.85          ## the wish into that face's normal beyond this (within ~32 deg) is a plain wall
const NUDGE_DIST := 0.6              ## m per stuck nudge
const NUDGE_MIN_SHARE := 0.5         ## a nudge direction counts when the capsule moves at least this share of it
const FLOOR_LOOK := 3.0              ## m over the feet the floor guard's ray starts (inside the capsule; _floor_guard)
const SINK_SLACK := 0.25             ## m the feet may be under the floor's top before the guard lifts them
const SLIDE_LIFT := 0.05             ## m over the floor the guard's walk-out is tested (_slides_out)
## Hover branch.
const HOVER_FANS := 2               ## lift fans of a hover chassis (can_fly needs them all)
const ZONE_ALT := 8.0                ## m: a hover body counts in an objective zone / at a depot within this of the ground (a Strider's height)
const HOVER_PROBE := 400.0           ## m: how far down the surface under a hover body is looked for (beyond: hold height)
const HOVER_LOOK_UP := 40.0          ## m above the feet the look-ahead sweeps from (capped under the deck above)
const HEADROOM_MAX := 500.0          ## m: headroom() in the open
const SWEEP_FINE := 0.03             ## m: the probes' refined precision (_sweep)
const CAST_CHECK := 8.0              ## m: _cast re-sweeps this far before its first estimate
const HEAD_MARGIN := 0.5            ## m: the pilot's climb stops this far under the slab above (the hold: cam_room)
const BODY_LIFT := 0.3               ## m: the body's path probe (_body_free) starts this far over the feet
const HOLD_GAIN := 2.0               ## 1/s: wanted vertical speed per metre of height error (small errors)
const HOLD_BRAKE := 0.5              ## share of climb_accel the height hold plans to brake with (no overshoot)
const LAND_EASE := 5.0               ## m: descending, the speed eases down below this height ...
const LAND_SLOW := 0.25              ## ... to this share of climb_rate at the touchdown (about 2 m/s)
const LANDED_SNAP := 0.5             ## m: floor snap while landed (0 in flight, so a scraped ramp never holds it)
const LANDED_PRESS := 1.0            ## m/s: the press into the floor that keeps a landed body on it
const SETTLE_DROP := 6.0             ## m: a placement (spawn, respawn, redeploy) set landed this far above a floor settles onto it
## The body boxes.
const BODY_META := &"mech_body_shape" ## meta on the CollisionShape3D children apply_chassis builds (rebuilt on a re-apply)
const BOX_OFF := &"mech_box_off"     ## meta on a shell box: its centre in its piece's frame (pose_shell)
const POSE_SINK := 0.005             ## m: touching something, a box re-poses unless that sinks it deeper than this (pose_shell)
const SOLE_BAND := 1.1               ## m over the feet a hover body's floor contact may be to land it (_soles_down)
const PATH_SHRINK := 0.1             ## m: the hover path probe's boxes are this much smaller a side (a graze is not a block)
const HEADROOM_LOOK := 60.0          ## m: in the open over the capsule, the body boxes are swept up this far for a roof
const CAST_CHUNK := 24.0             ## m: the body boxes' long sweeps go in steps this long (a long cast skips thin slabs)


func net_fields() -> Dictionary:
	return {
		"ring": Net.SPAWN, "walk_speed": Net.SPAWN, "run_speed": Net.SPAWN, "strafe_scale": Net.SPAWN, "accel": Net.SPAWN,
		"turn_rate": Net.SPAWN, "gravity": Net.SPAWN, "max_step_up": Net.SPAWN, "climb_speed": Net.SPAWN,
		"thrust_accel": Net.SPAWN, "air_control": Net.SPAWN, "thrust_heat": Net.SPAWN, "auto_burn_heat": Net.SPAWN,
		"cooling": Net.SPAWN,
		"walk_heat": Net.SPAWN, "run_heat": Net.SPAWN,
		"heat_cap": Net.SPAWN, "reboot_heat": Net.SPAWN, "reboot_time": Net.SPAWN, "auto_burn": Net.SPAWN,
		"safe_land_speed": Net.SPAWN, "hard_land_speed": Net.SPAWN, "auto_land_speed": Net.SPAWN,
		"chassis_id": Net.SPAWN,
		"move_input": Net.PRIVATE, "turn_input": Net.PRIVATE, "running": Net.PRIVATE, "thrust_input": Net.PRIVATE,
		"heat": Net.OWNER, "shutdown": Net.OWNER, "thrusting": Net.OWNER, "emergency": Net.OWNER,
		"last_impact": Net.OWNER, "puppet_grounded": Net.OWNER,
		"owner_peer": Net.SPAWN, "puppet": Net.SPAWN,
		"_climbing": Net.PRIVATE, "_reboot_t": Net.PRIVATE, "_was_grounded": Net.PRIVATE, "_fall_speed": Net.PRIVATE,
		"_wedge_t": Net.PRIVATE, "_wedge_nudge": Net.PRIVATE, "_burn_throttle": Net.PRIVATE, "_probe": Net.LOCAL,
		# Hover: tunables fixed at spawn (apply_chassis); climb_input is input like move_input. fans_alive / downed are
		# derived by the bound PlayerTarget from its component HP / disabled flag (the snapshot carries both: the fans in
		# the leg slots), so a puppet's target derives the same. The landed state reaches puppets as `grounded`.
		"hover_mode": Net.SPAWN, "climb_rate": Net.SPAWN, "climb_accel": Net.SPAWN, "hover_drag": Net.SPAWN,
		"hover_brake": Net.SPAWN, "hover_height": Net.SPAWN, "hover_ahead": Net.SPAWN, "landed_cooling": Net.SPAWN,
		"climb_input": Net.PRIVATE, "fans_alive": Net.PRIVATE, "downed": Net.PRIVATE,
		"_landed": Net.PRIVATE, "_settle": Net.LOCAL, "_hold": Net.PRIVATE, "_hold_free": Net.PRIVATE,
		"_takeoff": Net.PRIVATE, "_climb_capped": Net.PRIVATE, "_body_probe": Net.LOCAL, "cam_room": Net.SPAWN,
		"_stuck_t": Net.PRIVATE, "_stuck_tries": Net.PRIVATE, "unstuck_count": Net.PRIVATE, "_stuck_normals": Net.PRIVATE,
		# The shell: derived from the art at spawn on every machine (puppets too), posed from the rig; nothing streamed.
		"_body_box": Net.LOCAL, "_roof": Net.LOCAL, "_floors": Net.LOCAL, "_path": Net.LOCAL, "_shell_key": Net.LOCAL,
	}


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	floor_snap_length = 1.2
	floor_max_angle = deg_to_rad(50.0)
	floor_stop_on_slope = true
	floor_constant_speed = true


## Take chassis `id`'s movement numbers (MechCatalog.movement: speeds, turn, accel, thrust, heat, landing thresholds,
## heat_cap / cooling), size the collision capsule (a CollisionShape3D child holding a CapsuleShape3D, its bottom at the
## feet) to MechFit's walking capsule and build the shell (for the default head and loadout until the rig's model shows
## its own: _shell_sync). Every machine applies it at spawn from the crew entry's chassis
## (MechSpawn.make), so puppets carry the same numbers and nothing extra is streamed.
## `drafts`: a MechCatalog.DRAFT_CHASSIS id is itself (the hover lab and its tests: the Wasp), else the Strider (the game:
## a draft is not playable). A hover chassis (entry "move" "hover") also takes its HOVER_KEYS and sets hover_mode.
func apply_chassis(id: String, drafts: bool = false) -> void:
	chassis_id = id if MechCatalog.CHASSIS.has(id) or (drafts and MechCatalog.DRAFT_CHASSIS.has(id)) else "strider"
	var mv := MechCatalog.movement(chassis_id, drafts)
	for k: String in MechCatalog.MOVEMENT_KEYS:
		set(k, float(mv[k]))
	heat_cap = float(mv["heat_cap"])
	cooling = float(mv["cooling"])
	hover_mode = str(MechCatalog.entry(chassis_id).get("move", "")) == "hover"
	cam_room = 0.0
	if hover_mode:
		for k: String in MechCatalog.HOVER_KEYS:
			set(k, float(mv[k]))
		cam_room = ChaseCamera.hold_clearance(chassis_id)
	_apply_fit(_shell_fit("chicken", MechCatalog.sanitize_loadout(chassis_id, {}, drafts)))   # the model's own: _shell_sync


## MechFit's capsule and shell for this chassis flown with `head` / `loadout` (the rig's scale).
func _shell_fit(head: String, loadout: Dictionary) -> Dictionary:
	var rig := get_node_or_null("Rig") as MechRig
	_shell_key = "%s|%s|%s" % [chassis_id, head, str(loadout)]
	return MechFit.shell(chassis_id, head, loadout, rig.mech_scale if rig != null else 2.0)


## Size the capsule to `fit`'s and build its shell.
func _apply_fit(fit: Dictionary) -> void:
	for c in get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is CapsuleShape3D:
			var cap := (c as CollisionShape3D).shape as CapsuleShape3D
			cap.radius = (fit["capsule"] as Vector2).x
			cap.height = (fit["capsule"] as Vector2).y
			(c as CollisionShape3D).position = Vector3(0, cap.height * 0.5, 0)
			_probe = null   # the landing probe follows the capsule's radius
			break
	_build_body_shapes(fit["pieces"])


## Refit the shell when the rig's model shows another head or loadout than the one fitted (the spawn's configure, a
## test's reconfigure). Every machine, puppets too (derived from the spawn data the model shows).
func _shell_sync() -> void:
	if not PerfProbe.on:
		_shell_sync_run()
		return
	var t0 := Time.get_ticks_usec()
	_shell_sync_run()
	PerfProbe.add("tf.tight_sync", Time.get_ticks_usec() - t0)


## (PerfProbe-timed by the wrapper above.)
func _shell_sync_run() -> void:
	var rig := get_node_or_null("Rig") as MechRig
	if rig == null or rig.model == null or rig.model.chassis_id != chassis_id:
		return
	if _shell_key == "%s|%s|%s" % [chassis_id, rig.model.head_id, str(rig.model.loadout)]:
		return
	_apply_fit(_shell_fit(rig.model.head_id, rig.model.loadout))


## The shell (MechFit.shell's pieces): one CollisionShape3D child "Body_<i>" per piece (replacing earlier ones), a
## BoxShape3D at its standing transform (pose_shell moves it); then the envelope (_body_box) and which boxes the sweeps
## need (_roof: a top no higher shape's footprint covers; _floors: likewise for a bottom; the capsule counts as its square
## footprint).
func _build_body_shapes(list: Array) -> void:
	for c in get_children():
		if c.has_meta(BODY_META):
			remove_child(c)
			c.queue_free()
	_roof = []
	_floors = []
	_path.clear()
	var cap := _capsule_shape()
	var r := cap.radius if cap != null else 0.0
	var h := cap.height if cap != null else 0.0
	var rects := [[AABB(Vector3(-r, 0.0, -r), Vector3(2.0 * r, h, 2.0 * r)), null]]   # [bounds standing, entry]
	_body_box = rects[0][0]
	for i in list.size():
		var s: Dictionary = list[i]
		var pts: PackedVector3Array = s["points"]   # the box's corners in the piece's frame
		var pb := AABB(pts[0], Vector3.ZERO)
		for q in pts:
			pb = pb.expand(q)
		var rest: Transform3D = s["rest"]
		var cs := CollisionShape3D.new()
		cs.name = "Body_%d" % i
		var bx := BoxShape3D.new()
		bx.size = pb.size
		cs.shape = bx
		cs.set_meta(BOX_OFF, pb.get_center())   # the box's centre in the piece's frame (pose_shell)
		cs.transform = rest * Transform3D(Basis.IDENTITY, pb.get_center())
		cs.set_meta(BODY_META, true)
		add_child(cs)
		var probe := BoxShape3D.new()
		probe.size = (pb.size - Vector3.ONE * 2.0 * PATH_SHRINK).max(Vector3.ONE * 0.05)
		var vprobe := BoxShape3D.new()
		vprobe.size = (pb.size - Vector3(2.0, 0.0, 2.0) * PATH_SHRINK).max(Vector3.ONE * 0.05)
		var entry := [cs, probe, vprobe, s["frame"], s["unscale"], null]
		_path.append(entry)
		var hull := rest * pb   # the bounds standing (the piece rides its part: pose_shell)
		rects.append([hull, entry])
		_body_box = _body_box.merge(hull)
	for a: Array in rects:
		if a[1] == null:
			continue
		var ab: AABB = a[0]
		var roof := true
		var floor_ := true
		for b: Array in rects:
			if b == a:
				continue
			var bb: AABB = b[0]
			var over := bb.position.x <= ab.position.x and bb.end.x >= ab.end.x and bb.position.z <= ab.position.z \
				and bb.end.z >= ab.end.z
			roof = roof and not (over and bb.end.y > ab.end.y)
			floor_ = floor_ and not (over and bb.position.y < ab.position.y)
		if roof:
			_roof.append(a[1])
		if floor_:
			_floors.append(a[1])


## The movement collider's standing bounds in the local frame (feet = 0, -Z forward): the capsule and every shell box,
## this mech's head and loadout. MechCatalog.body_box(chassis) is the worst case over heads, back items and poses.
func body_box() -> AABB:
	return _body_box


## m from the feet to the top of the collider (the pilot's comb, the mortar, the fans: the whole body).
func body_top() -> float:
	return _body_box.end.y


## The collider's widest point from the centre line, sideways (m): half the width an opening needs, straight through.
func body_half_width() -> float:
	return maxf(-_body_box.position.x, _body_box.end.x)


## The farthest the collider reaches from the up axis as posed now (a box corner, m): the room it sweeps turning on the
## spot. MechCatalog.body_reach(chassis) is the worst case over heads, back items and poses.
func body_reach() -> float:
	var out := 0.0
	var cap := _capsule_shape()
	if cap != null:
		out = cap.radius
	for p: Array in _path:
		for q in _box_corners(p[0] as CollisionShape3D):
			out = maxf(out, Vector2(q.x, q.z).length())
	return out


## m from the feet to the top of the collider as posed now (headroom() sweeps the boxes as they are: room + this is the
## slab's height over the feet; body_top() is the standing top).
func _live_top() -> float:
	var cap := _capsule_shape()
	var out := cap.height if cap != null else 0.0
	for p: Array in _path:
		for q in _box_corners(p[0] as CollisionShape3D):
			out = maxf(out, q.y)
	return out


## A shell box's 8 corners in the mech's local frame, as posed now.
static func _box_corners(cs: CollisionShape3D) -> PackedVector3Array:
	var h := (cs.shape as BoxShape3D).size * 0.5
	var out := PackedVector3Array()
	for x: float in [-1.0, 1.0]:
		for y: float in [-1.0, 1.0]:
			for z: float in [-1.0, 1.0]:
				out.append(cs.transform * Vector3(h.x * x, h.y * y, h.z * z))
	return out


## Every shell box onto its part's node as the rig poses it now (the walking body's lean / sway / bob, the Wasp's bank
## and fan tilt, the head): each box rides its part, so it needs no room for the pose. MechRig calls it after every pose,
## the controller before every step. A box whose node is not there (no rig, a model being rebuilt) keeps its transform.
func pose_shell() -> void:
	if not PerfProbe.on:
		_pose_shell_run()
		return
	var t0 := Time.get_ticks_usec()
	_pose_shell_run()
	PerfProbe.add("tf.shell_repose", Time.get_ticks_usec() - t0)


## (PerfProbe-timed by the wrapper above.)
func _pose_shell_run() -> void:
	var rig := get_node_or_null("Rig") as MechRig
	if rig == null or rig.model == null:
		return
	# Touching something (the last step's contacts, the owner's body only): a box whose new pose would sink deeper into
	# the world than it is (POSE_SINK) keeps its last one. Re-posing it into a wall would have the physics push the whole body out of it, so a
	# pose change (the Wasp's pitch as it stops against a wall, a walker's sway) would shove the mech back and forth.
	var sq: PhysicsShapeQueryParameters3D = null
	var space: PhysicsDirectSpaceState3D = null
	if not puppet and is_inside_tree() and get_slide_collision_count() > 0:
		space = get_world_3d().direct_space_state
		sq = PhysicsShapeQueryParameters3D.new()
		sq.exclude = [get_rid()]
		sq.collision_mask = collision_mask
		sq.margin = 0.0
	for e: Array in _path:
		if e.size() < 6:
			continue
		var node: Node3D = e[5] if is_instance_valid(e[5]) else null   # a rebuilt model frees the old nodes
		if node == null or not rig.model.is_ancestor_of(node):
			node = rig.model.get_node_or_null(NodePath(str(e[3]))) as Node3D
			e[5] = node
			if node == null:
				continue
		var cs := e[0] as CollisionShape3D
		var xf := MechFit.piece_xf(MechFit.rel(node, self), e[4]) * Transform3D(Basis.IDENTITY, cs.get_meta(BOX_OFF))
		if sq != null and not xf.is_equal_approx(cs.transform):
			sq.shape = cs.shape
			sq.transform = global_transform * xf
			var deeper := _depth(space, sq)
			if deeper > POSE_SINK:
				sq.transform = global_transform * cs.transform
				if deeper > _depth(space, sq) + POSE_SINK:
					continue   # the pose would sink it deeper into what it touches: it stays
		cs.transform = xf


## The deepest contact of query `sq`'s shape where it stands (m; 0 clear or touching).
static func _depth(space: PhysicsDirectSpaceState3D, sq: PhysicsShapeQueryParameters3D) -> float:
	var out := 0.0
	var pts := space.collide_shape(sq, 8)
	for i in range(0, pts.size() - 1, 2):
		out = maxf(out, pts[i].distance_to(pts[i + 1]))
	return out


## How far the live shell reaches from the up axis along world direction `dir` (m; the capsule's radius at least).
func _reach_along(dir: Vector3) -> float:
	var cap := _capsule_shape()
	var out := cap.radius if cap != null else 0.0
	var d := global_basis.inverse() * dir
	d.y = 0.0
	if d.length_squared() < 1e-8:
		return out
	d = d.normalized()
	for p: Array in _path:
		for q in _box_corners(p[0] as CollisionShape3D):
			out = maxf(out, q.dot(d))
	return out


func up() -> Vector3:
	return ring.up_at(global_position) if ring != null else Vector3.UP


func forward() -> Vector3:
	return -global_basis.z


## Speed along the local floor.
func ground_speed() -> float:
	var u := up()
	return (velocity - u * velocity.dot(u)).length()


## On the floor, or stepping up onto a ledge.
func grounded() -> bool:
	if puppet:
		return puppet_grounded
	if hover_mode:
		return _landed   # on its legs (a hover body skimming a floor in flight is not grounded)
	return is_on_floor() or _climbing


func _physics_process(delta: float) -> void:
	_shell_sync()
	pose_shell()
	if puppet:
		return   # another machine's mech: posed from its snapshots, never simulated here
	if PerfProbe.on:   # bench instrumentation (tests/bench_bot_perf.gd), off in play
		var t0 := Time.get_ticks_usec()
		step(delta)
		PerfProbe.add("mech.ctrl.bot" if str(name).begins_with("Mech_bot") else "mech.ctrl.local", Time.get_ticks_usec() - t0)
		return
	step(delta)


## One physics step (public so tests can drive it).
func step(delta: float) -> void:
	if hover_mode:
		_step_hover(delta)
		return
	var u := up()
	up_direction = u
	var live := not shutdown
	# Keep the body upright to the local floor, keeping its heading, then turn about local up.
	var f := forward() - u * forward().dot(u)
	if f.length_squared() < 1e-8:
		f = (ring.basis_at(global_position) if ring != null else Basis.IDENTITY) * Vector3.FORWARD
	f = f.normalized().rotated(u, -(turn_input if live else 0.0) * turn_rate * delta)
	global_basis = Basis(f.cross(u), u, -f)
	# Wanted velocity along the floor.
	var mv := move_input if live else Vector2.ZERO
	var wish := f * mv.y + f.cross(u) * mv.x * strafe_scale
	if wish.length() > 1.0:
		wish = wish.normalized()
	var top := run_speed if running else walk_speed
	var vert := u * velocity.dot(u)
	var flat := velocity - vert
	var on_ground := grounded()
	flat = flat.move_toward(wish * top, accel * (1.0 if on_ground else air_control) * delta)
	# Thrust: the pilot's, or the automatic landing burn on a long fall (a late "suicide burn" down to auto_land_speed:
	# AUTO_LAND_ON / AUTO_LAND_OFF above).
	var vs := velocity.dot(u)
	var was_burning := emergency
	emergency = false
	_burn_throttle = 1.0
	if live and auto_burn and not on_ground and not thrust_input and -vs > auto_land_speed:
		var brake := maxf(thrust_accel - gravity, 0.1)
		var excess := vs * vs - auto_land_speed * auto_land_speed
		var start_dist := excess / (2.0 * brake * AUTO_LAND_ON)
		var ahead := clampf((-vs - auto_land_speed) / (brake * AUTO_LAND_ON) + PROBE_AHEAD_PAD, 0.0, PROBE_AHEAD_MAX)
		var d := landing_distance(start_dist * 2.5 + 4.0, flat * ahead)   # nothing in range: need < AUTO_LAND_OFF, no burn
		var need := excess / (2.0 * maxf(d, 0.01))   # m/s^2 of braking that reaches auto_land_speed at the touchdown
		if need >= brake * (AUTO_LAND_OFF if was_burning else AUTO_LAND_ON):
			emergency = true
			_burn_throttle = clampf((need + gravity) / maxf(thrust_accel, 0.1), 0.0, 1.0)
	thrusting = live and (thrust_input or emergency)
	if thrusting:
		vert += u * thrust_accel * (_burn_throttle if emergency else 1.0) * delta
		if on_ground:
			_climbing = false   # lift off: leave the floor this step
	if on_ground and not thrusting:
		vert = Vector3.ZERO
	else:
		vert -= u * gravity * delta
	velocity = flat + vert
	var want := flat
	var p0 := global_position
	var vs0 := velocity.dot(u)
	if PerfProbe.on:
		var _ms0 := Time.get_ticks_usec()
		move_and_slide()
		PerfProbe.add("tf.move_and_slide", Time.get_ticks_usec() - _ms0)
	else:
		move_and_slide()
	var moved := global_position - p0
	_reconcile(u, moved, delta)
	_climbing = _step_up(u, want, delta)
	_unstick(u, vs0, moved, delta)
	_floor_guard(u, want * delta, delta)
	_stuck_guard(u, wish if on_ground else Vector3.ZERO, global_position - p0, delta)
	_floor_guard(u)   # the stuck nudges recover through move_and_collide too
	velocity = velocity.limit_length(MAX_SPEED)
	_update_heat(delta)
	_check_landing(u)


## Never below the floor it stands on (tests/test_mech_floor_guard.gd; the collision survey's arcades, seed 9 deck 2, under
## Jolt + the tight fit): a shell box pressed into something overhead (placed under a slab lower than the body, anything
## pushing from above) has the physics' depenetration push the whole body DOWN, through the floor into the deck slab,
## where it stays "on the floor" (Jolt and GodotPhysics alike). After a grounded step a ray down the capsule's axis (from
## FLOOR_LOOK over the feet) finds the floor's top there: feet under it by more than the capsule's seat on that slope
## (r x (1 / cos - 1)) + SINK_SLACK go back up onto it, when the capsule fits there. Held up there the shell is back in
## what pressed it and move_and_slide makes no headway (a "ceiling" each step), so the step's wanted move `walk` is made
## by hand when it leads into no shape the body is not already in, and no deeper (_slides_out): it walks out from under.
func _floor_guard(u: Vector3, walk: Vector3 = Vector3.ZERO, delta: float = 0.0) -> void:
	var cap := _capsule_shape()
	if cap == null or not grounded() or not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(global_position + u * minf(FLOOR_LOOK, cap.height - cap.radius), global_position)
	q.exclude = [get_rid()]
	q.collision_mask = collision_mask
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return
	var c := (hit["normal"] as Vector3).dot(u)
	if c < cos(floor_max_angle):
		return   # not a floor there (a face, an edge)
	var sink := ((hit["position"] as Vector3) - global_position).dot(u) - cap.radius * (1.0 / c - 1.0)
	if sink <= SINK_SLACK:
		return
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = cap
	sq.transform = global_transform.translated(u * sink) * Transform3D(Basis.IDENTITY, Vector3(0, cap.height * 0.5, 0))
	sq.exclude = [get_rid()]
	sq.collision_mask = collision_mask
	sq.margin = 0.0
	if _depth(space, sq) > SINK_SLACK:
		return   # the capsule does not fit up there
	global_position += u * sink
	velocity -= u * minf(velocity.dot(u), 0.0)
	var flat := walk - u * walk.dot(u)
	if delta > 0.0 and flat.length_squared() > 1e-8 and _slides_out(flat, u * SLIDE_LIFT):
		global_position += flat
		velocity += flat / delta - (velocity - u * velocity.dot(u))   # keep the walking speed (move_and_slide zeroed it)


## The body moved by `motion` (both tested raised by `lift`, clear of the floor it stands on) overlaps no collision SHAPE
## it does not overlap now, and no deeper: it slides out of what it is caught in, never into anything else. Shapes, not
## bodies: a deck's district collision is one body.
func _slides_out(motion: Vector3, lift: Vector3) -> bool:
	var now := _overlap(lift)
	var then := _overlap(lift + motion)
	for k: String in then["shapes"]:
		if not k in now["shapes"]:
			return false
	return float(then["depth"]) <= float(now["depth"]) + 0.01


## Velocity along local up must match the motion move_and_slide achieved. In grounded mode Godot only clears velocity on
## a floor (and slides it on a ceiling): against walls, or when the capsule is jammed into two faces it cannot depenetrate
## from, the motion is blocked but `velocity` keeps whatever gravity / thrust added, so it grew ~22 m/s every second while
## the mech stood still (5767 m/s seen on a bot run) and would fling it, or land it "hard", once free. With contacts this
## step, a vertical speed the body did not actually make is cut back to the achieved one (never past zero).
func _reconcile(u: Vector3, moved: Vector3, delta: float) -> void:
	if delta <= 0.0 or get_slide_collision_count() == 0:
		return
	var vs := velocity.dot(u)
	var real := moved.dot(u) / delta
	if vs < 0.0 and real > vs + RECONCILE_SLACK:
		velocity += u * (minf(real, 0.0) - vs)
	elif vs > 0.0 and real < vs - RECONCILE_SLACK:
		velocity += u * (maxf(real, 0.0) - vs)


## Wedged: airborne by our reckoning (not grounded, not thrusting), touching something, asked to sink (vs0 below
## -WEDGE_MIN_SINK) and making less than WEDGE_SINK_SHARE of it, every step for WEDGE_TIME. A free fall, a fall grazing a
## wall and a slide down any wall steeper than floor_max_angle all make most of their sink (sin^2 50 deg = 0.59), so only
## a body held up by faces it is not standing on counts (the capsule can jitter sideways there: Godot's depenetration
## pushes it back and forth). Its velocity is phantom (zeroed: no fling, no hard landing from it), and it is nudged free
## along the summed contact normals tilted up (straight up when they cancel, as between two faces), at WEDGE_NUDGE_SPEED,
## at most WEDGE_NUDGE_MAX m per episode. Deterministic; owner only (puppets run no step()).
func _unstick(u: Vector3, vs0: float, moved: Vector3, delta: float) -> void:
	var n := get_slide_collision_count()
	var blocked := not grounded() and not thrusting and n > 0 and delta > 0.0 and vs0 < -WEDGE_MIN_SINK \
		and moved.dot(u) / delta > vs0 * WEDGE_SINK_SHARE
	if not blocked:
		_wedge_t = 0.0
		_wedge_nudge = 0.0
		return
	_wedge_t += delta
	if _wedge_t < WEDGE_TIME:
		return
	velocity = Vector3.ZERO
	_fall_speed = 0.0
	if _wedge_nudge >= WEDGE_NUDGE_MAX:
		return
	var sum := Vector3.ZERO
	for i in n:
		sum += get_slide_collision(i).get_normal()
	var dir := (sum.normalized() + u).normalized() if sum.length() > 0.5 else u
	var stepd := minf(WEDGE_NUDGE_SPEED * delta, WEDGE_NUDGE_MAX - _wedge_nudge)
	_nudge([dir, u], stepd, 0.0)   # collision-checked (the one nudge path, shared with _stuck_guard)
	_wedge_nudge += stepd


## THE nudge (the airborne wedge guard and the stuck guard both use it): try `dirs` in order and move the body by `dist`
## along the first one it can actually move along, at least `min_share` of `dist` (0: any progress). Every move is
## move_and_collide, so the capsule only goes where it fits: it stops at the first contact and never passes through
## anything (the old wedge nudge set global_position directly). True if it moved.
func _nudge(dirs: Array, dist: float, min_share: float = NUDGE_MIN_SHARE) -> bool:
	for d: Vector3 in dirs:
		if d.length_squared() < 1e-6:
			continue
		var motion := d.normalized() * dist
		var test := move_and_collide(motion, true)
		var travel := dist if test == null else test.get_travel().length()
		if travel > 1e-4 and travel >= dist * min_share:
			move_and_collide(motion)
			return true
		if test != null and travel <= 1e-4 and _slides_free(motion):
			global_position += motion   # already jammed into faces: sliding along them, into nothing new (_slides_free)
			return true
	return false


## The capsule already overlaps something (spawned or pushed into faces it cannot leave: move_and_collide refuses every
## motion from there) and `motion` takes it only deeper into nothing: at the destination it overlaps no body it does not
## overlap now, and no deeper. So a jammed body can slide out along the faces it is caught in (up out of a slot) but
## never into or through anything else.
func _slides_free(motion: Vector3) -> bool:
	var now := _overlap(Vector3.ZERO)
	if now["ids"].is_empty():
		return false
	var then := _overlap(motion)
	for id: Variant in then["ids"]:
		if not id in now["ids"]:
			return false
	return float(then["depth"]) <= float(now["depth"]) + 0.01


## What the body (the capsule and every live body box) overlaps moved by `offset`: {ids: collider instance ids, shapes: "rid:shape" keys, depth: the
## deepest contact, m}.
func _overlap(offset: Vector3) -> Dictionary:
	var out := {"ids": [], "shapes": [], "depth": 0.0}
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return out
	for c in get_children():
		var node := c as CollisionShape3D
		if node == null or node.shape == null or node.disabled:
			continue
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = node.shape
		q.transform = Transform3D(global_basis, global_position + offset) * node.transform
		q.exclude = [get_rid()]
		q.collision_mask = collision_mask
		q.margin = 0.0
		for hit: Dictionary in space.intersect_shape(q, 16):
			if not int(hit["collider_id"]) in out["ids"]:
				out["ids"].append(int(hit["collider_id"]))
			var key := "%d:%d" % [(hit["rid"] as RID).get_id(), int(hit["shape"])]
			if not key in out["shapes"]:
				out["shapes"].append(key)
		var pts := space.collide_shape(q, 32)
		for i in range(0, pts.size() - 1, 2):
			out["depth"] = maxf(float(out["depth"]), pts[i].distance_to(pts[i + 1]))
	return out


## R2.25b (playtest 2026-11-26): pushing without moving for about a second nudges the mech free. Owner only (step()),
## deterministic (no randomness: the candidates come in a fixed order from the contacts and the input).
## STUCK: the pilot asks to move (`wish`: the move input in the floor plane, for a hover body also climb_input along up;
## a walker only while grounded: in the air the wedge guard above has it) AND the body made under STUCK_SPEED this step
## AND it is not a plain wall: walking (or climbing) head-on into one flat face stops there, it is not stuck. A plain
## wall is every non-floor face touched during the slow stretch (collected over it: move_and_slide may report one face a
## step) facing within STUCK_WALL_SPREAD of their mean, and the wish pushing into that mean head-on (dot under
## -STUCK_HEAD_ON: within ~32 deg; at a shallower angle a free body slides along the face, so not moving there is a snag). Contacts on more than one side (a V, a doorway narrower than the capsule, a
## corner) or a contact that is not in the wish's way (a snag on a lip or an edge) count. STUCK_TIME of that in a row
## and one nudge of NUDGE_DIST is tried: away from the summed contact normals (in the floor plane for a walker), then
## sideways right / left of the wish, then up by the step height (max_step_up, at least NUDGE_DIST) followed by the wish,
## then straight back; the first that moves the body at least NUDGE_MIN_SHARE of NUDGE_DIST is taken. Then the count
## starts over (so attempts are STUCK_TIME apart: the cooldown); after STUCK_TRIES attempts in one push it gives up
## quietly until the input is released or the body moves freely again.
func _stuck_guard(u: Vector3, wish: Vector3, moved: Vector3, delta: float) -> void:
	if not PerfProbe.on:
		_stuck_guard_run(u, wish, moved, delta)
		return
	var t0 := Time.get_ticks_usec()
	_stuck_guard_run(u, wish, moved, delta)
	PerfProbe.add("tf.stuck_guard", Time.get_ticks_usec() - t0)


## (PerfProbe-timed by the wrapper above.)
func _stuck_guard_run(u: Vector3, wish: Vector3, moved: Vector3, delta: float) -> void:
	if delta <= 0.0 or shutdown or wish.length() < 0.1:
		_stuck_t = 0.0
		_stuck_tries = 0
		_stuck_normals.clear()
		return
	var speed := moved.length() / delta
	if speed > STUCK_SPEED:
		_stuck_t = 0.0
		_stuck_normals.clear()
		if speed > STUCK_SPEED * 2.0:
			_stuck_tries = 0
		return
	var w := wish.normalized()
	var floor_cos := cos(floor_max_angle)
	# The faces touched over the whole slow stretch (move_and_slide often reports one face per step, alternating between
	# the two sides of a V), merged when within ~8 deg.
	var faces: Array[Vector3] = []
	for i in get_slide_collision_count():
		faces.append(get_slide_collision(i).get_normal())
	if hover_mode and _climb_capped:
		faces.append(-u)   # held HEAD_MARGIN under the slab by the climb's ease: the slab counts as touched
	for n0 in faces:
		var n := n0
		if n.dot(u) >= floor_cos:
			continue   # a floor
		if not hover_mode:
			n -= u * n.dot(u)   # a walker pushes along the floor: compare the faces in its plane
			if n.length_squared() < 1e-6:
				continue
		n = n.normalized()
		var known := false
		for k in _stuck_normals:
			known = known or k.dot(n) > 0.99
		if not known and _stuck_normals.size() < 8:
			_stuck_normals.append(n)
	var walls := _stuck_normals
	if _plain_wall(walls, w):
		_stuck_t = 0.0
		return
	_stuck_t += delta
	if _stuck_t < STUCK_TIME or _stuck_tries >= STUCK_TRIES:
		return
	_stuck_t = 0.0
	_stuck_tries += 1
	_stuck_normals = []   # fresh for the next stretch (the candidates below read `walls`, this stretch's faces)
	var away := Vector3.ZERO
	for n in walls:
		away += n
	var side := w.cross(u)
	if side.length_squared() < 1e-6:   # a hover body climbing straight up / down: sideways = its own right
		side = forward().cross(u)
	var lift := maxf(max_step_up, NUDGE_DIST)
	var moved_free := _nudge([away, side, -side], NUDGE_DIST)
	if not moved_free:
		var test := move_and_collide(u * lift, true)
		if test == null or test.get_travel().length() >= lift * NUDGE_MIN_SHARE:
			move_and_collide(u * lift)
			moved_free = _nudge([w - u * w.dot(u)], NUDGE_DIST)
			if not moved_free:
				move_and_collide(-u * lift)   # no way forward up there: back down where it was (collision-checked)
	if not moved_free:
		moved_free = _nudge([-w], NUDGE_DIST)
	if moved_free:
		unstuck_count += 1


## Every contact facing (within STUCK_WALL_SPREAD of) the same way, and `w` pushing into it head-on.
func _plain_wall(walls: Array[Vector3], w: Vector3) -> bool:
	if walls.is_empty():
		return false
	var mean := Vector3.ZERO
	for n in walls:
		mean += n
	if mean.length_squared() < 1e-6:
		return false
	mean = mean.normalized()
	var spread := cos(STUCK_WALL_SPREAD)
	for n in walls:
		if n.dot(mean) < spread:
			return false
	return mean.dot(w) < -STUCK_HEAD_ON


## VERB: heat from outside (weapons fire, flamers, a radiator's negative heat): pushes toward shutdown at heat_cap. Shut
## down, heat that lifts it over reboot_heat restarts the reboot countdown. Owner's machine only (the victim decides).
func add_heat(amount: float) -> void:
	heat = clampf(heat + amount, 0.0, heat_cap)
	if heat >= heat_cap and not shutdown:
		_overheat()
	elif shutdown and heat > reboot_heat:
		_reboot_t = 0.0


## VERB: back to cold (redeploy, revive, reset): heat 0; an active shutdown ends at once (its reboot countdown cleared)
## and `rebooted` fires for it. Owner's machine only.
func reset_heat() -> void:
	heat = 0.0
	_reboot_t = 0.0
	if shutdown:
		_reboot()


## Shut down and cooled to reboot_heat: the reboot countdown is running (the HUD's REBOOTING, the reboot spool sound).
func is_rebooting() -> bool:
	return shutdown and heat <= reboot_heat


## Reboot rule: shut down at heat_cap; the countdown runs only while heat is at or under reboot_heat, and any step over it
## restarts it, so control returns after reboot_time spent cool enough (never early, never at once when heat drops).
func _update_heat(delta: float) -> void:
	if thrusting:
		heat += (auto_burn_heat * _burn_throttle if emergency else thrust_heat) * delta
	heat += move_heat_rate() * delta
	heat = maxf(heat - cooling * (landed_cooling if hover_mode and _landed else 1.0) * delta, 0.0)
	if heat >= heat_cap and not shutdown:
		heat = heat_cap
		_overheat()
	elif shutdown:
		if heat <= reboot_heat:
			_reboot_t += delta
			if _reboot_t >= reboot_time:
				_reboot()
		else:
			_reboot_t = 0.0
	heat = minf(heat, heat_cap)


func _reboot() -> void:
	shutdown = false
	_reboot_t = 0.0
	rebooted.emit()


## Heat/s from walking / running now: from the actual ground speed, only on the ground, live, not thrusting and with
## move input (a knockback slide or a ride with no input adds nothing). Walk: walk_heat * v / walk_speed; above it lerps
## to run_heat at run_speed, clamped there. Owner only (a puppet runs no step()).
func move_heat_rate() -> float:
	if hover_mode:
		return _hover_heat_rate()
	if puppet or shutdown or thrusting or move_input.length_squared() < 1e-4 or not grounded():
		return 0.0
	var v := ground_speed()
	if v <= walk_speed:
		return walk_heat * v / maxf(walk_speed, 0.01)
	return lerpf(walk_heat, run_heat, clampf((v - walk_speed) / maxf(run_speed - walk_speed, 0.01), 0.0, 1.0))


func _overheat() -> void:
	shutdown = true
	_reboot_t = 0.0
	thrusting = false
	overheated.emit()


func _check_landing(u: Vector3) -> void:
	var g := grounded()
	if not g:
		_fall_speed = maxf(-velocity.dot(u), 0.0)
	elif not _was_grounded:
		last_impact = _fall_speed
		if _fall_speed > safe_land_speed:
			var sev := clampf((_fall_speed - safe_land_speed) / maxf(hard_land_speed - safe_land_speed, 0.1), 0.0, 1.0)
			hard_landing.emit(_fall_speed, sev)
		_fall_speed = 0.0
	_was_grounded = g


## Distance down along local gravity to where the feet would touch (up to `max_dist`; max_dist when nothing is there).
## Swept with the capsule's own bottom (a sphere of its radius x PROBE_SHRINK) from `from` (default: the feet), so a
## roof edge under the capsule but beside its centre counts, and a slope reads where the body meets it; a ray when the
## mech has no capsule.
func ground_distance(max_dist: float = 200.0, from: Variant = null) -> float:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return max_dist
	var u := up()
	var p: Vector3 = global_position if from == null else from
	var probe := _landing_probe()
	if probe == null:
		var q := PhysicsRayQueryParameters3D.create(p + u * 0.2, p - u * max_dist)
		q.exclude = [get_rid()]
		q.collision_mask = collision_mask
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return max_dist
		return maxf(((hit["position"] as Vector3) - p).dot(-u), 0.0)
	var lift := probe.radius + 0.2
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = probe
	sq.transform = Transform3D(Basis.IDENTITY, p + u * lift)
	sq.motion = -u * (max_dist + 0.2)
	sq.exclude = [get_rid()]
	sq.collision_mask = collision_mask
	var res := SafeCast.cast_motion(space, sq)
	if res.is_empty() or float(res[0]) >= 1.0:
		return max_dist
	return maxf(float(res[0]) * (max_dist + 0.2) - 0.2, 0.0)


## The nearest touchdown distance (ground_distance) under the feet and under where the mech will be along `ahead` (its
## ground-plane velocity x the look-ahead time): a lower roof it is about to pass over counts before it is underneath.
## The look-ahead stops at a wall in the way (swept at the probe's height), so it never probes from inside a building.
## A body box that would land first (a pod or a stance knee over a roof edge the capsule misses) counts from here.
func landing_distance(max_dist: float, ahead: Vector3 = Vector3.ZERO) -> float:
	if not PerfProbe.on:
		return landing_distance_run(max_dist, ahead)
	var t0 := Time.get_ticks_usec()
	var _ret := landing_distance_run(max_dist, ahead)
	PerfProbe.add("tf.landing", Time.get_ticks_usec() - t0)
	return _ret


## (PerfProbe-timed by the wrapper above.)
func landing_distance_run(max_dist: float, ahead: Vector3 = Vector3.ZERO) -> float:
	var d := minf(ground_distance(max_dist), _boxes_free(_floors, -up(), max_dist))
	var probe := _landing_probe()
	if ahead.length() < 1.0 or probe == null or not is_inside_tree():
		return d
	var space := get_world_3d().direct_space_state
	var u := up()
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = probe
	sq.transform = Transform3D(Basis.IDENTITY, global_position + u * (probe.radius + 0.2))
	sq.motion = ahead
	sq.exclude = [get_rid()]
	sq.collision_mask = collision_mask
	var res := SafeCast.cast_motion(space, sq)
	var reach := ahead * (float(res[0]) if not res.is_empty() else 1.0)
	for k in [1.0 / 3.0, 2.0 / 3.0, 1.0]:
		d = minf(d, ground_distance(max_dist, global_position + reach * k))
	# The body boxes along the look-ahead too (each stopped at a wall in its own way): a hull box catching a lower roof's
	# edge the capsule has not reached yet is a touchdown.
	for e: Array in _floors:
		var cs := e[0] as CollisionShape3D
		if cs.disabled:
			continue
		var xf := global_transform * cs.transform
		sq.shape = e[2]
		sq.transform = xf
		res = SafeCast.cast_motion(space, sq)
		var r := ahead * (float(res[0]) if not res.is_empty() else 1.0)
		for k in [1.0 / 3.0, 2.0 / 3.0, 1.0]:
			d = minf(d, _boxes_free([e], -u, max_dist, r * k))
	return d


func _landing_probe() -> SphereShape3D:
	if _probe == null:
		for c in get_children():
			if c is CollisionShape3D and (c as CollisionShape3D).shape is CapsuleShape3D:
				_probe = SphereShape3D.new()
				_probe.radius = ((c as CollisionShape3D).shape as CapsuleShape3D).radius * PROBE_SHRINK
				break
	return _probe


## After a blocked move: if what blocked it is an edge within max_step_up of the feet, rise and retry. True if it did.
func _step_up(u: Vector3, want: Vector3, delta: float) -> bool:
	if not PerfProbe.on:
		return _step_up_run(u, want, delta)
	var t0 := Time.get_ticks_usec()
	var _ret := _step_up_run(u, want, delta)
	PerfProbe.add("tf.step_up", Time.get_ticks_usec() - t0)
	return _ret


## (PerfProbe-timed by the wrapper above.)
func _step_up_run(u: Vector3, want: Vector3, delta: float) -> bool:
	if max_step_up <= 0.0 or want.length() < 0.2:
		return false
	var dir := want.normalized()
	var floor_cos := cos(floor_max_angle)
	var low_edge := false
	var cap := _capsule_shape()
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var n := c.get_normal()
		if n.dot(u) >= floor_cos or n.dot(dir) > -0.1:
			continue   # a floor, or not in the way
		var mine := c.get_local_shape() as CollisionShape3D
		if cap == null or mine == null or mine.shape != cap:
			return false   # a shell box (a rigid part) in the way: a wall to the body
		var h := _edge_height(u, n, cap.radius)
		if h > max_step_up:
			return false   # a wall
		if h > 0.02:
			low_edge = true
	if not low_edge:
		return false
	var rise := move_and_collide(u * climb_speed * delta)
	if rise != null and rise.get_travel().length() < 1e-4:
		return false   # no headroom
	move_and_collide(want * delta)
	velocity = want
	return true


## The height over the feet of the top of what the capsule touches with contact normal `n` (m): a ray straight down just
## past the contact (the capsule of radius `r` touches it r x |n in the floor plane| out from its axis), from just over
## the step height; over max_step_up when that ray starts inside it (a wall), 0 when it meets nothing walkable (no edge).
## Measured, not read off the contact point: Jolt reports a capsule's contact point elsewhere than at the edge.
func _edge_height(u: Vector3, n: Vector3, r: float) -> float:
	var nf := n - u * n.dot(u)
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null or nf.length_squared() < 1e-6:
		return 0.0
	var at := global_position - nf.normalized() * (r * nf.length() + 0.1)
	var top := max_step_up + 0.05
	var q := PhysicsRayQueryParameters3D.create(at + u * top, at - u * 0.05)
	q.exclude = [get_rid()]
	q.collision_mask = collision_mask
	q.hit_from_inside = true
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return 0.0
	if (hit["normal"] as Vector3).length_squared() < 1e-6:
		return top + 1.0   # the ray starts inside it: taller than a step
	if (hit["normal"] as Vector3).dot(u) < cos(floor_max_angle):
		return 0.0   # nothing to stand on there
	return ((hit["position"] as Vector3) - global_position).dot(u)


# --- Hover branch (hover_mode: the Wasp; see the header) ---------------------------------------------------------

## Hover hook: the fans can hold it up (a hover chassis, all its fans working, not shut down, not downed). Always false
## on a biped. A dead fan downs the mech (PlayerTarget: the fans are core components, docs/design/wasp-hover.md), so a
## downed or shut-down Wasp drops onto its legs where it is and stays landed until revived / rebooted.
func can_fly() -> bool:
	return hover_mode and not shutdown and not downed and working_fans() == HOVER_FANS


## Hover hook: working lift fans, 0..2 (0 on a biped).
func working_fans() -> int:
	return clampi(fans_alive, 0, HOVER_FANS) if hover_mode else 0


## Hook (every chassis): metres from the feet down to the surface straight under it (the capsule's footprint swept down,
## like ground_distance, but refined: _sweep; about 0 standing or landed); HOVER_PROBE when nothing is in range. A physics
## query: works on puppets.
func altitude() -> float:
	return _drop(global_position, HOVER_PROBE)


## Objective zones and depots count a mech only inside the zone's height (docs/design/wasp-hover.md section 5: a Wasp has to
## come down into them): every walker always; a hover body on its legs or within ZONE_ALT m of the surface under it (its
## 3 m hold counts, one cruising over the rooftops does not). A physics query: works on puppets (the host decides).
func in_zone_height() -> bool:
	if not hover_mode or grounded():
		return true
	return altitude() <= ZONE_ALT


## Hook (every chassis): metres the whole body can rise before it touches anything, up to the slab of the deck above or
## the roof of an opening (the capsule's top swept up, then every body box that has nothing over it: a fan under a beam
## counts); about the free air over body_top() under a flat slab; HEADROOM_MAX in the open. A physics query: works on
## puppets.
func headroom() -> float:
	if not PerfProbe.on:
		return headroom_run()
	var t0 := Time.get_ticks_usec()
	var _ret := headroom_run()
	PerfProbe.add("tf.headroom", Time.get_ticks_usec() - t0)
	return _ret


## (PerfProbe-timed by the wrapper above.)
func headroom_run() -> float:
	var cap := _capsule_shape()
	var probe := _landing_probe()
	if cap == null or probe == null or not is_inside_tree():
		return HEADROOM_MAX
	var d := _cast(probe, global_position + up() * (cap.height - cap.radius), up(), HEADROOM_MAX)
	d = HEADROOM_MAX if d >= HEADROOM_MAX else maxf(d - (cap.radius - probe.radius), 0.0)
	return _boxes_free(_roof, up(), d)


## How far every live box of `boxes` moves along unit `dir` before one touches anything, at most `limit` (refined:
## _sweep); `limit` itself when none does. `limit` HEADROOM_MAX (the open) sweeps HEADROOM_LOOK and keeps HEADROOM_MAX when
## nothing is met. Long sweeps go in CAST_CHUNK steps; only the box that may be first is refined. `offset`: the boxes
## swept from the body moved by it (the landing look-ahead).
func _boxes_free(boxes: Array, dir: Vector3, limit: float, offset: Vector3 = Vector3.ZERO) -> float:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null or boxes.is_empty() or limit <= 0.0:
		return limit
	var length := HEADROOM_LOOK if limit >= HEADROOM_MAX else limit
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.exclude = [get_rid()]
	sq.collision_mask = collision_mask
	var hits := []   # [box, coarse safe distance, coarse unsafe distance]
	var first := INF
	for e: Array in boxes:
		var cs := e[0] as CollisionShape3D
		if cs.disabled:
			continue
		var xf := (global_transform * cs.transform).translated(offset)
		sq.shape = e[2]   # the up / down probe: a box grazing a wall beside it is not blocked
		var start := 0.0
		while start < length - 1e-4:
			var span := minf(CAST_CHUNK, length - start)
			sq.transform = Transform3D(xf.basis, xf.origin + dir * start)
			sq.motion = dir * span
			var res := SafeCast.cast_motion(space, sq)
			if not res.is_empty() and float(res[0]) < 1.0:
				hits.append([e, start + float(res[0]) * span, start + float(res[1]) * span])
				first = minf(first, start + float(res[1]) * span)
				break
			start += span
	var best := length
	for hit: Array in hits:
		if float(hit[1]) > first:
			continue   # another box meets something before this one can
		var e: Array = hit[0]
		var xf := (global_transform * (e[0] as CollisionShape3D).transform).translated(offset)
		var a := maxf(float(hit[1]) - SWEEP_FINE, 0.0)
		var span := float(hit[2]) - a + SWEEP_FINE
		best = minf(best, a + _sweep(e[2], xf.origin + dir * a, dir * span, xf.basis))
	if best >= length - 1e-4:
		return limit
	return maxf(best, 0.0)


## Hook (every chassis): metres from the floor of the deck it is in up to the feet (a roof, a ramp or a shaft's depth
## under it do not count, unlike altitude()); the hover hold's reference (_level). Pure geometry, no physics query.
func deck_height() -> float:
	return _level(global_position) - _floor_level(global_position)


## Hover hook: the set height the hold keeps with no climb input, in m above the floor of the deck it is in (deck_height's
## reference); only climb_input changes it. Not set yet (landed, climbing, just placed): deck_height() now.
func set_height() -> float:
	if _hold_free or _landed or not hover_mode:
		return deck_height()
	return _hold - _floor_level(global_position)


## The level of `p`: m along local up from a fixed reference, the same on every deck, so a set height kept as a level
## re-bases itself when the body changes deck (no jump). In a CityStack (a ring world with a node in group "city_stack":
## the mission) the height above the LOWEST deck's floor (CityStack.height_above_bottom, the shared axis); in a ring world
## without one (a lab, a one-district drive) the height above the ring's floor; in a flat world (ring == null: tests,
## labs) the global y, the floor at y 0.
func _level(p: Vector3) -> float:
	if ring == null:
		return p.y
	var st := _stack()
	return st.height_above_bottom(p) if st != null else ring.height(p)


## The level (_level) of the floor of the deck `p` is in: in a stack, deck k's floor (SectionPlan.deck_offset(k).y, k =
## CityStack.deck_at(p): a point up to FOOT_SLACK under a floor still counts as on it), else 0. The decks are concentric
## floors of the ring, so this is exact (no physics: a roof, a ramp or a hole is never taken for the floor).
func _floor_level(p: Vector3) -> float:
	var st := _stack() if ring != null else null
	return st.section.deck_offset(st.deck_at(p)).y if st != null else 0.0


## The mission's CityStack (group "city_stack"), once built; null in other worlds.
func _stack() -> CityStack:
	if not is_inside_tree():
		return null
	var st := get_tree().get_first_node_in_group("city_stack") as CityStack
	return st if st != null and st.section != null and not st.decks.is_empty() else null


## How far `shape` (turned by `basis`, unrotated by default) moves from `from` along `motion` before it touches anything
## (excluding this body), the motion's full length when nothing is in the way. Refined (a single cast_motion is only
## good to about 1/256 of its length: ~1.7 m over a 400 m probe): each pass re-casts from the last safe point across the
## uncertain span, until that span is under SWEEP_FINE.
func _sweep(shape: Shape3D, from: Vector3, motion: Vector3, basis: Basis = Basis.IDENTITY) -> float:
	var total := motion.length()
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null or total < 1e-6:
		return total
	var dir := motion / total
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = shape
	sq.exclude = [get_rid()]
	sq.collision_mask = collision_mask
	var start := 0.0
	var span := total
	for i in 6:
		sq.transform = Transform3D(basis, from + dir * start)
		sq.motion = dir * span
		var res := SafeCast.cast_motion(space, sq)
		if res.is_empty() or float(res[0]) >= 1.0:
			return total if i == 0 else start + span
		var safe := float(res[0]) * span
		var unsafe := float(res[1]) * span
		start += safe
		if unsafe - safe < SWEEP_FINE:
			return start
		span = unsafe - safe + SWEEP_FINE
	return start


## Metres from `from` down (local gravity) to where the capsule's bottom would touch (ground_distance's probe, refined by
## _sweep); `max_dist` when nothing is within it. Negative never (0 when already touching).
func _drop(from: Vector3, max_dist: float) -> float:
	var probe := _landing_probe()
	if probe == null:
		return ground_distance(max_dist, from)
	var u := up()
	var d := _cast(probe, from + u * (probe.radius + 0.2), -u, max_dist + 0.2)
	if d >= max_dist + 0.2 - 1e-4:
		return max_dist
	return maxf(d - 0.2, 0.0)


## How far sphere `shape` travels from `center` along unit `dir` (at most `length`) before touching anything, robustly: a
## long cast_motion can overshoot a thin floor by tens of metres (seen on the 1 m test floor from 70 m up), so the
## result is capped by a ray along the centre line (exact; the sphere meets that surface no later) and then re-swept
## over the last CAST_CHECK m before it (short casts are accurate), which finds the contact to SWEEP_FINE.
func _cast(shape: SphereShape3D, center: Vector3, dir: Vector3, length: float) -> float:
	var x := _sweep(shape, center, dir * length)
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return x
	var q := PhysicsRayQueryParameters3D.create(center, center + dir * (length + shape.radius))
	q.exclude = [get_rid()]
	q.collision_mask = collision_mask
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		x = minf(x, maxf(((hit["position"] as Vector3) - center).dot(dir) - shape.radius, 0.0))
	if x >= length - 1e-4:
		return length
	var a := maxf(x - CAST_CHECK, 0.0)
	var span := x - a + 0.3
	var x2 := _sweep(shape, center + dir * a, dir * span)
	if x2 < span - 1e-4:   # the centre ray's contact bounds it (a small probe's sweep may overshoot ~0.2 m)
		return minf(a + x2, x)
	return a + x2 if x2 < span - 1e-4 else x


## Placing a hover body (a lab, a test, later a respawn): on its legs (`on`) or flying, holding its height from the
## next step. Owner's machine only. No effect on a biped.
func set_landed(on: bool) -> void:
	if not hover_mode:
		return
	_landed = on
	_settle = on   # a spawn / redeploy point may stand above the floor (the entry bay's slots: ~2.6 m): settle onto it
	_was_grounded = on
	_hold_free = true
	_takeoff = false


func _capsule_shape() -> CapsuleShape3D:
	for c in get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is CapsuleShape3D:
			return (c as CollisionShape3D).shape as CapsuleShape3D
	return null


## One physics step of a hover body (step() calls it when hover_mode).
func _step_hover(delta: float) -> void:
	var u := up()
	up_direction = u
	var live := not shutdown
	var fly := can_fly()
	thrusting = false
	emergency = false
	_climbing = false
	_burn_throttle = 1.0
	# Heading: upright to the local floor, turned about local up (landed too).
	var f := forward() - u * forward().dot(u)
	if f.length_squared() < 1e-8:
		f = (ring.basis_at(global_position) if ring != null else Basis.IDENTITY) * Vector3.FORWARD
	f = f.normalized().rotated(u, -(turn_input if live else 0.0) * turn_rate * delta)
	global_basis = Basis(f.cross(u), u, -f)
	if _landed and fly and climb_input > 0.0:
		_landed = false   # lift off
		_hold_free = true
		_takeoff = true
	if _landed:
		# On its legs: pressed onto the floor, no translation. The floor gone from under it: it flies on (or falls).
		floor_snap_length = LANDED_SNAP
		velocity = -u * LANDED_PRESS
		if PerfProbe.on:
			var _ms0 := Time.get_ticks_usec()
			move_and_slide()
			PerfProbe.add("tf.move_and_slide", Time.get_ticks_usec() - _ms0)
		else:
			move_and_slide()
		velocity = Vector3.ZERO
		var reach := SETTLE_DROP if _settle else LANDED_SNAP
		_settle = false
		if not is_on_floor():
			var gap := _drop(global_position, reach)
			if gap < reach:
				move_and_collide(-u * (gap + 0.02))   # set down just above the floor (a placement, a small step): settle on it
			else:
				_landed = false   # the floor went away: it flies on (or falls)
				_hold_free = true
		_update_heat(delta)
		_check_landing(u)
		return
	floor_snap_length = 0.0
	var vs := velocity.dot(u)
	var flat := velocity - u * vs
	var push := Vector3.ZERO   # what the pilot asks for (the stuck guard)
	if fly:
		var mv := move_input if live else Vector2.ZERO
		var wish := f * mv.y + f.cross(u) * mv.x * strafe_scale
		if wish.length() > 1.0:
			wish = wish.normalized()
		push = wish + u * clampf(climb_input, -1.0, 1.0)
		var top := run_speed if running else walk_speed
		if wish.length_squared() > 1e-4:
			flat = flat.move_toward(wish * top, accel * delta)
		else:
			flat = flat.move_toward(Vector3.ZERO, (hover_drag * flat.length() + hover_brake) * delta)
		_climb_capped = false
		vs = move_toward(vs, _wanted_climb(u, flat, vs, wish * top), climb_accel * delta)
	else:
		# Fans stopped (shut down, a dead fan): it falls under gravity, its drift easing off.
		_hold_free = true
		flat = flat.move_toward(Vector3.ZERO, (hover_drag * flat.length() + hover_brake) * delta)
		vs -= gravity * delta
	velocity = flat + u * vs
	var p0 := global_position
	var vs0 := vs
	if PerfProbe.on:
		var _ms0 := Time.get_ticks_usec()
		move_and_slide()
		PerfProbe.add("tf.move_and_slide", Time.get_ticks_usec() - _ms0)
	else:
		move_and_slide()
	var moved := global_position - p0
	_reconcile(u, moved, delta)
	_unstick(u, vs0, moved, delta)
	_stuck_guard(u, push, global_position - p0, delta)
	velocity = velocity.limit_length(MAX_SPEED)
	# Touchdown on a walkable floor: falling (wherever it comes to rest), or descending / an impact in flight on its soles
	# (_soles_down: the floor met within SOLE_BAND of the feet: the legs, the chin; a fan or the hull deck on a roof edge
	# beside it does not land a flying body: it slides off or the pilot moves). Skimming a floor in flight does not land it.
	# Falling and wedged on edges it cannot stand on as a floor, the nudge spent (_unstick holds it at rest): it sits there.
	if (is_on_floor() and not fly) or (_soles_down(u) and (climb_input < 0.0 or vs0 < -safe_land_speed)) \
			or (not fly and _wedge_t >= WEDGE_TIME and _wedge_nudge >= WEDGE_NUDGE_MAX):
		_landed = true
		velocity = Vector3.ZERO
		_wedge_t = 0.0
		_wedge_nudge = 0.0
	_update_heat(delta)
	_check_landing(u)


## Hover: on a walkable floor this step, met within SOLE_BAND of the feet (the soles, the dangling legs, the chin): a
## floor under a fan or the hull deck alone (a roof edge beside it) is not a landing.
func _soles_down(u: Vector3) -> bool:
	if not is_on_floor():
		return false
	var floor_cos := cos(floor_max_angle)
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		if c.get_normal().dot(u) >= floor_cos and (c.get_position() - global_position).dot(u) <= SOLE_BAND:
			return true
	return false


## The vertical speed a flying hover body wants now: the pilot's climb / descend, else the height hold (see the header).
func _wanted_climb(u: Vector3, flat: Vector3, vs: float, wish: Vector3 = Vector3.ZERO) -> float:
	var room := headroom()
	var alt := _surface_alt(u, flat, room, wish)
	if absf(climb_input) > 0.01:
		_hold_free = true
		var want := clampf(climb_input, -1.0, 1.0) * climb_rate
		if want < 0.0 and alt < INF:
			want *= clampf(alt / LAND_EASE, LAND_SLOW, 1.0)   # a gentle touchdown
		elif want > 0.0 and room < HEADROOM_MAX:   # eases to a stop HEAD_MARGIN under the slab (no bump)
			var cap_v := sqrt(2.0 * climb_accel * HOLD_BRAKE * maxf(room - HEAD_MARGIN, 0.0))
			_climb_capped = cap_v < want
			want = minf(want, cap_v)
		return want
	var lvl := _level(global_position)
	# Feet levels under the slab above (open sky: none): HEAD_MARGIN under it, and the camera's room under it (the slab
	# taken at room over the body's top).
	var head := lvl + room - HEAD_MARGIN
	var cam := minf(lvl + room + _live_top() - cam_room, head)
	var surf_min := lvl - alt + hover_height if alt < INF else -INF   # hover_height over the surface under / ahead
	if _hold_free:
		_hold_free = false
		_hold = lvl + vs * absf(vs) / (2.0 * maxf(climb_accel, 0.1))   # where braking now stops it
		if _takeoff and _hold < surf_min:
			_hold = _floor_level(global_position) + hover_height   # a take-off released low: hover_height
		if room < HEADROOM_MAX:
			_hold = minf(_hold, cam)   # released under the slab: the camera's room is the set height
		_takeoff = false
	var target := maxf(_hold, surf_min)
	if room < HEADROOM_MAX:
		target = minf(target, maxf(cam, minf(surf_min, head)))   # the camera's room, unless an obstacle needs more
	var e := target - lvl
	if e > 0.0 and surf_min > _hold:
		# Rising over an obstacle: no gentle tail and braking at the full climb_accel at the last moment, so it is up
		# before the edge (only hover_height over the roof is aimed for, not its set height above it).
		return minf(climb_rate, sqrt(2.0 * climb_accel * e))
	return signf(e) * minf(climb_rate, minf(absf(e) * HOLD_GAIN, sqrt(2.0 * climb_accel * HOLD_BRAKE * absf(e))))


## Metres from the feet down to the highest surface the body has to clear, under the capsule's footprint here and along
## `flat` x hover_ahead (negative: a roof ahead above the feet); INF when none is within HOVER_PROBE. Only what is in the
## body's own way counts (W1.1, 2026-11-28; a door's lintel sticking out of the wall above the door used to catch the
## old look-ahead's last drop and lift the Wasp into the wall for good):
##  - the body's path: the capsule (at the probe's radius, its bottom BODY_LIFT over the feet) swept ahead at its own
##    level; the surfaces under that path (probes down from three points along it) are kept hover_height under;
##  - where that path is blocked (a building's face, a wall), the obstacle's top: swept ahead from as high as the deck
##    above allows (HOVER_LOOK_UP at most); if that high sweep gets past the face, one probe down just inside it finds
##    the top to clear. If the high sweep is blocked as soon (a wall up to the slab: a building's face that meets the
##    ceiling, the wall above a door), climbing cannot clear it: nothing is added, so a ledge on a wall it flies into
##    never sets the height (the pilot comes down to the opening; there is no automatic duck).
## `wish` (the wanted ground-plane velocity) stands in for `flat` when it is longer: pressed against a wall the body
## barely moves, but it still looks over the wall it is trying to cross.
func _surface_alt(u: Vector3, flat: Vector3, room: float, wish: Vector3 = Vector3.ZERO) -> float:
	if not PerfProbe.on:
		return _surface_alt_run(u, flat, room, wish)
	var t0 := Time.get_ticks_usec()
	var _ret := _surface_alt_run(u, flat, room, wish)
	PerfProbe.add("tf.surface_alt", Time.get_ticks_usec() - t0)
	return _ret


## (PerfProbe-timed by the wrapper above.)
func _surface_alt_run(u: Vector3, flat: Vector3, room: float, wish: Vector3 = Vector3.ZERO) -> float:
	var d := _drop(global_position, HOVER_PROBE)
	var best := d if d < HOVER_PROBE else INF
	var ahead := (wish if wish.length() > flat.length() else flat) * hover_ahead
	var probe := _landing_probe()
	var cap := _capsule_shape()
	if ahead.length() < 1.0 or probe == null or cap == null or not is_inside_tree():
		return best
	var dir := ahead.normalized()
	var free := _body_free(u, cap, probe.radius, ahead)
	for k: float in [1.0 / 3.0, 2.0 / 3.0, 1.0]:
		var dd := _drop(global_position + dir * free * k, HOVER_PROBE)
		if dd < HOVER_PROBE:
			best = minf(best, dd)
	if free >= ahead.length() - 1e-3:
		return best
	var lift := clampf(_live_top() + room - probe.radius - 0.3, probe.radius + 0.2, HOVER_LOOK_UP)
	# just inside the face the body meets (the shell's front may stand well ahead of the small capsule)
	var into := free + maxf(probe.radius, _reach_along(dir)) + 0.3
	if _cast(probe, global_position + u * lift, dir, into) < into - 1e-3:
		return best   # a wall up to the slab: climbing would not clear it
	var h0 := lift - probe.radius - 0.2   # _drop starts its sphere that far above `from`
	var dd := _drop(global_position + dir * into + u * h0, h0 + HOVER_PROBE)
	if dd < h0 + HOVER_PROBE:
		best = minf(best, dd - h0)
	return best


## How far the body's path is free along `ahead` (its length when free): the capsule at radius `r` (the probe's), from
## BODY_LIFT over the feet to just under the capsule's top, upright to local up, and every live body box (PATH_SHRINK
## smaller a side), swept at the body's own level.
func _body_free(u: Vector3, cap: CapsuleShape3D, r: float, ahead: Vector3) -> float:
	if not PerfProbe.on:
		return _body_free_run(u, cap, r, ahead)
	var t0 := Time.get_ticks_usec()
	var _ret := _body_free_run(u, cap, r, ahead)
	PerfProbe.add("tf.body_free", Time.get_ticks_usec() - t0)
	return _ret


## (PerfProbe-timed by the wrapper above.)
func _body_free_run(u: Vector3, cap: CapsuleShape3D, r: float, ahead: Vector3) -> float:
	var free := _capsule_free(u, cap, r, ahead)
	var space := get_world_3d().direct_space_state
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.motion = ahead
	sq.exclude = [get_rid()]
	sq.collision_mask = collision_mask
	for e: Array in _path:
		var cs := e[0] as CollisionShape3D
		sq.shape = e[1]
		sq.transform = global_transform * cs.transform
		var res := SafeCast.cast_motion(space, sq)
		if not res.is_empty() and float(res[0]) < 1.0:
			free = minf(free, float(res[0]) * ahead.length())
	return free


func _capsule_free(u: Vector3, cap: CapsuleShape3D, r: float, ahead: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var h := maxf(cap.height - (cap.radius - r) - BODY_LIFT, 2.0 * r + 0.01)
	if _body_probe == null:
		_body_probe = CapsuleShape3D.new()
	_body_probe.radius = r
	_body_probe.height = h
	var f := forward() - u * forward().dot(u)
	f = f.normalized() if f.length_squared() > 1e-8 else u.cross(Vector3.RIGHT).normalized()
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = _body_probe
	sq.transform = Transform3D(Basis(f.cross(u), u, -f), global_position + u * (BODY_LIFT + h * 0.5))
	sq.motion = ahead
	sq.exclude = [get_rid()]
	sq.collision_mask = collision_mask
	var res := SafeCast.cast_motion(space, sq)
	if res.is_empty() or float(res[0]) >= 1.0:
		return ahead.length()
	return float(res[0]) * ahead.length()


## Heat/s of a hover body's flight now (move_heat_rate): nothing landed, shut down or hovering in place; moving like a
## walker (walk_heat at walk_speed, lerping to run_heat at run_speed, with move input), climbing up to run_heat at
## climb_rate (with climb input); the larger of the two. Owner only (a puppet runs no step()).
func _hover_heat_rate() -> float:
	if puppet or _landed or not can_fly():
		return 0.0
	var climb := 0.0
	var vs := velocity.dot(up())
	if climb_input > 0.01 and vs > 0.0:
		climb = run_heat * clampf(vs / maxf(climb_rate, 0.01), 0.0, 1.0)
	var move := 0.0
	if move_input.length_squared() >= 1e-4:
		var v := ground_speed()
		if v <= walk_speed:
			move = walk_heat * v / maxf(walk_speed, 0.01)
		else:
			move = lerpf(walk_heat, run_heat, clampf((v - walk_speed) / maxf(run_speed - walk_speed, 0.01), 0.0, 1.0))
	return maxf(move, climb)
