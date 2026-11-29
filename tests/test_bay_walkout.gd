extends TestCase
## EVERY PILOT CAN WALK OUT OF THE ENTRY BAY PAST IDLE CREWMATES (R2.31 shallow rework, 2026-11-28; MissionWorld
## slot_layout / bay_slots, the entry bay ENTRY_BAY_W x ENTRY_BAY_DEPTH). An AFK player or the host's unflown mech stands
## still in its slot; every other pilot must still get out, steering round it. For section seeds 1..30, with the real stack
## and mission (MissionLab.make_plan), the entry door open, for each crew size 1..4 and each of its slots
## (entry_bay_slots(n)): a static Bulwark capsule (r 3.6, 8 m) stands in every OTHER slot of that crew size, and
## - a ROUTE exists from the slot to PAST m beyond the door plane for the slot's own capsule grown by CLEAR (0.3 m), Strider
##   and Bulwark: the widest path (maximin) over a GRID m grid of the bay floor in the door's frame (in front of the door:
##   the lane between the jambs' lines), the door's jambs, throat and the bay's walls (MissionWorld._door_walls) and the
##   idle capsules as obstacles;
## - the route is confirmed in the physics world: the grown capsule swept along it piece by piece, following the floor,
##   touches nothing;
## - the narrowest gap on any route (twice the route's least clearance) is reported, and must be >= GAP (7.8 m: a
##   Bulwark, 7.2 m, + 0.6 m), so a Bulwark steers round any parked mech.
## Slots also face out of the bay (> 0.85), stand >= 7.2 m apart and inside the bay. The exit bay's slots face straight in.

const SEEDS := 30
const PAST := 6.0
const GRID := 0.25     ## m per cell of the route grid
const LIFT := 0.5      ## m the swept capsule rides above the floor (kerbs, the ring's curve; its 8 m top stays under the 9 m lintel)
const CLEAR := 0.3     ## m every walk-out keeps off everything (R2.31)
const GAP := 7.8       ## m: the least gap on a route (a Bulwark + 0.6 m)
const CAPS := {"strider": [2.2, 8.0], "bulwark": [3.6, 8.0]}   ## radius, height (MechCatalog capsule_radius / capsule_height)
const SWEEP_EVERY := 4 ## route cells per swept piece (1 m)

var routes := 0
var narrowest := INF
var narrowest_at := ""


func _init() -> void:
	timeout_sec = 1200.0


func setup() -> void:
	for k: String in CAPS:
		var mv := MechCatalog.movement(k)
		eq([float(mv["capsule_radius"]), float(mv["capsule_height"])], CAPS[k], "%s capsule as the catalog's" % k)
	for seed_ in range(1, SEEDS + 1):
		await _seed(seed_)
	print("[bay_walkout] %d routes (slot x chassis) found and swept with idle Bulwarks in every other slot; narrowest gap on any route %.2f m (%s)" % [
			routes, narrowest, narrowest_at])
	check(routes >= SEEDS * 10 * 2, "every slot of every crew size has a route for both chassis (%d)" % routes)
	check(narrowest >= GAP - 1e-3, "every route keeps a gap >= %.1f m (narrowest %.2f m)" % [GAP, narrowest])
	finish()


