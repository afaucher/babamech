extends TestCase
## The round's notes (W1.4, MissionFlow "THE ROUND'S NOTES", PacingDirector HOLD REASONS). Headless.
##   a. A forced hold writes one hold line per change of reason, not one per tick (pure director: rest -> build_gap ->
##      engage_ceiling -> build_gap; a follow-up load held by a busy source: one line, then the load goes out). The real
##      stack: between two cap hunts at most one deck hold line per reason.
##   b. A cap hunt writes a hunt line with the count it sent, 0 included (real stack, garrison dead, deck_cap 0: the cap's
##      patrol has no room -> "why no_cap_room"; pure: patrols 0 -> no_patrol_left).
##   c. A group larger than its gate's LOAD writes two spawn lines; the second, ordered once the first load's door has shut
##      again with nobody inside (W1.8: MissionFlow.source_waits is empty for it by then), is follow:true with the door
##      shut / warning and 0 inside.
##   d. A dropship's drop writes its troop count; one shot down before its drop writes "killed before drop".
##   e. Logging changes nothing: the same orders (times, units) and spawns with the notes on and off (pure director over a
##      scripted run with every hold branch; the real stack over a fixed-seed run).

const DT := 1.0 / 30.0
const SEED := 1
const RUN_S := 100.0            ## s of mission in each real on / off run
const RUN_DIRECTOR := {"rest_first": 3.0, "rest_last": 2.0, "arrival_rest": 1.0, "grace": 3.0, "follow_gap": 0.5,
	"quiet_cap": 30.0}
const HUNT_DIRECTOR := {"deck_cap": 0, "quiet_cap": 6.0, "arrival_rest": 1.0}


func _init() -> void:
	timeout_sec = 600.0


func setup() -> void:
	_pure_holds()
	_pure_hunts()
	_pure_same()
	await _spawns_and_drops()
	await _real_hunts()
	await _real_same()
	MissionFlow.test_director = {}
	finish()


# --- Pure director --------------------------------------------------------------------------------------------------

## One deck: a gate 150 m and a ramp 300 m from the pilot; two free reserve groups.
func _plan() -> MissionPlan:
	var p := MissionPlan.new()
	p.deck_count = 1
	p.sources = [_src("d0_gate_a", "gate", 0.0, 0.0), _src("d0_ramp_1", "ramp", 300.0, 150.0)]
	p.objectives = []
	p.pools = [{"deck": 0, "garrison": 0.5, "reserve": [{"id": "d0_w0", "share": 0.2, "theme": "light", "source": "", "for": ""},
		{"id": "d0_w1", "share": 0.2, "theme": "light", "source": "", "for": ""}]}]
	return p


func _src(id: String, kind: String, x: float, s: float) -> Dictionary:
	return {"id": id, "deck": 0, "kind": kind, "x": x, "s": s, "toward": {"x": x, "s": s + 20.0}, "load": 6, "connector": -1,
		"edge": ""}


class Sim:
	var d: PacingDirector
	var t := 1.0
	var engaged := false
	var engaging := 0
	var alive := 0
	var pending := {}
	var busy := {}
	var wave_alive := {}
	var sizes := {"d0_w0": 4, "d0_w1": 4}
	var orders: Array = []
	var events: Array = []

	func _init(plan: MissionPlan, opts: Dictionary, explain: bool) -> void:
		d = PacingDirector.make(plan, opts, 1)
		d.explain = explain

	func step(n: int = 1) -> void:
		for i in n:
			t += 0.25
			var f := {"alive": [alive], "engaging": [engaging], "crew": [{"peer": 1, "downed": false, "deck": 0, "x": 0.0,
				"s": 150.0}], "pilots": {"1": {"tot": 100.0, "engaged": engaged}}, "objectives": {"objs": {}},
				"wave_size": sizes, "wave_alive": wave_alive, "wave_pending": pending, "busy_sources": busy}
			for o: Dictionary in d.tick(t, f):
				var e := o.duplicate()
				e["t"] = t
				orders.append(e)
			events.append_array(d.take_events())

	func holds(group: bool = false) -> Array:
		return events.filter(func(e: Dictionary) -> bool: return e["tag"] == "hold" and e.has("what") == group)

	func reasons(group: bool = false) -> Array:
		var out := []
		for e: Dictionary in holds(group):
			out.append(str(e["reason"]))
		return out


