class_name CityStreets
extends RefCounted
## Everything between the buildings, as flat-shaded geometry on the faceted ring deck: the deck, road surfaces and
## markings, gutters, curbs, sidewalks with corner ramps, open lots and the park, fixed street furniture and the prop shapes, the ceiling (underside
## of the next deck: panels, ribs, girders, light strips) and a low-detail backdrop past the district's edge.
## Cross-section of a street, from the centre line out:
##   lane | parking strip | gutter (dark, 0.5) | curb (pale, 0.3, +0.2 m) | furnishing band (trees, lamps; 1.3) |
##   walkway (2.4) | building line
## At every corner the curb drops in a ramp lined up with the crosswalk.

const CURB := CityPlan.CURB_H
const RAMP_A := 2.1          ## ramp span along the block edge, measured from the corner
const RAMP_B := 4.5
## DECALS (docs/design/city-geometry-audit.md): flat patches and markings without collision lie on their surface in
## fixed layers 2 cm apart, never closer (closer than that, two flat-shaded faces of different colours shimmer at game
## distances; tools/geometry_audit/ checks it):
##   layer 1 DECAL_PATCH  patches on the bare surface: gutters, the avenue's tan lane, parking strips, rail ballast, a
##                        median's lawn, an open lot's surface (on the sidewalk)
##   layer 2 DECAL_LINE   markings over layer 1 or the surface: lines, dashes, zebras, stop lines, parking ticks, a ramp's
##                        lines, the gate's hazard stripes; an open lot's paths and court lines
##   layer 3 DECAL_TOP    over everything: the mission's zone rings (MissionProps, 0.06), a park's central square
const DECAL_PATCH := 0.02
const DECAL_LINE := 0.04
const DECAL_TOP := 0.06
const MARK := DECAL_LINE     ## markings sit this far above the road
const BACK_S := 150.0        ## backdrop reach along the arc, each way
const BACK_X := 120.0
const HOLE_RAIL := 1.2       ## railing on that curb (no collision)
const RAIL_GAUGE := 1.435
const TREE_LEAVES := [["leaf_dark", "leaf", "leaf_light"], ["leaf_dark", "leaf_dark", "leaf"], ["leaf", "leaf_light", "leaf_light"]]


# --- Ground ----------------------------------------------------------------------------------------------

## Everything on the deck's surface. The floor holes are left out of all of it (CityGeo.holes) and edged afterwards.
static func ground(geo: CityGeo, plan: CityPlan) -> void:
	for part in ground_parts(plan):
		ground_part(geo, plan, part)


## ground() split into ground_parts(plan) calls, made in order 0, 1, ... into the same geo (CityDistrict's incremental
## build): the same triangles in the same order as one call. 0: the asphalt; then one part per road along s (roads_x);
## then the cross roads; the blocks; open lots, the floor holes' edges and their soffits.
static func ground_parts(plan: CityPlan) -> int:
	return plan.roads_x.size() + 4


static func ground_part(geo: CityGeo, plan: CityPlan, part: int) -> void:
	var nx := plan.roads_x.size()
	if part == 0:
		var e := plan.extent
		geo.holes = plan.floor_cuts()
		geo.tag("deck")
		geo.g_rect(e.position.x, e.end.x, e.position.y, e.end.y, 0.0, CityPalette.c("asphalt"))
	elif part <= nx:
		var i := part - 1
		if plan.roads_x[i]["kind"] == "spine":
			_spine(geo, plan)
		else:
			_road(geo, plan.roads_x[i], plan.roads_s, false, true, _line_forms(plan, "s", i))
	elif part == nx + 1:
		for j in plan.roads_s.size():
			_road(geo, plan.roads_s[j], plan.roads_x, true, true, _line_forms(plan, "x", j))
	elif part == nx + 2:
		geo.tag("block")
		for bi in plan.blocks.size():
			if plan.forms.is_empty():
				_block(geo, plan.blocks[bi]["rect"])
			else:
				var flush: Array[bool] = []
				for side in 4:
					flush.append(plan.block_side_form(bi, side) == "none")
				_block(geo, plan.blocks[bi]["rect"], flush)
		if not plan.raised.is_empty():
			geo.tag("form.raised")
			for q: Dictionary in plan.raised:
				_raised(geo, q)
	elif part == nx + 3:
		var cuts := geo.holes
		geo.tag("open_lot")
		for l: Dictionary in plan.lots:
			if l["kind"] == "open":
				_open_lot(geo, l)
		# Downtown: a plaza base's ground, a pillar's plaza, an arcade's gallery floor (looks only: CityPlan `paving`).
		geo.tag("dt_paving")
		for b: Dictionary in plan.buildings:
			for r: Rect2 in b.get("paving", []):
				_plaza_paving(geo, r.grow(-0.6))
		geo.tag("alley")
		for a: Dictionary in plan.alleys:
			_alley(geo, a)
		geo.tag("floor_hole")
		for o in cuts:
			_floor_hole(geo, o, plan.site.slab, plan.ramp_mouth(o))
		geo.tag("soffit")
		_soffits(geo, cuts, plan.site.slab)


## A rectangle on the road. `swap` false: u is x (across a road that runs along s), v is s. True: the other way round.
static func _r(geo: CityGeo, swap: bool, u0: float, u1: float, v0: float, v1: float, col: Color, h: float = MARK) -> void:
	if swap:
		geo.g_rect(v0, v1, u0, u1, h, col)
	else:
		geo.g_rect(u0, u1, v0, v1, h, col)


## The forms of the segments of road `line` along `axis` (CityPlan.seg_form), [] when every one is a street.
static func _line_forms(plan: CityPlan, axis: String, line: int) -> Array:
	if plan.forms.is_empty():
		return []
	var out := []
	var n := (plan.roads_s.size() if axis == "s" else plan.roads_x.size()) - 1
	for index in n:
		out.append(plan.seg_form(axis, line, index))
	return out


## `zebra` false: the crossings are drawn by the caller (the spine draws them across all its lanes at once). `forms`: the
## form of each segment (city-variety.md; [] = all streets): a lane, a pedestrian street or nothing (a superblock's court,
## drawn with the blocks) instead of the street.
static func _road(geo: CityGeo, road: Dictionary, crossings: Array, swap: bool, zebra: bool = true, forms: Array = []) -> void:
	var a: float = road["a"]
	var b: float = road["b"]
	var mid := (a + b) * 0.5
	var avenue: bool = road["kind"] == "avenue"
	var white := CityPalette.c("marking")
	for j in crossings.size() - 1:
		var v0: float = crossings[j]["b"]
		var v1: float = crossings[j + 1]["a"]
		var form: String = forms[j] if j < forms.size() else "street"
		if form != "street":
			_form_segment(geo, form, a, b, v0, v1, swap)
			continue
		# Gutters along both curbs.
		if zebra:
			geo.tag("road.gutter")
			_r(geo, swap, a, a + 0.5, v0, v1, CityPalette.c("asphalt_dark"), DECAL_PATCH)
			_r(geo, swap, b - 0.5, b, v0, v1, CityPalette.c("asphalt_dark"), DECAL_PATCH)
		# Zebra crossings and stop lines at both ends.
		geo.tag("road.zebra_stop")
		for end in 2:
			if zebra:
				_zebra(geo, swap, a, b, v0 + 1.8 if end == 0 else v1 - 4.8)
			var s0 := v0 + 5.6 if end == 0 else v1 - 6.0
			var low_half := (end == 0) == swap
			if low_half:
				_r(geo, swap, a + 0.5, mid - (1.7 if avenue else 0.1), s0, s0 + 0.4, white)
			else:
				_r(geo, swap, mid + (1.7 if avenue else 0.1), b - 0.5, s0, s0 + 0.4, white)
		var m0 := v0 + 7.0
		var m1 := v1 - 7.0
		if m1 - m0 < 4.0:
			continue
		if avenue:
			# Tan centre carriageway, a planted median, dashed lane lines, solid edge lines.
			geo.tag("road.lane_tan")
			_r(geo, swap, mid - 5.2, mid + 5.2, v0, v1, CityPalette.c("lane_tan"), DECAL_PATCH)
			geo.tag("road.median")
			_median(geo, swap, mid - 1.5, mid + 1.5, m0 + 2.0, m1 - 2.0)
			geo.tag("road.lines")
			_dashes(geo, swap, mid - 5.2, m0, m1, 3.0, 7.0, white)
			_dashes(geo, swap, mid + 5.2, m0, m1, 3.0, 7.0, white)
			_r(geo, swap, mid - 1.95, mid - 1.8, m0, m1, white)
			_r(geo, swap, mid + 1.8, mid + 1.95, m0, m1, white)
			_r(geo, swap, a + 0.9, a + 1.05, m0, m1, white)
			_r(geo, swap, b - 1.05, b - 0.9, m0, m1, white)
		else:
			# Parking strips with bay ticks, a dashed centre line.
			geo.tag("road.parking")
			for k in 2:
				var p0 := a + 0.5 if k == 0 else b - 2.8
				_r(geo, swap, p0, p0 + 2.3, m0, m1, CityPalette.c("asphalt_light"), DECAL_PATCH)
				var edge := p0 + 2.3 if k == 0 else p0 - 0.12
				_r(geo, swap, edge, edge + 0.12, m0, m1, white)
				var t := m0
				while t <= m1 + 0.01:
					_r(geo, swap, p0, p0 + 2.3, t - 0.06, t + 0.06, white)
					t += (m1 - m0) / maxf(round((m1 - m0) / 6.0), 1.0)
			geo.tag("road.lines")
			_dashes(geo, swap, mid, m0, m1, 2.5, 6.0, white)


## One segment of a road (a..b across, v0..v1 between its crossings) in a form other than a street (city-variety.md):
##   lane        an 8 m one-lane carriageway in the middle of the strip: gutters, solid edge lines, a zebra and a stop line
##               at each end (vehicles pass), no parking, no centre line; the raised planting bands beside it are drawn
##               with the blocks (CityPlan.raised)
##   pedestrian  paved in the plaza colour over the whole strip with bands across it, no gutters, no zebras, no stop lines
##               (no vehicles); the blocks' curbs stay as its one low step
##   none        nothing: the superblock's court covers it (drawn with the blocks)
static func _form_segment(geo: CityGeo, form: String, a: float, b: float, v0: float, v1: float, swap: bool) -> void:
	var white := CityPalette.c("marking")
	var mid := (a + b) * 0.5
	match form:
		"lane":
			var la := mid - RoadForms.LANE_W * 0.5
			var lb := mid + RoadForms.LANE_W * 0.5
			geo.tag("road.gutter")
			_r(geo, swap, la, la + 0.5, v0, v1, CityPalette.c("asphalt_dark"), DECAL_PATCH)
			_r(geo, swap, lb - 0.5, lb, v0, v1, CityPalette.c("asphalt_dark"), DECAL_PATCH)
			geo.tag("road.zebra_stop")
			_zebra(geo, swap, la - 0.4, lb + 0.4, v0 + 1.8)
			_zebra(geo, swap, la - 0.4, lb + 0.4, v1 - 4.8)
			_r(geo, swap, la + 0.5, lb - 0.5, v0 + 5.6, v0 + 6.0, white)
			_r(geo, swap, la + 0.5, lb - 0.5, v1 - 6.0, v1 - 5.6, white)
			var m0 := v0 + 7.0
			var m1 := v1 - 7.0
			if m1 - m0 >= 4.0:
				geo.tag("road.lines")
				_r(geo, swap, la + 0.75, la + 0.9, m0, m1, white)
				_r(geo, swap, lb - 0.9, lb - 0.75, m0, m1, white)
		"pedestrian":
			geo.tag("road.pedestrian")
			_r(geo, swap, a, b, v0, v1, CityPalette.c("plaza"), DECAL_PATCH)
			var n := maxi(int((v1 - v0) / 4.0), 1)
			for i in n:
				if i % 2 == 0:
					var c0 := v0 + (v1 - v0) * float(i) / float(n)
					_r(geo, swap, a + 0.6, b - 0.6, c0 + 0.3, c0 + (v1 - v0) / float(n) - 0.3, CityPalette.c("plaza_alt"), DECAL_LINE)
		_:
			pass


## Ground a road form raises to the sidewalk (CityPlan.raised; solid, CityDistrict._col_walls): a superblock's court
## (sidewalk-level paving across the strip, a curb face where it meets each crossing, nothing where it joins the blocks)
## or a lane's planting band (a curb on the carriageway side and the ends, planting on top).
static func _raised(geo: CityGeo, q: Dictionary) -> void:
	var r: Rect2 = q["rect"]
	var along_s := int(q["seg"]) < 65536          # the segment's road runs along s
	var curb := CityPalette.c("curb")
	var c := 0.3
	if q["kind"] == "court":
		if along_s:
			geo.g_rect(r.position.x, r.end.x, r.position.y, r.position.y + c, CURB, curb)
			geo.g_rect(r.position.x, r.end.x, r.end.y - c, r.end.y, CURB, curb)
			geo.g_rect(r.position.x, r.end.x, r.position.y + c, r.end.y - c, CURB, CityPalette.c("sidewalk"))
			geo.g_wall_s(r.position.y, r.position.x, r.end.x, 0.0, CURB, -1.0, curb)
			geo.g_wall_s(r.end.y, r.position.x, r.end.x, 0.0, CURB, 1.0, curb)
		else:
			geo.g_rect(r.position.x, r.position.x + c, r.position.y, r.end.y, CURB, curb)
			geo.g_rect(r.end.x - c, r.end.x, r.position.y, r.end.y, CURB, curb)
			geo.g_rect(r.position.x + c, r.end.x - c, r.position.y, r.end.y, CURB, CityPalette.c("sidewalk"))
			geo.g_wall_x(r.position.x, r.position.y, r.end.y, 0.0, CURB, -1.0, curb)
			geo.g_wall_x(r.end.x, r.position.y, r.end.y, 0.0, CURB, 1.0, curb)
		_plaza_paving(geo, r.grow(-1.2))
		return
	# A band: the carriageway is on its high side (side 0) or its low side (side 1), across the road.
	var low := int(q.get("side", 0)) == 1
	if along_s:
		var xc := r.position.x if low else r.end.x
		var xi := r.position.x + c if low else r.end.x - c
		geo.g_rect(minf(xc, xi), maxf(xc, xi), r.position.y, r.end.y, CURB, curb)
		geo.g_rect(r.position.x + (c if low else 0.0), r.end.x - (0.0 if low else c), r.position.y, r.end.y, CURB, CityPalette.c("planting"))
		geo.g_wall_x(xc, r.position.y, r.end.y, 0.0, CURB, -1.0 if low else 1.0, curb)
		geo.g_wall_s(r.position.y, r.position.x, r.end.x, 0.0, CURB, -1.0, curb)
		geo.g_wall_s(r.end.y, r.position.x, r.end.x, 0.0, CURB, 1.0, curb)
	else:
		var sc := r.position.y if low else r.end.y
		var si := r.position.y + c if low else r.end.y - c
		geo.g_rect(r.position.x, r.end.x, minf(sc, si), maxf(sc, si), CURB, curb)
		geo.g_rect(r.position.x, r.end.x, r.position.y + (c if low else 0.0), r.end.y - (0.0 if low else c), CURB, CityPalette.c("planting"))
		geo.g_wall_s(sc, r.position.x, r.end.x, 0.0, CURB, -1.0 if low else 1.0, curb)
		geo.g_wall_x(r.position.x, r.position.y, r.end.y, 0.0, CURB, -1.0, curb)
		geo.g_wall_x(r.end.x, r.position.y, r.end.y, 0.0, CURB, 1.0, curb)


