extends TestCase
## The multi-deck stack and the ramps between decks (scripts/world/city/city_stack.gd, docs/design/city-ramps-and-stack.md):
## every deck of a section builds in one scene about one axis, the checksum is stable, every ramp has a top part on its
## upper deck and a bottom part on its lower deck that meet, a mech can walk down a ramp with no gap or step, its
## parapets and underside are solid, deck_at / ring / entry_transform / props_at answer for the right deck, each deck is
## lit only by its own lights and the daylight follows the active deck, and props work on a moved and rotated district.

const SEEDS := [1, 2, 3, 4, 5]


func setup() -> void:
	timeout_sec = 240.0
	for seed_: int in SEEDS:
		_plans(seed_)
	for seed_: int in SEEDS:
		await _stack(seed_)
	await _moved_stack()
	await _district_lights_layer_20()
	await _props_moved()
	await _roof_props_stack()
	await _lab()
	finish()


## The lab's stack site: the deck slider moves the active deck, the ramp camera stands on the ramp's upper deck, and a
## section with no ramp (seed 54) falls back to the avenue view.
func _lab() -> void:
	var lab := CityLab.new()
	lab.options["site"] = "stack"
	lab.params["seed"] = 4.0
	add_child(lab)
	check(lab.stack != null and lab.stack.decks.size() == 3, "the lab builds the stack")
	lab.set_lab_param("deck", 2.0)
	eq(lab.stack.active_deck, 2, "the deck slider picks the active deck")
	check(lab.district == lab.stack.decks[2], "and the deck on show")
	for cam: String in CityLab.CAMERAS:
		lab.set_lab_option("camera", cam)
	lab.set_lab_param("deck", 0.0)
	lab.set_lab_option("camera", "ramp")
	var cam := get_viewport().get_camera_3d()
	var top := -1
	for ci in lab.stack.section.connectors.size():
		if lab.stack.section.connectors[ci]["kind"] == "ramp" and top < 0:
			top = int(lab.stack.section.connectors[ci]["from"])
	eq(lab.stack.deck_at(cam.global_position), top, "the ramp camera stands on the first ramp's upper deck")
	for low_cam: String in ["ramp_foot", "ramp_under"]:
		lab.set_lab_option("camera", low_cam)
		eq(lab.stack.deck_at(cam.global_position), top + 1, "the %s camera stands on the first ramp's lower deck" % low_cam)
		eq(lab.stack.active_deck, top + 1, "and makes it the active deck")
		var d := lab.stack.decks[top + 1]
		near(d.ring.height(d.to_local(cam.global_position)), 9.0, 0.05, "at a cockpit's height")
	lab.set_lab_option("camera", "shaft")
	check(get_viewport().get_camera_3d() == cam, "the shaft camera is the lab's own")
	lab.params["seed"] = 54.0
	lab.rebuild()
	lab.set_lab_option("camera", "avenue")
	var avenue := cam.global_transform
	lab.set_lab_option("camera", "ramp")
	check(cam.global_transform.is_equal_approx(avenue), "with no ramp the ramp camera falls back to the avenue")
	lab.queue_free()
	await frames(1)


## Plan level: ramp parts on the right decks, meeting in world space; the spine gate spans the whole spine.
func _plans(seed_: int) -> void:
	var sec := SectionPlan.make({"seed": seed_})
	var plans: Array[CityPlan] = []
	for k in sec.deck_count:
		plans.append(CityPlan.for_deck(sec, k))
	var slab := sec.p("slab")
	for ci in sec.connectors.size():
		var cn: Dictionary = sec.connectors[ci]
		if cn["kind"] != "ramp":
			continue
		var top := _part(plans[int(cn["from"])], ci, "top")
		var bottom := _part(plans[int(cn["to"])], ci, "bottom")
		var what := "section %d ramp %d->%d" % [seed_, cn["from"], cn["to"]]
		if not check(not top.is_empty() and not bottom.is_empty(), "%s: a top part on its upper deck and a bottom part on its lower deck" % what):
			continue
		near(top["h_top"], 0.0, 1e-4, "%s: the top starts flush with the road" % what)
		near(top["h_foot"], -(slab + 1.0), 1e-4, "%s: the top part ends 1 m under the slab" % what)
		near(bottom["h_top"], sec.clear_height(), 1e-4, "%s: the bottom part comes out of the ceiling" % what)
		near(bottom["h_foot"], 0.0, 1e-4, "%s: the foot meets the road" % what)
		# Where they meet (the lower deck's ceiling), both parts are at the same world point.
		var mid := (float(cn["x0"]) + float(cn["x1"])) * 0.5
		var on_top := sec.to_world(int(cn["from"]), mid, CityPlan.ramp_s(top, -slab), -slab)
		var on_bottom := sec.to_world(int(cn["to"]), mid, float(bottom["s_top"]), float(bottom["h_top"]))
		check(on_top.distance_to(on_bottom) < 0.1, "%s: the parts meet (%.3f m apart)" % [what, on_top.distance_to(on_bottom)])
		var foot := sec.to_world(int(cn["from"]), mid, CityPlan.ramp_s(top, -(slab + 1.0)), -(slab + 1.0))
		var foot_b := sec.to_world(int(cn["to"]), mid, CityPlan.ramp_s(bottom, sec.clear_height() - 1.0), sec.clear_height() - 1.0)
		check(foot.distance_to(foot_b) < 0.1, "%s: and agree at the top part's end too" % what)
		var mouth := 0
		for o in plans[int(cn["from"])].floor_cuts():
			if plans[int(cn["from"])].ramp_mouth(o) >= 0:
				mouth += 1
		check(mouth >= 1, "%s: the floor is open across the ramp's top" % what)
		var length := absf(float(cn["theta1"]) - float(cn["theta0"]))
		print("%s (%s): %.0f m on the upper deck, %.0f m on the lower, grade %.3f / %.3f" % [what, cn["lane"], length * sec.radius_of(int(cn["from"])),
				length * sec.radius_of(int(cn["to"])), sec.p("pitch") / (length * sec.radius_of(int(cn["from"]))), sec.p("pitch") / (length * sec.radius_of(int(cn["to"])))])
	for k in sec.deck_count:
		for w: Dictionary in plans[k].boundary():
			for g: Dictionary in w["gates"]:
				if float(g["h"]) >= 14.0:
					near(g["a"], sec.lane_x("ramp_a").x, 0.01, "section %d deck %d: the spine gate starts at the first ramp lane" % [seed_, k])
					near(g["b"], sec.lane_x("ramp_b").y, 0.01, "section %d deck %d: the spine gate ends at the last ramp lane" % [seed_, k])


