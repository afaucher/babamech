extends TestCase
## THE TIGHT FIT: VISIBLE CLIPPING ON A REAL MISSION DECK (user 2026-11-29: "One of the biggest visible glitches now is
## the mech/environment collisions and the camera penetrations"; the old-vs-new comparison of the prototype is kept in
## fit_report.md). On the real stack of section seeds SEEDS with its mission world (MissionPlan + setup_mission + the
## supply depots, every lift car open), each chassis runs a scripted route with its collider (MechFit's capsule +
## rig-following shell, the only one since jolt+tight), in real physics frames (the rig animates: walk cycle, lean, the Wasp's bank and fans):
##   - building corners (kind tier_ground): walk diagonally into the corner, then strafe along both faces;
##   - a pillar (column) and a wave bay gate door (gate), likewise;
##   - a flag mast and a supply depot (when the seed has them), likewise;
##   - a lift car: from 14 m out on its doorway's axis walk in to its back wall, then back out;
##   - a ramp: from 20 m before its top mouth on the upper deck, 34 m down it (the mouth's parapets, the opening's rim);
##   - under the slab: walkers thrust (heat cleared) / the Wasp climbs for 3 s at a clear point of deck 0, then keep
##     pushing up while strafing 2 s each way under the ceiling.
## Every other physics frame the visible mesh is sampled: each part's extreme points along 26 directions (MechFit.parts:
## every MeshInstance3D of the rig, posed), point-tested against world colliders (layer 1, the mech excluded); a point
## inside one gets its depth (a 2 cm probe sphere's deepest contact against it: the distance to the nearest surface).
## Per chassis, flag and part group (shell = rigid parts, legs = legs / feet / hips, barrels = guns): the worst depth with
## where (seed, deck, arc position, the collider, the route leg) and the share of sampled frames with any point deeper
## than 0.1 m and 0.3 m. Legs and barrels may pass through things by design: reported, the shell judged (at most 2 frames
## past 0.3 m).
## CAMERA on the same routes: a real ChaseCamera follows (driven once per physics frame after the mech moved, as
## tests/test_camera_ceiling_spots.gd does); every sampled frame the camera point and its near plane's four corners must
## not be inside a collider nor behind one from the camera's pivot. Asserted 0.
## Prints "[route]" lines; with BABAMECH_FIT_REPORT=1 writes docs/design/chassis-concepts/build/hitboxes/fit_route.md
## (test_tight_fit embeds it in fit_report.md).

const SEEDS := [1, 2]
const LAYER := 1
const DT := 1.0 / 60.0
const SAMPLE := 2            ## physics frames between samples
const DEEP_A := 0.1
const DEEP_B := 0.3
const CAM_TOL := 0.005
const REPORT_ENV := "BABAMECH_FIT_REPORT"
const OUT := "res://docs/design/chassis-concepts/build/hitboxes/fit_route.md"

var _res := {}               ## "chassis|flag" -> {group -> {worst, at, frames, a, b}, cam: {worst, at, frames}}
var _legs_run := {}          ## seed -> [leg names]


func _init() -> void:
	timeout_sec = 900.0


func setup() -> void:
	for seed_: int in SEEDS:
		await _section(seed_)
	_report()
	finish()


# --- The deck --------------------------------------------------------------------------------------------------

