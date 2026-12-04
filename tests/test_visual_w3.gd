extends TestCase
## VISUAL (playtest W3.2 / W1.10, 2026-12-03): the hangar with three bots on mixed chassis (each bot's real mech: the
## next mission's seed is chosen in the lobby), a weapon picker open (the spec card clear of your mech), and per chassis
## the HUD with the DOWN prompt over your mech as the chase camera frames it. Shots: test_logs/shots/w3_*.png.

const VISUAL := true
const PATH := "user://test_visual_w3.cfg"

var sc: ShotCheck


func setup() -> void:
	sc = ShotCheck.new(self)
	if not ShotCheck.available():
		print("test_visual_w3 needs a renderer: run .\\test_runner.ps1 -Visual")
		finish()
		return
	GameSettings.path = PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	get_window().size = Vector2i(1920, 1080)
	await frames(5)
	await _hangar()
	for ch: String in MechCatalog.CHASSIS_ORDER:
		await _downed(ch)
	finish()


## A seed whose three bot picks use more than one chassis (BotLoadout.pick, skills average / veteran / brawler).
func _mixed_seed() -> int:
	for s in range(1, 500):
		var seen := {}
		for slot in [1, 2, 3]:
			seen[str(BotLoadout.pick(s, slot, ["average", "veteran", "brawler"][slot - 1])["chassis"])] = true
		if seen.size() > 1:
			return s
	return 1


func _hangar() -> void:
	Session.set_profile("Visual", "chicken", "bulwark")
	GameSettings.set_value("chassis", "bulwark")
	check(Session.host_enet(test_port(24741)), "hosts a crew")
	Session.lobby_seed = _mixed_seed()
	Session.add_bot("average")
	Session.add_bot("veteran")
	Session.add_bot("brawler")
	var fe := (load(Boot.MENU_SCENE) as PackedScene).instantiate() as FrontEnd
	add_child(fe)
	await frames(10)
	fe.show_screen("hangar")
	await frames(60)
	var chassis: Array = Session.crew().map(func(e: Dictionary) -> String: return str(e["chassis"]))
	print("w3 hangar: seed %d, crew chassis %s" % [Session.lobby_seed, chassis])
	await sc.grab("w3_hangar_bots_1920x1080")
	var pick: OptionButton = fe.weapon_picks.values()[0]
	pick.show_popup()
	await frames(10)
	var pm := pick.get_popup()
	pm.set_focused_item(mini(2, pm.item_count - 1))
	await frames(10)
	await sc.grab("w3_picker_open_1920x1080")
	pm.hide()
	await frames(2)
	Session.leave()
	await frames(2)
	fe.queue_free()
	await frames(2)


## The DOWN prompt over this chassis as the chase camera frames it at rest (CameraClearance.pose of its framing).
func _downed(ch: String) -> void:
	var world := Node3D.new()
	add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.6, 0.66)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.8, 0.82, 0.86)
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	world.add_child(sun)
	var m := MechModel.new()
	m.configure("chicken", ch, MechCatalog.sanitize_loadout(ch, {}))
	world.add_child(m)
	var cfg := ChaseCamera.framing_config(ch)
	var pose := CameraClearance.pose(cfg, -0.18, 0.0, 0.0, Vector2.ZERO)
	var cam := Camera3D.new()
	cam.fov = float(cfg["fov"])
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	world.add_child(cam)
	cam.global_transform = Transform3D(Basis.looking_at(pose["view"], Vector3.UP), pose["o"])
	cam.current = true
	var hud := MechHud.new()
	hud.demo = true
	hud.demo_chassis = ch
	add_child(hud)
	await frames(5)
	hud.mission_hud.demo_downed = true
	await frames(20)
	await sc.grab("w3_hud_down_%s" % ch)
	hud.queue_free()
	world.queue_free()
	await frames(2)
