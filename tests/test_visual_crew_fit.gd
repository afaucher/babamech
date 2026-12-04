extends TestCase
## VISUAL: where four crew mechs stand in the entry bay, the exit bay and a lift car, drawn as the widest crew shell
## (CrewBody.widest_box: what every slot is spaced for) at each slot. The city lab on section seed 1, deck 0, mission
## doors, every door open (mission_phase=open). Shots in test_logs/shots/ (copied to docs/design/city-spine/ as
## bay4_* / liftcar_* before and after a fit change):
##   crewfit_bay        the entry bay straight down (orthographic, everything over 16 m above its floor clipped off),
##                      entry_bay_slots(4): seat 0..3 red, amber, green, blue, a strip along each facing
##   crewfit_exit       the exit bay the same way, exit_bay_slots(4) (facing in)
##   crewfit_car        the lab's lift car straight down (clipped 13 m over its floor), its bay_slots(4) (facing out)
##   crewfit_car_door   the same car from its plaza (the lab's mission_lift view), doors open, its bay_slots(2)
## The shells are this test's own translucent meshes (no game look): overlaps show as mixed colours. Runs only under
## `.\test_runner.ps1 -Visual`.

const VISUAL := true
const SEAT_COLS := [Color(0.9, 0.2, 0.15), Color(0.95, 0.7, 0.1), Color(0.2, 0.8, 0.3), Color(0.2, 0.45, 0.95)]

var sc: ShotCheck
var cam: Camera3D
var marks: Node3D


func setup() -> void:
	timeout_sec = 300.0
	sc = ShotCheck.new(self)
	if not ShotCheck.available():
		print("test_visual_crew_fit needs a renderer: run .\\test_runner.ps1 -Visual")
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
	cam = Camera3D.new()
	cam.far = 900.0
	add_child(cam)
	cam.make_current()

	# The entry bay, from above.
	var door := mw.door_nodes()[MissionWorld.ENTRY_ID] as MissionGateDoor
	_shells(stack.entry_bay_slots(4))
	var dx := door.global_transform
	_top(dx * Vector3((door.ix0 + door.ix1) * 0.5, 0.0, -(door.bay_depth * 0.5 - 3.0)), dx.basis.y.normalized(), dx.basis.x.normalized(),
			maxf(door.ix1 - door.ix0, door.bay_depth + 12.0) + 6.0, 16.0)
	await frames(4)
	var a := await sc.grab("crewfit_bay")
	sc.not_blank(a, Rect2(0.2, 0.2, 0.6, 0.6), "the entry bay from above")

	# The exit bay.
	var xd := mw.door_nodes().get(MissionWorld.EXIT_ID) as MissionGateDoor
	if check(xd != null, "there is an exit door"):
		_shells(mw.exit_bay_slots(4))
		var xx := xd.global_transform
		_top(xx * Vector3((xd.ix0 + xd.ix1) * 0.5, 0.0, -(xd.bay_depth * 0.5 - 3.0)), xx.basis.y.normalized(), xx.basis.x.normalized(),
				maxf(xd.ix1 - xd.ix0, xd.bay_depth + 12.0) + 6.0, 16.0)
		await frames(4)
		var b := await sc.grab("crewfit_exit")
		sc.not_blank(b, Rect2(0.2, 0.2, 0.6, 0.6), "the exit bay from above")

	# The lab's lift car, from above and from its plaza.
	var lid: Variant = lab.mission_lab._lift
	var lift := mw.door_nodes().get(lid) as MissionLiftDoor if lid != null else null
	if check(lift != null and lift.has_car, "the lab shows a lift with a car"):
		_shells(mw.bay_slots(lid, 4, true))
		var lx := lift.global_transform
		_top(lx * Vector3(0.0, 0.0, -lift.car_back * 0.5), lx.basis.y.normalized(), lx.basis.x.normalized(), lift.core_depth + 8.0, 13.0)
		await frames(4)
		var c := await sc.grab("crewfit_car")
		sc.not_blank(c, Rect2(0.2, 0.2, 0.6, 0.6), "the lift car from above")
		_shells(mw.bay_slots(lid, 2, true))
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.fov = 70.0
		cam.near = 0.05
		cam.look_at_from_position(lx * Vector3(-4.0, 6.0, 24.0), lx * Vector3(1.0, 4.0, -12.0), lx.basis.y.normalized())
		await frames(4)
		var e := await sc.grab("crewfit_car_door")
		sc.not_blank(e, Rect2(0.2, 0.2, 0.6, 0.6), "the lift car from its plaza")
	finish()


## The orthographic camera straight down on `mid` (`up`: the floor's up), `side` across the screen, `size` m tall in view,
## drawing only what is under `top` m over the floor.
func _top(mid: Vector3, up: Vector3, side: Vector3, size: float, top: float) -> void:
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = size
	cam.near = 150.0 - top
	cam.look_at_from_position(mid + up * 150.0, mid, side)


## The widest shell at each slot (seat colours, translucent) and a 6 m strip on the floor along its facing.
func _shells(slots: Array[Transform3D]) -> void:
	if marks != null:
		marks.queue_free()
	marks = Node3D.new()
	add_child(marks)
	var u := CrewBody.widest_box()
	for i in slots.size():
		var xf := slots[i]
		var col: Color = SEAT_COLS[i % SEAT_COLS.size()]
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = u.size
		box.mesh = bm
		box.material_override = _mat(col, 0.5)
		marks.add_child(box)
		box.global_transform = Transform3D(xf.basis, xf * (u.get_center() + Vector3(0.0, 0.3, 0.0)))
		var strip := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.6, 0.3, 6.0)
		strip.mesh = sm
		strip.material_override = _mat(col.lightened(0.4), 1.0)
		marks.add_child(strip)
		strip.global_transform = Transform3D(xf.basis, xf * Vector3(0.0, 0.4, u.position.z - 3.0))


func _mat(col: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(col, alpha)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m
