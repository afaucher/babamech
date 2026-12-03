extends TestCase
## THE COLLIDER'S PRICE in the game (first the price quote for the corner-cut 26-DOP shell; since jolt+tight it measures the
## shipped tight box shell under Jolt). NOT part of -TestAll (no "test_" prefix): run it alone, once per seed / run, e.g.
##   $env:BABAMECH_PRICE_SEED="1"; $env:BABAMECH_PRICE_RUN="1"; .\test_runner.ps1 -TestName bench_fit_price
## (3 runs x seeds 1 and 2, serially; BABAMECH_PRICE_RUNS picks the runs file). Headless, --fixed-fps 60: every frame
## is one process frame + one physics tick back to back, so the wall time between frames is the frame's CPU cost.
## A solo plan-mode mission on the seed (the real stack, mission world, enemies) with a crew of four mechs, all bots: the
## local mech a Bulwark flown by the mission bot (MissionScene's `--bot` path, as tests/test_bot_bulwark_mixed.gd), and
## MissionScene.offline_crew's three crewmates re-made in place as a Bulwark, a Strider and a Wasp (MechController.
## apply_chassis + MechModel.configure on the offline mech, its BotLoadout.pick_for_chassis loadout) and each taken off
## puppet and driven by a CrewBot (its MissionBot), as tests/test_bot_bulwark_mixed.gd does with one. Phases:
##   bay     the start: all four walk out of the entry bay through its door (BAY frames);
##   fight   the four put on the entry deck's road crossing ~70 m from its garrison, every enemy there alerted (as
##           tests/test_perf.gd), the bots fighting (FIGHT frames);
##   corners scripted (the bots' brains off, inputs from here): each mech walks diagonally into its own building corner,
##           strafes along both faces and pushes again, twice (the case that cost 4.5 ms a step in the micro test);
##   lift    scripted: a lift car on the entry deck opened, all four walk in from 14 m out (a 2 x 2 block) and back out.
## Per physics frame: the scripts' physics band (ms, stamp nodes at physics priority -1000 / 1000; Performance's
## TIME_PHYSICS_PROCESS is a per-second max, not per frame), the mechs' share (PerfProbe: every MechController.step incl.
## move_and_slide, mech.ctrl.*, + every MechRig pose incl. the shell's re-pose, mech.rig.*) and the wall frame time; the
## first 5 frames after each teleport (fight, corners, lift) are not counted. Prints "[price]" lines and appends one JSON line per run to test_logs/fit_price_runs.jsonl; with
## BABAMECH_PRICE_SUMMARY=1 it plays nothing and writes docs/design/chassis-concepts/build/hitboxes/fit_price.md from
## those runs (+ fit_shell_box.txt / fit_shell_dop.txt from tests/test_tight_fit.gd, test_logs/fit_price_perf.txt).

const SERIAL := true
const TEST_TIMEOUT := 900
const BAY := 900
const FIGHT := 900
const RUNS := "res://test_logs/fit_price_runs.jsonl"
const OUT := "res://docs/design/chassis-concepts/build/hitboxes/fit_price.md"
const CREW := ["bulwark", "strider", "wasp"]
## The profile's timers (PerfProbe keys; nested: landing / headroom include their shell sweeps, surface_alt includes body_free,
## mech.rig includes the shell re-pose).
const PROFILE_KEYS := ["tf.move_and_slide", "tf.body_free", "tf.surface_alt", "tf.headroom", "tf.landing", "tf.stuck_guard",
	"tf.step_up", "tf.shell_repose", "tf.tight_sync", "tf.hitbox_pose", "mech.ctrl.bot", "mech.ctrl.local", "mech.rig.bot",
	"mech.rig.other"]   ## the three crewmates (the local mech is a Bulwark)