func _section(seed_: int) -> void:
	var t0 := Time.get_ticks_msec()
	var sec := SectionPlan.make({"seed": seed_})
	var stack := CityStack.new()
	add_child(stack)
	stack.build(sec)
	for d in stack.decks:
		d.props.set_physics_process(false)
	var mplan := MissionPlan.make(sec, {})
	var mw := stack.setup_mission(mplan)
	var md := MissionDepots.place_on(stack, mw, mplan)
	for id: String in md.sites:
		var snap: Dictionary = md.sites[id]
		var k := int(snap["deck"])
		var dist: CityDistrict = stack.decks[k]
		var node := SupplyDepot.new()
		node.build(dist, MissionProps.site_frame(dist, float(snap["x"]), float(snap["s"]), float(snap["h"])), id, k, 1, int(snap["face"]))
		dist.add_child(node)
	md.free()
	var lifts: Array[MissionLiftDoor] = []
	for id: Variant in mw._doors:
		if mw._doors[id] is MissionLiftDoor and (mw._doors[id] as MissionLiftDoor).has_car:
			lifts.append(mw._doors[id] as MissionLiftDoor)
			mw.open_source(id, mw.now + 1.0, 100000.0)
	mw.advance_to(mw.now + 1.0 + MissionWorld.LIFT_OPEN + 0.5)
	for i in 3:
		await get_tree().physics_frame
	var legs := _legs(stack, sec, lifts)
	var names := []
	for l: Dictionary in legs:
		names.append(l["name"])
	_legs_run[seed_] = names
	print("[route] seed %d: stack + mission in %d ms; legs: %s" % [seed_, Time.get_ticks_msec() - t0, ", ".join(PackedStringArray(names))])
	for ch: String in MechCatalog.CHASSIS_ORDER:
		await _run(seed_, stack, ch, 1, legs)   # the tight fit (jolt+tight 2026-11-29: the only collider; "new" in the tables)
	stack.queue_free()
	await frames(3)


func _shapes(d: Node) -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	for n in d.find_children("*", "CollisionShape3D", true, false):
		var cs := n as CollisionShape3D
		if not cs.disabled and (cs.get_parent() is StaticBody3D or cs.get_parent() is AnimatableBody3D):
			out.append(cs)
	return out


func _kind(cs: CollisionShape3D) -> String:
	if cs.has_meta("col_kind"):
		return str(cs.get_meta("col_kind"))
	var body := cs.get_parent()
	match str(body.name):
		"DoorBody":
			return "air_door" if str(body.get_parent().name).begins_with("MissionAir") else "gate"
		"FlagBody":
			return "flag_mast"
		"Body":
			if body.get_parent() is SupplyDepot:
				return "depot"
	return ""


## The route's legs on this stack: [{name, deck, kind: corner / lift / ramp / slab, ...}], the first usable of each.
func _legs(stack: CityStack, sec: SectionPlan, lifts: Array[MissionLiftDoor]) -> Array:
	var out := []
	var want := {"building": 2, "column": 1, "gate": 1, "flag_mast": 1, "depot": 1}
	var got := {}
	for k in stack.decks.size():
		var rk := stack.deck_ring(k)
		for cs: CollisionShape3D in _shapes(stack.decks[k]):
			var kind := _kind(cs)
			if kind.begins_with("tier") or kind.begins_with("solid_") or kind == "core" or kind == "gable":
				kind = "building"   # a building's blocks (CityDistrict col_kind)
			if not want.has(kind) or int(got.get(kind, 0)) >= int(want[kind]):
				continue
			for c: Dictionary in StuckProbe.corners(cs, rk):
				if float(c["top"]) - float(c["bot"]) < 3.0 or float(c["bot"]) > 1.0 or not _exposed(stack.decks[k], rk, c):
					continue
				out.append({"name": "%s corner (deck %d)" % [kind, k], "deck": k, "kind": "corner", "c": c})
				got[kind] = int(got.get(kind, 0)) + 1
				break
	if not lifts.is_empty():
		var lift := lifts[0]
		out.append({"name": "lift car (deck %d)" % stack.decks.find(lift.get_parent()), "deck": stack.decks.find(lift.get_parent()),
			"kind": "lift", "lift": lift})
	for ci in sec.connectors.size():
		if str(sec.connectors[ci]["kind"]) == "ramp":
			out.append({"name": "ramp %d top" % ci, "deck": int(sec.connectors[ci]["from"]), "kind": "ramp", "ci": ci})
			break
	out.append({"name": "under the slab (deck 0)", "deck": 0, "kind": "slab"})
	return out


