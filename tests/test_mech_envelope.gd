extends TestCase
## MECH ENVELOPE vs COLLIDER. For every chassis (Strider, Bulwark, Wasp) a real mech (MechSpawn.make: MechController +
## its movement collider + MechRig) on a flat floor; the VISIBLE body is measured from the actual posed meshes: every
## vertex of every visible MeshInstance3D under the rig, in the mech's local frame (metres, +Y up from the feet, -Z
## forward), over
##   - every pilot head (MechCatalog.HEAD_ORDER, full size), the default loadout, standing;
##   - every item allowed on each hardpoint (MechCatalog.items_for: one loadout per item, on every hardpoint it fits),
##     guns at rest aim (forward), then swept over the mount's whole aim range (WeaponMount.aim_range: the weapon's own
##     limits cut by the hardpoint's; WeaponPose.apply);
##   - walkers: running forward and strafing (gait, sway, hip twist; sampled every few physics frames);
##   - the Wasp: landed (legs standing) and flying (lifted off on its own fans: legs dangling, the hold, a strafe and a
##     boost), plus forced extremes in flight: both fans swept round their whole tilt ellipse, the hover pose's full bank
##     (HoverPose bank_roll / bank_pitch), legs fully dangling.
## Against the movement collider MechController.apply_chassis builds (the tight fit, jolt+tight 2026-11-29: MechFit's
## walking capsule plus one shell box per rigid part riding its part's node; every CollisionShape3D child of the body,
## read back from the node as posed).
##
## THE GUARD (the tight shell): every RIGID vertex must be inside the collider shapes within TOL, per chassis, in every
## pose above. RIGID = what MechFit puts in the shell: the hull and its fixed parts, the pilot's head (all heads, comb and
## ears included), the Wasp's fans (all tilts and banks), the BACK items (mortar, radiator, ammo bin, repair drone) and
## the Bulwark's hips (no hip twist). And every rigid vertex must lie inside the worst-case envelope the statics give
## (MechCatalog.body_box(id) grown by TOL, and within body_reach(id) + TOL of the up axis): what Missions / Environment /
## bots size the world from. NOT asserted (outside the shell by design, MechFit): the guns on the side / shoulder / belly /
## stub / chin hardpoints (rule 5.4; their protrusion is printed, "barrel" lines, at rest aim and across the aim range),
## the legs and the hips that twist with them (the Strider's; the Wasp's landing legs), reported as "stride / legs" lines,
## the pilot head's flair (comb, ears, wattles, husks, warts, crest: PilotFace.flair_pieces, on springs; the head box is
## fitted to them at rest, the dog's ear tips swing ~0.5 m past it), reported as "flair" lines, and any vertex at or
## under the step height (max_step_up: the walking capsule alone is the body there).
## Also prints the table ("[envelope]" lines): extents, the worst protrusion and which part makes it, and the opening each
## needs (walking; the Wasp at its hold height and at a 3.5 m bay-exit height) with MARGIN against the doors as built.

const TOL := 0.05            ## m a body vertex may sit outside the collider (mesh rounding, a pose sampled mid-frame)
const MARGIN := 0.5          ## m kept clear of the opening's edge per side and over the top (the recommendation)
const EXIT_ALT := 3.5        ## m: the typical feet height a Wasp pilot leaves the bay at
const SEEDS := 12
const WALK_SAMPLE := 4       ## physics frames between walking / flying samples
const AIM_STEPS := 5         ## samples per axis across a gun's yaw and pitch range
const LEG_PARTS := ["thigh_", "shin_", "tarsus_", "hip_", "knee_", "ankle_", "foot_"]
## Optional: a file the BODY point cloud is written to (one "chassis pose kind tag x y z" line per 3 cm point), for
## designing the shapes offline. Set BABAMECH_ENVELOPE_DUMP to a path; unset in normal runs.
const DUMP_ENV := "BABAMECH_ENVELOPE_DUMP"

