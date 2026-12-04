extends TestCase
## W2.4 (playtest: "if you shoot troops when dropping through the hole their corpse sticks in the air"). A ground unit
## killed in the air falls to the floor under it (EnemyBase._step_wreck_motion; cosmetic, every machine from where its own
## copy died). On a curved deck (RingFrame 120, world floor boxes at the origin where up is +Y):
##  (a) a trooper killed 12 m over the floor (a mech's CharacterBody3D in between, passed through) rests on the floor
##      within a few seconds; a tank too;
##  (b) a trooper killed halfway down a shaft (a kinematic roll_out path through the hole in deck 0's floor) rests on deck
##      1's floor 30 m below and is re-homed onto deck 1 (spawn_deck, ring);
##  (c) a puppet copy killed at the same point with the same last velocity rests where the host's unit rests;
##  (d) units killed standing on the floor (trooper, tank, strider) don't move at all;
##  (e) without physics (CombatWorld.use_physics false) a body killed in the air falls to its deck's plane;
##  turrets (static) never fall.

const DT := 1.0 / 60.0
const R0 := 120.0       ## deck 0's radius
const GAP := 30.0       ## m from deck 0's floor down to deck 1's
const HOLE := 5.0       ## m half-width of the shaft hole in deck 0's floor

var _bodies: Array[Node] = []


func setup() -> void:
	await _air_kill_lands()
	await _shaft_kill_lands_on_lower_deck()
	await _puppet_matches_host()
	await _standing_kill_stays()
	await _no_physics_fall()
	finish()


func _box(size: Vector3, at: Vector3, character: bool = false) -> Node3D:
	var body: PhysicsBody3D = CharacterBody3D.new() if character else StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	body.position = at
	add_child(body)
	_bodies.append(body)
	return body


## Deck 0's floor (top at y = 0) with a square hole of HOLE round the origin, and deck 1's floor GAP below.
func _decks() -> void:
	var w := 200.0
	var side := (w - HOLE * 2.0) * 0.5
	var off := HOLE + side * 0.5
	_box(Vector3(side, 1.0, w), Vector3(off, -0.5, 0.0))
	_box(Vector3(side, 1.0, w), Vector3(-off, -0.5, 0.0))
	_box(Vector3(HOLE * 2.0, 1.0, side), Vector3(0.0, -0.5, off))
	_box(Vector3(HOLE * 2.0, 1.0, side), Vector3(0.0, -0.5, -off))
	_box(Vector3(w, 1.0, w), Vector3(0.0, -GAP - 0.5, 0.0))


func _clear_bodies() -> void:
	for b in _bodies:
		if is_instance_valid(b):
			b.queue_free()
	_bodies.clear()


func _world(physics: bool, ring: RingFrame) -> CombatWorld:
	var w := CombatWorld.new()
	w.mission_seed = 7
	w.use_physics = physics
	w.ring = ring
	add_child(w)
	return w


func _squad(w: CombatWorld, ring: RingFrame) -> EnemySquad:
	var sq := EnemySquad.new()
	add_child(sq)
	sq.setup(w, null, ring)
	return sq


func _unit(type: String, id: String, w: CombatWorld, sq: EnemySquad, ring: RingFrame, at: Vector3,
		puppet: bool = false) -> EnemyBase:
	var e := EnemySpawner.make_enemy(type)
	e.configure(type, id, w, sq, ring, 7)
	e.ai_mode = "idle"
	e.puppet = puppet
	e.position = at
	sq.add_enemy(e)
	return e


func _kill(e: EnemyBase) -> void:
	if e.puppet:
		e.puppet_kill("core")
	else:
		e.apply_damage(99999.0, e.core_component(), "player1")


func _run(w: CombatWorld, secs: float) -> void:
	for _i in int(secs / DT):
		w.advance(DT)


func _teardown(nodes: Array) -> void:
	for n: Node in nodes:
		if is_instance_valid(n):
			n.queue_free()
	_clear_bodies()
	await frames(2)


