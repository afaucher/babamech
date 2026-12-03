extends TestCase
## TIGHT-FIT MEASUREMENTS (MechFit; user 2026-11-29: "Show me what a better fit would be. With objective measurements";
## shipped as the only collider with "Lets do jolt+tight"). For each chassis (default loadout, chicken pilot) a real
## MechSpawn mech (its PlayerTarget's posed hit parts), measured against the colliders it replaced, kept here as data
## (OLD: the catalog movement capsule + OLD_BODY_SHAPES, the full-body boxes of 2026-11-29; PlayerTarget's hit spheres),
## all in the mech's local frame (feet = 0, -Z forward):
##   coverage   the share of posed mesh vertices inside the shape(s) (within TOL), per role, per pose class: walkers
##              standing, walking, running, strafing (sampled every WALK_SAMPLE physics frames); the Wasp landed,
##              flying (hold, strafe, boost) and forced extremes (bank corners x fan tilt round the ellipse).
##              movement = the lower body (legs, and the hips where they twist) vs the walking capsule;
##              shell    = every rigid part (hull, nose, hatch, plates, pods, mounts, head, fans, back items; the hips
##              where they are rigid) vs the whole movement collider (capsule + boxes / capsule + shell pieces);
##              hitboxes = every visible part vs a shape of its OWN component (and vs any shape).
##   overshoot  how far a shape's surface stands off the mesh: ~400 points on each shape's surface (fibonacci; a poly's
##              along rays from inside it), each point's distance to the nearest covered part's convex hull (the part's
##              186-direction k-DOP, >= its true hull: distance = max over directions of n.p - support(n), which is the
##              exact distance to a convex set as directions get dense), max per shape; and the share of points over 0.3 m.
##              Standing / landed pose.
##   volume     shape volume / part hull volume: per shape for the 1:1 new shapes, and for the whole role as the union of
##              shapes over the union of covered part hulls (a fixed 36^3 grid over the role's bounds).
##   hit rays   tests/chassis_body_probe.gd's method (rays aimed at random visible mesh points, random directions): miss =
##              the ray meets the mesh but no shape within Probe.TOL (0.75 m; also at 0.25 m), comp = of the hits, the share
##              whose first shape is the mesh's own component; over = rays through random shape-surface points whose first
##              shape entry is not followed by the mesh within the TOL. Standing and walking / flying poses.
##   size       the movement collider's width (2 x the farthest x), length (z) and top, old vs new, against the openings
##              (ramps 9 m between parapets, the doors as built from section plans: wave bay gates, road doors, lift car
##              doorway) with MARGIN a side and over the top.
## Asserts: the new collider covers the rigid parts at least as well as the old (shell role), the new hit shapes cover
## every part's vertices on their own component at least as well as the spheres, and the shapes are sane. Prints every
## number ("[fit]" lines); with BABAMECH_FIT_REPORT=1 also writes docs/design/chassis-concepts/build/hitboxes/fit_report.md
## (embedding fit_route.md from tests/test_fit_route.gd and fit_price.md from tests/bench_fit_price.gd when present).

const Probe := preload("res://tests/chassis_body_probe.gd")
const DIR := "res://docs/design/chassis-concepts/build/hitboxes"
const REPORT_ENV := "BABAMECH_FIT_REPORT"
const TOL := 0.02            ## m a vertex may sit outside a shape and count as inside (mesh rounding)
const OVER_RED := 0.3        ## m: a surface point standing off the mesh more than this is "overshoot" (red on the sheets)
const SURF := 400
const GRID := 36
const RAYS := 2500
const MARGIN := 0.5
const RAMP_CLEAR := 9.0      ## m between a ramp's parapets (docs/design/city-ramps-and-stack.md; the brief)
const WALK_SAMPLE := 4
const POSE_SAMPLES := 8      ## samples per walking / flying mode
const VERT_SAMPLE := 80      ## every k-th vertex of a part, at most this many, plus its extreme points
const SEEDS := 6
const SHELL_SLACK := 0.002   ## the new shell may cover the rigid parts this much less than the old (sampling noise)
## The full-body boxes the tight shell replaced (MechCatalog "movement" body_shapes until jolt+tight, 2026-11-29): {lo, hi}
## in the mech's frame; "flight" = on only while the Wasp flew. The OLD side of every comparison.
const OLD_BODY_SHAPES := {
	"strider": [{"lo": Vector3(-2.55, 2.05, 0.0), "hi": Vector3(2.55, 4.4, 2.0)},
		{"lo": Vector3(-3.6, 4.4, -4.35), "hi": Vector3(3.6, 10.7, 2.7)},
		{"lo": Vector3(-2.0, 10.6, -3.8), "hi": Vector3(2.0, 11.85, 1.95)}],
	"bulwark": [{"lo": Vector3(-4.4, 1.68, -3.15), "hi": Vector3(4.4, 4.1, 1.4)},
		{"lo": Vector3(-4.82, 4.0, -3.8), "hi": Vector3(4.82, 7.9, 3.92)},
		{"lo": Vector3(-3.75, 7.8, -2.35), "hi": Vector3(3.75, 10.28, 3.05)}],
	"wasp": [{"lo": Vector3(-2.3, -0.5, -2.15), "hi": Vector3(2.3, 1.05, 1.3), "flight": true},
		{"lo": Vector3(-1.45, 0.5, -3.1), "hi": Vector3(1.45, 1.05, -2.0), "flight": true},
		{"lo": Vector3(-2.2, 1.0, -3.1), "hi": Vector3(2.2, 2.06, 1.3)},
		{"lo": Vector3(-3.36, 2.0, -2.75), "hi": Vector3(3.36, 5.0, 2.44)},
		{"lo": Vector3(-4.84, 3.4, -1.6), "hi": Vector3(4.84, 7.16, 2.42)},
		{"lo": Vector3(-2.65, 3.4, -3.1), "hi": Vector3(2.65, 8.07, 2.2)}],
}

var _floor: StaticBody3D
var _verts := {}             ## Mesh -> unique vertices
var _md := PackedStringArray()
var _rows := {}              ## chassis -> summary numbers
var _doors := {}


func _init() -> void:
	timeout_sec = 420.0


func setup() -> void:
	_floor = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1200, 1, 1200)
	cs.shape = box
	_floor.add_child(cs)
	_floor.position = Vector3(0, -0.5, 0)
	add_child(_floor)
	_doors = _door_table()
	var x := -300.0
	for ch: String in MechCatalog.CHASSIS_ORDER:
		await _chassis(ch, Vector3(x, 0, 0))
		x += 300.0
	_write()
	_write_shell()
	finish()


