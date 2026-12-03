extends TestCase
## W1.7 ("sometimes the doors opened before the enemies spawned so they still pop in"): the units of a group exist,
## dormant (EnemyBase.staged), at their hidden start BEFORE their door / hatch starts to open, on every source kind
## (MissionFlow.dispatch_order; docs/design/pacing-director.md "Every group exists before its door opens"). Headless,
## the real stack, orders made the way the director makes them (open_at = now + TELEGRAPH[kind]):
##   gate bay / lift car: created at the order inside the shut bay / car (door shut or in its own warn), still staged
##     until the door is passable, and the door's "opening" begins >= MARGIN s after the last unit was created;
##   shaft: created at the order inside the shaft opening under the upper floor, staged until open_at, then descends;
##   ramp: created at the order up the ramp OUT OF THE CREW'S SIGHT (a crew mech standing at the ramp's foot looking up
##     it: no ray from its eye reaches any unit), staged until open_at, then walks down;
##   connector units are created AT their start (never first at their goal spot: the "add" clients get carries it);
##   air door: the dropship is created dormant in a SHUT recess >= AIR_STAGE_LEAD s before the door's open_at.
## The net side (clients get every unit before the door opens) is tests/test_net_stage_lead.gd.

const DT := 1.0 / 60.0
const SEED := 1
const MARGIN := 0.3            ## s: the least a unit may exist before its door begins to open (rule 7's floor)
const UNITS := 4


func _init() -> void:
	timeout_sec = 600.0


func setup() -> void:
	var td: MissionScene = await _drive()
	var srcs := _sources(td)
	print("sources by kind: %s" % str(srcs))
	for kind: String in ["gate", "lift", "shaft", "ramp"]:
		if check(srcs.has(kind), "seed %d has a %s source to test" % [SEED, kind]):
			await _case(td, kind, srcs[kind])
	await _air(td)
	td.queue_free()
	await frames(3)
	finish()


func _drive() -> MissionScene:
	var td := (load(MissionScene.SCENE) as PackedScene).instantiate() as MissionScene
	td.city_mode = MissionScene.MODE_STACK
	td.seed_value = SEED
	add_child(td)
	await frames(6)
	td.drive_override = true
	td.mech.set_physics_process(false)
	td.rig.set_physics_process(false)
	td.combat.set_physics_process(false)
	td.mission.set_physics_process(false)
	for e in td.combat.squad.enemies:
		if is_instance_valid(e):
			e.ai_mode = "idle"
	return td


## One source per kind: {kind: [id, deck]} (gate / lift with an interior; ramp / shaft a connector can stage in).
func _sources(td: MissionScene) -> Dictionary:
	var mf := td.mission
	var out := {}
	for k in mf.plan.deck_count:
		for s: Dictionary in mf.plan.deck_sources(k):
			var id := str(s["id"])
			var kind := str(s["kind"])
			if out.has(kind):
				continue
			if kind == "gate" or kind == "lift":
				if not mf.source_bay(id).is_empty():
					out[kind] = [id, k]
			elif (kind == "ramp" or kind == "shaft") and mf._can_stage(id, k):
				out[kind] = [id, k]
	return out


func _step(td: MissionScene) -> void:
	var mw := td.stack.mission
	var mf := td.mission
	mw.advance_to(mw.now + DT)
	mf._clock = mw.now
	td.combat.world.advance(DT)
	mf._roll_due()
	mf.bays.tick(DT)
	td.combat.player_target.repair_all()


func _stand(td: MissionScene, p: Vector3) -> void:
	td.mech.global_position = p
	td.combat.player_target.global_position = p