func _part(plan: CityPlan, ci: int, role: String) -> Dictionary:
	for r: Dictionary in plan.ramps:
		if int(r["connector"]) == ci and r["role"] == role:
			return r
	return {}


func _stack(seed_: int) -> void:
	var sec := SectionPlan.make({"seed": seed_})
	var stack := CityStack.new()
	add_child(stack)
	stack.build(sec)
	var what := "section %d" % seed_
	eq(stack.decks.size(), sec.deck_count, "%s: a district per deck" % what)
	var plans: Array[CityPlan] = []
	for k in stack.decks.size():
		var d := stack.decks[k]
		eq(d.name, "Deck%d" % k, "%s: deck %d is named" % [what, k])
		check(d.position.is_equal_approx(sec.deck_offset(k)), "%s: deck %d sits at its offset" % [what, k])
		check(d.get_node_or_null("Ground") != null and d.get_node_or_null("Collision") != null, "%s: deck %d is built" % [what, k])
		eq(d.get_node_or_null("Ramps") != null, not d.plan.ramps.is_empty(), "%s: deck %d draws its ramps" % [what, k])
		plans.append(CityPlan.for_deck(sec, k))
	eq(stack.checksum(), CityStack.sum_of(sec, plans), "%s: same inputs, same stack checksum" % what)
	check(stack.checksum() != CityStack.sum_of(SectionPlan.make({"seed": seed_ + 100}), plans), "%s: another section, another checksum" % what)
	# The load barrier covers the street props and the air doors too (2026-11-25, code audit): one prop laid out 1 m off on
	# one deck is another checksum; every deck's air doors are in it.
	var sum := stack.checksum()
	var it: Dictionary = stack.decks[stack.decks.size() - 1].props.items[0]
	var x0 := float(it["x"])
	it["x"] = x0 + 1.0
	check(stack.checksum() != sum, "%s: a prop laid out elsewhere fails the load checksum" % what)
	it["x"] = x0
	eq(stack.checksum(), sum, "%s: and the same layout passes it again" % what)
	var doors := 0
	for p in plans:
		doors += MissionAirDoors.doors(p).size()
		eq(MissionAirDoors.checksum(p), MissionAirDoors.checksum(CityPlan.for_deck(sec, p.deck)), "%s deck %d: air doors from the plan, deterministic" % [what, p.deck])
	check(doors >= 1, "%s: the stack has air doors in its checksum (%d)" % [what, doors])
	print("%s stack: %s, checksum %s, air doors %d" % [what, str(stack.stats), sum, doors])
	await frames(2)
	for ci in sec.connectors.size():
		if sec.connectors[ci]["kind"] == "ramp":
			_walk(stack, ci, "%s ramp %d" % [what, ci])
	_queries(stack, what)
	_helpers(stack, what)
	_lighting(stack, what)
	stack.queue_free()
	await frames(1)


