extends TestCase
## EVERY PILOT CAN WALK OUT OF THE ENTRY BAY PAST IDLE CREWMATES' SHELLS (R2.31 shallow rework, 2026-11-28; re-laid
## 2026-11-30 for Jolt + the tight shell: MissionWorld slot_layout / bay_slots, CrewBody). An AFK player or the host's
## unflown mech stands still in its slot; every other pilot must still get out, steering round it. For section seeds
## 1..SEEDS, with the real stack and mission (MissionLab.make_plan), the entry door open, for each crew size 1..4 and each
## of its slots (entry_bay_slots(n)):
## - SPAWN: the widest shell (CrewBody.widest_box: the Strider's nose, the Bulwark's width and back) at every slot stands
##   inside the bay touching nothing (physics), SLOT_CLEAR off its walls (MissionWorld.shell_in_bay) and SHELL_GAP (0.5 m)
##   from every other slot's shell (MissionWorld.quad_gap); every slot faces out (> 0.85) and is inside the bay;
## - a static widest shell (a BoxShape3D of CrewBody.widest_box) stands idle in every OTHER slot of that crew size, and a
##   ROUTE exists from the slot to PAST m beyond the door plane for each chassis walking straight along it (a disc of its
##   MechCatalog.body_box half-width + CLEAR): the widest path (maximin) over a GRID m grid of the bay floor in the door's
##   frame (in front of the door: the lane between the jambs' lines), the door's jambs, throat and the bay's walls
##   (MissionWorld._door_walls) and the idle shells (oriented rectangles) as obstacles;
## - the route is confirmed in the physics world: the chassis' body_box, turned along the route (LOOK m ahead), swept
##   along it piece by piece, following the floor, touches nothing (an idle shell, a jamb, a wall);
## - the narrowest gap on any route (twice the route's least clearance) is reported and must be >= slot_gap()
##   (the widest half-width + CLEAR either side), so the widest mech steers round any parked shell.
## BOXED: four widest shells and four such ways out do not fit the 32 x 30 bay (MissionWorld.ENTRY_SLOTS): crew 4's seat 2
## is checked past every idle set that leaves out one of the pair named here (it is boxed in only when both stand idle),
## and its way past all three is printed.
## The exit bay: slots face straight in, shells apart and inside the bay; each is reached from the door past the slots
## filled before it, back row first (EXIT_FILL: in a 22 m bay the front row closes the back row's way).

const SEEDS := 30
const PAST := 6.0
const GRID := 0.25     ## m per cell of the route grid
const LIFT := 0.35     ## m the swept box rides above the floor (kerbs, the ring's curve; its 12.7 m top under the 13 m lintel)
const CLEAR := MissionWorld.SLOT_CLEAR   ## m every way out keeps off everything (R2.31)
const WALKERS := ["strider", "bulwark", "wasp"]
const SWEEP_EVERY := 4 ## route cells per swept piece (1 m)
const LOOK := 12       ## route cells ahead the walker faces (3 m: it steers along its way, not cell by cell)
const START_FREE := 1.0 ## m round a slot's centre the way out may come closer than its need (the slot is judged by its shell)
const COMFORT := 0.5    ## m over its turning reach (+ CLEAR) a pilot keeps where the bay allows (the swept way's cost)
const COMFORT_W := 20.0 ## the swept way's cost per m of cell (1) + this x every m it comes closer than that
const LINE_IN := 3.0    ## m past the wall's thickness: the nearest a pilot lines up on the door's centre line ...
const LINE_MAX := 9.0   ## ... and the farthest (the point between with the most clearance)
const BOXED := {4: {2: [1, 3]}}         ## crew size -> {seat: the pair of idle seats that box it in}
const EXIT_FILL := [2, 3, 0, 1]          ## the exit bay's fill order (exit_bay_slots(4): front -X, +X, back -X, +X)
const EXIT_LAST_BOXED := true            ## the last to fill (front +X) finds the door closed by the front -X shell: reported

var routes := 0
var narrowest := INF
var narrowest_at := ""
var boxed_worst := INF


