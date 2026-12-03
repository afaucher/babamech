extends TestCase
## VISUAL: a review set of the Wasp's screens (Wasp playtest 1, "the Wasp HUD, hangar and mission visuals haven't been
## rendered or reviewed"). Run with .\test_runner.ps1 -Visual -TestName test_visual_wasp_review. Shots go to
## test_logs/shots/ and are copied to docs/design/chassis-concepts/build/wasp_review/ (OUT):
##   HANGAR (FrontEnd, the pilot's profile on the Wasp, a hosted crew with one Strider bot for scale):
##     hangar_1920            the hangar at 1920x1080: the Wasp in its bay (clamps), loadout (3 hardpoints), diagram
##     hangar_picker_chin     the chin turret's weapon picker open (the weight cap: light guns only)
##     hangar_picker_stub     the left stub's picker open
##     hangar_launch_a / _b   the launch alert: the bay's egress, early and late
##     debrief_1920           the debrief board with the Wasp pilot's crew
##   MISSION (the standard solo mission on seed 3, stack mode, the Wasp; HUD on):
##     mission_landed_bay     chase view, landed in the entry bay
##     mission_liftoff        just lifted off in the bay
##     fp_landed_forward      first person from the hatch, landed, looking ahead
##     fp_flying_down         first person, flying, looking down
##     mission_door_out       flying out through the entry door at hover height
##     mission_street         flying along the street
##     mission_ceiling        climbed under the deck slab above
##     mission_firing         every gun firing ahead and down
##     mission_damaged        a damaged fan and a destroyed stub (HUD diagram)
##     mission_downed         a fan destroyed: downed on its legs
##   + crops of the HUD's status corner and weapon rows (<shot>_status, <shot>_weapons) for the HUD shots.
## Judged by eye (the shots are the deliverable); asserts only that the shots are not blank and the states were reached.

const VISUAL := true
const OUT := "res://docs/design/chassis-concepts/build/wasp_review"
const PATH := "user://test_visual_wasp_review.cfg"

var sc: ShotCheck


func _init() -> void:
	timeout_sec = 420.0


func setup() -> void:
	sc = ShotCheck.new(self)
	if not ShotCheck.available():
		print("test_visual_wasp_review needs a renderer: run .\\test_runner.ps1 -Visual")
		finish()
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	GameSettings.path = PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	Session.set_profile("Visual", "chicken", "wasp")
	await _hud_demo()
	await _hangar()
	await _mission()
	Session.set_profile("Visual", "chicken", "strider")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	finish()


func _save(img: Image, n: String) -> void:
	if img == null:
		return
	img.save_png(ProjectSettings.globalize_path("%s/%s.png" % [OUT, n]))


func _shot(n: String, hud_crops: bool = false) -> Image:
	await frames(2)
	var img := await sc.grab(n)
	if img == null:
		return null
	sc.not_blank(img, Rect2(0.1, 0.1, 0.8, 0.8), n)
	_save(img, n)
	if hud_crops:
		var w := img.get_width()
		var h := img.get_height()
		_save(img.get_region(Rect2i(0, int(h * 0.55), int(w * 0.3), h - int(h * 0.55))), n + "_status")
		_save(img.get_region(Rect2i(int(w * 0.66), int(h * 0.55), w - int(w * 0.66), h - int(h * 0.55))), n + "_weapons")
	return img


# --- HUD demo ----------------------------------------------------------------------------------------------------

## MechHud's own Wasp demo (demo_chassis "wasp": three guns, the chin destroyed) over a plain backdrop.
func _hud_demo() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.32, 0.36, 0.4)
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var hud := MechHud.new()
	hud.demo = true
	hud.demo_chassis = "wasp"
	add_child(hud)
	await frames(10)
	await _shot("hud_demo_wasp", true)
	hud.queue_free()
	bg.queue_free()
	await frames(2)


# --- Hangar ------------------------------------------------------------------------------------------------------

func _hangar() -> void:
	check(Session.host_enet(test_port(24761)), "hosts a crew for the line-up")
	Session.add_bot("average")
	var fe := (load(Boot.MENU_SCENE) as PackedScene).instantiate() as FrontEnd
	add_child(fe)
	await frames(20)
	get_window().size = Vector2i(1920, 1080)
	await frames(10)
	fe.show_screen("hangar")
	await frames(10)
	var pick := fe.chassis_pick
	for i in pick.item_count:
		if pick.get_item_text(i) == "Wasp" and pick.selected != i:
			pick.select(i)
			pick.item_selected.emit(i)
	await frames(60)
	eq(Session.local_chassis(), "wasp", "the profile is on the Wasp")
	await _shot("hangar_1920")
	for pair: Array in [["belly", "hangar_picker_chin"], ["side_l", "hangar_picker_stub"]]:
		var op: OptionButton = fe.weapon_picks.get(pair[0])
		if not check(op != null, "the loadout has a %s picker" % pair[0]):
			continue
		op.show_popup()
		await frames(20)
		await _shot(pair[1])
		op.get_popup().hide()
		await frames(5)
	if fe.stage != null:
		fe.stage.set_alert(true, 5.0)
		await _wait(1.6)
		await _shot("hangar_launch_a")
		await _wait(2.2)
		await _shot("hangar_launch_b")
		fe.stage.set_alert(false)
	NetMission.last_debrief = NetMission.clean_debrief(DebriefStats.stub(Session.crew()))
	fe.show_screen("debrief")
	await frames(60)
	await _shot("debrief_1920")
	NetMission.clear_debrief()
	Session.leave()
	await frames(2)
	fe.queue_free()
	await frames(5)
	get_window().size = Vector2i(1600, 900)
	await frames(10)


