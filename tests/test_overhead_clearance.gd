extends TestCase
## NOTHING OVERHEAD LOWER THAN THE CREW CLEARANCE OVER A MECH ROUTE (docs/design/collision-survey.md "Overhead clearance";
## user ruling 2026-11-29: "these should leave clearance"). The threshold is CityPlan.CREW_CLEAR, the alias of the one
## source SectionPlan.BRIDGE_CLEARANCE, which equals the crew-door clear height (13 m). Plan data, several sections:
##   ramps   every ramp part of every deck, sampled every metre along its whole run and across its full width (its
##           parapets' outer faces + CityStreets.LOW_RAMP_PAD a side), from its surface up:
##           - its own deck's slab (a top part below the floor, under a cross road that bridges the cut: the floor wherever
##             plan.floor_cuts() leaves it): the slab's underside -slab;
##           - the deck above's slab (a bottom part, wherever the deck above's floor_cuts() leave its floor over it:
##             its bridges and the cut's ends): the ceiling plane;
##           - every ceiling part that hangs under it (CityStreets.ceiling_range's solids: girders, ducts, ribs, light
##             strips, hatches, the openings' rim beams), drawn and collided alike;
##           - the deck lettering hung over the ramp (CitySigns: cosmetic, no collision, still in a mech's head's way).
##   bridges every cross road still bridging a ramp's cut has the clearance (the rule that removes the others), and every
##           removed one lacks it;
##   arcades (HELD BACK, CityPlan.ARCADE_CLEAR: counted, held to the old 9.5 m rule until the user decides);
##   hung    every hung deck sign's panel bottom over the deck's floor (and a 0.2 m curb);
##   string  the pedestrian streets' string lights' lowest bulb.
## The whole audit (whole stacks, physics rays up from every walkable point, drawn and collided, every category):
## tests/overhead_probe.gd. Held back (reported, not asserted here): the floor under a ramp's low raised stretch (the
## soffit between the embankment and 13 m; the section's VEHICLE_CLEARANCE must move with it), wall-mounted facade relief
## (awnings, canopies, balconies), knockable street furniture (lamp arms, tree canopies), roofs under the ceiling.

const CASES := [[1, 3], [3, 3], [7, 2], [10, 3], [2, 5]]     ## [section seed, decks]
const STEP := 1.0
const TOL := 0.01

var samples := 0
var lowest := INF
var lowest_at := ""


func setup() -> void:
	timeout_sec = 120.0
	var c := CityPlan.CREW_CLEAR
	eq(c, SectionPlan.BRIDGE_CLEARANCE, "CityPlan.CREW_CLEAR is SectionPlan.BRIDGE_CLEARANCE (one source)")
	eq(CityPlan.BRIDGE_CLEAR, c, "bridges over ramps leave the crew clearance")
	check(c >= CityBuildings.LIFT_DOOR_H and c >= SectionPlan.CARGO_DOOR_H,
			"the crew clearance %.1f m is the crew doors' clear height (lift %.1f, cargo %.1f)" % [c, CityBuildings.LIFT_DOOR_H, SectionPlan.CARGO_DOOR_H])
	_chassis(c)
	var bridges := 0
	var removed := 0
	var arcades := 0
	var hung := 0
	var lamps := 0
	var street_trees := 0
	for cs: Array in CASES:
		var sec := SectionPlan.make({"seed": int(cs[0]), "decks": int(cs[1])})
		var plans: Array[CityPlan] = []
		for k in sec.deck_count:
			plans.append(CityPlan.for_deck(sec, k))
		for k in sec.deck_count:
			var plan := plans[k]
			var what := "section %d/%d deck %d" % [int(cs[0]), int(cs[1]), k]
			var above: Array[Rect2] = []
			if k > 0:
				var scale := sec.radius_of(k) / sec.radius_of(k - 1)
				for r: Rect2 in plans[k - 1].floor_cuts():
					above.append(Rect2(r.position.x, r.position.y * scale, r.size.x, r.size.y * scale))
			_ramps(plan, above, what)
			var br := _bridges(plan, what)
			bridges += br.x
			removed += br.y
			arcades += _arcades(plan, what)
			hung += _hung(plan, what)
			for it: Dictionary in CityPropLayout.layout(plan):      # held back: knockable furniture over the carriageway
				if it["type"] == "lamp":
					lamps += 1
				elif it["type"] == "tree" and it["pit"]:
					street_trees += 1
	var sl := CityStreets.STRING_H - CityStreets.STRING_LOW - CityPlan.CURB_H
	check(sl >= c, "string lights: the lowest bulb %.2f m over a curb (>= %.1f)" % [sl, c])
	print("[overhead] crew clearance %.2f m: %d ramp samples, lowest %.2f m (%s); %d bridges kept, %d removed; %d arcades (held back, galleries under the crew clearance); %d hung signs" % [
			c, samples, lowest, lowest_at, bridges, removed, arcades, hung])
	print("[overhead] held back: %d street lamps (arm 1.02 m over the carriageway at 6.4 m), %d street trees (canopy 0.47-0.78 m over it at 1.8-5.5 m)" % [lamps, street_trees])
	check(samples > 5000, "the ramps were sampled (%d)" % samples)
	check(bridges > 0 and removed > 0, "there are bridges over ramps, kept and removed")
	check(hung > 0, "there are hung signs")
	finish()