func _pure_holds() -> void:
	var s := Sim.new(_plan(), {"quiet_cap": 1000.0, "build_gap": 1000.0, "grace": 1000.0, "arrival_rest": 10.0}, true)
	s.step(20)
	eq(s.reasons(), ["rest"], "a: 20 ticks of arrival rest write one hold line")
	s.step(30)
	eq(s.orders.size(), 1, "a: build released the first group")
	eq(s.reasons(), ["rest", "build_gap"], "a: then the build gap holds: one line")
	s.engaging = 10
	s.step(40)
	eq(s.reasons(), ["rest", "build_gap", "engage_ceiling"], "a: 40 ticks at the engage ceiling write one line")
	s.engaging = 0
	s.step(40)
	eq(s.reasons(), ["rest", "build_gap", "engage_ceiling", "build_gap"], "a: back under the ceiling: one build_gap line")
	var h: Dictionary = s.holds().back()
	check(h.has("quiet") and h.has("room") and h.has("free") and h.has("patrols") and h.has("cap_in") and h.has("eng_ago"),
		"a: a hold carries its numbers (%s)" % str(h))
	eq(int(h["free"]), 1, "a: one free group left")
	# A follow-up load (3 units pending) whose source has a pilot in its bay: one line, then it goes out once the bay is free.
	var first: Dictionary = s.orders[0]
	s.pending = {str(first["wave"]): 3}
	s.busy = {str(first["source"]): true}
	s.step(40)
	eq(s.reasons(true), ["source_busy"], "a: a follow-up held by a busy source writes one line over 40 ticks")
	check(str(s.holds(true)[0]["what"]).begins_with("follow %s @%s pending 3" % [first["wave"], first["source"]]),
		"a: it names the load (%s)" % str(s.holds(true)[0]["what"]))
	var n0 := s.orders.size()
	s.busy = {}
	s.step(2)
	eq(s.orders.size(), n0 + 1, "a: with the bay free the follow-up goes out")
	if s.orders.size() > n0:
		eq(int(s.orders[n0]["max_units"]), 3, "a: the follow-up carries the 3 pending units")


func _pure_hunts() -> void:
	var s := Sim.new(_plan(), {"deck_cap": 0, "quiet_cap": 6.0, "arrival_rest": 1.0}, true)
	s.step(60)
	var hunts := s.events.filter(func(e: Dictionary) -> bool: return e["tag"] == "hunt")
	check(hunts.size() >= 2, "b: no room under the deck cap: the cap hunts (%d)" % hunts.size())
	for e: Dictionary in hunts:
		eq(str(e.get("reason", "")), "no_cap_room", "b: the hunt says why: the cap's patrol has no room")
	eq(s.orders.size(), 0, "b: nothing is ordered with deck_cap 0")
	var s2 := Sim.new(_plan(), {"deck_cap": 0, "quiet_cap": 6.0, "arrival_rest": 1.0, "patrols": 0}, true)
	s2.step(30)
	var h2 := s2.events.filter(func(e: Dictionary) -> bool: return e["tag"] == "hunt")
	check(not h2.is_empty() and str(h2[0].get("reason", "")) == "no_patrol_left",
		"b: no patrol allowance: why no_patrol_left (%s)" % (str(h2[0]) if not h2.is_empty() else "none"))
	var off := Sim.new(_plan(), {"deck_cap": 0, "quiet_cap": 6.0, "arrival_rest": 1.0}, false)
	off.step(60)
	check(off.holds().is_empty() and off.holds(true).is_empty(), "explain off: no hold events")


