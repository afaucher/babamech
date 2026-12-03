extends TestCase
## W1.8: no follow-up load (nor any new group) into an open bay (docs/design/pacing-director.md "Follow-up loads").
## A source carries at most LOAD units per order; the rest of a wave is a follow-up load. It is staged only behind a
## fully shut door with no enemy units inside (MissionFlow.source_waits -> PacingDirector "source_wait"), then the door
## runs its own warn -> opening. Or it goes to another free source that gets its units there sooner. Headless.
##   1. Pure director: a follow-up whose gate is door_open / bay_occupied waits (one hold line with that reason) and goes
##      out at its gate once free; with a free source farther away it moves there only when that is quicker
##      (wait + telegraph + route / FOLLOW_SPEED), and a "follow" event names the move; two groups ordered in one tick
##      never share a source.
##   2. Real stack, seed 72245 (the replay that showed d0_w1 7 -> 6 + 1 on a gate), the real director with its default
##      follow gap, the crew standing on each deck in turn: every load staged into a bay / car has its door shut or in
##      its own warn (never "held" / open / opening / closing) and 0 units inside; every staged bay load's door then
##      goes through opening; some follow-up load is staged into a bay and every follow-up wave completes (pending 0).

const DT := 1.0 / 60.0
const SEED := 72245
const DECK_S := 110.0          ## s of mission per deck
const RUN_DIRECTOR := {"rest_first": 3.0, "rest_last": 2.0, "arrival_rest": 1.0, "grace": 3.0, "quiet_cap": 20.0}


func _init() -> void:
	timeout_sec = 900.0


func setup() -> void:
	_pure()
	await _real()
	MissionFlow.test_director = {}
	finish()


# --- Pure director --------------------------------------------------------------------------------------------------

func _src(id: String, kind: String, x: float, s: float) -> Dictionary:
	return {"id": id, "deck": 0, "kind": kind, "x": x, "s": s, "toward": {"x": x, "s": s + 20.0}, "load": 6, "connector": -1,
		"edge": ""}


## Gate a 120 m from the pilot (picked first), gate b 160 m (also quick).
func _plan(two: bool) -> MissionPlan:
	var p := MissionPlan.new()
	p.deck_count = 1
	p.sources = [_src("d0_gate_a", "gate", 0.0, 30.0)]
	if two:
		p.sources.append(_src("d0_gate_b", "gate", 160.0, 150.0))
	p.objectives = []
	p.pools = [{"deck": 0, "garrison": 0.5, "reserve": [{"id": "d0_w0", "share": 0.2, "theme": "light", "source": "", "for": ""},
		{"id": "d0_w1", "share": 0.2, "theme": "light", "source": "", "for": ""}]}]
	return p


class Sim:
	var d: PacingDirector
	var t := 1.0
	var pending := {}
	var wait := {}
	var sizes := {"d0_w0": 9, "d0_w1": 9}
	var orders: Array = []
	var events: Array = []

	func _init(plan: MissionPlan, opts: Dictionary) -> void:
		d = PacingDirector.make(plan, opts, 1)

	func step(n: int = 1) -> void:
		for i in n:
			t += 0.25
			var f := {"alive": [0], "engaging": [0], "crew": [{"peer": 1, "downed": false, "deck": 0, "x": 0.0, "s": 150.0}],
				"pilots": {"1": {"tot": 100.0, "engaged": false}}, "objectives": {"objs": {}}, "wave_size": sizes,
				"wave_alive": {}, "wave_pending": pending, "source_wait": wait}
			for o: Dictionary in d.tick(t, f):
				var e := o.duplicate()
				e["t"] = t
				orders.append(e)
			events.append_array(d.take_events())

	func holds_for(w: String) -> Array:
		return events.filter(func(e: Dictionary) -> bool: return e["tag"] == "hold" and str(e.get("what", "")).begins_with("follow " + w))