static func _zebra(geo: CityGeo, swap: bool, a: float, b: float, c0: float) -> void:
	var u := a + 0.9
	while u + 0.55 <= b - 0.9:
		_r(geo, swap, u, u + 0.55, c0, c0 + 3.0, CityPalette.c("marking"))
		u += 1.1


# --- The transit spine (docs/design/city-spine.md sections 2 and 3) ---------------------------------------------
# Right-hand traffic, two-way roads, one lane per direction: a vehicle going +s drives in the -x half of its road
# (LifeTraffic does the same). Each spine lane gets one of five looks on a deck (spine_lanes):
#   main       the avenue lane: edge lines, a planted median in the centre strip that becomes a left-turn pocket for the
#              last CityDims.AV_POCKET m before each junction (left arrow), the through lane's straight + right arrow, a
#              stop line across lane + pocket, a zebra behind it; dashed guide lines carry its edges across each box;
#              a stop line DOOR_STOP before a road door in a bulkhead. Split across its width: CityDims.avenue_split.
#   tram       the rail lane on the tram deck (deck 0): one track on its centre line, a yellow keep-clear hatch in
#              every junction box as wide as the strip
#   verge      the rail lane on every other deck: a planted strip like the median, broken at the junctions
#   service    a ramp lane with a ramp mouth on this deck (a cut going down or a ramp landing from above): two-way, the
#              ramp's own edge lines and dashed centre line, a stop line, zebra and arrow before each junction (a down
#              arrow in the descending lane before the junction the ramp leaves from; a merge arrow before the last
#              junction ahead of a bulkhead), hatched over its last SVC_END m before a bulkhead
#   promenade  a ramp lane without one: paved, no road markings
# Plus, from the spine's part: the cross streets' combined arrows on their approach to the spine, and a keep-clear apron
# in front of each freight lift door that faces the spine. Everything is first laid out as data (spine_layout, read by
# tests/test_spine_markings.gd), then drawn by _spine. Zebras are per roadway: on the main road and service roads only.
const STOP_AT := 6.0         ## a stop line's back edge, metres before the junction box (STOP_D deep: 5.6..6.0)
const STOP_D := 0.4
const ZEBRA_AT := CityDims.ZEBRA_AT     ## a zebra ZEBRA_D deep from this far off the box (1.8..4.8)
const ZEBRA_D := CityDims.ZEBRA_D
const ARROW_AT := 11.5       ## an arrow's middle this far before the box (its tip 2.5 m behind the stop line)
const ARROW_L := 6.0         ## an arrow glyph's length (tail -3 .. tip +3 about its middle)
const LINE_W := 0.15
const SVC_LINE := 0.9        ## a service road's edge lines this far in from its lane's edges (the ramp's own lines)
const SVC_END := 20.0        ## a service road ends this far short of a bulkhead wall (hatched)
const DOOR_STOP := 8.0       ## the stop line before a road door in a bulkhead
const CROSS_LANE := 4.45     ## a cross street's lane centre out from its curb (as LifeTraffic.STREET_LANE)
const TRACK_BALLAST := 4.4   ## the tram track's ballast bed, at most this wide
const HATCH_PITCH := 1.6     ## a keep-clear hatch: 45 degree stripes this far apart (measured along x)
const HATCH_STRIPE := 0.7
const HATCH_EDGE := 0.15
const LIFT_DOOR_W := CityDims.LIFT_DOOR_W    ## the freight lift door's width (CityBuildings._pillar)


## The spine road of the plan (roads_x entry of kind "spine"), {} for a district on its own.
static func spine_road(plan: CityPlan) -> Dictionary:
	for r: Dictionary in plan.roads_x:
		if r["kind"] == "spine":
			return r
	return {}


## Whether the tram strip carries track on this deck (CityDims.has_track: the tram deck, a strip of kind "rail").
static func has_track(plan: CityPlan) -> bool:
	return CityDims.has_track(plan)


## The ramp parts of this deck that lie in the lane a..b.
static func lane_ramps(plan: CityPlan, a: float, b: float) -> Array:
	var out := []
	for r: Dictionary in plan.ramps:
		if absf(float(r["x0"]) - a) < 0.01 and absf(float(r["x1"]) - b) < 0.01:
			out.append(r)
	return out


## The spine's lanes on this deck, west to east: {lane id: {a, b, kind: main | tram | verge | service | promenade}}.
static func spine_lanes(plan: CityPlan) -> Dictionary:
	var out := {}
	var road := spine_road(plan)
	if road.is_empty():
		return out
	for l: Dictionary in road["lanes"]:
		var id := str(l["lane"])
		var a := float(l["a"])
		var b := float(l["b"])
		var kind := "main"
		if id == "rail":
			kind = "tram" if has_track(plan) else "verge"
		elif id.begins_with("ramp"):
			kind = "promenade" if lane_ramps(plan, a, b).is_empty() else "service"
		out[id] = {"a": a, "b": b, "kind": kind}
	return out


## Every marking of the spine on this deck as data: {lanes (spine_lanes), marks: [{kind, lane, ...}]}. Kinds:
##   line / stop / gutter / median / verge / ballast / promenade / zebra   {rect}; stop: + dir (travel along s, or along x
##                        for a cross street), junction (roads_s index), door (true: before a bulkhead's road door)
##   dash / guide         {u, v0, v1, len, pitch}: a dashed line along s at x = u (guide: inside a junction box)
##   hatch                {rect, color (yellow | white), what (tram_box | svc_end | lift_apron | nose), h}
##   arrow                {at, fwd, glyph (straight_right | left | down | merge | combined), junction}
##   track                {x, s0, s1}
## lane: a spine lane id, "cross" (a cross street's arrow) or "lift" (a lift door's apron).
static func spine_layout(plan: CityPlan) -> Dictionary:
	var lanes := spine_lanes(plan)
	var marks: Array = []
	if lanes.is_empty() or plan.roads_s.size() < 2:
		return {"lanes": lanes, "marks": marks}
	var walls := end_walls(plan)
	for id: String in lanes:
		var ln: Dictionary = lanes[id]
		match str(ln["kind"]):
			"main":
				_main_marks(plan, ln, walls, marks)
			"tram":
				_tram_marks(plan, ln, marks)
			"verge":
				_verge_marks(plan, ln, marks)
			"service":
				_service_marks(plan, id, ln, walls, marks)
			_:
				_promenade_marks(plan, id, ln, marks)
	_cross_marks(plan, marks)
	_lift_marks(plan, marks)
	return {"lanes": lanes, "marks": marks}


## The bulkheads at the spine's two ends: {roads_s index of the cross road against the wall (0 or last): {at (the wall's
## s), gates}}: the walls across the arc (whatever they are dressed as: a bulkhead, a farm).
static func end_walls(plan: CityPlan) -> Dictionary:
	var out := {}
	for w: Dictionary in plan.boundary():
		if int(w["side"]) < 2:
			continue
		out[0 if int(w["side"]) == 3 else plan.roads_s.size() - 1] = {"at": float(w["at"]), "gates": w["gates"]}
	return out


## Spine segment j: the s range between junction boxes j and j + 1.
static func _seg(plan: CityPlan, j: int) -> Vector2:
	return Vector2(float(plan.roads_s[j]["b"]), float(plan.roads_s[j + 1]["a"]))


## Junction box j's s range (its cross road).
static func _box(plan: CityPlan, j: int) -> Vector2:
	return Vector2(float(plan.roads_s[j]["a"]), float(plan.roads_s[j]["b"]))


## The s range d0..d1 metres off the box at end `end` (0: v.x, 1: v.y) of segment v, toward the segment's middle.
static func _near(v: Vector2, end: int, d0: float, d1: float) -> Vector2:
	return Vector2(v.x + d0, v.x + d1) if end == 0 else Vector2(v.y - d1, v.y - d0)


static func _mk(kind: String, lane: String, rect: Rect2, more: Dictionary = {}) -> Dictionary:
	var m := {"kind": kind, "lane": lane, "rect": rect}
	m.merge(more)
	return m


static func _arrow_mark(lane: String, at: Vector2, fwd: Vector2, glyph: String, junction: int) -> Dictionary:
	return {"kind": "arrow", "lane": lane, "at": at, "fwd": fwd, "glyph": glyph, "junction": junction}


static func _main_marks(plan: CityPlan, ln: Dictionary, walls: Dictionary, marks: Array) -> void:
	var a := float(ln["a"])
	var b := float(ln["b"])
	var sp := CityDims.avenue_split(b - a)
	var xl0 := a + float(sp["edge"])          # the +s lane: xl0..xl1; centre strip xl1..xr0; the -s lane xr0..xr1
	var xl1 := xl0 + float(sp["lane"])
	var xr1 := b - float(sp["edge"])
	var xr0 := xr1 - float(sp["lane"])
	var mid := (a + b) * 0.5
	var centres := CityDims.avenue_lanes(Vector2(a, b))
	var ns := plan.roads_s.size()
	for j in ns - 1:
		var v := _seg(plan, j)
		var l0 := v.x + STOP_AT
		var l1 := v.y - STOP_AT
		if l1 - l0 > 1.0:
			for x0: float in [xl0 - LINE_W, xl1, xr0 - LINE_W, xr1]:
				marks.append(_mk("line", "avenue", Rect2(x0, l0, LINE_W, l1 - l0)))
		var med := CityDims.avenue_median(Vector2(a, b), v.x, v.y)
		if med.has_area():
			marks.append(_mk("median", "avenue", med))
		elif l1 - l0 > 10.0:
			# No room for a median: the two pockets meet, and a hatched nose keeps them apart.
			var c := (v.x + v.y) * 0.5
			marks.append(_mk("hatch", "avenue", Rect2(xl1 + LINE_W, c - 3.0, xr0 - xl1 - 2.0 * LINE_W, 6.0),
					{"color": "white", "what": "nose", "h": MARK}))
		for end in 2:
			var dir := -1.0 if end == 0 else 1.0
			var jn := j + end
			var z := _near(v, end, ZEBRA_AT, ZEBRA_AT + ZEBRA_D)
			marks.append(_mk("zebra", "avenue", Rect2(a, z.x, b - a, ZEBRA_D), {"junction": jn}))
			var st := _near(v, end, STOP_AT - STOP_D, STOP_AT)
			var sx := Vector2(xl0, xr0) if dir > 0.0 else Vector2(xl1, xr1)
			marks.append(_mk("stop", "avenue", Rect2(sx.x, st.x, sx.y - sx.x, STOP_D), {"dir": dir, "junction": jn, "door": false}))
			if (v.y - v.x) * 0.5 >= ARROW_AT + ARROW_L * 0.5:
				var s := _near(v, end, ARROW_AT, ARROW_AT).x
				var fwd := Vector2(0.0, dir)
				marks.append(_arrow_mark("avenue", Vector2(centres.x if dir > 0.0 else centres.y, s), fwd, "straight_right", jn))
				marks.append(_arrow_mark("avenue", Vector2(mid, s), fwd, "left", jn))
	for j in ns:
		var bx := _box(plan, j)
		for u: float in [xl0 - LINE_W * 0.5, xr1 + LINE_W * 0.5]:
			marks.append({"kind": "guide", "lane": "avenue", "u": u, "v0": bx.x, "v1": bx.y, "len": 1.0, "pitch": 2.5, "junction": j})
	# Road doors in the bulkheads: a stop line DOOR_STOP before the door, across the door-bound half (the hatched keep-clear
	# box in front of the door is the wall's: CityWalls._gate).
	for jn: int in walls:
		var w: Dictionary = walls[jn]
		var at := float(w["at"])
		var inward := 1.0 if jn == 0 else -1.0
		var dir := -inward
		var half := Vector2(xl0, mid) if dir > 0.0 else Vector2(mid, xr1)
		for g: Dictionary in w["gates"]:
			var x0 := maxf(half.x, float(g["a"]))
			var x1 := minf(half.y, float(g["b"]))
			if x1 - x0 < 1.0:
				continue
			var s0 := at + inward * DOOR_STOP
			marks.append(_mk("stop", "avenue", Rect2(x0, minf(s0, s0 + inward * STOP_D), x1 - x0, STOP_D),
					{"dir": dir, "junction": jn, "door": true}))
			break


static func _tram_marks(plan: CityPlan, ln: Dictionary, marks: Array) -> void:
	var a := float(ln["a"])
	var b := float(ln["b"])
	var mid := (a + b) * 0.5
	var bw := minf(b - a - 1.2, TRACK_BALLAST)
	var ns := plan.roads_s.size()
	for j in ns - 1:
		var v := _seg(plan, j)
		marks.append(_mk("ballast", "rail", Rect2(mid - bw * 0.5, v.x, bw, v.y - v.x)))
	marks.append({"kind": "track", "lane": "rail", "x": mid, "s0": float(plan.roads_s[0]["a"]), "s1": float(plan.roads_s[ns - 1]["b"])})
	for j in ns:
		var bx := _box(plan, j)
		marks.append(_mk("hatch", "rail", Rect2(a, bx.x, b - a, bx.y - bx.x), {"color": "yellow", "what": "tram_box", "junction": j, "h": MARK}))


static func _verge_marks(plan: CityPlan, ln: Dictionary, marks: Array) -> void:
	var a := float(ln["a"])
	var b := float(ln["b"])
	for j in plan.roads_s.size() - 1:
		var v := _seg(plan, j)
		var g := CityDims.verge_rect(a, b, v.x, v.y)      # clear of the zebras beside it, where the walkers cross
		if g.has_area():
			marks.append(_mk("verge", "rail", g))