func _case(td: MissionScene, kind: String, src: Array) -> void:
	var mf := td.mission
	var mw := td.stack.mission
	var sq: EnemySquad = td.combat.squad
	var sid := str(src[0])
	var k := int(src[1])
	var arr := SectionEncounters.arrival(td.stack.section, k)
	_stand(td, td.stack.from_deck_arc(k, float(arr["x"]), float(arr["s"]), 0.5))
	var foot := Vector3.ZERO
	if kind == "ramp":
		# The crew at the ramp's foot on this deck, so the old start (18 m up the ramp) is in plain view.
		var ca := sq.connector_arrival(mf.plan.source(sid), k)
		if check(not ca.is_empty(), "ramp %s: its arrival geometry" % sid):
			var pts: Array = ca["path"]
			var r := td.stack.deck_ring(k)
			var end_a := r.world_to_arc(pts[2] as Vector3)
			var lip_a := r.world_to_arc(pts[1] as Vector3)
			var back := (end_a - lip_a).normalized()
			var at := end_a + back * 30.0
			foot = r.arc_to_world(at.x, at.y, CityPlan.CURB_H)
			_stand(td, foot)
	await frames(1)
	td.combat.world.advance(DT)
	var wid := "w17_" + kind
	mf.director._groups.append(PacingDirector._record({"id": wid, "share": 0.0, "theme": "light", "units": UNITS,
		"source": sid}, k, "patrol"))
	var created := {}
	var on_spawn := func(e: EnemyBase) -> void:
		if e.wave == wid:
			created[e] = mw.now
	sq.enemy_spawned.connect(on_spawn)
	var tg: Dictionary = mf.director.options["telegraph"]
	var t_order := mw.now
	var open_at := t_order + float(tg.get(kind, PacingDirector.MIN_LEAD))
	var door_at_order := str(mw.source_state(sid)["state"])
	mf.dispatch_order({"wave": wid, "deck": k, "source": sid, "open_at": open_at, "max_units": UNITS, "reason": "test"}, t_order)
	sq.enemy_spawned.disconnect(on_spawn)
	var units: Array[EnemyBase] = []
	for e in sq.enemies:
		if is_instance_valid(e) and e.wave == wid:
			units.append(e)
	if not check(units.size() >= 1, "%s %s: the group was created at its order (%d units)" % [kind, sid, units.size()]):
		return
	var last_created := -INF
	for e: EnemyBase in units:
		last_created = maxf(last_created, float(created.get(e, INF)))
	check(last_created <= t_order + 0.001, "%s: every unit exists from the order (last %.2f, order %.2f)" % [kind, last_created, t_order])
	var all_staged := units.all(func(e: EnemyBase) -> bool: return e.staged)
	check(all_staged, "%s: every unit is dormant (staged) at creation" % kind)
	var door := kind == "gate" or kind == "lift"
	if door:
		check(door_at_order in ["shut", "warn"], "%s: its door was shut at the order (%s)" % [kind, door_at_order])
	# Where they start: shaft inside its opening, ramp out of the crew's sight.
	var r := td.stack.deck_ring(k)
	if kind == "shaft":
		var ca2 := sq.connector_arrival(mf.plan.source(sid), k)
		var top := float(ca2.get("h_up", 0.0)) - EnemySquad.SHAFT_UNDER
		for e: EnemyBase in units:
			var a := r.world_to_arc(e.global_position)
			near(float(a.z), top, 1.0, "shaft: %s starts inside the opening under the upper floor" % e.target_id)
	if kind == "ramp":
		var seen := 0
		for e: EnemyBase in units:
			if _seen_from(td, foot, e.global_position, r):
				seen += 1
				print("ramp: %s seen from the foot at %s" % [e.target_id, str(r.world_to_arc(e.global_position))])
		eq(seen, 0, "ramp: no unit's start is in the crew's sight (crew at the ramp's foot)")
		var ca3 := sq.connector_arrival(mf.plan.source(sid), k)
		var pts3: Array = ca3["path"]
		var up0 := r.world_to_arc(units[0].global_position).distance_to(r.world_to_arc(pts3[2] as Vector3))
		print("ramp: first rank starts %.0f m up the ramp (RAMP_UP_START %.0f)" % [up0, EnemySquad.RAMP_UP_START])
	# Run past the opening: dormant until the door begins to open (connectors: open_at), then they move.
	var opening_at := INF
	var early_wake := 0
	var moved := 0
	var start_pos := {}
	for e: EnemyBase in units:
		start_pos[e] = e.global_position
	while mw.now < open_at + MissionWorld.OPENING + 6.0:
		_step(td)
		var st := str(mw.source_state(sid)["state"])
		if door and st == "opening" and opening_at == INF:
			opening_at = mw.now
		var before := mw.now < (open_at if not door else minf(open_at, opening_at)) - 0.001
		for e: EnemyBase in units:
			if not is_instance_valid(e):
				continue
			if before and not e.staged:
				early_wake += 1
	for e: EnemyBase in units:
		if is_instance_valid(e) and not e.staged and e.global_position.distance_to(start_pos[e]) > 1.0:
			moved += 1
	eq(early_wake, 0, "%s: no unit wakes before its door / hatch opens" % kind)
	if door:
		if check(opening_at < INF, "%s: the door went through opening" % kind):
			check(opening_at - last_created >= MARGIN, "%s: the units existed %.2f s before the door began to open (>= %.1f)" % [
				kind, opening_at - last_created, MARGIN])
	else:
		check(open_at - last_created >= MARGIN, "%s: the units existed %.2f s before open_at (>= %.1f)" % [kind,
			open_at - last_created, MARGIN])
	check(moved >= 1, "%s: after the opening the group moves (%d of %d)" % [kind, moved, units.size()])
	for e: EnemyBase in units:
		if is_instance_valid(e):
			sq.withdraw(e, "test")