func _init() -> void:
	timeout_sec = 1500.0


func setup() -> void:
	var u := CrewBody.widest_box()
	print("[bay_walkout] widest shell x %.2f..%.2f z %.2f..%.2f (nose %.2f, back %.2f), half-width %.2f, reach %.2f; slot_gap %.2f" % [
			u.position.x, u.end.x, u.position.z, u.end.z, CrewBody.widest_front(), CrewBody.widest_back(),
			CrewBody.widest_half_width(), CrewBody.widest_reach(), MissionWorld.slot_gap()])
	var only := OS.get_environment("BAY_SEEDS")   # dev: fewer seeds
	var seeds := int(only) if only.is_valid_int() else SEEDS
	for seed_ in range(1, seeds + 1):
		await _seed(seed_)
	print("[bay_walkout] %d routes (slot x chassis) found and swept with idle shells in the other slots; narrowest gap on any route %.2f m (%s); crew 4 seat 2 past all three idle: %.2f m clear" % [
			routes, narrowest, narrowest_at, boxed_worst])
	check(routes >= seeds * 10 * WALKERS.size(), "every slot of every crew size has a route for every chassis (%d)" % routes)
	check(narrowest >= MissionWorld.slot_gap() - 1e-3, "every route keeps a gap >= %.2f m (narrowest %.2f m)" % [MissionWorld.slot_gap(), narrowest])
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
	if seed_ == 1:
		for n in range(1, 5):
			print("seed %d: bay %.2f..%.2f x %.1f deep (door clear half %.2f): %d slots %s" % [seed_, door.ix0, door.ix1, door.bay_depth, door.half, n,
					str(MissionWorld.slot_layout(door.ix0, door.ix1, door.half, door.w_out, n, door.bay_depth).map(func(sl: Dictionary) -> String:
						return "(%.2f, %.2f%s)" % [sl["x"], sl["depth"], "" if is_nan(float(sl["aim"])) else ", aim %.2f" % float(sl["aim"])]))])
	var inv := door.global_transform.affine_inverse() if door.is_inside_tree() else door.transform.affine_inverse()
	for n in range(1, 5):
		var slots: Array[Transform3D] = stack.entry_bay_slots(n)
		eq(slots.size(), n, "seed %d: %d entry slots" % [seed_, n])
		var quads: Array[PackedVector2Array] = []
		var at2: Array[Vector2] = []
		for xf in slots:
			quads.append(_quad(inv, xf))
			var l := inv * xf.origin
			at2.append(Vector2(l.x, -l.z))
		var idle := {}      # chassis -> [StaticBody3D per slot]: its real shell standing idle there
		for c: String in WALKERS:
			var bodies: Array[StaticBody3D] = []
			for j in slots.size():
				bodies.append(_idle_body(stack, slots[j], c, "Idle_%s_%d" % [c, j]))
			idle[c] = bodies
		for i in slots.size():
			var xf := slots[i]
			var tag := "seed %d crew %d slot %d" % [seed_, n, i]
			var fwd := -xf.basis.z.normalized()
			check(fwd.dot(out_dir) > 0.85, "%s faces out of the bay (%.3f)" % [tag, fwd.dot(out_dir)])
			check(MissionWorld.shell_in_bay(quads[i], door.ix0, door.ix1, door.w_out, door.bay_depth),
					"%s: its shell stands %.1f m inside the bay's walls %s" % [tag, CLEAR, str(quads[i])])
			for j in i:
				var gap := MissionWorld.quad_gap(quads[i], quads[j])
				check(gap >= MissionWorld.SHELL_GAP - 1e-3, "%s: its shell is %.2f m from slot %d's (>= %.1f)" % [tag, gap, j, MissionWorld.SHELL_GAP])
			check(bool(mw.bay_contains(MissionWorld.ENTRY_ID, xf.origin + xf.basis.y * 2.0)["inside"]), "%s is inside the entry bay" % tag)
			_set_idle(idle, "", [])
			await get_tree().physics_frame
			var hit := _box_hits(space, _shell_xf(xf), _shell_shape())
			check(hit == "", "%s: the widest shell fits its slot (%s)" % [tag, hit])
			# The idle sets this slot must get out past: every other slot, or (BOXED) every set leaving out one of its pair.
			var sets: Array = []
			var all: Array[int] = []
			for j in n:
				if j != i:
					all.append(j)
			var boxed: Array = (BOXED.get(n, {}) as Dictionary).get(i, [])
			if boxed.is_empty():
				sets.append(all)
			else:
				for drop: int in boxed:
					sets.append(all.filter(func(j: int) -> bool: return j != drop))
				var r_all := g.widest(at2[i], _others(quads, all), -(MissionGateDoor.FRAME_OUT + 0.4) - PAST)
				boxed_worst = minf(boxed_worst, float(r_all["clear"]))
				print("%s (BOXED by seats %s): past all three idle the widest way keeps %.2f m" % [tag, str(boxed), float(r_all["clear"])])
			for idle_set: Array in sets:
				var route := g.widest(at2[i], _others(quads, idle_set), -(MissionGateDoor.FRAME_OUT + 0.4) - PAST)
				var bott := float(route["clear"])
				if 2.0 * bott < narrowest:
					narrowest = 2.0 * bott
					narrowest_at = "%s past %s" % [tag, str(idle_set)]
				var ways := {}
				var all_ok := {}
				for cname: String in WALKERS:
					var b := MechCatalog.body_box(cname)
					var r := maxf(-b.position.x, b.end.x) + CLEAR
					if check(bott >= r - 1e-3, "%s past idle %s: a way out for a %s (needs %.2f m clearance, the widest keeps %.2f)" % [tag, str(idle_set), cname, r, bott]):
						var way := _way_out(g, at2[i], minf(bott, r), MechCatalog.body_reach(cname) + CLEAR + COMFORT)
						ways[cname] = way if not way.is_empty() else route["path"]
						all_ok[cname] = true
				for ic: String in WALKERS:     # the idle mechs' chassis (each in turn, in every idle slot)
					_set_idle(idle, ic, idle_set)
					await get_tree().physics_frame
					for cname: String in ways:
						var res := _sweep_path(stack, space, door, deck, xf, ways[cname], cname)
						if not check(res == "", "%s: a %s follows its way out past idle %s %ss: %s" % [tag, cname, str(idle_set), ic, res]):
							all_ok[cname] = false
				for cname: String in all_ok:
					if all_ok[cname] and idle_set == sets[0]:
						routes += 1
		for c: String in idle:
			for b: StaticBody3D in idle[c]:
				b.queue_free()
		await get_tree().physics_frame
	await _exit_bay(stack, mw, space, seed_)
	stack.queue_free()
	await frames(2)


