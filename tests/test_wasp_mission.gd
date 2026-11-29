extends TestCase
## A Wasp plays a standard solo mission end to end (Wasp steps 4+6, docs/design/wasp-hover.md), scripted (no bot):
## 1. HANGAR: the chassis picked in the hangar (FrontEnd's chassis picker, the player's path): saved in the settings
##    ("wasp" loads back), the session's profile carries it, the loadout screen shows its three hardpoints, the bay shows
##    it standing on its legs.
## 2. START: the standard mission (stack mode, its plan, director and entry bay) builds a Wasp; it starts LANDED on its
##    legs in the entry bay (not hovering over the slot); landed, move input does not move it; Space (climb) lifts it off.
## 3. ZONES: flying high it is "aloft" in the host's crew facts (zones and flags skip it); low it counts again.
## 4. OUT: once the entry door is open it flies out of the bay along the slot's facing at its hover height.
## 5. FIRE: every gun fires (the chin turret too) at a point ahead and below.
## 6. DOWN AND BACK: a fan kill downs it (it drops onto its legs); held respawn redeploys it landed, fully restored, and it
##    lifts off again.

const PATH := "user://test_wasp_mission_settings.cfg"

var fired := {}


func _init() -> void:
	timeout_sec = 300.0


func setup() -> void:
	GameSettings.path = PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	Session.set_profile("Solo", "corn", "strider")
	await _hangar()
	await _mission()
	Session.set_profile("Solo", "corn", "strider")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	finish()


func _hangar() -> void:
	var fe := (load(Boot.MENU_SCENE) as PackedScene).instantiate() as FrontEnd
	add_child(fe)
	await frames(2)
	fe.show_screen("hangar")
	await frames(1)
	var pick := fe.chassis_pick
	var at := -1
	for i in pick.item_count:
		if pick.get_item_text(i) == "Wasp":
			at = i
	if not check(at >= 0, "the hangar's chassis picker offers the Wasp"):
		fe.queue_free()
		return
	pick.select(at)
	pick.item_selected.emit(at)
	await frames(2)
	eq(str(GameSettings.load_settings()["chassis"]), "wasp", "the pick is saved and loads back as the Wasp")
	eq(Session.local_chassis(), "wasp", "the session's profile carries it (the hello sends it)")
	eq(fe.weapon_picks.keys().size(), 3, "the loadout screen shows three hardpoints")
	check(fe.weapon_picks.has("side_l") and fe.weapon_picks.has("side_r") and fe.weapon_picks.has("belly"), "on the wire's ids")
	eq(str(Session.local_loadout()), str(MechCatalog.sanitize_loadout("wasp", {})), "its default loadout")
	var m: MechModel = fe.stage.models[0] if not fe.stage.models.is_empty() else null
	check(m != null and m.chassis_id == "wasp" and m.legs_pose() > 0.99, "the bay shows the Wasp standing on its legs")
	fe.queue_free()
	await frames(2)