func _exposed(d: Node3D, rk: RingFrame, c: Dictionary) -> bool:
	var diag := ((c["u"] as Vector2) + (c["v"] as Vector2)).normalized()
	var space := d.get_world_3d().direct_space_state
	for k in [0.3, 6.0, 12.0]:   # the corner's outside is clear out to the route's start
		var p: Vector2 = (c["at"] as Vector2) + diag * k
		var q := PhysicsPointQueryParameters3D.new()
		q.position = rk.arc_to_world(p.x, p.y, float(c["bot"]) + 1.0)
		if not space.intersect_point(q, 1).is_empty():
			return false
	return true


# --- One run ---------------------------------------------------------------------------------------------------

func _acc(key: String) -> Dictionary:
	if not _res.has(key):
		_res[key] = {"shell": _grp(), "legs": _grp(), "barrels": _grp(), "cam": {"worst": 0.0, "at": "-", "frames": 0, "bad": 0}}
	return _res[key]


static func _grp() -> Dictionary:
	return {"worst": 0.0, "at": "-", "frames": 0, "a": 0, "b": 0}


func _run(seed_: int, stack: CityStack, ch: String, on: int, legs: Array) -> void:
	var key := "%s|%s" % [ch, "new" if on == 1 else "old"]
	var acc := _acc(key)
	var m := MechSpawn.make("chicken", ch, {}, 1)
	add_child(m)
	m.ring = stack.ring()
	await frames(3)
	var cam := ChaseCamera.new()
	add_child(cam)
	cam.set_process(false)
	cam.target = m
	var samples := _samplers(m)
	for leg: Dictionary in legs:
		await _leg(seed_, stack, m, cam, leg, acc, samples)
	cam.target = null
	cam.queue_free()
	m.queue_free()
	await frames(2)


## Per part: [frame node, local points (26 extremes), group].
func _samplers(m: MechController) -> Array:
	var model := MechSpawn.rig_of(m).model
	var out := []
	for p: Dictionary in MechFit.parts(model):
		var g := "shell" if str(p["group"]) == "shell" or (str(p["group"]) == "hip" and MechFit.hips_in_shell(m.chassis_id)) else (
			"barrels" if str(p["group"]) == "barrel" else "legs")
		out.append([p["frame"], MechFit.reduce(p["local"], MechFit.dirs26()), g])
	return out


func _place(stack: CityStack, m: MechController, k: int, x: float, s: float, from_h: float) -> bool:
	var pr := StuckProbe.new(m, stack.deck_ring(k))
	m.ring = stack.ring()
	var p := pr.stand(x, s, from_h)
	if p == Vector3.INF:
		return false
	pr.place(p)
	m.ring = stack.ring()
	if m.hover_mode:
		m.set_landed(true)
	return true


func _face(stack: CityStack, m: MechController, k: int, dv: Vector2) -> void:
	var pr := StuckProbe.new(m, stack.deck_ring(k))
	pr.face(dv)
	m.ring = stack.ring()