## The crew clearance clears every chassis' collider top (walking; the Wasp at its usual 3.5 m hold) by CLEAR_MARGIN.
## Under jolt+tight the collider is the tight shell round the visible body (Mech, 2026-11-29), so the margin is head room
## for gait bob, not for a visible body poking past a capsule (was 1 m against the old capsules).
const CLEAR_MARGIN := 0.5
func _chassis(c: float) -> void:
	for id: String in MechCatalog.CHASSIS_ORDER:
		var mv: Dictionary = MechCatalog.chassis(id)["movement"]
		var top := float(mv["capsule_height"])
		top = maxf(top, MechCatalog.body_box(id).end.y)   # the tight shell's worst-case top (Mech, jolt+tight 2026-11-29)
		top += 3.5 if mv.has("hover_height") else 0.0
		print("[overhead] %s: collider top %.2f m (%.2f m under the crew clearance)" % [id, top, c - top])
		check(top + CLEAR_MARGIN <= c, "%s: collider top %.2f m (+ %.1f m) under the crew clearance %.1f" % [id, top, CLEAR_MARGIN, c])


func _ramps(plan: CityPlan, above: Array[Rect2], what: String) -> void:
	var c := CityPlan.CREW_CLEAR
	var slab := plan.site.slab
	var ceil_h := plan.p("ceiling")
	var cuts := plan.floor_cuts()
	var cols := []
	var area := plan.extent.grow(1.0)
	var ring := RingFrame.new(plan.p("radius"))
	CityStreets.ceiling_range(CityGeo.new(ring), CityGeo.new(ring), area, plan, RandomNumberGenerator.new(), 0,
			CityStreets.ceiling_steps(area), cols)
	var signs := CitySigns.layout(plan, ring)
	var bad := 0
	for r: Dictionary in plan.ramps:
		var span := CityStreets.ramp_span(r, slab)
		var top: bool = r["role"] == "top"
		var x0 := float(r["x0"]) - CityStreets.LOW_RAMP_PAD
		var x1 := float(r["x1"]) + CityStreets.LOW_RAMP_PAD
		var near := []       # the ceiling parts over this ramp's footprint
		for col: Dictionary in cols:
			if float(col["x1"]) > x0 and float(col["x0"]) < x1 and float(col["s1"]) > span.x and float(col["s0"]) < span.y:
				near.append(col)
		var s := span.x
		while s <= span.y + 0.001:
			var h := CityPlan.ramp_height(r, s)
			var x := x0
			while x <= x1 + 0.001:
				samples += 1
				var pt := Vector2(x, s)
				var over := INF
				var by := ""
				# Over the ribbon itself (parapet to parapet): the slabs and the openings' rim beams (outside it they are
				# the cut's and the hole's side faces, beside the ramp, not over it). The hanging parts: + LOW_RAMP_PAD a side
				# (a body wider than the capsule, leaning over the parapet).
				var on := x >= float(r["x0"]) - TOL and x <= float(r["x1"]) + TOL
				if top and on and h < -slab and not _in(cuts, pt):
					over = -slab - h
					by = "this deck's slab (a bridge)"
				if not top:
					if on and ceil_h - h < over and not _in(above, pt):
						over = ceil_h - h
						by = "the deck above's slab"
					for col: Dictionary in near:
						if (on or str(col["k"]) != "rim") and float(col["y1"]) > h \
								and x > float(col["x0"]) + TOL and x < float(col["x1"]) - TOL and s > float(col["s0"]) + TOL and s < float(col["s1"]) - TOL \
								and float(col["y0"]) - h < over:
							over = float(col["y0"]) - h
							by = "ceiling %s" % col["k"]
				for sg: Dictionary in signs:
					if sg["surface"] != "hang":
						continue
					var at: Vector2 = sg["at"]
					if absf(x - at.x) <= float(sg["w"]) * 0.5 and absf(s - at.y) <= 0.5 and float(sg["y0"]) - h < over:
						over = float(sg["y0"]) - h
						by = "hung sign"
				if over < lowest:
					lowest = over
					lowest_at = "%s ramp %d %s x %.1f s %.1f: %s" % [what, int(r["connector"]), r["role"], x, s, by]
				if over < c - TOL:
					bad += 1
					if bad <= 5:
						check(false, "%s: ramp %d (%s) at x %.1f s %.1f (surface %.2f): %s %.2f m over it (< %.1f)" % [
								what, int(r["connector"]), r["role"], x, s, h, by, over, c])
				x += STEP
			s += STEP
	eq(bad, 0, "%s: nothing lower than the crew clearance over any ramp" % what)