var _floor: StaticBody3D
var _verts := {}             ## ArrayMesh -> PackedVector3Array (unique vertices)
var results := {}            ## chassis -> {cap, default, full, landed, flying, alt_hold, ...}
var _shapes: Array = []      ## the measured mech's collider: [{shape, xf (mech local), inv}]
var _step := 0.0             ## the measured mech's step height (m above the feet)
var _pose := "stance"        ## the pose class being sampled (stance, walk, strafe, landed, flying, extreme)
var _bad := {}               ## chassis -> {kind -> [worst out, tag, at, pose]}: rigid vertices past the collider
var _env_bad := {}           ## chassis -> [worst out, tag, at, pose]: rigid vertices past the static envelope (body_box / body_reach)
var _flair := {}             ## chassis -> [worst out, tag, at, pose]: the pilot heads' flair past the collider (reported)
var _env_box := AABB()       ## the measured chassis' MechCatalog.body_box
var _env_reach := 0.0        ## and body_reach
var _stride := {}            ## chassis -> [worst out, tag, at, pose]: low walking-leg vertices past it (reported)
var _guns := {}              ## chassis -> {item -> {rest: [out, hp, at], swept: [out, hp, at, yaw, pitch]}}
var _dump: Dictionary = {}   ## key -> line (only with DUMP_ENV)
var _chassis_id := ""


func _init() -> void:
	timeout_sec = 300.0


func setup() -> void:
	_floor = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1200, 1, 1200)
	cs.shape = box
	_floor.add_child(cs)
	_floor.position = Vector3(0, -0.5, 0)
	add_child(_floor)
	var x := -300.0
	for c: String in MechCatalog.CHASSIS_ORDER:
		results[c] = await _chassis(c, Vector3(x, 0, 0))
		x += 300.0
	var doors := _doors()
	_report(doors)
	_write_dump()
	finish()


# --- Collider -----------------------------------------------------------------------------------------------------

## The mech's live collider shapes in its local frame (every enabled CollisionShape3D child, as MechController builds
## them; `all`: the disabled ones too).
func _read_shapes(m: MechController, all: bool = false) -> Array:
	var out := []
	for c in m.get_children():
		var cs := c as CollisionShape3D
		if cs == null or cs.shape == null or (cs.disabled and not all):
			continue
		out.append({"shape": cs.shape, "xf": cs.transform, "inv": cs.transform.affine_inverse()})
	return out


## Signed distance from local point p (the shape's own frame) to `shape` (< 0 inside).
static func _sd(shape: Shape3D, p: Vector3) -> float:
	if shape is CapsuleShape3D:
		var c := shape as CapsuleShape3D
		var half := maxf(c.height * 0.5 - c.radius, 0.0)
		return Vector3(p.x, p.y - clampf(p.y, -half, half), p.z).length() - c.radius
	if shape is CylinderShape3D:
		var c := shape as CylinderShape3D
		var q := Vector2(Vector2(p.x, p.z).length() - c.radius, absf(p.y) - c.height * 0.5)
		return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0)
	if shape is BoxShape3D:
		var q := p.abs() - (shape as BoxShape3D).size * 0.5
		return Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)
	if shape is SphereShape3D:
		return p.length() - (shape as SphereShape3D).radius
	return INF


## Signed distance from mech-local point v to the collider (the union of _shapes).
func _out(v: Vector3) -> float:
	var d := INF
	for s: Dictionary in _shapes:
		d = minf(d, _sd(s["shape"], (s["inv"] as Transform3D) * v))
	return d


# --- Measuring --------------------------------------------------------------------------------------------------

## An empty envelope.
static func _env() -> Dictionary:
	return {"lo": Vector3(INF, INF, INF), "hi": Vector3(-INF, -INF, -INF), "lo_n": ["", "", ""], "hi_n": ["", "", ""],
		"plan_r": 0.0, "plan_n": "", "out": -INF, "out_n": "", "out_at": Vector3.ZERO,
		"body_top": -INF, "body_top_n": "", "hull_top": -INF, "hull_top_n": "",
		"body_lo": Vector3(INF, INF, INF), "body_hi": Vector3(-INF, -INF, -INF)}


## Merge envelope b into a.
static func _merge(a: Dictionary, b: Dictionary) -> void:
	for i in 3:
		if b["lo"][i] < a["lo"][i]:
			a["lo"][i] = b["lo"][i]
			a["lo_n"][i] = b["lo_n"][i]
		if b["hi"][i] > a["hi"][i]:
			a["hi"][i] = b["hi"][i]
			a["hi_n"][i] = b["hi_n"][i]
		a["body_lo"][i] = minf(a["body_lo"][i], b["body_lo"][i])
		a["body_hi"][i] = maxf(a["body_hi"][i], b["body_hi"][i])
	if b["plan_r"] > a["plan_r"]:
		a["plan_r"] = b["plan_r"]
		a["plan_n"] = b["plan_n"]
	if b["out"] > a["out"]:
		a["out"] = b["out"]
		a["out_n"] = b["out_n"]
		a["out_at"] = b["out_at"]
	if b["body_top"] > a["body_top"]:
		a["body_top"] = b["body_top"]
		a["body_top_n"] = b["body_top_n"]
	if b["hull_top"] > a["hull_top"]:
		a["hull_top"] = b["hull_top"]
		a["hull_top_n"] = b["hull_top_n"]


