extends TestCase
## EVERY DOOR A CREW MECH PASSES FITS EVERY CHASSIS, NO DUCKING (W1.6 / W1.6a, docs/design/city-spine.md "As built:
## bulkhead doors", city-ramps-and-stack.md section 9 "Lift cars"). Section seeds SEEDS, the real stack and mission
## (MissionLab.make_plan), every deck: the entry door, the exit door, every other road door (a door built in every
## blast_door gate, arc-end and side-wall, 14 and 12 m wide: crews walk into wave bays too) (all opened) and every freight
## lift doorway (a car built on every lift pillar, its doors open) are measured AS BUILT, in the door's frame, twice:
## - from the COLLISION: rays in the physics world (the deck's layer) up from the floor and out sideways from mid-door, at
##   samples through the opening's depth (the bunker's jambs and lintel, the throat through the wall; the lift's reveal);
## - from the VISIBLE frame: the same rays against the triangles of the meshes that draw the opening (the door's bunker,
##   throat, leaves; the lift's car and leaves and the core's doorway reveal and hazard frame in the district's block mesh).
## Each opening: clear width >= its size (cargo door CARGO_W, a wave door WAVE_W in a 14 m gate / PERIMETER_W in a 12 m
## one, lift LIFT_W) and clear height >= CLEAR_H on both, the two within AGREE m of each other, and over the widest
## chassis' visible envelope (ENVELOPE) with MARGIN m to spare. A road door's height is the plan's gate h, never a copy;
## its bay is CLEAR_H clear under its roof. A lift car is at least CAR_MIN_W wide inside and its roof over the doorway.

const SEEDS := [1, 7, 22, 72245]
const CARGO_W := 13.0          ## m: the entry / exit cargo door's clear width (W1.6)
const LIFT_W := 11.5           ## m: the freight lift doorway's (W1.6)
const WAVE_W := 13.0           ## m: a wave road door's in a 14 m gate (the spine's role-none door, arterial cross lines)
const PERIMETER_W := 11.0      ## m: in a 12 m gate (perimeter lines; the agreed floor: a walking Bulwark 9.44 + 0.78 a side)
const CLEAR_H := 13.0          ## m: both clear heights
const CAR_MIN_W := 13.5        ## m: the narrowest lift car inside (the doorway keeps 1 m of wall each side)
const AGREE := 0.5             ## m: collision and visible frame agree this closely (never lower than drawn: see _door)
const TOL := 0.05             ## m: the deck's facets (a flat door frame on the ring's curve: the floor under it rises up to ~4 cm)
const MARGIN := 0.5            ## m over the envelope each side and over the top (test_mech_envelope's recommendation)
## The chassis' visible envelopes, measured by the Mech session (tests/test_mech_envelope.gd "[envelope]" lines,
## 2026-11-28; that test exposes no table): visible tops, all heads and weapons, walking (the Wasp flying at a 3.5 m hold),
## and visible widths walking (the Wasp across its tilted fans; a strafing Bulwark 12.98 with its margin: the cargo door).
const ENVELOPE := {"top": {"strider": 11.81, "bulwark": 10.29, "wasp": 12.0},
		"width": {"strider": 6.9, "bulwark": 9.44, "wasp": 9.56}, "bulwark_strafe": 12.98}

var measured := 0
var low := {}       # kind -> [min width, min height] over every door of the kind (collision)


func _init() -> void:
	timeout_sec = 600.0


func setup() -> void:
	var top := 0.0
	var wide := 0.0
	for c: String in ENVELOPE["top"]:
		top = maxf(top, float(ENVELOPE["top"][c]))
		wide = maxf(wide, float(ENVELOPE["width"][c]))
	check(CLEAR_H >= top + MARGIN, "the clear height %.1f m clears the tallest chassis (%.2f m) by %.1f m" % [CLEAR_H, top, MARGIN])
	check(PERIMETER_W >= wide + 2.0 * MARGIN, "a 12 m gate's %.1f m clears the widest walking chassis (%.2f m) by %.1f m a side" % [PERIMETER_W, wide, MARGIN])
	check(LIFT_W >= wide + 2.0 * MARGIN, "the lift's %.1f m clears the widest walking chassis (%.2f m) by %.1f m a side" % [LIFT_W, wide, MARGIN])
	check(CARGO_W >= float(ENVELOPE["bulwark_strafe"]), "the cargo door's %.1f m clears a strafing Bulwark with margin (%.2f m)" % [CARGO_W, float(ENVELOPE["bulwark_strafe"])])
	for seed_: int in SEEDS:
		await _seed(seed_)
	print("[crew_doors] %d openings measured; narrowest (collision) %s" % [measured, str(low)])
	check(measured >= SEEDS.size() * 3, "enough openings measured (%d)" % measured)
	finish()


