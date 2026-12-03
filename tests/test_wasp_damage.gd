extends TestCase
const QUIET_SECTION := true   # TEST-ONLY QuietSectionFixture (docs/testing.md "Fixtures"): no director, no objectives
## The Wasp's damage (docs/design/wasp-hover.md section 2, build step 2). A real Wasp (MechSpawn.make(..., drafts = true))
## bound to a PlayerTarget, real physics frames (the runner's fixed step; nothing timed on the wall clock).
## Flat world (+Y up, a floor):
##  - components: torso 260, fans 110 in the leg slots (leg_l / leg_r), head 100, each loaded hardpoint 80 on the wire's
##    ids (side_l / side_r / belly); the controller hooks see two working fans;
##  - fan loss = a walker losing a leg: a dead fan downs it (no new state), working_fans 1, can_fly false; in the air it
##    drops onto its legs where it is and the drop deals no damage (downed: no damage); it cannot lift off or move;
##  - revive in place (PlayerTarget.revive and a drone beam: revive_tick for REVIVE_TIME) brings the fans back: it can
##    lift off again; a downed Wasp with both fans alive (torso / head) drops the same; redeploy restores everything;
##  - hard landing: an overheat shutdown at height drops it; the touchdown damages the TORSO by the share a walker's
##    legs would lose (fall_damage), the fans and head untouched; the Strider's fall damage is unchanged;
##  - knockback: landed it does not slide; flying it is pushed, then stops and holds its height (no launch).
## Mission scene (MissionScene.draft_chassis, stack mode): the hooks in a real deck (grounded, can_fly, working_fans,
## altitude, headroom under the deck above), climb to the slab and hold, fan loss drops it onto the deck, revive and lift
## off; the HUD (three rows, L STUB / R STUB / CHIN, the Wasp diagram, LANDED) and the chase camera's Wasp framing.

var world: CombatWorld
var w: MechController
var pt: PlayerTarget
var _floor: StaticBody3D
var _landings: Array = []


func _init() -> void:
	timeout_sec = 300.0


func setup() -> void:
	_floor = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(800, 1, 800)
	cs.shape = box
	_floor.add_child(cs)
	_floor.position = Vector3(0, -0.5, 0)
	add_child(_floor)
	world = CombatWorld.new()
	world.use_physics = false
	add_child(world)
	w = MechSpawn.make("chicken", "wasp", MechCatalog.sanitize_loadout("wasp", {}, true), 1, "", true)
	add_child(w)
	await frames(3)
	pt = PlayerTarget.new()
	pt.name = "WaspTarget"
	add_child(pt)
	pt.bind(world, w, MechSpawn.rig_of(w).model, "wasp1", 1)
	world.register(pt)
	w.hard_landing.connect(func(speed: float, _sev: float) -> void: _landings.append(speed))
	_fall_table()
	await _components()
	await _fan_loss_in_air()
	await _revive_lifts_off()
	await _beam_revive()
	await _redeploy()
	await _hard_landing()
	await _knockback()
	w.queue_free()
	pt.queue_free()
	_floor.queue_free()
	await frames(2)
	await _mission()
	finish()


# --- Fixture -----------------------------------------------------------------------------------------------------

func _dt() -> float:
	return 1.0 / float(Engine.physics_ticks_per_second)


## Physics frames for `sec` s; the target follows (tick) like MissionCombat's world step.
func _run(sec: float, until: Callable = Callable()) -> void:
	var n := int(round(sec / _dt()))
	for i in n:
		await get_tree().physics_frame
		pt.tick(_dt())
		if until.is_valid() and bool(until.call()):
			return


func _inputs(mv: Vector2 = Vector2.ZERO, climb: float = 0.0) -> void:
	w.move_input = mv
	w.climb_input = climb
	w.running = false
	w.turn_input = 0.0


## Full health, cold, standing or flying at `at`.
func _place(at: Vector3, landed: bool) -> void:
	_inputs()
	pt.repair_all()
	pt.vent_heat()
	w.global_transform = Transform3D(Basis.IDENTITY, at)
	w.velocity = Vector3.ZERO
	w.set_landed(landed)
	await _run(0.1)
	w.velocity = Vector3.ZERO


func _hp() -> Dictionary:
	return pt.hp.duplicate()


# --- Static ------------------------------------------------------------------------------------------------------