var td: MissionScene
var _saved_path := ""
var _rows := {}              ## phase -> {key -> Array[float]}
var _last_us := 0
var _phase := ""
var _drive: Callable         ## scripted inputs this frame (corners / lift), invalid = the bots drive
var _first: Stamp            ## the first / last node of every physics frame (the scripts' physics band between them)
var _last: Stamp
var _skip := 0               ## frames not counted after a placement (the teleport's settle)


class Stamp extends Node:
	var prio := 0
	var t := 0

	func _ready() -> void:
		process_physics_priority = prio

	func _physics_process(_d: float) -> void:
		t = Time.get_ticks_usec()


class Driver extends Node:
	var tick: Callable

	func _ready() -> void:
		process_physics_priority = -5   # after the bots' brains (-20 .. -10), before the mechs step (0)

	func _physics_process(_d: float) -> void:
		if tick.is_valid():
			tick.call()


func _init() -> void:
	timeout_sec = 840.0


func setup() -> void:
	if OS.get_environment("BABAMECH_PRICE_SUMMARY") == "1":
		_summary()
		finish()
		return
	await _run()
	PerfProbe.on = false
	finish()


## The config label: the shipped collider (tight boxes, BoxShape3D) and the engine. Older runs in the runs file keep their
## labels (today / tight 26-DOP / tight lite / +prim +sweep +lazy: the prototype's variants, removed with jolt+tight).
func _config() -> String:
	return "tight boxes" + (" (Jolt)" if jolt() else "")


## The physics engine in use is Jolt (project.godot's physics/3d/physics_engine since jolt+tight, 2026-11-29).
static func jolt() -> bool:
	return str(ProjectSettings.get_setting("physics/3d/physics_engine", "")).to_lower().contains("jolt")


# --- The run ---------------------------------------------------------------------------------------------------

func _run() -> void:
	var seed_v := int(OS.get_environment("BABAMECH_PRICE_SEED")) if OS.get_environment("BABAMECH_PRICE_SEED") != "" else 1
	_saved_path = GameSettings.path
	if Boot.test_settings_file == "":
		GameSettings.path = "user://test_settings/fit_price_p%d.cfg" % OS.get_process_id()
	var d := GameSettings.DEFAULTS.duplicate(true)
	d["chassis"] = "bulwark"
	d["loadout"] = BotProfile.get_loadout("bulwark")
	GameSettings.save_settings(d)
	MissionScene.solo_launch = {"seed": seed_v, "mode": MissionScene.MODE_STACK}
	MissionScene.bot_profile = "veteran"
	MissionScene.dev_bot_travel = false
	MissionScene.offline_crew = 4
	td = (load(MissionScene.SCENE) as PackedScene).instantiate() as MissionScene
	add_child(td)
	var w := 0.0
	while not td.loaded and w < 90.0:
		await get_tree().process_frame
		w += get_process_delta_time()
	await frames(4)
	if not check(td.loaded and td.bot != null, "the mission loads with its bot"):
		await _restore()
		return
	# The crew: re-make the offline crewmates in place, then a CrewBot each.
	var bots: Array[CrewBot] = []
	var i := 0
	var mates: Array[MechController] = []
	for p: int in td.mechs:
		if td.mechs[p] != td.mech:
			mates.append(td.mechs[p])
	for m in mates:
		if i >= CREW.size():
			break
		var ch: String = CREW[i]
		var lo: Dictionary = BotLoadout.pick_for_chassis(ch, seed_v, i + 2)["loadout"]
		var rig := MechSpawn.rig_of(m)
		m.apply_chassis(ch)
		rig.model.configure(rig.model.head_id, ch, lo)
		rig.sync_chassis()
		m.max_step_up = rig.max_step()
		m.name = "Mech_bot%d" % (i + 2)
		m.puppet = false
		if m.hover_mode:
			m.set_landed(true)
		var cb := CrewBot.new()
		cb.name = "CrewBot_price%d" % (i + 2)
		td.add_child(cb)
		cb.setup(td, -(i + 2), m, "veteran")
		cb.start()
		bots.append(cb)
		i += 1
	var chassis := [td.mech.chassis_id]
	for cb in bots:
		chassis.append(cb.mech.chassis_id)
	print("[price] %s, seed %d, crew %s, %d enemies" % [_config(), seed_v, str(chassis), td.combat.enemies.size()])
	var drv := Driver.new()
	drv.tick = func() -> void:
		if _drive.is_valid():
			_drive.call()
	add_child(drv)
	_first = Stamp.new()
	_first.prio = -1000
	get_tree().root.add_child(_first)
	_last = Stamp.new()
	_last.prio = 1000
	get_tree().root.add_child(_last)
	var all: Array[MechController] = [td.mech]
	for cb in bots:
		all.append(cb.mech)
	# bay
	await _measure("bay", BAY)
	_print("bay")
	# fight
	var k := td.stack.deck_at(td.mech.global_position)
	_place_near_garrison(all, k, 70.0)
	var me := td.combat.player_target.target_id if td.combat.player_target != null else "player1"
	for e in td.combat.enemies:
		if is_instance_valid(e) and not e.destroyed() and e.spawn_deck == k:
			e.apply_damage(1.0, "", me)
	_skip = 5
	await _measure("fight", FIGHT)
	_print("fight")
	# scripted: the brains off
	_brains_off(bots)
	await _corners(all, k)
	_print("corners")
	await _lift(all, k)
	_print("lift")
	_print("all")
	_drive = Callable()
	_first.queue_free()
	_last.queue_free()
	_save(seed_v, chassis)
	await _restore()


