extends TestCase
## VISUAL: the mechs' colliders BEFORE (the ones jolt+tight replaced) and AFTER (MechFit's tight fit, shipped) per chassis and
## per role, for review by eye. Run with .\test_runner.ps1 -Visual -TestName test_visual_fit. Sheets go to
## docs/design/chassis-concepts/build/hitboxes/fit/<chassis>_<role>_<before|after>.png (front, side and three-quarter
## views side by side; shots also in test_logs/shots/).
##   - The mech is drawn SOLID (its own materials), standing (the Wasp hovering), default loadout, chicken pilot.
##   - Each shape is a bright wireframe drawn over everything (no depth test): movement = the walking capsule (before: the
##     capsule alone, the body boxes are the shell's); shell = the full-body boxes (before) / the shell boxes (after);
##     hitboxes = the hit spheres (before: outlines facing the camera) / the tight shapes posed on the rig (after),
##     coloured by damage component.
##   - RED: wherever a shape stands off the mesh by more than OVER_RED (surface points whose distance to the nearest
##     covered part's convex hull is over 0.3 m: red dots; an edge whose middle is over it is drawn red).
##   - Orthographic camera, plain background. Asserts only that the shots are not blank.

const VISUAL := true
const OUT := "res://docs/design/chassis-concepts/build/hitboxes/fit"
const Fit := preload("res://tests/test_tight_fit.gd")   ## OLD_BODY_SHAPES: the full-body boxes the shell replaced
const BG := Color(0.13, 0.14, 0.17)
const OVER_RED := 0.3
const RED := Color(1.0, 0.12, 0.1)
const MOVE_COL := Color(1.0, 1.0, 1.0)
const SHELL_COL := Color(0.2, 1.0, 1.0)
const COMP_COLORS := {
	"torso": Color(1.0, 0.6, 0.1), "head": Color(1.0, 0.95, 0.15), "leg_l": Color(0.25, 0.65, 1.0),
	"leg_r": Color(0.3, 1.0, 0.45), "side_l": Color(0.75, 0.45, 1.0), "side_r": Color(1.0, 0.45, 0.85),
	"shoulder_l": Color(0.15, 0.95, 0.8), "shoulder_r": Color(0.55, 1.0, 0.35), "back": Color(0.95, 0.8, 0.55),
	"back_l": Color(0.95, 0.8, 0.55), "back_r": Color(0.6, 0.85, 0.95), "belly": Color(0.8, 1.0, 0.1),
}
const VIEWS := [["front", Vector3(0, 0, -1)], ["side", Vector3(1, 0, 0)], ["three-quarter", Vector3(1, 0.55, -1)]]
const ORTHO := {"strider": 15.0, "bulwark": 13.5, "wasp": 13.0}
const ROLES := ["movement", "shell", "hitboxes"]

var sc: ShotCheck
var _lines: MeshInstance3D
var _cam: Camera3D
var _hud: CanvasLayer
var _verts := {}


func _init() -> void:
	timeout_sec = 400.0


func setup() -> void:
	sc = ShotCheck.new(self)
	if not ShotCheck.available():
		print("test_visual_fit needs a renderer: run .\\test_runner.ps1 -Visual")
		finish()
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.ambient_light_energy = 0.9
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50), deg_to_rad(30), 0)
	add_child(sun)
	var floor_b := StaticBody3D.new()
	var fcs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	fcs.shape = box
	floor_b.add_child(fcs)
	floor_b.position = Vector3(0, -0.5, 0)
	add_child(floor_b)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.far = 400.0
	add_child(_cam)
	_cam.make_current()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 10
	_lines = MeshInstance3D.new()
	_lines.mesh = ImmediateMesh.new()
	_lines.material_override = mat
	_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lines)
	for ch: String in MechCatalog.CHASSIS_ORDER:
		await _chassis(ch)
	finish()


