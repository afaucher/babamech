extends TestCase
## PROBE (not in -TestAll): the ceiling cover audit of W1.5 (docs/design/collision-survey.md "Ceiling cover (W1.5)").
## Builds whole stacks (CityGeo.audit on, so every visible triangle carries its generator's tag), turns the visible
## triangles in the band under and through each deck's ceiling into a trimesh on a layer of its own, then:
##   up:   from a 1 m grid over every deck, 3.5 m under the ceiling, a ray up; the first visible hit (a face lying flat
##         enough to stop the eye) against the first collider hit. A miss: visible geometry with no collider at or below
##         it within TOL.
##   side: from points inside each ceiling opening's through-hole, horizontal rays outward at every metre from 3 m under
##         the ceiling to 0.5 m under the deck above's floor.
## Run: .\test_runner.ps1 -TestName ceiling_cover_probe   (CEIL_SEEDS=1,7 picks seeds; CEIL_STEP=2 a coarser grid)

const TEST_TIMEOUT := 900
const VIS := 1 << 19
const TOL := 0.05

var misses := {}      ## "up|tag|kind" -> {n, worst, at}


func setup() -> void:
	timeout_sec = 900.0
	var seeds := [1, 7, 22, 72245]
	var env := OS.get_environment("CEIL_SEEDS")
	if env != "":
		seeds = []
		for p in env.split(","):
			seeds.append(int(p))
	var step := 1.0
	if OS.get_environment("CEIL_STEP") != "":
		step = float(OS.get_environment("CEIL_STEP"))
	for sd: int in seeds:
		await _audit(sd, step)
	var keys := misses.keys()
	keys.sort_custom(func(a, b): return int(misses[a]["n"]) > int(misses[b]["n"]))
	for k in keys:
		var m: Dictionary = misses[k]
		print("[ceil] %-48s n %6d  worst %.2f m at %s" % [k, m["n"], m["worst"], m["at"]])
	finish()


func _audit(seed_: int, step: float) -> void:
	var sec := SectionPlan.make({"seed": seed_})
	CityGeo.audit = true
	var stack := CityStack.new()
	add_child(stack)
	var t0 := Time.get_ticks_msec()
	stack.build(sec)
	CityGeo.audit = false
	print("[ceil] seed %d built %d decks in %d ms" % [seed_, stack.decks.size(), Time.get_ticks_msec() - t0])
	var space := stack.get_world_3d().direct_space_state
	for k in stack.decks.size():
		var d := stack.decks[k]
		var ceil_h := d.plan.p("ceiling")
		var slab := d.plan.site.slab
		var vis := StaticBody3D.new()
		vis.collision_layer = VIS
		vis.collision_mask = 0
		stack.add_child(vis)
		var srcs: Array = []     ## per shape: [tags, map filtered face -> source triangle, node name]
		var nodes: Array[Node] = [d]
		if k > 0:
			nodes.append(stack.decks[k - 1])
		for root in nodes:
			_collect(root, d, ceil_h, slab, vis, srcs)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var t1 := Time.get_ticks_msec()
		var n_up := _up_rays(space, d, ceil_h, slab, step, srcs, vis, "%d:%d" % [seed_, k])
		var n_side := _side_rays(space, d, ceil_h, slab, srcs, vis, "%d:%d" % [seed_, k])
		print("[ceil] seed %d deck %d: %d up rays, %d side rays, %d ms" % [seed_, k, n_up, n_side, Time.get_ticks_msec() - t1])
		vis.queue_free()
	stack.queue_free()
	await frames(2)


## Every visible triangle of `root`'s meshes (not the backdrop) with a corner in the band [ceiling - 4, ceiling + slab
## + 0.5] of deck d, as one trimesh shape per mesh on `vis`.
func _collect(root: Node, d: CityDistrict, ceil_h: float, slab: float, vis: StaticBody3D, srcs: Array) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree() or String(mi.get_path()).contains("Backdrop"):
			continue
		var faces := mi.mesh.get_faces()
		var xf := mi.global_transform
		var out := PackedVector3Array()
		var map := PackedInt32Array()
		for i in range(0, faces.size(), 3):
			var a := xf * faces[i]
			var b := xf * faces[i + 1]
			var c := xf * faces[i + 2]
			var ha := d.ring.height(d.to_local(a))
			var hb := d.ring.height(d.to_local(b))
			var hc := d.ring.height(d.to_local(c))
			if maxf(ha, maxf(hb, hc)) < ceil_h - 4.0 or minf(ha, minf(hb, hc)) > ceil_h + slab + 0.5:
				continue
			out.append_array([a, b, c])
			map.append(i / 3)
		if out.is_empty():
			continue
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(out)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		vis.add_child(cs)
		srcs.append([mi.get_meta("audit_tags", null), map, String(root.name) + "/" + String(mi.name)])


func _tag_of(srcs: Array, shape_idx: int, face: int) -> String:
	if shape_idx < 0 or shape_idx >= srcs.size():
		return "?"
	var s: Array = srcs[shape_idx]
	var tags = s[0]
	var name: String = s[2]
	if tags == null or face < 0:
		return name
	var tri: int = (s[1] as PackedInt32Array)[face]
	var at: PackedInt32Array = tags[0]
	var names: PackedStringArray = tags[1]
	var best := ""
	for j in at.size():
		if at[j] <= tri:
			best = names[j]
		else:
			break
	return name.get_slice("/", 0) + ":" + (best if best != "" else name.get_slice("/", 1))


func _col_kind(hit: Dictionary) -> String:
	var body := hit.get("collider") as CollisionObject3D
	if body == null:
		return "-"
	var owner_id := body.shape_find_owner(int(hit["shape"]))
	var o := body.shape_owner_get_owner(owner_id) as Node
	if o == null:
		return body.name
	return str(o.get_meta("col_kind", o.name))


