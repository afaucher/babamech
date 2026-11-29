class_name GapCheck
extends RefCounted
## Gaps between building footprints of a CityPlan (playtest backlog R2.30c, docs/design/collision-survey.md "Layout"),
## from plan data only. Tests and probes (runtime code never reads this).
##
## Every box a mech can meet between two DIFFERENT buildings: each tier (ground rectangle in arc coordinates from
## CityPlan.tier_rect, standing straight in its building's frame) and each pillar core (its own frame, floor to ceiling).
## Two boxes FACE each other across a gap when they overlap by more than MIN_FACE along one axis and are apart along the
## other. Their shared height is [h_lo, h_hi] (the higher foot, the lower top). The clear width at height h:
##   across x (walls parallel): the ground gap at every height;
##   across s: the ground gap minus (s of the high side's frame - s of the low side's frame) * h / radius: walls standing
##   radially lean together toward the ring's axis (city-styles.md "Buildings stand radially").
## w_lo = width at h_lo (the widest: the ground for two ground tiers), w_hi = width at h_hi (the narrowest; a mech on the
## lower roof meets this one). A gap is IN THE BAND when some width over its height lies in [BAND_LO, BAND_HI): too narrow
## for a mech to pass, wide enough to walk into or drop into and wedge (w_hi < BAND_HI and w_lo >= BAND_LO).

const BAND_LO := 3.0
const BAND_HI := 5.0
const CONTEXT_HI := 7.5
const MIN_FACE := 1.0           ## m two boxes must overlap along the gap's mouth to face each other
const MIN_SHARED := CityGeo.PIN_LOW   ## m of shared height needed (a lower top is under the capsule's equator: no wedge)


## The boxes of plan's buildings: [{b, t (tier index, -1 a pillar core), rect, y0, y1, frame (s of the box's radial
## frame), stand, kind}].
static func boxes(plan: CityPlan) -> Array:
	var out := []
	for i in plan.buildings.size():
		var b: Dictionary = plan.buildings[i]
		var c: Vector2 = b["center"]
		var tiers: Array = b["tiers"]
		for t in tiers.size():
			var tier: Dictionary = tiers[t]
			out.append({"b": i, "t": t, "rect": plan.tier_rect(i, tier), "y0": float(tier["y0"]), "y1": float(tier["y1"]),
					"frame": c.y, "stand": bool(tier["stand"]), "kind": str(tier.get("kind", ""))})
		if b["pillar"]:
			var cs: Vector2 = b["core"]["size"]
			var cc := Vector2(float(b["core"]["x"]), float(b["core"]["s"]))
			out.append({"b": i, "t": -1, "rect": Rect2(cc - cs * 0.5, cs), "y0": 0.0, "y1": plan.p("ceiling"), "frame": cc.y,
					"stand": false, "kind": "core"})
	return out


## Every facing gap whose width over its shared height reaches below `hi`: [{a, b (building indices), ta, tb, axis (0:
## across x, 1: across s), w_lo, w_hi, w8 (the width at h_lo + MECH_TOP or h_hi), h_lo, h_hi, length, mouth (Rect2: the
## gap itself on the ground), ground (both boxes stand on the floor), stand (the lower-topped box is a roof)}].
static func gaps(plan: CityPlan, hi: float = CONTEXT_HI) -> Array:
	var bx := boxes(plan)
	var radius := plan.p("radius")
	var out := []
	for u in bx.size():
		var A: Dictionary = bx[u]
		var ra: Rect2 = A["rect"]
		var reach := ra.grow(hi + 0.01)
		for v in range(u + 1, bx.size()):
			var B: Dictionary = bx[v]
			if int(A["b"]) == int(B["b"]):
				continue
			var rb: Rect2 = B["rect"]
			if not reach.intersects(rb):
				continue
			var g := measure(A, B, radius)
			if g.is_empty() or float(g["w_hi"]) >= hi:
				continue
			g = unfilled(bx, u, v, g)
			if g.is_empty() or float(g["w_hi"]) >= hi:
				continue
			out.append(g)
	return out