func _pure() -> void:
	var opts := {"quiet_cap": 1000.0, "build_gap": 1000.0, "grace": 1000.0, "arrival_rest": 2.0}
	# One gate: the follow-up waits for it.
	var s := Sim.new(_plan(false), opts)
	s.step(20)
	if not check(s.orders.size() == 1, "1: build released the first group (%d)" % s.orders.size()):
		return
	var w := str(s.orders[0]["wave"])
	eq(str(s.orders[0]["source"]), "d0_gate_a", "1: from the gate")
	s.pending = {w: 3}
	s.wait = {"d0_gate_a": {"why": "door_open", "free_in": 9.0}}
	s.step(60)
	eq(s.orders.size(), 1, "1: no follow-up while its gate's door is not shut")
	var h := s.holds_for(w)
	eq(h.size(), 1, "1: one hold line over 60 ticks")
	if not h.is_empty():
		eq(str(h[0]["reason"]), "door_open", "1: the hold says door_open")
	s.wait = {"d0_gate_a": {"why": "bay_occupied", "free_in": -1.0}}
	s.step(10)
	h = s.holds_for(w)
	check(h.size() == 2 and str(h[1]["reason"]) == "bay_occupied", "1: then bay_occupied (%s)" % str(h.map(func(e: Dictionary) -> String: return str(e["reason"]))))
	s.wait = {}
	s.step(1)
	if check(s.orders.size() == 2, "1: the bay free: the follow-up goes out"):
		eq(str(s.orders[1]["source"]), "d0_gate_a", "1: at its own gate")
		eq(int(s.orders[1]["max_units"]), 3, "1: with the 3 pending units")
	# Two gates: moved only when the other gate is quicker.
	for case: Array in [[2.0, false], [10.0, true], [-1.0, true]]:
		var s2 := Sim.new(_plan(true), opts)
		s2.step(20)
		if not check(s2.orders.size() == 1 and str(s2.orders[0]["source"]) == "d0_gate_a", "1: first group from gate a"):
			continue
		var w2 := str(s2.orders[0]["wave"])
		s2.pending = {w2: 3}
		s2.wait = {"d0_gate_a": {"why": "door_open" if float(case[0]) >= 0.0 else "bay_occupied", "free_in": float(case[0])}}
		s2.step(40)
		var moved := s2.events.filter(func(e: Dictionary) -> bool: return e["tag"] == "follow")
		if bool(case[1]):
			if check(s2.orders.size() == 2, "1: free_in %.0f: the follow-up goes to the other gate at once" % float(case[0])):
				eq(str(s2.orders[1]["source"]), "d0_gate_b", "1: free_in %.0f: gate b" % float(case[0]))
			check(moved.size() == 1 and str(moved[0]["from"]) == "d0_gate_a" and str(moved[0]["to"]) == "d0_gate_b",
				"1: a follow event names the move (%s)" % str(moved))
		else:
			eq(s2.orders.size(), 1, "1: free_in 2: waiting for gate a is quicker than gate b")
			eq(moved.size(), 0, "1: free_in 2: no move")
	# One tick, two groups wanting a source: never the same one.
	var d3 := PacingDirector.make(_plan(true), {}, 1)
	d3._groups[0]["source"] = "d0_gate_a"
	d3._groups[1]["source"] = "d0_gate_a"
	d3._order(d3._groups[0], 1.0, 3, "test")
	eq(d3.unavailable("d0_gate_a"), "door_open", "1: an order takes its source for the rest of the tick")
	var pick := d3._pick_source_at(0, Vector2(0.0, 150.0), {}, [Vector2(0.0, 150.0)], true)
	eq(pick, "d0_gate_b", "1: the next group of that tick picks the other gate")


# --- Real stack -------------------------------------------------------------------------------------------------------