## A crew mech standing at `foot` (eye EnemySquad.CREW_EYE_H up) sees a unit at `p` (chest 2.5 m up): the ray reaches it.
func _seen_from(td: MissionScene, foot: Vector3, p: Vector3, r: RingFrame) -> bool:
	var eye := foot + r.up_at(foot) * EnemySquad.CREW_EYE_H
	var chest := p + r.up_at(p) * 2.5
	var d := eye.distance_to(chest)
	if d > EnemySquad.RAMP_SEEN_RANGE:
		return false
	var q := PhysicsRayQueryParameters3D.create(eye, chest)
	q.exclude = [td.mech.get_rid()]
	var h := td.combat.world.space().intersect_ray(q)
	return h.is_empty() or eye.distance_to(h["position"] as Vector3) >= d - 1.5


func _air(td: MissionScene) -> void:
	var mf := td.mission
	var mw := td.stack.mission
	var sq: EnemySquad = td.combat.squad
	var ds: EnemyDropDrone = null
	var k := -1
	for kk in mf.plan.deck_count:
		var arr := SectionEncounters.arrival(td.stack.section, kk)
		var p := td.stack.from_deck_arc(kk, float(arr["x"]), float(arr["s"]), 0.5)
		_stand(td, p)
		await frames(1)
		ds = sq.request_dropship(td.stack.from_deck_arc(kk, float(arr["x"]), float(arr["s"]), 1.0), kk)
		if ds != null:
			k = kk
			break
	if not check(ds != null, "air: a dropship is called in on some deck"):
		return
	var t0 := mw.now
	var air_in: Dictionary = ds.get("_air_in")
	var aid := str(air_in.get("id", ""))
	var st := mw.source_state(aid)
	check(ds.staged, "air: the ship is dormant in its recess at creation")
	check(str(st["state"]) in ["shut", "warn"], "air: its door is shut at creation (%s)" % str(st["state"]))
	var lead := float(st["open_at"]) - t0
	check(lead >= EnemyDropDrone.AIR_STAGE_LEAD - 0.01, "air: deck %d door %s opens %.2f s after the ship exists (>= %.1f)" % [
		k, aid, lead, EnemyDropDrone.AIR_STAGE_LEAD])
	sq.withdraw(ds, "test")