func _leg(seed_: int, stack: CityStack, m: MechController, cam: ChaseCamera, leg: Dictionary, acc: Dictionary, samples: Array) -> void:
	var k := int(leg["deck"])
	var rk := stack.deck_ring(k)
	var tag := "seed %d %s" % [seed_, leg["name"]]
	var steps: Array = []   # [frames, move_input, running, push_up, face (Vector2 arc dir or null)]
	match str(leg["kind"]):
		"corner":
			var c: Dictionary = leg["c"]
			var at: Vector2 = c["at"]
			var u: Vector2 = c["u"]
			var v: Vector2 = c["v"]
			var diag := (u + v).normalized()
			var from := at + diag * 12.0
			if not _place(stack, m, k, from.x, from.y, float(c["bot"]) + 8.0):
				print("[route] %s: no room to start" % tag)
				return
			_face(stack, m, k, -diag)
			# Into the corner, then along each face (the mech facing the corner: strafing), then back out.
			steps = [[150, Vector2(0, 1), false, false], [90, Vector2(1, 0), false, false], [90, Vector2(-1, 0), false, false],
				[60, Vector2(0, 1), true, false], [60, Vector2(0, -1), false, false]]
		"lift":
			var lift: MissionLiftDoor = leg["lift"]
			var out_p := lift.arc(0.0, -14.0)
			if not _place(stack, m, k, out_p.x, out_p.y, 6.0):
				print("[route] %s: no room to start" % tag)
				return
			_face(stack, m, k, -lift.arc_in)
			steps = [[240, Vector2(0, 1), false, false], [60, Vector2(1, 0), false, false], [60, Vector2(-1, 0), false, false],
				[200, Vector2(0, -1), false, false]]
		"ramp":
			var sec := stack.section
			var cn: Dictionary = sec.connectors[int(leg["ci"])]
			var mid := (float(cn["x0"]) + float(cn["x1"])) * 0.5
			var top := int(cn["from"])
			var th_top := float(cn["run_top"])
			var down := signf(float(cn["run_foot"]) - th_top)
			var th0 := th_top - down * 20.0 / sec.radius_of(top)
			var p0 := sec.polar_to_world(mid, th0, sec.radius_of(top) - 0.3)
			var p1 := sec.polar_to_world(mid, th0 + down * 0.01, sec.radius_of(top) - 0.3)
			var rf := stack.ring()
			m.global_transform = Transform3D(rf.basis_at(p0, p1 - p0), p0)
			m.velocity = Vector3.ZERO
			if m.hover_mode:
				m.set_landed(true)
			steps = [[200, Vector2(0, 1), false, false], [40, Vector2(1, 0), false, false], [40, Vector2(-1, 0), false, false]]
		"slab":
			var site := MissionWorld._stand_in_site(stack, 0, 3)
			if not _place(stack, m, 0, float(site["x"]), float(site["s"]), 6.0):
				print("[route] %s: no room to start" % tag)
				return
			steps = [[180, Vector2.ZERO, false, true], [120, Vector2(1, 0), false, true], [120, Vector2(-1, 0), false, true]]
	if m.hover_mode and str(leg["kind"]) != "slab":
		steps.push_front([45, Vector2.ZERO, false, true])   # the Wasp lifts off first (on its legs it only turns), then flies the leg at its hold
	cam.reset_behind()
	for i in 5:
		cam._process(DT)
	for i in 20:
		await get_tree().physics_frame
		cam._process(DT)
	var n := 0
	for st: Array in steps:
		m.move_input = st[1]
		m.running = st[2]
		for f in int(st[0]):
			if st[3]:
				if m.hover_mode:
					m.climb_input = 1.0
				else:
					m.thrust_input = true
			await get_tree().physics_frame
			m.heat = 0.0
			cam._process(DT)
			n += 1
			if n % SAMPLE == 0:
				_sample(stack, m, cam, samples, acc, tag)
		m.climb_input = 0.0
		m.thrust_input = false
	m.move_input = Vector2.ZERO
	m.running = false


# --- Sampling --------------------------------------------------------------------------------------------------

func _sample(stack: CityStack, m: MechController, cam: ChaseCamera, samples: Array, acc: Dictionary, tag: String) -> void:
	var space := m.get_world_3d().direct_space_state
	var pq := PhysicsPointQueryParameters3D.new()
	pq.collision_mask = LAYER
	pq.exclude = [m.get_rid()]
	var worst := {"shell": 0.0, "legs": 0.0, "barrels": 0.0}
	var where := {}
	for smp: Array in samples:
		var fr := smp[0] as Node3D
		if not is_instance_valid(fr) or not fr.is_visible_in_tree():
			continue
		var xf := fr.global_transform
		var g: String = smp[2]
		for v: Vector3 in smp[1]:
			var p := xf * v
			pq.position = p
			var hits := space.intersect_point(pq, 4)
			if hits.is_empty():
				continue
			var d := _depth(space, m, p)
			if d > float(worst[g]):
				worst[g] = d
				where[g] = [p, hits[0]]
	for g: String in worst:
		var a: Dictionary = acc[g]
		a["frames"] = int(a["frames"]) + 1
		var d := float(worst[g])
		if d > DEEP_A:
			a["a"] = int(a["a"]) + 1
		if d > DEEP_B:
			a["b"] = int(a["b"]) + 1
		if d > float(a["worst"]):
			a["worst"] = d
			var p: Vector3 = where[g][0]
			var ar := stack.to_deck_arc(p)
			a["at"] = "%s, deck %d x %.1f s %.1f h %.1f, in %s" % [tag, int(ar["deck"]), float(ar["x"]), float(ar["s"]), float(ar["h"]),
				_name(where[g][1])]
	_camera(space, m, cam, acc["cam"], tag)