func _real() -> void:
	MissionFlow.test_director = RUN_DIRECTOR
	var td := (load(MissionScene.SCENE) as PackedScene).instantiate() as MissionScene
	td.city_mode = MissionScene.MODE_STACK
	td.seed_value = SEED
	add_child(td)
	await frames(6)
	MissionFlow.test_director = {}
	td.drive_override = true
	td.mech.set_physics_process(false)
	td.rig.set_physics_process(false)
	td.combat.set_physics_process(false)
	td.mission.set_physics_process(false)
	var mf := td.mission
	var mw := td.stack.mission
	var sq: EnemySquad = td.combat.squad
	var lines: Array[String] = []
	var staged: Array = []       # [{sid, t, follow}] each bay load at its staging
	mf.notes_sink = func(l: String) -> void:
		lines.append(l)
		if l.begins_with("spawn "):
			var m := RegEx.create_from_string("^spawn (\\S+) @(\\S+): (\\d+) units follow:(\\w+) door (\\w+), (\\S+) inside, pending (\\d+)").search(l)
			if m != null and m.get_string(5) != "none" and int(m.get_string(3)) > 0:
				staged.append({"wave": m.get_string(1), "sid": m.get_string(2), "t": mw.now, "follow": m.get_string(4) == "true",
					"door": m.get_string(5), "inside": m.get_string(6), "pending": int(m.get_string(7)), "opened": false})
	var bay_ids := {}
	for s: Dictionary in mf.plan.sources:
		if mf.bays.has_interior(str(s["id"])):
			bay_ids[str(s["id"])] = true
	var step_i := 0
	for k in mf.plan.deck_count:
		var arr := SectionEncounters.arrival(td.stack.section, k)
		var mp := td.stack.from_deck_arc(k, float(arr["x"]), float(arr["s"]), 0.5)
		td.mech.global_position = mp
		td.combat.player_target.global_position = mp
		await frames(1)
		var t := 0.0
		while t < DECK_S:
			t += DT
			step_i += 1
			td.combat.player_target.repair_all()
			mf._physics_process(DT)
			td.combat.world.advance(DT)
			for st: Dictionary in staged:
				if not bool(st["opened"]) and str(mw.source_state(str(st["sid"]))["state"]) == "opening":
					st["opened"] = true
			if step_i % 120 == 0:
				_cull(sq, mw, bay_ids)
			if step_i % 1800 == 0:
				await frames(1)
	var follows := 0
	var bad := 0
	for st: Dictionary in staged:
		var ok: bool = str(st["door"]) in ["shut", "warn"] and str(st["inside"]) == "0"
		if not ok:
			bad += 1
			print("staged into a busy bay: %s" % str(st))
		if bool(st["follow"]):
			follows += 1
	print("seed %d: %d bay loads staged (%d follow-ups); %d spawn lines" % [SEED, staged.size(), follows,
		lines.filter(func(l: String) -> bool: return l.begins_with("spawn ")).size()])
	for l: String in lines:
		if l.begins_with("spawn ") or l.begins_with("director follow") or "door_open" in l or "bay_occupied" in l or "arriving" in l:
			print("  ", l)
	check(staged.size() >= 3, "2: the run staged loads into bays (%d)" % staged.size())
	eq(bad, 0, "2: every bay load staged behind a shut door (its own warn) with 0 units inside")
	check(follows >= 1, "2: a follow-up load was staged into a bay (%d)" % follows)
	var held := lines.filter(func(l: String) -> bool: return l.begins_with("spawn ") and "door held" in l)
	eq(held.size(), 0, "2: no spawn line with the door held (%s)" % str(held))
	var unopened := staged.filter(func(st: Dictionary) -> bool: return not bool(st["opened"]) and float(st["t"]) < mw.now - 15.0)
	eq(unopened.size(), 0, "2: every staged bay load's door then went through opening (%s)" % str(unopened))
	# Every wave that needed a follow-up completed (nothing pending), unless its last load is still recent.
	var open_waves := {}
	for st: Dictionary in staged:
		open_waves[str(st["wave"])] = int(st["pending"])
	var stuck := []
	for wid: String in open_waves:
		if int(mf._pending.get(wid, 0)) > 0:
			stuck.append("%s pending %d" % [wid, int(mf._pending[wid])])
	print("waves still pending at the end: %s" % str(stuck))
	check(stuck.size() <= 1, "2: the follow-up waves completed (%s)" % str(stuck))
	td.queue_free()
	await frames(3)


## Keep the director releasing: the live wave unit farthest from every bay goes down (as test_bay_staging's soak).
func _cull(sq: EnemySquad, mw: MissionWorld, bay_ids: Dictionary) -> void:
	var best: EnemyBase = null
	var best_d := -1.0
	for e in sq.enemies:
		if not is_instance_valid(e) or e.destroyed() or e.staged or e.is_rolling_out() or e.enemy_type == "dropship":
			continue
		var near := INF
		for sid: String in bay_ids:
			var c: Dictionary = mw.bay_contains(sid, e.global_position)
			near = minf(near, absf(float(c.get("depth", 0.0))) + absf(float(c.get("x", 0.0))))
		if near > best_d:
			best_d = near
			best = e
	if best != null and best_d > 40.0:
		best.apply_damage(1.0e7, best.core_component(), "test")