func _unique(mesh: Mesh) -> PackedVector3Array:
	if _verts.has(mesh):
		return _verts[mesh]
	var seen := {}
	var out := PackedVector3Array()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for v in vs:
			var k := Vector3i((v * 1000.0).round())
			if not seen.has(k):
				seen[k] = true
				out.append(v)
	_verts[mesh] = out
	return out


## What a mesh under the rig is: "gun" (a weapon on a side / shoulder / belly / stub / chin hardpoint: turns with the aim,
## not body), "back" (a back-mount item: fixed to the hull), "head" (the pilot, under Cockpit), "leg", "fan" or "hull".
## Also the gun's item id and hardpoint (for the barrel table).
static func _kind(mi: MeshInstance3D, rig: Node) -> Dictionary:
	var out := {"kind": "hull", "item": "", "hp": ""}
	var n: Node = mi
	var names: Array[String] = []
	while n != null and n != rig:
		names.append(str(n.name))
		n = n.get_parent()
	for nm in names:
		if nm.begins_with("HP_") and out["hp"] == "":
			out["hp"] = nm.substr(3)
	for nm in names:
		if nm.begins_with("Weapon_"):
			var id := nm.substr(7)
			out["item"] = id
			out["kind"] = "back" if "back" in (MechCatalog.weapon(id).get("mounts", []) as Array) else "gun"
			return out
	for nm in names:
		if nm == "Cockpit":
			out["kind"] = "head"
			return out
	for nm in names:
		if nm.begins_with("fan_") or nm.begins_with("rotor_"):
			out["kind"] = "fan"
			return out
		for lp: String in LEG_PARTS:
			if nm.begins_with(lp):
				out["kind"] = "leg"
				return out
	return out


## The visible body of mech m now, in its local frame: the extents (everything), the body vertices against the collider
## (the guard), and the guns' protrusion (into `guns` when given: item -> [out, hp, at]).
func _measure(m: MechController, guns: Variant = null) -> Dictionary:
	var e := _env()
	_shapes = _read_shapes(m)   # the live shapes now (the shell boxes ride the pose)
	var rig := MechSpawn.rig_of(m)
	var inv := m.global_transform.affine_inverse()
	var dumping := not OS.get_environment(DUMP_ENV).is_empty()
	var walking := _pose == "walk" or _pose == "strafe"
	var flair := {}   # the pilot head's flair pieces (comb, ears, wattles, husks, warts, crest: on springs, not rigid)
	for h in rig.model.find_children("*", "PilotHead", true, false):
		if (h as PilotHead).face != null:
			for fp: String in (h as PilotHead).face.flair_pieces:
				flair[fp] = true
	for n in rig.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var xf := inv * mi.global_transform
		var tag := "%s/%s" % [mi.get_parent().name, mi.name]
		var k := _kind(mi, rig)
		var kind: String = k["kind"]
		var grp := str(MechFit.classify(str(rig.model.get_path_to(mi)))["group"])
		if grp == "leg" or (grp == "hip" and not MechFit.hips_in_shell(_chassis_id)):
			kind = "leg"   # outside the shell by design (legs, twisting hips, the Wasp's landing legs)
		elif kind == "leg":
			kind = "hull"   # MechFit puts it in the shell (the Bulwark's rigid hips)
		if kind == "head":
			var up_n: Node = mi
			while up_n != null and up_n != rig.model:
				if flair.has(str(up_n.name)):
					kind = "flair"   # swings on its spring past the head's box (the dog's ears): reported, not asserted
					break
				up_n = up_n.get_parent()
		for v0 in _unique(mi.mesh):
			var v := xf * v0
			for i in 3:
				if v[i] < e["lo"][i]:
					e["lo"][i] = v[i]
					e["lo_n"][i] = tag
				if v[i] > e["hi"][i]:
					e["hi"][i] = v[i]
					e["hi_n"][i] = tag
			var pr := Vector2(v.x, v.z).length()
			if pr > e["plan_r"]:
				e["plan_r"] = pr
				e["plan_n"] = tag
			var d := _out(v)
			if d > e["out"]:
				e["out"] = d
				e["out_n"] = tag
				e["out_at"] = v
			if kind != "head" and v.y > e["body_top"]:
				e["body_top"] = v.y
				e["body_top_n"] = tag
			if kind != "head" and kind != "gun" and kind != "back" and v.y > e["hull_top"]:
				e["hull_top"] = v.y
				e["hull_top_n"] = tag
			if kind == "gun":
				if guns != null:
					var it: String = k["item"]
					var g: Dictionary = guns
					if not g.has(it) or d > float(g[it][0]):
						g[it] = [d, k["hp"], v]
				continue
			for i in 3:
				e["body_lo"][i] = minf(e["body_lo"][i], v[i])
				e["body_hi"][i] = maxf(e["body_hi"][i], v[i])
			if dumping:
				var key := "%s|%s|%s|%s" % [_pose, kind, tag, Vector3i((v * 33.3).round())]
				if not _dump.has(key):
					_dump[key] = "%s %s %s %s %.3f %.3f %.3f" % [_chassis_id, _pose, kind, tag.replace(" ", "_"), v.x, v.y, v.z]
			if kind == "flair":
				var fl: Array = _flair[_chassis_id]
				if d > float(fl[0]):
					_flair[_chassis_id] = [d, tag, v, _pose]
				continue
			if kind == "leg" or v.y <= _step:
				var s: Array = _stride[_chassis_id]
				if d > float(s[0]):
					_stride[_chassis_id] = [d, tag, v, _pose]
				continue
			var bad: Dictionary = _bad[_chassis_id]
			if not bad.has(kind) or d > float(bad[kind][0]):
				bad[kind] = [d, tag, v, _pose]
			# The static envelope (MechCatalog.body_box / body_reach): how far past it this vertex is.
			var q := Vector3(maxf(_env_box.position.x - v.x, v.x - _env_box.end.x), maxf(_env_box.position.y - v.y,
				v.y - _env_box.end.y), maxf(_env_box.position.z - v.z, v.z - _env_box.end.z))
			var past := maxf(maxf(q.x, maxf(q.y, q.z)), Vector2(v.x, v.z).length() - _env_reach)
			var eb: Array = _env_bad[_chassis_id]
			if past > float(eb[0]):
				_env_bad[_chassis_id] = [past, tag, v, _pose]
	return e


