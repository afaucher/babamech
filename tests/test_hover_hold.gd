extends TestCase
## The Wasp's height hold relative to the deck floor (Wasp playtest 1, W1.1 / W1.2; MechController header "HEIGHT HOLD").
## Flat world (+Y up, the deck floor at y 0: MechController._level), a real Wasp, real physics frames:
##  - over a 14 m building at a 6 m set height: rises before the roof's edge only to hover_height over the roof (not by
##    its set height), never touches the building, drops back to 6 m after; set_height() stays 6 the whole way;
##  - over a pit (a shaft-like hole 48 m deep) it keeps its set height (does not sink into it);
##  - no oscillation: 3 s of hold at a set height wanders under 2 cm;
##  - Space / Ctrl change the set height (released where braking stops it), nothing else does; a take-off released
##    low sets hover_height;
##  - under a slab: the hold keeps the camera's room (ChaseCamera.hold_clearance) under it, a release near the slab sets
##    the height there; the pilot's climb still goes up to HEAD_MARGIN under it; a building whose roof + hover_height is
##    above the camera's room lifts it no closer than HEAD_MARGIN, and it comes back down after.

var w: MechController
var _bodies: Array[Node] = []


func _init() -> void:
	timeout_sec = 240.0


func _box(center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	body.position = center
	add_child(body)
	_bodies.append(body)
	return body


func _dt() -> float:
	return 1.0 / float(Engine.physics_ticks_per_second)


func _steps(sec: float) -> int:
	return int(round(sec / _dt()))


func _inputs(mv: Vector2 = Vector2.ZERO, climb: float = 0.0) -> void:
	w.move_input = mv
	w.climb_input = climb
	w.running = false
	w.turn_input = 0.0


func _place(at: Vector3, landed: bool) -> void:
	_inputs()
	w.global_transform = Transform3D(Basis.IDENTITY, at)   # facing -Z
	w.velocity = Vector3.ZERO
	w.reset_heat()
	w.fans_alive = 2
	w.set_landed(landed)
	await frames(2)
	w.velocity = Vector3.ZERO


func _run(sec: float) -> void:
	for i in _steps(sec):
		await get_tree().physics_frame
		w.heat = 0.0


func setup() -> void:
	# Floor at y 0 with a 20 x 20 m pit at (200, -200) whose bottom is 48 m down (a shaft to the deck below).
	_box(Vector3(0, -0.5, 105), Vector3(800, 1, 590))      # z -190 .. 400
	_box(Vector3(0, -0.5, -305), Vector3(800, 1, 190))     # z -400 .. -210
	_box(Vector3(-105, -0.5, -200), Vector3(590, 1, 20))   # x -400 .. 190
	_box(Vector3(305, -0.5, -200), Vector3(190, 1, 20))    # x 210 .. 400
	_box(Vector3(200, -48.5, -200), Vector3(60, 1, 60))
	w = MechSpawn.make("chicken", "wasp", {}, 1)
	add_child(w)
	w.global_position = Vector3.ZERO
	await frames(5)
	check(w.hover_mode, "a Wasp")
	near(w.cam_room, ChaseCamera.hold_clearance("wasp"), 1e-6, "cam_room is the camera's pivot + margin (%.2f)" % w.cam_room)
	near(ChaseCamera.hold_clearance("wasp"), float(ChaseCamera.CHASSIS_FRAMING["wasp"]["height"]) + ChaseCamera.HOLD_CEILING_ROOM,
		1e-6, "hold_clearance reads the Wasp framing")
	await _building()
	await _pit()
	await _set_by_input()
	await _slab()
	await _door()
	for b in _bodies:
		b.queue_free()
	finish()


## Flying over a 14 m building (30 x 20 m) at a 6 m set height, open sky.
func _building() -> void:
	var blk := _box(Vector3(0, 7, 120), Vector3(30, 14, 20))   # near face at z 130, far face at z 110
	await _place(Vector3(0, 6, 220), false)
	_inputs(Vector2(0, 1))
	var hit := false
	var top := -INF
	var edge := INF
	var set_err := 0.0
	var ys: Array[float] = []
	for i in _steps(12.0):
		await get_tree().physics_frame
		w.heat = 0.0
		var p := w.global_position
		if i > 3:
			set_err = maxf(set_err, absf(w.set_height() - 6.0))
		for c in w.get_slide_collision_count():
			hit = hit or w.get_slide_collision(c).get_collider() == blk
		if p.z < 130.0 + 2.2 and p.z > 110.0 - 2.2:
			edge = minf(edge, p.y - 14.0)
		if p.z < 140.0 and p.z > 100.0:
			top = maxf(top, p.y)
		if p.z < 80.0:
			ys.append(p.y)
	_inputs()
	print("[hold] over a 14 m roof at a 6 m set height: highest %.2f m (roof + %.2f), edge clearance %.2f m, set height err %.3f" % [
		top, top - 14.0, edge, set_err])
	check(not hit, "flies over the building without touching it")
	check(edge > 1.0, "rises before the roof's edge, not into it (clearance %.2f m)" % edge)
	check(top < 14.0 + w.hover_height + 0.5, "rises only to hover_height over the roof, not by its set height (top %.2f)" % top)
	check(set_err < 1e-3, "the building never changes the set height (err %.4f)" % set_err)
	near(w.global_position.y, 6.0, 0.15, "back at its 6 m set height after (%.2f)" % w.global_position.y)
	var flips := 0
	for i in range(2, ys.size()):
		var a := ys[i - 1] - ys[i - 2]
		var b := ys[i] - ys[i - 1]
		if absf(a) > 1e-3 and absf(b) > 1e-3 and signf(a) != signf(b):
			flips += 1
	check(flips <= 1, "settles back without oscillating (%d sign flips)" % flips)
	near(w.deck_height(), w.global_position.y, 1e-4, "deck_height is the height over the deck floor (y 0 in a flat world)")


## Over the pit: the surface under it drops 48 m, the hold stays at its set height.
func _pit() -> void:
	await _place(Vector3(200, 6, -160), false)
	_inputs(Vector2(0, 1))
	var lo := INF
	var over := false
	for i in _steps(5.0):
		await get_tree().physics_frame
		w.heat = 0.0
		var p := w.global_position
		if absf(p.z + 200.0) < 8.0:
			over = true
			lo = minf(lo, p.y)
			check(w.altitude() > 40.0, "the surface under it is the pit's bottom (%.1f m down)" % w.altitude()) if absf(p.z + 200.0) < 1.0 else null
	_inputs()
	check(over, "passed over the pit")
	check(lo > 5.85, "keeps its 6 m set height over the pit, does not sink into it (lowest %.2f)" % lo)


func _set_by_input() -> void:
	# Climb 1 s from a 6 m hold: the set height becomes where it stops.
	await _place(Vector3(-200, 6, 200), false)
	await _run(1.0)
	_inputs(Vector2.ZERO, 1.0)
	await _run(1.0)
	_inputs()
	await _run(2.0)
	var h1 := w.global_position.y
	check(h1 > 12.0, "climbing raised it (%.2f)" % h1)
	near(w.set_height(), h1, 0.1, "released: the set height is where it stopped (%.2f vs %.2f)" % [w.set_height(), h1])
	# Hold steady: no wander.
	var y0 := w.global_position.y
	var wander := 0.0
	for i in _steps(3.0):
		await get_tree().physics_frame
		wander = maxf(wander, absf(w.global_position.y - y0))
	check(wander < 0.02, "holds without oscillating (wander %.4f m over 3 s)" % wander)
	# Descend 0.6 s: lower.
	_inputs(Vector2.ZERO, -1.0)
	await _run(0.6)
	_inputs()
	await _run(2.0)
	var h2 := w.global_position.y
	check(h2 < h1 - 3.0, "descending lowered it (%.2f)" % h2)
	near(w.set_height(), h2, 0.1, "the set height follows (%.2f)" % w.set_height())
	# A take-off tap from landed: hover_height.
	await _place(Vector3(-200, 0.05, 260), true)
	_inputs(Vector2.ZERO, 1.0)
	await frames(3)
	_inputs()
	await _run(3.0)
	near(w.global_position.y, w.hover_height, 0.15, "a take-off tap settles at hover_height (%.2f)" % w.global_position.y)
	near(w.set_height(), w.hover_height, 0.05, "and that is the set height (%.2f)" % w.set_height())


## Under a slab whose underside is at 30 m.
func _slab() -> void:
	var under := 30.0
	_box(Vector3(-200, under + 1.0, -100), Vector3(160, 2, 200))   # x -280..-120, z -200..0
	var cap_room := ChaseCamera.hold_clearance("wasp")
	var cam_feet := under - cap_room   # the feet level that leaves the camera its room
	var head_feet := under - 5.0 - MechController.HEAD_MARGIN
	# The pilot climbs to the slab: up to HEAD_MARGIN, closer than the camera's room.
	await _place(Vector3(-200, 0.05, -40), true)
	_inputs(Vector2.ZERO, 1.0)
	await _run(6.0)
	var climbed := w.global_position.y
	check(climbed > cam_feet + 1.0 and climbed <= head_feet + 0.1,
		"Space climbs past the camera's room up to HEAD_MARGIN under the slab (feet %.2f, camera room at %.2f, head at %.2f)" % [
		climbed, cam_feet, head_feet])
	_inputs()
	await _run(4.0)
	near(w.global_position.y, cam_feet, 0.15, "released, the hold keeps the camera's room (feet %.2f, want %.2f)" % [
		w.global_position.y, cam_feet])
	near(w.set_height(), cam_feet, 0.05, "and the set height is there (%.2f)" % w.set_height())
	# A set height below the camera's room: flying over a 20 m block under the slab lifts it to hover_height over the
	# roof (23 m, above the camera's room at %.1f) but no closer than HEAD_MARGIN, then back down.
	_box(Vector3(-200, 10, -100), Vector3(40, 20, 20))   # near face z -90, far face z -110
	await _place(Vector3(-200, 8, -20), false)
	_inputs(Vector2(0, 1))
	var top := -INF
	var vmax := 0.0
	var touched_slab := false
	for i in _steps(9.0):
		await get_tree().physics_frame
		w.heat = 0.0
		top = maxf(top, w.global_position.y)
		vmax = maxf(vmax, absf(w.velocity.y))
		for c in w.get_slide_collision_count():
			touched_slab = touched_slab or w.get_slide_collision(c).get_normal().y < -0.5
		if w.global_position.z < -175.0:
			break
	_inputs()
	print("[hold] under a 30 m slab over a 20 m block: highest feet %.2f (camera room %.2f, head %.2f), vmax %.1f" % [
		top, cam_feet, head_feet, vmax])
	check(not touched_slab, "never touches the slab")
	check(top > cam_feet and top <= head_feet + 0.05, "the roof's clearance may take it past the camera's room, up to HEAD_MARGIN (%.2f)" % top)
	await _run(3.0)
	near(w.global_position.y, 8.0, 0.2, "and back at its 8 m set height after (%.2f)" % w.global_position.y)


## Environment's W1.6 audit (2026-11-28, seeds 72245 / 1 / 7): flying into the exit door from the street the old
## look-ahead stopped at the wall above the door, its last probe landed on the lintel's top (2.4 m out into the street)
## and the Wasp climbed into the wall for good. A wall up to a 30 m slab with a 13 x 13 m door (the game's road doors
## since W1.6; the Wasp's 8.07 m full body at its 3 m hold fits under 13 m: 9 m no longer does) and a lintel 1.5 m deep
## sticking out 2.4 m over the door.
func _door() -> void:
	var cx := 150.0
	var wz := 250.0   # the wall's street face; the room behind it is at z < wz
	var dh := 13.0    # the door's height
	_box(Vector3(cx, 31.0, 240.0), Vector3(100, 2, 180))                 # slab, underside at 30, z 150 .. 330
	_box(Vector3(cx - 28.25, 15.0, wz - 1.0), Vector3(43.5, 30, 2))      # wall left of the door (x 100 .. 143.5)
	_box(Vector3(cx + 28.25, 15.0, wz - 1.0), Vector3(43.5, 30, 2))      # wall right of it (x 156.5 .. 200)
	_box(Vector3(cx, (dh + 30.0) * 0.5, wz - 1.0), Vector3(13, 30.0 - dh, 2))   # over the door, up to the slab
	_box(Vector3(cx, dh + 0.75, wz + 1.2), Vector3(17, 1.5, 2.4))        # the lintel, out into the street
	await _place(Vector3(cx, 0.05, wz + 40.0), true)
	_inputs(Vector2.ZERO, 1.0)
	await frames(15)   # the repro's take-off: a short climb from landed
	_inputs()
	await _run(2.5)
	var hold := w.global_position.y
	_inputs(Vector2(0, 1))
	var hi := -INF
	var inside := false
	for i in _steps(8.0):
		await get_tree().physics_frame
		w.heat = 0.0
		var p := w.global_position
		if p.z < wz + 8.0:
			hi = maxf(hi, p.y)
		if p.z < wz - 12.0:
			inside = true
			break
	_inputs()
	print("[hold] into a 13 x 13 m door under a 2.4 m lintel ledge: hold %.2f, highest feet near the wall %.2f, inside %s (z %.1f)" % [
		hold, hi, str(inside), w.global_position.z])
	check(inside, "flies in through the door from the street (z %.1f)" % w.global_position.z)
	check(hi < hold + 0.5, "the ledge on the wall it flies into never lifts it (highest feet %.2f, hold %.2f)" % [hi, hold])