func _air_kill_lands() -> void:
	var ring := RingFrame.new(R0)
	_box(Vector3(200.0, 1.0, 200.0), Vector3(0.0, -0.5, 0.0))
	var mech := _box(Vector3(3.0, 2.0, 3.0), Vector3(0.0, 5.0, 0.0), true)   # a mech under the falling body: passed through
	var w := _world(true, ring)
	var sq := _squad(w, ring)
	var tr := _unit("trooper_rifle", "fall_trooper", w, sq, ring, Vector3(0.0, 12.0, 0.0))
	var tk := _unit("tank", "fall_tank", w, sq, ring, Vector3(20.0, 9.0, 0.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(tr.global_position.y > 11.9, "trooper hangs 12 m over the floor before it dies (y %.2f)" % tr.global_position.y)
	_kill(tr)
	_kill(tk)
	check(tr.destroyed() and tk.destroyed(), "both killed in the air")
	var t_rest := -1.0
	var t := 0.0
	var max_y := tr.global_position.y
	while t < 5.0:
		w.advance(DT)
		t += DT
		max_y = maxf(max_y, tr.global_position.y)
		if t_rest < 0.0 and tr.global_position.y <= 0.001:
			t_rest = t
	near(tr.global_position.y, 0.0, 0.01, "dead trooper rests on the floor, not in the air (y %.3f)" % tr.global_position.y)
	near(tr.global_position.x, 0.0, 0.01, "it falls straight down (no velocity when it died)")
	check(t_rest > 0.0 and t_rest < 2.5, "it lands within 2.5 s (%.2f s; 12 m at %.1f m/s^2)" % [t_rest, Combat.GRAVITY])
	check(max_y <= 12.0 + 0.001, "it never rises")
	near(tk.global_position.y, 0.0, 0.01, "dead tank rests on the floor too (y %.3f)" % tk.global_position.y)
	check(not tr._wreck_dropping and not tk._wreck_dropping, "both falls finished")
	near(tr.ground_y, tr.global_position.dot(tr.up), 0.01, "its ground plane follows it down")
	await _teardown([sq, w, mech])


func _shaft_kill_lands_on_lower_deck() -> void:
	var r0 := RingFrame.new(R0)
	var r1 := CityStack.DeckRing.new(R0 + GAP, null)
	r1.offset = Vector3(0.0, -GAP, 0.0)   # the same axis as deck 0's, its floor GAP lower
	check(r1.axis_point().is_equal_approx(r0.axis_point()), "the two deck frames share the habitat axis")
	_decks()
	var w := _world(true, r0)
	var sq := _squad(w, r0)
	sq._deck_rings[1] = r1
	sq.deck_of = func(p: Vector3) -> int: return 0 if r1.dist_to_axis(p) <= R0 + 0.5 else 1
	var tr := _unit("trooper_rifle", "shaft_trooper", w, sq, r0, Vector3.ZERO)
	tr.wave = "test"   # awake whatever the crew (no crew here)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var path: Array[Vector3] = [Vector3(0.0, 0.0, -GAP)]   # (arc x, arc s, height over deck 0): down the shaft
	tr.roll_out(path)
	var guard := 0
	while tr.global_position.y > -GAP * 0.5 and guard < 1200:
		w.advance(DT)
		guard += 1
	var died_y := tr.global_position.y
	check(died_y < -10.0 and died_y > -20.0, "trooper is halfway down the shaft when it dies (y %.2f)" % died_y)
	check(tr.is_rolling_out(), "it was walking the kinematic shaft path")
	_kill(tr)
	_run(w, 4.0)
	near(tr.global_position.y, -GAP, 0.01, "dead trooper rests on deck 1's floor (y %.3f, not %.2f where it died)" %
		[tr.global_position.y, died_y])
	near(r1.height(tr.global_position), 0.0, 0.01, "at height 0 on deck 1's frame")
	eq(tr.spawn_deck, 1, "the wreck is re-homed onto deck 1")
	check(tr.ring == r1, "its frame is deck 1's")
	await _teardown([sq, w])


func _puppet_matches_host() -> void:
	var ring := RingFrame.new(R0)
	_box(Vector3(200.0, 1.0, 200.0), Vector3(0.0, -0.5, 0.0))
	var w := _world(true, ring)
	var sq := _squad(w, ring)
	var at := Vector3(0.0, 14.0, 0.0)
	var host := _unit("trooper_rifle", "host_trooper", w, sq, ring, at)
	var pup := _unit("trooper_rifle", "pup_trooper", w, sq, ring, at, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var vel := Vector3(2.5, -1.0, 1.5)   # the last velocity both copies saw (it keeps it, clamped)
	host._vis_vel = vel
	pup._vis_vel = vel
	host.global_position = at
	pup.global_position = at
	_kill(host)
	_kill(pup)
	check(host.destroyed() and pup.destroyed(), "host unit and puppet both dead")
	_run(w, 4.0)
	near(host.global_position.y, 0.0, 0.01, "host's dead trooper rests on the floor (y %.3f)" % host.global_position.y)
	near(pup.global_position.y, 0.0, 0.01, "puppet's dead trooper rests on the floor (y %.3f)" % pup.global_position.y)
	check(host.global_position.x > 1.0, "the body carried its sideways velocity (x %.2f)" % host.global_position.x)
	near(host.global_position.distance_to(pup.global_position), 0.0, 0.001,
		"the puppet rests exactly where the host's unit rests (%s vs %s)" % [pup.global_position, host.global_position])
	await _teardown([sq, w])


func _standing_kill_stays() -> void:
	var ring := RingFrame.new(R0)
	_box(Vector3(200.0, 1.0, 200.0), Vector3(0.0, -0.5, 0.0))
	var w := _world(true, ring)
	var sq := _squad(w, ring)
	var units: Array[EnemyBase] = []
	var specs := [["trooper_rifle", Vector3(-15.0, 0.0, 0.0)], ["tank", Vector3(0.0, 0.0, 0.0)],
		["strider", Vector3(15.0, 0.0, 0.0)], ["turret", Vector3(0.0, 0.0, 20.0)]]
	for sp: Array in specs:
		units.append(_unit(str(sp[0]), "stand_%s" % sp[0], w, sq, ring, sp[1] as Vector3))
	var tur := _unit("turret", "mount_turret", w, sq, ring, Vector3(0.0, 8.0, -20.0))   # a turret up on a mount
	await get_tree().physics_frame
	await get_tree().physics_frame
	var xf: Array[Transform3D] = []
	for e in units:
		xf.append(e.global_transform)
		_kill(e)
	var tur_xf := tur.global_transform
	_kill(tur)
	_run(w, 3.0)
	for i in units.size():
		var e := units[i]
		check(e.destroyed(), "%s killed standing" % e.enemy_type)
		check(e.global_transform.is_equal_approx(xf[i]), "%s killed standing doesn't move (%s -> %s)" %
			[e.enemy_type, xf[i].origin, e.global_position])
		check(not e._wreck_dropping, "%s never starts a fall" % e.enemy_type)
	check(tur.global_transform.is_equal_approx(tur_xf), "a turret on a mount stays on it (static)")
	await _teardown([sq, w])


func _no_physics_fall() -> void:
	var ring := RingFrame.new(R0)
	var w := _world(false, ring)
	var sq := _squad(w, ring)
	var at := ring.arc_to_world(0.0, 40.0, 9.0)   # on the curve (up is tilted), 9 m over the deck
	var tr := _unit("trooper_rifle", "nophys_trooper", w, sq, ring, at)
	var st := _unit("strider", "nophys_strider", w, sq, ring, ring.arc_to_world(10.0, 40.0, 0.0))
	await frames(1)
	var st_at := st.global_position
	_kill(tr)
	_kill(st)
	_run(w, 3.0)
	near(ring.height(tr.global_position), 0.0, 0.01, "without physics the body falls to its deck's plane (h %.3f)" %
		ring.height(tr.global_position))
	var a := ring.world_to_arc(tr.global_position)
	near(a.y, 40.0, 0.05, "straight down along the deck's up (arc s %.2f)" % a.y)
	check(st.global_position.is_equal_approx(st_at), "a strider killed on the deck plane doesn't move")
	await _teardown([sq, w])