## The exit bay: four slots facing straight in, shells apart and inside it, each reached from the door (a route out from
## the slot, reversed) past the slots filled before it (EXIT_FILL).
func _exit_bay(stack: CityStack, mw: MissionWorld, space: PhysicsDirectSpaceState3D, seed_: int) -> void:
	var xs := mw.exit_bay_slots(4)
	var x := mw.exit_door()
	if xs.is_empty() or not bool(x.get("ok", false)):
		return
	var door := mw._doors[MissionWorld.EXIT_ID] as MissionGateDoor
	var inv := door.global_transform.affine_inverse()
	var g := _Grid.new(door)
	var quads: Array[PackedVector2Array] = []
	var at2: Array[Vector2] = []
	for xf in xs:
		quads.append(_quad(inv, xf))
		var l := inv * xf.origin
		at2.append(Vector2(l.x, -l.z))
	for i in xs.size():
		var tag := "seed %d exit slot %d" % [seed_, i]
		check((-xs[i].basis.z).dot(x["facing"] as Vector3) < -0.99, "%s faces straight in" % tag)
		check(MissionWorld.shell_in_bay(quads[i], door.ix0, door.ix1, door.w_out, door.bay_depth), "%s: its shell stands inside the exit bay" % tag)
		for j in i:
			check(MissionWorld.quad_gap(quads[i], quads[j]) >= MissionWorld.SHELL_GAP - 1e-3, "%s: its shell keeps %.1f m off slot %d's" % [tag, MissionWorld.SHELL_GAP, j])
		var hit := _box_hits(space, _shell_xf(xs[i]), _shell_shape())
		check(hit == "", "%s: the widest shell fits it (%s)" % [tag, hit])
	for k in EXIT_FILL.size():
		var i: int = EXIT_FILL[k]
		var before: Array = EXIT_FILL.slice(0, k)
		var route := g.widest(at2[i], _others(quads, before), -(MissionGateDoor.FRAME_OUT + 0.4) - PAST)
		if EXIT_LAST_BOXED and k == EXIT_FILL.size() - 1:
			print("seed %d exit slot %d (filled last, BOXED): past slots %s the widest way keeps %.2f m" % [seed_, i, str(before), float(route["clear"])])
			continue
		check(float(route["clear"]) >= MissionWorld.slot_r() + CLEAR - 1e-3, "seed %d exit slot %d: the widest mech gets in past slots %s (keeps %.2f m, needs %.2f)" % [
				seed_, i, str(before), float(route["clear"]), MissionWorld.slot_r() + CLEAR])


