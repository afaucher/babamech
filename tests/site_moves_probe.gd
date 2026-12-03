extends TestCase
## PROBE (not in -TestAll): where the world placed every flag mast, defend relay and supply depot over section seeds 1-40
## x decks 2, 3, 5 (test_site_reach's sweep), and what the reach mask costs per deck. BABAMECH_SITES_OUT=<file> writes
## the sites as JSON; BABAMECH_SITES_BASE=<file> compares against such a file and prints every site that moved (seed /
## decks / id, old -> new). Timing per deck: a fresh FitMask at CrewBody.widest_half_width (its build, of which walk_graph)
## and the arrival flood. Run: .\test_runner.ps1 -TestName site_moves_probe (R2.29, 2026-11-28). BABAMECH_SITES_LEGACY=1 seeds
## CrewBody's cache with the old capsule sizes (half-width 3.6, depot stand 4.6 m off the wall) for a before / after count.

const TEST_TIMEOUT := 900
const DECKS := [2, 3, 5]

var _sites := {}
var _build_ms: Array[float] = []
var _graph_ms: Array[float] = []
var _flood_ms: Array[float] = []
var _fit_ms: Array[float] = []


func _init() -> void:
	timeout_sec = 880.0


func setup() -> void:
	if OS.get_environment("BABAMECH_SITES_LEGACY") == "1":
		var u := CrewBody.widest_box()
		CrewBody._cache["hw"] = 3.6
		CrewBody._cache["box"] = AABB(Vector3(u.position.x, u.position.y, -4.1), Vector3(u.size.x, u.size.y, u.end.z + 4.1))
		print("[SiteMoves] LEGACY sizes: half-width %.2f, stand gap %.2f" % [CrewBody.widest_half_width(), SiteFit.stand_gap()])
	var hi := 40
	if OS.get_environment("BABAMECH_SITES_SEEDS").is_valid_int():
		hi = int(OS.get_environment("BABAMECH_SITES_SEEDS"))
	for decks: int in DECKS:
		for seed_n in range(1, hi + 1):
			await _seed(seed_n, decks)
	print("[SiteMoves] %d sites" % _sites.size())
	for pair: Array in [["fresh FitMask(widest half-width) build", _build_ms], ["  of which walk_graph", _graph_ms],
			["arrival flood", _flood_ms], ["plan.fit_mask (fit_r) build", _fit_ms]]:
		var a: Array[float] = pair[1]
		a.sort()
		if not a.is_empty():
			print("[SiteMoves] %s per deck (ms): median %.1f, max %.1f" % [pair[0], a[a.size() / 2], a[-1]])
	var out := OS.get_environment("BABAMECH_SITES_OUT")
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		f.store_string(JSON.stringify(_sites))
		f.close()
		print("[SiteMoves] wrote %s" % out)
	var base := OS.get_environment("BABAMECH_SITES_BASE")
	if base != "":
		var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base))
		var moved := 0
		for key: String in old:
			var now: Variant = _sites.get(key)
			if now == null:
				print("[SiteMoves] GONE %s (was %s)" % [key, str(old[key])])
				moved += 1
			elif str(now) != str(old[key]):
				print("[SiteMoves] MOVED %s: %s -> %s" % [key, str(old[key]), str(now)])
				moved += 1
		for key: String in _sites:
			if not old.has(key):
				print("[SiteMoves] NEW %s: %s" % [key, str(_sites[key])])
				moved += 1
		print("[SiteMoves] %d of %d sites moved" % [moved, old.size()])
	finish()


func _seed(seed_n: int, decks: int) -> void:
	var sec := SectionPlan.make({"seed": float(seed_n), "decks": float(decks)})
	var stack := CityStack.new()
	add_child(stack)
	stack.build(sec)
	var plan := MissionPlan.make(sec, {})
	var mw := stack.setup_mission(plan)
	var tag := "%d/%d" % [seed_n, decks]
	for o: Dictionary in plan.objectives:
		if str(o["type"]) in ["flag", "defend"]:
			var st: Dictionary = mw.flag_site(o["id"]) if o["type"] == "flag" else mw.asset_site(o["id"])
			_sites["%s %s" % [tag, o["id"]]] = "d%d (%.2f, %.2f) ok %s fit %s" % [int(o["deck"]), float(st.get("x", 0.0)),
					float(st.get("s", 0.0)), str(st.get("ok", "-")), str(st.get("fit", "-"))]
	var got := SiteFit.place_depots(stack, mw, plan)
	for id: String in got["sites"]:
		var ds: Dictionary = got["sites"][id]
		_sites["%s %s" % [tag, id]] = "d%d (%.2f, %.2f) face %d" % [int(ds["deck"]), float(ds["x"]), float(ds["s"]), int(ds["face"])]
	for u: Array in got["unplaced"]:
		_sites["%s %s" % [tag, u[0]]] = "unplaced d%d" % int(u[1])
	for k in stack.decks.size():
		var cp := (stack.decks[k] as CityDistrict).plan
		var fm := SiteFit.FitMask.new()
		fm.build(cp, CrewBody.widest_half_width())
		_build_ms.append(fm.build_ms)
		_graph_ms.append(fm.graph_ms)
		var rm := SiteFit.ReachMask.new()
		rm.m = fm
		var t0 := Time.get_ticks_usec()
		rm.flood(cp, SiteFit.arrival(cp))
		_flood_ms.append(float(Time.get_ticks_usec() - t0) / 1000.0)
		if cp.fit_mask != null:
			_fit_ms.append((cp.fit_mask as SiteFit.FitMask).build_ms)
	stack.queue_free()
	await frames(1)