## e (pure): a scripted run through rest, builds, the cap (patrols, hunts), the caps' room, a busy follow-up and the
## engage ceiling gives the same orders and the same hunts with explain on and off.
func _pure_same() -> void:
	var runs := []
	for explain: bool in [true, false]:
		var s := Sim.new(_plan(), {"deck_cap": 6, "quiet_cap": 20.0, "arrival_rest": 2.0, "grace": 3.0, "build_gap": 8.0}, explain)
		for i in 900:
			s.engaged = (i / 80) % 3 == 1
			s.engaging = 8 if (i / 50) % 5 == 3 else 0
			s.alive = (i / 30) % 7
			if i % 60 == 0:
				for o: Dictionary in s.orders:
					s.wave_alive[o["wave"]] = {"alive": 0, "total": 4}
			if i == 200 and not s.orders.is_empty():
				s.pending = {str(s.orders[0]["wave"]): 2}
				s.busy = {str(s.orders[0]["source"]): true}
			if i == 320:
				s.busy = {}
			if i == 400:
				s.pending = {}
			s.step()
		runs.append({"orders": JSON.stringify(s.orders), "state": JSON.stringify(s.d.state()),
			"n": s.orders.size(), "holds": s.holds().size() + s.holds(true).size(),
			"ev": JSON.stringify(s.events.filter(func(e: Dictionary) -> bool: return e["tag"] != "hold").map(
				func(e: Dictionary) -> Array: return [e["tag"], int(e["deck"]), str(e.get("wave", "")), str(e.get("reason", "")) if e["tag"] != "hunt" else ""]))})
	print("pure on/off: %d orders, %d hold lines with explain on" % [runs[0]["n"], runs[0]["holds"]])
	check(int(runs[0]["n"]) >= 4, "e: the scripted run orders groups (%d)" % int(runs[0]["n"]))
	check(int(runs[0]["holds"]) > 0 and int(runs[1]["holds"]) == 0, "e: holds only with explain on")
	eq(runs[0]["orders"], runs[1]["orders"], "e (pure): the same orders with explain on and off")
	eq(runs[0]["ev"], runs[1]["ev"], "e (pure): the same releases / pace / hunts with explain on and off")
	eq(runs[0]["state"], runs[1]["state"], "e (pure): the same broadcast state")


# --- Real stack -------------------------------------------------------------------------------------------------------

func _drive(director: Dictionary) -> MissionScene:
	MissionFlow.test_director = director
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
	return td


func _kill_all(td: MissionScene, waves_only: bool = false) -> void:
	for e in td.combat.squad.enemies.duplicate():
		if is_instance_valid(e) and not e.destroyed() and not e.staged and (not waves_only or e.wave != ""):
			e.apply_damage(1.0e7, e.core_component(), "test")


func _stand(td: MissionScene, k: int) -> void:
	var arr := SectionEncounters.arrival(td.stack.section, k)
	var mp := td.stack.from_deck_arc(k, float(arr["x"]), float(arr["s"]), 0.5)
	td.mech.global_position = mp
	td.combat.player_target.global_position = mp


