extends TestCase
## R2.29 REACHABLE PLACEMENT (docs/design/mission-objectives.md "Placement: reachable"): every placed objective site
## (flag mast, defend relay), every zone (flag / defend zone round its site, the extraction hold zone), every supply depot
## and every pickup (none exist yet) stands where the WIDEST mech (a disc of CrewBody.widest_half_width) can walk to from the
## deck's arrival point (SiteFit.arrival: the entry gate on the entry deck, else the foot of the ramp landing there),
## by SiteFit.reach_mask (one flood per deck, cached on the plan). goal_r: the share of the zone the mech must get into
## (flag / defend: SiteFit.FIT_GOAL x radius, the fit rule's; hold: inside the zone 1 m in; depot: its stand spot within
## claim range). Also: the arrival point itself has a start cell (mask.start >= 0) on every deck; no flag / relay comes
## from snap_fit's last resort (fit = false); every plan depot is placed (none unplaced). Swept over section seeds
## 1-40 x decks 2, 3, 5 (which include test_mission_plan's 8 pinned seeds, 3:1 .. 5:22). Prints the counts, how many
## sites the fit rule moved off the plain snap's pick (moved_for_fit), the depot search tiers, and the flood's cost.
## REACH_SEED=<n> runs one seed. Measured 2026-11-28: 1644 placements on 400 decks, all reachable (~290 s).

const TEST_TIMEOUT := 900
const DECKS := [2, 3, 5]
const SEED_LO := 1
const SEED_HI := 40

var _counts := {"flag": 0, "defend": 0, "hold": 0, "depot": 0, "decks": 0, "unplaced_depots": 0, "moved_for_fit": 0}
var _misses: Array[String] = []
var _mask_ms: Array[float] = []


func _init() -> void:
	timeout_sec = 880.0


func setup() -> void:
	var only := OS.get_environment("REACH_SEED")
	var t0 := Time.get_ticks_msec()
	for decks: int in DECKS:
		for seed_n in range(SEED_LO, SEED_HI + 1):
			if only.is_valid_int() and int(only) != seed_n:
				continue
			await _seed(seed_n, decks)
	print("[SiteReach] checked %s in %.1f s" % [str(_counts), float(Time.get_ticks_msec() - t0) / 1000.0])
	print("[SiteReach] out of reach: %d %s" % [_misses.size(), str(_misses)])
	_mask_ms.sort()
	if not _mask_ms.is_empty():
		print("[SiteReach] reach mask per deck (ms): median %.1f, max %.1f" % [_mask_ms[_mask_ms.size() / 2], _mask_ms[-1]])
	finish()


func _seed(seed_n: int, decks: int) -> void:
	var sec := SectionPlan.make({"seed": float(seed_n), "decks": float(decks)})
	var stack := CityStack.new()
	add_child(stack)
	stack.build(sec)
	var plan := MissionPlan.make(sec, {})
	var mw := stack.setup_mission(plan)
	var tag := "seed %d decks %d" % [seed_n, decks]
	var masks: Array[SiteFit.ReachMask] = []
	for k in stack.decks.size():
		var cp := (stack.decks[k] as CityDistrict).plan
		var tm := Time.get_ticks_usec()
		var rm := SiteFit.reach_mask(cp, SiteFit.arrival(cp), CrewBody.widest_half_width())
		_mask_ms.append(float(Time.get_ticks_usec() - tm) / 1000.0)
		masks.append(rm)
		_counts["decks"] += 1
		check(rm.start >= 0, "%s deck %d: the arrival point %s has a start cell" % [tag, k, str(SiteFit.arrival(cp))])
	for o: Dictionary in plan.objectives:
		var k := int(o["deck"])
		var rm := masks[k]
		match str(o["type"]):
			"flag", "defend":
				var st: Dictionary = mw.flag_site(o["id"]) if o["type"] == "flag" else mw.asset_site(o["id"])
				var at := Vector2(float(st["x"]), float(st["s"]))
				var goal := SiteFit.FIT_GOAL * MissionWorld.obj_radius(o)
				_counts[o["type"]] += 1
				# No fallback: snap_fit's last resort (fit = false: snap's pick, nothing reachable found) fails here.
				check(bool(st.get("fit", false)), "%s %s %s: placed by the fit rule (fit = true), not its fallback" % [tag, o["type"], o["id"]])
				if bool(st.get("moved_for_fit", false)):
					_counts["moved_for_fit"] += 1
				_expect(rm.has(at, goal), "%s %s %s at %s (zone %.1f m)" % [tag, o["type"], o["id"], str(at), goal])
			"hold":
				var z: Rect2 = o["params"]["zone"]
				_counts["hold"] += 1
				_expect(_rect_reached(rm, z.grow(-1.0)), "%s hold zone %s" % [tag, str(z)])
	var got := SiteFit.place_depots(stack, mw, plan)
	_counts["unplaced_depots"] += (got["unplaced"] as Array).size()
	check((got["unplaced"] as Array).is_empty(), "%s: every plan depot found a reachable site (unplaced %s)" % [tag, str(got["unplaced"])])
	for id: String in got["sites"]:
		var ds: Dictionary = got["sites"][id]
		var k := int(ds["deck"])
		var sp := SiteFit.stand_point(Vector2(float(ds["x"]), float(ds["s"])), int(ds["face"]))
		_counts["depot"] += 1
		var tier_key := "depot_tier%d" % int(ds.get("tier", 0))
		_counts[tier_key] = int(_counts.get(tier_key, 0)) + 1
		_expect(masks[k].has(sp, MissionDepots.CLAIM_RANGE - SiteFit.stand_gap()), "%s depot %s stand %s" % [tag, id, str(sp)])
	stack.queue_free()
	await frames(1)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_misses.append(what)
	check(ok, what + ": reachable from the arrival by the widest mech")


## Some reached cell has its centre inside `r`.
static func _rect_reached(rm: SiteFit.ReachMask, r: Rect2) -> bool:
	var x := r.position.x + 0.5
	while x < r.end.x:
		var s := r.position.y + 0.5
		while s < r.end.y:
			if rm.has(Vector2(x, s)):
				return true
			s += 1.0
		x += 1.0
	return false
