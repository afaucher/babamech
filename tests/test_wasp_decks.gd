extends TestCase
const QUIET_SECTION := true   # TEST-ONLY QuietSectionFixture (docs/testing.md "Fixtures"): no director, no objectives
## A Wasp changes deck by flying (docs/design/wasp-hover.md section 1 "Between decks"; Wasp steps 4+6, item 4): scripted
## flight, no bot. For section seeds SEEDS, in the real stack (MissionScene stack mode, the pilot's chassis the Wasp
## through Session as the hangar sets it):
##  - every SHAFT: hovering over its opening on the upper deck it descends straight down through it and lands on the deck
##    below, then climbs straight back up through it onto the upper deck's level;
##  - every RAMP: from the flat before its top it flies forward down the slope onto the deck below (the pilot follows
##    the slope down with Ctrl: since W1.1 the hold keeps its height above the deck floor over the ramp's hole), turns
##    round and flies back up onto the upper deck (the rising slope ahead lifts the hold by itself).
## Every deck pair (k, k+1) has at least one connector the Wasp crossed both ways, so it can fly from the entry deck to
## every deck. Lifts are not flown (the car's doors are the walkers' way; a Wasp takes the shaft or ramp next to it).

const SEEDS := [1, 4]
const STEP_LIMIT := 1500         ## physics frames per leg (25 s at 60 Hz)


func _init() -> void:
	timeout_sec = 600.0


func setup() -> void:
	for s: int in SEEDS:
		await _seed(s)
	finish()


func _seed(seed_: int) -> void:
	var was := Session.chassis_id
	Session.chassis_id = "wasp"
	var td := (load(MissionScene.SCENE) as PackedScene).instantiate() as MissionScene
	td.city_mode = MissionScene.MODE_STACK
	td.seed_value = seed_
	add_child(td)
	await frames(4)
	Session.chassis_id = was
	if not check(td.mech != null and td.stack != null and td.stack.section != null, "seed %d: a stack drive" % seed_):
		td.queue_free()
		return
	td.drive_override = true
	td.combat.squad.clear_enemies()
	td.combat.enemies.clear()
	var m := td.mech
	eq(m.chassis_id, "wasp", "seed %d: the drive flies a Wasp" % seed_)
	var sec := td.stack.section
	var crossed := {}   # upper deck k -> [kinds] crossed both ways between k and k+1
	for ci in sec.connectors.size():
		var c: Dictionary = sec.connectors[ci]
		var kind := str(c["kind"])
		if kind == "lift" or bool(c.get("locked", false)):
			continue
		var k := int(c["from"])
		var ok := false
		if kind == "shaft":
			ok = await _shaft(td, ci, k, int(c["to"]), seed_)
		elif kind == "ramp":
			ok = await _ramp(td, ci, k, seed_)
		if ok:
			for kk in range(k, int(c["to"])):
				var arr: Array = crossed.get(kk, [])
				arr.append("%s %d" % [kind, ci])
				crossed[kk] = arr
	print("seed %d: crossed %s" % [seed_, str(crossed)])
	for k in sec.deck_count - 1:
		check(crossed.has(k), "seed %d: the Wasp flew between deck %d and deck %d both ways (%s)" % [seed_, k, k + 1, str(crossed.get(k, []))])
	td.queue_free()
	await frames(3)


func _place(td: MissionScene, at: Vector3, face: Vector3) -> void:
	var m := td.mech
	m.global_position = at
	var u := m.up()
	var f := (face - u * face.dot(u)).normalized()
	m.global_basis = Basis(f.cross(u), u, -f)
	m.velocity = Vector3.ZERO
	m.set_landed(false)
	m.heat = 0.0
	m.reset_physics_interpolation()
	MechSpawn.rig_of(m).gait.reset([])
	await get_tree().physics_frame


func _stop(m: MechController) -> void:
	m.climb_input = 0.0
	m.move_input = Vector2.ZERO


