extends TestCase
## PROBE (not in -TestAll): the overhead clearance audit (docs/design/collision-survey.md "Overhead clearance").
## Builds whole stacks (CityGeo.audit on: every visible triangle carries its generator's tag), turns every visible
## triangle of each deck and of the deck above into a trimesh on a layer of its own (VIS), then on a grid over the deck:
##   down: from just under the ceiling, rays down through the collision find every walkable surface in the column (faces
##         facing up: the floor, a ramp, a bridge, a roof);
##   up:   from each, 0.3 m over it, a ray up to CREW_CLEAR against the collision and one against the VIS trimesh; the
##         first face that faces down-ish (not a wall grazed going up). A hit is an overhead lower than the crew clearance
##         above that point, as collided or as drawn.
## Points are classed by the surface they stand on (floor: within 1.5 m of the deck's floor; ramp; roof: anything higher)
## and grouped by what they hit (the generator tag or the collider's name). Props (knockable furniture, MultiMeshes) are
## not in VIS: test_overhead_clearance checks their layout against the carriageway.
## Run: .\test_runner.ps1 -TestName overhead_probe   (OH_SEEDS=1,7 picks seeds, OH_DECKS=3 the deck count, OH_STEP=1.5)

const TEST_TIMEOUT := 1800
const VIS := 1 << 19
const UP_TOL := 0.3
var CREW_CLEAR := 13.0     ## OH_CLEAR overrides

var hits := {}      ## "surface|via|tag" -> {n, worst, at}
var columns := 0
var surfaces := {}  ## surface kind -> points sampled


func setup() -> void:
	timeout_sec = 1800.0
	var seeds := [1, 7, 22]
	var env := OS.get_environment("OH_SEEDS")
	if env != "":
		seeds = []
		for p in env.split(","):
			seeds.append(int(p))
	var decks := 3
	if OS.get_environment("OH_DECKS") != "":
		decks = int(OS.get_environment("OH_DECKS"))
	var step := 1.5
	if OS.get_environment("OH_STEP") != "":
		step = float(OS.get_environment("OH_STEP"))
	if OS.get_environment("OH_CLEAR") != "":
		CREW_CLEAR = float(OS.get_environment("OH_CLEAR"))
	print("[oh] crew clearance %.2f m (CityPlan.BRIDGE_CLEAR %.2f)" % [CREW_CLEAR, CityPlan.BRIDGE_CLEAR])
	for sd: int in seeds:
		await _audit(sd, decks, step)
	var keys := hits.keys()
	keys.sort()
	for k in keys:
		var m: Dictionary = hits[k]
		print("[oh] %-56s n %6d <3,6,9,11,13 %s cases %d lowest %.2f m at %s" % [k, m["n"], str(m["b"]), (m["cases"] as Dictionary).size(), m["worst"], m["at"]])
	print("[oh] surfaces sampled: %s" % str(surfaces))
	finish()


func _audit(seed_: int, decks: int, step: float) -> void:
	var sec := SectionPlan.make({"seed": seed_, "decks": decks})
	CityGeo.audit = true
	var stack := CityStack.new()
	add_child(stack)
	var t0 := Time.get_ticks_msec()
	stack.build(sec)
	CityGeo.audit = false
	print("[oh] seed %d built %d decks in %d ms" % [seed_, stack.decks.size(), Time.get_ticks_msec() - t0])
	var space := stack.get_world_3d().direct_space_state
	for k in stack.decks.size():
		var d := stack.decks[k]
		var vis := StaticBody3D.new()
		vis.collision_layer = VIS
		vis.collision_mask = 0
		stack.add_child(vis)
		var srcs: Array = []
		var nodes: Array[Node] = [d]
		if k > 0:
			nodes.append(stack.decks[k - 1])
		for root in nodes:
			_collect(root, vis, srcs)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var t1 := Time.get_ticks_msec()
		var n := 0
		if OS.get_environment("OH_RAMPS") != "":
			n = _ramp_audit(space, d, srcs, "%d/%d:%d" % [seed_, decks, k])
		else:
			n = _columns(space, d, step, srcs, "%d/%d:%d" % [seed_, decks, k])
		print("[oh] seed %d deck %d: %d columns, %d ms" % [seed_, k, n, Time.get_ticks_msec() - t1])
		vis.queue_free()
	stack.queue_free()
	await frames(2)


