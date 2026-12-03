extends TestCase
## VISUAL: every hit volume and the movement collider of each playable chassis, drawn as wireframes over the
## semi-transparent mech, for review by eye. Run with .\test_runner.ps1 -Visual -TestName test_visual_hitboxes. Shots go
## to test_logs/shots/ and to docs/design/chassis-concepts/build/hitboxes/ (OUT): <chassis>_front / _side / _threequarter
## and a contact sheet <chassis>_sheet (the three views side by side).
##   - Each chassis in its default loadout, pilot chicken; the Strider and Bulwark standing, the Wasp hovering (lifted off,
##     no input: fans level).
##   - Hit volumes: PlayerTarget's hit spheres as bound to that mech (body spheres, the head's extras, one sphere per loaded
##     hardpoint), in world space (they are fixed in the mech's frame: none follows the rig). Each sphere is its outline
##     facing the camera plus a faint fill, coloured by component (legend top left; a label at each component's centre).
##   - The movement collider: every enabled CollisionShape3D under the MechController as it is in the tree (capsule and
##     any body boxes), thick WHITE lines.
##   - Orthographic camera, plain background, lines drawn without a depth test (everything shows through).
## Asserts only that the shots are not blank.

const VISUAL := true
const OUT := "res://docs/design/chassis-concepts/build/hitboxes"
const BG := Color(0.13, 0.14, 0.17)
const COLLIDER := Color(1.0, 1.0, 1.0)
const COMP_COLORS := {
	"torso": Color(1.0, 0.55, 0.1),
	"head": Color(1.0, 0.95, 0.15),
	"leg_l": Color(0.2, 0.6, 1.0),
	"leg_r": Color(1.0, 0.18, 0.25),
	"side_l": Color(0.62, 0.4, 1.0),
	"side_r": Color(1.0, 0.45, 0.85),
	"shoulder_l": Color(0.15, 0.95, 0.8),
	"shoulder_r": Color(0.55, 1.0, 0.35),
	"back": Color(0.85, 0.65, 0.4),
	"back_l": Color(0.85, 0.65, 0.4),
	"back_r": Color(0.6, 0.85, 0.95),
	"belly": Color(0.75, 1.0, 0.1),
}
const VIEWS := [["front", Vector3(0, 0, -1)], ["side", Vector3(1, 0, 0)], ["threequarter", Vector3(1, 0.55, -1)]]
const ORTHO := {"strider": 15.0, "bulwark": 13.5, "wasp": 14.0}

var sc: ShotCheck
var _lines: MeshInstance3D
var _mat: StandardMaterial3D
var _cam: Camera3D
var _labels: Array[Label3D] = []
var _hud: CanvasLayer


func _init() -> void:
	timeout_sec = 240.0


func setup() -> void:
	sc = ShotCheck.new(self)
	if not ShotCheck.available():
		print("test_visual_hitboxes needs a renderer: run .\\test_runner.ps1 -Visual")
		finish()
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.ambient_light_energy = 0.8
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
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.vertex_color_use_as_albedo = true
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.no_depth_test = true
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.render_priority = 10
	_lines = MeshInstance3D.new()
	_lines.mesh = ImmediateMesh.new()
	_lines.material_override = _mat
	_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lines)
	for ch: String in ["strider", "bulwark", "wasp"]:
		await _chassis(ch)
	finish()