static func _promenade_marks(plan: CityPlan, id: String, ln: Dictionary, marks: Array) -> void:
	var a := float(ln["a"])
	var b := float(ln["b"])
	for j in plan.roads_s.size() - 1:
		var v := _seg(plan, j)
		marks.append(_mk("promenade", id, Rect2(a, v.x, b - a, v.y - v.x)))


## The s ranges of service lane a..b taken by its ramp: the floor cuts in it (a top part dives there) and a bottom part's
## drawn ribbon (on its slope run).
static func lane_taken(plan: CityPlan, a: float, b: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if plan.site != null:
		for o in plan.floor_cuts():
			if o.end.x > a + 0.01 and o.position.x < b - 0.01:
				out.append(Vector2(o.position.y, o.end.y))
	for r: Dictionary in lane_ramps(plan, a, b):
		if r["role"] == "bottom":
			out.append(ramp_span(r, plan.site.slab, true))
	return out


static func _free(taken: Array[Vector2], r: Vector2) -> bool:
	for t in taken:
		if r.y > t.x + 0.01 and r.x < t.y - 0.01:
			return false
	return true


static func _free_spans(taken: Array[Vector2], lo: float, hi: float) -> Array[Vector2]:
	var spans: Array[Vector2] = [Vector2(lo, hi)]
	for t in taken:
		var next: Array[Vector2] = []
		for sp in spans:
			if t.y <= sp.x or t.x >= sp.y:
				next.append(sp)
				continue
			if t.x > sp.x:
				next.append(Vector2(sp.x, t.x))
			if t.y < sp.y:
				next.append(Vector2(t.y, sp.y))
		spans = next
	return spans


## Whether traffic going `dir` along s through junction box jn drives on into the cut of one of the ramps whose runs are
## listed (CityDims.ramp_run of the lane's top parts): the cut starts inside the box or within RAMP_MOUTH_REACH past it
## (the plan's slope run starts a few metres past the box, R2.17).
const RAMP_MOUTH_REACH := 20.0


static func _down_at(plan: CityPlan, runs: Array[Vector2], jn: int, dir: float) -> bool:
	var bx := _box(plan, jn)
	var near := bx.x if dir > 0.0 else bx.y
	for run in runs:
		if signf(run.y - run.x) != dir:
			continue
		var d := (run.x - near) * dir
		if d >= -0.01 and d <= (bx.y - bx.x) + RAMP_MOUTH_REACH:
			return true
	return false


static func _service_marks(plan: CityPlan, id: String, ln: Dictionary, walls: Dictionary, marks: Array) -> void:
	var a := float(ln["a"])
	var b := float(ln["b"])
	var mid := (a + b) * 0.5
	var e0 := a + SVC_LINE
	var e1 := b - SVC_LINE
	var road := spine_road(plan)
	var taken := lane_taken(plan, a, b)
	var runs: Array[Vector2] = []
	for r: Dictionary in lane_ramps(plan, a, b):
		if r["role"] == "top":
			runs.append(CityDims.ramp_run(plan, r))
	var ns := plan.roads_s.size()
	for j in ns - 1:
		var v := _seg(plan, j)
		if absf(a - float(road["a"])) < 0.01:
			marks.append(_mk("gutter", id, Rect2(a, v.x, 0.5, v.y - v.x)))
		if absf(b - float(road["b"])) < 0.01:
			marks.append(_mk("gutter", id, Rect2(b - 0.5, v.x, 0.5, v.y - v.x)))
		var lo := v.x + STOP_AT
		var hi := v.y - STOP_AT
		var dead := [false, false]
		for end in 2:
			var jn := j + end
			if not walls.has(jn):
				continue
			# The end against a bulkhead: no door there, so the road stops SVC_END short of the wall, hatched.
			dead[end] = true
			var inward := 1.0 if jn == 0 else -1.0
			var stop_s := float(walls[jn]["at"]) + inward * SVC_END
			var edge := v.x if end == 0 else v.y
			if (stop_s - edge) * inward > 1.0:
				marks.append(_mk("hatch", id, Rect2(e0, minf(edge, stop_s), e1 - e0, absf(stop_s - edge)),
						{"color": "white", "what": "svc_end", "junction": jn, "h": MARK}))
				marks.append(_mk("line", id, Rect2(e0, stop_s if inward > 0.0 else stop_s - LINE_W, e1 - e0, LINE_W)))
				if end == 0:
					lo = maxf(lo, stop_s)
				else:
					hi = minf(hi, stop_s)
		for spn in _free_spans(taken, lo, hi):
			if spn.y - spn.x < 1.0:
				continue
			marks.append(_mk("line", id, Rect2(e0, spn.x, LINE_W, spn.y - spn.x)))
			marks.append(_mk("line", id, Rect2(e1 - LINE_W, spn.x, LINE_W, spn.y - spn.x)))
			marks.append({"kind": "dash", "lane": id, "u": mid, "v0": spn.x, "v1": spn.y, "len": 2.5, "pitch": 6.0})
		for end in 2:
			if dead[end]:
				continue
			var dir := -1.0 if end == 0 else 1.0
			var jn := j + end
			var z := _near(v, end, ZEBRA_AT, ZEBRA_AT + ZEBRA_D)
			if _free(taken, z):
				marks.append(_mk("zebra", id, Rect2(a, z.x, b - a, ZEBRA_D), {"junction": jn}))
			var st := _near(v, end, STOP_AT - STOP_D, STOP_AT)
			if _free(taken, st):
				var sx := Vector2(e0 + LINE_W, mid - 0.1) if dir > 0.0 else Vector2(mid + 0.1, e1 - LINE_W)
				marks.append(_mk("stop", id, Rect2(sx.x, st.x, sx.y - sx.x, STOP_D), {"dir": dir, "junction": jn, "door": false}))
			var ar := _near(v, end, ARROW_AT - ARROW_L * 0.5, ARROW_AT + ARROW_L * 0.5)
			if (v.y - v.x) * 0.5 >= ARROW_AT + ARROW_L * 0.5 and _free(taken, ar):
				var glyph := "straight_right"
				if _down_at(plan, runs, jn, dir):
					glyph = "down"
				elif walls.has(jn + int(dir)):
					glyph = "merge"     # straight on is the hatched dead end before the bulkhead: turn off here
				var x := (e0 + LINE_W + mid) * 0.5 if dir > 0.0 else (mid + e1 - LINE_W) * 0.5
				marks.append(_arrow_mark(id, Vector2(x, _near(v, end, ARROW_AT, ARROW_AT).x), Vector2(0.0, dir), glyph, jn))


## The cross streets' approaches to the spine: one combined arrow in the approach lane (the stop line and the zebra are
## the street's own: _road).
static func _cross_marks(plan: CityPlan, marks: Array) -> void:
	if plan.section == null:
		return
	var road := spine_road(plan)
	var sl := plan.section.spine_line
	for j in plan.roads_s.size():
		var cr: Dictionary = plan.roads_s[j]
		for side in 2:
			var idx := sl - 1 if side == 0 else sl       # the cross street's segment west / east of the spine
			if idx < 0 or idx + 1 >= plan.roads_x.size():
				continue
			if not plan.forms.is_empty() and plan.seg_form("x", j, idx) != "street":
				continue
			var near := float(road["a"]) if side == 0 else float(road["b"])
			var far := float(plan.roads_x[idx]["b"]) if side == 0 else float(plan.roads_x[idx + 1]["a"])
			if absf(near - far) * 0.5 < ARROW_AT + ARROW_L * 0.5:
				continue
			var dir := 1.0 if side == 0 else -1.0       # going +x into the spine from the west, -x from the east
			var s := float(cr["b"]) - CROSS_LANE if dir > 0.0 else float(cr["a"]) + CROSS_LANE
			marks.append(_arrow_mark("cross", Vector2(near - dir * ARROW_AT, s), Vector2(dir, 0.0), "combined", j))


## A hatched keep-clear apron in front of every freight lift door that faces the spine: the door's width, from the door to
## the block's curb (where the service road or promenade begins), on the sidewalk / plaza.
static func _lift_marks(plan: CityPlan, marks: Array) -> void:
	for r: Rect2 in CityDims.lift_aprons(plan):
		marks.append(_mk("hatch", "lift", r, {"color": "yellow", "what": "lift_apron", "h": CURB + DECAL_LINE}))


## The spine, drawn from spine_layout.
static func _spine(geo: CityGeo, plan: CityPlan) -> void:
	var lay := spine_layout(plan)
	var white := CityPalette.c("marking")
	for m: Dictionary in lay["marks"]:
		var r: Rect2 = m.get("rect", Rect2())
		match str(m["kind"]):
			"gutter":
				geo.tag("spine.gutter")
				geo.g_rect(r.position.x, r.end.x, r.position.y, r.end.y, DECAL_PATCH, CityPalette.c("asphalt_dark"))
			"promenade":
				geo.tag("spine.promenade")
				_promenade(geo, r)
			"ballast":
				geo.tag("spine.rail")
				geo.g_rect(r.position.x, r.end.x, r.position.y, r.end.y, DECAL_PATCH, CityPalette.c("concrete_dark"))
			"track":
				geo.tag("spine.rail_track")
				_track(geo, float(m["x"]), float(m["s0"]), float(m["s1"]))
			"median":
				geo.tag("spine.median")
				_median(geo, false, r.position.x, r.end.x, r.position.y, r.end.y)
			"verge":
				geo.tag("spine.verge")
				_median(geo, false, r.position.x, r.end.x, r.position.y, r.end.y)
			"line", "stop":
				geo.tag("spine.lines")
				geo.g_rect(r.position.x, r.end.x, r.position.y, r.end.y, MARK, white)
			"dash", "guide":
				geo.tag("spine.lines")
				_dashes(geo, false, float(m["u"]), float(m["v0"]), float(m["v1"]), float(m["len"]), float(m["pitch"]), white)
			"zebra":
				geo.tag("spine.zebra")
				_zebra(geo, false, r.position.x, r.end.x, r.position.y)
			"hatch":
				geo.tag("spine.hatch")
				var col := CityPalette.c("marking_yellow") if m["color"] == "yellow" else white
				hatch(geo, r, float(m.get("h", MARK)), col)
			"arrow":
				geo.tag("spine.arrow")
				arrow(geo, m["at"], m["fwd"], str(m["glyph"]), MARK, white)


## Promenade paving over r: the sidewalk colour (decal layer 1) with bands across it every other 4 m (layer 2).
static func _promenade(geo: CityGeo, r: Rect2) -> void:
	geo.g_rect(r.position.x, r.end.x, r.position.y, r.end.y, DECAL_PATCH, CityPalette.c("sidewalk"))
	var n := maxi(int(r.size.y / 4.0), 1)
	for i in n:
		if i % 2 == 0:
			var c0 := r.position.y + r.size.y * float(i) / float(n)
			geo.g_rect(r.position.x + 0.6, r.end.x - 0.6, c0 + 0.3, c0 + r.size.y / float(n) - 0.3, DECAL_LINE, CityPalette.c("sidewalk_band"))


## One tram track on its sleepers along x from s0 to s1 (through the junctions; not over a floor hole).
static func _track(geo: CityGeo, track: float, s0: float, s1: float) -> void:
	var s := s0 + 1.0
	while s < s1:
		if not geo.in_hole(track, s):
			geo.box(geo.frame(track, s, 0.0), Vector3(0, 0.06, 0), Vector3(2.6, 0.12, 0.25), CityPalette.c("trunk"), CityGeo.NO_BOTTOM)
		s += 2.0
	for k: float in [-1.0, 1.0]:
		var x := track + k * RAIL_GAUGE * 0.5
		for sp: Array in geo.open_spans(s0, s1, x, true):
			var br := CityGeo.breaks(sp[0], sp[1])
			for i in br.size() - 1:
				geo.box(geo.frame(x, (br[i] + br[i + 1]) * 0.5, 0.12), Vector3(0, 0.075, 0), Vector3(0.1, 0.15, br[i + 1] - br[i]),
						CityPalette.c("metal_dark"), CityGeo.NO_BOTTOM)


# --- Flat glyphs: keep-clear hatches and road arrows --------------------------------------------------------------
# Flat polygons on the ground at height h (a decal layer), split at the deck's facets so they lie on it.

## A keep-clear box over r: a border HATCH_EDGE wide and 45 degree stripes, in col.
static func hatch(geo: CityGeo, r: Rect2, h: float, col: Color) -> void:
	var e := HATCH_EDGE
	geo.g_rect(r.position.x, r.end.x, r.position.y, r.position.y + e, h, col)
	geo.g_rect(r.position.x, r.end.x, r.end.y - e, r.end.y, h, col)
	geo.g_rect(r.position.x, r.position.x + e, r.position.y + e, r.end.y - e, h, col)
	geo.g_rect(r.end.x - e, r.end.x, r.position.y + e, r.end.y - e, h, col)
	var inner := r.grow(-e)
	if inner.size.x <= 0.0 or inner.size.y <= 0.0:
		return
	var tall := inner.size.y
	var u := inner.position.x - tall
	while u < inner.end.x:
		var poly := [Vector2(u, inner.position.y), Vector2(u + HATCH_STRIPE, inner.position.y),
				Vector2(u + HATCH_STRIPE + tall, inner.end.y), Vector2(u + tall, inner.end.y)]
		var c := CityGeo.clip_rect(poly, inner)
		if c.size() >= 3:
			flat_poly(geo, c, h, col)
		u += HATCH_PITCH


## A road arrow `glyph` (arrow_polys) with its middle at arc point `at`, pointing along the unit vector fwd (x, s).
static func arrow(geo: CityGeo, at: Vector2, fwd: Vector2, glyph: String, h: float, col: Color) -> void:
	var right := Vector2(-fwd.y, fwd.x)      # right-hand side of the direction of travel (+s: -x)
	for poly: Array in arrow_polys(glyph):
		var pts := []
		for p: Vector2 in poly:
			pts.append(at + right * p.x + fwd * p.y)
		flat_poly(geo, pts, h, col)


## The convex pieces of a road arrow in its own frame (x: to the right of travel, y: forward), ARROW_L long about its
## middle. straight, left, right, straight_right, combined (left + straight + right), down (straight with two chevrons:
## a ramp going down ahead), merge (bending off to the right).
static func arrow_polys(glyph: String) -> Array:
	var out := []
	var w := 0.15
	var straight := glyph in ["straight", "straight_right", "combined", "down"]
	var tail := -ARROW_L * 0.5
	var tip := ARROW_L * 0.5
	if straight:
		out.append(_box_poly(-w, w, tail, tip - 1.6))
		out.append([Vector2(-0.6, tip - 1.6), Vector2(0.6, tip - 1.6), Vector2(0.0, tip)])
	elif glyph != "merge":
		out.append(_box_poly(-w, w, tail, -0.25))
	for k: float in [1.0, -1.0]:
		var want := (k > 0.0 and glyph in ["right", "straight_right", "combined"]) or (k < 0.0 and glyph in ["left", "combined"])
		if not want:
			continue
		out.append(_box_poly(minf(k * w, k * 0.8), maxf(k * w, k * 0.8), -0.6, -0.25))
		out.append([Vector2(k * 0.8, -1.0), Vector2(k * 0.8, 0.15), Vector2(k * 1.7, -0.425)])
	if glyph == "down":
		for c: float in [-0.9, -2.1]:
			out.append(_seg_poly(Vector2(-0.6, c - 0.6), Vector2(0.0, c), 0.12))
			out.append(_seg_poly(Vector2(0.0, c), Vector2(0.6, c - 0.6), 0.12))
	if glyph == "merge":
		var bend := Vector2(0.0, -1.0)
		var end := Vector2(0.9, 0.9)
		var d := (end - bend).normalized()
		var n := Vector2(-d.y, d.x)
		out.append(_box_poly(-w, w, tail, bend.y))
		out.append(_seg_poly(bend, end, w))
		out.append([end + n * 0.6, end - n * 0.6, end + d * 1.5])
	return out


static func _box_poly(u0: float, u1: float, v0: float, v1: float) -> Array:
	return [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)]