## c + d on one drive (the director never ticks here: only the bay machinery and the squad).
func _spawns_and_drops() -> void:
	var td: MissionScene = await _drive({})
	var mf := td.mission
	var mw := td.stack.mission
	var sq: EnemySquad = td.combat.squad
	var lines: Array[String] = []
	mf.notes_sink = func(s: String) -> void: lines.append(s)
	# d. A dropship's drop, then one shot down before its drop.
	mf._wire_notes()
	var ds: EnemyDropDrone = null
	var k := -1
	for kk in mf.plan.deck_count:
		var arr := SectionEncounters.arrival(td.stack.section, kk)
		ds = sq.request_dropship(td.stack.from_deck_arc(kk, float(arr["x"]), float(arr["s"]), 1.0), kk)
		if ds != null:
			k = kk
			break
	if check(ds != null, "d: a dropship is called in on some deck"):
		var got := [-1]
		ds.troops_deployed.connect(func(_d: EnemyDropDrone, ts: Array) -> void: got[0] = ts.size())
		ds._deploy_carried_squad()
		var want := "dropship %s deck %d deployed %d (" % [ds.target_id, k, got[0]]
		var dl := lines.filter(func(l: String) -> bool: return l.begins_with("dropship "))
		print("d: %s" % str(dl))
		check(got[0] > 0 and dl.size() == 1 and str(dl[0]).begins_with(want), "d: the drop writes its troop count (%s)" % str(dl))
		sq.remove_enemy(ds)
		ds.queue_free()
		sq._deck_drops.clear()
		var arr2 := SectionEncounters.arrival(td.stack.section, k)
		var ds2 := sq.request_dropship(td.stack.from_deck_arc(k, float(arr2["x"]), float(arr2["s"]), 1.0), k)
		if check(ds2 != null, "d: a second dropship"):
			var id2 := ds2.target_id
			ds2.staged = false
			ds2.apply_damage(1.0e7, ds2.core_component(), "test")
			for i in 3:
				td.combat.world.advance(DT)
			var kl := lines.filter(func(l: String) -> bool: return l.begins_with("dropship %s" % id2))
			print("d: %s" % str(kl))
			check(kl.size() == 1 and str(kl[0]) == "dropship %s killed before drop (deck %d)" % [id2, k],
				"d: shot down carrying troops writes killed before drop (%s)" % str(kl))
	# c. A 9-unit group from a gate (LOAD 6): two spawn lines, the second follow:true with the door held.
	var sid := ""
	var kc := -1
	for kk in mf.plan.deck_count:
		for s: Dictionary in mf.plan.deck_sources(kk):
			if str(s["kind"]) == "gate" and not mf.source_bay(str(s["id"])).is_empty():
				sid = str(s["id"])
				kc = kk
				break
		if sid != "":
			break
	if not check(sid != "", "c: a gate with a staging bay"):
		td.queue_free()
		await frames(3)
		return
	var bay := mf.source_bay(sid)
	var want_pt: Vector2 = (bay["door"] as Vector2) + (bay["out"] as Vector2) * 110.0
	var mp := td.stack.from_deck_arc(kc, want_pt.x, want_pt.y, 0.5)
	td.mech.global_position = mp
	td.combat.player_target.global_position = mp
	var wid := "note_big"
	mf.director._groups.append(PacingDirector._record({"id": wid, "share": 0.0, "theme": "light", "units": 9, "source": sid},
		kc, "patrol"))
	_dispatch(mf, {"wave": wid, "deck": kc, "source": sid, "open_at": mw.now + 2.0, "max_units": 9, "reason": "test"}, mw.now)
	var sl := lines.filter(func(l: String) -> bool: return l.begins_with("spawn %s " % wid))
	print("c: %s" % str(sl))
	if not check(sl.size() == 1, "c: the first load writes one spawn line (%s)" % str(sl)):
		td.queue_free()
		await frames(3)
		return
	var re := RegEx.create_from_string("^spawn %s @%s: (\\d+) units follow:(\\w+) door (\\w+), (\\S+) inside, pending (\\d+), limit (\\w+)" % [wid, sid])
	var m1 := re.search(str(sl[0]))
	if check(m1 != null, "c: the spawn line's format (%s)" % str(sl[0])):
		eq(m1.get_string(2), "false", "c: the first load is not a follow-up")
		check(m1.get_string(3) in ["shut", "warn"], "c: its door is shut / warning at the order (%s)" % m1.get_string(3))
		eq(int(m1.get_string(1)) + int(m1.get_string(5)), 9, "c: spawned + pending = the group's 9")
		check(m1.get_string(6) in ["load", "bay"], "c: limited by the gate's LOAD (or the bay) (%s)" % m1.get_string(6))
	var pend := int(m1.get_string(5)) if m1 != null else 3
	# The door opens, the load rolls out (held open ROLL_OUT_HOLD s); FOLLOW_GAP s after it opened the bay is not free yet
	# (W1.8: door_open / bay_occupied), and it is free once the door has shut with the load out: then the rest is ordered.
	var t_end := mw.now + 2.0 + PacingDirector.FOLLOW_GAP
	var free_at := -1.0
	var waited := {}
	while mw.now < t_end or (free_at < 0.0 and mw.now < t_end + 60.0):
		mw.advance_to(mw.now + DT)
		mf._clock = mw.now
		td.combat.world.advance(DT)
		mf._roll_due()
		mf.bays.tick(DT)
		var sw := mf.source_waits()
		if sw.has(sid):
			waited[str(sw[sid]["why"])] = true
		elif mw.now >= t_end:
			free_at = mw.now
	print("c: waited %s, the bay free at +%.1f s" % [str(waited.keys()), free_at - (t_end - PacingDirector.FOLLOW_GAP)])
	check(waited.has("door_open") or waited.has("bay_occupied"), "c: the bay is not free while its load rolls out (%s)" % str(waited))
	check(free_at > 0.0, "c: the bay is free again once its door shut with the load out")
	eq(str(mw.source_state(sid)["state"]), "shut", "c: free means shut")
	_dispatch(mf, {"wave": wid, "deck": kc, "source": sid, "open_at": mw.now + 2.0, "max_units": pend, "reason": "test"}, mw.now)
	sl = lines.filter(func(l: String) -> bool: return l.begins_with("spawn %s " % wid))
	print("c: %s" % str(sl))
	if check(sl.size() == 2, "c: the follow-up load writes a second spawn line"):
		var m2 := re.search(str(sl[1]))
		if check(m2 != null, "c: the second line's format (%s)" % str(sl[1])):
			eq(m2.get_string(2), "true", "c: the second load is follow:true")
			check(m2.get_string(3) in ["shut", "warn"], "c: staged behind the shut door (its own warn) (%s)" % m2.get_string(3))
			eq(m2.get_string(4), "0", "c: nothing inside the bay at the follow-up's staging")
	td.queue_free()
	await frames(3)