func _chassis(ch: String) -> void:
	var lo: Dictionary = MechCatalog.chassis(ch)["default_loadout"]
	var world := CombatWorld.new()
	add_child(world)
	var mech := MechSpawn.make("chicken", ch, lo, 1)
	add_child(mech)
	await frames(5)
	if mech.hover_mode:
		mech.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 4.0, 0))
		mech.velocity = Vector3.ZERO
		mech.fans_alive = 2
		mech.set_landed(false)
	for i in 120:
		await get_tree().physics_frame
	if mech.hover_mode:
		print("[hitboxes] wasp hovering: grounded %s, y %.2f" % [str(mech.grounded()), mech.global_position.y])
	var pt := PlayerTarget.new()
	add_child(pt)
	pt.bind(world, mech, MechSpawn.rig_of(mech).model, "player1", 1)
	world.register(pt)
	pt.tick(0.0)
	for n in mech.find_children("*", "GeometryInstance3D", true, false):
		(n as GeometryInstance3D).transparency = 0.4
	var shapes := _collider_desc(mech)
	print("[hitboxes] %s collider: %s" % [ch, shapes])
	var centre := mech.global_position + mech.global_basis.y * (5.0 if ch != "wasp" else 3.5)
	var imgs: Array[Image] = []
	for v: Array in VIEWS:
		var vd := (v[1] as Vector3).normalized()
		_cam.size = float(ORTHO[ch])
		_cam.global_position = centre + vd * 60.0
		_cam.look_at(centre, Vector3.UP)
		_cam.global_position -= _cam.global_basis.x * _cam.size * (16.0 / 9.0) * 0.1   # the mech right of centre, clear of the legend
		_draw(pt, mech, vd)
		_legend(ch, str(v[0]), pt, shapes)
		await frames(3)
		var n := "%s_%s" % [ch, v[0]]
		var img := await sc.grab("hitboxes_" + n)
		if img != null:
			sc.not_blank(img, Rect2(0.2, 0.1, 0.6, 0.8), n)
			img.save_png(ProjectSettings.globalize_path("%s/%s.png" % [OUT, n]))
			imgs.append(img)
	if imgs.size() == VIEWS.size():
		var w := imgs[0].get_width()
		var h := imgs[0].get_height()
		var sheet := Image.create(w * imgs.size() / 2, h / 2, false, imgs[0].get_format())
		for i in imgs.size():
			var im := imgs[i].duplicate() as Image
			im.resize(w / 2, h / 2, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(im, Rect2i(0, 0, w / 2, h / 2), Vector2i(i * (w / 2), 0))
		sheet.save_png(ProjectSettings.globalize_path("%s/%s_sheet.png" % [OUT, ch]))
	_clear_labels()
	pt.queue_free()
	mech.queue_free()
	world.queue_free()
	await frames(3)


func _collider_desc(mech: MechController) -> String:
	var out: Array[String] = []
	for c in mech.get_children():
		if c is CollisionShape3D:
			var cs := c as CollisionShape3D
			var d := ""
			if cs.shape is CapsuleShape3D:
				var cap := cs.shape as CapsuleShape3D
				d = "capsule r %.2f h %.2f" % [cap.radius, cap.height]
			elif cs.shape is BoxShape3D:
				var b := cs.shape as BoxShape3D
				d = "box %.2f x %.2f x %.2f @ y %.2f" % [b.size.x, b.size.y, b.size.z, cs.position.y]
			else:
				d = cs.shape.get_class()
			out.append(d + (" (off)" if cs.disabled else ""))
	return ", ".join(out)


# --- Drawing -------------------------------------------------------------------------------------------------

func _draw(pt: PlayerTarget, mech: MechController, vd: Vector3) -> void:
	var im := _lines.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var right := Vector3.UP.cross(vd).normalized()
	if right.length() < 0.5:
		right = Vector3.RIGHT
	var upv := vd.cross(right).normalized()
	upv = -upv if upv.y < 0.0 else upv
	var spheres := pt.world_spheres()
	# faint fills first, then outlines, then the collider on top
	for s: Dictionary in spheres:
		var col: Color = COMP_COLORS.get(str(s["component"]), Color.WHITE)
		_disc(im, s["center"] as Vector3, float(s["radius"]), right, upv, Color(col, 0.10))
	for s: Dictionary in spheres:
		var col: Color = COMP_COLORS.get(str(s["component"]), Color.WHITE)
		_circle(im, s["center"] as Vector3, float(s["radius"]), right, upv, Color(col, 1.0), 0.045, vd)
	for c in mech.get_children():
		if not (c is CollisionShape3D) or (c as CollisionShape3D).disabled:
			continue
		var cs := c as CollisionShape3D
		var xf := cs.global_transform
		if cs.shape is CapsuleShape3D:
			_capsule(im, xf, cs.shape as CapsuleShape3D, vd)
		elif cs.shape is BoxShape3D:
			_box(im, xf, (cs.shape as BoxShape3D).size, vd)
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


func _circle(im: ImmediateMesh, c: Vector3, r: float, ax: Vector3, ay: Vector3, col: Color, w: float, vd: Vector3) -> void:
	var n := 40
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		_seg(im, c + (ax * cos(a0) + ay * sin(a0)) * r, c + (ax * cos(a1) + ay * sin(a1)) * r, col, w, vd)


func _disc(im: ImmediateMesh, c: Vector3, r: float, ax: Vector3, ay: Vector3, col: Color) -> void:
	var n := 32
	im.surface_set_color(col)
	for i in n:
		var a0 := TAU * float(i) / n
		var a1 := TAU * float(i + 1) / n
		im.surface_add_vertex(c)
		im.surface_add_vertex(c + (ax * cos(a0) + ay * sin(a0)) * r)
		im.surface_add_vertex(c + (ax * cos(a1) + ay * sin(a1)) * r)


func _capsule(im: ImmediateMesh, xf: Transform3D, cap: CapsuleShape3D, vd: Vector3) -> void:
	var r := cap.radius
	var half := maxf(cap.height * 0.5 - r, 0.0)
	var o := xf.origin
	var bx := xf.basis.x.normalized()
	var by := xf.basis.y.normalized()
	var bz := xf.basis.z.normalized()
	var w := 0.09
	for y: float in [-half, half]:
		_circle(im, o + by * y, r, bx, bz, COLLIDER, w, vd)
	for k in 8:
		var a := TAU * float(k) / 8.0
		var side := (bx * cos(a) + bz * sin(a)) * r
		_seg(im, o + side - by * half, o + side + by * half, COLLIDER, w, vd)
	for k in 4:   # meridian arcs over each cap
		var a := PI * float(k) / 4.0
		var h := bx * cos(a) + bz * sin(a)
		for sgn: float in [1.0, -1.0]:
			var cc := o + by * half * sgn
			var m := 16
			for i in m:
				var t0 := PI * float(i) / m
				var t1 := PI * float(i + 1) / m
				_seg(im, cc + (h * cos(t0) + by * sgn * sin(t0)) * r, cc + (h * cos(t1) + by * sgn * sin(t1)) * r, COLLIDER, w, vd)


func _box(im: ImmediateMesh, xf: Transform3D, size: Vector3, vd: Vector3) -> void:
	var h := size * 0.5
	var p: Array[Vector3] = []
	for i in 8:
		p.append(xf * Vector3(h.x * (1 if i & 1 else -1), h.y * (1 if i & 2 else -1), h.z * (1 if i & 4 else -1)))
	for e: Array in [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]:
		_seg(im, p[e[0]], p[e[1]], COLLIDER, 0.09, vd)


# --- Labels and legend ---------------------------------------------------------------------------------------

func _clear_labels() -> void:
	for l in _labels:
		l.queue_free()
	_labels.clear()
	if _hud != null:
		_hud.queue_free()
		_hud = null


func _legend(ch: String, view: String, pt: PlayerTarget, shapes: String) -> void:
	_clear_labels()
	# one label per component at the centre of its spheres, skipped when the component sits on the far side of the view
	var sums := {}
	var counts := {}
	var order: Array[String] = []
	for s: Dictionary in pt.world_spheres():
		var c := str(s["component"])
		if not sums.has(c):
			sums[c] = Vector3.ZERO
			counts[c] = 0
			order.append(c)
		sums[c] += s["center"] as Vector3
		counts[c] += 1
	var mid := pt.global_position
	var vd := (_cam.global_position - mid).normalized()
	for c: String in order:
		var p: Vector3 = sums[c] / float(counts[c])
		var flat := (p - mid)
		flat.y = 0.0
		if flat.dot(Vector3(vd.x, 0, vd.z).normalized()) < -0.8:
			continue   # behind the mech in this view (its mirror twin's label is in front)
		var l := Label3D.new()
		l.text = _label(ch, c)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.render_priority = 20
		l.outline_render_priority = 19
		l.font_size = 56
		l.outline_size = 14
		l.pixel_size = 0.0068
		l.modulate = (COMP_COLORS.get(c, Color.WHITE) as Color).lightened(0.25)
		l.outline_modulate = Color(0, 0, 0, 0.9)
		add_child(l)
		l.global_position = p + vd * 2.0
		_labels.append(l)
	_hud = CanvasLayer.new()
	add_child(_hud)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.6)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	_hud.add_child(panel)
	panel.position = Vector2(16, 16)
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	var title := Label.new()
	title.text = "%s  %s view  (default loadout%s)" % [MechCatalog.chassis(ch)["name"], view, ", hovering" if ch == "wasp" else ""]
	title.add_theme_font_size_override("font_size", 24)
	vb.add_child(title)
	for c: String in order:
		var hb := HBoxContainer.new()
		var sw := ColorRect.new()
		sw.color = COMP_COLORS.get(c, Color.WHITE)
		sw.custom_minimum_size = Vector2(26, 18)
		hb.add_child(sw)
		var lb := Label.new()
		lb.text = "%s  (%d spheres)" % [_label(ch, c), int(counts[c])]
		lb.add_theme_font_size_override("font_size", 18)
		hb.add_child(lb)
		vb.add_child(hb)
	var hb2 := HBoxContainer.new()
	var sw2 := ColorRect.new()
	sw2.color = COLLIDER
	sw2.custom_minimum_size = Vector2(26, 18)
	hb2.add_child(sw2)
	var lb2 := Label.new()
	lb2.text = "movement collider"
	lb2.add_theme_font_size_override("font_size", 18)
	hb2.add_child(lb2)
	vb.add_child(hb2)
	var foot := Label.new()
	foot.text = "collider: " + shapes.replace(", box", ",\n  box")
	foot.add_theme_font_size_override("font_size", 14)
	vb.add_child(foot)


func _label(ch: String, c: String) -> String:
	if ch == "wasp" and c == "leg_l":
		return "leg_l (left fan)"
	if ch == "wasp" and c == "leg_r":
		return "leg_r (right fan)"
	return c