## A bar of half width hw from a to b.
static func _seg_poly(a: Vector2, b: Vector2, hw: float) -> Array:
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x) * hw
	return [a + n, b + n, b - n, a - n]


## A convex polygon (arc points x, s) flat at height h, facing up, split at the facets.
static func flat_poly(geo: CityGeo, pts: Array, h: float, col: Color) -> void:
	var lo := INF
	var hi := -INF
	for p: Vector2 in pts:
		lo = minf(lo, p.y)
		hi = maxf(hi, p.y)
	var br := CityGeo.breaks(lo, hi)
	for i in br.size() - 1:
		var c := pts if br.size() == 2 else CityGeo.clip_rect(pts, Rect2(-1.0e6, br[i], 2.0e6, br[i + 1] - br[i]))
		for k in range(1, c.size() - 1):
			_up_tri(geo, c[0], c[k], c[k + 1], h, col)


## A flat triangle facing up (the winding CityGeo.g_rect uses), whatever order its corners come in.
static func _up_tri(geo: CityGeo, a: Vector2, b: Vector2, c: Vector2, h: float, col: Color) -> void:
	var cr := (b - a).cross(c - a)
	if absf(cr) < 1e-6:
		return
	if cr > 0.0:
		var t := b
		b = c
		c = t
	geo.g_tri(Vector3(a.x, a.y, h), Vector3(b.x, b.y, h), Vector3(c.x, c.y, h), col)


## The edge of a hole in this deck's floor: the cut face of the slab going down, a solid curb round it and a railing on
## the curb. Nothing is drawn below: the deck beneath is another district. `open` is a side (2: +s, 3: -s) left without
## curb and railing: a ramp's top, where it leaves the road.
static func _floor_hole(geo: CityGeo, o: Rect2, slab: float, open: int = -1) -> void:
	var cut := CityPalette.c("concrete")
	var curb := CityPalette.c("curb")
	var metal := CityPalette.c("metal_dark")
	var x0 := o.position.x
	var x1 := o.end.x
	var s0 := o.position.y
	var s1 := o.end.y
	var c := CityDims.HOLE_CURB
	var c0 := 0.0 if open == 3 else c      # how far the long sides reach past each end
	var c1 := 0.0 if open == 2 else c
	geo.g_wall_x(x0, s0, s1, -slab, 0.0, 1.0, cut)
	geo.g_wall_x(x1, s0, s1, -slab, 0.0, -1.0, cut)
	geo.g_wall_s(s0, x0, x1, -slab, 0.0, 1.0, cut)
	geo.g_wall_s(s1, x0, x1, -slab, 0.0, -1.0, cut)
	geo.g_slab(x0 - c, x0, s0 - c0, s1 + c1, 0.0, c, curb)
	geo.g_slab(x1, x1 + c, s0 - c0, s1 + c1, 0.0, c, curb)
	if open != 3:
		geo.g_slab(x0, x1, s0 - c, s0, 0.0, c, curb)
	if open != 2:
		geo.g_slab(x0, x1, s1, s1 + c, 0.0, c, curb)
	# Railing: posts every 4 m round the curb's centre line, one top rail (facet-long pieces along the arc).
	var top := c + HOLE_RAIL
	var rx0 := x0 - c * 0.5
	var rx1 := x1 + c * 0.5
	var rs0 := s0 - c0 * 0.5
	var rs1 := s1 + c1 * 0.5
	for x: float in [rx0, rx1]:
		var n := maxi(int(ceil((rs1 - rs0) / 4.0)), 1)
		for i in n + 1:
			geo.box(geo.frame(x, rs0 + (rs1 - rs0) * float(i) / float(n), c), Vector3(0, HOLE_RAIL * 0.5, 0), Vector3(0.12, HOLE_RAIL, 0.12), metal)
		var br := CityGeo.breaks(rs0, rs1)
		for i in br.size() - 1:
			geo.box(geo.frame(x, (br[i] + br[i + 1]) * 0.5, top), Vector3.ZERO, Vector3(0.1, 0.1, br[i + 1] - br[i]), metal)
	for sv: float in [rs0, rs1]:
		if (open == 3 and sv == rs0) or (open == 2 and sv == rs1):
			continue
		var n := maxi(int(ceil((rx1 - rx0) / 4.0)), 1)
		for i in range(1, n):
			geo.box(geo.frame(rx0 + (rx1 - rx0) * float(i) / float(n), sv, c), Vector3(0, HOLE_RAIL * 0.5, 0), Vector3(0.12, HOLE_RAIL, 0.12), metal)
		geo.box(geo.frame((rx0 + rx1) * 0.5, sv, top), Vector3.ZERO, Vector3(rx1 - rx0, 0.1, 0.1), metal)


## The underside of the slab round each floor hole, as far as the ceiling of the deck beneath is cut back to whole panels
## (and under the cross roads that bridge a ramp's cut): what that deck sees up through its ceiling opening. A few
## centimetres above that ceiling's plane, so where the two overlap the ceiling is in front.
static func _soffits(geo: CityGeo, cuts: Array[Rect2], slab: float) -> void:
	var done: Array[Rect2] = cuts.duplicate()
	for o in cuts:
		for q in CityGeo.cut(o.grow(maxf(CityDims.PANEL_X, CityDims.PANEL_S)), done):
			geo.g_rect(q.position.x, q.end.x, q.position.y, q.end.y, 0.05 - slab, CityPalette.c("concrete_dark"), false)
			done.append(q)


# --- Ramps -----------------------------------------------------------------------------------------------
# A ramp between decks (CityPlan.ramps): a 10 m ribbon falling along its spine lane, asphalt with edge lines and a
# dashed centre line, 1 m thick, a solid parapet down each side. Its top part leaves the upper deck flush with the
# cross road at its top line and dives through the floor; its bottom part comes down out of the lower deck's ceiling on
# piers, then on an embankment, and meets the road flush at its foot line. Drawn in facet-long pieces that follow the
# slope, so the ribbon's surface is the same plane the collision boxes put their tops on.

const RAMP_THICK := 1.0
const PARAPET_H := 1.0
## Collision height of a ramp parapet above the ribbon. The drawn parapet is PARAPET_H, but a mech's legs step onto any
## edge up to MechRig.max_step() (1.25 m with the current legs), so a 1 m collision box was stepped over and the mech fell
## off the ramp's side (tests/test_city_stack_walk.gd). Above PARAPET_H the box is invisible; 2.5 m keeps a margin for
## longer legs (the capsule touches it at 2.2 m, its radius, well over any step).
const PARAPET_GUARD := 2.5
const PARAPET_W := 0.5
const PIER_PITCH := 24.0
const PIER_MIN := 3.0        ## lower than this the ribbon stands on a solid embankment instead of piers
const PIER_W := 2.0
const PIER_CLEAR := 3.0      ## a pier's face stays this far off a cross road's edge (its crosswalk, its corners)
const BEAM_W := 1.2          ## the two edge beams under the ribbon: this wide, hanging this far below the soffit
const BEAM_D := 1.0
const CROSS_D := 1.3         ## the cross beam at a pier: this deep below the soffit, this long along the ramp
const CROSS_L := 2.6
const CAP_W := 6.5           ## the cross-head on a pier: across the ramp, along it, tall, and the haunch below it
const CAP_L := 2.2
const CAP_H := 1.0
const HAUNCH := 0.8
const PLINTH_W := 3.2
const PLINTH_H := 0.5
## The end pylon that ends a parapet where the ramp meets the road (R2.30a: drawn as tall as it collides). A box corner a
## mech capsule walks round must be low enough to step onto or taller than the capsule's straight side (the Strider's
## reaches 5.8 m): the old 1.3 m block's corner, inside the band, pinned a capsule (tests/test_ramp_stuck.gd), so it
## collided 6.5 m tall, invisible above what was drawn. Now the pylon is drawn as one box END_H over the ribbon (from 0.3 m
## below it) with a curb-coloured top, standing 0.3 m over the raised mouth parapet that meets it (MOUTH_TOP), and
## CityDistrict collides with exactly that box (rounded edges and a sloped cap were tried: both pinned a Strider).
const END_W := 0.8
const END_L := 1.2
const END_H := 6.8
## A ramp sinking into a floor hole (a top part): over each parapet from the mouth until the ribbon is MOUTH_DROP below
## the deck, a raised parapet MOUTH_TOP over the deck (0.3 m under the end pylon's top), then a square step down to the
## ordinary parapet. The 2.5 m parapet guard's top edge would otherwise pass 2.2 m over the deck beside the hole, level
## with a Strider's lower hemisphere seam, and pin a Strider walking along it (collision survey; section seed 9, deck 0,
## x -72 s 178); the raised stretch also stops a mech jumping over the parapet there (tests/test_ramp_mouth_guard.gd).
const MOUTH_TOP := 6.5
const MOUTH_DROP := 0.8


## The s range of ramp part `r` as [low, high]. `drawn`: the top part's visible end is where it passes the ceiling of the
## deck beneath (the bottom part takes over there), so the two never draw the same stretch twice.
static func ramp_span(r: Dictionary, slab: float, drawn: bool = false) -> Vector2:
	var a := float(r["s_top"])
	var b := float(r["s_foot"])
	if drawn and r["role"] == "top":
		b = CityPlan.ramp_s(r, -slab)
	return Vector2(minf(a, b), maxf(a, b))


## Where the embankment starts (the bottom part's s at PIER_MIN), or NAN for a top part.
static func embankment_s(r: Dictionary) -> float:
	return CityPlan.ramp_s(r, PIER_MIN) if r["role"] == "bottom" else NAN


## The piers under a bottom part. The cross roads it passes over split the raised stretch into spans; in each span the
## piers are spread evenly about PIER_PITCH apart, with one at each end that a cross road closes (so every cross road
## is spanned by a pair of piers PIER_CLEAR off its edges) and none at the embankment's end (its end wall carries the
## ribbon). The last span runs on toward the ceiling at PIER_PITCH while the ribbon is 2 m or more below it.
static func pier_s(r: Dictionary, plan: CityPlan) -> Array[float]:
	var out: Array[float] = []
	if r["role"] != "bottom":
		return out
	var foot := float(r["s_foot"])
	var up := signf(float(r["s_top"]) - foot)
	var u0 := (embankment_s(r) - foot) * up      # u: distance up the ramp from its foot
	var u_end := (CityPlan.ramp_s(r, float(r["h_top"]) - 2.0) - foot) * up
	var m := PIER_CLEAR + PIER_W * 0.5
	var blocked: Array[Vector2] = []       # cross roads (plus clearance) in u, sorted
	for road: Dictionary in plan.roads_s:
		var a := (float(road["a"]) - foot) * up
		var b := (float(road["b"]) - foot) * up
		blocked.append(Vector2(minf(a, b) - m, maxf(a, b) + m))
	blocked.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.x < q.x)
	var us: Array[float] = []
	var lo := u0
	var lo_closed := false                 # the embankment's end wall needs no pier
	for bl in blocked:
		if bl.y <= lo:
			continue
		if bl.x >= u_end:
			break
		if bl.x > lo:
			_spread(us, lo, bl.x, lo_closed)
		lo = maxf(lo, bl.y)
		lo_closed = true
	var u := lo if lo_closed else lo + PIER_PITCH
	while u <= u_end + 0.01:
		us.append(u)
		u += PIER_PITCH
	for v in us:
		if CityPlan.ramp_height(r, foot + v * up) > PIER_MIN:
			out.append(foot + v * up)
	return out


## Piers spread evenly over [a, b] about PIER_PITCH apart: one at b (a cross road's edge), one at a only if `at_a`.
static func _spread(out: Array[float], a: float, b: float, at_a: bool) -> void:
	var n := maxi(int(round((b - a) / PIER_PITCH)), 1)
	for i in range(0 if at_a else 1, n + 1):
		out.append(a + (b - a) * float(i) / float(n))


## The heights of the pier at s under ramp part `r` (above the lower floor): the cross beam's bottom at the pier's
## centre line, the cap's top and bottom, and the haunch's bottom (where the 2 x 2 m shaft ends).
static func pier_heights(r: Dictionary, s: float) -> Dictionary:
	var cross := CityPlan.ramp_height(r, s) - RAMP_THICK - CROSS_D
	var cap_top := cross + 0.2           # into the cross beam, which slopes with the ribbon
	return {"cross": cross, "cap_top": cap_top, "cap_bot": cap_top - CAP_H, "shaft_top": cap_top - CAP_H - HAUNCH}


## A frame on the ramp's surface (plus dh) at (x, s): X along the ring's axis, Z down the slope toward +s, Y square to it.
static func ramp_frame(geo: CityGeo, r: Dictionary, x: float, s: float, dh: float = 0.0) -> Transform3D:
	var a := geo.g_point(x, s - 0.5, CityPlan.ramp_height(r, s - 0.5) + dh)
	var b := geo.g_point(x, s + 0.5, CityPlan.ramp_height(r, s + 0.5) + dh)
	var z := (b - a).normalized()
	return Transform3D(Basis(Vector3.RIGHT, z.cross(Vector3.RIGHT), z), geo.g_point(x, s, CityPlan.ramp_height(r, s) + dh))