## How deep world point p is inside the colliders around it: a 2 cm sphere's deepest contact (the distance to the nearest
## surface of the shape it is in).
func _depth(space: PhysicsDirectSpaceState3D, m: MechController, p: Vector3) -> float:
	var sq := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.02
	sq.shape = sph
	sq.transform = Transform3D(Basis.IDENTITY, p)
	sq.collision_mask = LAYER
	sq.exclude = [m.get_rid()]
	var pts := space.collide_shape(sq, 16)
	var d := 0.0
	for i in range(0, pts.size() - 1, 2):
		d = maxf(d, pts[i].distance_to(pts[i + 1]) - 0.02)
	return maxf(d, 0.0)


func _camera(space: PhysicsDirectSpaceState3D, m: MechController, cam: ChaseCamera, st: Dictionary, tag: String) -> void:
	st["frames"] = int(st["frames"]) + 1
	var up := m.up()
	var right := cam.look_dir.cross(up).normalized()
	var anchor := m.global_position + up * cam.anchor_height
	var pivot := m.global_position + up * (cam.height + cam.fit_extra.y) + right * lerpf(cam.shoulder, cam.zoom_shoulder, cam.zoom_amount)
	var rad := cam.probe_radius()
	var d1 := pivot - anchor
	if d1.length() > 1e-4:
		var free1 := cam._free_along(space, anchor, d1.normalized() * (d1.length() + cam.collide_margin), rad)
		pivot = anchor + d1.normalized() * clampf(free1 - cam.collide_margin, 0.0, d1.length())
	if cam._ceil_room < 0.0:
		pivot -= up * minf(-cam._ceil_room, maxf((pivot - anchor).dot(up), 0.0))
	var rq := PhysicsRayQueryParameters3D.new()
	rq.collision_mask = LAYER
	rq.exclude = [m.get_rid()]
	rq.hit_back_faces = true
	var pq := PhysicsPointQueryParameters3D.new()
	pq.collision_mask = LAYER
	pq.exclude = [m.get_rid()]
	var asp := 16.0 / 9.0
	var hh := cam.near * tan(deg_to_rad(cam.fov) * 0.5)
	var hw := hh * asp
	var xf := cam.global_transform
	var pts := [xf.origin]
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			pts.append(xf * Vector3(sx * hw, sy * hh, -cam.near))
	var bad := 0.0
	var why := ""
	for q: Vector3 in pts:
		rq.from = pivot
		rq.to = q
		var h := space.intersect_ray(rq)
		if not h.is_empty() and q.distance_to(h["position"]) > bad:
			bad = q.distance_to(h["position"])
			why = "behind %s" % _name(h)
		pq.position = q
		var ins := space.intersect_point(pq, 1)
		if not ins.is_empty() and h.is_empty() and 9.99 > bad:
			bad = 9.99
			why = "inside %s" % _name(ins[0])
	if bad > CAM_TOL:
		st["bad"] = int(st["bad"]) + 1
	if bad > float(st["worst"]):
		st["worst"] = bad
		st["at"] = "%s: %s" % [tag, why]


static func _name(hit: Dictionary) -> String:
	var c = hit.get("collider")
	var n := "?"
	if c is Node:
		var p := (c as Node).get_parent()
		n = "%s/%s" % [p.name if p != null else "", (c as Node).name]
		var sh := int(hit.get("shape", -1))
		if sh >= 0 and c is CollisionObject3D:
			var owner_id := (c as CollisionObject3D).shape_find_owner(sh)
			var o := (c as CollisionObject3D).shape_owner_get_owner(owner_id)
			if o is Node and (o as Node).has_meta("col_kind"):
				n += " (%s)" % str((o as Node).get_meta("col_kind"))
	return n