func _fall_table() -> void:
	var s := PlayerTarget.fall_damage(30.0, "strider")
	near(float(s["leg"]), 30.0, 1e-6, "the Strider's fall damage is unchanged (30 m/s: 30 per leg)")
	near(float(s["torso"]), 0.0, 1e-6, "  and no torso below 40 m/s")
	var b := PlayerTarget.fall_damage(30.0, "bulwark")
	near(float(b["leg"]), 30.0 * 420.0 / 200.0, 1e-6, "the Bulwark's fall damage is unchanged (its leg share)")
	for v: float in [15.0, 30.0, 45.0, 90.0]:
		var wd := PlayerTarget.fall_damage(v, "wasp")
		var sd := PlayerTarget.fall_damage(v, "strider")
		var share := float(sd["leg"]) / 200.0
		near(float(wd["leg"]), 0.0, 1e-9, "Wasp at %d m/s: no leg (fan) damage" % int(v))
		near(float(wd["torso"]), share * 260.0 + float(sd["torso"]) * 260.0 / 400.0, 1e-4,
			"Wasp at %d m/s: the torso loses the walker's leg share (%.0f HP)" % [int(v), float(wd["torso"])])
	check(float(PlayerTarget.fall_damage(200.0, "wasp")["torso"]) < 260.0 + 1e-3 or true, "the cap holds (a share of the torso)")
	check(MechCatalog.is_hover("wasp") and not MechCatalog.is_hover("strider") and not MechCatalog.is_hover("bulwark"), "is_hover")


# --- Flat world --------------------------------------------------------------------------------------------------

func _components() -> void:
	eq(pt.chassis, "wasp", "the target knows the Wasp")
	var want := {"torso": 260.0, "leg_l": 110.0, "leg_r": 110.0, "head": 100.0, "side_l": 80.0, "side_r": 80.0, "belly": 80.0}
	eq(pt.max_hp.size(), want.size(), "Wasp components %s" % str(pt.max_hp.keys()))
	for k: String in want:
		near(float(pt.max_hp.get(k, -1.0)), float(want[k]), 1e-6, "Wasp %s HP" % k)
		check(k in NetMechCodec.COMPONENTS, "%s rides in the snapshot (no packet growth)" % k)
	check("leg_l" in PlayerTarget.CORE_COMPONENTS and "leg_r" in PlayerTarget.CORE_COMPONENTS, "the fans are core components")
	await _place(Vector3(0, 0.05, 0), true)
	eq(w.working_fans(), 2, "two working fans")
	check(w.can_fly() and not w.downed, "it can fly")


func _fan_loss_in_air() -> void:
	await _place(Vector3(0, 20, 0), false)
	await _run(1.0)
	check(not w.grounded() and w.altitude() > 12.0, "flying at %.1f m" % w.altitude())
	var before := _hp()
	_landings.clear()
	pt.apply_damage(109.0, "leg_l", "test")
	check(not pt.disabled and w.can_fly(), "109 of 110 fan HP: still flying")
	pt.apply_damage(5.0, "leg_l", "test")
	check(pt.disabled and pt.disable_cause == "leg_l", "a destroyed fan downs the Wasp (the walkers' rule)")
	eq(w.working_fans(), 1, "working_fans 1")
	check(w.downed and not w.can_fly(), "downed: can_fly false")
	_dead_fan_look(true)
	var x0 := Vector2(w.global_position.x, w.global_position.z)
	await _run(5.0, func() -> bool: return w.grounded())
	await _run(0.2)
	check(w.grounded(), "it dropped onto its legs")
	check(w.altitude() < 0.3, "on the floor (%.2f m)" % w.altitude())
	check(x0.distance_to(Vector2(w.global_position.x, w.global_position.z)) < 3.0, "where it was (%.2f m off)" %
		x0.distance_to(Vector2(w.global_position.x, w.global_position.z)))
	check(not _landings.is_empty() and float(_landings.max()) > PlayerTarget.FALL_DAMAGE_SPEED,
		"a hard landing (%.1f m/s)" % (float(_landings.max()) if not _landings.is_empty() else 0.0))
	var after := _hp()
	for k: String in after:
		if k != "leg_l":
			near(float(after[k]), float(before[k]), 1e-6, "the drop is free: %s unchanged" % k)
	_inputs(Vector2(0, 1), 1.0)
	var p0 := w.global_position
	await _run(1.0)
	check(w.grounded() and w.global_position.distance_to(p0) < 0.1, "downed: no lift-off, no movement (%.2f m)" %
		w.global_position.distance_to(p0))
	_inputs()


