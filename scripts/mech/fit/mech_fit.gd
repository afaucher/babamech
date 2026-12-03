class_name MechFit
extends RefCounted
## THE MECHS' COLLIDERS AND HITBOXES (the tight fit; user 2026-11-29 "Lets do jolt+tight", shipped as the only path with
## the Jolt physics engine; docs/design/chassis-concepts/build/hitboxes/fit_report.md). Pure geometry, derived from the art
## meshes alone (the same on every machine, nothing streamed). Three roles:
##   MOVEMENT  one walking capsule at the feet (stepping, floor snap, slopes), its radius fitted to the lower body: the
##             hips (pelvis, hip sockets) and the legs standing (capsule_fit).
##   SHELL     what keeps the body out of the world: one oriented box per RIGID part (hull, nose, hatch, pods, back plate,
##             fins, struts, mounts, the pilot's head, the fans, fixed back items), the part's extent along its own
##             frame's axes + SHELL_PAD, fitted to the part's own vertices (MechController makes each a BoxShape3D). Each
##             piece RIDES its part's node: MechController re-poses it every physics step from the rig (the walking body's
##             lean / sway / bob, the Wasp's bank and fan tilt, the head), so no pose allowance is needed. Legs, hips (where
##             they twist) and barrels stay OUTSIDE the shell (they may pass through things). MechController builds it
##             (shell()); envelope() is the worst case over heads, back items and poses (MechCatalog.body_box / body_reach).
##   HITBOXES  one tight shape per part, in the part's own node frame so it follows the rig (walk cycle, Wasp legs, fan
##             tilt, bank, head bob, gun aim): a capsule for every leg segment and every barrel, a 26-DOP for the hull
##             parts, pods, mounts, fans, head and back items (hit_parts()). PlayerTarget poses them from its model.
## Shapes are Dictionaries: {"k": "cap", "a", "b", "r"} (capsule a..b, radius r), {"k": "sph", "c", "r"}, {"k": "poly",
## "n": unit normals, "d": offsets (inside: n.p <= d), "c": a point inside} (a box is a 6-plane poly). shape_* below test,
## move and measure them.

const SHELL_PAD := 0.12      ## m every shell piece stands off its part's extent (pose sampling, mesh rounding)
const HEAD_WIDEN := 0.09     ## the pilot head's box holds the skull widened by this share (half of PilotNeck's squash clamp
                             ## 0.3 x the widest PilotFace.squash_width 0.6: a bob squashes it wider and lower) ...
const HEAD_TALL := 0.08      ## ... and stretched this much taller (half the clamp's other end, -0.15: narrower, taller);
                             ## the clamps themselves (a hard landing's frame or two) would add ~0.5 m of reach
const HIT_PAD := 0.03        ## m every hit shape stands off its part (no zero-thickness plate)
const FINE_DIRS := 160       ## directions (plus the 26) a part's vertices are reduced along: the reduced set has the
                             ## exact extreme of every one, so a 26-DOP or a support query over it is the full mesh's
const LOWER_COVER := 0.95    ## the walking capsule's radius holds this share of the standing lower body's vertices
const SOLE_BAND := 0.35      ## m: lower-body vertices under this (soles, toes on the floor) do not size the capsule

static var _d26 := PackedVector3Array()
static var _dfine := PackedVector3Array()
static var _mesh_pts := {}   ## Mesh -> PackedVector3Array: its reduced points (mesh-local)
static var _shell_cache := {}  ## key -> shell() result
static var _env_cache := {}    ## chassis -> envelope() result


# --- Directions -------------------------------------------------------------------------------------------------

## The 26 axis, edge and corner directions (unit).
static func dirs26() -> PackedVector3Array:
	if _d26.is_empty():
		for x in [-1, 0, 1]:
			for y in [-1, 0, 1]:
				for z in [-1, 0, 1]:
					if x != 0 or y != 0 or z != 0:
						_d26.append(Vector3(x, y, z).normalized())
	return _d26


## The shell pieces' directions: the 6 axes (a box: the cheapest shape for the physics engine; a corner-cut 26-DOP was
## measured ~25x the cost pushing into a corner, fit_report.md "Price quote").
static func shell_dirs() -> PackedVector3Array:
	return PackedVector3Array([Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD])


## FINE_DIRS fibonacci directions plus the 26 (the reduction and the part hull's directions).
static func fine_dirs() -> PackedVector3Array:
	if _dfine.is_empty():
		_dfine = dirs26().duplicate()
		var ga := PI * (3.0 - sqrt(5.0))
		for i in FINE_DIRS:
			var y := 1.0 - (float(i) + 0.5) / float(FINE_DIRS) * 2.0
			var r := sqrt(maxf(1.0 - y * y, 0.0))
			_dfine.append(Vector3(cos(ga * i) * r, y, sin(ga * i) * r))
	return _dfine