## Down the ramp's centre line every 4 m: always something under foot, falling steadily, no step over 0.8 m. Then its
## parapets and its underside.
func _walk(stack: CityStack, ci: int, what: String) -> void:
	var sec := stack.section
	var cn: Dictionary = sec.connectors[ci]
	var space := stack.get_world_3d().direct_space_state
	var axis := stack.ring()
	var th0 := float(cn["run_top"])
	var th1 := float(cn["run_foot"])
	var r_low := sec.radius_of(int(cn["to"]))
	var pitch := sec.p("pitch")
	var x0 := float(cn["x0"])
	var x1 := float(cn["x1"])
	var mid := (x0 + x1) * 0.5
	var n := int(ceil(absf(th1 - th0) * sec.radius_of(int(cn["from"])) / 4.0))
	var last := -INF
	var gaps := 0
	var worst := 0.0
	for i in n + 1:
		var t := float(i) / float(n)
		var th := lerpf(th0, th1, t)
		var r := r_low - pitch * (1.0 - t)       # the ramp's surface, as distance from the axis
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(sec.polar_to_world(mid, th, r - 3.0), sec.polar_to_world(mid, th, r + 3.0)))
		if hit.is_empty():
			gaps += 1
			continue
		var at := axis.dist_to_axis(hit["position"])
		check(absf(at - r) < 0.15, "%s: at t=%.2f the surface is on the slope (%.2f m off)" % [what, t, at - r])
		if last > -INF:
			check(at >= last - 0.02, "%s: the surface falls steadily at t=%.2f" % [what, t])
			worst = maxf(worst, at - last)
		last = at
	eq(gaps, 0, "%s: no gap under the ramp's centre line" % what)
	check(worst <= 0.8, "%s: no step over 0.8 m (worst %.2f)" % [what, worst])
	# Parapets: a ray down each parapet line lands on its collision top (PARAPET_GUARD, over the drawn 1 m: a mech's
	# step-up would clear 1 m).
	for px: float in [x0 + CityStreets.PARAPET_W * 0.5, x1 - CityStreets.PARAPET_W * 0.5]:
		for t: float in [0.1, 0.35, 0.6, 0.85]:
			var th := lerpf(th0, th1, t)
			var r := r_low - pitch * (1.0 - t) - CityStreets.PARAPET_GUARD
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(sec.polar_to_world(px, th, r - 2.0), sec.polar_to_world(px, th, r + 0.5)))
			check(not hit.is_empty() and absf(axis.dist_to_axis(hit["position"]) - r) < 0.15, "%s: the parapet at x=%.2f t=%.2f is solid" % [what, px, t])
	# Underside: from the lower deck's road straight up where the ramp is 15 m up (beside the piers).
	var tu := 1.0 - 15.0 / pitch
	var thu := lerpf(th0, th1, tu)
	var up := space.intersect_ray(PhysicsRayQueryParameters3D.create(sec.polar_to_world(x0 + 2.0, thu, r_low - 0.5), sec.polar_to_world(x0 + 2.0, thu, r_low - 30.0)))
	check(not up.is_empty() and absf(axis.dist_to_axis(up["position"]) - (r_low - 15.0 + CityStreets.RAMP_THICK)) < 0.3,
			"%s: a ray up from the road under the ramp hits its underside" % what)
	_underside(stack, ci, what)


## Under the bottom part, seen from the lower deck: wherever the ramp is more than 6 m up, a ray straight up from the road
## hits its collision (the soffit, or an edge beam) at the right height and crosses a downward face of its mesh (no
## see-through); every pier is solid across and stands clear of the cross roads; between two high piers a mech walks under.
func _underside(stack: CityStack, ci: int, what: String) -> void:
	var cn: Dictionary = stack.section.connectors[ci]
	var low := stack.decks[int(cn["to"])]
	var r := _part(low.plan, ci, "bottom")
	if not check(not r.is_empty(), "%s: the lower deck has the bottom part" % what):
		return
	var space := stack.get_world_3d().direct_space_state
	var x0 := float(r["x0"])
	var x1 := float(r["x1"])
	var mid := (x0 + x1) * 0.5
	var piers := CityStreets.pier_s(r, low.plan)
	check(piers.size() >= 4, "%s: a row of piers under the ramp (%d)" % [what, piers.size()])
	var at := func(x: float, s: float, h: float) -> Vector3: return low.to_global(low.ring.arc_to_world(x, s, h))
	var height := func(p: Vector3) -> float: return low.ring.height(low.to_local(p))
	# Rays up: under an edge beam, the middle of the soffit, the other edge beam.
	var tris := _mesh_tris(low.get_node("Ramps") as MeshInstance3D)
	var s_a := CityPlan.ramp_s(r, 6.0)
	var s_b := CityPlan.ramp_s(r, float(r["h_top"]) - 0.5)
	var n := 12
	var solid_misses := 0
	var see_through := 0
	var rays := 0
	for i in n + 1:
		var s := lerpf(s_a, s_b, float(i) / float(n))
		var by_pier := false
		for p in piers:
			by_pier = by_pier or absf(p - s) < CityStreets.CROSS_L
		if by_pier:
			continue
		var h := CityPlan.ramp_height(r, s)
		for x: float in [x0 + CityStreets.BEAM_W * 0.5, mid, x1 - CityStreets.BEAM_W * 0.5]:
			var want := h - CityStreets.RAMP_THICK - (CityStreets.BEAM_D if x != mid else 0.0)
			var a: Vector3 = at.call(x, s, 0.3)
			var b: Vector3 = at.call(x, s, h + 0.5)
			rays += 1
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b))
			if hit.is_empty() or absf(float(height.call(hit["position"])) - want) > 0.3:
				solid_misses += 1
			if not _crosses_face(tris, a, b):
				see_through += 1
	check(rays >= 18, "%s: enough rays up under the ramp (%d)" % [what, rays])
	eq(solid_misses, 0, "%s: every ray up from the road under the ramp hits the soffit or an edge beam" % what)
	eq(see_through, 0, "%s: and crosses a downward face of the ramp's mesh (no see-through)" % what)
	# Piers: solid across at 4 m, clear of every cross road.
	var hollow := 0
	var on_road := 0
	for p in piers:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at.call(mid - 4.0, p, 4.0), at.call(mid + 4.0, p, 4.0)))
		if hit.is_empty():
			hollow += 1
		for road: Dictionary in low.plan.roads_s:
			if p + CityStreets.PIER_W * 0.5 > float(road["a"]) - 1.0 and p - CityStreets.PIER_W * 0.5 < float(road["b"]) + 1.0:
				on_road += 1
	eq(hollow, 0, "%s: every pier is solid" % what)
	eq(on_road, 0, "%s: no pier stands on a cross road or its crossing" % what)
	# Between two piers with the ramp well over a mech's height: open underneath at 1 m and at 9 m.
	var tested := false
	for k in piers.size() - 1:
		var s := (piers[k] + piers[k + 1]) * 0.5
		if CityPlan.ramp_height(r, s) < 16.0 or tested:
			continue
		tested = true
		for h: float in [1.0, 9.0]:
			# 3.5 m out each side (2026-11-23: was 4 m, which ends exactly on the building line of a ramp lane by the curb;
			# a podium or shop row built out to that line - downtown pass 2, section 4 deck 2 - was hit at the ray's end).
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at.call(x0 - 3.5, s, h), at.call(x1 + 3.5, s, h)))
			check(hit.is_empty(), "%s: a mech walks under the ramp between piers (nothing across at %.0f m; hit %s at %s)"
					% [what, h, (hit["collider"] as Node).get_path() if not hit.is_empty() else "-", hit.get("position", "-")])
	check(tested, "%s: a span high enough to walk under" % what)