func _seed(seed_: int) -> void:
	var sec := SectionPlan.make({"seed": seed_})
	var stack := CityStack.new()
	add_child(stack)
	stack.build(sec)
	for d in stack.decks:
		d.props.set_physics_process(false)
	var mw := stack.setup_mission(MissionLab.make_plan(stack))
	var t := maxf(mw.now, MissionWorld.OPENING + 1.0) + 1.0
	mw.advance_to(t)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var e := mw.entry_door()
	if not check(bool(e.get("ok", false)) and str(mw.source_state(MissionWorld.ENTRY_ID)["state"]) == "open", "seed %d: the entry door is built and open" % seed_):
		stack.queue_free()
		await frames(2)
		return
	var door := mw._doors[MissionWorld.ENTRY_ID] as MissionGateDoor
	var deck := int(e["deck"])
	var out_dir := (e["facing"] as Vector3).normalized()
	var space := stack.get_world_3d().direct_space_state
	var g := _Grid.new(door)
	if seed_ == 1 or seed_ == SEEDS:
		for n in range(1, 5):
			print("seed %d: bay %.2f..%.2f x %.1f deep (door clear half %.2f): %d slots %s" % [seed_, door.ix0, door.ix1, door.bay_depth, door.half, n,
					str(MissionWorld.slot_layout(door.ix0, door.ix1, door.half, door.w_out, n, door.bay_depth).map(func(sl: Dictionary) -> String:
						return "(%.2f, %.2f%s)" % [sl["x"], sl["depth"], "" if is_nan(float(sl["aim"])) else ", aim %.2f" % float(sl["aim"])]))])
	var inv := door.global_transform.affine_inverse() if door.is_inside_tree() else door.transform.affine_inverse()
	for n in range(1, 5):
		var slots: Array[Transform3D] = stack.entry_bay_slots(n)
		eq(slots.size(), n, "seed %d: %d entry slots" % [seed_, n])
		var at2: Array[Vector2] = []
		for xf in slots:
			var l := inv * xf.origin
			at2.append(Vector2(l.x, -l.z))
		var idle: Array[StaticBody3D] = []
		for j in slots.size():
			var body := StaticBody3D.new()
			body.name = "IdleBulwark%d" % j
			var cs := CollisionShape3D.new()
			var cap := CapsuleShape3D.new()
			cap.radius = float(CAPS["bulwark"][0])
			cap.height = float(CAPS["bulwark"][1])
			cs.shape = cap
			body.add_child(cs)
			stack.add_child(body)
			body.global_transform = Transform3D(slots[j].basis, slots[j].origin + slots[j].basis.y * (cap.height * 0.5 + LIFT))
			idle.append(body)
		for i in slots.size():
			for j in idle.size():
				(idle[j].get_child(0) as CollisionShape3D).disabled = j == i
			await get_tree().physics_frame
			var xf := slots[i]
			var tag := "seed %d crew %d slot %d" % [seed_, n, i]
			var fwd := -xf.basis.z.normalized()
			check(fwd.dot(out_dir) > 0.85, "%s faces out of the bay (%.3f)" % [tag, fwd.dot(out_dir)])
			for j in i:
				check(xf.origin.distance_to(slots[j].origin) >= 7.2 - 0.01, "%s: %.2f m from slot %d" % [tag, xf.origin.distance_to(slots[j].origin), j])
			check(bool(mw.bay_contains(MissionWorld.ENTRY_ID, xf.origin + xf.basis.y * 2.0)["inside"]), "%s is inside the entry bay" % tag)
			var others: Array[Vector2] = []
			for j in at2.size():
				if j != i:
					others.append(at2[j])
			var route := g.widest(at2[i], others, MissionWorld.SLOT_R, -(MissionGateDoor.FRAME_OUT + 0.4) - PAST)
			var bott := float(route["clear"])
			if 2.0 * bott < narrowest:
				narrowest = 2.0 * bott
				narrowest_at = tag
			for cname: String in CAPS:
				var r := float(CAPS[cname][0]) + CLEAR
				if not check(bott >= r, "%s: a route for a %s grown %.1f m (needs %.2f m clearance, the widest route keeps %.2f)" % [tag, cname, CLEAR, r, bott]):
					continue
				var res := _sweep_path(stack, space, door, deck, xf, route["path"], r, float(CAPS[cname][1]))
				check(res == "", "%s: a %s grown %.1f m follows its route out past %d idle Bulwark(s): %s" % [tag, cname, CLEAR, n - 1, res])
				if res == "":
					routes += 1
		for b in idle:
			b.queue_free()
		await get_tree().physics_frame
	var xs := mw.exit_bay_slots(4)
	var x := mw.exit_door()
	for i in xs.size():
		check((-xs[i].basis.z).dot(x["facing"] as Vector3) < -0.99, "seed %d exit slot %d faces straight in" % [seed_, i])
	stack.queue_free()
	await frames(2)