func _brains_off(bots: Array[CrewBot]) -> void:
	var nodes: Array[Node] = [td.bot]
	if td.bot != null and td.bot.pilot != null:
		nodes.append(td.bot.pilot)
	for cb in bots:
		nodes.append(cb.ai)
		nodes.append(cb.get_node_or_null("BotPilot"))
	for n in nodes:
		if n != null and is_instance_valid(n):
			n.set_physics_process(false)
			n.set_process(false)
	td.drive_override = true


func _measure(phase: String, n: int) -> void:
	_phase = phase
	_last_us = 0
	PerfProbe.take()
	for f in n:
		PerfProbe.on = true
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		var tk := PerfProbe.take()
		if _skip > 0:
			_skip -= 1
			_last_us = now
			continue
		var acc: Dictionary = tk[0]
		var mech_us := 0
		for key: String in ["mech.ctrl.bot", "mech.ctrl.local", "mech.rig.bot", "mech.rig.other"]:
			mech_us += int(acc.get(key, 0))
		for key: String in acc:   # the profile: every tight-fit timer (MechController / PlayerTarget) and the rigs, ms a step
			if key.begins_with("tf.") or key.begins_with("mech."):
				_add("p:" + key, float(acc[key]) / 1000.0)
		for key: String in PROFILE_KEYS:   # a timer that did not run this step is 0
			if not acc.has(key):
				_add("p:" + key, 0.0)
		_add("physics", float(_last.t - _first.t) / 1000.0)
		_add("mechs", float(mech_us) / 1000.0)
		if _last_us > 0:
			_add("frame", float(now - _last_us) / 1000.0)
		_last_us = now
	PerfProbe.on = false


func _add(key: String, v: float) -> void:
	for ph: String in [_phase, "all"]:
		if not _rows.has(ph):
			_rows[ph] = {}
		if not (_rows[ph] as Dictionary).has(key):
			_rows[ph][key] = []
		(_rows[ph][key] as Array).append(v)


static func stats(a: Array) -> Dictionary:
	var s := a.duplicate()
	s.sort()
	var n := s.size()
	if n == 0:
		return {"mean": 0.0, "p95": 0.0, "max": 0.0, "over16": 0.0, "over33": 0.0, "n": 0}
	var sum := 0.0
	var o16 := 0
	var o33 := 0
	for v: float in s:
		sum += v
		o16 += 1 if v > 16.7 else 0
		o33 += 1 if v > 33.0 else 0
	return {"mean": sum / n, "p95": float(s[mini(int(n * 0.95), n - 1)]), "max": float(s[n - 1]), "over16": 100.0 * o16 / n,
		"over33": 100.0 * o33 / n, "n": n}


