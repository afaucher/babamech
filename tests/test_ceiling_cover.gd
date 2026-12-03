extends TestCase
## Ceiling cover (W1.5, docs/design/collision-survey.md "Ceiling cover (W1.5)"): wherever something is drawn under or
## through a deck's ceiling above a point a mech can reach, the collision stops a ray going up at or below it (within TOL),
## so the chase camera, stopped by the collision, is never inside drawn geometry or above it looking at the void in the
## slab. The visible triangles in the band from 4 m under each deck's ceiling to the deck above's floor (that deck's own
## and the deck above's: its floor holes' cut faces and soffits) become a trimesh on a layer of its own (VIS), and:
##   up:   from 3.5 m under the ceiling, under every girder, duct and strip line every 3 m and on a 2.9 m grid, a ray up;
##         the first visible face that faces down-ish against the first collider hit.
##   side: from inside each through-hole (the deck above's floor cuts), horizontal rays outward every metre from 3 m
##         under the ceiling to 0.5 m under the deck above's floor: the slab's sides are solid as drawn.
## Left out, with the reason: within WALL_BAND of the boundary walls (wall relief: a farm wall's top band and fin haunches
## stand up to 0.75 m proud of the wall's flat collision slab, as every wall kind's relief does; CityWalls header) and
## the deck lettering's hanger rods (CitySigns: cosmetic, 0.1 m thin, no collision). The whole audit (1 m grid, more
## seeds, every miss by its generator tag): tests/ceiling_cover_probe.gd.

const VIS := 1 << 19
const TOL := 0.05
const WALL_BAND := 1.0
const CASES := [[1, 3], [72245, 2]]     ## [section seed, decks]


func setup() -> void:
	timeout_sec = 120.0
	for c: Array in CASES:
		await _case(int(c[0]), int(c[1]))
	finish()


func _case(seed_: int, decks: int) -> void:
	var sec := SectionPlan.make({"seed": seed_, "decks": decks})
	CityGeo.audit = true
	var stack := CityStack.new()
	add_child(stack)
	var t0 := Time.get_ticks_msec()
	stack.build(sec)
	CityGeo.audit = false
	print("[ceiling] section %d: %d decks built in %d ms" % [seed_, decks, Time.get_ticks_msec() - t0])
	var space := stack.get_world_3d().direct_space_state
	var holes_seen := 0
	for k in stack.decks.size():
		var d := stack.decks[k]
		var ceil_h := d.plan.p("ceiling")
		var slab := d.plan.site.slab
		var vis := StaticBody3D.new()
		vis.collision_layer = VIS
		vis.collision_mask = 0
		stack.add_child(vis)
		var srcs: Array = []
		_collect(d, false, vis, srcs)
		if k > 0:
			_collect(stack.decks[k - 1], true, vis, srcs)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var what := "section %d deck %d" % [seed_, k]
		var t1 := Time.get_ticks_msec()
		var r := _up(space, d, ceil_h, slab, srcs, what)
		print("[ceiling] %s: trimesh %d ms, up rays %d ms" % [what, t1 - t0, Time.get_ticks_msec() - t1])
		t0 = Time.get_ticks_msec()
		check(r.x > 1000, "%s: %d up rays under drawn ceiling geometry" % [what, r.x])
		eq(r.y, 0, "%s: every up ray meets the collision at or below the lowest drawn ceiling part" % what)
		var holes := through_holes(stack, k)
		holes_seen += holes.size()
		var sr := _side(space, d, ceil_h, slab, holes, srcs, what)
		eq(sr.y, 0, "%s: the sides of %d through-holes are solid as drawn (%d rays)" % [what, holes.size(), sr.x])
		stack.remove_child(vis)
		vis.free()
	check(holes_seen > 0, "section %d: there are through-holes to check" % seed_)
	stack.queue_free()
	await frames(2)