## Sweep a capsule (radius r, height h) from slot xf along `path` (door frame points: x, depth) in pieces of SWEEP_EVERY
## cells, each from the floor under its start to the floor under its end (LIFT up): "" when it stands at the slot and moves
## freely, else what stopped it and where.
func _sweep_path(stack: CityStack, space: PhysicsDirectSpaceState3D, door: MissionGateDoor, deck: int, xf: Transform3D, path: Array, r: float, h: float) -> String:
	var cap := CapsuleShape3D.new()
	cap.radius = r
	cap.height = maxf(h, 2.0 * r)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.transform = Transform3D(xf.basis, xf.origin + xf.basis.y * (cap.height * 0.5 + LIFT))
	var at := space.intersect_shape(q, 1)
	if not at.is_empty():
		return "does not fit at its slot (%s)" % _name(at[0]["collider"])
	var pts: Array[Vector3] = [xf.origin + xf.basis.y * LIFT]
	var k := SWEEP_EVERY
	while k < path.size() + SWEEP_EVERY - 1:
		var p: Vector2 = path[mini(k, path.size() - 1)]
		var a := door.arc(p.x, p.y)
		pts.append(stack.from_deck_arc(deck, a.x, a.y, 0.3 + LIFT))
		k += SWEEP_EVERY
	for i in pts.size() - 1:
		var wa := pts[i]
		var wb := pts[i + 1]
		var up := stack.ring().up_at(wa)
		var mv := wb - wa
		if mv.length() < 1e-3:
			continue
		q.transform = Transform3D(stack.ring().basis_at(wa, mv), wa + up * (cap.height * 0.5))
		q.motion = mv
		var frac := space.cast_motion(q)
		if frac.size() > 0 and frac[0] < 1.0:
			q.transform = Transform3D(q.transform.basis, q.transform.origin + mv * frac[1])
			q.motion = Vector3.ZERO
			var res := space.intersect_shape(q, 1)
			var l := door.global_transform.affine_inverse() * wa
			return "stopped at piece %d / %d (x %.1f depth %.1f) by %s" % [i, pts.size() - 1, l.x, -l.z, _name(res[0]["collider"]) if not res.is_empty() else "?"]
	return ""


func _name(col: Object) -> String:
	return col.name if col is Node else str(col)