## Down a shaft from deck k to deck `to` and back up.
func _shaft(td: MissionScene, ci: int, k: int, to: int, seed_: int) -> bool:
	var m := td.mech
	var r := td.stack.section.connector_rect(ci, k)
	var c := r.get_center()
	await _place(td, td.stack.from_deck_arc(k, c.x, c.y, 4.0), td.stack.from_deck_arc(k, c.x, c.y + 10.0) - td.stack.from_deck_arc(k, c.x, c.y))
	m.climb_input = -1.0
	var n := 0
	while n < STEP_LIMIT and not (m.grounded() and td.stack.deck_at(m.global_position) == to):
		await get_tree().physics_frame
		m.heat = 0.0
		n += 1
	_stop(m)
	var down := td.stack.deck_at(m.global_position) == to and m.grounded()
	print("  seed %d shaft %d (%.0f x %.0f m): down %s at deck %d after %.1f s" % [seed_, ci, r.size.x, r.size.y, str(down), td.stack.deck_at(m.global_position), n / 60.0])
	if not check(down, "seed %d shaft %d: the Wasp descends through it onto deck %d" % [seed_, ci, to]):
		return false
	near(m.deck_height(), 0.0, 0.3, "seed %d shaft %d: landed, deck_height is measured from deck %d's floor (%.2f)" % [seed_, ci, to, m.deck_height()])
	m.climb_input = 1.0
	n = 0
	while n < STEP_LIMIT and td.stack.deck_at(m.global_position) != k:
		await get_tree().physics_frame
		m.heat = 0.0
		n += 1
	for i in 60:
		await get_tree().physics_frame
	_stop(m)
	var up := td.stack.deck_at(m.global_position) == k
	print("  seed %d shaft %d: back up %s (deck %d, %.1f s)" % [seed_, ci, str(up), td.stack.deck_at(m.global_position), n / 60.0])
	return check(up, "seed %d shaft %d: and climbs back up through it to deck %d" % [seed_, ci, k])


## Down a ramp from deck k to k + 1 and back up.
func _ramp(td: MissionScene, ci: int, k: int, seed_: int) -> bool:
	var m := td.mech
	var sec := td.stack.section
	var c: Dictionary = sec.connectors[ci]
	var x := (float(c["x0"]) + float(c["x1"])) * 0.5
	var s_top := float(c["run_top"]) * sec.radius_of(k)
	var s_foot := float(c["run_foot"]) * sec.radius_of(k + 1)
	var dn := signf(float(c["run_foot"]) - float(c["run_top"]))
	var a := td.stack.from_deck_arc(k, x, s_top - dn * 8.0, 3.0)
	var b := td.stack.from_deck_arc(k + 1, x, s_foot + dn * 14.0, 0.0)
	await _place(td, a, b - a)
	var ok_down := await _fly_to(td, k + 1, b, 18.0, true)
	print("  seed %d ramp %d: down %s (deck %d, %.1f m from the foot target)" % [seed_, ci, str(ok_down), td.stack.deck_at(m.global_position), m.global_position.distance_to(b)])
	if not check(ok_down, "seed %d ramp %d: the Wasp flies down it onto deck %d" % [seed_, ci, k + 1]):
		return false
	var back := td.stack.from_deck_arc(k, x, s_top - dn * 10.0, 0.0)
	await _place(td, m.global_position, back - m.global_position)
	var ok_up := await _fly_to(td, k, back, 18.0)
	print("  seed %d ramp %d: up %s (deck %d, %.1f m from the top target)" % [seed_, ci, str(ok_up), td.stack.deck_at(m.global_position), m.global_position.distance_to(back)])
	return check(ok_up, "seed %d ramp %d: and flies back up onto deck %d" % [seed_, ci, k])


## Fly forward (steering the heading toward `goal`) until on deck `k` within `near` m of goal (ground distance).
## `follow_down`: the pilot follows a descending ramp with Ctrl (the hold keeps its height above the deck floor and does
## not sink into the ramp's hole by itself since W1.1): it descends while more than hover_height + 1 m over the surface.
## Up a ramp nothing is needed: the rising surface ahead lifts the hold.
func _fly_to(td: MissionScene, k: int, goal: Vector3, near: float, follow_down: bool = false) -> bool:
	var m := td.mech
	var n := 0
	while n < STEP_LIMIT:
		var u := m.up()
		var to := goal - m.global_position
		var flat := to - u * to.dot(u)
		if td.stack.deck_at(m.global_position) == k and flat.length() < near:
			_stop(m)
			return true
		var f := m.forward() - u * m.forward().dot(u)
		var turn := f.normalized().signed_angle_to(flat.normalized(), u)
		m.turn_input = clampf(-turn * 3.0, -1.0, 1.0)
		m.move_input = Vector2(0, 1) if absf(turn) < 0.6 else Vector2.ZERO
		if follow_down:
			m.climb_input = -0.7 if m.altitude() > m.hover_height + 1.0 else 0.0
		await get_tree().physics_frame
		m.heat = 0.0
		n += 1
	_stop(m)
	m.turn_input = 0.0
	return false