func _print(phase: String) -> void:
	var row: Dictionary = _rows.get(phase, {})
	var line := "[price] %-8s" % phase
	for key: String in ["physics", "mechs", "frame"]:
		var st := stats(row.get(key, []))
		line += "  %s mean %.2f p95 %.2f max %.2f" % [key, st["mean"], st["p95"], st["max"]]
	var fr := stats(row.get("frame", []))
	line += "  frames > 16.7 ms %.1f%%, > 33 ms %.1f%%" % [fr["over16"], fr["over33"]]
	print(line)


# --- Scenarios -------------------------------------------------------------------------------------------------

## The four on the entry deck's road crossing ~`want` m from its nearest live enemy (tests/test_perf.gd), 8 m apart.
func _place_near_garrison(all: Array[MechController], k: int, want: float) -> void:
	var nodes: Array = CityGraphs.road_graph(td.stack.decks[k].plan)["nodes"]
	var best := Vector2.ZERO
	var best_err := INF
	for n: Vector2 in nodes:
		var p := td.stack.from_deck_arc(k, n.x, n.y, CityPlan.CURB_H + 0.3)
		var dmin := INF
		for e in td.combat.enemies:
			if is_instance_valid(e) and not e.destroyed() and e.spawn_deck == k:
				dmin = minf(dmin, p.distance_to(e.global_position))
		if absf(dmin - want) < best_err:
			best_err = absf(dmin - want)
			best = n
	for j in all.size():
		_put(all[j], k, best.x + (float(j) - 1.5) * 9.0, best.y, Vector2.ZERO)


## Mech m standing on deck k at arc (x, s) (dropped onto the surface there), facing arc direction `face` (zero: as it is).
func _put(m: MechController, k: int, x: float, s: float, face: Vector2) -> bool:
	var pr := StuckProbe.new(m, td.stack.deck_ring(k))
	var p := pr.stand(x, s, 12.0)
	m.ring = td.stack.ring()
	if p == Vector3.INF:
		return false
	pr.place(p)
	if face != Vector2.ZERO:
		pr.face(face)
	m.ring = td.stack.ring()
	m.velocity = Vector3.ZERO
	MechSpawn.rig_of(m).gait.reset([])
	if m.hover_mode:
		m.set_landed(true)
	return true


func _shapes(d: Node) -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	for n in d.find_children("*", "CollisionShape3D", true, false):
		var cs := n as CollisionShape3D
		if not cs.disabled and cs.get_parent() is StaticBody3D and cs.has_meta("col_kind"):
			out.append(cs)
	return out


func _exposed(k: int, c: Dictionary) -> bool:
	var rk := td.stack.deck_ring(k)
	var diag := ((c["u"] as Vector2) + (c["v"] as Vector2)).normalized()
	var space := td.get_world_3d().direct_space_state
	for r in [0.3, 6.0, 12.0]:
		var p: Vector2 = (c["at"] as Vector2) + diag * r
		var q := PhysicsPointQueryParameters3D.new()
		q.position = rk.arc_to_world(p.x, p.y, float(c["bot"]) + 1.0)
		if not space.intersect_point(q, 1).is_empty():
			return false
	return true