func _cap(m: MechController) -> Vector2:
	var c := (m.get_node("Shape") as CollisionShape3D).shape as CapsuleShape3D
	return Vector2(c.radius, c.height)


func _physics(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _configure(m: MechController, head: String, chassis: String, lo: Dictionary) -> void:
	var rig := MechSpawn.rig_of(m)
	rig.model.configure(head, chassis, lo)
	rig.sync_chassis()
	await _physics(3)


## Sweep every gun on the mech over its mount's aim range (AIM_STEPS x AIM_STEPS, the corners included), measuring the
## guns' protrusion into `swept` (item -> [out, hp, at, yaw, pitch]); back to rest aim after.
func _sweep_guns(m: MechController, c: String, lo: Dictionary, swept: Dictionary) -> void:
	var model := MechSpawn.rig_of(m).model
	var mounts := []
	for hp: String in lo:
		var it := str(lo[hp])
		if it == "" or "back" in (MechCatalog.weapon(it).get("mounts", []) as Array):
			continue
		var node := model.find_child("HP_" + hp, true, false) as Node3D
		if node == null:
			continue
		var wm := WeaponMount.new()
		wm.setup(it, hp, "env", 0, MechCatalog.weapon(it))
		wm.set_hardpoint_range(WeaponMount.hardpoint_range(c, hp))
		mounts.append([node, it, wm.aim_range()])
	if mounts.is_empty():
		return
	for a in AIM_STEPS:
		for b in AIM_STEPS:
			var fa := float(a) / float(AIM_STEPS - 1)
			var fb := float(b) / float(AIM_STEPS - 1)
			for mt: Array in mounts:
				var r: Vector4 = mt[2]
				WeaponPose.apply(mt[0], mt[1], lerpf(r.x, r.y, fa), lerpf(-r.z, r.w, fb))
			var g := {}
			_measure(m, g)
			for it: String in g:
				var cur: Array = g[it]
				if not swept.has(it) or float(cur[0]) > float(swept[it][0]):
					var yp := Vector2.ZERO
					for mt: Array in mounts:
						if mt[1] == it:
							var r: Vector4 = mt[2]
							yp = Vector2(lerpf(r.x, r.y, fa), lerpf(-r.z, r.w, fb))
					swept[it] = [cur[0], cur[1], cur[2], yp.x, yp.y]
	for mt: Array in mounts:
		WeaponPose.reset(mt[0], mt[1])


func _chassis(c: String, at: Vector3) -> Dictionary:
	_chassis_id = c
	_bad[c] = {}
	_env_bad[c] = [-INF, "", Vector3.ZERO, ""]
	_flair[c] = [-INF, "", Vector3.ZERO, ""]
	_env_box = MechCatalog.body_box(c)
	_env_reach = MechCatalog.body_reach(c)
	_stride[c] = [-INF, "", Vector3.ZERO, ""]
	_guns[c] = {"rest": {}, "swept": {}}
	var m := MechSpawn.make("chicken", c, {}, 0)
	add_child(m)
	m.global_position = at
	await frames(2)
	_shapes = _read_shapes(m, true)
	var n_all := _shapes.size()
	var hover := m.hover_mode
	_step = -INF if hover else m.max_step_up   # a hover body has no step: every vertex counts
	var cap := _cap(m)
	var def_lo := MechCatalog.sanitize_loadout(c, {})
	var fit := MechFit.shell(c, "chicken", def_lo)
	near(cap.x, (fit["capsule"] as Vector2).x, 1e-4, "%s: the capsule's radius is MechFit's" % c)
	near(cap.y, (fit["capsule"] as Vector2).y, 1e-4, "%s: the capsule's height is MechFit's" % c)
	near(cap.x, MechCatalog.walk_capsule(c).x, 1e-4, "%s: and MechCatalog.walk_capsule's" % c)
	eq(n_all, 1 + (fit["pieces"] as Array).size(), "%s: the collider is the capsule plus one shell box per rigid part" % c)
	var eb := _env_box.grow(1e-3)
	check(eb.encloses(m.body_box()), "%s: body_box() %s inside MechCatalog.body_box %s" % [c, str(m.body_box()), str(_env_box)])
	check(m.body_top() <= _env_box.end.y + 1e-3, "%s: body_top() %.2f under the static top %.2f" % [c, m.body_top(), _env_box.end.y])
	check(m.body_half_width() <= maxf(-_env_box.position.x, _env_box.end.x) + 1e-3, "%s: body_half_width() %.2f inside the static box" % [
		c, m.body_half_width()])
	check(m.body_reach() <= _env_reach + 1e-3, "%s: body_reach() %.2f within MechCatalog.body_reach %.2f" % [c, m.body_reach(), _env_reach])
	if hover:
		m.set_landed(true)
	await _physics(40)
	var out := {"cap": cap, "hover": hover, "box": m.body_box(), "step": maxf(_step, 0.0)}
	_pose = "landed" if hover else "stance"
	# Default: chicken head, default loadout, standing / landed.
	var default := _measure(m)
	out["default"] = default
	var full := _env()
	_merge(full, default)
	# Every head.
	for hd: String in MechCatalog.HEAD_ORDER:
		await _configure(m, hd, c, def_lo)
		_merge(full, _measure(m))
	# Every item on every hardpoint it fits (dog head: the widest ears), at rest aim, then swept over the aim range.
	var hps: Array = MechCatalog.chassis(c)["hardpoints"]
	var items := {}
	for hp: Dictionary in hps:
		for it: String in MechCatalog.items_for(hp):
			items[it] = true
	var item_env := {}
	for it: String in items:
		var lo := {}
		for hp: Dictionary in hps:
			lo[str(hp["id"])] = it if MechCatalog.fits(hp, it) else ""
		await _configure(m, "dog", c, lo)
		var e := _measure(m, _guns[c]["rest"])
		item_env[it] = e
		_merge(full, e)
		_sweep_guns(m, c, lo, _guns[c]["swept"])
	out["items"] = item_env
	await _configure(m, "chicken", c, def_lo)
	if not hover:
		var walk := _env()
		var strafe := _env()
		for mode: Array in [[Vector2(0, 1), false, walk, "walk"], [Vector2(0, 1), true, walk, "walk"],
				[Vector2(1, 0), false, strafe, "strafe"], [Vector2(-1, 0), true, strafe, "strafe"]]:
			m.move_input = mode[0]
			m.running = mode[1]
			_pose = mode[3]
			for k in 30:
				await _physics(WALK_SAMPLE)
				_merge(mode[2], _measure(m))
		m.move_input = Vector2.ZERO
		m.running = false
		_pose = "stance"
		await _physics(60)
		out["walk"] = walk
		out["strafe"] = strafe
		# Straight through a door: every head, every item, standing, walking / running forward.
		var straight := _env()
		_merge(straight, full)
		_merge(straight, walk)
		out["straight"] = straight
		_merge(full, walk)
		_merge(full, strafe)
	else:
		out["landed"] = _measure(m)
		var fly := _env()
		_pose = "flying"
		m.climb_input = 1.0
		await _physics(45)
		m.climb_input = 0.0
		var alts: Array[float] = []
		for k in 40:
			await _physics(WALK_SAMPLE)
			alts.append(m.altitude())
			_merge(fly, _measure(m))
		out["alt_hold"] = alts[-1]
		out["grounded_after_hold"] = m.grounded()
		for mode: Array in [[Vector2(1, 0), false], [Vector2(0, 1), true], [Vector2(-1, 1), true]]:
			m.move_input = mode[0]
			m.running = mode[1]
			for k in 25:
				await _physics(WALK_SAMPLE)
				_merge(fly, _measure(m))
		m.move_input = Vector2.ZERO
		m.running = false
		# Forced extremes (set after a physics frame, measured before the next: HoverPose would re-pose them).
		_pose = "extreme"
		var model := MechSpawn.rig_of(m).model
		var hp := MechSpawn.rig_of(m).hover_pose
		for hd: String in MechCatalog.HEAD_ORDER:
			await _configure(m, hd, c, def_lo)
			await _physics(60)   # the new head's springs (ears, comb) settle from their build pose before the forced poses
			for a in 16:
				var dir := Vector2.from_angle(TAU * a / 16.0) * 10.0
				model.set_legs_pose(0.0)
				model.set_fan_tilt(dir, 0)
				for b: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2.ZERO]:
					model.set_bank(hp.bank_roll * b.x, hp.bank_pitch * b.y)
					m.pose_shell()   # the shell boxes ride the forced pose (as MechRig does after its own)
					_merge(fly, _measure(m))
			await _physics(1)
		out["flying"] = fly
		_merge(full, fly)
		# Landed with every head (the soles on the floor).
		_pose = "landed"
		m.climb_input = -1.0
		await _physics(150)
		m.climb_input = 0.0
		m.set_landed(true)
		await _physics(30)
		var landed: Dictionary = out["landed"]
		for hd: String in MechCatalog.HEAD_ORDER:
			await _configure(m, hd, c, def_lo)
			_merge(landed, _measure(m))
		_merge(full, landed)
	out["full"] = full
	m.queue_free()
	await frames(2)
	return out