func _seed(seed_: int) -> void:
	var sec := SectionPlan.make({"seed": seed_})
	var stack := CityStack.new()
	add_child(stack)
	stack.build(sec)
	for d in stack.decks:
		d.props.set_physics_process(false)
	var mw := stack.setup_mission(MissionLab.make_plan(stack))
	mw.open_source(MissionWorld.EXIT_ID, mw.now, 1.0e6)
	# A car on every lift pillar of every deck (those the mission plan names already have theirs).
	var lifts := {}
	for id: Variant in mw.door_nodes():
		if mw.door_nodes()[id] is MissionLiftDoor:
			var ld := mw.door_nodes()[id] as MissionLiftDoor
			lifts[[ld.get_parent(), ld.bi]] = id
	for d in stack.decks:
		for bi in d.plan.buildings.size():
			var b: Dictionary = d.plan.buildings[bi]
			if b["pillar"] and str(b["core"]["kind"]) == "lift" and not lifts.has([d, bi]):
				var id := "probe_lift_d%d_%d" % [d.plan.deck, bi]
				mw._c_lift(id, d, bi)
				lifts[[d, bi]] = id
	# A door in every road-door gate of every deck (crews walk into wave bays too: arc-end and side-wall gates, 14 and 12 m
	# wide), built as MissionWorld builds a wave gate's.
	var gates := []      # [door, district, plan gate]
	for d in stack.decks:
		var have: Array[Vector2] = []
		for id: Variant in mw.door_nodes():
			var n: Variant = mw.door_nodes()[id]
			if n is MissionGateDoor and (n as MissionGateDoor).get_parent() == d:
				have.append((n as MissionGateDoor).arc_mid)
		for w: Dictionary in d.plan.boundary():
			for g: Dictionary in w["gates"]:
				if str(g["kind"]) != "blast_door" or str(g.get("role", "")) in ["entry", "exit"]:
					continue
				var mid := (float(g["a"]) + float(g["b"])) * 0.5
				var at := Vector2(mid, float(w["at"])) if int(w["side"]) >= 2 else Vector2(float(w["at"]), mid)
				var id := ""
				for id2: Variant in mw.door_nodes():
					var n2: Variant = mw.door_nodes()[id2]
					if n2 is MissionGateDoor and (n2 as MissionGateDoor).get_parent() == d and (n2 as MissionGateDoor).arc_mid.distance_to(at) < 0.5:
						id = str(id2)
				if id == "":
					id = "probe_gate_d%d_%d_%d" % [d.plan.deck, int(w["side"]), int(roundf(float(g["a"])))]
					mw._c_gate(id, d, {"w": w, "g": g})
				gates.append([mw.door_nodes()[id], d, g])
	mw.advance_to(mw.now + MissionWorld.OPENING + 2.0)
	for gi: Array in gates:
		var gd := gi[0] as MissionGateDoor
		gd.pose("open", 1.0, mw.now)
		gd.door_shape.disabled = true
	for key: Array in lifts:
		var ld := mw.door_nodes()[lifts[key]] as MissionLiftDoor
		ld.pose("open", 1.0)
		if ld.door_shape != null:
			ld.door_shape.disabled = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := stack.get_world_3d().direct_space_state
	for id: String in [MissionWorld.ENTRY_ID, MissionWorld.EXIT_ID]:
		var gd := mw.door_nodes().get(id) as MissionGateDoor
		var tag := "seed %d %s" % [seed_, id]
		if not check(gd != null, "%s is built" % tag):
			continue
		eq(str(mw.source_state(id)["state"]), "open", "%s stands open" % tag)
		var g := _plan_gate(gd)
		check(not g.is_empty() and is_equal_approx(gd.gh, float(g.get("h", -1.0))), "%s: its height %.2f is the plan's gate h (%s)" % [tag, gd.gh, str(g.get("h"))])
		_door(tag, "cargo", space, gd, gd.get_parent() as CityDistrict, gd.half, _gate_depths(gd), CARGO_W, _gate_meshes(gd))
		_bay_roof(tag, gd)
	for gi: Array in gates:
		var gd := gi[0] as MissionGateDoor
		var g: Dictionary = gi[2]
		var gw := float(g["b"]) - float(g["a"])
		var kind := "wave_%d" % int(roundf(gw))
		var tag := "seed %d deck %d gate at %s (%.0f m)" % [seed_, (gi[1] as CityDistrict).plan.deck, str(gd.arc_mid.snapped(Vector2(0.1, 0.1))), gw]
		check(is_equal_approx(gd.gh, float(g["h"])), "%s: its height %.2f is the plan's gate h" % [tag, gd.gh])
		_door(tag, kind, space, gd, gi[1] as CityDistrict, gd.half, _gate_depths(gd), WAVE_W if gw >= 14.0 - 1e-3 else PERIMETER_W, _gate_meshes(gd))
		_bay_roof(tag, gd)
	for key: Array in lifts:
		var ld := mw.door_nodes()[lifts[key]] as MissionLiftDoor
		var d := key[0] as CityDistrict
		var tag := "seed %d deck %d lift %d" % [seed_, d.plan.deck, int(key[1])]
		if not check(ld.has_car, "%s holds a car" % tag):
			continue
		check(2.0 * ld.car_half >= CAR_MIN_W - 1e-3, "%s: the car is %.2f m wide inside (>= %.1f)" % [tag, 2.0 * ld.car_half, CAR_MIN_W])
		check(MissionLiftDoor.CAR_H - ld.floor_rise >= MissionLiftDoor.H + 0.5, "%s: the car's roof (%.2f m over its floor) stands over the doorway" % [tag, MissionLiftDoor.CAR_H - ld.floor_rise])
		_door(tag, "lift", space, ld, d, MissionLiftDoor.W * 0.5, [0.35, -0.15, -0.5, -0.9], LIFT_W, _lift_meshes(ld, d))
	stack.queue_free()
	await frames(2)