## The triangles of a mesh instance in world space, as flat [a, b, c, normal, ...].
func _mesh_tris(mi: MeshInstance3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var xf := mi.global_transform
	for si in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(si)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for i in range(0, v.size() - 2, 3):
			out.append_array([xf * v[i], xf * v[i + 1], xf * v[i + 2], xf.basis * nn[i]])
	return out


## Whether the segment a -> b passes through a triangle that faces back toward a.
func _crosses_face(tris: Array[Vector3], a: Vector3, b: Vector3) -> bool:
	var dir := b - a
	var lo := Vector3(minf(a.x, b.x), minf(a.y, b.y), minf(a.z, b.z)) - Vector3.ONE * 0.5
	var hi := Vector3(maxf(a.x, b.x), maxf(a.y, b.y), maxf(a.z, b.z)) + Vector3.ONE * 0.5
	for i in range(0, tris.size(), 4):
		var p := tris[i]
		if p.x < lo.x - 6.0 or p.x > hi.x + 6.0 or p.z < lo.z - 6.0 or p.z > hi.z + 6.0 or p.y < lo.y - 6.0 or p.y > hi.y + 6.0:
			continue
		if tris[i + 3].dot(dir) < 0.0 and Geometry3D.segment_intersects_triangle(a, b, p, tris[i + 1], tris[i + 2]) != null:
			return true
	return false


func _queries(stack: CityStack, what: String) -> void:
	var sec := stack.section
	near(stack.ring().radius, sec.radius_of(sec.deck_count - 1), 0.001, "%s: ring() is the lowest deck's frame" % what)
	for k in stack.decks.size():
		var d := stack.decks[k]
		var s := sec.line_s(k, 2) + 20.0
		for h: float in [0.0, 2.0, sec.clear_height() - 1.0]:
			eq(stack.deck_at(d.to_global(d.ring.arc_to_world(-100.0, s, h))), k, "%s: a point %.0f m above deck %d is on it" % [what, h, k])
		var p := d.to_global(d.ring.arc_to_world(30.0, s, 5.0))
		check(stack.ring().up_at(p).is_equal_approx(d.ring.up_at(d.to_local(p))), "%s: ring() gives deck %d's up" % [what, k])
		check(stack.props_at(p) == d.props, "%s: props_at on deck %d is that deck's props" % [what, k])
		check(d.props.is_in_group("city_props"), "%s: deck %d's props are in the city_props group" % [what, k])
	check(stack.is_in_group("city_stack"), "%s: the stack is in its group" % what)
	var xf := stack.entry_transform()
	var k0 := int(sec.entry["deck"])
	eq(stack.deck_at(xf.origin), k0, "%s: the entry is on the entry deck" % what)
	var d0 := stack.decks[k0]
	var local := d0.to_local(xf.origin)
	near(d0.ring.height(local), 0.3, 0.01, "%s: the entry is 0.3 m above the floor" % what)
	var av := sec.lane_x("avenue")
	check(local.x > av.x and local.x < av.y, "%s: the entry is on the avenue lane" % what)
	var ahead := d0.ring.world_to_arc(d0.to_local(xf.origin - xf.basis.z * 5.0)).y - d0.ring.world_to_arc(local).y
	check(ahead * (1.0 if int(sec.entry["j"]) == 0 else -1.0) > 4.0, "%s: the entry faces into the map" % what)
	var down := stack.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(xf.origin, xf.origin - xf.basis.y * 2.0))
	check(not down.is_empty(), "%s: solid ground under the entry" % what)
	# The gate transform is on the entry road; the first mech stands ENTRY_INSET further in, so the chase camera (its boom
	# behind the mech, plus the capsule and a margin) starts inside the entry wall, not in the gate's recess.
	var into := 1.0 if int(sec.entry["j"]) == 0 else -1.0
	var gate := d0.ring.world_to_arc(d0.to_local(stack.entry_gate_transform().origin))
	near(gate.y, sec.line_s(k0, int(sec.entry["j"])), 0.01, "%s: entry_gate_transform is on the entry road" % what)
	var slide := stack.entry_slide()
	check(slide >= 0.0 and slide <= CityStack.SLIDE_MAX and is_equal_approx(fposmod(slide, CityStack.SLIDE_STEP), 0.0),
			"%s: the formation slides in whole steps, at most SLIDE_MAX (%.1f m)" % [what, slide])
	near((d0.ring.world_to_arc(local).y - gate.y) * into, CityStack.ENTRY_INSET + slide, 0.01,
			"%s: the entry is ENTRY_INSET + its slide (%.0f m) in from the gate" % [what, slide])
	var cam := ChaseCamera.new()
	var boom := cam.distance
	cam.free()
	var wall := sec.boundary_rect(k0, "s0" if into > 0.0 else "s1")
	var wall_in := wall.end.y if into > 0.0 else wall.position.y
	var clear := (d0.ring.world_to_arc(local).y - wall_in) * into
	check(clear >= boom + 2.2 + 6.0, "%s: the entry is %.1f m inside the entry wall (chase boom %.0f m + capsule + 6 m)" % [what, clear, boom])