# --- Doors -------------------------------------------------------------------------------------------------------

## The openings crew mechs pass through, from SEEDS section plans: {class: {w (min clear width), h (min height), n}}.
func _doors() -> Dictionary:
	var out := {}
	for seed_ in range(1, SEEDS + 1):
		var sec := SectionPlan.make({"seed": seed_})
		for k in sec.deck_count:
			var plan := CityPlan.for_deck(sec, k)
			for w: Dictionary in plan.boundary():
				for g: Dictionary in w["gates"]:
					var kind := str(g["kind"])
					var role := str(g.get("role", ""))
					var cls := "tram door" if kind == "tram_door" else (
						"road door (%s)" % role if role != "" else ("collapsed" if kind == "collapsed" else "wave bay gate"))
					if cls == "collapsed":
						continue
					var cw := 2.0 * CityWalls.clear_half(g)
					var gh := float(g["h"])
					if not out.has(cls):
						out[cls] = {"w": INF, "h": INF, "w_max": 0.0, "n": 0}
					var d: Dictionary = out[cls]
					d["w"] = minf(d["w"], cw)
					d["w_max"] = maxf(d["w_max"], cw)
					d["h"] = minf(d["h"], gh)
					d["n"] = int(d["n"]) + 1
	out["lift car doorway"] = {"w": MissionLiftDoor.W, "h": MissionLiftDoor.H, "w_max": MissionLiftDoor.W, "n": 0,
		"inside_h": MissionLiftDoor.CAR_H - MissionLiftDoor.LIGHT_DROP}
	out["gate bay interior"] = {"w": MissionGateDoor.BAY_MIN_W, "h": MissionGateDoor.BAY_H - MissionGateDoor.LIGHT_DROP,
		"w_max": MissionGateDoor.BAY_MIN_W, "n": 0}
	return out