func _collect(root: Node, vis: StaticBody3D, srcs: Array) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree() or String(mi.get_path()).contains("Backdrop"):
			continue
		var faces := mi.mesh.get_faces()
		if faces.is_empty():
			continue
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.transform = vis.global_transform.affine_inverse() * mi.global_transform
		vis.add_child(cs)
		srcs.append([mi.get_meta("audit_tags", null), String(root.name) + "/" + String(mi.name)])


func _tag_of(srcs: Array, shape_idx: int, face: int) -> String:
	if shape_idx < 0 or shape_idx >= srcs.size():
		return "?"
	var s: Array = srcs[shape_idx]
	var name: String = s[1]
	if s[0] == null or face < 0:
		return name
	var j := (s[0][0] as PackedInt32Array).bsearch(face, false) - 1
	return name if j < 0 else name.get_slice("/", 0) + "/" + (s[0][1] as PackedStringArray)[j]


func _col_name(h: Dictionary) -> String:
	var co := h["collider"] as CollisionObject3D
	if co == null:
		return "?"
	var nm := String(co.get_parent().name) + "/" + String(co.name)
	var so := co.shape_find_owner(int(h["shape"]))
	if so >= 0:
		var ow := co.shape_owner_get_owner(so) as Node
		if ow != null and ow.has_meta("col_kind"):
			nm += ":" + str(ow.get_meta("col_kind"))
	return nm


## What a walkable point stands on: "ramp_top" / "ramp_bottom" (on a ramp's surface), "under_ramp" (the floor under a
## bottom part's raised stretch: open between its piers, the plan's reach mask leaves ramps out), "floor", "roof"
## (higher, under the ceiling's own parts), "ceiling_top" (on a ceiling part: not a place) or "low".
func _surface(d: CityDistrict, a: Vector3) -> String:
	for r: Dictionary in d.plan.ramps:
		var lo := minf(float(r["s_top"]), float(r["s_foot"]))
		var hi := maxf(float(r["s_top"]), float(r["s_foot"]))
		if a.x < float(r["x0"]) - 0.2 or a.x > float(r["x1"]) + 0.2 or a.y < lo - 0.5 or a.y > hi + 0.5:
			continue
		var rh := CityPlan.ramp_height(r, a.y)
		if absf(rh - a.z) < 0.35:
			return "ramp_" + str(r["role"])
		if r["role"] == "bottom" and absf(a.z) < 1.5 and rh > CityStreets.PIER_MIN + 0.5:
			return "under_ramp"
	if absf(a.z) < 1.5:
		return "floor"
	if a.z < 0.0:
		return "low"
	return "roof" if a.z < d.plan.p("ceiling") - 3.0 else "ceiling_top"