## The points of `pts` that are the farthest along some direction of `dirs` (unique): every support query along those
## directions is the same on the result as on `pts`.
static func reduce(pts: PackedVector3Array, dirs: PackedVector3Array) -> PackedVector3Array:
	if pts.size() <= 8:
		return pts
	var best := PackedFloat64Array()
	var idx := PackedInt32Array()
	best.resize(dirs.size())
	idx.resize(dirs.size())
	best.fill(-INF)
	for i in pts.size():
		var p := pts[i]
		for j in dirs.size():
			var v := dirs[j].dot(p)
			if v > best[j]:
				best[j] = v
				idx[j] = i
	var seen := {}
	var out := PackedVector3Array()
	for j in idx.size():
		if not seen.has(idx[j]):
			seen[idx[j]] = true
			out.append(pts[idx[j]])
	return out


## A mesh's reduced points (its own frame; cached per mesh resource): its convex hull's vertices reduced along fine_dirs.
static func mesh_points(mesh: Mesh) -> PackedVector3Array:
	if _mesh_pts.has(mesh):
		return _mesh_pts[mesh]
	var raw := PackedVector3Array()
	var sh := mesh.create_convex_shape(true, false) if mesh.get_surface_count() > 0 else null
	if sh != null and sh.points.size() >= 4:
		raw = sh.points
	else:
		for s in mesh.get_surface_count():
			raw.append_array(mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	var out := reduce(raw, fine_dirs())
	_mesh_pts[mesh] = out
	return out


# --- Parts --------------------------------------------------------------------------------------------------------

## What a model mesh is, from its path under the MechModel: {comp (the damage component its hits go to), group, key}.
## group: "shell" (a rigid part: in the body shell, a 26-DOP hitbox), "hip" (pelvis, hip sockets: the walking capsule's,
## a 26-DOP hitbox), "leg" (a leg segment or foot, the Wasp's landing legs: outside the shell, a capsule hitbox) or
## "barrel" (a gun on a side / shoulder / belly / stub / chin hardpoint: outside the shell, a capsule hitbox). Meshes with
## the same key make one part (a fan with its rotor, a weapon); every other mesh is a part of its own. `shell`: the
## shell piece the part joins (the pilot head's meshes make one piece, riding their common node, the skull; else its own
## key).
static func classify(path: String) -> Dictionary:
	var c := _classify(path)
	c["shell"] = "head" if str(c["comp"]) == "head" else str(c["key"])
	return c


static func _classify(path: String) -> Dictionary:
	var segs := path.split("/")
	if path.begins_with("Body/Chassis/Cockpit"):
		return {"comp": "head", "group": "shell", "key": path}
	if path.begins_with("Body/Chassis/HP_"):
		var hp := segs[2].substr(3)
		if segs.size() > 3 and segs[3].begins_with("Weapon_"):
			var w := segs[3].substr(7)
			var back := "back" in (MechCatalog.weapon(w).get("mounts", []) as Array)
			return {"comp": hp, "group": "shell" if back else "barrel", "key": "/".join(segs.slice(0, 4))}
		return {"comp": hp, "group": "shell", "key": path}
	if path.begins_with("Body/Chassis/fan_"):
		return {"comp": "leg_" + segs[2].substr(4, 1), "group": "shell", "key": "/".join(segs.slice(0, 3))}
	if path.begins_with("Body/Chassis/hip_"):   # the Wasp's landing legs: the hull's component (PlayerTarget), no shell
		return {"comp": "torso", "group": "leg", "key": path}
	if path.begins_with("Body/Chassis/socket_") or path.begins_with("Body/socket_") or path.begins_with("Body/Chassis/Pelvis"):
		return {"comp": "torso", "group": "hip", "key": path}
	if path.begins_with("Body/"):
		return {"comp": "torso", "group": "shell", "key": path}
	return {"comp": "leg_l" if segs[0].ends_with("_l") else "leg_r", "group": "leg", "key": path}


## The parts of a model (its visible meshes grouped by classify's key): [{comp, group, key, frame: the Node3D the part
## rides (the meshes' deepest common ancestor), meshes: [MeshInstance3D], local: its reduced points in the frame's
## space}], in tree order. Works on a model in or out of the tree.
static func parts(model: MechModel) -> Array:
	var by_key := {}
	var order: Array[String] = []
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not _visible(mi, model):
			continue
		var path := str(model.get_path_to(mi))
		var c := classify(path)
		var k: String = c["key"]
		if not by_key.has(k):
			by_key[k] = {"comp": c["comp"], "group": c["group"], "key": k, "shell": c["shell"], "meshes": [], "paths": []}
			order.append(k)
		(by_key[k]["meshes"] as Array).append(mi)
		(by_key[k]["paths"] as Array).append(path)
	var out := []
	for k in order:
		var p: Dictionary = by_key[k]
		var frame_path := _common_prefix(p["paths"] as Array)
		var frame := model.get_node(frame_path) as Node3D
		p["frame"] = frame
		var pts := PackedVector3Array()
		for mi: MeshInstance3D in p["meshes"]:
			var xf := rel(mi, frame)
			for v in mesh_points(mi.mesh):
				pts.append(xf * v)
		p["local"] = reduce(pts, fine_dirs())
		p.erase("paths")
		out.append(p)
	return out


static func _visible(n: Node3D, stop: Node) -> bool:
	var x: Node = n
	while x != null and x != stop:
		if x is Node3D and not (x as Node3D).visible:
			return false
		x = x.get_parent()
	return true


static func _common_prefix(paths: Array) -> String:
	var a: PackedStringArray = str(paths[0]).split("/")
	var n := a.size()
	for p: Variant in paths:
		var b := str(p).split("/")
		var k := 0
		while k < mini(n, b.size()) and a[k] == b[k]:
			k += 1
		n = k
	if paths.size() > 1 and n == a.size():
		n -= 1
	return "/".join(a.slice(0, maxi(n, 1)))


## `node`'s transform in `ancestor`'s space (walking the parents; works out of the tree). Identity for the ancestor.
static func rel(node: Node, ancestor: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null and n != ancestor:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


# --- Fitting ----------------------------------------------------------------------------------------------------

## A k-DOP: the extent of `pts` along every direction of `dirs`, + pad: {"k": "poly", n, d, c}.
static func kdop(pts: PackedVector3Array, dirs: PackedVector3Array, pad: float) -> Dictionary:
	var d := PackedFloat64Array()
	d.resize(dirs.size())
	d.fill(-INF)
	var c := Vector3.ZERO
	for p in pts:
		c += p
		for j in dirs.size():
			d[j] = maxf(d[j], dirs[j].dot(p))
	for j in d.size():
		d[j] += pad
	return {"k": "poly", "n": dirs.duplicate(), "d": d, "c": c / maxf(pts.size(), 1)}


## The smallest-volume enclosing capsule of `pts` along the principal axis or one of the frame's axes (+ pad).
static func fit_capsule(pts: PackedVector3Array, pad: float = HIT_PAD) -> Dictionary:
	var c := Vector3.ZERO
	for p in pts:
		c += p
	c /= maxf(pts.size(), 1)
	var best := {}
	var best_v := INF
	for ax: Vector3 in [principal_axis(pts, c), Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		var cap := _capsule_along(pts, c, ax, pad)
		var v := shape_volume(cap)
		if v < best_v:
			best_v = v
			best = cap
	return best


static func _capsule_along(pts: PackedVector3Array, c: Vector3, ax: Vector3, pad: float) -> Dictionary:
	var r := 0.0
	for p in pts:
		var q := p - c
		r = maxf(r, (q - ax * q.dot(ax)).length())
	r += pad
	var lo := INF
	var hi := -INF
	for p in pts:
		var q := p - c
		var t := q.dot(ax)
		var rad := (q - ax * t).length()
		var s := sqrt(maxf(r * r - rad * rad, 0.0))
		lo = minf(lo, t + s)    # the lower end may go no further up than this vertex's cap allows
		hi = maxf(hi, t - s)
	if lo > hi:
		var m := (lo + hi) * 0.5
		lo = m
		hi = m
	return {"k": "cap", "a": c + ax * lo, "b": c + ax * hi, "r": r}


## The covariance's principal axis (power iteration, deterministic).
static func principal_axis(pts: PackedVector3Array, c: Vector3) -> Vector3:
	var m := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	for p in pts:
		var q := p - c
		m.x += q * q.x
		m.y += q * q.y
		m.z += q * q.z
	var v := Vector3(0.577, 0.578, 0.576)
	for i in 40:
		var w := m * v
		if w.length_squared() < 1e-12:
			return Vector3.UP
		v = w.normalized()
	return v


## The 26-DOP hit shape or capsule a part gets (its frame's space): capsules for legs and barrels, else a 26-DOP.
static func fit_hit(part: Dictionary) -> Dictionary:
	var pts: PackedVector3Array = part["local"]
	if str(part["group"]) == "leg" or str(part["group"]) == "barrel":
		return fit_capsule(pts, HIT_PAD)
	return kdop(pts, dirs26(), HIT_PAD)


## The hit parts of a model: [{comp, frame: Node3D, shape (frame space), group, key}].
static func hit_parts(model: MechModel) -> Array:
	var out := []
	for p: Dictionary in parts(model):
		out.append({"comp": p["comp"], "frame": p["frame"], "group": p["group"], "key": p["key"], "shape": fit_hit(p)})
	return out


# --- The shell and the walking capsule ---------------------------------------------------------------------------

## The tight movement collider of chassis `chassis` flown with `head` and `loadout`, at the rig's `scale` (MechRig.mech_scale):
## {"capsule": Vector2(radius, height), "pieces": [{"name", "frame" (the node it rides, its path under the MechModel),
## "rest" (its transform in the mech's frame standing: a rotation + origin, no scale), "unscale" (the frame's own scale /
## mirror relative to the mech, baked into the points: the live transform is rel(frame, mech).basis * unscale), "points"
## (the box's 8 corners in the piece's frame), "shape" (its poly, piece frame)}]}. Built from an off-tree model standing,
## cached per (chassis, head, loadout, scale).
static func shell(chassis: String, head: String, loadout: Dictionary, scale: float = 2.0) -> Dictionary:
	var key := "%s|%s|%s|%.3f" % [chassis, head, str(MechCatalog.sanitize_loadout(chassis, loadout)), scale]
	if _shell_cache.has(key):
		return _shell_cache[key]
	var model := MechModel.new()
	model.configure(head, chassis, loadout)
	model.params["gait"] = 0.0   # standing still (the model's own idle walk off: the rig drives it in play)
	model.pose()
	var sc := Transform3D(Basis.from_scale(Vector3.ONE * scale), Vector3.ZERO)
	var lower := PackedVector3Array()
	var hips_rigid := hips_in_shell(chassis)
	if model.is_hover():
		model.set_legs_pose(1.0)   # the Wasp's capsule: its landing legs standing
	var ps := parts(model)
	var groups := {}   # shell key -> [parts]
	var order: Array[String] = []
	for p: Dictionary in ps:
		if str(p["group"]) == "leg" or (str(p["group"]) == "hip" and not hips_rigid):
			var xf := sc * rel(p["frame"], model)
			for v: Vector3 in p["local"]:
				lower.append(xf * v)
		elif in_shell(p, hips_rigid):
			var k := str(p["shell"])
			if not groups.has(k):
				groups[k] = []
				order.append(k)
			(groups[k] as Array).append(p)
	var pieces := []
	for k in order:
		var gp: Array = groups[k]
		var paths := []
		for p: Dictionary in gp:
			paths.append(str(model.get_path_to(p["frame"])))
		var fpath := str(paths[0]) if gp.size() == 1 else _common_prefix(paths)
		var frame := model.get_node(fpath) as Node3D
		var t := sc * rel(frame, model)
		var unscale := frame_unscale(t.basis)
		var pts := PackedVector3Array()
		var widen := Basis.from_scale(Vector3(1.0 + HEAD_WIDEN, 1.0, 1.0 + HEAD_WIDEN))
		var tall := Basis.from_scale(Vector3(1.0, 1.0 + HEAD_TALL, 1.0))
		for p: Dictionary in gp:
			var xf := Transform3D(unscale, Vector3.ZERO) * rel(p["frame"], frame)
			for v: Vector3 in p["local"]:
				pts.append(xf * v)
				if k == "head":   # the skull's squash (its frame is the skull: scaled about its own pivot)
					pts.append(widen * (xf * v))
					pts.append(tall * (xf * v))
		var poly := kdop(pts, shell_dirs(), SHELL_PAD)
		poly["c"] = poly_center(poly)
		pieces.append({"name": k.get_file(), "frame": fpath, "unscale": unscale,
			"rest": Transform3D(t.basis * unscale.inverse(), t.origin), "points": poly_points(poly), "shape": poly})
	model.free()
	var out := {"capsule": capsule_fit(lower, chassis), "pieces": pieces}
	_shell_cache[key] = out
	return out


## The worst-case envelope of chassis `chassis`' movement collider (the walking capsule and the shell boxes as posed), mech
## frame (feet = 0, -Z forward), over every pilot head with the default loadout and the default head with every back item
## (on every back hardpoint), each in every pose the body takes (_poses: standing, a walker's full run lean into any
## direction with its sway and bob, the Wasp's bank corners x both fans round their tilt ellipse). {"box": AABB (its
## bounds), "reach": the farthest it reaches from the up axis (m: the room it sweeps turning on the spot), "rest_box" /
## "rest_reach": the same standing only, "capsule": Vector2 (the default config's walking capsule)}. Cached per chassis
## (it builds ~10 off-tree models the first time). MechCatalog.body_box / body_reach read it.
static func envelope(chassis: String, scale: float = 2.0) -> Dictionary:
	var key := "%s|%.3f" % [chassis, scale]
	if _env_cache.has(key):
		return _env_cache[key]
	var def := MechCatalog.sanitize_loadout(chassis, {}, true)
	var configs := []   # [head, loadout]
	for hd: String in MechCatalog.HEAD_ORDER:
		configs.append([hd, def])
	var backs: Array[String] = []
	for hp: Dictionary in MechCatalog.entry(chassis)["hardpoints"]:
		if "back" in MechCatalog.hardpoint_mounts(hp):
			backs.append(str(hp["id"]))
	if not backs.is_empty():
		var items := {}
		for hp: Dictionary in MechCatalog.entry(chassis)["hardpoints"]:
			if str(hp["id"]) in backs:
				for it: String in MechCatalog.items_for(hp):
					items[it] = true
		for it: String in items:
			var lo := def.duplicate()
			for b in backs:
				lo[b] = it
			configs.append([MechCatalog.HEAD_ORDER[0], lo])
	var sc := Transform3D(Basis.from_scale(Vector3.ONE * scale), Vector3.ZERO)
	var box: Variant = null
	var rest: Variant = null
	var reach := 0.0
	var rest_reach := 0.0
	var cap0 := Vector2.ZERO
	for cf: Array in configs:
		var sh := shell(chassis, cf[0], cf[1], scale)
		var cap: Vector2 = sh["capsule"]
		if cap0 == Vector2.ZERO:
			cap0 = cap
		var cb := AABB(Vector3(-cap.x, 0.0, -cap.x), Vector3(2.0 * cap.x, cap.y, 2.0 * cap.x))
		box = cb if box == null else (box as AABB).merge(cb)
		rest = cb if rest == null else (rest as AABB).merge(cb)
		reach = maxf(reach, cap.x)
		rest_reach = maxf(rest_reach, cap.x)
		var model := MechModel.new()
		model.configure(cf[0], chassis, cf[1])
		model.params["gait"] = 0.0
		model.pose()
		var first := true
		for pose: Callable in _poses(model, chassis):
			pose.call()
			for pc: Dictionary in sh["pieces"]:
				var fr := model.get_node_or_null(NodePath(str(pc["frame"]))) as Node3D
				if fr == null:
					continue
				var xf := piece_xf(sc * rel(fr, model), pc["unscale"])
				for q0: Vector3 in pc["points"]:
					var q := xf * q0
					box = (box as AABB).expand(q)
					reach = maxf(reach, Vector2(q.x, q.z).length())
					if first:
						rest = (rest as AABB).expand(q)
						rest_reach = maxf(rest_reach, Vector2(q.x, q.z).length())
			first = false
		model.free()
	var out := {"box": box, "reach": reach, "rest_box": rest, "rest_reach": rest_reach, "capsule": cap0}
	_env_cache[key] = out
	return out


## The poses the body takes (callables that pose the off-tree `model`; the first is standing): a walker's lean (into any
## direction, the rig's full run lean: a Strider strafes at run speed), sway and the full bob (a dip); the Wasp's bank
## corners with both fans swept round their tilt ellipse.
static func _poses(model: MechModel, chassis: String) -> Array[Callable]:
	var out: Array[Callable] = [func() -> void: model.pose()]
	var body := model.get_node("Body") as Node3D
	if model.is_hover():
		var hp := HoverPose.new()
		var br := hp.bank_roll
		var bp := hp.bank_pitch
		for a in 16:
			var dir := Vector2.from_angle(TAU * a / 16.0) * 10.0
			for b: Vector2 in [Vector2.ZERO, Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				out.append(func() -> void:
					model.set_fan_tilt(dir, 0)
					model.set_bank(br * b.x, bp * b.y))
		out.append(func() -> void:
			model.set_fan_tilt(Vector2.ZERO, 0)
			model.set_bank(0.0, 0.0))
		return out
	var rig := MechRig.new()
	rig.apply_chassis_rig(chassis)
	var lean := rig.lean   # the run's full lean (MechRig: lean x speed / run_speed)
	var sway := rig.sway
	var bob := rig.bob
	rig.free()
	for a in 8:
		var go := Vector3.FORWARD.rotated(Vector3.UP, TAU * a / 8.0)
		var rot := go.cross(Vector3.UP) * (-lean)
		for s: float in [-1.0, 1.0]:
			var r2 := rot + Vector3.FORWARD * sway * s
			out.append(func() -> void:
				model.pose()
				body.position += Vector3(0, -bob, 0)   # the rig only dips the body (MechRig: offset.y -= bob)
				body.rotation = r2)
	out.append(func() -> void: model.pose())
	return out


## A frame's own scale / mirror relative to the mech (`b`: its basis in the mech's frame): b = R * S with R a proper
## rotation; returns S (constant for a node whose pose only rotates it: the pods' mirror, the model's scale).
static func frame_unscale(b: Basis) -> Basis:
	var r := b.orthonormalized()
	if r.determinant() < 0.0:
		r = r * Basis.from_scale(Vector3(-1, 1, 1))
	return r.inverse() * b


## A shell piece's live transform in the mech's frame from its frame node's transform `t` there (MechController): its
## rotation and origin (a box never scales: the skull's squash is held by HEAD_WIDEN instead, shell()).
static func piece_xf(t: Transform3D, unscale: Basis) -> Transform3D:
	return Transform3D((t.basis * unscale.inverse()).orthonormalized(), t.origin)


## The hips (pelvis, hip sockets) are rigid with the hull on a walker without a hip twist (the Bulwark: ChassisParts
## twist_max 0): they join the shell. Elsewhere they turn with the legs (the Strider's 90 deg twist) and size the capsule.
static func hips_in_shell(chassis: String) -> bool:
	if MechCatalog.is_hover(chassis):
		return false
	return float(ChassisParts.of(chassis).get("twist_max", 1.0)) <= 0.001


## A part belongs to the shell: a rigid part, or a hip when the hips are rigid (hips_in_shell).
static func in_shell(part: Dictionary, hips_rigid: bool) -> bool:
	return str(part["group"]) == "shell" or (hips_rigid and str(part["group"]) == "hip")


## The walking capsule fitted to the lower body (`pts`: hips and standing legs, mech-local): radius = the LOWER_COVER
## quantile of their distance from the up axis over SOLE_BAND (a splayed boot or toe may stand outside: legs pass through
## things) but at most half the lower body's height (a capsule no taller than the lower body: the Bulwark's 8.8 m stance
## would need a capsule 8.8 m tall, over its hull), height = the lower body's top. The Wasp: its landing legs standing.
static func capsule_fit(pts: PackedVector3Array, chassis: String) -> Vector2:
	if pts.is_empty():
		var mv := MechCatalog.movement(chassis)
		return Vector2(float(mv["capsule_radius"]), float(mv["capsule_height"]))
	var rs := PackedFloat64Array()
	var top := 0.0
	for p in pts:
		top = maxf(top, p.y)
		if p.y >= SOLE_BAND:
			rs.append(Vector2(p.x, p.z).length())
	rs.sort()
	var r := rs[clampi(int(ceil(LOWER_COVER * rs.size())) - 1, 0, rs.size() - 1)] if rs.size() > 0 else 1.0
	r = minf(r, top * 0.5)   # no taller than the lower body (a capsule is at least as tall as it is wide)
	return Vector2(r, maxf(top, 2.0 * r + 0.01))


# --- Shapes -------------------------------------------------------------------------------------------------------

## A box (local transform `xf`, size `size`) as a 6-plane poly.
static func box_poly(xf: Transform3D, size: Vector3) -> Dictionary:
	var n := PackedVector3Array([Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD])
	var d := PackedFloat64Array()
	var h := size * 0.5
	for v in n:
		d.append(absf(v.dot(h)))
	return shape_xf({"k": "poly", "n": n, "d": d, "c": Vector3.ZERO}, xf)


## A CapsuleShape3D (local transform xf: its axis along xf's Y) as a cap shape.
static func capsule_shape(xf: Transform3D, radius: float, height: float) -> Dictionary:
	var half := maxf(height * 0.5 - radius, 0.0)
	return shape_xf({"k": "cap", "a": Vector3(0, -half, 0), "b": Vector3(0, half, 0), "r": radius}, xf)


## `s` moved by `xf` (rotation, translation, uniform scale or a mirror).
static func shape_xf(s: Dictionary, xf: Transform3D) -> Dictionary:
	match str(s["k"]):
		"sph":
			return {"k": "sph", "c": xf * (s["c"] as Vector3), "r": float(s["r"]) * absf(xf.basis.get_scale().x)}
		"cap":
			return {"k": "cap", "a": xf * (s["a"] as Vector3), "b": xf * (s["b"] as Vector3),
				"r": float(s["r"]) * xf.basis.x.length()}
	var it := xf.basis.inverse().transposed()
	var n: PackedVector3Array = s["n"]
	var d: PackedFloat64Array = s["d"]
	var n2 := PackedVector3Array()
	var d2 := PackedFloat64Array()
	n2.resize(n.size())
	d2.resize(n.size())
	for i in n.size():
		var nn := it * n[i]
		var l := nn.length()
		var p := xf * (n[i] * d[i])
		nn /= l
		n2[i] = nn
		d2[i] = nn.dot(p)
	return {"k": "poly", "n": n2, "d": d2, "c": xf * (s["c"] as Vector3)}


## Signed distance from p to the shape (< 0 inside; a poly's is the plane maximum: exact sign, exact distance to a face,
## a lower bound near an edge or corner).
static func shape_sd(s: Dictionary, p: Vector3) -> float:
	match str(s["k"]):
		"sph":
			return p.distance_to(s["c"]) - float(s["r"])
		"cap":
			var a: Vector3 = s["a"]
			var b: Vector3 = s["b"]
			return p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, b)) - float(s["r"])
	var n: PackedVector3Array = s["n"]
	var d: PackedFloat64Array = s["d"]
	var m := -INF
	for i in n.size():
		m = maxf(m, n[i].dot(p) - d[i])
	return m


## Where segment p0 -> p1 (inflated by r) first enters the shape, as a fraction of the segment (0 when p0 starts inside),
## -1 when it misses. A poly's planes are pushed out by r (a slight over-reach at its edges).
static func shape_ray(s: Dictionary, p0: Vector3, p1: Vector3, r: float = 0.0) -> float:
	match str(s["k"]):
		"sph":
			return Combat.segment_sphere(p0, p1, s["c"], float(s["r"]) + r)
		"cap":
			return ray_capsule(p0, p1, s["a"], s["b"], float(s["r"]) + r)
	var n: PackedVector3Array = s["n"]
	var d: PackedFloat64Array = s["d"]
	var dv := p1 - p0
	var t0 := 0.0
	var t1 := 1.0
	for i in n.size():
		var den := n[i].dot(dv)
		var num := d[i] + r - n[i].dot(p0)
		if absf(den) < 1e-12:
			if num < 0.0:
				return -1.0
			continue
		var t := num / den
		if den < 0.0:
			t0 = maxf(t0, t)
		else:
			t1 = minf(t1, t)
		if t0 > t1:
			return -1.0
	return t0


## The entering plane's normal for a poly hit at fraction f (for the impact normal), else the outward direction.
static func shape_normal(s: Dictionary, p: Vector3) -> Vector3:
	match str(s["k"]):
		"sph":
			return (p - (s["c"] as Vector3)).normalized()
		"cap":
			return (p - Geometry3D.get_closest_point_to_segment(p, s["a"], s["b"])).normalized()
	var n: PackedVector3Array = s["n"]
	var d: PackedFloat64Array = s["d"]
	var best := -INF
	var out := Vector3.UP
	for i in n.size():
		var v := n[i].dot(p) - d[i]
		if v > best:
			best = v
			out = n[i]
	return out


## Segment p0 -> p1 against capsule a..b of radius r: the entry fraction (0 inside), -1 when it misses.
static func ray_capsule(p0: Vector3, p1: Vector3, a: Vector3, b: Vector3, r: float) -> float:
	if p0.distance_to(Geometry3D.get_closest_point_to_segment(p0, a, b)) <= r:
		return 0.0
	var best := INF
	var ba := b - a
	var rd := p1 - p0
	var oa := p0 - a
	var baba := ba.dot(ba)
	if baba > 1e-12:
		var bard := ba.dot(rd)
		var baoa := ba.dot(oa)
		var rdoa := rd.dot(oa)
		var oaoa := oa.dot(oa)
		var qa := baba * rd.dot(rd) - bard * bard
		var qb := baba * rdoa - baoa * bard
		var qc := baba * oaoa - baoa * baoa - r * r * baba
		var h := qb * qb - qa * qc
		if qa > 1e-12 and h >= 0.0:
			var t := (-qb - sqrt(h)) / qa
			var y := baoa + t * bard
			if y > 0.0 and y < baba and t >= 0.0 and t <= 1.0:
				best = t
	for c: Vector3 in [a, b]:
		var t := Combat.segment_sphere(p0, p1, c, r)
		if t >= 0.0:
			best = minf(best, t)
	return best if best <= 1.0 else -1.0


## The shape's volume (m^3; a poly's by sampling its bounding box on a fixed grid of `n` points a side).
static func shape_volume(s: Dictionary, n: int = 24) -> float:
	match str(s["k"]):
		"sph":
			return 4.0 / 3.0 * PI * pow(float(s["r"]), 3.0)
		"cap":
			var r := float(s["r"])
			return PI * r * r * (s["a"] as Vector3).distance_to(s["b"]) + 4.0 / 3.0 * PI * r * r * r
	var bb := shape_aabb(s)
	var hit := 0
	for i in n:
		for j in n:
			for k in n:
				var p := bb.position + bb.size * Vector3((i + 0.5) / n, (j + 0.5) / n, (k + 0.5) / n)
				if shape_sd(s, p) <= 0.0:
					hit += 1
	return bb.size.x * bb.size.y * bb.size.z * float(hit) / float(n * n * n)


## The shape's bounds.
static func shape_aabb(s: Dictionary) -> AABB:
	match str(s["k"]):
		"sph":
			var r := float(s["r"])
			return AABB((s["c"] as Vector3) - Vector3.ONE * r, Vector3.ONE * 2.0 * r)
		"cap":
			var r := float(s["r"])
			var bb := AABB(s["a"], Vector3.ZERO).expand(s["b"])
			return bb.grow(r)
	var pts := poly_points(s)
	if pts.is_empty():
		return AABB(s["c"], Vector3.ZERO)
	var bb := AABB(pts[0], Vector3.ZERO)
	for p in pts:
		bb = bb.expand(p)
	return bb


## About `n` points on the shape's surface (a poly's: along fibonacci rays from its inside point).
static func shape_surface(s: Dictionary, n: int = 400) -> PackedVector3Array:
	var out := PackedVector3Array()
	var ga := PI * (3.0 - sqrt(5.0))
	var k := str(s["k"])
	if k == "cap":
		var a: Vector3 = s["a"]
		var b: Vector3 = s["b"]
		var r := float(s["r"])
		var ax := (b - a).normalized() if a.distance_to(b) > 1e-6 else Vector3.UP
		var u := ax.cross(Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT).normalized()
		var v := ax.cross(u)
		var len := a.distance_to(b)
		var side_share := len / maxf(len + 2.0 * r, 1e-6)
		var ns := int(n * side_share)
		for i in ns:
			var t := (float(i) + 0.5) / maxf(ns, 1)
			var ang := ga * i
			out.append(a + ax * len * t + (u * cos(ang) + v * sin(ang)) * r)
		for i in n - ns:
			var dir := _fib(i, n - ns, ga)
			var c := a if dir.dot(ax) < 0.0 else b
			out.append(c + dir * r)
		return out
	if k == "sph":
		for i in n:
			out.append((s["c"] as Vector3) + _fib(i, n, ga) * float(s["r"]))
		return out
	var c0: Vector3 = s["c"]
	var nn: PackedVector3Array = s["n"]
	var d: PackedFloat64Array = s["d"]
	for i in n:
		var u := _fib(i, n, ga)
		var t := INF
		for j in nn.size():
			var den := nn[j].dot(u)
			if den > 1e-9:
				t = minf(t, (d[j] - nn[j].dot(c0)) / den)
		if t < INF:
			out.append(c0 + u * t)
	return out


static func _fib(i: int, n: int, ga: float) -> Vector3:
	var y := 1.0 - (float(i) + 0.5) / float(maxi(n, 1)) * 2.0
	var r := sqrt(maxf(1.0 - y * y, 0.0))
	return Vector3(cos(ga * i) * r, y, sin(ga * i) * r)


## A poly's corners (its planes pulled in by `shrink`; `flat`: by shrink x the normal's share in x / z only).
static func poly_points(s: Dictionary, shrink: float = 0.0, flat: bool = false) -> PackedVector3Array:
	var n: PackedVector3Array = s["n"]
	var d: PackedFloat64Array = s["d"]
	var planes: Array[Plane] = []
	for i in n.size():
		var sh := shrink * (Vector2(n[i].x, n[i].z).length() if flat else 1.0)
		planes.append(Plane(n[i], d[i] - sh))
	return Geometry3D.compute_convex_mesh_points(planes)


## A point inside the poly (its corners' mean).
static func poly_center(s: Dictionary) -> Vector3:
	var pts := poly_points(s)
	var c := Vector3.ZERO
	for p in pts:
		c += p
	return c / maxf(pts.size(), 1)


## The poly's edges as point pairs (for drawing): corners sharing two planes.
static func poly_edges(s: Dictionary) -> Array:
	var pts := poly_points(s)
	var n: PackedVector3Array = s["n"]
	var d: PackedFloat64Array = s["d"]
	var on := []
	for p in pts:
		var set_ := []
		for i in n.size():
			if absf(n[i].dot(p) - d[i]) < 1e-3:
				set_.append(i)
		on.append(set_)
	var out := []
	for i in pts.size():
		for j in range(i + 1, pts.size()):
			var shared := 0
			for a: int in on[i]:
				if a in on[j]:
					shared += 1
			if shared >= 2 and pts[i].distance_to(pts[j]) > 1e-4:
				out.append([pts[i], pts[j]])
	return out