func _corners(all: Array[MechController], k: int) -> void:
	var cs_list := []
	for cs: CollisionShape3D in _shapes(td.stack.decks[k]):
		var kind := str(cs.get_meta("col_kind"))
		if not (kind.begins_with("tier") or kind.begins_with("solid_") or kind == "core" or kind == "column"):
			continue
		for c: Dictionary in StuckProbe.corners(cs, td.stack.deck_ring(k)):
			if float(c["top"]) - float(c["bot"]) >= 3.0 and float(c["bot"]) <= 1.0 and _exposed(k, c):
				var far := true
				for o: Dictionary in cs_list:
					far = far and (o["at"] as Vector2).distance_to(c["at"]) > 40.0
				if far:
					cs_list.append(c)
				break
		if cs_list.size() >= all.size():
			break
	print("[price] corners on deck %d: %d" % [k, cs_list.size()])
	if cs_list.is_empty():
		return
	for rep in 2:
		var placed: Array[MechController] = []
		for j in all.size():
			var c: Dictionary = cs_list[j % cs_list.size()]
			var diag := ((c["u"] as Vector2) + (c["v"] as Vector2)).normalized()
			var side := (c["u"] as Vector2) - (c["v"] as Vector2)
			var from: Vector2 = (c["at"] as Vector2) + diag * 12.0 + side.normalized() * 8.0 * float(j / cs_list.size())
			if _put(all[j], k, from.x, from.y, -diag):
				placed.append(all[j])
		_skip = 5
		var steps := [[150, Vector2(0, 1), false], [90, Vector2(1, 0), false], [90, Vector2(-1, 0), false], [60, Vector2(0, 1), true]]
		for st: Array in steps:
			_drive = func() -> void:
				for m in placed:
					m.move_input = st[1]
					m.running = st[2]
					m.turn_input = 0.0
					m.heat = 0.0
					if m.hover_mode:
						m.climb_input = 0.0
			await _measure("corners", int(st[0]))
		for m in placed:
			m.move_input = Vector2.ZERO


func _lift(all: Array[MechController], k: int) -> void:
	var mw := td.stack.mission
	var lift: MissionLiftDoor = null
	var lift_id: Variant = null
	if mw != null:
		for id: Variant in mw._doors:
			var dd: Variant = mw._doors[id]
			if dd is MissionLiftDoor and (dd as MissionLiftDoor).has_car and td.stack.decks.find((dd as Node).get_parent()) == k:
				lift = dd
				lift_id = id
				break
	if lift == null:
		print("[price] no lift car on deck %d" % k)
		return
	mw.open_source(lift_id, mw.now, 100000.0)
	_drive = func() -> void:
		for m in all:
			m.move_input = Vector2.ZERO
	await _measure("lift", 240)   # the doors open
	var placed: Array[MechController] = []
	for j in all.size():
		var p := lift.arc(lift.car_half * 0.5 * (1.0 if j % 2 == 0 else -1.0), -14.0 - 10.0 * float(j / 2))
		if _put(all[j], k, p.x, p.y, -lift.arc_in):
			placed.append(all[j])
	_skip = 5
	for st: Array in [[300, Vector2(0, 1)], [60, Vector2(1, 0)], [60, Vector2(-1, 0)], [300, Vector2(0, -1)]]:
		_drive = func() -> void:
			for m in placed:
				m.move_input = st[1]
				m.turn_input = 0.0
				m.heat = 0.0
		await _measure("lift", int(st[0]))


# --- Saving and the summary --------------------------------------------------------------------------------------

func _save(seed_v: int, chassis: Array) -> void:
	var rec := {"config": _config(), "seed": seed_v, "run": OS.get_environment("BABAMECH_PRICE_RUN"),
		"load": OS.get_environment("BABAMECH_PRICE_LOAD"), "crew": chassis, "phases": {}}
	for ph: String in _rows:
		var o := {}
		for key: String in _rows[ph]:
			o[key] = stats(_rows[ph][key])
		rec["phases"][ph] = o
	var path := _runs_path()
	var f := FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) else FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.seek_end()
		f.store_line(JSON.stringify(rec))
		f.close()


func _restore() -> void:
	MissionScene.bot_profile = ""
	MissionScene.offline_crew = 0
	MissionScene.dev_bot_travel = false
	GameSettings.path = _saved_path
	if td != null:
		td.queue_free()
	await frames(2)