func _mission() -> void:
	var td := (load(MissionScene.SCENE) as PackedScene).instantiate() as MissionScene
	td.city_mode = MissionScene.MODE_STACK
	td.seed_value = 3
	add_child(td)
	await frames(4)
	if not check(td.mech != null and td.mission != null and td.mission.world != null, "a standard solo mission with its world"):
		td.queue_free()
		return
	td.drive_override = true
	var m := td.mech
	var pt := td.combat.player_target
	var rack := td.combat.rack
	eq(m.chassis_id, "wasp", "the mission builds the hangar's Wasp")
	check(m.hover_mode, "in hover mode")
	_idle(m)
	for i in 30:
		await get_tree().physics_frame
	var mw := td.mission.world
	var bay := mw.bay_contains(MissionWorld.ENTRY_ID, m.global_position)
	check(bool(bay.get("inside", false)), "it starts inside the entry bay (%s)" % [bay])
	check(m.grounded() and m.altitude() < 0.6, "it starts LANDED on its legs (grounded %s, alt %.2f)" % [str(m.grounded()), m.altitude()])
	# Landed it cannot move.
	var p0 := m.global_position
	m.move_input = Vector2(0, 1)
	for i in 30:
		await get_tree().physics_frame
	m.move_input = Vector2.ZERO
	check(m.global_position.distance_to(p0) < 0.2 and m.grounded(), "landed, move input does not move it (%.2f m)" % m.global_position.distance_to(p0))
	# Space lifts it off.
	m.climb_input = 1.0
	for i in 40:
		await get_tree().physics_frame
	m.climb_input = 0.0
	for i in 30:
		await get_tree().physics_frame
	check(not m.grounded() and m.altitude() > 2.0, "climb input lifts it off (alt %.1f)" % m.altitude())
	check(_fact(td).get("aloft", false) == false, "hovering low it counts in zones (not aloft)")
	# Out of the bay, once the entry door is open.
	var open := await _until(func() -> bool: return str(mw.source_state(MissionWorld.ENTRY_ID)["state"]) == "open", 60.0)
	check(open, "the entry door opens")
	print("  lifted off: alt %.2f headroom %.2f" % [m.altitude(), m.headroom()])
	# Down to its hover height (Ctrl), under the 9 m door lintel: the hold keeps the height it was left at.
	m.climb_input = -0.4
	var d := 0
	while d < 240 and m.altitude() > m.hover_height + 0.3:
		await get_tree().physics_frame
		d += 1
	m.climb_input = 0.0
	await frames(20)
	check(not m.grounded(), "it eased down to its hover height without landing (alt %.2f)" % m.altitude())
	var e := mw.entry_door()
	var out_dir := (e["facing"] as Vector3).normalized()
	var plane := (e["frame"] as Transform3D).origin
	var n := 0
	while n < 900 and (m.global_position - plane).dot(out_dir) < 12.0:
		var u := m.up()
		var f := m.forward() - u * m.forward().dot(u)
		var want := out_dir - u * out_dir.dot(u)
		m.turn_input = clampf(-f.normalized().signed_angle_to(want.normalized(), u) * 3.0, -1.0, 1.0)
		m.move_input = Vector2(0, 1)
		await get_tree().physics_frame
		n += 1
	_idle(m)
	print("  fly-out: alt %.2f headroom %.2f past %.1f" % [m.altitude(), m.headroom(), (m.global_position - plane).dot(out_dir)])
	var past := (m.global_position - plane).dot(out_dir)
	check(past >= 12.0, "it flies out through the entry door (%.1f m past the door plane, %.1f s)" % [past, n / 60.0])
	check(not bool(mw.bay_contains(MissionWorld.ENTRY_ID, m.global_position).get("inside", false)), "it has left the bay")
	check(not m.grounded(), "still flying")
	# Aloft: high over the deck it does not count in zones.
	m.climb_input = 1.0
	var k := 0
	while k < 300 and m.altitude() < MechController.ZONE_ALT + 4.0 and m.headroom() > 2.0:
		await get_tree().physics_frame
		k += 1
	m.climb_input = 0.0
	await frames(5)
	if m.altitude() > MechController.ZONE_ALT + 0.5:
		check(not m.in_zone_height() and bool(_fact(td).get("aloft", false)), "high over the deck (%.1f m) it is aloft: zones skip it" % m.altitude())
	else:
		print("  (zone height check skipped: only %.1f m of room here)" % m.altitude())
	# Fire every gun.
	td.combat.squad.clear_enemies()
	rack.fired.connect(func(slot: int) -> void: fired[slot] = int(fired.get(slot, 0)) + 1)
	rack.read_input = false   # the mouse poll would clear the trigger every step
	rack.manual_aim = true
	rack.aim_point = m.global_position + m.forward() * 40.0 - m.up() * 10.0
	for i in rack.slot_count():
		rack.enabled[i] = true
	rack.trigger = true
	for i in 120:
		await get_tree().physics_frame
	rack.trigger = false
	for slot in range(1, rack.slot_count() + 1):
		check(int(fired.get(slot, 0)) > 0, "gun %d (%s on %s) fired" % [slot, rack.weapons[slot - 1], rack.hardpoints[slot - 1]])
	# Fan kill, then redeploy.
	pt.apply_damage(1000.0, "leg_l", "test")
	check(pt.disabled and not m.can_fly(), "a fan kill downs it")
	check(await _until(func() -> bool: return m.grounded(), 10.0), "it drops onto its legs")
	pt.respawn_held = true
	check(await _until(func() -> bool: return pt.redeploying, DownedRules.RESPAWN_HOLD + 3.0), "held respawn: redeploying")
	pt.respawn_held = false
	check(await _until(func() -> bool: return not pt.disabled, DownedRules.RESPAWN_PENALTY + 5.0), "it redeploys")
	for i in 30:
		await get_tree().physics_frame
	check(m.grounded() and m.altitude() < 0.6, "redeployed LANDED (alt %.2f)" % m.altitude())
	check(m.can_fly() and m.working_fans() == 2, "both fans back")
	for c: String in pt.component_fractions():
		near(float(pt.component_fractions()[c]), 1.0, 0.01, "%s restored" % c)
	m.climb_input = 1.0
	for i in 40:
		await get_tree().physics_frame
	m.climb_input = 0.0
	check(not m.grounded() and m.altitude() > 2.0, "and lifts off again (alt %.1f)" % m.altitude())
	td.queue_free()
	await frames(3)


func _idle(m: MechController) -> void:
	m.move_input = Vector2.ZERO
	m.climb_input = 0.0
	m.turn_input = 0.0
	m.running = false


func _fact(td: MissionScene) -> Dictionary:
	var f: Array = td.mission.crew_facts()
	return f[0] if not f.is_empty() else {}


func _until(cond: Callable, timeout_s: float) -> bool:
	var n := 0
	var limit := int(timeout_s * 60.0)
	while n < limit:
		if cond.call():
			return true
		await get_tree().physics_frame
		n += 1
	return cond.call()