## The plan gate (CityPlan.boundary()) the gate door stands in.
static func _plan_gate(gd: MissionGateDoor) -> Dictionary:
	var d := gd.get_parent() as CityDistrict
	for w: Dictionary in d.plan.boundary():
		for g: Dictionary in w["gates"]:
			var mid := (float(g["a"]) + float(g["b"])) * 0.5
			var at := float(w["at"])
			var p := Vector2(mid, at) if int(w["side"]) >= 2 else Vector2(at, mid)
			if p.distance_to(gd.arc_mid) < 0.5 and str(g["kind"]) == "blast_door":
				return g
	return {}


## A road door's bay roof (under its light bars, over the floor's highest point) stands at least CLEAR_H over its floor.
func _bay_roof(tag: String, gd: MissionGateDoor) -> void:
	check(gd.clear_height() >= CLEAR_H - TOL, "%s: the bay is %.2f m clear under its roof (>= %.1f)" % [tag, gd.clear_height(), CLEAR_H])


## Depths (frame Z, + into the street) through a road door's opening: the jambs (0 .. FRAME_OUT) and lintel (to + 0.4),
## the throat through the wall's thickness.
static func _gate_depths(gd: MissionGateDoor) -> Array:
	var wt := CityWalls.WALL_THICK
	return [gd.frame_out + 0.2, gd.frame_out - 0.2, gd.frame_out * 0.5, 0.2, -0.4, -wt * 0.5, -wt + 0.3]


static func _gate_meshes(gd: MissionGateDoor) -> Array:
	var out := []
	for n in gd.find_children("*", "MeshInstance3D", true, false):
		out.append(n)
	return out


## The lift's visible doorway: its car and leaves (MissionLiftDoor), and the core's block mesh (the reveal and the hazard frame).
static func _lift_meshes(ld: MissionLiftDoor, d: CityDistrict) -> Array:
	var out := []
	for n in ld.find_children("*", "MeshInstance3D", true, false):
		out.append(n)
	var block := int(d.plan.lots[int(d.plan.buildings[ld.bi]["lot"])]["block"])
	var mi := d.get_node_or_null("Buildings/Block%d" % block)
	if mi != null:
		out.append(mi)
	return out