## The helpers for callers written for one district: district_at / plan_at, deck arc coordinates both ways,
## deck_ring (world positions, deck arc coordinates), the fall-out height, and the crew spawn.
func _helpers(stack: CityStack, what: String) -> void:
	var sec := stack.section
	var last := sec.deck_count - 1
	for k in stack.decks.size():
		var d := stack.decks[k]
		var s := sec.line_s(k, 2) + 20.0
		var p := stack.from_deck_arc(k, -100.0, s, 3.0)
		check(p.is_equal_approx(d.to_global(d.ring.arc_to_world(-100.0, s, 3.0))), "%s: from_deck_arc places on deck %d" % [what, k])
		check(stack.district_at(p) == d and stack.plan_at(p) == d.plan, "%s: district_at / plan_at on deck %d" % [what, k])
		var a := stack.to_deck_arc(p)
		check(int(a["deck"]) == k and absf(float(a["x"]) + 100.0) < 0.01 and absf(float(a["s"]) - s) < 0.01 and absf(float(a["h"]) - 3.0) < 0.01,
				"%s: to_deck_arc inverts from_deck_arc on deck %d (%s)" % [what, k, str(a)])
		var r := stack.deck_ring(k)
		check(r.arc_to_world(-100.0, s, 3.0).is_equal_approx(p), "%s: deck_ring(%d) places in world positions" % [what, k])
		var ra := r.world_to_arc(p)
		check(absf(ra.y - s) < 0.01 and absf(ra.z - 3.0) < 0.01, "%s: deck_ring(%d).world_to_arc is deck %d's arc" % [what, k, k])
		check(r.up_at(p).is_equal_approx(stack.ring().up_at(p)), "%s: deck_ring(%d) agrees on up with ring()" % [what, k])
		check(r.basis_at_arc(s).is_equal_approx(d.ring.basis_at_arc(s)), "%s: deck_ring(%d) basis_at_arc is the deck's (no rotation)" % [what, k])
		check(stack.ring_at(p) == r, "%s: ring_at picks deck %d's ring" % [what, k])
		near(stack.height_above_bottom(stack.from_deck_arc(k, 0.0, s, 0.0)), sec.radius_of(last) - sec.radius_of(k), 0.01,
				"%s: deck %d's floor is its offset above the bottom" % [what, k])
	check(not stack.fell_out(stack.from_deck_arc(last, 0.0, 0.0, -5.0)) and stack.fell_out(stack.from_deck_arc(last, 0.0, 0.0, -30.0)),
			"%s: fell_out is 25 m under the lowest floor" % what)
	var space := stack.get_world_3d().direct_space_state
	var k0 := int(sec.entry["deck"])
	var d0 := stack.decks[k0]
	var av := sec.lane_x("avenue")
	var into := 1.0 if int(sec.entry["j"]) == 0 else -1.0
	check(stack.spawn_transforms(1)[0].is_equal_approx(stack.entry_transform()), "%s: one mech spawns at the entry" % what)
	for n in range(1, 5):
		var xfs := stack.spawn_transforms(n)
		eq(xfs.size(), n, "%s: %d spawn transforms" % [what, n])
		for i in n:
			var xf := xfs[i]
			var tag := "%s: spawn %d of %d" % [what, i, n]
			eq(stack.deck_at(xf.origin), k0, "%s is on the entry deck" % tag)
			var local := d0.ring.world_to_arc(d0.to_local(xf.origin))
			near(local.z, 0.3, 0.01, "%s is 0.3 m above the floor" % tag)
			if n > 1:
				near(absf(local.x - (av.x + av.y) * 0.5), stack.crew_side(), 0.01, "%s stands crew_side() out of the avenue's centre line (x %.2f)" % [tag, local.x])
			else:
				check(local.x - 2.2 > av.x + 0.5 and local.x + 2.2 < av.y - 0.5, "%s: the capsule is on the avenue lane, 0.5 m inside its paving (x %.2f)" % [tag, local.x])
				var lanes := CityDims.avenue_lanes(av)
				check(absf(local.x - lanes.x) < 0.01 or absf(local.x - lanes.y) < 0.01, "%s stands on a painted lane centre (x %.2f)" % [tag, local.x])
			check(absf(local.x - (av.x + av.y) * 0.5) - 2.2 > 1.5, "%s: the capsule is clear of the avenue's median (x %.2f)" % [tag, local.x])
			var ahead := d0.ring.world_to_arc(d0.to_local(xf.origin - xf.basis.z * 5.0)).y - local.y
			check(ahead * into > 4.0, "%s faces into the map" % tag)
			var next_line := sec.line_s(k0, int(sec.entry["j"]) + int(into))
			check((next_line - local.y) * into > SectionPlan.ARTERIAL_W * 0.5 + 2.2,
					"%s is short of the first cross street's junction (%.1f m before its centre line)" % [tag, (next_line - local.y) * into])
			check(xf.basis.y.dot(stack.ring().up_at(xf.origin)) > 0.999, "%s stands upright" % tag)
			var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(xf.origin + xf.basis.y, xf.origin - xf.basis.y * 1.0))
			check(not down.is_empty() and absf(d0.ring.height(d0.to_local(down["position"]))) < 0.05, "%s: road under it" % tag)
			var q := PhysicsShapeQueryParameters3D.new()
			var cap := CapsuleShape3D.new()
			cap.radius = 2.2
			cap.height = 8.8
			q.shape = cap
			q.transform = Transform3D(xf.basis, xf.origin + xf.basis.y * (4.4 + 0.05))
			eq(space.intersect_shape(q, 4).size(), 0, "%s: nothing solid inside its capsule" % tag)
			eq(space.intersect_shape(_shell_query(xf), 4).size(), 0, "%s: nothing solid inside the widest shell (CrewBody.widest_box)" % tag)
			var close := 99.0
			for it: Dictionary in d0.props.items:
				var dp := Vector2(float(it["x"]) - local.x, float(it["s"]) - local.y).length() - float(CityPropSim.TYPES[it["type"]]["radius"])
				close = minf(close, dp)
			check(close > 2.2 + 0.5, "%s: no prop within the capsule (nearest %.1f m)" % [tag, close])
			for i2 in i:
				var gap := MissionWorld.quad_gap(_shell_quad(xfs[0], xf), _shell_quad(xfs[0], xfs[i2]))
				check(gap >= CityStack.CREW_GAP - 0.01, "%s: its shell is %.2f m from spawn %d's (>= %.1f)" % [tag, gap, i2, CityStack.CREW_GAP])


