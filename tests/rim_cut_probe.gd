extends TestCase
## PROBE (not in -TestAll): ceiling parts over a ramp a mech walking it would pass through (less than CityPlan.BRIDGE_CLEAR
## under them; W1.5 follow-on, docs/design/collision-survey.md "Ceiling cover"), section seeds 1-40 x 2 / 3 / 5 decks,
## plan data only: rim beam sides over a low ramp (0), the strip and rib pieces CityStreets leaves out
## (_low_over_ramp / _low_ramp_x) and the ramps under them, and anything still drawn over a low ramp (ceiling_range cols).
## Run: .\test_runner.ps1 -TestName rim_cut_probe
const TEST_TIMEOUT := 900


func setup() -> void:
	timeout_sec = 900.0
	var cuts := 0
	var openings := 0
	var x_sides := 0
	var low := {}
	var where := []
	var decks := 0
	var spots := 0
	var strips_cut := 0
	var ribs_cut := 0
	var ramps_hit := {}
	for seed_ in range(1, 41):
		for nd: int in [2, 3, 5]:
			var sec := SectionPlan.make({"seed": seed_, "decks": nd})
			for k in sec.deck_count:
				var plan := CityPlan.for_deck(sec, k)
				decks += 1
				var rim := CityDims.RIM
				var lo := plan.p("ceiling") - CityStreets.RIM_DROP - 0.03
				for o0: Rect2 in plan.site.openings:
					var o := CityDims.ceiling_opening(o0)
					openings += 1
					for sa: float in [o.position.y - rim, o.end.y]:
						for r: Dictionary in plan.ramps:
							if CityStreets.ramp_low(plan, r, o.position.x, o.end.x, sa, sa + rim, lo):
								cuts += 1
					for xa: float in [o.position.x - rim, o.end.x]:
						for r: Dictionary in plan.ramps:
							if CityStreets.ramp_low(plan, r, xa, xa + rim, o.position.y - rim, o.end.y + rim, lo):
								x_sides += 1
				# Strip pieces and rib pieces CityStreets now leaves out (_low_over_ramp / _low_ramp_x), and the ramps under them.
				var holes: Array[Rect2] = []
				for o0: Rect2 in plan.site.openings:
					holes.append(CityDims.ceiling_opening(o0))
				var area0 := plan.extent.grow(1.0)
				var h := plan.p("ceiling")
				var gx := floorf(area0.position.x / CityDims.GIRDER_PITCH) * CityDims.GIRDER_PITCH
				while gx < area0.end.x:
					var mx := gx + CityDims.PANEL_X
					var s := floorf(plan.extent.position.y / 4.0) * 4.0
					while s < plan.extent.end.y:
						if not CityStreets._in_any(holes, mx, s + 2.0) and CityStreets._low_over_ramp(plan, mx - 0.65, mx + 0.65, s, s + 4.0, h - 1.4):
							strips_cut += 1
							_mark(ramps_hit, plan, seed_, nd, k, mx - 0.65, mx + 0.65, s, s + 4.0, h - 1.4)
						s += 4.0
					var rs := floorf(area0.position.y / CityDims.RIB_PITCH) * CityDims.RIB_PITCH
					while rs < area0.end.y + CityDims.RIB_PITCH:
						if not CityStreets._in_any(holes, mx, rs) and not CityStreets._low_ramp_x(plan, gx, gx + CityDims.GIRDER_PITCH, rs - 0.6, rs + 0.6, h - 0.8).is_empty():
							ribs_cut += 1
							_mark(ramps_hit, plan, seed_, nd, k, gx, gx + CityDims.GIRDER_PITCH, rs - 0.6, rs + 0.6, h - 0.8)
						rs += CityDims.RIB_PITCH
					gx += CityDims.GIRDER_PITCH
				# Spots: a ramp crossing an opening's edge across it (where the ribs and strips start again) with less than
				# BRIDGE_CLEAR under a light strip (the lowest of them, 1.4 m under the ceiling).
				for o0: Rect2 in plan.site.openings:
					var o := CityDims.ceiling_opening(o0)
					for r: Dictionary in plan.ramps:
						for se: float in [o.position.y, o.end.y]:
							if CityStreets.ramp_low(plan, r, o.position.x, o.end.x, se - 2.0, se + 2.0, plan.p("ceiling") - 1.4):
								spots += 1
								where.append("seed %d decks %d deck %d: ramp x %.0f..%.0f at the opening's edge s %.0f (ramp %.1f m under the ceiling there)" % [
										seed_, nd, k, r["x0"], r["x1"], se, plan.p("ceiling") - CityPlan.ramp_height(r, clampf(se, CityStreets.ramp_span(r, plan.site.slab).x, CityStreets.ramp_span(r, plan.site.slab).y))])
				if plan.site.openings.is_empty() or plan.ramps.is_empty():
					continue
				var cols := []
				var area := plan.extent.grow(1.0)
				CityStreets.ceiling_range(CityGeo.new(RingFrame.new(plan.p("radius"))), CityGeo.new(RingFrame.new(plan.p("radius"))), area,
						plan, RandomNumberGenerator.new(), 0, CityStreets.ceiling_steps(area), cols)
				for c: Dictionary in cols:
					if str(c["k"]) == "rim":
						continue
					for r: Dictionary in plan.ramps:
						if CityStreets.ramp_low(plan, r, c["x0"], c["x1"], c["s0"], c["s1"], c["y0"]):
							low[c["k"]] = int(low.get(c["k"], 0)) + 1
							break
	for w in where:
		print("[rim] " + w)
	print("[rim] left out of the drawing over low ramps: %d strip facet pieces, %d rib pieces, over %d ramp parts" % [strips_cut, ribs_cut, ramps_hit.size()])
	for key in ramps_hit:
		print("[rim]   " + str(key))
	print("[rim] ramp crossings of an opening edge with < BRIDGE_CLEAR under a strip (cut): %d" % spots)
	print("[rim] %d decks, %d ceiling openings: %d rim cuts; rim sides along s over a low ramp: %d; other parts drawn over a low ramp: %s" % [
			decks, openings, cuts, x_sides, str(low)])
	finish()


static func _mark(hit: Dictionary, plan: CityPlan, seed_: int, nd: int, k: int, x0: float, x1: float, s0: float, s1: float, y0: float) -> void:
	for r: Dictionary in plan.ramps:
		if CityStreets.ramp_low(plan, r, x0 - CityStreets.LOW_RAMP_PAD, x1 + CityStreets.LOW_RAMP_PAD, s0, s1, y0):
			hit["seed %d decks %d deck %d ramp x %.0f..%.0f" % [seed_, nd, k, r["x0"], r["x1"]]] = true