## The way a pilot steers out (as MissionBot leaves a bay): the cheapest way (_Grid.shortest: clearance >= thr, kept to
## `comfort` where it can) from `start` to the door's centre line LINE_IN past a shell's length inside the room, then
## straight out along it to PAST beyond the door plane; [] when the first leg finds no way.
func _way_out(g: _Grid, start: Vector2, thr: float, comfort: float) -> Array:
	var line := Vector2(0.0, CityWalls.WALL_THICK + LINE_IN)
	var best := -INF
	var z := CityWalls.WALL_THICK + LINE_IN
	while z <= CityWalls.WALL_THICK + LINE_MAX + 1e-3:
		var c := g.clear_at(Vector2(0.0, z))
		if c >= best - 1e-3:
			best = c
			line = Vector2(0.0, z)
		z += GRID
	var leg := g.shortest(start, line.y, thr, comfort, line)
	if leg.is_empty():
		return []
	var out: Vector2 = leg[-1]
	var goal_z := -(MissionGateDoor.FRAME_OUT + 0.4) - PAST
	var zz := out.y - GRID
	while zz > goal_z - GRID:
		leg.append(Vector2(out.x, zz))
		zz -= GRID
	return leg


func _others(quads: Array[PackedVector2Array], idx: Array) -> Array:
	var out := []
	for j: int in idx:
		out.append(quads[j])
	return out


## Slot xf's widest-shell footprint in door frame (x, depth) points, from the transform itself.
func _quad(inv: Transform3D, xf: Transform3D) -> PackedVector2Array:
	var u := CrewBody.widest_box()
	var out := PackedVector2Array()
	for c: Vector2 in [Vector2(u.end.x, u.position.z), Vector2(u.position.x, u.position.z), Vector2(u.position.x, u.end.z), Vector2(u.end.x, u.end.z)]:
		var l := inv * (xf * Vector3(c.x, 0.0, c.y))
		out.append(Vector2(l.x, -l.z))
	return out


func _shell_shape() -> BoxShape3D:
	var bs := BoxShape3D.new()
	bs.size = CrewBody.widest_box().size
	return bs


## The widest shell's box centre at slot xf (feet at the slot, LIFT up).
func _shell_xf(xf: Transform3D) -> Transform3D:
	var u := CrewBody.widest_box()
	var c := u.get_center()
	return Transform3D(xf.basis, xf * Vector3(c.x, c.y + LIFT, c.z))


## An idle mech of `chassis` at slot xf: a static body with its movement collider (_body), feet _lift over the slot;
## every shape disabled until _set_idle.
func _idle_body(stack: CityStack, xf: Transform3D, chassis: String, nm: String) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = nm
	for sp: Array in _body(chassis):
		var cs := CollisionShape3D.new()
		cs.shape = sp[0]
		cs.transform = sp[1]
		cs.disabled = true
		body.add_child(cs)
	stack.add_child(body)
	body.global_transform = Transform3D(xf.basis, xf.origin + xf.basis.y * _lift(chassis))
	return body