## The stack placed as the test drive places it (entry deck's floor through the world origin): every helper still
## answers in world positions; the entry deck's own ring is then right on world positions too.
func _moved_stack() -> void:
	var sec := SectionPlan.make({"seed": 4})
	var stack := CityStack.new()
	add_child(stack)
	stack.build(sec)
	var k0 := int(sec.entry["deck"])
	stack.position = -sec.deck_offset(k0)
	await frames(2)
	var last := sec.deck_count - 1
	var what := "moved stack"
	for k in stack.decks.size():
		var d := stack.decks[k]
		var s := sec.line_s(k, 2) + 20.0
		var p := stack.from_deck_arc(k, -100.0, s, 3.0)
		check(p.is_equal_approx(d.to_global(d.ring.arc_to_world(-100.0, s, 3.0))), "%s: from_deck_arc on deck %d" % [what, k])
		eq(stack.deck_at(p), k, "%s: deck_at on deck %d" % [what, k])
		var a := stack.to_deck_arc(p)
		check(absf(float(a["s"]) - s) < 0.01 and absf(float(a["h"]) - 3.0) < 0.01, "%s: to_deck_arc on deck %d" % [what, k])
		check(stack.deck_ring(k).arc_to_world(-100.0, s, 3.0).is_equal_approx(p), "%s: deck_ring(%d) follows the move" % [what, k])
		check(stack.ring().up_at(p).is_equal_approx(d.global_transform.basis * d.ring.up_at(d.to_local(p))), "%s: ring() up on deck %d" % [what, k])
		check(stack.ring().up_at(p).is_equal_approx(stack.decks[k0].ring.up_at(p)), "%s: the entry deck's ring gives the same up on deck %d" % [what, k])
		near(stack.height_above_bottom(stack.from_deck_arc(k, 0.0, s, 0.0)), sec.radius_of(last) - sec.radius_of(k), 0.01, "%s: height above the bottom on deck %d" % [what, k])
	var e := stack.entry_transform()
	check(e.origin.length() < 400.0 and absf(stack.decks[k0].ring.height(e.origin) - 0.3) < 0.01, "%s: the entry deck's ring works on world positions" % what)
	for xf in stack.spawn_transforms(4):
		var down := stack.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(xf.origin + xf.basis.y, xf.origin - xf.basis.y))
		check(not down.is_empty(), "%s: road under every crew spawn" % what)
	await _bay_spawns(stack, what)
	stack.queue_free()
	await frames(1)


## With the mission world set up (R2.11a, docs/design/city-spine.md §4) the crew spawns in the entry bay: every slot
## inside the bay (MissionWorld.bay_contains), on the entry deck, the bay's floor under it, facing out through the door,
## the widest capsule (Bulwark) fits with nothing solid in it, slots >= 2 x its radius apart; the entry door stands open
## by default (ENTRY_OPEN_DEFAULT) so nobody is locked in. Without the mission world: the avenue slots (above).
func _bay_spawns(stack: CityStack, what: String) -> void:
	var mw := stack.setup_mission(MissionWorld.stand_in_plan(stack))
	await frames(2)
	if not check(stack.spawn_in_bay(), "%s: with the mission world the crew spawns in the entry bay" % what):
		return
	var space := stack.get_world_3d().direct_space_state
	var bay := mw.entry_door()
	var k0 := int(stack.section.entry["deck"])
	var facing := bay["facing"] as Vector3
	for n in range(1, 5):
		var xfs := stack.spawn_transforms(n)
		eq(xfs.size(), n, "%s: %d bay slots" % [what, n])
		for i in n:
			var xf := xfs[i]
			var tag := "%s: bay slot %d of %d" % [what, i, n]
			var bc := mw.bay_contains(MissionWorld.ENTRY_ID, xf.origin + xf.basis.y * 2.0)
			check(bool(bc["inside"]), "%s is inside the entry bay (%s)" % [tag, str(bc)])
			check(float(bc["depth"]) > CityWalls.WALL_THICK + 4.0 and float(bc["depth"]) < MissionWorld.ENTRY_BAY_DEPTH - 4.0,
					"%s: between the front row and the bay's back (MissionWorld.slot_layout, %.1f m behind the door)" % [tag, float(bc["depth"])])
			eq(stack.deck_at(xf.origin), k0, "%s is on the entry deck" % tag)
			# Out through the door: straight, or aimed at the opening (slot_layout; test_bay_walkout sweeps the walk-out).
			check((-xf.basis.z).dot(facing) > 0.85, "%s faces out through the door" % tag)
			var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(xf.origin + xf.basis.y, xf.origin - xf.basis.y))
			check(not down.is_empty() and (down["position"] as Vector3).distance_to(xf.origin) < 0.4, "%s: the bay's floor under it" % tag)
			eq(space.intersect_shape(_shell_query(xf), 4).size(), 0, "%s: the widest shell fits (nothing solid in it)" % tag)
			for i2 in i:
				var gap := MissionWorld.quad_gap(_shell_quad(xfs[0], xf), _shell_quad(xfs[0], xfs[i2]))
				check(gap >= MissionWorld.SHELL_GAP - 0.01, "%s: its shell is %.2f m from slot %d's" % [tag, gap, i2])
	mw.advance_to(MissionWorld.OPENING + 1.0)
	check(bool(mw.source_state(MissionWorld.ENTRY_ID)["passable"]) == MissionWorld.ENTRY_OPEN_DEFAULT, "%s: the entry door stands open by default" % what)