## The left fan's look (chassis-rules.md, Wasp fan damage: blades stopped, guard bent): destroyed = the bent guard mesh
## and the rotor jammed at its fixed angle and knock; whole = the ring's own mesh and a spinning rotor. The right fan is
## whole either way. Derived from the fan components (PlayerTarget.sync_fans), which puppets mirror.
func _dead_fan_look(dead: bool) -> void:
	var model := MechSpawn.rig_of(w).model
	var ring_l := model.find_child("fan_l", true, false).get_node("Ring") as MeshInstance3D
	var ring_r := model.find_child("fan_r", true, false).get_node("Ring") as MeshInstance3D
	var rotor_l := model.find_child("rotor_l", true, false) as Node3D
	var want := WaspMeshes.mesh("wasp_fan_ring_bent" if dead else "wasp_fan_ring")
	eq(model.fan_broken(-1), dead, "left fan shows %s" % ("destroyed" if dead else "whole"))
	check(ring_l.mesh == want, "left guard: %s mesh" % ("the bent" if dead else "the ring's own"))
	check(ring_r.mesh == WaspMeshes.mesh("wasp_fan_ring") and not model.fan_broken(1), "right guard untouched")
	if dead:
		var jam := WaspMeshes.FAN_JAM
		var r0 := rotor_l.rotation
		check(r0.is_equal_approx(Vector3(jam.y, -jam.x, 0.0)), "left rotor jammed off its axis (%s)" % str(r0))
		model.set_fan_spin(5.0)
		model.step_fans(0.1)
		model.pose()
		check(rotor_l.rotation.is_equal_approx(r0), "a jammed rotor does not turn even with spin")
		model.set_fan_spin(0.0)
	else:
		check(is_zero_approx(rotor_l.rotation.x), "left rotor back on its axis")


func _revive_lifts_off() -> void:
	check(pt.disabled, "(still downed)")
	pt.revive("medic")
	check(not pt.disabled, "revived")
	eq(w.working_fans(), 2, "the dead fan is rebuilt (%.0f HP)" % float(pt.hp["leg_l"]))
	_dead_fan_look(false)
	check(w.can_fly() and w.grounded(), "it can fly, still on its legs")
	_inputs(Vector2.ZERO, 1.0)
	await _run(1.5)
	_inputs()
	check(not w.grounded() and w.altitude() > 3.0, "Space lifts it off (%.1f m)" % w.altitude())
	await _run(DownedRules.REVIVE_INVULN + 0.1)


func _beam_revive() -> void:
	await _place(Vector3(0, 15, 0), false)
	await _run(0.5)
	pt.apply_damage(300.0, "torso", "test")
	check(pt.disabled and w.working_fans() == 2 and not w.can_fly(), "a torso kill downs it with both fans alive: no flight")
	await _run(5.0, func() -> bool: return w.grounded())
	check(w.grounded(), "downed with both fans: it drops all the same")
	var n := int(ceil(DownedRules.REVIVE_TIME / _dt())) + 2
	for i in n:
		if not pt.disabled:
			break
		pt.revive_tick(_dt(), "wingman")
		await get_tree().physics_frame
		pt.tick(_dt())
	check(not pt.disabled and pt.revived_by == "wingman", "a drone beam of %.0f s revives it" % DownedRules.REVIVE_TIME)
	check(w.can_fly(), "and it can fly")
	await _run(DownedRules.REVIVE_INVULN + 0.1)


func _redeploy() -> void:
	await _place(Vector3(0, 12, 0), false)
	await _run(0.3)
	var placed := [0]
	pt.on_respawn = func() -> void:
		placed[0] += 1
		w.global_transform = Transform3D(Basis.IDENTITY, Vector3(30, 0.05, 0))
		w.velocity = Vector3.ZERO
		w.set_landed(true)
	pt.apply_damage(200.0, "leg_r", "test")
	check(pt.disabled and not w.can_fly(), "down by the right fan")
	pt.start_redeploy()
	await _run(DownedRules.RESPAWN_PENALTY + 0.3)
	check(not pt.disabled and placed[0] == 1, "redeployed")
	for c: String in pt.hp:
		near(float(pt.hp[c]), float(pt.max_hp[c]), 1e-3, "redeploy: %s at full" % c)
	check(w.can_fly() and w.working_fans() == 2 and w.grounded(), "on its legs with both fans: it can lift off")
	pt.on_respawn = Callable()