## Only the idle bodies of `chassis` in the slots of `idx` collide.
func _set_idle(idle: Dictionary, chassis: String, idx: Array) -> void:
	for c: String in idle:
		var bodies: Array = idle[c]
		for j in bodies.size():
			for cs: Node in (bodies[j] as Node).get_children():
				(cs as CollisionShape3D).disabled = not (c == chassis and idx.has(j))


## "" when shape at xf touches nothing, else what it touches.
func _box_hits(space: PhysicsDirectSpaceState3D, xf: Transform3D, shape: Shape3D) -> String:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = xf
	var at := space.intersect_shape(q, 1)
	return "" if at.is_empty() else _name(at[0]["collider"])


## The chassis' movement collider as MechSpawn builds it (the walking capsule and every shell box, standing):
## [[Shape3D, transform in the mech's frame]], cached.
var _bodies := {}
var _dbg_inv := Transform3D.IDENTITY   ## the door frame's inverse, for reports

func _body(chassis: String) -> Array:
	if not _bodies.has(chassis):
		var m := MechSpawn.make("chicken", chassis)
		var out := []
		for cs: Node in m.find_children("*", "CollisionShape3D", true, false):
			var c := cs as CollisionShape3D
			if c.shape != null and not c.disabled:
				out.append([c.shape, c.transform])
		m.free()
		_bodies[chassis] = out
	return _bodies[chassis]


## Where chassis' feet ride over the floor while it walks out: LIFT, a hover chassis its hover height.
func _lift(chassis: String) -> float:
	return float(MechCatalog.movement(chassis).get("hover_height", LIFT)) if MechCatalog.is_hover(chassis) else LIFT


## What the body (_body) at mech transform xf touches ("" nothing).
func _body_hits(space: PhysicsDirectSpaceState3D, body: Array, xf: Transform3D) -> String:
	var q := PhysicsShapeQueryParameters3D.new()
	for sp: Array in body:
		q.shape = sp[0]
		q.transform = xf * (sp[1] as Transform3D)
		var at := space.intersect_shape(q, 1)
		if not at.is_empty():
			var ri := space.get_rest_info(q)
			var pt: Vector3 = ri.get("point", Vector3.ZERO)
			var lp := _dbg_inv * pt
			return "%s at x %.2f depth %.2f h %.2f (shape %s)" % [_name(at[0]["collider"]), lp.x, -lp.z, lp.y, str((sp[0] as Shape3D).get_class())]
	return ""


## The least safe fraction of `motion` for the body (_body) at mech transform xf (1: free).
func _body_cast(space: PhysicsDirectSpaceState3D, body: Array, xf: Transform3D, motion: Vector3) -> float:
	var q := PhysicsShapeQueryParameters3D.new()
	q.motion = motion
	var best := 1.0
	for sp: Array in body:
		q.shape = sp[0]
		q.transform = xf * (sp[1] as Transform3D)
		var fr := space.cast_motion(q)
		if fr.size() > 0:
			best = minf(best, fr[0])
	return best