## A query for the widest crew shell (CrewBody.widest_box) standing at spawn xf (its feet 0.35 m over xf's origin: kerbs).
func _shell_query(xf: Transform3D) -> PhysicsShapeQueryParameters3D:
	var u := CrewBody.widest_box()
	var bs := BoxShape3D.new()
	bs.size = u.size
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = bs
	var c := u.get_center()
	q.transform = Transform3D(xf.basis, xf * Vector3(c.x, c.y + 0.35, c.z))
	return q


## The widest shell's footprint at spawn xf, in the frame of spawn `ref` (x, z), for MissionWorld.quad_gap.
func _shell_quad(ref: Transform3D, xf: Transform3D) -> PackedVector2Array:
	var u := CrewBody.widest_box()
	var inv := ref.affine_inverse()
	var out := PackedVector2Array()
	for c: Vector2 in [Vector2(u.end.x, u.position.z), Vector2(u.position.x, u.position.z), Vector2(u.position.x, u.end.z), Vector2(u.end.x, u.end.z)]:
		var l := inv * (xf * Vector3(c.x, 0.0, c.y))
		out.append(Vector2(l.x, l.z))
	return out


## The single-district rig (the test drive today) lights every layer, the pilot head's layer 20 included.
func _district_lights_layer_20() -> void:
	var d := CityDistrict.new()
	add_child(d)
	d.build({"seed": 2, "size_x": 100.0, "size_s": 110.0})
	var bit := 1 << 19
	check(d.rig != null and d.rig.sun.light_cull_mask & bit != 0 and d.rig.sun.shadow_caster_mask & bit != 0,
			"the single-district daylight lights and shadows layer 20")
	var dark := 0
	for l: OmniLight3D in d.rig.get_node("Fills").get_children():
		if l.light_cull_mask & bit == 0:
			dark += 1
	eq(dark, 0, "every single-district fill lights layer 20")
	check(CityLightRig.ALWAYS & bit != 0 and CityLightRig.ALWAYS & 1 != 0, "ALWAYS holds layers 1 and 20")
	d.queue_free()
	await frames(1)


func _lighting(stack: CityStack, what: String) -> void:
	var sec := stack.section
	var digests: Array[int] = []
	for k in stack.decks.size():
		digests.append(stack.decks[k].geometry_digest())
		var wrong := 0
		for g in stack.decks[k].find_children("*", "GeometryInstance3D", true, false):
			if (g as GeometryInstance3D).layers != CityStack.deck_layer(k):
				wrong += 1
		eq(wrong, 0, "%s: every mesh of deck %d is on its layer" % [what, k])
	var per_deck := {}
	for l: OmniLight3D in stack.rig.get_node("Fills").get_children():
		var k := -1
		for j in stack.decks.size():
			if l.light_cull_mask == CityLightRig.ALWAYS | CityStack.deck_layer(j):
				k = j
		if not check(k >= 0, "%s: a fill light lights one deck's layer" % what):
			continue
		per_deck[k] = int(per_deck.get(k, 0)) + 1
		var r := stack.ring().dist_to_axis(l.global_position)
		check(r < sec.radius_of(k) and r > sec.radius_of(k) - sec.clear_height(), "%s: deck %d's fill hangs in deck %d" % [what, k, k])
		check(l.omni_range <= sec.p("pitch") * 0.9 + 0.001, "%s: a fill's range stays inside its deck" % what)
	eq(per_deck.size(), stack.decks.size(), "%s: every deck has its fill lights" % what)
	for k in stack.decks.size():
		for id in CityLightRig.preset_ids():
			stack.set_active_deck(k)
			stack.rig.apply(id)
			eq(stack.rig.sun.light_cull_mask, CityLightRig.ALWAYS | CityStack.deck_layer(k), "%s: the daylight lights layers 1, 20 and deck %d" % [what, k])
			eq(stack.rig.sun.shadow_caster_mask, CityLightRig.ALWAYS | CityStack.deck_layer(k), "%s: and takes shadows from them only" % what)
	for k in stack.decks.size():
		eq(stack.decks[k].geometry_digest(), digests[k], "%s: relighting leaves deck %d's geometry alone" % [what, k])