func _columns(space: PhysicsDirectSpaceState3D, d: CityDistrict, step: float, srcs: Array, what: String) -> int:
	var clear := CREW_CLEAR
	var e := d.plan.extent.grow(-0.5)
	var ceil_h := d.plan.p("ceiling")
	var bottom := -d.plan.site.slab - 3.0
	var qd := PhysicsRayQueryParameters3D.new()
	qd.collision_mask = 0xFFFFFFFF & ~VIS
	qd.hit_back_faces = true
	# Up rays see only faces facing them (undersides): a ray starting inside something standing on the floor (a bench, a
	# platform, a planter) does not count its own top from inside.
	var qv := PhysicsRayQueryParameters3D.new()
	qv.collision_mask = VIS
	qv.hit_back_faces = false
	var qc := PhysicsRayQueryParameters3D.new()
	qc.collision_mask = 0xFFFFFFFF & ~VIS
	qc.hit_back_faces = false
	var reach := SiteFit.reach_mask(d.plan, SiteFit.arrival(d.plan), SiteFit.MECH_R)
	var n := 0
	var x := e.position.x + step * 0.37
	while x < e.end.x:
		var s := e.position.y + step * 0.41
		while s < e.end.y:
			n += 1
			var from := d.to_global(d.ring.arc_to_world(x, s, ceil_h - 0.5))
			var to := d.to_global(d.ring.arc_to_world(x, s, bottom))
			var prev_h := INF      # the walkable surface found last in this column: one within 1 m under it is inside a solid
			for _i in 10:
				qd.from = from
				qd.to = to
				var h := space.intersect_ray(qd)
				if h.is_empty():
					break
				var p: Vector3 = h["position"]
				var up := d.ring.up_at(d.to_local(p))
				up = (d.global_transform.basis * up).normalized()
				from = p - up * 0.02
				if (h["normal"] as Vector3).dot(up) < 0.7:
					continue
				var a := d.ring.world_to_arc(d.to_local(p))
				if prev_h - a.z < 1.0:
					continue
				prev_h = a.z
				var kind := _surface(d, a)
				if kind == "floor" and not reach.has(Vector2(a.x, a.y), SiteFit.MECH_R):
					kind = "floor_unreached"
				surfaces[kind] = int(surfaces.get(kind, 0)) + 1
				if kind == "floor_unreached" or kind == "low" or kind == "ceiling_top":
					continue
				var p0 := p + up * UP_TOL
				var p1 := p + up * clear
				var hv := _first_flat(space, qv, p0, p1, up)
				if not hv.is_empty():
					var dv := p.distance_to(hv["position"])
					_note(kind, "drawn", _tag_of(srcs, int(hv["shape"]), int(hv.get("face_index", -1))), dv, what, a)
				var hc := _first_flat(space, qc, p0, p1, up)
				if not hc.is_empty():
					var dc := p.distance_to(hc["position"])
					_note(kind, "collided", _col_name(hc), dc, what, a)
			s += step
		x += step
	return n




static func qd_hit(space: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D) -> Dictionary:
	return space.intersect_ray(q)


## The first hit from p0 toward p1 on a face lying flat enough (|n . up| > 0.3): a wall grazed going up does not count.
static func _first_flat(space: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D, p0: Vector3, p1: Vector3, up: Vector3) -> Dictionary:
	var from := p0
	for _i in 6:
		q.from = from
		q.to = p1
		var h := space.intersect_ray(q)
		if h.is_empty():
			return {}
		if absf((h["normal"] as Vector3).dot(up)) > 0.3:
			return h
		from = (h["position"] as Vector3) + up * 0.01
	return {}


const BUCKETS := [3.0, 6.0, 9.0, 11.0, 13.0]


func _note(kind: String, via: String, tag: String, dist: float, what: String, a: Vector3) -> void:
	var t := tag.get_slice("/", 1) if tag.begins_with("Deck") else tag
	var key := "%s|%s|%s" % [kind, via, t]
	if not hits.has(key):
		hits[key] = {"n": 0, "worst": INF, "at": "", "b": [0, 0, 0, 0, 0], "cases": {}}
	var m: Dictionary = hits[key]
	m["n"] = int(m["n"]) + 1
	for i in BUCKETS.size():
		if dist < BUCKETS[i]:
			m["b"][i] += 1
			break
	m["cases"][what] = int(m["cases"].get(what, 0)) + 1
	var det := OS.get_environment("OH_DETAIL")
	if det != "" and key.contains(det) and dist >= float(OS.get_environment("OH_DLO")) and dist < float(OS.get_environment("OH_DHI")):
		var nd := int(m.get("nd", 0))
		if nd < 40:
			print("[oh-detail] %s %.2f m at %s x %.1f s %.1f h %.2f" % [key, dist, what, a.x, a.y, a.z])
		m["nd"] = nd + 1
	if dist < float(m["worst"]):
		m["worst"] = dist
		m["at"] = "%s x %.1f s %.1f h %.1f" % [what, a.x, a.y, a.z]