func _miss(key: String, depth: float, at: String) -> void:
	var m: Dictionary = misses.get(key, {"n": 0, "worst": 0.0, "at": ""})
	m["n"] = int(m["n"]) + 1
	if depth > float(m["worst"]):
		m["worst"] = depth
		m["at"] = at
	misses[key] = m


func _up_rays(space: PhysicsDirectSpaceState3D, d: CityDistrict, ceil_h: float, slab: float, step: float, srcs: Array,
		vis: StaticBody3D, what: String) -> int:
	var e := d.plan.extent
	var pq := PhysicsPointQueryParameters3D.new()
	pq.collision_mask = ~VIS
	var qv := PhysicsRayQueryParameters3D.new()
	qv.collision_mask = VIS
	qv.hit_back_faces = true
	var qc := PhysicsRayQueryParameters3D.new()
	qc.collision_mask = 0xFFFFFFFF & ~VIS
	var n := 0
	var x := e.position.x + 0.3
	while x < e.end.x - 0.3:
		var s := e.position.y + 0.3
		while s < e.end.y - 0.3:
			var p0 := d.to_global(d.ring.arc_to_world(x, s, ceil_h - 3.5))
			pq.position = p0
			if space.intersect_point(pq, 1).is_empty():
				var top := d.to_global(d.ring.arc_to_world(x, s, ceil_h + slab + 0.5))
				var up := (top - p0).normalized()
				# first visible face that faces down-ish (|n.up| > 0.3): a grazing wall face doesn't stop the eye going up
				var from := p0
				var hv := {}
				for _i in 6:
					qv.from = from
					qv.to = top
					var h := space.intersect_ray(qv)
					if h.is_empty():
						break
					if absf((h["normal"] as Vector3).dot(up)) > 0.3:
						hv = h
						break
					from = (h["position"] as Vector3) + up * 0.01
				if not hv.is_empty():
					qc.from = p0
					qc.to = top
					var hc := space.intersect_ray(qc)
					var dv := p0.distance_to(hv["position"])
					var dc := p0.distance_to(hc["position"]) if not hc.is_empty() else INF
					if dc > dv + TOL:
						var tag := _tag_of(srcs, int(hv["shape"]), int(hv.get("face_index", -1)))
						var kind := _col_kind(hc) if not hc.is_empty() else "none"
						var depth := (dc - dv) if dc < INF else (ceil_h + slab + 0.5 - (ceil_h - 3.5) - dv)
						_miss("up|%s|%s" % [tag, kind], depth, "%s x %.1f s %.1f vis h %.2f col h %s" % [what, x, s,
								ceil_h - 3.5 + dv, ("%.2f" % (ceil_h - 3.5 + dc)) if dc < INF else "none"])
			n += 1
			s += step
		x += step
	return n


## The deck above's floor cuts (ramp cuts less the cross roads bridging them, shafts) in deck d's arc coordinates: where
## the eye can rise through d's ceiling into the deck above.
static func through_holes(d: CityDistrict) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var st := d.get_parent() as CityStack
	if st == null:
		return out
	var k := st.decks.find(d)
	if k <= 0:
		return out
	var up := st.decks[k - 1]
	var scale := st.section.radius_of(k) / st.section.radius_of(k - 1)
	for r: Rect2 in up.plan.floor_cuts():
		out.append(Rect2(r.position.x, r.position.y * scale, r.size.x, r.size.y * scale))
	return out


## Horizontal rays from inside each through-hole of the ceiling (the opening less the deck above's floor: where the eye
## can rise into the slab), outward along x and s.
func _side_rays(space: PhysicsDirectSpaceState3D, d: CityDistrict, ceil_h: float, slab: float, srcs: Array,
		vis: StaticBody3D, what: String) -> int:
	var pq := PhysicsPointQueryParameters3D.new()
	pq.collision_mask = ~VIS
	var qv := PhysicsRayQueryParameters3D.new()
	qv.collision_mask = VIS
	qv.hit_back_faces = true
	var qc := PhysicsRayQueryParameters3D.new()
	qc.collision_mask = 0xFFFFFFFF & ~VIS
	var n := 0
	for co: Rect2 in through_holes(d):
		var x := co.position.x + 0.75
		while x < co.end.x:
			var s := co.position.y + 0.75
			while s < co.end.y:
				var h := ceil_h - 3.0
				while h < ceil_h + slab - 0.5:
					var p0 := d.to_global(d.ring.arc_to_world(x, s, h))
					pq.position = p0
					if space.intersect_point(pq, 1).is_empty():
						for dir: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
							var p1 := d.to_global(d.ring.arc_to_world(x + dir.x * 16.0, s + dir.y * 16.0, h))
							qv.from = p0
							qv.to = p1
							var hv := space.intersect_ray(qv)
							if hv.is_empty():
								continue
							qc.from = p0
							qc.to = p0 + (p1 - p0) * 1.1
							var hc := space.intersect_ray(qc)
							var dv := p0.distance_to(hv["position"])
							var dc := p0.distance_to(hc["position"]) if not hc.is_empty() else INF
							n += 1
							if dc > dv + TOL:
								var tag := _tag_of(srcs, int(hv["shape"]), int(hv.get("face_index", -1)))
								var kind := _col_kind(hc) if not hc.is_empty() else "none"
								_miss("side|%s|%s" % [tag, kind], minf(dc - dv, 16.0), "%s x %.1f s %.1f h %.1f dir %s vis at %.2f col at %.2f" % [what, x, s, h - ceil_h, dir, dv, dc])
					h += 1.0
				s += 2.0
			x += 2.0
	return n