## An order as MissionFlow._evaluate_plan handles one from the director (gate with a bay: staged at once).
func _dispatch(mf: MissionFlow, o: Dictionary, t: float) -> void:
	o["order_t"] = t
	mf._open(o)
	mf._spawn_wave(o)
	mf._rollouts.append({"wave": str(o["wave"]), "source": str(o["source"]), "open_at": float(o["open_at"])})


## b (and a, real): garrison dead, deck_cap 0: the cap hunts every QUIET_CAP s and sends nobody.
func _real_hunts() -> void:
	var td: MissionScene = await _drive(HUNT_DIRECTOR)
	var mf := td.mission
	var lines: Array[String] = []
	mf.notes_sink = func(s: String) -> void: lines.append(s)
	_kill_all(td)
	td.combat.world.advance(DT)
	_stand(td, 0)
	await frames(1)
	var t := 0.0
	while t < 25.0:
		t += DT
		td.combat.player_target.repair_all()
		mf._physics_process(DT)
		td.combat.world.advance(DT)
	var hunts := lines.filter(func(l: String) -> bool: return l.begins_with("director hunt d0:"))
	var mine := lines.filter(func(l: String) -> bool: return l.begins_with("director "))
	print("b: %d director lines, e.g.\n  %s" % [mine.size(), "\n  ".join(PackedStringArray(mine.slice(0, 6)))])
	check(hunts.size() >= 3, "b: the cap hunted every 6 s (%d)" % hunts.size())
	for l: String in hunts:
		check(l.begins_with("director hunt d0: sent 0 (garrison) why no_cap_room state "), "b: the hunt line sends 0 and says why (%s)" % l)
	# a (real): between hunts, a deck hold line only when its reason changes.
	var last := ""
	var dup := 0
	var holds := 0
	for l: String in mine:
		if l.begins_with("director hunt"):
			last = ""
			continue
		if not l.begins_with("director hold d0: ") or " follow " in l or " objective " in l:
			continue
		holds += 1
		var reason := l.get_slice(" ", 3)
		if reason == last:
			dup += 1
		last = reason
	check(holds >= 1 and holds <= hunts.size() * 2 + 2, "a: hold lines once per reason, not per tick (%d over %d evaluations)" % [
		holds, mf.evaluations])
	eq(dup, 0, "a: no hold line repeats its reason without a change in between")
	td.queue_free()
	await frames(3)