## Gap g between boxes u and v of bx minus what fills it: when other boxes standing on the slot's floor cover its mouth
## along all but 1 m of its length (a pillar's core seen past its own tower's walls), the open slot starts at the lowest of
## their tops. {} when less than MIN_SHARED of open height is left.
static func unfilled(bx: Array, u: int, v: int, g: Dictionary) -> Dictionary:
	var m: Rect2 = (g["mouth"] as Rect2).grow(-0.05)
	var a := 1 - int(g["axis"])
	var cover: Array = []
	var top := INF
	for k in bx.size():
		var o: Dictionary = bx[k]
		if k == u or k == v or float(o["y0"]) > float(g["h_lo"]) + 0.05 or float(o["y1"]) <= float(g["h_lo"]) + 0.05:
			continue
		var orr: Rect2 = o["rect"]
		if orr.intersects(m):
			cover.append(Vector2(maxf(orr.position[a], m.position[a]), minf(orr.end[a], m.end[a])))
			top = minf(top, float(o["y1"]))
	if cover.is_empty():
		return g
	cover.sort()
	var open := 0.0
	var at := m.position[a]
	for c: Vector2 in cover:
		open += maxf(c.x - at, 0.0)
		at = maxf(at, c.y)
	open += maxf(m.end[a] - at, 0.0)
	if open > 1.0:
		return g
	if float(g["h_hi"]) - top <= MIN_SHARED:
		return {}
	var rate := (float(g["w_lo"]) - float(g["w_hi"])) / maxf(float(g["h_hi"]) - float(g["h_lo"]), 0.001)
	var out := g.duplicate()
	out["w_lo"] = float(g["w_lo"]) - rate * (top - float(g["h_lo"]))
	out["h_lo"] = top
	out["ground"] = false
	return out


## The gap between boxes A and B (as boxes()), or {} when they do not face each other across one.
static func measure(A: Dictionary, B: Dictionary, radius: float) -> Dictionary:
	var ra: Rect2 = A["rect"]
	var rb: Rect2 = B["rect"]
	var over_x := minf(ra.end.x, rb.end.x) - maxf(ra.position.x, rb.position.x)
	var over_s := minf(ra.end.y, rb.end.y) - maxf(ra.position.y, rb.position.y)
	var axis := -1
	var g0 := 0.0
	var lean := 0.0
	var length := 0.0
	var mouth := Rect2()
	if over_s > MIN_FACE and over_x < 0.0:
		axis = 0
		g0 = -over_x
		length = over_s
		mouth = Rect2(minf(ra.end.x, rb.end.x), maxf(ra.position.y, rb.position.y), g0, over_s)
	elif over_x > MIN_FACE and over_s < 0.0:
		axis = 1
		g0 = -over_s
		length = over_x
		var lo_frame := float(A["frame"]) if ra.position.y < rb.position.y else float(B["frame"])
		var hi_frame := float(B["frame"]) if ra.position.y < rb.position.y else float(A["frame"])
		lean = (hi_frame - lo_frame) / radius
		mouth = Rect2(maxf(ra.position.x, rb.position.x), minf(ra.end.y, rb.end.y), over_x, g0)
	else:
		return {}
	var h_lo := maxf(float(A["y0"]), float(B["y0"]))
	var h_hi := minf(float(A["y1"]), float(B["y1"]))
	if h_hi - h_lo <= MIN_SHARED or h_hi <= CityPlan.STEP_H:
		return {}
	var low_top: Dictionary = A if float(A["y1"]) <= float(B["y1"]) else B
	return {"a": int(A["b"]), "b": int(B["b"]), "ta": int(A["t"]), "tb": int(B["t"]), "ka": str(A["kind"]), "kb": str(B["kind"]),
			"axis": axis, "w_lo": g0 - lean * h_lo, "w_hi": g0 - lean * h_hi,
			"w8": g0 - lean * minf(h_lo + CityPlan.MECH_TOP, h_hi), "h_lo": h_lo, "h_hi": h_hi, "length": length, "mouth": mouth,
			"ground": h_lo < CityPlan.STEP_H, "stand": bool(low_top["stand"])}


## Whether gap g has a width in [BAND_LO, BAND_HI) somewhere over its height.
static func in_band(g: Dictionary) -> bool:
	return float(g["w_hi"]) < BAND_HI and float(g["w_lo"]) >= BAND_LO


## The gaps of plan in the band.
static func band(plan: CityPlan) -> Array:
	var out := []
	for g: Dictionary in gaps(plan, BAND_HI):
		if in_band(g):
			out.append(g)
	return out


## One line describing gap g of plan.
static func describe(plan: CityPlan, g: Dictionary) -> String:
	var m: Rect2 = g["mouth"]
	return "%s%d/%s%d %s w %.2f..%.2f (8m %.2f) h %.1f..%.1f len %.1f at x %.1f..%.1f s %.1f..%.1f%s" % [
			plan.buildings[int(g["a"])]["style"], int(g["ta"]), plan.buildings[int(g["b"])]["style"], int(g["tb"]),
			"across x" if int(g["axis"]) == 0 else "across s", g["w_lo"], g["w_hi"], g["w8"], g["h_lo"], g["h_hi"], g["length"],
			m.position.x, m.end.x, m.position.y, m.end.y, "" if g["ground"] else " (upper)"]