## OH_RAMPS=1: every ramp part of deck d densely (0.5 m across, 1 m along its whole collided span):
##   ribbon: is the built surface where the plan puts it? A ray down onto the ribbon, collided and drawn, against
##           CityPlan.ramp_height (worst deviation per deck, "ramp_surface|via").
##   on:     from the ribbon (+0.3 m) up to the crew clearance over it, inside the parapets ("ramp_on_<role>").
##   side:   past the parapets' outer faces up to 1.5 m (a body wider than its capsule, leaning over the 1 m parapet), from
##           the parapet's top (+0.3 m) up to the ribbon + the crew clearance ("ramp_side_<role>").
func _ramp_audit(space: PhysicsDirectSpaceState3D, d: CityDistrict, srcs: Array, what: String) -> int:
	var qv := PhysicsRayQueryParameters3D.new()
	qv.collision_mask = VIS
	qv.hit_back_faces = false
	var qc := PhysicsRayQueryParameters3D.new()
	qc.collision_mask = 0xFFFFFFFF & ~VIS
	qc.hit_back_faces = false
	var n := 0
	for r: Dictionary in d.plan.ramps:
		var span := CityStreets.ramp_span(r, d.plan.site.slab)
		var role := str(r["role"])
		var x0 := float(r["x0"])
		var x1 := float(r["x1"])
		var s := span.x + 0.25
		while s < span.y:
			var rh := CityPlan.ramp_height(r, s)
			var x := x0 - 1.5
			while x <= x1 + 1.5 + 0.001:
				n += 1
				var inside := x > x0 + CityStreets.PARAPET_W and x < x1 - CityStreets.PARAPET_W
				var outside := x < x0 - 0.05 or x > x1 + 0.05
				if not inside and not outside:
					x += 0.5
					continue
				var base := rh + (0.0 if inside else CityStreets.PARAPET_H)
				var p := d.to_global(d.ring.arc_to_world(x, s, base))
				var up := (d.global_transform.basis * d.ring.up_at(d.to_local(p))).normalized()
				if inside:
					for q: PhysicsRayQueryParameters3D in [qc, qv]:
						q.from = p + up * 2.0
						q.to = p - up * 2.0
						var hd := space.intersect_ray(q)
						if not hd.is_empty():
							var dev := d.ring.world_to_arc(d.to_local(hd["position"])).z - rh
							var key := "ramp_surface|%s" % ("collided" if q == qc else "drawn")
							if not hits.has(key):
								hits[key] = {"n": 0, "worst": 0.0, "at": "", "b": [0, 0, 0, 0, 0], "cases": {}}
							hits[key]["n"] = int(hits[key]["n"]) + 1
							if absf(dev) > absf(float(hits[key]["worst"])):
								hits[key]["worst"] = dev
								hits[key]["at"] = "%s %s x %.1f s %.1f (built %+.2f m off the plan's ribbon)" % [what, role, x, s, dev]
				var kind := ("ramp_on_" if inside else "ramp_side_") + role
				var p0 := p + up * UP_TOL
				var p1 := d.to_global(d.ring.arc_to_world(x, s, rh + CREW_CLEAR))
				var a := Vector3(x, s, base)
				var hv := _first_flat(space, qv, p0, p1, up)
				if not hv.is_empty():
					var dv := d.ring.world_to_arc(d.to_local(hv["position"])).z - rh
					_note(kind, "drawn", _tag_of(srcs, int(hv["shape"]), int(hv.get("face_index", -1))), dv, what, a)
				var hc := _first_flat(space, qc, p0, p1, up)
				if not hc.is_empty():
					var dc := d.ring.world_to_arc(d.to_local(hc["position"])).z - rh
					_note(kind, "collided", _col_name(hc), dc, what, a)
				x += 0.5
			s += 1.0
	return n