## The route grid of one door's bay floor (frame X along the wall, depth behind the door plane, + into the bay): each cell's
## distance to the door's solid edges (MissionWorld._door_walls, the bay's back wall, the bunker's buttress feet and its
## sign pier), cells outside the bay / street blocked.
class _Grid:
	var x0 := 0.0
	var z0 := 0.0
	var nx := 0
	var nz := 0
	var walls := PackedFloat32Array()     ## per cell: distance to the nearest wall, 0 outside
	var door: MissionGateDoor

	func _init(d: MissionGateDoor) -> void:
		door = d
		var front := -(MissionGateDoor.FRAME_OUT + 0.4) - PAST - 2.0
		x0 = minf(d.ix0, -d.half - 12.0) - 1.0
		var x1 := maxf(d.ix1, d.half + 12.0) + 1.0
		z0 = front
		nx = int(ceil((x1 - x0) / GRID))
		nz = int(ceil((d.bay_depth + 1.0 - z0) / GRID))
		var segs := MissionWorld._door_walls(d.ix0, d.ix1, d.half, d.w_out, d.bay_depth)
		segs.append([Vector2(d.ix0, d.bay_depth), Vector2(d.ix1, d.bay_depth)])
		var fo := d.frame_out
		for k: float in [-1.0, 1.0]:
			var outer := d.half + d.side_jamb(k) + d.side_butt(k)
			segs.append([Vector2(k * d.half, -fo), Vector2(k * outer, -fo)])
			segs.append([Vector2(k * outer, -fo), Vector2(k * outer, 0.0)])
			segs.append([Vector2(k * d.half, z0), Vector2(k * d.half, -fo)])     # the lane's edges in the street
		if d.pier_side != 0:
			var kp := float(d.pier_side)
			var px0 := d.half + d.side_jamb(kp) + d.side_butt(kp) + 0.3
			var pw := MissionGateDoor.PANEL.x + 0.8
			segs.append([Vector2(kp * px0, -MissionGateDoor.PIER_OUT), Vector2(kp * (px0 + pw), -MissionGateDoor.PIER_OUT)])
			segs.append([Vector2(kp * px0, -MissionGateDoor.PIER_OUT), Vector2(kp * px0, 0.0)])
		walls.resize(nx * nz)
		var wt := CityWalls.WALL_THICK
		for iz in nz:
			var z := z0 + (float(iz) + 0.5) * GRID
			for ix in nx:
				var x := x0 + (float(ix) + 0.5) * GRID
				var ok := false
				if z < 0.0:
					ok = absf(x) < d.half                       # the street: straight out between the jambs' lines
				elif z <= wt:
					var hi := d.w_out if (z < wt - 1.0 or d.ix1 >= d.w_out) else d.ix1
					var lo := -d.w_out if (z < wt - 1.0 or -d.ix0 >= d.w_out) else d.ix0
					ok = x > lo and x < hi
					if z >= wt - 1.0:
						ok = ok or (x > d.ix0 and x < d.ix1 and z > wt)
				else:
					ok = x > d.ix0 and x < d.ix1 and z < d.bay_depth
				var m := 0.0
				if ok:
					m = INF
					var p := Vector2(x, z)
					for sg: Array in segs:
						m = minf(m, Geometry2D.get_closest_point_to_segment(p, sg[0], sg[1]).distance_to(p))
				walls[iz * nx + ix] = m

	## The widest route (maximin clearance) from `start` to any cell at depth <= goal_z, the capsules of radius
	## other_r at `others` added as obstacles: {clear (the least distance to an obstacle along it, m), path (door frame
	## points from start to the goal, one per cell)}; clear 0 and no path when there is none.
	func widest(start: Vector2, others: Array[Vector2], other_r: float, goal_z: float) -> Dictionary:
		var n := nx * nz
		var clear := walls.duplicate()
		for iz in nz:
			var z := z0 + (float(iz) + 0.5) * GRID
			for ix in nx:
				var c := iz * nx + ix
				if clear[c] <= 0.0:
					continue
				var x := x0 + (float(ix) + 0.5) * GRID
				for o in others:
					clear[c] = minf(clear[c], Vector2(x, z).distance_to(o) - other_r)
		var best := PackedFloat32Array()
		best.resize(n)
		best.fill(-1.0)
		var parent := PackedInt32Array()
		parent.resize(n)
		parent.fill(-1)
		var done := PackedByteArray()
		done.resize(n)
		var buckets: Array[PackedInt32Array] = []
		for b in 401:
			buckets.append(PackedInt32Array())
		var sx := clampi(int((start.x - x0) / GRID), 0, nx - 1)
		var sz := clampi(int((start.y - z0) / GRID), 0, nz - 1)
		var s := sz * nx + sx
		best[s] = clear[s]
		var top := clampi(int(best[s] * 20.0), 0, 400)
		buckets[top].append(s)
		var goal_iz := int((goal_z - z0) / GRID)
		while top >= 0:
			if buckets[top].is_empty():
				top -= 1
				continue
			var c: int = buckets[top][buckets[top].size() - 1]
			buckets[top].remove_at(buckets[top].size() - 1)
			if done[c] == 1:
				continue
			done[c] = 1
			var ciz := c / nx
			var cix := c % nx
			if ciz <= goal_iz:
				var path := []
				var p := c
				while p >= 0:
					path.push_front(Vector2(x0 + (float(p % nx) + 0.5) * GRID, z0 + (float(p / nx) + 0.5) * GRID))
					p = parent[p]
				return {"clear": best[c], "path": path}
			for dz in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					if dx == 0 and dz == 0:
						continue
					var jx: int = cix + dx
					var jz: int = ciz + dz
					if jx < 0 or jz < 0 or jx >= nx or jz >= nz:
						continue
					var nb := jz * nx + jx
					if done[nb] == 1 or clear[nb] <= 0.0:
						continue
					var v := minf(best[c], clear[nb])
					if v > best[nb]:
						best[nb] = v
						parent[nb] = c
						buckets[clampi(int(v * 20.0), 0, 400)].append(nb)
		return {"clear": 0.0, "path": []}