## Deck `root`'s meshes that reach the band as whole trimeshes on `vis` (placed by the mesh's transform: no per-vertex
## work). `above`: the deck over the one being checked (its floor holes' faces and soffits, its ramps going down).
## Whole meshes: the ceiling, its strips, ramps, park columns. Of the building blocks only the pillars and downtown towers
## (their capitals meet the ceiling), and of the deck above's ground only its floor holes' faces and soffits: picked by
## the generator tags (CityGeo.audit), so no per-vertex work in script.
func _collect(root: CityDistrict, above: bool, vis: StaticBody3D, srcs: Array) -> void:
	var whole := ["Ramps"] if above else ["Ceiling", "Strips", "Ramps", "Columns"]
	var parts := ["floor_hole", "soffit"] if above else ["bld.pillar", "bld.tower"]
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var nm := String(mi.name)
		if mi.mesh == null:
			continue
		var tags = mi.get_meta("audit_tags") if mi.has_meta("audit_tags") else null
		var label := String(root.name) + ":"
		if nm in whole:
			_trimesh(vis, mi, mi.mesh.get_faces(), srcs, [tags, label + nm])
		elif (nm == "Ground" if above else nm.begins_with("Block")) and tags != null:
			var faces := mi.mesh.get_faces()
			var at: PackedInt32Array = tags[0]
			var names: PackedStringArray = tags[1]
			for j in at.size():
				if not names[j] in parts:
					continue
				var end := at[j + 1] if j + 1 < at.size() else faces.size() / 3
				if end > at[j]:
					_trimesh(vis, mi, faces.slice(at[j] * 3, end * 3), srcs, [null, label + names[j]])


func _trimesh(vis: StaticBody3D, mi: MeshInstance3D, faces: PackedVector3Array, srcs: Array, src: Array) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = vis.global_transform.affine_inverse() * mi.global_transform
	vis.add_child(cs)
	srcs.append(src)


## The generator tag of the triangle a VIS hit landed on ("Deck1:ceil.girder").
static func _tag(srcs: Array, shape_idx: int, face: int) -> String:
	if shape_idx < 0 or shape_idx >= srcs.size():
		return "?"
	var s: Array = srcs[shape_idx]
	var name: String = s[1]
	if s[0] == null or face < 0:
		return name
	var j := (s[0][0] as PackedInt32Array).bsearch(face, false) - 1
	return name if j < 0 else name.get_slice(":", 0) + ":" + (s[0][1] as PackedStringArray)[j]


## The deck above's floor cuts in deck k's arc coordinates: where the eye can rise through deck k's ceiling.
static func through_holes(stack: CityStack, k: int) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if k <= 0:
		return out
	var scale := stack.section.radius_of(k) / stack.section.radius_of(k - 1)
	for r: Rect2 in stack.decks[k - 1].plan.floor_cuts():
		out.append(Rect2(r.position.x, r.position.y * scale, r.size.x, r.size.y * scale))
	return out


## Up rays: Vector2i(rays that met drawn geometry, misses).
func _up(space: PhysicsDirectSpaceState3D, d: CityDistrict, ceil_h: float, slab: float, srcs: Array, what: String) -> Vector2i:
	var e := d.plan.extent.grow(-WALL_BAND)
	var pts: Array[Vector2] = []
	# Under every girder, its duct and the strip of every bay, every 3 m; then a grid.
	var gx := floorf(e.position.x / CityDims.GIRDER_PITCH) * CityDims.GIRDER_PITCH
	while gx <= e.end.x:
		for dx: float in [0.2, 1.7, CityDims.PANEL_X + 0.2]:      # off the panel lines (an opening's edge lies on one)
			var s := e.position.y + 0.4
			while s < e.end.y:
				pts.append(Vector2(gx + dx, s))
				s += 4.0
		gx += CityDims.GIRDER_PITCH
	var x := e.position.x + 0.3
	while x < e.end.x:
		var s := e.position.y + 0.2
		while s < e.end.y:
			pts.append(Vector2(x, s))
			s += 4.1
		x += 3.7
	var pq := PhysicsPointQueryParameters3D.new()
	pq.collision_mask = 0xFFFFFFFF & ~VIS
	var qv := PhysicsRayQueryParameters3D.new()
	qv.collision_mask = VIS
	qv.hit_back_faces = true
	var qc := PhysicsRayQueryParameters3D.new()
	qc.collision_mask = 0xFFFFFFFF & ~VIS
	var met := 0
	var bad := 0
	for p: Vector2 in pts:
		if not e.has_point(p):
			continue
		var p0 := d.to_global(d.ring.arc_to_world(p.x, p.y, ceil_h - 3.5))
		pq.position = p0
		if not space.intersect_point(pq, 1).is_empty():
			continue       # inside something solid (a tower, a core): not where a camera can be
		var top := d.to_global(d.ring.arc_to_world(p.x, p.y, ceil_h + slab + 0.5))
		var up := (top - p0).normalized()
		var hv := {}
		var from := p0
		for _i in 6:      # the first face that faces down-ish: a wall face grazed going up does not stop the eye
			qv.from = from
			qv.to = top
			var h := space.intersect_ray(qv)
			if h.is_empty():
				break
			if absf((h["normal"] as Vector3).dot(up)) > 0.3:
				hv = h
				break
			from = (h["position"] as Vector3) + up * 0.01
		if hv.is_empty() or p0.distance_to(hv["position"]) < 0.15:
			continue      # (a start on top of a ramp, under its 2-4 cm road markings: a floor, not the ceiling)
		if _open_over_ramp(d, hv["position"]):
			continue
		met += 1
		qc.from = p0
		qc.to = top + up
		var hc := space.intersect_ray(qc)
		var dv := p0.distance_to(hv["position"])
		var dc := p0.distance_to(hc["position"]) if not hc.is_empty() else INF
		if dc > dv + TOL:
			bad += 1
			var tag := _tag(srcs, int(hv["shape"]), int(hv.get("face_index", -1)))
			if bad <= 5:
				check(false, "%s: x %.1f s %.1f: %s drawn %.2f m under the ceiling, collision %s" % [what, p.x, p.y, tag,
						3.5 - dv, ("%.2f m under it" % (3.5 - dc)) if dc < INF else "none"])
	return Vector2i(met, bad)