## CityProps on a district that is moved and turned: first_hit, blast and a pusher work in world space.
func _props_moved() -> void:
	var d := CityDistrict.new()
	d.with_rig = false
	d.transform = Transform3D(Basis(Vector3.UP, 0.7) * Basis(Vector3.RIGHT, 0.2), Vector3(40.0, -20.0, 15.0))
	add_child(d)
	d.build({"seed": 3, "size_x": 100.0, "size_s": 110.0})
	var p := d.props
	p.set_physics_process(false)
	var lamps: Array[int] = []
	for it: Dictionary in p.items:
		if it["type"] == "lamp":
			lamps.append(int(it["id"]))
	var foot := func(id: int) -> Vector3: return d.global_transform * p.transform_of(id).origin
	var head := func(id: int) -> Vector3: return d.global_transform * (p.transform_of(id) * Vector3(0, 5.0, 0))
	# A shot across a lamp at mid height hits it, at a point on its capsule.
	var a: int = lamps[0]
	var f: Vector3 = foot.call(a)
	var up: Vector3 = ((head.call(a) as Vector3) - f).normalized()
	var side := up.cross(d.global_transform.basis.x).normalized()
	var hit := p.first_hit(f + up * 3.0 + side * 2.0, f + up * 3.0 - side * 2.0, 0.05)
	check(not hit.is_empty() and int(hit["id"]) == a, "first_hit finds the lamp on a moved district (%s)" % str(hit))
	if not hit.is_empty():
		var on_axis := Geometry3D.get_closest_point_to_segment(hit["point"], f, head.call(a))
		check((hit["point"] as Vector3).distance_to(on_axis) < float(CityPropSim.TYPES["lamp"]["radius"]) + 0.1, "the hit point is on the lamp in world space")
	# A blast at another lamp's foot topples it.
	var b: int = lamps[lamps.size() / 2]
	p.blast((foot.call(b) as Vector3) + up * 1.0, 3.0, 40.0, "test")
	eq(p.state_of(b), CityProps.FALLING, "a blast in world space topples the lamp")
	# A pusher walking through a third lamp knocks it over.
	var c: int = lamps[-1]
	var body := CharacterBody3D.new()
	add_child(body)
	body.global_position = foot.call(c)
	var it_c: Dictionary = p.items[c]
	body.velocity = d.global_transform.basis * (CityGeo.frame_basis(d.ring, float(it_c["s"])).z * 5.0)
	p.add_pusher(body, 1.5)
	p.step(0.016)
	eq(p.state_of(c), CityProps.FALLING, "a pusher in world space topples the lamp it walks into")
	body.queue_free()
	_roof_hits(d, "moved district")
	d.queue_free()
	await frames(1)


## Roof units on an upper deck of a stack (offset from the origin): shots and blasts in world space reach them.
func _roof_props_stack() -> void:
	var stack := CityStack.new()
	add_child(stack)
	stack.build(SectionPlan.make({"seed": 4}))
	for k in stack.decks.size():
		stack.decks[k].props.set_physics_process(false)
	var top := stack.decks[0]
	check(top.position.length() > 1.0, "deck 0 is offset from the origin")
	_roof_hits(top, "stack 4 deck 0")
	eq(stack.props_at(top.global_transform * top.props.transform_of(_roof_first(top.props)).origin), top.props, "props_at finds a roof unit's deck")
	stack.queue_free()
	await frames(1)


func _roof_first(p: CityProps) -> int:
	for it: Dictionary in p.items:
		if CityPropSim.is_roof(it) and it["type"] != "vent":
			return int(it["id"])
	return -1


## A shot across the first roof unit stops on it (at a point on its capsule); a blast beside the last (maybe the same)
## topples it and it stays on its roof.
func _roof_hits(d: CityDistrict, what: String) -> void:
	var p := d.props
	var ids: Array[int] = []
	for it: Dictionary in p.items:
		if CityPropSim.is_roof(it):
			ids.append(int(it["id"]))
	if not check(ids.size() >= 1, "%s: has roof units (%d)" % [what, ids.size()]):
		return
	var a := ids[0]
	var xf := d.global_transform * p.transform_of(a)
	var h := float(CityPropSim.TYPES[p.items[a]["type"]]["height"])
	var mid := xf * Vector3(0, h * 0.5, 0)
	var side := (xf.basis.z).normalized()
	var hit := p.first_hit(mid + side * 2.0, mid - side * 2.0, 0.05)
	check(not hit.is_empty() and int(hit["id"]) == a, "%s: first_hit finds a roof unit in world space (%s)" % [what, str(hit)])
	if not hit.is_empty():
		var on_axis := Geometry3D.get_closest_point_to_segment(hit["point"], xf.origin, xf * Vector3(0, h, 0))
		check((hit["point"] as Vector3).distance_to(on_axis) < float(CityPropSim.TYPES[p.items[a]["type"]]["radius"]) + 0.1, "%s: on its capsule" % what)
	var b := ids[ids.size() - 1]
	var bx := d.global_transform * p.transform_of(b)
	p.blast(bx * Vector3(0.8, 0.5, 0), 3.0, 40.0, "test")
	eq(p.state_of(b), CityProps.FALLING, "%s: a blast in world space topples a roof unit" % what)
	p.advance_to(p.now + 5.0)
	var it_b: Dictionary = p.items[b]
	var lp: Vector3 = d.building_frame(int(it_b["building"])).affine_inverse() * p.transform_of(b).origin
	near(lp.y, float(it_b["ly"]), 0.02, "%s: and it lies on its roof" % what)