## With BABAMECH_FIT_SHELL_OUT=<path>: the shell's fit numbers, as a markdown table (tests/bench_fit_price.gd's summary
## embeds it in fit_price.md).
func _write_shell() -> void:
	var path := OS.get_environment("BABAMECH_FIT_SHELL_OUT")
	if path == "":
		return
	var L := PackedStringArray()
	var what := "oriented boxes riding the rig"
	L.append("Shell fit, %s (tests/test_tight_fit.gd, standing; coverage over every pose class):" % what)
	L.append("")
	L.append("| chassis | rigid coverage, worst pose (old boxes / this shell) | max overshoot (old / this) | volume / rigid hulls (old / this) | with the capsule (old / this) | piece corners (max) |")
	L.append("|---|---|---|---|---|---|")
	for ch: String in _rows:
		var r: Dictionary = _rows[ch]
		L.append("| %s | %.1f %% / %.1f %% | %.2f / %.2f m | %.2f / %.2f | %.2f / %.2f | %d |" % [ch, _worst(r, "shell_old"), _worst(r, "shell_new"),
			r["shell_over_old"], r["shell_over_new"], _ratio(r["shell_vol_old_rigid"]), _ratio(r["shell_vol_new_rigid"]),
			_ratio(r["shell_vol_old"]), _ratio(r["shell_vol_new"]), r["piece_pts"]])
	L.append("")
	L.append("Openings with this shell (walking straight through, %.1f m margin a side and over the top; width / height slack):" % MARGIN)
	L.append("")
	var head := "| chassis |"
	var sep := "|---|"
	for cls: String in _doors:
		head += " %s (%.1f) |" % [cls, float(_doors[cls]["w"])]
		sep += "---|"
	L.append(head)
	L.append(sep)
	for ch: String in _rows:
		var row := "| %s |" % ch
		for cls: String in _doors:
			var ft := _fits(_rows[ch]["box_new"], _doors[cls], 0.0)
			row += " %s (%+.1f / %s) |" % ["fits" if ft[0] else "**no**", ft[1], "-" if float(ft[2]) == INF else "%+.1f" % float(ft[2])]
		L.append(row)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string("
".join(L) + "
")
		f.close()


# --- Vertices and parts ----------------------------------------------------------------------------------------

func _unique(mesh: Mesh) -> PackedVector3Array:
	if _verts.has(mesh):
		return _verts[mesh]
	var seen := {}
	var out := PackedVector3Array()
	for s in mesh.get_surface_count():
		for v: Vector3 in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			var k := Vector3i((v * 1000.0).round())
			if not seen.has(k):
				seen[k] = true
				out.append(v)
	_verts[mesh] = out
	return out


## The posed parts of mech m now (mech-local): [{comp (as the target maps it), group, key, role ("lower" / "rigid"),
## verts, hull (186-direction k-DOP of the part)}].
func _posed(m: MechController, pt: PlayerTarget, hips_rigid: bool) -> Array:
	var model := MechSpawn.rig_of(m).model
	var inv := m.global_transform.affine_inverse()
	var out := []
	for p: Dictionary in MechFit.parts(model):
		var all := PackedVector3Array()
		for mi: MeshInstance3D in p["meshes"]:
			var xf := inv * mi.global_transform
			for v in _unique(mi.mesh):
				all.append(xf * v)
		var fx := inv * (p["frame"] as Node3D).global_transform
		var loc := PackedVector3Array()
		for v: Vector3 in p["local"]:
			loc.append(fx * v)
		var vs := loc.duplicate()   # the sample: the part's extreme points, plus every k-th vertex (VERT_SAMPLE at most)
		var stride := maxi(1, int(ceil(float(all.size()) / VERT_SAMPLE)))
		for i in range(0, all.size(), stride):
			vs.append(all[i])
		var bb := AABB(loc[0], Vector3.ZERO)
		for v in loc:
			bb = bb.expand(v)
		var comp := str(p["comp"])
		out.append({"comp": comp if pt.hp.has(comp) else "torso", "group": p["group"], "key": p["key"], "shell": p["shell"],
			"role": "rigid" if MechFit.in_shell(p, hips_rigid) else "lower", "verts": vs, "aabb": bb,
			"hull": MechFit.kdop(loc, MechFit.fine_dirs(), 0.0)})
	return out


## Inside shape s (early out on a poly's first plane it is past).
static func _in(s: Dictionary, p: Vector3, tol: float = 0.0) -> bool:
	if str(s["k"]) != "poly":
		return MechFit.shape_sd(s, p) <= tol
	var n: PackedVector3Array = s["n"]
	var d: PackedFloat64Array = s["d"]
	for i in n.size():
		if n[i].dot(p) - d[i] > tol:
			return false
	return true


func _inside(shapes: Array, p: Vector3) -> bool:
	for s: Dictionary in shapes:
		if _in(s, p, TOL):
			return true
	return false


func _local(pt: PlayerTarget, m: MechController) -> Array:
	var inv := m.global_transform.affine_inverse()
	var out := []
	for w: Dictionary in pt.fit_world_shapes(true):
		out.append({"comp": w["comp"] if pt.hp.has(str(w["comp"])) else "torso", "key": w["key"], "group": w["group"],
			"shape": MechFit.shape_xf(w["shape"], inv)})
	return out


# --- Shapes ----------------------------------------------------------------------------------------------------

func _old_capsule(ch: String) -> Dictionary:
	var mv := MechCatalog.movement(ch)
	var h := float(mv["capsule_height"])
	return MechFit.capsule_shape(Transform3D(Basis.IDENTITY, Vector3(0, h * 0.5, 0)), float(mv["capsule_radius"]), h)


func _old_boxes(ch: String) -> Array:
	var out := []
	for s: Dictionary in OLD_BODY_SHAPES.get(ch, []):
		var lo: Vector3 = s["lo"]
		var hi: Vector3 = s["hi"]
		out.append(MechFit.box_poly(Transform3D(Basis.IDENTITY, (lo + hi) * 0.5), hi - lo))
	return out


func _old_spheres(ch: String, pt: PlayerTarget) -> Array:
	var out := []
	for s: Dictionary in pt.hit_shapes:
		out.append({"comp": s["component"], "shape": {"k": "sph", "c": s["center"], "r": float(s["radius"])}})
	return out


# --- Coverage --------------------------------------------------------------------------------------------------

## Accumulate one pose into `acc` (key -> [inside, total]).
func _cover(acc: Dictionary, parts: Array, sh: Dictionary) -> void:
	var any_n := []
	for s: Dictionary in sh["new_hit"]:
		any_n.append(s["shape"])
	for p: Dictionary in parts:
		var own_o := []
		for s: Dictionary in sh["old_sph"]:
			if str(s["comp"]) == str(p["comp"]):
				own_o.append(s["shape"])
		var own_n := []
		for s: Dictionary in sh["new_hit"]:
			if str(s["comp"]) == str(p["comp"]):
				own_n.append(s["shape"])
		for v: Vector3 in p["verts"]:
			if str(p["role"]) == "lower":
				_count(acc, "move_old", _inside([sh["old_cap"]], v))
				_count(acc, "move_old_all", _inside(sh["old_all"], v))
				_count(acc, "move_new", _inside([sh["new_cap"]], v))
			else:
				_count(acc, "shell_old", _inside(sh["old_all"], v))
				var ok := _inside(sh["new_all"], v)
				_count(acc, "shell_new", ok)
				if not ok:   # which parts the shell misses (printed)
					var mk := "miss " + str(p["key"]).get_file()
					var d := INF
					for s: Dictionary in sh["new_all"]:
						d = minf(d, MechFit.shape_sd(s, v))
					acc[mk] = maxf(float(acc.get(mk, 0.0)), d)
				_count(acc, "shell_new_pieces", _inside(sh["new_pieces"], v))
			_count(acc, "hit_old", _inside(own_o, v))
			_count(acc, "hit_new", _inside(own_n, v))
			_count(acc, "hit_new_any", _inside(any_n, v))
			_count(acc, "hit_old_any", _inside(sh["old_sph_shapes"], v))
			_count(acc, "hit_%s_old" % p["group"], _inside(own_o, v))
			_count(acc, "hit_%s_new" % p["group"], _inside(own_n, v))


func _count(acc: Dictionary, k: String, inside: bool) -> void:
	if not acc.has(k):
		acc[k] = [0, 0]
	acc[k][0] += 1 if inside else 0
	acc[k][1] += 1


static func _pct(acc: Dictionary, k: String) -> float:
	if not acc.has(k) or int(acc[k][1]) == 0:
		return -1.0
	return 100.0 * float(acc[k][0]) / float(acc[k][1])


# --- Overshoot and volume --------------------------------------------------------------------------------------

static func _hull_dist(hull: Dictionary, p: Vector3) -> float:
	return maxf(MechFit.shape_sd(hull, p), 0.0)


## [max overshoot, share of surface points over OVER_RED, where] of `shape` against the hulls of `parts`.
func _overshoot(shape: Dictionary, parts: Array) -> Array:
	var worst := 0.0
	var at := Vector3.ZERO
	var red := 0
	var pts := MechFit.shape_surface(shape, SURF)
	for p in pts:
		var d := INF
		for q: Dictionary in parts:
			d = minf(d, _hull_dist(q["hull"], p))
			if d <= 0.0:
				break
		if d > worst:
			worst = d
			at = p
		if d > OVER_RED:
			red += 1
	return [worst, float(red) / maxf(pts.size(), 1), at]


## Volume of the union of `shapes` and of the union of the parts' hulls over their joint bounds (GRID^3 points).
func _union_volume(shapes: Array, parts: Array) -> Vector2:
	var bb := AABB()
	var first := true
	var hulls := []
	var sb := []
	var hb := []
	for s: Dictionary in shapes:
		var b := MechFit.shape_aabb(s)
		sb.append(b.grow(0.01))
		bb = b if first else bb.merge(b)
		first = false
	for q: Dictionary in parts:
		hulls.append(q["hull"])
		var b: AABB = q["aabb"]
		hb.append(b.grow(0.01))
		bb = b if first else bb.merge(b)
		first = false
	var ins := 0
	var inh := 0
	for i in GRID:
		for j in GRID:
			for k in GRID:
				var p := bb.position + bb.size * Vector3((i + 0.5) / GRID, (j + 0.5) / GRID, (k + 0.5) / GRID)
				for n in shapes.size():
					if (sb[n] as AABB).has_point(p) and _in(shapes[n], p):
						ins += 1
						break
				for n in hulls.size():
					if (hb[n] as AABB).has_point(p) and _in(hulls[n], p):
						inh += 1
						break
	var cell := bb.size.x * bb.size.y * bb.size.z / float(GRID * GRID * GRID)
	return Vector2(ins * cell, inh * cell)


## A part's hull volume (its 186-direction k-DOP on a 24^3 grid over its bounds).
func _part_volume(q: Dictionary) -> float:
	var bb: AABB = q["aabb"]
	var n := 24
	var hit := 0
	for i in n:
		for j in n:
			for k in n:
				if _in(q["hull"], bb.position + bb.size * Vector3((i + 0.5) / n, (j + 0.5) / n, (k + 0.5) / n)):
					hit += 1
	return bb.size.x * bb.size.y * bb.size.z * float(hit) / float(n * n * n)


# --- Rays (the probe's method, for any shape) -----------------------------------------------------------------

static func _first(shapes: Array, o: Vector3, d: Vector3, reach: float) -> Array:
	var best := INF
	var comp := ""
	for s: Dictionary in shapes:
		var f := MechFit.shape_ray(s["shape"], o, o + d * reach)
		if f >= 0.0 and f * reach < best:
			best = f * reach
			comp = str(s["comp"])
	return [best, comp]


func _rays(pr: Probe, space: PhysicsDirectSpaceState3D, shapes: Array, tol: float, seed_v: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var mask := pr.mask_all()
	var reach := 60.0
	var hits := 0
	var miss := 0
	var right := 0
	for i in RAYS:
		var pc := pr.random_point(rng)
		var d := Probe.random_dir(rng)
		var o: Vector3 = (pc[0] as Vector3) - d * reach
		var mh := Probe.mesh_hit(space, o, (pc[0] as Vector3) + d * 1.0, mask)
		if mh.is_empty():
			continue
		hits += 1
		var sh := _first(shapes, o, d, reach * 2.0)
		if float(sh[0]) > float(mh["t"]) + tol:
			miss += 1
		elif str(sh[1]) == str(mh["component"]):
			right += 1
	var surf := []
	for s: Dictionary in shapes:
		surf.append(MechFit.shape_surface(s["shape"], 60))
	var out_n := 0
	var over := 0
	for i in RAYS:
		var k := rng.randi_range(0, shapes.size() - 1)
		var ps: PackedVector3Array = surf[k]
		if ps.is_empty():
			continue
		var p := ps[rng.randi_range(0, ps.size() - 1)]
		var d := Probe.random_dir(rng)
		var o := p - d * reach
		var sh := _first(shapes, o, d, reach * 2.0)
		if float(sh[0]) == INF:
			continue
		out_n += 1
		var mh := Probe.mesh_hit(space, o, o + d * (reach * 2.0), mask)
		if mh.is_empty() or float(mh["t"]) > float(sh[0]) + tol:
			over += 1
	return {"miss": 100.0 * miss / maxf(hits, 1), "comp": 100.0 * right / maxf(hits - miss, 1), "over": 100.0 * over / maxf(out_n, 1)}


## Ray coverage of the old spheres and the new posed parts in the mech's pose now (the probe's comps are its own
## component map: a Mount of an empty hardpoint is that hardpoint there, the torso here: remapped).
func _ray_table(m: MechController, pt: PlayerTarget, sh: Dictionary, tag: String) -> Dictionary:
	var pr := Probe.new()
	pr.gather(m)
	for c: String in pr.comps.duplicate():
		if not pt.hp.has(c) and c != "torso":
			var t: PackedVector3Array = pr.tris[c]
			(pr.tris["torso"] as PackedVector3Array).append_array(t)
			pr.tris.erase(c)
			pr.comps.erase(c)
	pr.build(self)
	await frames(2)
	var space := get_viewport().get_world_3d().direct_space_state
	var out := {}
	for tol: float in [Probe.TOL, 0.25]:
		out["old_%.2f" % tol] = _rays(pr, space, sh["old_sph"], tol, 11)
		out["new_%.2f" % tol] = _rays(pr, space, sh["new_hit"], tol, 11)
	pr.free_bodies()
	await frames(2)
	var o: Dictionary = out["old_%.2f" % Probe.TOL]
	var n: Dictionary = out["new_%.2f" % Probe.TOL]
	print("[fit] %s rays (%s, tol %.2f): spheres miss %.1f%% comp %.1f%% over %.1f%% | tight miss %.1f%% comp %.1f%% over %.1f%%" % [
		m.chassis_id, tag, Probe.TOL, o["miss"], o["comp"], o["over"], n["miss"], n["comp"], n["over"]])
	return out


# --- One chassis -----------------------------------------------------------------------------------------------

func _physics(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _shapes_now(m: MechController, pt: PlayerTarget, fixed: Dictionary) -> Dictionary:
	var sh := fixed.duplicate()
	sh["new_hit"] = _local(pt, m)
	var live := _live_pieces(m, fixed["piece_shapes"])
	sh["new_pieces"] = live
	sh["new_all"] = [fixed["new_cap"]] + live
	return sh


## The shell pieces as the controller has posed them now (mech-local): each piece's poly moved by its CollisionShape3D.
static func _live_pieces(m: MechController, piece_shapes: Array) -> Array:
	var out := []
	var i := 0
	for c in m.get_children():
		var cs := c as CollisionShape3D
		if cs != null and cs.has_meta(MechController.BODY_META) and i < piece_shapes.size():
			# a rig-following box (its poly in its piece's frame; the BoxShape3D sits at its centre there: BOX_OFF)
			var xf := cs.transform * Transform3D(Basis.IDENTITY, -(cs.get_meta(MechController.BOX_OFF) as Vector3))
			out.append(MechFit.shape_xf(piece_shapes[i], xf))
			i += 1
	return out


func _chassis(ch: String, at: Vector3) -> void:
	var world := CombatWorld.new()
	add_child(world)
	var m := MechSpawn.make("chicken", ch, {}, 1)
	add_child(m)
	m.global_position = at
	await frames(3)
	var model := MechSpawn.rig_of(m).model
	var pt := PlayerTarget.new()
	add_child(pt)
	pt.bind(world, m, model, "player1", 1)
	world.register(pt)
	if m.hover_mode:
		m.set_landed(true)
	await _physics(40)
	pt.tick(0.0)
	var hips_rigid := MechFit.hips_in_shell(ch)
	var fit := MechFit.shell(ch, "chicken", model.loadout, MechSpawn.rig_of(m).mech_scale)
	var cap: Vector2 = fit["capsule"]
	var new_cap := MechFit.capsule_shape(Transform3D(Basis.IDENTITY, Vector3(0, cap.y * 0.5, 0)), cap.x, cap.y)
	var piece_shapes := []
	var piece_names := []
	for pc: Dictionary in fit["pieces"]:
		piece_shapes.append(pc["shape"])
		piece_names.append(pc["name"])
	var pieces := _live_pieces(m, piece_shapes)   # standing, as posed on the body
	var old_cap := _old_capsule(ch)
	var old_boxes := _old_boxes(ch)
	var old_sph := _old_spheres(ch, pt)
	var old_sph_shapes := []
	for s: Dictionary in old_sph:
		old_sph_shapes.append(s["shape"])
	var fixed := {"old_cap": old_cap, "old_all": [old_cap] + old_boxes, "new_cap": new_cap, "new_pieces": pieces,
		"new_all": [new_cap] + pieces, "old_sph": old_sph, "old_sph_shapes": old_sph_shapes, "piece_shapes": piece_shapes}
	# The live collider is the fitted one.
	var live_cap := (m.get_node("Shape") as CollisionShape3D).shape as CapsuleShape3D
	near(live_cap.radius, cap.x, 1e-4, "%s: the live capsule is the fitted one" % ch)
	var n_conv := 0
	for c in m.get_children():
		if c is CollisionShape3D and c.has_meta(MechController.BODY_META):
			n_conv += 1
	eq(n_conv, pieces.size(), "%s: the body carries every shell piece" % ch)
	check(pt.fit_on, "%s: the target tests its tight parts" % ch)
	# Coverage per pose class.
	var cov := {}
	var rest_parts := _posed(m, pt, hips_rigid)
	var rest_hit: Array = _local(pt, m)   # the tight hit shapes standing (overshoot and volume are taken at rest)
	var acc := {}
	_cover(acc, rest_parts, _shapes_now(m, pt, fixed))
	cov["landed" if m.hover_mode else "stance"] = acc
	var rays := {}
	rays["rest"] = await _ray_table(m, pt, _shapes_now(m, pt, fixed), "landed" if m.hover_mode else "standing")
	if not m.hover_mode:
		for mode: Array in [["walk", Vector2(0, 1), false], ["run", Vector2(0, 1), true], ["strafe", Vector2(1, 0), false],
				["strafe", Vector2(-1, 0), true]]:
			var a: Dictionary = cov.get(mode[0], {})
			m.move_input = mode[1]
			m.running = mode[2]
			await _physics(20)
			for k in POSE_SAMPLES:
				await _physics(WALK_SAMPLE)
				_cover(a, _posed(m, pt, hips_rigid), _shapes_now(m, pt, fixed))
				if mode[0] == "walk" and k == POSE_SAMPLES / 2:
					rays["moving"] = await _ray_table(m, pt, _shapes_now(m, pt, fixed), "walking")
			cov[mode[0]] = a
		m.move_input = Vector2.ZERO
		m.running = false
	else:
		var a := {}
		m.climb_input = 1.0
		await _physics(45)
		m.climb_input = 0.0
		for mode: Array in [[Vector2.ZERO, false], [Vector2(1, 0), false], [Vector2(0, 1), true]]:
			m.move_input = mode[0]
			m.running = mode[1]
			for k in POSE_SAMPLES:
				await _physics(WALK_SAMPLE)
				_cover(a, _posed(m, pt, hips_rigid), _shapes_now(m, pt, fixed))
				if k == POSE_SAMPLES / 2 and mode[0] == Vector2(1, 0):
					rays["moving"] = await _ray_table(m, pt, _shapes_now(m, pt, fixed), "flying, strafing")
		m.move_input = Vector2.ZERO
		m.running = false
		cov["flying"] = a
		var ex := {}
		var hp := MechSpawn.rig_of(m).hover_pose
		for i in 4:
			var dir := Vector2.from_angle(TAU * i / 4.0 + 0.4) * 10.0
			for b: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				await _physics(1)
				model.set_fan_tilt(dir, 0)
				model.set_bank(hp.bank_roll * b.x, hp.bank_pitch * b.y)
				m.pose_shell()   # the shell follows the forced pose (the controller does it each physics step)
				_cover(ex, _posed(m, pt, hips_rigid), _shapes_now(m, pt, fixed))
		cov["extreme"] = ex
	# Overshoot and volume at rest.
	var lower := []
	var rigid := []
	for q: Dictionary in rest_parts:
		(lower if str(q["role"]) == "lower" else rigid).append(q)
	var shp := {"old_cap": old_cap, "old_all": [old_cap] + old_boxes, "new_cap": new_cap, "new_all": [new_cap] + pieces}
	var res := {"ch": ch, "cov": cov, "rays": rays, "cap_old": Vector2(float(MechCatalog.movement(ch)["capsule_radius"]),
		float(MechCatalog.movement(ch)["capsule_height"])), "cap_new": cap}
	res["move_over_old"] = _overshoot(old_cap, lower)
	res["move_over_new"] = _overshoot(new_cap, lower)
	res["move_vol_old"] = _union_volume([old_cap], lower)
	res["move_vol_new"] = _union_volume([new_cap], lower)
	var box_rows := []
	for i in old_boxes.size():
		var o := _overshoot(old_boxes[i], rigid + lower)
		box_rows.append(["box %d" % i, o, MechFit.shape_volume(old_boxes[i])])
	res["box_rows"] = box_rows
	var piece_rows := []
	for i in pieces.size():
		var own := []
		var names := str(piece_names[i]).split("+")
		for q: Dictionary in rigid:
			if str(q["shell"]).get_file() in names and _same_part(q, pieces[i]):
				own.append(q)
		if own.is_empty():
			own = rigid
		var vol := 0.0
		for q: Dictionary in own:
			vol += _part_volume(q)
		piece_rows.append([piece_names[i], _overshoot(pieces[i], own), MechFit.shape_volume(pieces[i]), vol])
	res["piece_rows"] = piece_rows
	res["shell_over_old"] = _max_over(box_rows)
	res["shell_over_new"] = _max_over(piece_rows)
	res["shell_vol_old"] = _union_volume([old_cap] + old_boxes, rigid + lower)
	res["shell_vol_new"] = _union_volume([new_cap] + pieces, rigid + lower)
	res["shell_vol_old_rigid"] = _union_volume(old_boxes, rigid)
	res["shell_vol_new_rigid"] = _union_volume(pieces, rigid)
	# Hitboxes: per component.
	var comps := {}
	for q: Dictionary in rest_parts:
		comps[str(q["comp"])] = true
	var new_hit: Array = rest_hit
	var hit_rows := []
	for c: String in comps:
		var parts_c := []
		for q: Dictionary in rest_parts:
			if str(q["comp"]) == c:
				parts_c.append(q)
		var so := []
		for s: Dictionary in old_sph:
			if str(s["comp"]) == c:
				so.append(s["shape"])
		var sn := []
		for s: Dictionary in new_hit:
			if str(s["comp"]) == c:
				sn.append(s["shape"])
		var wo := 0.0
		var ro := 0.0
		for s: Dictionary in so:
			var o := _overshoot(s, parts_c)
			wo = maxf(wo, float(o[0]))
			ro += float(o[1]) / maxf(so.size(), 1)
		var wn := 0.0
		var rn := 0.0
		for s: Dictionary in sn:
			var o := _overshoot(s, parts_c)
			wn = maxf(wn, float(o[0]))
			rn += float(o[1]) / maxf(sn.size(), 1)
		hit_rows.append([c, so.size(), sn.size(), wo, wn, ro, rn, _union_volume(so, parts_c) if not so.is_empty() else Vector2.ZERO,
			_union_volume(sn, parts_c) if not sn.is_empty() else Vector2.ZERO])
	res["hit_rows"] = hit_rows
	var hit_shapes_new := []
	for s: Dictionary in new_hit:
		hit_shapes_new.append(s["shape"])
	res["hit_vol_old"] = _union_volume(old_sph_shapes, rest_parts)
	res["hit_vol_new"] = _union_volume(hit_shapes_new, rest_parts)
	res["n_hit_new"] = new_hit.size()
	res["n_hit_old"] = old_sph.size()
	# Sizes.
	var old_box := MechFit.shape_aabb(old_cap)   # the old capsule + OLD_BODY_SHAPES
	for ob: Dictionary in old_boxes:
		old_box = old_box.merge(MechFit.shape_aabb(ob))
	var new_box := MechFit.shape_aabb(new_cap)
	for s: Dictionary in pieces:
		new_box = new_box.merge(MechFit.shape_aabb(s))
	res["box_old"] = old_box
	res["box_new"] = new_box
	res["pieces"] = pieces.size()
	res["piece_pts"] = 0
	for pc: Dictionary in fit["pieces"]:
		res["piece_pts"] = maxi(int(res["piece_pts"]), (pc["points"] as PackedVector3Array).size())
	_rows[ch] = res
	_print(res)
	_asserts(res)
	pt.queue_free()
	m.queue_free()
	world.queue_free()
	await frames(3)


## The part a shell piece was fitted to: the piece holds the part's rest-pose centre.
func _same_part(q: Dictionary, piece: Dictionary) -> bool:
	var c := Vector3.ZERO
	var vs: PackedVector3Array = q["verts"]
	for v in vs:
		c += v
	c /= maxf(vs.size(), 1)
	return MechFit.shape_sd(piece, c) <= 0.0


static func _max_over(rows: Array) -> float:
	var w := 0.0
	for r: Array in rows:
		w = maxf(w, float(r[1][0]))
	return w


# --- Doors -----------------------------------------------------------------------------------------------------

func _door_table() -> Dictionary:
	var out := {"ramp (between parapets)": {"w": RAMP_CLEAR, "h": INF}}
	for seed_ in range(1, SEEDS + 1):
		var sec := SectionPlan.make({"seed": seed_})
		for k in sec.deck_count:
			var plan := CityPlan.for_deck(sec, k)
			for w: Dictionary in plan.boundary():
				for g: Dictionary in w["gates"]:
					var kind := str(g["kind"])
					if kind == "collapsed":
						continue
					var role := str(g.get("role", ""))
					var cls := "tram door" if kind == "tram_door" else ("road door (%s)" % role if role != "" else "wave bay gate")
					var cw := 2.0 * CityWalls.clear_half(g)
					if not out.has(cls):
						out[cls] = {"w": INF, "h": INF}
					out[cls]["w"] = minf(float(out[cls]["w"]), cw)
					out[cls]["h"] = minf(float(out[cls]["h"]), float(g["h"]))
	out["lift car doorway"] = {"w": MissionLiftDoor.W, "h": MissionLiftDoor.H}
	return out


## Fits through opening d: [fits, width slack, height slack] for collider bounds `b` with the feet at `alt`.
static func _fits(b: AABB, d: Dictionary, alt: float) -> Array:
	var w := 2.0 * maxf(-b.position.x, b.end.x) + 2.0 * MARGIN
	var h := b.end.y + alt + MARGIN
	var dw := float(d["w"]) - w
	var dh := float(d["h"]) - h
	return [dw >= 0.0 and dh >= 0.0, dw, dh]


# --- Output ----------------------------------------------------------------------------------------------------

func _print(r: Dictionary) -> void:
	var ch: String = r["ch"]
	print("[fit] %s capsule old r %.2f h %.2f -> new r %.2f h %.2f; shell pieces %d (<= %d points each)" % [ch, r["cap_old"].x,
		r["cap_old"].y, r["cap_new"].x, r["cap_new"].y, r["pieces"], r["piece_pts"]])
	for pose: String in r["cov"]:
		var a: Dictionary = r["cov"][pose]
		print("[fit]   %-8s move old %.1f%% (all %.1f%%) new %.1f%% | shell old %.1f%% new %.1f%% (pieces %.1f%%) | hit own old %.1f%% new %.1f%% (any old %.1f%% new %.1f%%)" % [
			pose, _pct(a, "move_old"), _pct(a, "move_old_all"), _pct(a, "move_new"), _pct(a, "shell_old"), _pct(a, "shell_new"),
			_pct(a, "shell_new_pieces"), _pct(a, "hit_old"), _pct(a, "hit_new"), _pct(a, "hit_old_any"), _pct(a, "hit_new_any")])
		var misses := ""
		for k: String in a:
			if k.begins_with("miss "):
				misses += " %s %.2f m;" % [k.substr(5), float(a[k])]
		if misses != "":
			print("[fit]            shell misses (worst distance outside):%s" % misses)
	print("[fit]   movement overshoot old %.2f m (%.0f%% > 0.3) new %.2f m (%.0f%%); volume / lower body old %.2f new %.2f" % [
		r["move_over_old"][0], 100.0 * r["move_over_old"][1], r["move_over_new"][0], 100.0 * r["move_over_new"][1],
		_ratio(r["move_vol_old"]), _ratio(r["move_vol_new"])])
	print("[fit]   shell overshoot old %.2f m new %.2f m; volume / body old %.2f new %.2f (rigid only old %.2f new %.2f)" % [
		r["shell_over_old"], r["shell_over_new"], _ratio(r["shell_vol_old"]), _ratio(r["shell_vol_new"]),
		_ratio(r["shell_vol_old_rigid"]), _ratio(r["shell_vol_new_rigid"])])
	for row: Array in r["piece_rows"]:
		print("[fit]     piece %-16s overshoot %.2f m (%.0f%% > 0.3) volume %.2f / part %.2f = %.2f" % [row[0], row[1][0],
			100.0 * row[1][1], row[2], row[3], row[2] / maxf(row[3], 1e-6)])
	for row: Array in r["box_rows"]:
		print("[fit]     old %-14s overshoot %.2f m (%.0f%% > 0.3) volume %.2f" % [row[0], row[1][0], 100.0 * row[1][1], row[2]])
	print("[fit]   hit volume / parts old %.2f (%d spheres) new %.2f (%d shapes)" % [_ratio(r["hit_vol_old"]), r["n_hit_old"],
		_ratio(r["hit_vol_new"]), r["n_hit_new"]])
	for row: Array in r["hit_rows"]:
		print("[fit]     %-10s spheres %2d over %.2f m (%.0f%%) vol %.2f | tight %2d over %.2f m (%.0f%%) vol %.2f" % [row[0], row[1],
			row[3], 100.0 * row[5], _ratio(row[7]), row[2], row[4], 100.0 * row[6], _ratio(row[8])])
	var bo: AABB = r["box_old"]
	var bn: AABB = r["box_new"]
	print("[fit]   size old %.2f wide x %.2f long x %.2f tall; new %.2f x %.2f x %.2f" % [2.0 * maxf(-bo.position.x, bo.end.x),
		bo.size.z, bo.end.y, 2.0 * maxf(-bn.position.x, bn.end.x), bn.size.z, bn.end.y])


static func _ratio(v: Vector2) -> float:
	return v.x / maxf(v.y, 1e-6)


func _asserts(r: Dictionary) -> void:
	var ch: String = r["ch"]
	for pose: String in r["cov"]:
		var a: Dictionary = r["cov"][pose]
		check(_pct(a, "shell_new") >= _pct(a, "shell_old") - 100.0 * SHELL_SLACK,
			"%s %s: the tight collider covers the rigid parts at least as well (%.2f%% vs %.2f%%)" % [ch, pose,
			_pct(a, "shell_new"), _pct(a, "shell_old")])
		check(_pct(a, "hit_new") >= _pct(a, "hit_old"), "%s %s: the tight hit shapes cover every part on its own component at least as well (%.2f%% vs %.2f%%)" % [
			ch, pose, _pct(a, "hit_new"), _pct(a, "hit_old")])
	check(float(r["cap_new"].x) > 0.5 and float(r["cap_new"].y) >= 2.0 * float(r["cap_new"].x) - 0.02, "%s: a real capsule" % ch)
	check(int(r["piece_pts"]) <= 64, "%s: modest shell pieces (<= %d points)" % [ch, r["piece_pts"]])
	check(_ratio(r["shell_vol_new_rigid"]) < _ratio(r["shell_vol_old_rigid"]), "%s: the shell is tighter than the boxes (%.2f vs %.2f)" % [
		ch, _ratio(r["shell_vol_new_rigid"]), _ratio(r["shell_vol_old_rigid"])])


func _write() -> void:
	if OS.get_environment(REPORT_ENV) != "1":
		return
	var L := PackedStringArray()
	L.append("# Tight-fit collider: measurements")
	L.append("")
	var shipped := ProjectSettings.globalize_path(DIR + "/fit_shipped.md")   # the "Shipped: Jolt + tight" section (by hand)
	if FileAccess.file_exists(shipped):
		L.append(FileAccess.get_file_as_string(shipped))
		L.append("")
	L.append("## The prototype's measurements (old colliders vs the tight fit)")
	L.append("")
	L.append("Generated by `tests/test_tight_fit.gd` (re-take: `$env:BABAMECH_FIT_REPORT=1; .\\test_runner.ps1 -TestName test_fit_route,test_tight_fit`).")
	L.append("The tight fit is the only collider since jolt+tight (2026-11-29). Code: `scripts/mech/fit/mech_fit.gd`.")
	L.append("Sheets (before / after, per chassis and role): `fit/<chassis>_<role>_<before|after>.png` (`tests/test_visual_fit.gd`).")
	L.append("")
	L.append("Each chassis: default loadout, chicken pilot, mech-local frame (feet = 0, -Z forward). OLD = today's colliders as data")
	L.append("(catalog walking capsule + the full-body boxes, OLD_BODY_SHAPES; PlayerTarget hit spheres, fixed in the mech frame). NEW = the")
	L.append("tight fit (capsule fitted to the lower body; one shell box per rigid part, + %.2f m, riding its part's node;" % MechFit.SHELL_PAD)
	L.append("one tight shape per part posed from the rig: capsules for leg segments / feet / barrels, 26-DOPs for the rest, + %.2f m)." % MechFit.HIT_PAD)
	L.append("")
	L.append("## Method")
	L.append("- **Coverage**: share of posed mesh vertices (unique per mesh) inside the shape(s) within %.2f m. Movement = the lower body" % TOL)
	L.append("  (legs, feet; the hips where they twist: Strider) vs the walking capsule; shell = every rigid part (hull, nose, hatch, plates,")
	L.append("  pods, mounts, head, fans, back items; the Bulwark's hips) vs the whole movement collider (capsule + boxes, or capsule + shell);")
	L.append("  hitboxes = every visible part vs the shapes of its own damage component. Poses: walkers standing, walking, running, strafing")
	L.append("  (both ways; %d samples a mode, every %d physics frames); the Wasp landed, flying (hold, strafe, boost) and forced extremes" % [POSE_SAMPLES, WALK_SAMPLE])
	L.append("  (4 bank corners x 4 fan tilts at the ellipse's edge). Vertex sample per part: its 186 extreme points + every k-th vertex (<= %d)." % VERT_SAMPLE)
	L.append("- **Overshoot**: %d points on each shape's surface (fibonacci; a convex piece's along rays from its inside point); each point's" % SURF)
	L.append("  distance to the nearest covered part's convex hull (a 186-direction k-DOP of the part: distance = max over directions of")
	L.append("  n.p - support(n), exact for a convex set as directions get dense, here within ~1 %); the max per shape, and the share of points")
	L.append("  over %.1f m. Standing / landed pose, every shape as posed on the body." % OVER_RED)
	L.append("- **Volume**: shapes' volume / covered parts' hull volume; per role as the union of shapes over the union of part hulls on a")
	L.append("  %d^3 grid over their joint bounds; per new shell piece against its own part." % GRID)
	L.append("- **Hit rays**: `tests/chassis_body_probe.gd`'s method on the posed meshes: %d rays aimed at random visible mesh points from random" % RAYS)
	L.append("  directions. miss = meets the mesh but no shape within the tolerance; comp = of the rest, first shape on the mesh's own")
	L.append("  component; over = rays through random shape-surface points whose first shape entry has no mesh within the tolerance.")
	L.append("- **Size / fits**: the movement collider's bounds; fits = width + 2 x %.1f m <= the narrowest opening of the class and top +" % MARGIN)
	L.append("  %.1f m <= its height (section plans seeds 1-%d; ramps %.0f m between parapets)." % [MARGIN, SEEDS, RAMP_CLEAR])
	L.append("")
	L.append("## Summary")
	L.append("")
	L.append("| chassis | movement capsule r x h (old -> new) | shell W x L x H (old -> new) | shell cover (rigid, worst pose) old / new | shell max overshoot old / new | shell volume ratio old / new | hit own-comp cover (worst pose) old / new | hit ray miss old / new | hit ray accuracy old / new |")
	L.append("|---|---|---|---|---|---|---|---|---|")
	for ch: String in _rows:
		var r: Dictionary = _rows[ch]
		var bo: AABB = r["box_old"]
		var bn: AABB = r["box_new"]
		var ro: Dictionary = r["rays"]["rest"]["old_%.2f" % Probe.TOL]
		var rn: Dictionary = r["rays"]["rest"]["new_%.2f" % Probe.TOL]
		L.append("| %s | %.2f x %.2f -> %.2f x %.2f | %.2f x %.2f x %.2f -> %.2f x %.2f x %.2f | %.1f %% / %.1f %% | %.2f / %.2f m | %.2f / %.2f | %.1f %% / %.1f %% | %.1f %% / %.1f %% | %.1f %% / %.1f %% |" % [
			ch, r["cap_old"].x, r["cap_old"].y, r["cap_new"].x, r["cap_new"].y,
			2.0 * maxf(-bo.position.x, bo.end.x), bo.size.z, bo.end.y, 2.0 * maxf(-bn.position.x, bn.end.x), bn.size.z, bn.end.y,
			_worst(r, "shell_old"), _worst(r, "shell_new"), r["shell_over_old"], r["shell_over_new"],
			_ratio(r["shell_vol_old_rigid"]), _ratio(r["shell_vol_new_rigid"]), _worst(r, "hit_old"), _worst(r, "hit_new"),
			ro["miss"], rn["miss"], ro["comp"], rn["comp"]])
	L.append("")
	L.append("Shell volume ratio = union of the body boxes / shell pieces over the union of the rigid parts' hulls (1.0 = a perfect convex fit).")
	L.append("")
	L.append("Reading it: the shell (oriented boxes riding the rig) holds the rigid parts as well as the body boxes did, at about half")
	L.append("their volume, and its worst stand-off is the box round the Bulwark's wedge hull and the one round the pilot's head and comb.")
	L.append("Cutting the boxes' corners (MechFit.SHELL_K 26) measured a union ratio of 1.35 / 1.46 / 1.35 and a max overshoot of 0.63 /")
	L.append("0.63 / 0.51 m (Strider / Bulwark / Wasp), but costs the physics engine ~25x as much pushing into a corner (4.5 ms a step")
	L.append("against 0.19 ms for boxes and 0.1 ms today; 14-DOP 1.4 ms), so the prototype uses boxes. The tight hit shapes cover every")
	L.append("part on its own component in every pose (the fixed spheres: 45-80 %) and no shot at the visible mesh misses them; their")
	L.append("accuracy is the spheres'. The walking capsule is the weak role: one capsule cannot hold a splayed stance (the Bulwark's")
	L.append("legs stand ~6.8 m apart, so its capsule sits between them, mostly empty). Legs and barrels are outside the shell by design:")
	L.append("on the route below they are what still passes into the world (barrels up to ~1 m), while no rigid part does with either fit.")
	L.append("")
	for ch: String in _rows:
		_write_chassis(L, _rows[ch])
	_write_fits(L)
	for extra: String in ["/fit_route.md", "/fit_price.md", "/fit_lite.md", "/fit_fixes.md"]:   # tests/test_fit_route.gd, tests/bench_fit_price.gd (its summary)
		var ep := ProjectSettings.globalize_path(DIR + extra)
		if FileAccess.file_exists(ep):
			L.append("")
			L.append(FileAccess.get_file_as_string(ep))
	var f := FileAccess.open(ProjectSettings.globalize_path(DIR + "/fit_report.md"), FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(L) + "\n")
		f.close()
		print("[fit] wrote fit_report.md")


static func _worst(r: Dictionary, k: String) -> float:
	var w := 101.0
	for pose: String in r["cov"]:
		var v := _pct(r["cov"][pose], k)
		if v >= 0.0:
			w = minf(w, v)
	return w


func _write_chassis(L: PackedStringArray, r: Dictionary) -> void:
	var ch: String = r["ch"]
	L.append("")
	L.append("## %s" % MechCatalog.chassis(ch)["name"])
	L.append("")
	L.append("### Coverage by pose (share of vertices inside)")
	L.append("")
	L.append("| pose | movement: old capsule | old capsule + boxes | new capsule | shell: old collider | new collider | new pieces alone | hit own comp: spheres | tight | legs: spheres / tight | barrels: spheres / tight |")
	L.append("|---|---|---|---|---|---|---|---|---|---|---|")
	for pose: String in r["cov"]:
		var a: Dictionary = r["cov"][pose]
		L.append("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s / %s | %s / %s |" % [pose, _p(a, "move_old"), _p(a, "move_old_all"),
			_p(a, "move_new"), _p(a, "shell_old"), _p(a, "shell_new"), _p(a, "shell_new_pieces"), _p(a, "hit_old"), _p(a, "hit_new"),
			_p(a, "hit_leg_old"), _p(a, "hit_leg_new"), _p(a, "hit_barrel_old"), _p(a, "hit_barrel_new")])
	L.append("")
	L.append("### Movement (walking capsule vs the lower body)")
	L.append("")
	L.append("| | r x h | max overshoot | surface > 0.3 m | volume / lower-body hulls |")
	L.append("|---|---|---|---|---|")
	L.append("| old | %.2f x %.2f | %.2f m | %.0f %% | %.2f |" % [r["cap_old"].x, r["cap_old"].y, r["move_over_old"][0],
		100.0 * r["move_over_old"][1], _ratio(r["move_vol_old"])])
	L.append("| new | %.2f x %.2f | %.2f m | %.0f %% | %.2f |" % [r["cap_new"].x, r["cap_new"].y, r["move_over_new"][0],
		100.0 * r["move_over_new"][1], _ratio(r["move_vol_new"])])
	L.append("")
	L.append("### Shell (per shape vs the part(s) it covers; standing)")
	L.append("")
	L.append("| shape | max overshoot | surface > 0.3 m | volume m^3 | part hull m^3 | ratio |")
	L.append("|---|---|---|---|---|---|")
	for row: Array in r["box_rows"]:
		L.append("| old %s | %.2f m | %.0f %% | %.1f | | |" % [row[0], row[1][0], 100.0 * row[1][1], row[2]])
	for row: Array in r["piece_rows"]:
		L.append("| new %s | %.2f m | %.0f %% | %.2f | %.2f | %.2f |" % [row[0], row[1][0], 100.0 * row[1][1], row[2], row[3],
			row[2] / maxf(row[3], 1e-6)])
	L.append("| **old union (capsule + boxes)** | %.2f m | | %.1f | %.1f | %.2f |" % [r["shell_over_old"], r["shell_vol_old"].x,
		r["shell_vol_old"].y, _ratio(r["shell_vol_old"])])
	L.append("| **new union (capsule + shell)** | %.2f m | | %.1f | %.1f | %.2f |" % [r["shell_over_new"], r["shell_vol_new"].x,
		r["shell_vol_new"].y, _ratio(r["shell_vol_new"])])
	L.append("")
	L.append("### Hitboxes (per component; standing)")
	L.append("")
	L.append("| component | spheres | max overshoot | surface > 0.3 m | volume / part hulls | tight shapes | max overshoot | surface > 0.3 m | volume / part hulls |")
	L.append("|---|---|---|---|---|---|---|---|---|")
	for row: Array in r["hit_rows"]:
		L.append("| %s | %d | %.2f m | %.0f %% | %.2f | %d | %.2f m | %.0f %% | %.2f |" % [row[0], row[1], row[3], 100.0 * row[5],
			_ratio(row[7]), row[2], row[4], 100.0 * row[6], _ratio(row[8])])
	L.append("| **all** | %d | | | %.2f | %d | | | %.2f |" % [r["n_hit_old"], _ratio(r["hit_vol_old"]), r["n_hit_new"], _ratio(r["hit_vol_new"])])
	L.append("")
	L.append("### Hit rays (probe method)")
	L.append("")
	L.append("| pose | tolerance | spheres miss | accuracy | over | tight miss | accuracy | over |")
	L.append("|---|---|---|---|---|---|---|---|")
	for pose: String in r["rays"]:
		for tol: float in [Probe.TOL, 0.25]:
			var o: Dictionary = r["rays"][pose]["old_%.2f" % tol]
			var n: Dictionary = r["rays"][pose]["new_%.2f" % tol]
			L.append("| %s | %.2f m | %.1f %% | %.1f %% | %.1f %% | %.1f %% | %.1f %% | %.1f %% |" % [pose, tol, o["miss"], o["comp"],
				o["over"], n["miss"], n["comp"], n["over"]])


static func _p(a: Dictionary, k: String) -> String:
	var v := _pct(a, k)
	return "-" if v < 0.0 else "%.1f %%" % v


func _write_fits(L: PackedStringArray) -> void:
	L.append("")
	L.append("## Openings (walking straight through; %.1f m margin a side and over the top)" % MARGIN)
	L.append("")
	var head := "| chassis | collider |"
	var sep := "|---|---|"
	for cls: String in _doors:
		var d: Dictionary = _doors[cls]
		head += " %s (%.1f x %s) |" % [cls, float(d["w"]), "-" if float(d["h"]) == INF else "%.1f" % float(d["h"])]
		sep += "---|"
	L.append(head)
	L.append(sep)
	for ch: String in _rows:
		var r: Dictionary = _rows[ch]
		var alts := [0.0]
		if MechCatalog.is_hover(ch):
			alts.append(float(MechCatalog.movement(ch)["hover_height"]))
		for alt: float in alts:
			for which: String in ["old", "new"]:
				var b: AABB = r["box_" + which]
				var row := "| %s%s | %s |" % [ch, "" if alt == 0.0 else " at %.0f m" % alt, which]
				for cls: String in _doors:
					var f := _fits(b, _doors[cls], alt)
					row += " %s (%+.1f / %s) |" % ["fits" if f[0] else "**no**", f[1], "-" if float(f[2]) == INF else "%+.1f" % float(f[2])]
				L.append(row)
	L.append("")
	L.append("Numbers in brackets: width slack / height slack after the margins (negative = short by that much).")