## Walk chassis' movement collider (_body: its capsule and shell boxes, standing) from slot xf along `path` (door frame
## points: x, depth) in pieces of SWEEP_EVERY cells, each from the floor under its start to the floor under its end
## (_lift up), turned to face LOOK cells ahead (checked turned before each piece, then swept): "" when it stands at the
## slot and moves freely, else what stopped it and where.
func _sweep_path(stack: CityStack, space: PhysicsDirectSpaceState3D, door: MissionGateDoor, deck: int, xf: Transform3D, path: Array, chassis: String) -> String:
	var body := _body(chassis)
	var lift := _lift(chassis)
	var hit0 := _body_hits(space, body, Transform3D(xf.basis, xf.origin + xf.basis.y * lift))
	if hit0 != "":
		return "does not fit at its slot (%s)" % hit0
	var pts: Array[Vector3] = []
	var idx: Array[int] = []
	var k := 0
	while k < path.size() + SWEEP_EVERY - 1:
		var kk := mini(k, path.size() - 1)
		var p: Vector2 = path[kk]
		var a := door.arc(p.x, p.y)
		pts.append(stack.from_deck_arc(deck, a.x, a.y, 0.3 + lift))
		idx.append(kk)
		k += SWEEP_EVERY
	pts[0] = xf.origin + xf.basis.y * lift
	var inv := door.global_transform.affine_inverse()
	_dbg_inv = inv
	for i in pts.size() - 1:
		var wa := pts[i]
		var mv := pts[i + 1] - wa
		if mv.length() < 1e-3:
			continue
		var ahead: Vector2 = path[mini(idx[i] + LOOK, path.size() - 1)]
		var aa := door.arc(ahead.x, ahead.y)
		var look := stack.from_deck_arc(deck, aa.x, aa.y, 0.3 + lift) - wa
		if look.length() < 0.5:
			look = mv
		var at := Transform3D(stack.ring().basis_at(wa, look), wa)
		var l := inv * wa
		var h := _body_hits(space, body, at)
		if h != "":
			return "turning at piece %d / %d (x %.1f depth %.1f) touches %s" % [i, pts.size() - 1, l.x, -l.z, h]
		var f := _body_cast(space, body, at, mv)
		if f < 1.0:
			var h2 := _body_hits(space, body, Transform3D(at.basis, wa + mv * minf(f + 0.02, 1.0)))
			return "stopped at piece %d / %d (x %.1f depth %.1f) by %s" % [i, pts.size() - 1, l.x, -l.z, h2 if h2 != "" else "?"]
	return ""