## e (real): one fixed-seed run with the notes on and one off: the same orders (relative times, units) and spawns.
func _real_same() -> void:
	var runs := []
	for on: bool in [true, false]:
		var td: MissionScene = await _drive(RUN_DIRECTOR)
		var mf := td.mission
		var sq: EnemySquad = td.combat.squad
		var lines: Array[String] = []
		mf.notes_sink = func(s: String) -> void: lines.append(s)
		mf.set_notes(on)
		_kill_all(td)
		td.combat.world.advance(DT)
		_stand(td, 0)
		await frames(1)
		# A fresh director from here (the frames before ran the drive's own), its evaluations aligned with this loop.
		mf.director = PacingDirector.make(mf.plan, RUN_DIRECTOR, mf.crew_scale())
		mf.director.explain = on
		mf._eval_left = 0.0
		mf._route_t = -INF
		var t0 := mf.now()
		var orders: Array = []
		mf.wave_ordered.connect(func(o: Dictionary) -> void:
			orders.append([str(o["wave"]), str(o["source"]), snappedf(float(o["open_at"]) - t0, 0.01), int(o.get("max_units", 0)),
				str(o.get("reason", ""))]))
		var t := 0.0
		var i := 0
		while t < RUN_S:
			t += DT
			i += 1
			td.combat.player_target.repair_all()
			mf._physics_process(DT)
			td.combat.world.advance(DT)
			_kill_all(td, true)
			if i % 300 == 0:
				await frames(1)
		var totals := {}
		var wc := sq.wave_counts()
		for w: String in wc:
			totals[w] = int(wc[w]["total"])
		runs.append({"orders": orders, "totals": totals, "lines": lines})
		print("e run notes %s: %d orders, %d spawned units, %d notes lines" % ["on" if on else "off", orders.size(),
			totals.values().reduce(func(a: int, b: int) -> int: return a + b, 0), lines.size()])
		if on:
			var kinds := {}
			for l: String in lines:
				var key := l.get_slice(":", 0).get_slice(" ", 0) + " " + l.get_slice(":", 0).get_slice(" ", 1)
				if not kinds.has(key):
					kinds[key] = l
			print("e examples:\n  %s" % "\n  ".join(PackedStringArray(kinds.values())))
		td.queue_free()
		await frames(3)
	check((runs[0]["orders"] as Array).size() >= 3, "e: the run ordered groups (%d)" % (runs[0]["orders"] as Array).size())
	check((runs[0]["lines"] as Array).size() > 0, "e: notes were written with the notes on")
	eq((runs[1]["lines"] as Array).size(), 0, "e: nothing written with the notes off")
	eq(JSON.stringify(runs[0]["orders"]), JSON.stringify(runs[1]["orders"]), "e: the same orders (times, units) on and off")
	eq(JSON.stringify(runs[0]["totals"]), JSON.stringify(runs[1]["totals"]), "e: the same spawns on and off")
	var spawns := (runs[0]["lines"] as Array).filter(func(l: String) -> bool: return l.begins_with("spawn "))
	check(not spawns.is_empty(), "e: spawn lines were written (%d)" % spawns.size())