## Every ramp part, on the plan's slope run (CityPlan._make_ramps builds the parts on it, R2.17).
static func ramps(geo: CityGeo, plan: CityPlan) -> void:
	for r: Dictionary in plan.ramps:
		_ramp(geo, plan, r)


static func _ramp(geo: CityGeo, plan: CityPlan, r: Dictionary) -> void:
	var span := ramp_span(r, plan.site.slab, true)
	var x0 := float(r["x0"])
	var x1 := float(r["x1"])
	var mid := (x0 + x1) * 0.5
	var concrete := CityPalette.c("concrete")
	var dark := CityPalette.c("concrete_dark")
	var white := CityPalette.c("marking")
	var emb := embankment_s(r)
	# The stretch on piers (open underneath) and the stretch on the embankment (sides down to the floor).
	var raised := span
	var low := Vector2.ZERO
	if not is_nan(emb):
		if float(r["s_foot"]) < float(r["s_top"]):
			low = Vector2(span.x, emb)
			raised = Vector2(emb, span.y)
		else:
			low = Vector2(emb, span.y)
			raised = Vector2(span.x, emb)
	geo.tag("ramp.ribbon")
	_slope_rect(geo, r, x0 + PARAPET_W, x1 - PARAPET_W, span.x, span.y, 0.0, CityPalette.c("asphalt"))
	geo.tag("ramp.lines")
	for k: float in [-1.0, 1.0]:
		var edge := mid + k * ((x1 - x0) * 0.5 - 0.9)
		_slope_rect(geo, r, minf(edge, edge - k * 0.15), maxf(edge, edge - k * 0.15), span.x, span.y, MARK, white)
	var d := span.x + (fmod(span.y - span.x, 6.0) + 6.0 - 2.5) * 0.5
	while d + 2.5 <= span.y:
		_slope_rect(geo, r, mid - 0.08, mid + 0.08, d, d + 2.5, MARK, white)
		d += 6.0
	# Underside where it is open: the soffit between two edge beams (bottom and inner face each).
	var deep := -RAMP_THICK - BEAM_D
	geo.tag("ramp.soffit_beams")
	_slope_rect(geo, r, x0 + BEAM_W, x1 - BEAM_W, raised.x, raised.y, -RAMP_THICK, dark, false)
	_slope_rect(geo, r, x0, x0 + BEAM_W, raised.x, raised.y, deep, concrete, false)
	_slope_rect(geo, r, x1 - BEAM_W, x1, raised.x, raised.y, deep, concrete, false)
	_slope_wall(geo, r, x0 + BEAM_W, raised.x, raised.y, deep, -RAMP_THICK, 1.0, concrete)
	_slope_wall(geo, r, x1 - BEAM_W, raised.x, raised.y, deep, -RAMP_THICK, -1.0, concrete)
	# Parapets: cap, inner face, outer face (the fascia, down past the edge beam; to the floor on the embankment).
	geo.tag("ramp.parapet")
	for side in 2:
		var out_x := x0 if side == 0 else x1
		var in_x := x0 + PARAPET_W if side == 0 else x1 - PARAPET_W
		var sgn := -1.0 if side == 0 else 1.0
		_slope_rect(geo, r, minf(out_x, in_x), maxf(out_x, in_x), span.x, span.y, PARAPET_H, CityPalette.c("curb"))
		_slope_wall(geo, r, in_x, span.x, span.y, 0.0, PARAPET_H, -sgn, concrete)
		_slope_wall(geo, r, out_x, raised.x, raised.y, deep, PARAPET_H, sgn, concrete)
		if low.y > low.x:
			_slope_wall(geo, r, out_x, low.x, low.y, -RAMP_THICK, PARAPET_H, sgn, concrete, true)
	# The parapets' ends where the ramp meets a road (its top on the upper deck, its foot on the lower): an end pylon a
	# little wider than the parapet, standing on the ribbon, END_H tall with a curb-coloured top (R2.30a: what collides).
	var end_s := float(r["s_top"]) if r["role"] == "top" else float(r["s_foot"])
	var away := 1.0 if end_s > (span.x + span.y) * 0.5 else -1.0
	var curb := CityPalette.c("curb")
	geo.tag("ramp.end_block")
	for eb in end_blocks(r, span):
		geo.box(geo.frame(eb.x, eb.y, eb.z), end_shaft_center(), end_shaft_size(), concrete, CityGeo.NO_BOTTOM, curb)
	# A sinking ramp's raised parapets over its first metres (MOUTH_TOP over the deck, from the pylon's inner end to
	# MOUTH_DROP down), standing on the ordinary parapet's cap: their faces continue its faces, its cap is inside them.
	var mg := mouth_guard(r)
	if not is_nan(mg.x):
		geo.tag("ramp.mouth_guard")
		var sp := end_s - away * END_L
		var sa := minf(sp, mg.y)
		var sb := maxf(sp, mg.y)
		for side in 2:
			var out_x := x0 if side == 0 else x1
			var in_x := x0 + PARAPET_W if side == 0 else x1 - PARAPET_W
			var sgn := -1.0 if side == 0 else 1.0
			var xa := minf(out_x, in_x)
			var xb := maxf(out_x, in_x)
			_raised_wall(geo, r, out_x, sa, sb, sgn, concrete)
			_raised_wall(geo, r, in_x, sa, sb, -sgn, concrete)
			var br := CityGeo.breaks(sa, sb)
			for i in br.size() - 1:      # the top (the hole's ground rule would leave it out: drawn directly)
				geo.quad(geo.g_point(xa, br[i], MOUTH_TOP), geo.g_point(xa, br[i + 1], MOUTH_TOP),
						geo.g_point(xb, br[i + 1], MOUTH_TOP), geo.g_point(xb, br[i], MOUTH_TOP), curb)
			# The step down to the ordinary parapet, square to the deck, facing down the ramp.
			var hs := CityPlan.ramp_height(r, mg.y) + PARAPET_H
			var e0 := geo.g_point(xa, mg.y, hs)
			var e1 := geo.g_point(xb, mg.y, hs)
			var e2 := geo.g_point(xb, mg.y, MOUTH_TOP)
			var e3 := geo.g_point(xa, mg.y, MOUTH_TOP)
			if -away > 0.0:
				geo.quad(e0, e1, e2, e3, concrete)
			else:
				geo.quad(e1, e0, e3, e2, concrete)
	if low.y > low.x:
		# The embankment's high end closes the space under the ribbon (and the edge beams' ends); piers carry the rest.
		geo.tag("ramp.embankment_end")
		geo.g_wall_s(emb, x0, x1, 0.0, PIER_MIN - RAMP_THICK, -away, concrete)
		geo.tag("ramp.pier")
		for s in pier_s(r, plan):
			_pier(geo, r, mid, x1 - x0, s)


## A raised parapet's side face at constant x from s0 to s1: from the ordinary parapet's cap (PARAPET_H over the ribbon)
## up to MOUTH_TOP over the deck, facing +x (sgn > 0) or -x.
static func _raised_wall(geo: CityGeo, r: Dictionary, x: float, s0: float, s1: float, sgn: float, col: Color) -> void:
	var br := CityGeo.breaks(s0, s1)
	for i in br.size() - 1:
		var a := geo.g_point(x, br[i], CityPlan.ramp_height(r, br[i]) + PARAPET_H)
		var c := geo.g_point(x, br[i + 1], CityPlan.ramp_height(r, br[i + 1]) + PARAPET_H)
		var d := geo.g_point(x, br[i + 1], MOUTH_TOP)
		var e := geo.g_point(x, br[i], MOUTH_TOP)
		if sgn > 0.0:
			geo.quad(c, a, e, d, col)
		else:
			geo.quad(a, c, d, e, col)


## The s range of a top part's raised parapets as Vector2(mouth s_top, the s where the ribbon is MOUTH_DROP below the
## deck); Vector2(NAN, NAN) for a bottom part. The drawing starts at the end pylons' inner end (the pylon covers the
## rest); the collision runs from the mouth.
static func mouth_guard(r: Dictionary) -> Vector2:
	if r["role"] != "top":
		return Vector2(NAN, NAN)
	return Vector2(float(r["s_top"]), CityPlan.ramp_s(r, -MOUTH_DROP))


## An end pylon, in the pylon's frame (end_blocks: x, s, h of its foot on the ribbon): a box from 0.3 m below the
## ribbon to END_H (drawn and collided alike).
static func end_shaft_center() -> Vector3:
	return Vector3(0, (END_H - 0.3) * 0.5, 0)


static func end_shaft_size() -> Vector3:
	return Vector3(END_W, END_H + 0.3, END_L)


## Where the two parapet end blocks of ramp part `r` stand, as arc points (x, s, h): on the higher end of the ribbon
## under them, END_L long, ending at the road end.
static func end_blocks(r: Dictionary, span: Vector2) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var end_s := float(r["s_top"]) if r["role"] == "top" else float(r["s_foot"])
	var away := 1.0 if end_s > (span.x + span.y) * 0.5 else -1.0
	var bs := end_s - away * END_L * 0.5
	var bh := maxf(CityPlan.ramp_height(r, end_s), CityPlan.ramp_height(r, end_s - away * END_L))
	# Flush with the ramp's sides (not straddling them): centred on the parapet, a block 0.8 m wide stuck 0.15 m out over
	# the floor hole's curb, and its end face lay in the plane of the curb's end face (z-fighting at the ramp's head).
	for px: float in [float(r["x0"]) + END_W * 0.5, float(r["x1"]) - END_W * 0.5]:
		out.append(Vector3(px, bs, bh))
	return out


## One pier at s: a plinth on the floor, the 2 x 2 m shaft, a haunch widening into the cross-head, and the cross beam
## under the soffit that the cross-head carries (spanning the edge beams, a little deeper than them).
static func _pier(geo: CityGeo, r: Dictionary, mid: float, width: float, s: float) -> void:
	var concrete := CityPalette.c("concrete")
	var dark := CityPalette.c("concrete_dark")
	var hp := pier_heights(r, s)
	var f := geo.frame(mid, s, 0.0)
	geo.box(f, Vector3(0, PLINTH_H * 0.5, 0), Vector3(PLINTH_W, PLINTH_H, PLINTH_W), dark, CityGeo.NO_BOTTOM)
	var shaft := float(hp["shaft_top"]) - PLINTH_H
	geo.box(f, Vector3(0, PLINTH_H + shaft * 0.5, 0), Vector3(PIER_W, shaft, PIER_W), concrete, CityGeo.ALL - CityGeo.NY - CityGeo.PY)
	geo.frustum(f, Vector3.ZERO, float(hp["shaft_top"]), Vector2(PIER_W, PIER_W) * 0.5, float(hp["cap_bot"]), Vector2(CAP_W, CAP_L) * 0.5, concrete)
	geo.box(f, Vector3(0, float(hp["cap_bot"]) + CAP_H * 0.5, 0), Vector3(CAP_W, CAP_H, CAP_L), concrete, CityGeo.ALL - CityGeo.PY)
	geo.box(ramp_frame(geo, r, mid, s, -RAMP_THICK), Vector3(0, -CROSS_D * 0.5, 0), Vector3(width - 0.1, CROSS_D, CROSS_L), dark,
			CityGeo.ALL - CityGeo.PY)


## A strip on the ramp from u0 to u1 across and s0 to s1 along, dh above its surface, in facet-long pieces.
static func _slope_rect(geo: CityGeo, r: Dictionary, u0: float, u1: float, s0: float, s1: float, dh: float, col: Color, up: bool = true) -> void:
	var br := CityGeo.breaks(s0, s1)
	for i in br.size() - 1:
		var ha := CityPlan.ramp_height(r, br[i]) + dh
		var hb := CityPlan.ramp_height(r, br[i + 1]) + dh
		var p0 := geo.g_point(u0, br[i], ha)
		var p1 := geo.g_point(u1, br[i], ha)
		var p2 := geo.g_point(u1, br[i + 1], hb)
		var p3 := geo.g_point(u0, br[i + 1], hb)
		if up:
			geo.quad(p0, p3, p2, p1, col)
		else:
			geo.quad(p0, p1, p2, p3, col)


## A face along the ramp at constant x from d0 to d1 relative to its surface (from the floor instead, `ground`), facing
## +x (sgn > 0) or -x.
static func _slope_wall(geo: CityGeo, r: Dictionary, x: float, s0: float, s1: float, d0: float, d1: float, sgn: float, col: Color, ground: bool = false) -> void:
	var br := CityGeo.breaks(s0, s1)
	for i in br.size() - 1:
		var ha := CityPlan.ramp_height(r, br[i])
		var hb := CityPlan.ramp_height(r, br[i + 1])
		var a := geo.g_point(x, br[i], 0.0 if ground else ha + d0)
		var c := geo.g_point(x, br[i + 1], 0.0 if ground else hb + d0)
		var d := geo.g_point(x, br[i + 1], hb + d1)
		var e := geo.g_point(x, br[i], ha + d1)
		if sgn > 0.0:
			geo.quad(c, a, e, d, col)
		else:
			geo.quad(a, c, d, e, col)


static func _dashes(geo: CityGeo, swap: bool, u: float, v0: float, v1: float, length: float, pitch: float, col: Color) -> void:
	var v := v0 + (fmod(v1 - v0, pitch) + pitch - length) * 0.5
	while v + length <= v1:
		_r(geo, swap, u - 0.08, u + 0.08, v, v + length, col)
		v += pitch


static func _median(geo: CityGeo, swap: bool, u0: float, u1: float, v0: float, v1: float) -> void:
	if v1 - v0 < 6.0:
		return
	var curb := CityPalette.c("curb")
	if swap:
		geo.g_slab(v0, v1, u0, u1, 0.0, CURB, curb)
		geo.g_rect(v0 + 0.3, v1 - 0.3, u0 + 0.3, u1 - 0.3, CURB + DECAL_PATCH, CityPalette.c("lawn"))
	else:
		geo.g_slab(u0, u1, v0, v1, 0.0, CURB, curb)
		geo.g_rect(u0 + 0.3, u1 - 0.3, v0 + 0.3, v1 - 0.3, CURB + DECAL_PATCH, CityPalette.c("lawn"))