func _wait(sec: float) -> void:
	var t := 0.0
	while t < sec:
		await get_tree().process_frame
		t += get_process_delta_time()


# --- Mission ----------------------------------------------------------------------------------------------------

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
	check(m.chassis_id == "wasp", "the mission builds the Wasp (%s)" % m.chassis_id)
	_idle(m)
	check(await _until(func() -> bool: return td.loaded and (td.hud == null or td.hud.visible), 30.0), "the mission loaded, HUD up")
	await _phys(60)
	await _shot("mission_landed_bay", true)
	# First person, landed.
	td.cam.set_first_person(true)
	td.cam.pitch = -0.05
	await _phys(10)
	await _shot("fp_landed_forward")
	td.cam.set_first_person(false)
	td.cam.pitch = -0.18
	# Lift off.
	m.climb_input = 1.0
	await _phys(40)
	m.climb_input = 0.0
	await _phys(30)
	check(not m.grounded(), "lifted off (alt %.1f)" % m.altitude())
	await _shot("mission_liftoff", true)
	td.cam.set_first_person(true)
	td.cam.pitch = td.cam.fp_pitch_min
	await _phys(10)
	await _shot("fp_flying_down")
	td.cam.set_first_person(false)
	td.cam.pitch = -0.18
	# Out through the entry door at hover height.
	var mw := td.mission.world
	var open := await _until(func() -> bool: return str(mw.source_state(MissionWorld.ENTRY_ID)["state"]) == "open", 70.0)
	check(open, "the entry door opens")
	m.climb_input = -0.4
	var d := 0
	while d < 240 and m.altitude() > m.hover_height + 0.3:
		await get_tree().physics_frame
		d += 1
	m.climb_input = 0.0
	await _phys(20)
	var e := mw.entry_door()
	var out_dir := (e["facing"] as Vector3).normalized()
	var plane := (e["frame"] as Transform3D).origin
	var n := 0
	var door_shot := false
	while n < 1200 and (m.global_position - plane).dot(out_dir) < 60.0:
		var u := m.up()
		var f := m.forward() - u * m.forward().dot(u)
		var want := out_dir - u * out_dir.dot(u)
		m.turn_input = clampf(-f.normalized().signed_angle_to(want.normalized(), u) * 3.0, -1.0, 1.0)
		m.move_input = Vector2(0, 1)
		td.cam.look_dir = want.normalized()
		await get_tree().physics_frame
		n += 1
		if not door_shot and (m.global_position - plane).dot(out_dir) > -2.0:
			door_shot = true
			await _shot("mission_door_out", true)
	print("  fly-out: alt %.2f headroom %.2f, past the door %.1f m" % [m.altitude(), m.headroom(), (m.global_position - plane).dot(out_dir)])
	await _shot("mission_street", true)
	_idle(m)
	# Under the slab above.
	m.climb_input = 1.0
	var k := 0
	while k < 900 and m.headroom() > 2.5:
		await get_tree().physics_frame
		k += 1
	m.climb_input = 0.0
	await _phys(30)
	print("  ceiling: alt %.2f headroom %.2f" % [m.altitude(), m.headroom()])
	await _shot("mission_ceiling", true)
	td.cam.pitch = 0.3
	await _phys(20)
	await _shot("mission_ceiling_lookup")
	td.cam.pitch = -0.18
	# Back down and fire.
	m.climb_input = -1.0
	k = 0
	while k < 900 and m.altitude() > 8.0:
		await get_tree().physics_frame
		k += 1
	m.climb_input = 0.0
	await _phys(30)
	td.combat.squad.clear_enemies()
	var rack := td.combat.rack
	rack.read_input = false
	rack.manual_aim = true
	rack.aim_point = m.global_position + m.forward() * 40.0 - m.up() * 10.0
	for i in rack.slot_count():
		rack.enabled[i] = true
	rack.trigger = true
	await _phys(50)
	await _shot("mission_firing", true)
	rack.trigger = false
	await _phys(30)
	# Damage, then a fan kill.
	var pt := td.combat.player_target
	pt.apply_damage(70.0, "leg_r", "test")
	pt.apply_damage(1000.0, "side_r", "test")
	pt.apply_damage(40.0, "torso", "test")
	await _phys(30)
	await _shot("mission_damaged", true)
	pt.apply_damage(1000.0, "leg_l", "test")
	await _until(func() -> bool: return m.grounded(), 10.0)
	await _phys(60)
	check(pt.disabled, "a fan kill downs it")
	await _shot("mission_downed", true)
	td.queue_free()
	await frames(3)


func _idle(m: MechController) -> void:
	m.move_input = Vector2.ZERO
	m.climb_input = 0.0
	m.turn_input = 0.0
	m.running = false


func _phys(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _until(cond: Callable, timeout_s: float) -> bool:
	var n := 0
	var limit := int(timeout_s * 60.0)
	while n < limit:
		if cond.call():
			return true
		await get_tree().physics_frame
		n += 1
	return false
