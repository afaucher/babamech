extends TestCase
## The chase camera under a ceiling (Wasp playtest 1, W1.2 / W1.5; ChaseCamera header and _ceiling_boom), every chassis:
## a flat room with a slab whose underside is at 22 m; a Wasp climbs (Space) and a Strider thrusts up into it, then
## lets go, with the camera looking well down (pitch -0.6) and driven every physics frame:
##  - the camera never ends above the slab's underside (less the near plane's corner distance);
##  - the boom eases in: the camera's offset from the feet changes by at most MAX_STEP m a frame (no snap);
##  - the boom flattens: the camera's elevation over the feet is lower at the ceiling than in the open;
##  - the probe sphere covers the near plane (probe_radius() > the near plane's corner distance at every FOV).

const UNDER := 22.0          ## m: the slab's underside
const MAX_STEP := 0.6        ## m per 60 Hz frame the camera may move relative to the feet
const FLATTEN := 0.04        ## rad the elevation must drop at the ceiling (0.15 for the 8 m / 5 m capsules before 2026-11-29)

var _bodies: Array[Node] = []


func _init() -> void:
	timeout_sec = 120.0


func _box(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	body.position = center
	add_child(body)
	_bodies.append(body)


func setup() -> void:
	_box(Vector3(0, -0.5, 0), Vector3(400, 1, 400))
	_box(Vector3(0, UNDER + 1.0, 0), Vector3(200, 2, 200))
	var cam := ChaseCamera.new()
	cam.fit_clearance = false
	add_child(cam)
	cam.set_process(false)   # driven below, once per physics frame, after the mech moved
	for f: float in [cam.base_fov, cam.zoom_fov, cam.fp_fov]:
		cam.fov = f
		var hh := cam.near * tan(deg_to_rad(f) * 0.5)
		var c := sqrt(cam.near * cam.near + hh * hh * (1.0 + pow(1600.0 / 900.0, 2.0)))
		check(cam.probe_radius() > c, "the probe sphere (%.3f m) covers the near plane's corner (%.3f m) at FOV %.0f" % [cam.probe_radius(), c, f])
	cam.fov = cam.base_fov
	for chassis: String in ["wasp", "strider"]:
		await _climb(cam, chassis, 0.1)   # 0.1 m: more than the near plane's corner distance (0.087 at 70 deg, 16:9)
	cam.queue_free()
	for b in _bodies:
		b.queue_free()
	finish()


func _climb(cam: ChaseCamera, chassis: String, corner: float) -> void:
	var m := MechSpawn.make("chicken", chassis, {}, 1)
	add_child(m)
	m.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 0.05, 30))
	m.velocity = Vector3.ZERO
	if m.hover_mode:
		m.set_landed(true)
	await frames(3)
	cam.target = m
	cam.reset_behind()
	cam.pitch = -0.6
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	for i in 5:
		cam._process(dt)
	cam.pitch = -0.6   # after the framing (apply_framing clamps it)
	cam._process(dt)
	var rel0 := cam.global_position - m.global_position
	var elev0 := _elev(rel0)
	var prev := rel0
	var max_step := 0.0
	var max_world := 0.0
	var prev_w := cam.global_position
	var max_y := -INF
	var elev_top := elev0
	var n := int(round(6.0 / dt))
	for i in n:
		var climbing := i < int(round(4.0 / dt))
		if m.hover_mode:
			m.climb_input = 1.0 if climbing else 0.0
		else:
			m.thrust_input = climbing
		await get_tree().physics_frame
		m.heat = 0.0
		cam._process(dt)
		var rel := cam.global_position - m.global_position
		max_step = maxf(max_step, (rel - prev).length())
		max_world = maxf(max_world, cam.global_position.distance_to(prev_w))
		prev = rel
		prev_w = cam.global_position
		max_y = maxf(max_y, cam.global_position.y)
		if i == int(round(4.0 / dt)) - 1:
			elev_top = _elev(rel)
	m.climb_input = 0.0
	m.thrust_input = false
	var feet_top := m.global_position.y
	print("[camera ceiling] %s: highest camera %.2f m (slab at %.1f), largest step %.3f m/frame relative to the feet, %.3f in the world, elevation %.1f -> %.1f deg, feet at the end %.2f" % [
		chassis, max_y, UNDER, max_step, max_world, rad_to_deg(elev0), rad_to_deg(elev_top), feet_top])
	check(max_y < UNDER - corner, "%s: the camera never ends above the slab's underside (highest %.2f m)" % [chassis, max_y])
	check(max_step <= MAX_STEP, "%s: the boom eases in, no snap (largest step %.3f m a frame relative to the feet)" % [chassis, max_step])
	check(max_world <= MAX_STEP, "%s: and in the world (largest step %.3f m a frame)" % [chassis, max_world])
	# (by at least FLATTEN: pressed against the slab the camera sits about body_top() + HEAD_MARGIN under it, so the taller
	# full-body collider of 2026-11-29, Strider 11.85 m / Wasp 8.07 m, leaves it less to flatten than the old capsule did)
	check(elev_top < elev0 - FLATTEN, "%s: the boom flattens under the ceiling (%.1f -> %.1f deg)" % [chassis, rad_to_deg(elev0), rad_to_deg(elev_top)])
	cam.target = null
	m.queue_free()
	await frames(2)


## The camera's elevation (rad) over the feet seen from the mech: atan of height over horizontal distance.
func _elev(rel: Vector3) -> float:
	return atan2(rel.y, Vector2(rel.x, rel.z).length())