## A horizontal-ish quad with a height at each corner: (x0,s0) (x0,s1) (x1,s1) (x1,s0).
static func _up_quad(geo: CityGeo, x0: float, x1: float, s0: float, s1: float, h00: float, h01: float, h11: float, h10: float, col: Color) -> void:
	geo.g_quad(Vector3(x0, s0, h00), Vector3(x0, s1, h01), Vector3(x1, s1, h11), Vector3(x1, s0, h10), col)


static func _both(geo: CityGeo, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	geo.g_tri(a, b, c, col)
	geo.g_tri(a, c, b, col)


## A block: the raised sidewalk slab with its curb, furnishing band and corner ramps. `flush` (by CityPlan side, may be
## empty): edges that meet a superblock's court at the same height, drawn as plain sidewalk (no curb, band or ramps).
static func _block(geo: CityGeo, r: Rect2, flush: Array[bool] = []) -> void:
	var x0 := r.position.x
	var x1 := r.end.x
	var s0 := r.position.y
	var s1 := r.end.y
	var walk := CityPalette.c("sidewalk")
	var band := CityPalette.c("sidewalk_band")
	var curb := CityPalette.c("curb")
	var tactile := CityPalette.c("tactile")
	geo.g_rect(x0 + CityDims.EDGE, x1 - CityDims.EDGE, s0 + CityDims.EDGE, s1 - CityDims.EDGE, CURB, walk)
	# Corner pads.
	for cx: float in [x0, x1 - CityDims.EDGE]:
		for cs: float in [s0, s1 - CityDims.EDGE]:
			geo.g_rect(cx, cx + CityDims.EDGE, cs, cs + CityDims.EDGE, CURB, curb)
	geo.g_wall_x(x0, s0, s0 + CityDims.EDGE, 0.0, CURB, -1.0, curb)
	geo.g_wall_x(x0, s1 - CityDims.EDGE, s1, 0.0, CURB, -1.0, curb)
	geo.g_wall_x(x1, s0, s0 + CityDims.EDGE, 0.0, CURB, 1.0, curb)
	geo.g_wall_x(x1, s1 - CityDims.EDGE, s1, 0.0, CURB, 1.0, curb)
	geo.g_wall_s(s0, x0, x0 + CityDims.EDGE, 0.0, CURB, -1.0, curb)
	geo.g_wall_s(s0, x1 - CityDims.EDGE, x1, 0.0, CURB, -1.0, curb)
	geo.g_wall_s(s1, x0, x0 + CityDims.EDGE, 0.0, CURB, 1.0, curb)
	geo.g_wall_s(s1, x1 - CityDims.EDGE, x1, 0.0, CURB, 1.0, curb)
	var low := 0.03
	# Edges at constant x (they run along s).
	for side in 2:
		var xo := x0 if side == 0 else x1                    # outer (curb) line
		var xi := x0 + CityDims.EDGE if side == 0 else x1 - CityDims.EDGE      # inner line
		var xc := x0 + 0.3 if side == 0 else x1 - 0.3        # curb / band line
		var sgn := -1.0 if side == 0 else 1.0
		if not flush.is_empty() and flush[1 if side == 0 else 0]:
			geo.g_rect(minf(xi, xo), maxf(xi, xo), s0 + CityDims.EDGE, s1 - CityDims.EDGE, CURB, walk)
			continue
		var spans := [[s0 + CityDims.EDGE, s0 + RAMP_A, false], [s0 + RAMP_A, s0 + RAMP_B, true], [s0 + RAMP_B, s1 - RAMP_B, false],
				[s1 - RAMP_B, s1 - RAMP_A, true], [s1 - RAMP_A, s1 - CityDims.EDGE, false]]
		for sp: Array in spans:
			var a: float = sp[0]
			var b: float = sp[1]
			if sp[2]:
				if side == 0:
					_up_quad(geo, xo, xi, a, b, low, low, CURB, CURB, tactile)
				else:
					_up_quad(geo, xi, xo, a, b, CURB, CURB, low, low, tactile)
				geo.g_wall_x(xo, a, b, 0.0, low, sgn, curb)
				for se: float in [a, b]:
					_both(geo, Vector3(xi, se, CURB), Vector3(xo, se, CURB), Vector3(xo, se, low), curb)
			else:
				geo.g_rect(minf(xi, xc), maxf(xi, xc), a, b, CURB, band)
				geo.g_rect(minf(xo, xc), maxf(xo, xc), a, b, CURB, curb)
				geo.g_wall_x(xo, a, b, 0.0, CURB, sgn, curb)
	# Edges at constant s (they run along x).
	for side in 2:
		var so := s0 if side == 0 else s1
		var si := s0 + CityDims.EDGE if side == 0 else s1 - CityDims.EDGE
		var sc := s0 + 0.3 if side == 0 else s1 - 0.3
		var sgn := -1.0 if side == 0 else 1.0
		if not flush.is_empty() and flush[3 if side == 0 else 2]:
			geo.g_rect(x0 + CityDims.EDGE, x1 - CityDims.EDGE, minf(si, so), maxf(si, so), CURB, walk)
			continue
		var spans := [[x0 + CityDims.EDGE, x0 + RAMP_A, false], [x0 + RAMP_A, x0 + RAMP_B, true], [x0 + RAMP_B, x1 - RAMP_B, false],
				[x1 - RAMP_B, x1 - RAMP_A, true], [x1 - RAMP_A, x1 - CityDims.EDGE, false]]
		for sp: Array in spans:
			var a: float = sp[0]
			var b: float = sp[1]
			if sp[2]:
				if side == 0:
					_up_quad(geo, a, b, so, si, low, CURB, CURB, low, tactile)
				else:
					_up_quad(geo, a, b, si, so, CURB, low, low, CURB, tactile)
				geo.g_wall_s(so, a, b, 0.0, low, sgn, curb)
				for xe: float in [a, b]:
					_both(geo, Vector3(xe, si, CURB), Vector3(xe, so, CURB), Vector3(xe, so, low), curb)
			else:
				geo.g_rect(a, b, minf(si, sc), maxf(si, sc), CURB, band)
				geo.g_rect(a, b, minf(so, sc), maxf(so, sc), CURB, curb)
				geo.g_wall_s(so, a, b, 0.0, CURB, sgn, curb)


## Plaza paving over rectangle r of the sidewalk: the surface (decal layer 1) and bands across it (layer 2).
static func _plaza_paving(geo: CityGeo, r: Rect2) -> void:
	var h := CURB + DECAL_PATCH
	geo.g_rect(r.position.x, r.end.x, r.position.y, r.end.y, h, CityPalette.c("plaza"))
	var n := maxi(int(r.size.y / 4.0), 1)
	for i in n:
		if i % 2 == 0:
			var a := r.position.y + r.size.y * float(i) / float(n)
			geo.g_rect(r.position.x + 0.6, r.end.x - 0.6, a + 0.3, a + r.size.y / float(n) - 0.3, h + DECAL_PATCH, CityPalette.c("plaza_alt"))


## A service alley on the block's sidewalk slab (CityPlan.alleys): darker service paving (decal layer 1) with a dark
## edge band each side and a drain line down the middle with a grate every 6 m (layer 2). No curb, walkway or trees.
static func _alley(geo: CityGeo, a: Dictionary) -> void:
	var r: Rect2 = a["rect"]
	var h := CURB + DECAL_PATCH
	var along := int(a["axis"])
	geo.g_rect(r.position.x, r.end.x, r.position.y, r.end.y, h, CityPalette.c("service"))
	var hl := CURB + DECAL_LINE
	if along == 0:
		var c := r.get_center().y
		geo.g_rect(r.position.x, r.end.x, r.position.y, r.position.y + 0.6, hl, CityPalette.c("service_dark"))
		geo.g_rect(r.position.x, r.end.x, r.end.y - 0.6, r.end.y, hl, CityPalette.c("service_dark"))
		geo.g_rect(r.position.x + 0.5, r.end.x - 0.5, c - 0.15, c + 0.15, hl, CityPalette.c("drain"))
		var x := r.position.x + 3.0
		while x < r.end.x - 2.0:
			geo.g_rect(x - 0.4, x + 0.4, c - 0.4, c - 0.15, hl, CityPalette.c("drain"))
			geo.g_rect(x - 0.4, x + 0.4, c + 0.15, c + 0.4, hl, CityPalette.c("drain"))
			x += 6.0
	else:
		var c := r.get_center().x
		geo.g_rect(r.position.x, r.position.x + 0.6, r.position.y, r.end.y, hl, CityPalette.c("service_dark"))
		geo.g_rect(r.end.x - 0.6, r.end.x, r.position.y, r.end.y, hl, CityPalette.c("service_dark"))
		geo.g_rect(c - 0.15, c + 0.15, r.position.y + 0.5, r.end.y - 0.5, hl, CityPalette.c("drain"))
		var s := r.position.y + 3.0
		while s < r.end.y - 2.0:
			geo.g_rect(c - 0.4, c - 0.15, s - 0.4, s + 0.4, hl, CityPalette.c("drain"))
			geo.g_rect(c + 0.15, c + 0.4, s - 0.4, s + 0.4, hl, CityPalette.c("drain"))
			s += 6.0


static func _open_lot(geo: CityGeo, l: Dictionary) -> void:
	var r: Rect2 = (l["rect"] as Rect2).grow(-0.6)
	var h := CURB + DECAL_PATCH
	match str(l["open"]):
		"garden":
			geo.g_slab(r.position.x, r.end.x, r.position.y, r.end.y, CURB, CURB + 0.25, CityPalette.c("curb"))
			geo.g_rect(r.position.x + 0.3, r.end.x - 0.3, r.position.y + 0.3, r.end.y - 0.3, CURB + 0.25 + DECAL_PATCH, CityPalette.c("lawn"))
		"plaza":
			_plaza_paving(geo, r)
		"court":
			geo.g_rect(r.position.x, r.end.x, r.position.y, r.end.y, h, CityPalette.c("asphalt_light"))
			var x := r.position.x + 2.6
			while x < r.end.x - 1.0:
				geo.g_rect(x - 0.06, x + 0.06, r.position.y + 0.5, r.position.y + 5.0, h + DECAL_PATCH, CityPalette.c("marking"))
				geo.g_rect(x - 0.06, x + 0.06, r.end.y - 5.0, r.end.y - 0.5, h + DECAL_PATCH, CityPalette.c("marking"))
				x += 2.6
		"park":
			geo.g_rect(r.position.x, r.end.x, r.position.y, r.end.y, h, CityPalette.c("lawn"))
			var c := r.get_center()
			geo.g_rect(c.x - 1.5, c.x + 1.5, r.position.y, r.end.y, h + DECAL_PATCH, CityPalette.c("plaza"))
			geo.g_rect(r.position.x, r.end.x, c.y - 1.5, c.y + 1.5, h + DECAL_PATCH, CityPalette.c("plaza"))
			geo.g_rect(c.x - 5.0, c.x + 5.0, c.y - 5.0, c.y + 5.0, h + DECAL_LINE, CityPalette.c("plaza"))


# --- Furniture -------------------------------------------------------------------------------------------
# Only what cannot move: tree pits under the street trees, plaza planters, the park fountain. Trees, lamps, signal poles,
# signs, benches and bins are CityProps (they fall over), placed by CityPropLayout.layout(); the shapes below are their
# prototypes, drawn upright at the origin of `xf`.

## `items` is CityPropLayout.layout(plan): a pit goes under every street tree, so pits and trees always line up.
static func furniture(geo: CityGeo, plan: CityPlan, items: Array) -> void:
	geo.tag("furniture")
	for it: Dictionary in items:
		if it["pit"]:
			geo.box(geo.frame(it["x"], it["s"], CURB), Vector3(0, 0.1, 0), Vector3(1.5, 0.2, 1.5), CityPalette.c("curb"), CityGeo.NO_BOTTOM, CityPalette.c("soil"))
	for l: Dictionary in plan.lots:
		if l["kind"] != "open":
			continue
		var r: Rect2 = (l["rect"] as Rect2).grow(-2.0)
		if r.size.x < 1.0 or r.size.y < 1.0:
			continue
		var c := r.get_center()
		if not plan.clear_at(c):
			continue
		match str(l["open"]):
			"plaza":
				geo.box(geo.frame(c.x, c.y, CURB), Vector3(0, 0.35, 0), Vector3(minf(r.size.x * 0.5, 4.0), 0.7, minf(r.size.y * 0.5, 4.0)), CityPalette.c("cream_light"), CityGeo.NO_BOTTOM, CityPalette.c("soil"))
			"park":
				# A fountain where the paths cross.
				var f := geo.frame(c.x, c.y, CURB)
				geo.prism(f, Vector3.ZERO, 3.4, 0.6, 8, CityPalette.c("cream_light"), 3.4, CityPalette.c("water"))
				geo.prism(f, Vector3(0, 0.6, 0), 0.7, 1.6, 6, CityPalette.c("cream_light"), 0.4)
				geo.prism(f, Vector3(0, 2.2, 0), 1.3, 0.25, 8, CityPalette.c("cream_light"), 1.3, CityPalette.c("water"), CityPalette.c("cream_light"))
	# A downtown plaza base's planters (CityPlan `planters`: fixed, looks only, like an open plaza's).
	for b: Dictionary in plan.buildings:
		for pl: Array in b.get("planters", []):
			var at: Vector2 = pl[0]
			var sz: Vector2 = pl[1]
			if plan.clear_at(at):
				geo.box(geo.frame(at.x, at.y, CURB), Vector3(0, 0.35, 0), Vector3(sz.x, 0.7, sz.y), CityPalette.c("cream_light"), CityGeo.NO_BOTTOM, CityPalette.c("soil"))


## String lights over every pedestrian street (city-variety.md): slim posts just inside the strip's edges, zig-zagging
## from side to side every STRING_PITCH, with a sagging wire between their tops (into `geo`) and bulbs along it (into
## `bulbs`, which takes the emissive farm-light material: no Light3D). Fixed looks, no collision. The wires cross the
## street a mech walks: their lowest point (a bulb's bottom, STRING_LOW under the posts' tops) stays over the crew
## clearance with 0.5 m to spare over a 0.2 m curb (posts 6.2 m until 2026-11-29: the wires hung at 5 m).
const STRING_PITCH := 10.0
const STRING_SAG := 1.1
const STRING_LOW := 0.1 + STRING_SAG + 0.22        ## post top -> the lowest bulb's bottom
const STRING_H := CityPlan.CREW_CLEAR + 0.7 + STRING_LOW
static func string_lights(geo: CityGeo, bulbs: CityGeo, plan: CityPlan) -> void:
	var keys := plan.forms.keys()
	keys.sort()
	var metal := CityPalette.c("metal_dark")
	for k: int in keys:
		if str(plan.forms[k]) != "pedestrian":
			continue
		var along_s := k < 65536
		var r := plan.seg_inner("s" if along_s else "x", (k % 65536) / 256, k % 256)
		var a := 1 if along_s else 0
		var length := r.size[a]
		var n := maxi(int((length - 14.0) / STRING_PITCH), 1)
		var tops: Array[Vector3] = []
		geo.tag("form.string_lights")
		bulbs.tag("form.bulbs")
		for i in n + 1:
			var p := Vector2.ZERO
			p[a] = r.position[a] + 7.0 + (length - 14.0) * float(i) / float(n)
			p[1 - a] = r.position[1 - a] + 0.8 if i % 2 == 0 else r.end[1 - a] - 0.8
			var f := geo.frame(p.x, p.y, 0.0)
			geo.prism(f, Vector3.ZERO, 0.1, STRING_H, 6, metal, 0.07, null, metal)
			tops.append(Vector3(p.x, p.y, STRING_H - 0.1))
		for i in tops.size() - 1:
			var steps := 6
			var prev := geo.g_point(tops[i].x, tops[i].y, tops[i].z)
			for st in range(1, steps + 1):
				var t := float(st) / float(steps)
				var q := tops[i].lerp(tops[i + 1], t)
				var sag := STRING_SAG * 4.0 * t * (1.0 - t)
				var cur := geo.g_point(q.x, q.y, q.z - sag)
				var d := cur - prev
				if d.length() > 0.01:
					var basis := Basis.looking_at(d.normalized(), Vector3.UP if absf(d.normalized().y) < 0.95 else Vector3.RIGHT)
					geo.box(Transform3D(basis, (prev + cur) * 0.5), Vector3.ZERO, Vector3(0.04, 0.04, d.length()), metal)
				if st < steps:
					bulbs.box(Transform3D(Basis.IDENTITY, cur - Vector3(0, 0.12, 0)), Vector3.ZERO, Vector3(0.2, 0.2, 0.2), CityPalette.c("bulb"))
				prev = cur


## A chunky low-poly tree: trunk and three stacked canopy shapes, in one of TREE_LEAVES' colourings.
## Closed underneath (trunk base + overhanging lower canopy) so walking beneath or toppling never reveals a hole.
static func tree(geo: CityGeo, xf: Transform3D, variant: int) -> void:
	var leaf: Array = TREE_LEAVES[variant]
	geo.prism(xf, Vector3.ZERO, 0.22, 2.6, 5, CityPalette.c("trunk"), 0.16, null, CityPalette.c("trunk"))
	geo.prism(xf, Vector3(0, 2.2, 0), 1.25, 1.1, 6, CityPalette.c(leaf[0]), 1.75, CityPalette.c(leaf[0]), CityPalette.c(leaf[0]))
	geo.prism(xf, Vector3(0, 3.3, 0), 1.75, 1.2, 6, CityPalette.c(leaf[1]), 1.2, CityPalette.c(leaf[1]))
	geo.prism(xf, Vector3(0, 4.5, 0), 1.2, 1.1, 6, CityPalette.c(leaf[2]), 0.0)


## A street lamp; its arm reaches along local +Z (toward the road). Closed underneath: it can be knocked over.
static func lamp(geo: CityGeo, xf: Transform3D) -> void:
	geo.prism(xf, Vector3.ZERO, 0.2, 0.9, 6, CityPalette.c("metal_dark"), 0.13, null, CityPalette.c("metal_dark"))
	geo.prism(xf, Vector3(0, 0.9, 0), 0.11, 5.6, 6, CityPalette.c("metal_dark"), 0.09)
	geo.box(xf, Vector3(0, 6.45, 0.8), Vector3(0.14, 0.14, 1.9), CityPalette.c("metal_dark"))
	geo.box(xf, Vector3(0, 6.36, 1.5), Vector3(0.42, 0.16, 0.95), CityPalette.c("cream_light"))


## A bench facing local +Z. Closed underneath: it can be knocked over.
static func bench(geo: CityGeo, xf: Transform3D) -> void:
	geo.box(xf, Vector3(0, 0.45, 0), Vector3(1.9, 0.1, 0.55), CityPalette.c("trunk"))
	geo.box(xf, Vector3(0, 0.8, -0.27), Vector3(1.9, 0.45, 0.08), CityPalette.c("trunk"))
	for x: float in [-0.8, 0.8]:
		geo.box(xf, Vector3(x, 0.22, 0), Vector3(0.1, 0.44, 0.5), CityPalette.c("metal_dark"), CityGeo.ALL)


static func signal_pole(geo: CityGeo, xf: Transform3D) -> void:
	geo.prism(xf, Vector3.ZERO, 0.12, 4.2, 6, CityPalette.c("metal_dark"), 0.1, null, CityPalette.c("metal_dark"))
	geo.box(xf, Vector3(0, 4.7, 0), Vector3(0.45, 1.2, 0.4), CityPalette.c("metal_dark"))
	var lights := ["terracotta", "marking_yellow", "leaf"]
	for i in 3:
		geo.box(xf, Vector3(0, 5.05 - 0.35 * float(i), 0.22), Vector3(0.24, 0.24, 0.06), CityPalette.c(lights[i]))


## A street-name sign post: a pole with two blades crossed on top.
static func sign_post(geo: CityGeo, xf: Transform3D) -> void:
	geo.prism(xf, Vector3.ZERO, 0.07, 3.2, 5, CityPalette.c("metal_dark"), 0.06, null, CityPalette.c("metal_dark"))
	geo.box(xf, Vector3(0, 3.1, 0.35), Vector3(0.05, 0.28, 0.9), CityPalette.c("sage_dark"))
	geo.box(xf, Vector3(0.35, 3.42, 0), Vector3(0.9, 0.28, 0.05), CityPalette.c("sage_dark"))
	geo.box(xf, Vector3(0, 3.62, 0), Vector3(0.12, 0.08, 0.12), CityPalette.c("metal_dark"))


## A litter bin. Closed underneath: it can be knocked over.
static func bin(geo: CityGeo, xf: Transform3D) -> void:
	geo.box(xf, Vector3(0, 0.45, 0), Vector3(0.55, 0.9, 0.55), CityPalette.c("sage_dark"), CityGeo.ALL, CityPalette.c("metal_dark"))


# --- Ceiling ---------------------------------------------------------------------------------------------
# The underside of the deck above (docs/design/ceiling-and-pillars.md). A regular grid (CityDims): girders along the arc
# every GIRDER_PITCH, ribs across every RIB_PITCH, panels of half a bay each way in three tones, one long light strip down
# the middle of each girder bay, a service duct beside every other girder, a few access hatches. Pillars meet it in a
# drop panel (CityBuildings.capital), where the strips stop. Where the deck above has a hole the ceiling is cut back to
# whole panels, and you see the thickness of the slab, a rim beam and a rim light.

const RIM_DROP := 2.4


static func _in_any(rects: Array[Rect2], x: float, s: float) -> bool:
	for r in rects:
		if r.has_point(Vector2(x, s)):
			return true
	return false


## Builds the ceiling over `area`. The strips go to their own geometry (they take the emissive material). Returns the
## strips' x positions, for the light rig.
static func ceiling(geo: CityGeo, strips: CityGeo, area: Rect2, plan: CityPlan, rng: RandomNumberGenerator) -> PackedFloat32Array:
	return ceiling_range(geo, strips, area, plan, rng, 0, ceiling_steps(area))


## How many steps ceiling_range() splits the ceiling over `area` into: one per girder bay (panels, strip, ribs), one per
## girder line (girder, duct), one for the openings' edges.
static func ceiling_steps(area: Rect2) -> int:
	var x0 := floorf(area.position.x / CityDims.GIRDER_PITCH) * CityDims.GIRDER_PITCH
	var x1 := ceilf(area.end.x / CityDims.GIRDER_PITCH) * CityDims.GIRDER_PITCH
	var nx := int(round((x1 - x0) / CityDims.GIRDER_PITCH))
	return nx + (nx + 1) + 1


## Steps [from, to) of ceiling() (CityDistrict's incremental build): calling it over consecutive ranges into the same
## geos with the same rng gives exactly one ceiling() call's triangles, order and rng draws. Returns the strips' x
## positions of the bays in the range (concatenate them).
## `cols` (an Array, optional): every part that hangs below the ceiling's plane is also appended to it as a solid for the
## collision (W1.5 "Ceiling cover", docs/design/collision-survey.md): {k: kind, x0, x1, s0, s1, y0, y1}, a box upright at
## ((x0 + x1) / 2, (s0 + s1) / 2, (y0 + y1) / 2) of (x1 - x0, y1 - y0, s1 - s0), the drawn box's own numbers (kinds
## girder, duct, rib, hatch; a strip as its facet piece with the rib it hangs from; an opening's rim beam as its four
## sides, CityDistrict cuts the long ones into facet pieces). Drawing is unchanged either way.
static func ceiling_range(geo: CityGeo, strips: CityGeo, area: Rect2, plan: CityPlan, rng: RandomNumberGenerator, from: int, to: int,
		cols: Variant = null) -> PackedFloat32Array:
	var height := plan.p("ceiling")
	var x0 := floorf(area.position.x / CityDims.GIRDER_PITCH) * CityDims.GIRDER_PITCH
	var x1 := ceilf(area.end.x / CityDims.GIRDER_PITCH) * CityDims.GIRDER_PITCH
	var s0 := floorf(area.position.y / CityDims.RIB_PITCH) * CityDims.RIB_PITCH
	var s1 := ceilf(area.end.y / CityDims.RIB_PITCH) * CityDims.RIB_PITCH
	var tones := [CityPalette.c("ceil_a"), CityPalette.c("ceil_b"), CityPalette.c("ceil_c")]
	var nx := int(round((x1 - x0) / CityDims.GIRDER_PITCH))
	var ns := int(round((s1 - s0) / CityDims.RIB_PITCH))
	var strip_x := PackedFloat32Array()
	var rib := CityPalette.c("rib")
	var walled := plan.p("walls") >= 0.5      # CityPlan.boundary() is non-empty: the ceiling's strips stop at the walls
	var holes: Array[Rect2] = []
	for o: Rect2 in plan.site.openings:
		holes.append(CityDims.ceiling_opening(o))
	var pads := plan.ceiling_heads()     # drop panels: no strip runs through a pillar's (or a downtown tower's) head
	for i in range(clampi(from, 0, nx), clampi(to, 0, nx)):
		var gx := x0 + float(i) * CityDims.GIRDER_PITCH
		var mid_x := gx + CityDims.PANEL_X
		strip_x.append(mid_x)
		for j in ns:
			var rs := s0 + float(j) * CityDims.RIB_PITCH
			for a in 2:
				for b in 2:
					var px := gx + CityDims.PANEL_X * float(a)
					var ps := rs + CityDims.PANEL_S * float(b)
					if _in_any(holes, px + CityDims.PANEL_X * 0.5, ps + CityDims.PANEL_S * 0.5):
						continue
					var tone: Color = tones[(i * 2 + a + (j * 2 + b) * 2 + (i * j) % 2) % 3]
					geo.tag("ceil.panel")
					geo.g_rect(px, px + CityDims.PANEL_X, ps, ps + CityDims.PANEL_S, height, tone, false)
					if rng.randf() < 0.035:      # an access hatch into the deck above
						geo.tag("ceil.hatch")
						var cx := px + CityDims.PANEL_X * 0.5 + 1.2
						var cs := ps + CityDims.PANEL_S * 0.5
						geo.g_rect(cx - 1.5, cx + 1.5, cs - 1.5, cs + 1.5, height - 0.04, CityPalette.c("metal_dark"), false)
						geo.g_rect(cx - 1.2, cx + 1.2, cs - 1.2, cs + 1.2, height - 0.07, CityPalette.c("concrete_dark"), false)
						_ceil_col(cols, "hatch", cx - 1.5, cx + 1.5, cs - 1.5, cs + 1.5, height - 0.07, height + CEIL_COL_UP)
			# The light strip in this bay: one long line hung just below the ribs, in facet-long pieces.
			var br := CityGeo.breaks(rs, rs + CityDims.RIB_PITCH)
			geo.tag("ceil.strip_rib")
			strips.tag("strip")
			for k in br.size() - 1:
				var sa := br[k]
				var sb := br[k + 1]
				# Inside the boundary walls only: a piece running on into a wall ended a hair (0.5 mm) from a farm fin's face.
				if walled:
					if mid_x < plan.extent.position.x or mid_x > plan.extent.end.x:
						continue
					sa = maxf(sa, plan.extent.position.y)
					sb = minf(sb, plan.extent.end.y)
					if sb - sa < 0.1:
						continue
				var mid := (sa + sb) * 0.5
				if _in_any(holes, mid_x, mid) or _in_any(pads, mid_x, mid):
					continue
				if _low_over_ramp(plan, mid_x - 0.65, mid_x + 0.65, sa, sb, height - 1.4):
					continue      # a mech walking the ramp below would pass through it (W1.5: the box's ends cap the gap)
				var length := (sb - sa) * 1.005
				strips.box(geo.frame(mid_x, mid, height - 1.25), Vector3.ZERO, Vector3(1.3, 0.3, length), CityPalette.c("strip"))
				geo.box(geo.frame(mid_x, mid, height - 0.55), Vector3.ZERO, Vector3(0.5, 1.1, length), rib)
				_ceil_col(cols, "strip", mid_x - 0.65, mid_x + 0.65, sa, sb, height - 1.4, height + CEIL_COL_UP)
			# Ribs across, one piece per girder bay so an opening can interrupt them.
			geo.tag("ceil.rib")
			for e in 2:
				var rib_s := rs + CityDims.RIB_PITCH * float(e)
				if (e == 1 and j < ns - 1) or _in_any(holes, mid_x, rib_s):
					continue
				# A rib ending at an opening's edge has no end face there: it lay in the plane of the opening's inside face
				# (and of the cut face of the floor hole above), which covers it.
				var ends := CityGeo.ALL
				if _in_any(holes, gx + CityDims.GIRDER_PITCH + 0.5, rib_s):
					ends -= CityGeo.PX
				if _in_any(holes, gx - 0.5, rib_s):
					ends -= CityGeo.NX
				var cut := _low_ramp_x(plan, gx, gx + CityDims.GIRDER_PITCH, rib_s - 0.6, rib_s + 0.6, height - 0.8)
				if cut.is_empty():
					geo.box(geo.frame(mid_x, rib_s, height - 0.3), Vector3.ZERO, Vector3(CityDims.GIRDER_PITCH, 1.0, 1.2), rib, ends)
					_ceil_col(cols, "rib", gx, gx + CityDims.GIRDER_PITCH, rib_s - 0.6, rib_s + 0.6, height - 0.8, height + 0.2)
				else:
					# Left out over a ramp a mech walking it would pass through (W1.5): the pieces either side, capped at the cut.
					for sp: Array in _spans(gx, gx + CityDims.GIRDER_PITCH, cut):
						var pe := ends
						if float(sp[0]) > gx + 0.001:
							pe |= CityGeo.NX
						if float(sp[1]) < gx + CityDims.GIRDER_PITCH - 0.001:
							pe |= CityGeo.PX
						geo.box(geo.frame((float(sp[0]) + float(sp[1])) * 0.5, rib_s, height - 0.3), Vector3.ZERO,
								Vector3(float(sp[1]) - float(sp[0]), 1.0, 1.2), rib, pe)
						_ceil_col(cols, "rib", sp[0], sp[1], rib_s - 0.6, rib_s + 0.6, height - 0.8, height + 0.2)
	for i in range(clampi(from - nx, 0, nx + 1), clampi(to - nx, 0, nx + 1)):
		var gx := x0 + float(i) * CityDims.GIRDER_PITCH
		for j in ns:
			for half in 2:      # two pieces per bay so the girder follows the curve
				var mid := s0 + (float(j) + 0.25 + 0.5 * float(half)) * CityDims.RIB_PITCH
				if _in_any(holes, gx, mid):
					continue
				geo.tag("ceil.girder")
				geo.box(geo.frame(gx, mid, height - 0.7), Vector3.ZERO, Vector3(1.5, 2.2, CityDims.RIB_PITCH * 0.505), rib)
				var hl := CityDims.RIB_PITCH * 0.2525
				_ceil_col(cols, "girder", gx - 0.75, gx + 0.75, mid - hl, mid + hl, height - 1.8, height + 0.4)
				if i % 2 == 0 and not _in_any(pads, gx + 1.7, mid):      # service duct
					geo.tag("ceil.duct")
					geo.box(geo.frame(gx + 1.7, mid, height - 1.5), Vector3.ZERO, Vector3(1.1, 0.8, CityDims.RIB_PITCH * 0.505), CityPalette.c("metal"))
					_ceil_col(cols, "duct", gx + 1.15, gx + 2.25, mid - hl, mid + hl, height - 1.9, height - 1.1)
	if from <= 2 * nx + 1 and to > 2 * nx + 1:
		geo.tag("ceil.opening")
		strips.tag("rim_light")
		for hole in holes:
			_opening(geo, strips, hole, height, plan.site.slab)
			# The rim beam (and the rim light under it) round the opening, from the light's face up into the slab.
			var rm := CityDims.RIM
			var lo := height - RIM_DROP - 0.03
			_ceil_col(cols, "rim", hole.position.x - rm, hole.position.x, hole.position.y - rm, hole.end.y + rm, lo, height + CEIL_COL_UP)
			_ceil_col(cols, "rim", hole.end.x, hole.end.x + rm, hole.position.y - rm, hole.end.y + rm, lo, height + CEIL_COL_UP)
			_ceil_col(cols, "rim", hole.position.x, hole.end.x, hole.position.y - rm, hole.position.y, lo, height + CEIL_COL_UP)
			_ceil_col(cols, "rim", hole.position.x, hole.end.x, hole.end.y, hole.end.y + rm, lo, height + CEIL_COL_UP)
	return strip_x


## Whether ramp part r (of this plan's deck) runs under [x0, x1] x [s0, s1] with its surface less than
## CityPlan.BRIDGE_CLEAR below y0: a mech walking the ramp would pass through anything hanging down to y0 there.
static func ramp_low(plan: CityPlan, r: Dictionary, x0: float, x1: float, s0: float, s1: float, y0: float) -> bool:
	if x1 <= float(r["x0"]) or x0 >= float(r["x1"]):
		return false
	var span := ramp_span(r, plan.site.slab)
	var a := maxf(s0, span.x)
	var b := minf(s1, span.y)
	return b > a and maxf(CityPlan.ramp_height(r, a), CityPlan.ramp_height(r, b)) + CityPlan.BRIDGE_CLEAR > y0


## Ceiling parts are left out over a ramp where a mech walking it would pass through them (W1.5 follow-on, the ramp's
## width plus LOW_RAMP_PAD a side): a light strip piece whole, a rib in pieces either side (CityDistrict collides what is
## drawn). Over section seeds 1-40 x 2 / 3 / 5 decks that is ribs and strips only (tests/rim_cut_probe.gd): girders, ducts
## and rim beams always leave a ramp BRIDGE_CLEAR.
const LOW_RAMP_PAD := 0.5
static func _low_over_ramp(plan: CityPlan, x0: float, x1: float, s0: float, s1: float, y0: float) -> bool:
	for r: Dictionary in plan.ramps:
		if ramp_low(plan, r, x0 - LOW_RAMP_PAD, x1 + LOW_RAMP_PAD, s0, s1, y0):
			return true
	return false


## The x intervals of [x0, x1] over a low ramp (_low_over_ramp), each the ramp's width plus LOW_RAMP_PAD a side.
static func _low_ramp_x(plan: CityPlan, x0: float, x1: float, s0: float, s1: float, y0: float) -> Array:
	var out := []
	for r: Dictionary in plan.ramps:
		if ramp_low(plan, r, x0 - LOW_RAMP_PAD, x1 + LOW_RAMP_PAD, s0, s1, y0):
			out.append([float(r["x0"]) - LOW_RAMP_PAD, float(r["x1"]) + LOW_RAMP_PAD])
	return out


## [u0, u1] less every interval in `cuts`: the pieces left, as [[a, b], ...] in order.
static func _spans(u0: float, u1: float, cuts: Array) -> Array:
	var out := [[u0, u1]]
	for c: Array in cuts:
		var nxt := []
		for sp: Array in out:
			if float(c[0]) > float(sp[0]) + 0.001:
				nxt.append([float(sp[0]), minf(float(sp[1]), float(c[0]))])
			if float(c[1]) < float(sp[1]) - 0.001:
				nxt.append([maxf(float(sp[0]), float(c[1])), float(sp[1])])
		out = nxt.filter(func(q: Array) -> bool: return float(q[1]) - float(q[0]) > 0.001)
	return out


## How far a ceiling part's solid reaches up past the ceiling's plane, into the slab collider over it (no seam between).
const CEIL_COL_UP := 0.3


static func _ceil_col(cols: Variant, k: String, x0: float, x1: float, s0: float, s1: float, y0: float, y1: float) -> void:
	if cols != null:
		(cols as Array).append({"k": k, "x0": x0, "x1": x1, "s0": s0, "s1": s1, "y0": y0, "y1": y1})


## The edge of a hole in the ceiling: the cut face of the slab above, a rim beam hanging below it, a rim light.
static func _opening(geo: CityGeo, strips: CityGeo, o: Rect2, h: float, slab: float) -> void:
	var cut := CityPalette.c("concrete")
	var beam := CityPalette.c("concrete_dark")
	var lo := h - RIM_DROP
	var hi := h + slab
	var x0 := o.position.x
	var x1 := o.end.x
	var s0 := o.position.y
	var s1 := o.end.y
	# Inside faces, from the bottom of the rim beam up through the slab.
	geo.g_wall_x(x0, s0, s1, lo, hi, 1.0, cut)
	geo.g_wall_x(x1, s0, s1, lo, hi, -1.0, cut)
	geo.g_wall_s(s0, x0, x1, lo, hi, 1.0, cut)
	geo.g_wall_s(s1, x0, x1, lo, hi, -1.0, cut)
	# Rim beam: underside and outer faces.
	geo.g_rect(x0 - CityDims.RIM, x0, s0 - CityDims.RIM, s1 + CityDims.RIM, lo, beam, false)
	geo.g_rect(x1, x1 + CityDims.RIM, s0 - CityDims.RIM, s1 + CityDims.RIM, lo, beam, false)
	geo.g_rect(x0, x1, s0 - CityDims.RIM, s0, lo, beam, false)
	geo.g_rect(x0, x1, s1, s1 + CityDims.RIM, lo, beam, false)
	geo.g_wall_x(x0 - CityDims.RIM, s0 - CityDims.RIM, s1 + CityDims.RIM, lo, h, -1.0, beam)
	geo.g_wall_x(x1 + CityDims.RIM, s0 - CityDims.RIM, s1 + CityDims.RIM, lo, h, 1.0, beam)
	geo.g_wall_s(s0 - CityDims.RIM, x0 - CityDims.RIM, x1 + CityDims.RIM, lo, h, -1.0, beam)
	geo.g_wall_s(s1 + CityDims.RIM, x0 - CityDims.RIM, x1 + CityDims.RIM, lo, h, 1.0, beam)
	# Rim light under the beam.
	var m := CityDims.RIM * 0.5
	strips.g_rect(x0 - m - 0.3, x0 - m + 0.3, s0 - m, s1 + m, lo - 0.03, CityPalette.c("strip"), false)
	strips.g_rect(x1 + m - 0.3, x1 + m + 0.3, s0 - m, s1 + m, lo - 0.03, CityPalette.c("strip"), false)
	strips.g_rect(x0 - m, x1 + m, s0 - m - 0.3, s0 - m + 0.3, lo - 0.03, CityPalette.c("strip"), false)
	strips.g_rect(x0 - m, x1 + m, s1 + m - 0.3, s1 + m + 0.3, lo - 0.03, CityPalette.c("strip"), false)


# --- Backdrop --------------------------------------------------------------------------------------------

## What lies past the district: more deck, the avenue climbing on, and plain blocks in hazy colours. No detail, no
## collision: scenery for the curved horizon.
static func backdrop_area(plan: CityPlan) -> Rect2:
	var e := plan.extent
	return Rect2(e.position.x - BACK_X, e.position.y - BACK_S, e.size.x + BACK_X * 2.0, e.size.y + BACK_S * 2.0)


## The backdrop beyond one side only (a window wall's view): the extent pushed out past that side.
static func backdrop_edge(plan: CityPlan, side: int) -> Rect2:
	var e := plan.extent
	match side:
		0: return Rect2(e.position.x, e.position.y, e.size.x + BACK_X, e.size.y)
		1: return Rect2(e.position.x - BACK_X, e.position.y, e.size.x + BACK_X, e.size.y)
		2: return Rect2(e.position.x, e.position.y, e.size.x, e.size.y + BACK_S)
	return Rect2(e.position.x, e.position.y - BACK_S, e.size.x, e.size.y + BACK_S)


## Fills `area` (default: all round the district) outside the extent.
static func backdrop(geo: CityGeo, plan: CityPlan, rng: RandomNumberGenerator, area: Rect2 = Rect2()) -> void:
	var e := plan.extent
	if not area.has_area():
		area = backdrop_area(plan)
	var ground := CityPalette.c("sidewalk_band")
	var h := -0.02
	_back_rect(geo, area.position.x, area.end.x, area.position.y, e.position.y, h, ground)
	_back_rect(geo, area.position.x, area.end.x, e.end.y, area.end.y, h, ground)
	_back_rect(geo, area.position.x, e.position.x, e.position.y, e.end.y, h, ground)
	_back_rect(geo, e.end.x, area.end.x, e.position.y, e.end.y, h, ground)
	# The avenue carries on up the curve, and the cross streets run on out to the sides.
	var av := plan.avenue_x()
	var av_mid := (av.x + av.y) * 0.5
	for road: Dictionary in plan.roads_x:
		_back_rect(geo, float(road["a"]), float(road["b"]), area.position.y, e.position.y, 0.0, CityPalette.c("asphalt"))
		_back_rect(geo, float(road["a"]), float(road["b"]), e.end.y, area.end.y, 0.0, CityPalette.c("asphalt"))
		if road["kind"] == "avenue" or road["kind"] == "spine":
			_back_rect(geo, av_mid - 5.2, av_mid + 5.2, area.position.y, e.position.y, 0.01, CityPalette.c("lane_tan"))
			_back_rect(geo, av_mid - 5.2, av_mid + 5.2, e.end.y, area.end.y, 0.01, CityPalette.c("lane_tan"))
	for road: Dictionary in plan.roads_s:
		_back_rect(geo, area.position.x, e.position.x, float(road["a"]), float(road["b"]), 0.0, CityPalette.c("asphalt"))
		_back_rect(geo, e.end.x, area.end.x, float(road["a"]), float(road["b"]), 0.0, CityPalette.c("asphalt"))
	# Far blocks: one plain box per cell of a coarse grid, kept off the roads.
	var far := ["far_a", "far_b", "far_c", "far_d", "far_a"]
	var cell := 24.0
	var radius := plan.p("radius")
	var top := plan.stand_limit()
	var x := area.position.x + cell * 0.5
	while x < area.end.x:
		var s := area.position.y + cell * 0.5
		while s < area.end.y:
			var inside := e.grow(2.0).has_point(Vector2(x, s))
			var on_road := false
			for road: Dictionary in plan.roads_x:
				if x + cell * 0.4 > float(road["a"]) and x - cell * 0.4 < float(road["b"]):
					on_road = true
			if not inside and not e.grow(cell * 0.45).has_point(Vector2(x, s)):
				for road: Dictionary in plan.roads_s:
					if s + cell * 0.4 > float(road["a"]) and s - cell * 0.4 < float(road["b"]) and (x < e.position.x or x > e.end.x):
						on_road = true
			var roll := rng.randf()
			var height := rng.randf_range(7.0, top)
			var w := rng.randf_range(0.55, 0.8) * cell
			var d := rng.randf_range(0.55, 0.8) * cell * (radius - height) / radius
			var col := CityPalette.c(far[rng.randi_range(0, far.size() - 1)])
			if not inside and not on_road and not e.grow(cell * 0.45).has_point(Vector2(x, s)) and roll < 0.85:
				geo.box(geo.frame(x, s, 0.0), Vector3(0, height * 0.5 - 0.5, 0), Vector3(w, height + 1.0, d), col, CityGeo.NO_BOTTOM, CityPalette.c("roof"))
			s += cell
		x += cell


static func _back_rect(geo: CityGeo, x0: float, x1: float, s0: float, s1: float, h: float, col: Color) -> void:
	if x1 - x0 > 0.01 and s1 - s0 > 0.01:
		geo.g_rect(x0, x1, s0, s1, h, col)