func _unique(mesh: Mesh) -> PackedVector3Array:
	if _verts.has(mesh):
		return _verts[mesh]
	var out := PackedVector3Array()
	for s in mesh.get_surface_count():
		out.append_array(mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	_verts[mesh] = out
	return out


## The parts in world space: [{comp, role (lower / rigid), hull (186-direction k-DOP)}].
func _parts(m: MechController, pt: PlayerTarget) -> Array:
	var model := MechSpawn.rig_of(m).model
	var hips_rigid := MechFit.hips_in_shell(m.chassis_id)
	var out := []
	for p: Dictionary in MechFit.parts(model):
		var fx := (p["frame"] as Node3D).global_transform
		var loc := PackedVector3Array()
		for v: Vector3 in p["local"]:
			loc.append(fx * v)
		var comp := str(p["comp"])
		out.append({"comp": comp if pt.hp.has(comp) else "torso", "role": "rigid" if MechFit.in_shell(p, hips_rigid) else "lower",
			"hull": MechFit.kdop(loc, MechFit.fine_dirs(), 0.0)})
	return out


func _chassis(ch: String) -> void:
	var world := CombatWorld.new()
	add_child(world)
	var m := MechSpawn.make("chicken", ch, {}, 1)
	add_child(m)
	await frames(5)
	if m.hover_mode:
		m.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 4.0, 0))
		m.velocity = Vector3.ZERO
		m.fans_alive = 2
		m.set_landed(false)
	for i in 120:
		await get_tree().physics_frame
	var pt := PlayerTarget.new()
	add_child(pt)
	pt.bind(world, m, MechSpawn.rig_of(m).model, "player1", 1)
	world.register(pt)
	pt.tick(0.0)
	var xf := m.global_transform
	var parts := _parts(m, pt)
	var lower := []
	var rigid := []
	for q: Dictionary in parts:
		(lower if str(q["role"]) == "lower" else rigid).append(q)
	# Shapes in world space, per role, before / after: [{shape, color, ref: the parts it covers}].
	var mv := MechCatalog.movement(ch)
	var h := float(mv["capsule_height"])
	var old_cap := MechFit.shape_xf(MechFit.capsule_shape(Transform3D(Basis.IDENTITY, Vector3(0, h * 0.5, 0)), float(mv["capsule_radius"]), h), xf)
	var cap := (m.get_node("Shape") as CollisionShape3D).shape as CapsuleShape3D
	var new_cap := MechFit.shape_xf(MechFit.capsule_shape(Transform3D(Basis.IDENTITY, Vector3(0, cap.height * 0.5, 0)), cap.radius, cap.height), xf)
	var boxes := []
	for s: Dictionary in Fit.OLD_BODY_SHAPES.get(ch, []):   # the full-body boxes the shell replaced (test_tight_fit)
		var lo: Vector3 = s["lo"]
		var hi: Vector3 = s["hi"]
		boxes.append({"shape": MechFit.shape_xf(MechFit.box_poly(Transform3D(Basis.IDENTITY, (lo + hi) * 0.5), hi - lo), xf),
			"color": SHELL_COL, "ref": parts})
	var fit := MechFit.shell(ch, "chicken", MechSpawn.rig_of(m).model.loadout, MechSpawn.rig_of(m).mech_scale)
	var pieces := []
	var i := 0
	for c in m.get_children():
		var cs := c as CollisionShape3D
		if cs != null and cs.has_meta(MechController.BODY_META):   # a rig-following box (centred at BOX_OFF in its piece's frame)
			var ps_: Dictionary = fit["pieces"][i]["shape"]
			var pxf := cs.transform * Transform3D(Basis.IDENTITY, -(cs.get_meta(MechController.BOX_OFF) as Vector3))
			pieces.append({"shape": MechFit.shape_xf(ps_, xf * pxf),
				"color": SHELL_COL, "ref": rigid})
			i += 1
	var sph := []
	for s: Dictionary in pt.world_spheres():
		var comp := str(s["component"])
		sph.append({"shape": {"k": "sph", "c": s["center"], "r": float(s["radius"])}, "color": COMP_COLORS.get(comp, Color.WHITE),
			"ref": _of(parts, comp), "comp": comp})
	var tight := []
	for s: Dictionary in pt.fit_world_shapes(true):
		var comp := str(s["comp"]) if pt.hp.has(str(s["comp"])) else "torso"
		tight.append({"shape": s["shape"], "color": COMP_COLORS.get(comp, Color.WHITE), "ref": _of(parts, comp), "comp": comp})
	var sets := {
		"movement_before": [{"shape": old_cap, "color": MOVE_COL, "ref": lower}],
		"movement_after": [{"shape": new_cap, "color": MOVE_COL, "ref": lower}],
		"shell_before": boxes,
		"shell_after": pieces,
		"hitboxes_before": sph,
		"hitboxes_after": tight,
	}
	var notes := {
		"movement_before": "walking capsule r %.2f x %.2f (catalog)" % [float(mv["capsule_radius"]), h],
		"movement_after": "walking capsule r %.2f x %.2f (fitted to the lower body)" % [cap.radius, cap.height],
		"shell_before": "%d full-body boxes (before jolt+tight)" % boxes.size(),
		"shell_after": "%d boxes, one per rigid part, riding the rig" % pieces.size(),
		"hitboxes_before": "%d hit spheres, fixed in the mech frame" % sph.size(),
		"hitboxes_after": "%d tight shapes, one per part, posed on the rig" % tight.size(),
	}
	var centre := m.global_position + m.global_basis.y * (5.0 if ch != "wasp" else 3.8)
	for role: String in ROLES:
		for when: String in ["before", "after"]:
			var key := "%s_%s" % [role, when]
			var set_: Array = sets[key]
			var red := _red_points(set_)
			var imgs: Array[Image] = []
			for v: Array in VIEWS:
				var vd := (v[1] as Vector3).normalized()
				_cam.size = float(ORTHO[ch])
				_cam.global_position = centre + vd * 60.0
				_cam.look_at(centre, Vector3.UP)
				_cam.global_position -= _cam.global_basis.x * _cam.size * (16.0 / 9.0) * 0.1
				_draw(set_, red, vd, role == "hitboxes" and when == "before")
				_legend(ch, role, when, str(v[0]), notes[key], set_, red.size())
				await frames(3)
				var img := await sc.grab("fit_%s_%s_%s" % [ch, key, v[0]])
				if img != null:
					sc.not_blank(img, Rect2(0.2, 0.1, 0.6, 0.8), "%s %s %s" % [ch, key, v[0]])
					imgs.append(img)
			if imgs.size() == VIEWS.size():
				var w := imgs[0].get_width()
				var hh := imgs[0].get_height()
				var sw := int(w * 0.85)   # full resolution, each view cropped to its left 85 % (the legend and the mech)
				var sheet := Image.create(sw * imgs.size(), hh, false, imgs[0].get_format())
				for k in imgs.size():
					sheet.blit_rect(imgs[k], Rect2i(0, 0, sw, hh), Vector2i(k * sw, 0))
				sheet.save_png(ProjectSettings.globalize_path("%s/%s_%s_%s.png" % [OUT, ch, role, when]))
	_clear_hud()
	(_lines.mesh as ImmediateMesh).clear_surfaces()
	pt.queue_free()
	m.queue_free()
	world.queue_free()
	await frames(3)