# --- Report ------------------------------------------------------------------------------------------------------

static func _v(v: Vector3) -> String:
	return "(%.2f, %.2f, %.2f)" % [v.x, v.y, v.z]


func _line(tag: String, e: Dictionary) -> void:
	var lo: Vector3 = e["lo"]
	var hi: Vector3 = e["hi"]
	print("[envelope]   %-27s x %.2f..%.2f (%.2f wide)  y %.2f..%.2f  z %.2f..%.2f (%.2f deep)  plan r %.2f [%s]" % [
		tag, lo.x, hi.x, hi.x - lo.x, lo.y, hi.y, lo.z, hi.z, hi.z - lo.z, e["plan_r"], e["plan_n"]])
	print("[envelope]   %-27s top %s | left %s | right %s | front %s | back %s | bottom %s" % ["", e["hi_n"][1],
		e["lo_n"][0], e["hi_n"][0], e["lo_n"][2], e["hi_n"][2], e["lo_n"][1]])
	print("[envelope]   %-27s past the collider (guns included): worst %.2f m [%s at %s]; body only x %.2f..%.2f y %.2f..%.2f z %.2f..%.2f" % [
		"", e["out"], e["out_n"], _v(e["out_at"]), e["body_lo"].x, e["body_hi"].x, e["body_lo"].y, e["body_hi"].y,
		e["body_lo"].z, e["body_hi"].z])