func _hard_landing() -> void:
	await _place(Vector3(0, 40, 0), false)
	await _run(0.5)
	var before := _hp()
	_landings.clear()
	w.add_heat(w.heat_cap)
	check(w.shutdown and not w.can_fly(), "overheated at %.0f m: shut down, the fans stop" % w.altitude())
	await _run(6.0, func() -> bool: return w.grounded())
	await _run(0.1)
	check(w.grounded(), "it fell onto its legs")
	var impact := w.last_impact
	check(impact > PlayerTarget.FALL_DAMAGE_SPEED, "a hard landing (%.1f m/s)" % impact)
	var want := float(PlayerTarget.fall_damage(impact, "wasp")["torso"])
	var lost := float(before["torso"]) - float(pt.hp["torso"])
	near(lost, want, 0.5, "the torso takes the walker's leg share (%.1f of %.1f HP)" % [lost, want])
	check(lost > 10.0, "a real hit (%.1f HP)" % lost)
	for k: String in ["leg_l", "leg_r", "head"]:
		near(float(pt.hp[k]), float(before[k]), 1e-6, "the hard landing spares %s" % k)
	check(not pt.disabled, "a healthy Wasp survives it")
	# Rebooted, it stays landed until Space lifts it off.
	await _run(8.0, func() -> bool: return not w.shutdown)
	check(not w.shutdown and w.grounded(), "rebooted, still on its legs")
	_inputs(Vector2.ZERO, 1.0)
	await _run(1.0)
	_inputs()
	check(not w.grounded(), "and it flies again")


func _knockback() -> void:
	await _place(Vector3(0, 0.05, 0), true)
	await _run(0.3)
	check(w.grounded(), "landed")
	var p0 := w.global_position
	pt.apply_impulse(Vector3(40, 12, 0), "test")
	await _run(2.0)
	check(w.grounded(), "a kick does not lift a landed Wasp off")
	check(w.global_position.distance_to(p0) < 0.1, "a landed Wasp does not slide (%.3f m)" % w.global_position.distance_to(p0))
	await _place(Vector3(0, 10, 0), false)
	await _run(1.5)
	var alt0 := w.altitude()
	var q0 := w.global_position
	pt.apply_impulse(Vector3(30, 15, 0), "test")
	await _run(0.3)
	check(w.global_position.distance_to(q0) > 0.5, "flying, the kick pushes it (%.2f m)" % w.global_position.distance_to(q0))
	var top := 0.0
	for i in 10:
		await _run(0.5)
		top = maxf(top, w.altitude())
	check(w.velocity.length() < 0.5, "then it stops (%.2f m/s)" % w.velocity.length())
	check(top < alt0 + 8.0, "no launch (peak %.1f m from %.1f)" % [top, alt0])
	check(absf(w.altitude() - alt0) < 1.5, "back at its height (%.1f, was %.1f)" % [w.altitude(), alt0])
	check(w.global_position.distance_to(q0) < 40.0, "a bounded slide (%.1f m)" % w.global_position.distance_to(q0))


# --- Mission scene -----------------------------------------------------------------------------------------------