static func _of(parts: Array, comp: String) -> Array:
	var out := []
	for q: Dictionary in parts:
		if str(q["comp"]) == comp:
			out.append(q)
	return out


static func _dist(ref: Array, p: Vector3) -> float:
	var d := INF
	for q: Dictionary in ref:
		d = minf(d, maxf(MechFit.shape_sd(q["hull"], p), 0.0))
		if d <= 0.0:
			return 0.0
	return d


## Surface points of every shape standing off its covered parts by more than OVER_RED.
func _red_points(set_: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for e: Dictionary in set_:
		for p in MechFit.shape_surface(e["shape"], 500):
			if _dist(e["ref"], p) > OVER_RED:
				out.append(p)
	return out


# --- Drawing -------------------------------------------------------------------------------------------------

func _draw(set_: Array, red: PackedVector3Array, vd: Vector3, facing_spheres: bool) -> void:
	var im := _lines.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var right := Vector3.UP.cross(vd).normalized()
	if right.length() < 0.5:
		right = Vector3.RIGHT
	var upv := vd.cross(right).normalized()
	upv = -upv if upv.y < 0.0 else upv
	for p in red:   # red overshoot dots under the outlines
		_dot(im, p, right, upv, 0.07, Color(RED, 0.9))
	for e: Dictionary in set_:
		var s: Dictionary = e["shape"]
		var col: Color = e["color"]
		match str(s["k"]):
			"sph":
				_circle(im, s["c"], float(s["r"]), right, upv, col, 0.05, vd)
			"cap":
				_capsule(im, s, col, vd, e["ref"])
			_:
				for ed: Array in MechFit.poly_edges(s):
					var a: Vector3 = ed[0]
					var b: Vector3 = ed[1]
					var c2 := RED if _dist(e["ref"], (a + b) * 0.5) > OVER_RED else col
					_seg(im, a, b, c2, 0.07, vd)
	im.surface_end()


func _seg(im: ImmediateMesh, a: Vector3, b: Vector3, col: Color, w: float, vd: Vector3) -> void:
	var d := b - a
	if d.length() < 1e-5:
		return
	var s := d.cross(vd).normalized() * w * 0.5
	im.surface_set_color(col)
	im.surface_add_vertex(a - s)
	im.surface_add_vertex(a + s)
	im.surface_add_vertex(b + s)
	im.surface_add_vertex(a - s)
	im.surface_add_vertex(b + s)
	im.surface_add_vertex(b - s)


func _dot(im: ImmediateMesh, c: Vector3, ax: Vector3, ay: Vector3, r: float, col: Color) -> void:
	im.surface_set_color(col)
	var n := 6
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		im.surface_add_vertex(c)
		im.surface_add_vertex(c + (ax * cos(a0) + ay * sin(a0)) * r)
		im.surface_add_vertex(c + (ax * cos(a1) + ay * sin(a1)) * r)


func _circle(im: ImmediateMesh, c: Vector3, r: float, ax: Vector3, ay: Vector3, col: Color, w: float, vd: Vector3) -> void:
	var n := 40
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		_seg(im, c + (ax * cos(a0) + ay * sin(a0)) * r, c + (ax * cos(a1) + ay * sin(a1)) * r, col, w, vd)


func _capsule(im: ImmediateMesh, s: Dictionary, col: Color, vd: Vector3, ref: Array) -> void:
	var a: Vector3 = s["a"]
	var b: Vector3 = s["b"]
	var r := float(s["r"])
	var ax := (b - a).normalized() if a.distance_to(b) > 1e-5 else Vector3.UP
	var u := ax.cross(Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := ax.cross(u)
	var w := 0.07
	for c: Vector3 in [a, b]:
		_ring(im, c, u, v, r, col, w, vd, ref)
	for k in 8:
		var ang := TAU * float(k) / 8.0
		var side := (u * cos(ang) + v * sin(ang)) * r
		var c2 := RED if _dist(ref, (a + b) * 0.5 + side) > OVER_RED else col
		_seg(im, a + side, b + side, c2, w, vd)
	for k in 4:
		var ang := PI * float(k) / 4.0
		var hdir := u * cos(ang) + v * sin(ang)
		for sgn: float in [1.0, -1.0]:
			var cc := b if sgn > 0.0 else a
			var m := 12
			for i in m:
				var t0 := PI * float(i) / m
				var t1 := PI * float(i + 1) / m
				var p0 := cc + (hdir * cos(t0) + ax * sgn * sin(t0)) * r
				var p1 := cc + (hdir * cos(t1) + ax * sgn * sin(t1)) * r
				var c3 := RED if _dist(ref, (p0 + p1) * 0.5) > OVER_RED else col
				_seg(im, p0, p1, c3, w, vd)


func _ring(im: ImmediateMesh, c: Vector3, u: Vector3, v: Vector3, r: float, col: Color, w: float, vd: Vector3, ref: Array) -> void:
	var n := 32
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		var p0 := c + (u * cos(a0) + v * sin(a0)) * r
		var p1 := c + (u * cos(a1) + v * sin(a1)) * r
		_seg(im, p0, p1, RED if _dist(ref, (p0 + p1) * 0.5) > OVER_RED else col, w, vd)


# --- Legend --------------------------------------------------------------------------------------------------

func _clear_hud() -> void:
	if _hud != null:
		_hud.queue_free()
		_hud = null


func _legend(ch: String, role: String, when: String, view: String, note: String, set_: Array, n_red: int) -> void:
	_clear_hud()
	_hud = CanvasLayer.new()
	add_child(_hud)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.65)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	_hud.add_child(panel)
	panel.position = Vector2(16, 16)
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	var title := Label.new()
	title.text = "%s  %s  %s" % [str(MechCatalog.chassis(ch)["name"]).to_upper(), role.to_upper(), "BEFORE (old colliders)" if when == "before" else "AFTER (tight fit)"]
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(1, 0.85, 0.3) if when == "before" else Color(0.4, 1.0, 0.6))
	vb.add_child(title)
	var sub := Label.new()
	sub.text = "%s view  |  %s" % [view, note]
	sub.add_theme_font_size_override("font_size", 22)
	vb.add_child(sub)
	var seen := {}
	for e: Dictionary in set_:
		var name_ := str(e.get("comp", "collider" if role != "shell" else "shell"))
		if seen.has(name_):
			continue
		seen[name_] = true
		vb.add_child(_swatch(e["color"], name_))
	vb.add_child(_swatch(RED, "stands off the mesh by > %.1f m (%d of the surface points)" % [OVER_RED, n_red]))


func _swatch(c: Color, text: String) -> HBoxContainer:
	var hb := HBoxContainer.new()
	var sw := ColorRect.new()
	sw.color = c
	sw.custom_minimum_size = Vector2(28, 20)
	hb.add_child(sw)
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", 20)
	hb.add_child(lb)
	return hb