# --- Report ----------------------------------------------------------------------------------------------------

func _report() -> void:
	var L := PackedStringArray()
	L.append("## Visible clipping on a mission route (tests/test_fit_route.gd)")
	L.append("")
	var legs_txt := PackedStringArray()
	for sd: Variant in _legs_run:
		legs_txt.append("seed %d: %s" % [int(sd), ", ".join(PackedStringArray(_legs_run[sd]))])
	L.append("Section seeds %s, the real mission world (gates, lifts open, flag mast, depots). Legs: %s." % [str(SEEDS),
		"; ".join(legs_txt)])
	L.append("Every other physics frame each part's 26 extreme points (posed) are point-tested against world colliders (layer 1);")
	L.append("depth = distance to the nearest surface of the collider a point is in. Legs and barrels may pass through by design;")
	L.append("the shell is what is judged. Camera: its point and near-plane corners inside or behind geometry from the pivot.")
	L.append("")
	L.append("| chassis | fit | group | worst depth | frames > %.1f m | frames > %.1f m | where (worst) |" % [DEEP_A, DEEP_B])
	L.append("|---|---|---|---|---|---|---|")
	for ch: String in MechCatalog.CHASSIS_ORDER:
		for which: String in ["old", "new"]:
			var a: Dictionary = _res.get("%s|%s" % [ch, which], {})
			if a.is_empty():
				continue
			for g: String in ["shell", "legs", "barrels"]:
				var r: Dictionary = a[g]
				var fr := maxf(float(r["frames"]), 1.0)
				var line := "| %s | %s | %s | %.2f m | %.1f %% | %.1f %% | %s |" % [ch, which, g, r["worst"], 100.0 * float(r["a"]) / fr,
					100.0 * float(r["b"]) / fr, r["at"]]
				L.append(line)
				print("[route] %s %s %-7s worst %.2f m, frames > %.1f m %.1f%%, > %.1f m %.1f%% (%d frames) at %s" % [ch, which, g, r["worst"],
					DEEP_A, 100.0 * float(r["a"]) / fr, DEEP_B, 100.0 * float(r["b"]) / fr, int(r["frames"]), r["at"]])
	L.append("")
	L.append("| chassis | fit | camera frames | camera frames penetrating | worst | where |")
	L.append("|---|---|---|---|---|---|")
	for ch: String in MechCatalog.CHASSIS_ORDER:
		for which: String in ["old", "new"]:
			var a: Dictionary = _res.get("%s|%s" % [ch, which], {})
			if a.is_empty():
				continue
			var c: Dictionary = a["cam"]
			L.append("| %s | %s | %d | %d | %.3f m | %s |" % [ch, which, int(c["frames"]), int(c["bad"]), c["worst"], c["at"]])
			print("[route] %s %s camera: %d of %d frames penetrating, worst %.3f m at %s" % [ch, which, int(c["bad"]), int(c["frames"]),
				c["worst"], c["at"]])
			check(float(c["worst"]) <= CAM_TOL, "%s (%s fit): the camera and its near plane stay out of the world on the route (worst %.3f m: %s)" % [
				ch, which, c["worst"], c["at"]])
	# The shell judged: its rigid parts sink 0.3 m into the world in at most 2 sampled frames (the full-body boxes it
	# replaced: 0 on these routes, fit_report.md).
	for ch: String in MechCatalog.CHASSIS_ORDER:
		var n: Dictionary = _res.get("%s|new" % ch, {})
		if n.is_empty():
			continue
		check(int(n["shell"]["b"]) <= 2, "%s: the tight shell's parts sink 0.3 m into the world in at most 2 frames (%d)" % [
			ch, int(n["shell"]["b"])])
	var out_path := OS.get_environment("BABAMECH_FIT_ROUTE_OUT")   # another file (a side run), else OUT
	if OS.get_environment(REPORT_ENV) == "1" or out_path != "":
		var f := FileAccess.open(out_path if out_path != "" else ProjectSettings.globalize_path(OUT), FileAccess.WRITE)
		if f != null:
			f.store_string("\n".join(L) + "\n")
			f.close()
