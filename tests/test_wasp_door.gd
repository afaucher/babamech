extends TestCase
## A Wasp flies in through the open EXIT door from the street (Environment's W1.6 audit repro, 2026-11-28; the hover hold's
## look-ahead, MechController._surface_alt). In the real stack and mission world for seeds SEEDS: a Wasp landed on the
## street 30 m out from the door on its centre line, facing in, takes off with a short climb (hold at hover_height) and
## flies straight in. It must get 10 m past the wall into the bay within 12 s, and never climb more than 0.5 m over its
## hold near the wall (the old look-ahead's last probe landed on the lintel's top, 2.4 m out into the street, and lifted
## it into the wall above the door for good). Independent of the door's size (doors are being enlarged): only the hold
## at hover_height must fit under the opening, which is checked first.

const SEEDS := [72245, 1, 7]


func _init() -> void:
	timeout_sec = 300.0


func setup() -> void:
	for seed_: int in SEEDS:
		await _seed(seed_)
	finish()


func _seed(seed_: int) -> void:
	var sec := SectionPlan.make({"seed": seed_})
	var stack := CityStack.new()
	add_child(stack)
	stack.build(sec)
	for d in stack.decks:
		d.props.set_physics_process(false)
	var mw := stack.setup_mission(MissionLab.make_plan(stack))
	mw.advance_to(maxf(mw.now, MissionWorld.OPENING + 1.0) + 1.0)
	mw.open_source(MissionWorld.EXIT_ID, mw.now, 1.0e6, mw.now)
	mw.advance_to(mw.now + MissionWorld.OPENING + 1.0)
	for i in 3:
		await get_tree().physics_frame
	var xd := mw.door_nodes().get(MissionWorld.EXIT_ID) as MissionGateDoor
	if not check(xd != null, "seed %d: an exit door" % seed_):
		stack.queue_free()
		return
	var deck := int(mw.exit_door()["deck"])
	var m := MechSpawn.make("chicken", "wasp", {}, 1)
	m.ring = stack.ring()
	add_child(m)
	var a := xd.arc(0.0, -30.0)
	var pos := stack.from_deck_arc(deck, a.x, a.y, 0.3)
	var fz := -xd.global_transform.basis.z.normalized()
	m.global_transform = Transform3D(stack.ring().basis_at(pos, fz), pos)
	m.velocity = Vector3.ZERO
	await frames(4)
	m.set_landed(true)
	for i in 40:
		await get_tree().physics_frame
	m.climb_input = 1.0
	for i in 15:
		await get_tree().physics_frame
	m.climb_input = 0.0
	for i in 150:
		await get_tree().physics_frame
	var inv := xd.global_transform.affine_inverse()
	var hold := (inv * m.global_position).y
	var cap_h := m.body_top()   # the whole body (comb included), not the walking capsule
	check(hold + cap_h < xd.gh, "seed %d: the Wasp's hold (feet %.2f + %.1f m body) fits under the door (%.2f m)" % [seed_, hold, cap_h, xd.gh])
	near(m.deck_height(), m.hover_height, 0.2, "seed %d: the take-off tap holds hover_height over the deck floor (deck_height %.2f)" % [seed_, m.deck_height()])
	near(m.set_height(), m.hover_height, 0.05, "seed %d: and that is the set height (%.2f)" % [seed_, m.set_height()])
	m.move_input = Vector2(0, 1)
	var hi := -INF
	var inside := false
	var steps := 0
	while steps < 60 * 12:
		await get_tree().physics_frame
		m.heat = 0.0
		steps += 1
		var l := inv * m.global_position
		if l.z > -CityWalls.WALL_THICK - 3.0 and l.z < xd.frame_out + 6.0:
			hi = maxf(hi, l.y)
		if l.z < -CityWalls.WALL_THICK - 10.0:
			inside = true
			break
	m.move_input = Vector2.ZERO
	print("[wasp door] seed %d: hold %.2f m, highest feet at the door %.2f m (door %.2f m), %s after %.1f s" % [seed_, hold, hi, xd.gh,
		"INSIDE" if inside else "STOPPED at z %.1f" % (inv * m.global_position).z, steps / 60.0])
	check(inside, "seed %d: the Wasp flies in through the exit door from the street" % seed_)
	check(hi < hold + 0.5, "seed %d: it never climbs at the door (highest feet %.2f, hold %.2f)" % [seed_, hi, hold])
	m.queue_free()
	stack.queue_free()
	for i in 3:
		await get_tree().process_frame