## Vector2i(cross roads still bridging a ramp's cut, removed ones): kept ones clear, removed ones would not.
func _bridges(plan: CityPlan, what: String) -> Vector2i:
	var out := Vector2i.ZERO
	var cuts := plan.floor_cuts()
	for r: Dictionary in plan.ramps:
		if r["role"] != "top":
			continue
		var hole := plan.section.connector_rect(int(r["connector"]), plan.deck)
		var top := float(r["s_top"])
		var down := signf(float(r["s_foot"]) - top)
		var mid := (float(r["x0"]) + float(r["x1"])) * 0.5
		for road: Dictionary in plan.roads_s:
			var a := float(road["a"])
			var b := float(road["b"])
			var cm := (a + b) * 0.5
			if cm <= hole.position.y + 1.0 or cm >= hole.end.y - 1.0 or absf(cm - top) < 1.0:
				continue
			var near := a if down > 0.0 else b
			var clear := CityPlan.bridge_clearance(r, near, plan.site.slab)
			if _in(cuts, Vector2(mid, cm)):
				out.y += 1
				check(clear < CityPlan.CREW_CLEAR, "%s: the road at s %.0f over ramp %d was removed though %.2f m clear" % [what, cm, int(r["connector"]), clear])
			else:
				out.x += 1
				check(clear >= CityPlan.CREW_CLEAR, "%s: the bridge at s %.0f over ramp %d has %.2f m under it" % [what, cm, int(r["connector"]), clear])
	return out


func _arcades(plan: CityPlan, what: String) -> int:
	var n := 0
	for b: Dictionary in plan.buildings:
		if b.get("base", "") != "arcade" or not b.has("dt"):
			continue
		n += 1
		# HELD BACK (CityPlan.ARCADE_CLEAR): counted and reported, not held to the crew clearance until the user decides.
		check(float(b["dt"]["clear"]) >= CityPlan.ARCADE_CLEAR, "%s: an arcade's gallery %.2f m clear" % [what, float(b["dt"]["clear"])])
	return n


func _hung(plan: CityPlan, what: String) -> int:
	var n := 0
	for sg: Dictionary in CitySigns.layout(plan, RingFrame.new(plan.p("radius"))):
		if sg["surface"] != "hang":
			continue
		n += 1
		check(float(sg["y0"]) - CityPlan.CURB_H >= CityPlan.CREW_CLEAR, "%s: a hung sign's bottom %.2f m up" % [what, float(sg["y0"])])
	return n


static func _in(rects: Array[Rect2], p: Vector2) -> bool:
	for r in rects:
		if r.has_point(p):
			return true
	return false