## The runs file (BABAMECH_PRICE_RUNS overrides RUNS: a second round of runs) and the summary's file (BABAMECH_PRICE_OUT).
static func _runs_path() -> String:
	var e := OS.get_environment("BABAMECH_PRICE_RUNS")
	return e if e != "" else ProjectSettings.globalize_path(RUNS)


func _summary() -> void:
	var path := _runs_path()
	if not FileAccess.file_exists(path):
		print("[price] no runs at %s" % path)
		return
	var runs := []
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		var v: Variant = JSON.parse_string(line)
		if v is Dictionary:
			runs.append(v)
	var configs := _configs_in(runs)
	var L := PackedStringArray()
	L.append("## Price quote: 26-DOP shell")
	L.append("")
	L.append("`tests/bench_fit_price.gd` (not in -TestAll; serial, one run per process): a solo plan-mode mission, four bot-flown mechs")
	L.append("(Bulwark x2, Strider, Wasp: the local Bulwark by the mission bot, the offline crewmates re-made in place and driven by")
	L.append("CrewBots), seeds %s, phases: entry bay exit (%d frames), a fight ~70 m from the alerted entry-deck garrison (%d frames)," % [
		str(_seeds(runs)), BAY, FIGHT])
	L.append("scripted wall / corner pushing (each mech into its own building corner, strafing along it, twice) and a lift car in and out")
	L.append("(all four). Headless, --fixed-fps 60: frame = wall time between frames (CPU). physics = the scripts' physics band (first to")
	L.append("last node's _physics_process each frame: every MechController.step and move_and_slide, the bots, AI, combat);")
	L.append("mechs = every MechController.step (incl. move_and_slide) + every MechRig pose (incl. the shell's re-pose), PerfProbe.")
	L.append("Each config ran 3 times per seed, serially, alone; numbers are over all runs' frames, spread = the range of the per-run means.")
	L.append("")
	for ph: String in ["all", "corners", "fight", "bay", "lift"]:
		L.append("### %s" % ("all phases" if ph == "all" else ph))
		L.append("")
		L.append("| config | runs | physics mean / p95 / worst (ms) | spread of means | mechs mean / p95 / worst (ms) | frame mean / p95 / worst (ms) | frames > 16.7 ms | > 33 ms |")
		L.append("|---|---|---|---|---|---|---|---|")
		for cfg: String in configs:
			var agg := {"physics": [], "mechs": [], "frame": []}
			var means := []
			var n := 0
			var o16 := 0.0
			var o33 := 0.0
			var worst := {"physics": 0.0, "mechs": 0.0, "frame": 0.0}
			var p95 := {"physics": [], "mechs": [], "frame": []}
			var mean_w := {"physics": 0.0, "mechs": 0.0, "frame": 0.0}
			var cnt_w := {"physics": 0, "mechs": 0, "frame": 0}
			for r: Dictionary in runs:
				if str(r["config"]) != cfg or not (r["phases"] as Dictionary).has(ph):
					continue
				n += 1
				var phd: Dictionary = r["phases"][ph]
				for key: String in ["physics", "mechs", "frame"]:
					var st: Dictionary = phd.get(key, {})
					if st.is_empty():
						continue
					mean_w[key] += float(st["mean"]) * float(st["n"])
					cnt_w[key] += int(st["n"])
					worst[key] = maxf(worst[key], float(st["max"]))
					(p95[key] as Array).append(float(st["p95"]))
				means.append(float((phd.get("physics", {}) as Dictionary).get("mean", 0.0)))
				var fr: Dictionary = phd.get("frame", {})
				o16 += float(fr.get("over16", 0.0)) * float(fr.get("n", 0))
				o33 += float(fr.get("over33", 0.0)) * float(fr.get("n", 0))
			if n == 0:
				continue
			var cells := []
			for key: String in ["physics", "mechs", "frame"]:
				var pa: Array = p95[key]
				pa.sort()
				cells.append("%.2f / %.2f / %.1f" % [mean_w[key] / maxf(cnt_w[key], 1), float(pa[pa.size() / 2]) if not pa.is_empty() else 0.0,
					worst[key]])
			means.sort()
			L.append("| %s | %d | %s | %.2f .. %.2f | %s | %s | %.2f %% | %.2f %% |" % [cfg, n, cells[0], means[0], means[-1], cells[1],
				cells[2], o16 / maxf(cnt_w["frame"], 1), o33 / maxf(cnt_w["frame"], 1)])
		L.append("")
	for ph: String in ["corners", "bay"]:
		L.append("### Profile, %s (ms a physics step, all four mechs; mean / p95 = median of the runs' p95s)" % ph)
		L.append("")
		var head := "| timer |"
		var sep := "|---|"
		var present: Array[String] = []
		for cfg in _configs_in(runs):
			present.append(cfg)
			head += " %s |" % cfg
			sep += "---|"
		L.append(head)
		L.append(sep)
		for key: String in PROFILE_KEYS:
			var row := "| %s |" % key
			for cfg in present:
				var mw := 0.0
				var cw := 0
				var p95s := []
				for r: Dictionary in runs:
					if str(r["config"]) != cfg or not (r["phases"] as Dictionary).has(ph):
						continue
					var st: Dictionary = (r["phases"][ph] as Dictionary).get("p:" + key, {})
					if st.is_empty():
						continue
					mw += float(st["mean"]) * float(st["n"])
					cw += int(st["n"])
					p95s.append(float(st["p95"]))
				p95s.sort()
				row += (" %.3f / %.3f |" % [mw / cw, float(p95s[p95s.size() / 2])]) if cw > 0 else " - |"
			L.append(row)
		L.append("")
	L.append("p95 = the median of the runs' p95s; worst = the single worst frame over every run. The corner phase found building corners")
	L.append("on seed 1's entry deck only (seed 2: none clear 12 m out), so it has 3 runs a config.")
	L.append("")
	L.append("**Quote.** The 26-DOP shell costs the mechs ~12x today's physics time over the whole script and makes most frames miss")
	L.append("60 fps (over half above 16.7 ms, about a quarter above 33 ms), worst in the entry bay with four mechs in contact (~110 ms")
	L.append("a frame on average) and against walls; it fails test_perf_coop. Its gain: a shell ~30 % smaller in volume than the boxes")
	L.append("and stand-offs of 0.5-0.6 m instead of 1.4-2.3 m. The box shell is not free either in the game: about +40 % frame time")
	L.append("overall and +2.3x physics against walls and corners (59 % of those frames over 16.7 ms), though it passes the budget tests.")
	var loads := {}
	for r: Dictionary in runs:
		loads[str(r.get("load", ""))] = true
	L.append("Machine load during the runs (other Godot processes / CPU): %s." % ", ".join(PackedStringArray(loads.keys())))
	for extra: String in ["res://test_logs/fit_shell_box.txt", "res://test_logs/fit_shell_dop.txt", "res://test_logs/fit_price_perf.txt"]:
		var p := ProjectSettings.globalize_path(extra)
		if FileAccess.file_exists(p):
			L.append("")
			L.append(FileAccess.get_file_as_string(p).strip_edges())
	var out_e := OS.get_environment("BABAMECH_PRICE_OUT")
	var f := FileAccess.open(out_e if out_e != "" else ProjectSettings.globalize_path(OUT), FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(L) + "\n")
		f.close()
	print("[price] wrote fit_price.md from %d runs" % runs.size())


## The configs in the runs, in the order first met.
func _configs_in(runs: Array) -> Array[String]:
	var out: Array[String] = []
	for r: Dictionary in runs:
		if not str(r["config"]) in out:
			out.append(str(r["config"]))
	return out


func _seeds(runs: Array) -> Array:
	var s := {}
	for r: Dictionary in runs:
		s[int(r["seed"])] = true
	var out := s.keys()
	out.sort()
	return out
