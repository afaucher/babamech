extends TestCase
## VISUAL: the entry bay and its crew slots (R2.31, docs/design/city-spine.md "As built: bulkhead doors"). The city lab on
## section seed 1, deck 0, mission doors, the entry door open (mission_phase=open). Shots in test_logs/shots/:
##   entry_bay_door_open   the lab's entry_door camera (as city-spine/door_entry_open.png): the door from the main road
##   entry_bay_inside      inside the bay from high in its far back corner, looking at the door over four Bulwark-sized
##                         markers in entry_bay_slots(4), each with a short strip along its facing
##   entry_bay_top         straight down (orthographic), ceiling and the bay's walls / roof hidden, floor kept: the bay,
##                         the four markers (seat 0..3: red, amber, green, blue) and their facings, the open floor between
##                         them and the door, the tram tunnel beside it
## The markers are this test's own meshes (no game look). Runs only under `.\test_runner.ps1 -Visual`.

const VISUAL := true
const SEAT_COLS := [Color(0.9, 0.2, 0.15), Color(0.95, 0.7, 0.1), Color(0.2, 0.8, 0.3), Color(0.2, 0.45, 0.95)]

var sc: ShotCheck


func setup() -> void:
	timeout_sec = 300.0
	sc = ShotCheck.new(self)
	if not ShotCheck.available():
		print("test_visual_entry_bay needs a renderer: run .\\test_runner.ps1 -Visual")
		finish()
		return
	var lab := LabRegistry.make("city") as CityLab
	lab.params["seed"] = 1.0
	lab.params["deck"] = 0.0
	for kv: Array in [["site", "stack"], ["mission", "doors"], ["mission_phase", "open"], ["camera", "entry_door"]]:
		lab.options[kv[0]] = kv[1]
	add_child(lab)
	await frames(20)
	var stack := lab.stack
	var mw := stack.mission
	if not check(mw != null and stack.spawn_in_bay(), "the stack has its mission world and entry bay"):
		finish()
		return
	var door := mw.door_nodes()[MissionWorld.ENTRY_ID] as MissionGateDoor
	var a := await sc.grab("entry_bay_door_open")
	sc.not_blank(a, Rect2(0.3, 0.2, 0.4, 0.6), "the entry door from the main road")

	# Markers: a Bulwark-sized capsule per slot and a strip along its facing.
	var slots := stack.entry_bay_slots(4)
	var e := mw.entry_door()
	var marks := Node3D.new()
	add_child(marks)
	for i in slots.size():
		var xf := slots[i]
		var col: Color = SEAT_COLS[i]
		var fwd := -xf.basis.z.normalized()
		var cap := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 3.6
		cm.height = 8.0
		cap.mesh = cm
		cap.material_override = _mat(col, 1.0)
		marks.add_child(cap)
		cap.global_transform = Transform3D(xf.basis, xf.origin + xf.basis.y * 4.3)
		# Its facing: a 6 m strip on the floor.
		var a0 := stack.to_deck_arc(xf.origin)
		var a1 := stack.to_deck_arc(xf.origin + fwd)
		var from2 := Vector2(float(a0["x"]), float(a0["s"]))
		var dir2 := (Vector2(float(a1["x"]), float(a1["s"])) - from2).normalized()
		marks.add_child(_strip(stack, int(e["deck"]), from2, dir2, 3.6 + 6.0, 0.6, 0.45, _mat(col.lightened(0.3), 1.0)))
	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 900.0
	add_child(cam)
	cam.make_current()
	var dx := door.global_transform
	cam.look_at_from_position(dx * Vector3(door.ix0 + 3.0, door.room_h - 1.5, -(door.bay_depth - 3.0)), dx * Vector3(-2.0, 0.0, -6.0), dx.basis.y.normalized())
	await frames(4)
	var b := await sc.grab("entry_bay_inside")
	sc.not_blank(b, Rect2(0.2, 0.3, 0.6, 0.6), "the bay with its four slot markers")

	# Top down: no ceilings, no bay walls / roof / light bars (its floor stays), no backdrop.
	for d in stack.decks:
		d.set_ceiling_visible(false)
		d.set_backdrop_visible(false)
	for n: String in ["Bay", "BayLights", "BayLightsOff"]:
		var m := door.get_node_or_null(n) as Node3D
		if m != null:
			m.visible = false
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 46.0
	var mid := dx * Vector3(door.icenter, 0.0, -(door.bay_depth * 0.5 - 4.0))
	var up := dx.basis.y.normalized()
	cam.look_at_from_position(mid + up * 150.0, mid, dx.basis.x.normalized())     # the bay's depth across the screen
	await frames(4)
	var c := await sc.grab("entry_bay_top")
	sc.not_blank(c, Rect2(0.2, 0.2, 0.6, 0.6), "the bay from above")
	finish()


## A flat strip `width` m wide, `h` m over the floor, from arc point from2 along arc direction dir2 for `run` m.
func _strip(stack: CityStack, deck: int, from2: Vector2, dir2: Vector2, run: float, width: float, h: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n2 := Vector2(-dir2.y, dir2.x) * width * 0.5
	var pieces := int(ceil(run / 1.0))
	for k in pieces:
		var pa := from2 + dir2 * run * float(k) / float(pieces)
		var pb := from2 + dir2 * run * float(k + 1) / float(pieces)
		var q := [stack.from_deck_arc(deck, (pa - n2).x, (pa - n2).y, h), stack.from_deck_arc(deck, (pa + n2).x, (pa + n2).y, h),
				stack.from_deck_arc(deck, (pb + n2).x, (pb + n2).y, h), stack.from_deck_arc(deck, (pb - n2).x, (pb - n2).y, h)]
		for t: Array in [[0, 1, 2], [0, 2, 3], [0, 2, 1], [0, 3, 2]]:
			for vi: int in t:
				st.add_vertex(q[vi])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	return mi


func _mat(col: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col, alpha)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.no_depth_test = false
	return m