## Measure one opening (frame of `door`, half clear width `half`) from the collision and the visible meshes.
func _door(tag: String, kind: String, space: PhysicsDirectSpaceState3D, door: Node3D, d: CityDistrict, half: float, depths: Array,
		want_w: float, meshes: Array) -> void:
	var xf := door.global_transform
	var mask := (d.get_node("Collision") as StaticBody3D).collision_layer
	var tris := _tris(meshes, xf.affine_inverse(), half)
	var floor_y := _cast(space, mask, xf, Vector3(0, 1.5, depths[depths.size() - 1]), Vector3.DOWN, 4.0)
	floor_y = 1.5 - floor_y if floor_y < INF else 0.0
	var phys := func(o: Vector3, dir: Vector3, far: float) -> float: return _cast(space, mask, xf, o, dir, far)
	var col := _measure(phys, phys, half, depths, floor_y)
	var vis := _measure(func(o: Vector3, dir: Vector3, far: float) -> float: return _tri_cast(tris, o, dir, far), phys, half, depths, floor_y)
	measured += 1
	print("[crew_doors] %s: clear %.2f x %.2f m (collision), %.2f x %.2f m (visible)" % [tag, col.x, col.y, vis.x, vis.y])
	check(col.x >= want_w - TOL and vis.x >= want_w - TOL, "%s: clear width %.2f / %.2f m (collision / visible) >= %.1f" % [tag, col.x, vis.x, want_w])
	check(col.y >= CLEAR_H - TOL and vis.y >= CLEAR_H - TOL, "%s: clear height %.2f / %.2f m (collision / visible) >= %.1f" % [tag, col.y, vis.y, CLEAR_H])
	check(absf(col.x - vis.x) <= AGREE and absf(col.y - vis.y) <= AGREE, "%s: collision and visible frame agree within %.1f m (%s vs %s)" % [tag, AGREE, col, vis])
	check(col.y <= vis.y + 1e-3 + AGREE and col.y >= vis.y - AGREE, "%s: the head's collider is within %.1f m of its drawn underside" % [tag, AGREE])
	var cur: Array = low.get(kind, [INF, INF])
	low[kind] = [snappedf(minf(float(cur[0]), col.x), 0.01), snappedf(minf(float(cur[1]), col.y), 0.01)]


## Vector2(least clear width, least clear height over the floor) from the ray caster `cast(origin, dir, far) -> distance`
## (frame coordinates; INF: no hit): up from the floor at five points across (the floor under each point from the
## collision's `floor_cast`: the deck's facets), then out both ways at heights up to the least clear height, at `depths`.
static func _measure(cast: Callable, floor_cast: Callable, half: float, depths: Array, floor_y: float) -> Vector2:
	var w := INF
	var h := INF
	for z: float in depths:
		for f: float in [-0.85, -0.45, 0.0, 0.45, 0.85]:
			var o := Vector3(f * half, floor_y + 1.0, z)
			var down: float = floor_cast.call(o, Vector3.DOWN, 3.0)
			var up: float = cast.call(o, Vector3.UP, 40.0)
			h = minf(h, up + (down if down < INF else 1.0))
	for z: float in depths:
		for y: float in [1.0, 4.0, 7.0, 10.0, 12.5]:
			if y > h - 0.3:
				continue
			var r: float = cast.call(Vector3(0, floor_y + y, z), Vector3.RIGHT, 30.0)
			var l: float = cast.call(Vector3(0, floor_y + y, z), Vector3.LEFT, 30.0)
			w = minf(w, r + l)
	return Vector2(w, h)


## Distance along `dir` (frame) from frame point `o` to the first collider on `mask` within `far`; INF without one.
static func _cast(space: PhysicsDirectSpaceState3D, mask: int, xf: Transform3D, o: Vector3, dir: Vector3, far: float) -> float:
	var a := xf * o
	var b := xf * (o + dir * far)
	var q := PhysicsRayQueryParameters3D.create(a, b, mask)
	q.hit_back_faces = true
	q.hit_from_inside = true
	var hit := space.intersect_ray(q)
	return INF if hit.is_empty() else a.distance_to(hit["position"])


## The visible triangles near the opening (frame coordinates): within 3 m of the clear half sideways ... above, a box
## round the opening.
static func _tris(meshes: Array, inv: Transform3D, half: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var box := AABB(Vector3(-half - 3.0, -2.0, -8.0), Vector3(2.0 * half + 6.0, 20.0, 12.0))
	for m: MeshInstance3D in meshes:
		if m.mesh == null or not m.is_visible_in_tree():
			continue
		var to := inv * m.global_transform
		var f := m.mesh.get_faces()
		for i in range(0, f.size(), 3):
			var a := to * f[i]
			var b := to * f[i + 1]
			var c := to * f[i + 2]
			var tb := AABB(a, Vector3.ZERO).expand(b).expand(c)
			if tb.intersects(box) or box.encloses(tb):
				out.append(a)
				out.append(b)
				out.append(c)
	return out


static func _tri_cast(tris: PackedVector3Array, o: Vector3, dir: Vector3, far: float) -> float:
	var best := INF
	for i in range(0, tris.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(o, dir, tris[i], tris[i + 1], tris[i + 2])
		if hit != null:
			var t := ((hit as Vector3) - o).dot(dir)
			if t >= 0.0 and t < best and t <= far:
				best = t
	return best