## Whether the drawn point (world) is a ceiling part CityDistrict leaves without a solid on purpose: over a ramp that passes
## under it with less than a bridge's headroom (CityDistrict.over_ramp; reported, the mech walks through it there).
static func _open_over_ramp(d: CityDistrict, world: Vector3) -> bool:
	var a := d.ring.world_to_arc(d.to_local(world))
	if a.z < d.plan.p("ceiling") - CityStreets.RIM_DROP - 0.1:
		return false      # not a ceiling part (the rim beam hangs lowest)
	# The part's bottom is at most RIM_DROP + its light under the ceiling: ask at that, so a beam's side face counts too.
	return d.over_ramp(a.x - 0.05, a.x + 0.05, a.y - 0.05, a.y + 0.05, d.plan.p("ceiling") - CityStreets.RIM_DROP - 0.05)


## Side rays from inside the through-holes: Vector2i(rays that met drawn geometry, misses).
func _side(space: PhysicsDirectSpaceState3D, d: CityDistrict, ceil_h: float, slab: float, holes: Array[Rect2], srcs: Array,
		what: String) -> Vector2i:
	var pq := PhysicsPointQueryParameters3D.new()
	pq.collision_mask = 0xFFFFFFFF & ~VIS
	var qv := PhysicsRayQueryParameters3D.new()
	qv.collision_mask = VIS
	qv.hit_back_faces = true
	var qc := PhysicsRayQueryParameters3D.new()
	qc.collision_mask = 0xFFFFFFFF & ~VIS
	var met := 0
	var bad := 0
	for o in holes:
		var x := o.position.x + 0.77
		while x < o.end.x:
			var s := o.position.y + 0.77
			while s < o.end.y:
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
							if hv.is_empty() or _open_over_ramp(d, hv["position"]):
								continue
							met += 1
							qc.from = p0
							qc.to = p0 + (p1 - p0) * 1.1
							var hc := space.intersect_ray(qc)
							var dv := p0.distance_to(hv["position"])
							var dc := p0.distance_to(hc["position"]) if not hc.is_empty() else INF
							# A level ray along the arc rises a little (a chord): one that skims a duct's underside meets that flat
							# face at a grazing slant, centimetres off it, and is not a side face; the up rays cover those faces.
							var flat := absf((hv["normal"] as Vector3).dot(d.ring.up_at(d.to_local(hv["position"])))) > 0.7
							if dc > dv + TOL and not flat:
								bad += 1
								var tag := _tag(srcs, int(hv["shape"]), int(hv.get("face_index", -1)))
								if bad <= 5:
									check(false, "%s: from x %.1f s %.1f, %.1f m off the ceiling, toward %s: %s drawn at %.2f m (%s), collision %s" % [
											what, x, s, h - ceil_h, dir, tag, dv, d.ring.world_to_arc(d.to_local(hv["position"])),
											("at %.2f m" % dc) if dc < INF else "none"])
					h += 1.5
				s += 4.0
			x += 3.0
	return Vector2i(met, bad)