func _name(col: Object) -> String:
	if not col is Node:
		return str(col)
	var nd := col as Node
	return "%s (%s%s)" % [nd.name, nd.get_parent().name if nd.get_parent() != null else "", ", " + str(nd.get_meta("col_kind")) if nd.has_meta("col_kind") else ""]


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
	var last_clear := PackedFloat32Array()  ## widest(): the clearance grid it ran on (shortest() reuses it)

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

	## The widest route (maximin clearance) from `start` to any cell at depth <= goal_z, the idle shells' footprints
	## (`others`: convex quads, door frame) added as obstacles: {clear (the least distance to an obstacle along it, m), path
	## (door frame points from start to the goal, one per cell)}; clear 0 and no path when there is none.
	func widest(start: Vector2, others: Array, goal_z: float) -> Dictionary:
		var n := nx * nz
		var clear := walls.duplicate()
		for o: PackedVector2Array in others:
			# Only the cells near this footprint can be closer to it than to a wall (walls are <= ~40 m away anyway).
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for c in o:
				lo = lo.min(c)
				hi = hi.max(c)
			var reach := 12.0
			var ix0 := clampi(int((lo.x - reach - x0) / GRID), 0, nx - 1)
			var ix1 := clampi(int((hi.x + reach - x0) / GRID), 0, nx - 1)
			var iz0 := clampi(int((lo.y - reach - z0) / GRID), 0, nz - 1)
			var iz1 := clampi(int((hi.y + reach - z0) / GRID), 0, nz - 1)
			for iz in range(iz0, iz1 + 1):
				var z := z0 + (float(iz) + 0.5) * GRID
				for ix in range(ix0, ix1 + 1):
					var c := iz * nx + ix
					if clear[c] <= 0.0:
						continue
					clear[c] = minf(clear[c], _quad_dist(o, Vector2(x0 + (float(ix) + 0.5) * GRID, z)))
		# The slot itself is judged by its shell (spawn checks): the way out starts START_FREE m from its centre.
		var fr := int(ceil(START_FREE / GRID))
		var scx := int((start.x - x0) / GRID)
		var scz := int((start.y - z0) / GRID)
		for dz in range(-fr, fr + 1):
			for dx in range(-fr, fr + 1):
				var jx := scx + dx
				var jz := scz + dz
				if jx >= 0 and jz >= 0 and jx < nx and jz < nz and clear[jz * nx + jx] > 0.0 and Vector2(dx, dz).length() * GRID <= START_FREE:
					clear[jz * nx + jx] = 1.0e6
		last_clear = clear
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

	## The last widest() grid's clearance at door frame point p (0 off the grid).
	func clear_at(p: Vector2) -> float:
		var ix := int((p.x - x0) / GRID)
		var iz := int((p.y - z0) / GRID)
		if ix < 0 or iz < 0 or ix >= nx or iz >= nz or last_clear.is_empty():
			return 0.0
		return last_clear[iz * nx + ix]

	## The shortest 8-neighbour route from start to depth <= goal_z over the cells of the last widest() grid that keep at
	## least 	hr clearance (the start cell always allowed): door frame points, one per cell; [] when there is none.
	func shortest(start: Vector2, goal_z: float, thr: float, comfort: float, goal: Vector2 = Vector2.INF) -> Array:
		var n := nx * nz
		var dist := PackedFloat64Array()
		dist.resize(n)
		dist.fill(INF)
		var parent := PackedInt32Array()
		parent.resize(n)
		parent.fill(-1)
		var s := clampi(int((start.y - z0) / GRID), 0, nz - 1) * nx + clampi(int((start.x - x0) / GRID), 0, nx - 1)
		dist[s] = 0.0
		var heap: Array = [[0.0, s]]
		var goal_iz := int((goal_z - z0) / GRID)
		while not heap.is_empty():
			var top: Array = _pop(heap)
			var c: int = top[1]
			if float(top[0]) > dist[c] + 1e-6:
				continue
			var arrived := c / nx <= goal_iz if goal == Vector2.INF else absf(x0 + (float(c % nx) + 0.5) * GRID - goal.x) <= GRID and absf(z0 + (float(c / nx) + 0.5) * GRID - goal.y) <= GRID
			if arrived:
				var path := []
				var p := c
				while p >= 0:
					path.push_front(Vector2(x0 + (float(p % nx) + 0.5) * GRID, z0 + (float(p / nx) + 0.5) * GRID))
					p = parent[p]
				return path
			var cix := c % nx
			var ciz := c / nx
			for dz in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					if dx == 0 and dz == 0:
						continue
					var jx: int = cix + dx
					var jz: int = ciz + dz
					if jx < 0 or jz < 0 or jx >= nx or jz >= nz:
						continue
					var nb := jz * nx + jx
					if last_clear[nb] < thr:
						continue
					var d := dist[c] + (1.41421356 if dx != 0 and dz != 0 else 1.0) * (1.0 + COMFORT_W * maxf(comfort - last_clear[nb], 0.0))
					if d < dist[nb]:
						dist[nb] = d
						parent[nb] = c
						_push(heap, [d, nb])
		return []

	static func _push(h: Array, it: Array) -> void:
		h.append(it)
		var i := h.size() - 1
		while i > 0:
			var j := (i - 1) / 2
			if float(h[j][0]) <= float(it[0]):
				break
			h[i] = h[j]
			h[j] = it
			i = j

	static func _pop(h: Array) -> Array:
		var top: Array = h[0]
		var tail: Array = h.pop_back()
		if h.is_empty():
			return top
		h[0] = tail
		var i := 0
		while true:
			var l := 2 * i + 1
			var m := i
			if l < h.size() and float(h[l][0]) < float(h[m][0]):
				m = l
			if l + 1 < h.size() and float(h[l + 1][0]) < float(h[m][0]):
				m = l + 1
			if m == i:
				break
			var tt: Array = h[m]
			h[m] = h[i]
			h[i] = tt
			i = m
		return top

	## Distance from p to convex quad q (0 inside).
	static func _quad_dist(q: PackedVector2Array, p: Vector2) -> float:
		if Geometry2D.is_point_in_polygon(p, q):
			return 0.0
		var m := INF
		for i in q.size():
			m = minf(m, Geometry2D.get_closest_point_to_segment(p, q[i], q[(i + 1) % q.size()]).distance_to(p))
		return m