## The opening needed for the collider box `box` and body envelope e (centred: twice the larger side) at feet height `alt`.
static func _need(e: Dictionary, box: AABB, alt: float) -> Vector2:
	var half := maxf(maxf(-float(e["body_lo"].x), float(e["body_hi"].x)), maxf(-box.position.x, box.end.x))
	var top := maxf(float(e["body_hi"].y), box.end.y) + alt
	return Vector2(2.0 * (half + MARGIN), top + MARGIN)


func _report(doors: Dictionary) -> void:
	print("[envelope] margin %.1f m per side and over the top; visible body from posed meshes, local frame (feet = 0, -Z forward); guard tolerance %.2f m" % [MARGIN, TOL])
	var needs := {}
	for c: String in results:
		var r: Dictionary = results[c]
		var cap: Vector2 = r["cap"]
		var box: AABB = r["box"]
		var sb := MechCatalog.body_box(c)
		print("[envelope] %s: capsule r %.2f h %.2f; collider box standing x %.2f..%.2f y %.2f..%.2f z %.2f..%.2f; static body_box x %.2f..%.2f y %.2f..%.2f z %.2f..%.2f, body_reach %.2f m; step %.2f m" % [
			c, cap.x, cap.y, box.position.x, box.end.x, box.position.y, box.end.y, box.position.z, box.end.z,
			sb.position.x, sb.end.x, sb.position.y, sb.end.y, sb.position.z, sb.end.z, MechCatalog.body_reach(c), r["step"]])
		_line("default, standing", r["default"])
		if r.has("walk"):
			_line("walk / run forward", r["walk"])
			_line("strafe", r["strafe"])
			_line("straight (heads+items+walk)", r["straight"])
		if r.has("landed"):
			_line("landed (all heads)", r["landed"])
			_line("flying (all poses)", r["flying"])
			print("[envelope]   hold altitude after lift-off %.2f m (catalog hover_height %.1f), grounded %s" % [
				r["alt_hold"], float(MechCatalog.movement(c)["hover_height"]), str(r["grounded_after_hold"])])
		_line("full envelope", r["full"])
		print("[envelope]   top without the pilot's head: %.2f m [%s]; without head or items (hull): %.2f m [%s]; with everything %.2f m (default chicken %.2f m)" % [
			r["full"]["body_top"], r["full"]["body_top_n"], r["full"]["hull_top"], r["full"]["hull_top_n"], r["full"]["hi"].y, r["default"]["hi"].y])
		# The guard: body vertices past the collider, worst per kind.
		var bad: Dictionary = _bad[c]
		for kind: String in ["hull", "head", "back", "fan"]:
			if bad.has(kind):
				var b: Array = bad[kind]
				print("[envelope]   rigid %-5s worst %+.3f m past the collider [%s at %s, %s]" % [kind, b[0], b[1], _v(b[2]), b[3]])
		var ev: Array = _env_bad[c]
		print("[envelope]   rigid worst %+.3f m past the static envelope (body_box / body_reach) [%s at %s, %s]" % [ev[0], ev[1], _v(ev[2]), ev[3]])
		var fl: Array = _flair[c]
		if str(fl[1]) != "":
			print("[envelope]   flair (the pilot head's comb / ears / wattles on springs: fitted at rest, reported): worst %+.3f m past the collider [%s at %s, %s]" % [
				fl[0], fl[1], _v(fl[2]), fl[3]])
		var st: Array = _stride[c]
		if str(st[1]) != "":
			print("[envelope]   stride / legs (legs and twisting hips: outside the shell by design; anything under the step height %.2f m): worst %+.3f m past the collider [%s at %s, %s] (reported)" % [
				r["step"], st[0], st[1], _v(st[2]), st[3]])
		# Barrels (rule 5.4: at most 0.5 m past the collider).
		var rest: Dictionary = _guns[c]["rest"]
		var swept: Dictionary = _guns[c]["swept"]
		for it: String in rest:
			var a: Array = rest[it]
			var s: Array = swept.get(it, a + [0.0, 0.0])
			print("[envelope]   barrel %-10s rest %.2f m past [%s at %s]; across the aim range %.2f m [%s at %s, yaw %+.0f pitch %+.0f]" % [
				it, a[0], a[1], _v(a[2]), s[0], s[1], _v(s[2]), s[3], s[4]])
		var nd := {}
		if r["hover"]:
			nd["landed"] = _need(r["landed"], box, 0.0)
			var hold := float(MechCatalog.movement(c)["hover_height"])
			nd["hold %.1f m" % hold] = _need(r["flying"], box, hold)
			nd["exit %.1f m" % EXIT_ALT] = _need(r["flying"], box, EXIT_ALT)
		else:
			nd["walking"] = _need(r["straight"], box, 0.0)
			nd["strafing"] = _need(r["full"], box, 0.0)
		needs[c] = nd
		for k: String in nd:
			print("[envelope]   needs (%s): %.2f m wide x %.2f m tall" % [k, nd[k].x, nd[k].y])
	print("[envelope] doors as built (%d seeds; clear width min..max x height):" % SEEDS)
	for cls: String in doors:
		var d: Dictionary = doors[cls]
		print("[envelope]   %-20s %.2f..%.2f x %.2f m%s" % [cls, d["w"], d["w_max"], d["h"],
			("  (%d gates)" % int(d["n"])) if int(d["n"]) > 0 else ""])
	print("[envelope] fits (W x H margin left after the %.1f m margins; - = does not fit):" % MARGIN)
	for c: String in needs:
		for k: String in needs[c]:
			var n: Vector2 = needs[c][k]
			var row := ""
			for cls: String in doors:
				var d: Dictionary = doors[cls]
				var dw := float(d["w"]) - n.x
				var dh := float(d["h"]) - n.y
				row += "  %s: %s" % [cls, ("%+.1f x %+.1f" % [dw, dh]) if dw >= 0.0 and dh >= 0.0 else ("NO (%+.1f x %+.1f)" % [dw, dh])]
			print("[envelope]   %-8s %-10s%s" % [c, k, row])
	# The guard and sanity.
	for c: String in results:
		var f: Dictionary = results[c]["full"]
		var cap: Vector2 = results[c]["cap"]
		var bad: Dictionary = _bad[c]
		for kind: String in bad:
			var b: Array = bad[kind]
			check(float(b[0]) <= TOL, "%s: every %s vertex is inside the collider (worst %+.3f m, %s at %s, %s)" % [
				c, kind, b[0], b[1], _v(b[2]), b[3]])
		var ev: Array = _env_bad[c]
		check(float(ev[0]) <= TOL, "%s: every rigid vertex is inside MechCatalog.body_box / body_reach (worst %+.3f m, %s at %s, %s)" % [
			c, ev[0], ev[1], _v(ev[2]), ev[3]])
		check(float(f["hi"].y) > 4.0 and float(f["hi"].y) < 14.0, "%s: the body's top is sane (%.2f m)" % [c, f["hi"].y])
		check(float(f["hi"].x - f["lo"].x) > 3.0 and float(f["hi"].x - f["lo"].x) < 14.0, "%s: the body's width is sane (%.2f m)" % [c, f["hi"].x - f["lo"].x])
		check(float(f["lo"].y) > -1.0, "%s: nothing hangs a metre under the feet (%.2f m)" % [c, f["lo"].y])
		check(cap.x > 0.5 and cap.y > 2.0 * cap.x - 1e-3, "%s: a real capsule (MechFit's: the Wasp's on its landing legs r 0.79)" % c)


func _write_dump() -> void:
	var path := OS.get_environment(DUMP_ENV)
	if path.is_empty():
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("[envelope] cannot write the dump to %s" % path)
		return
	for k: String in _dump:
		f.store_line(str(_dump[k]))
	f.close()
	print("[envelope] dumped %d body points to %s" % [_dump.size(), path])