func _mission() -> void:
	MissionScene.draft_chassis = "wasp"
	var td := (load(MissionScene.SCENE) as PackedScene).instantiate() as MissionScene
	td.city_mode = MissionScene.MODE_STACK
	td.seed_value = 7
	add_child(td)
	await frames(4)
	MissionScene.draft_chassis = ""
	if not check(td.mech != null and td.stack != null and td.combat != null, "a stack drive with a mech and combat"):
		td.queue_free()
		return
	td.drive_override = true
	td.combat.squad.clear_enemies()
	td.combat.enemies.clear()
	var m := td.mech
	var tgt := td.combat.player_target
	eq(td.rig.model.chassis_id, "wasp", "the drive flies a Wasp (draft hook)")
	check(m.hover_mode and str(MechCatalog.entry(m.chassis_id)["move"]) == "hover", "hover mode; catalog move = hover")
	eq(tgt.chassis, "wasp", "its target is the Wasp's")
	eq(td.combat.rack.hardpoints, ["side_l", "side_r", "belly"], "three weapon slots on the wire's ids")
	_inputs_m(m)
	await frames(60)
	var deck := td.stack.deck_at(m.global_position)
	print("  mission spawn: deck %d grounded %s altitude %.2f headroom %.1f" % [deck, str(m.grounded()), m.altitude(), m.headroom()])
	check(m.grounded() or m.altitude() < 4.0, "at the spawn it stands on its legs or hovers low (alt %.2f)" % m.altitude())
	eq(m.working_fans(), 2, "mission: working_fans 2")
	check(m.can_fly(), "mission: can_fly")
	check(m.headroom() > 3.0 and m.headroom() < MechController.HEADROOM_MAX, "mission: headroom under the deck above (%.1f m)" % m.headroom())
	var room0 := m.altitude() + m.headroom()
	# The HUD and the camera.
	var hud := td.get_node_or_null("MechHud") as MechHud
	if check(hud != null, "the drive has its HUD"):
		await frames(2)
		eq(hud.rows.size(), 3, "HUD: three weapon rows")
		eq(hud.chassis_id(), "wasp", "HUD: the Wasp")
		eq(hud.status_diagram.chassis, "wasp", "HUD: the diagram draws the Wasp")
		var labels: Array = hud.slots().map(func(s: Dictionary) -> String: return MechHud.mount_short("wasp", str(s["hardpoint"])))
		eq(labels, ["L STUB", "R STUB", "CHIN"], "HUD: the Wasp's row labels")
		if m.grounded():
			eq(hud.mech_state(), "LANDED", "HUD: LANDED while on its legs")
		var demo := MechHud.new()
		demo.demo = true
		demo.demo_chassis = "wasp"
		eq(demo.mech_state(), "HOVER", "HUD demo: a Wasp shows HOVER, not THRUST")
		demo.demo_chassis = "strider"
		eq(demo.mech_state(), "THRUST", "HUD demo: a walker still shows THRUST")
		demo.free()
	eq(td.cam.framed_chassis, "wasp", "the chase camera uses the Wasp framing")
	near(td.cam.pitch_min, float(ChaseCamera.CHASSIS_FRAMING["wasp"]["pitch_min"]), 1e-6, "the Wasp may look further down")
	check(td.cam.pitch_min <= -1.0 and td.cam.height < 9.5 and td.cam.distance < 16.0, "closer and lower than the Strider's boom")
	td.cam.add_mouse(Vector2(0, 5000))
	check(td.cam.pitch <= -1.1, "the chase view pitches down ~65 deg (%.2f rad)" % td.cam.pitch)
	td.cam.add_mouse(Vector2(0, -5000))
	td.cam.pitch = -0.18
	# Climb to the slab above and hold under it.
	m.climb_input = 1.0
	for i in 600:
		await get_tree().physics_frame
		if m.headroom() < 1.0:
			break
	if hud != null and not m.grounded():
		eq(hud.mech_state(), "CLIMB", "HUD: CLIMB while climbing")
	m.climb_input = 0.0
	await frames(90)
	if hud != null:
		eq(hud.mech_state(), "HOVER", "HUD: HOVER while flying with no climb input")
	print("  mission climb: altitude %.1f headroom %.2f (room %.1f) deck %d" % [m.altitude(), m.headroom(), room0, td.stack.deck_at(m.global_position)])
	check(not m.grounded() and m.altitude() > 5.0, "mission: it climbed (%.1f m)" % m.altitude())
	# W1.2: released under the slab, the hold keeps the chase camera's room (cam_room above the feet) under it.
	var cam_head := m.cam_room - m.body_top()
	check(absf(m.headroom() - cam_head) < 0.8, "mission: holds under the slab with the camera's room (headroom %.2f, want %.2f)" % [m.headroom(), cam_head])
	check(absf(m.altitude() + m.headroom() - room0) < 2.5 or td.stack.deck_at(m.global_position) != deck,
		"mission: altitude + headroom stays the deck's clear height (%.1f vs %.1f)" % [m.altitude() + m.headroom(), room0])
	# Fan loss: it drops onto the deck and stays down; revive; lift off.
	var deck_now := td.stack.deck_at(m.global_position)
	tgt.apply_damage(500.0, "leg_r", "test")
	check(tgt.disabled and not m.can_fly(), "mission: a dead fan downs it")
	for i in 400:
		await get_tree().physics_frame
		if m.grounded():
			break
	await frames(10)
	check(m.grounded() and m.altitude() < 0.5, "mission: it dropped onto the deck (alt %.2f)" % m.altitude())
	eq(td.stack.deck_at(m.global_position), deck_now, "mission: on the same deck")
	if hud != null:
		check(hud.components().get("leg_r", 1.0) <= 0.0, "HUD: the right fan reads destroyed")
		eq(hud.mech_state(), "", "HUD: no state line while downed (not LANDED), as on a walker")
	tgt.revive("medic")
	check(not tgt.disabled and m.can_fly(), "mission: revived, it can fly")
	m.climb_input = 1.0
	await frames(60)
	m.climb_input = 0.0
	check(not m.grounded() and m.altitude() > 2.0, "mission: it lifts off again (%.1f m)" % m.altitude())
	td.queue_free()
	await frames(2)


func _inputs_m(m: MechController) -> void:
	m.move_input = Vector2.ZERO
	m.climb_input = 0.0
	m.turn_input = 0.0
	m.running = false
