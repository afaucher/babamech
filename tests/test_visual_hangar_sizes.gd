extends TestCase
## VISUAL: the hangar menu at real window sizes (hangar rescale, 2026-11-28): 1280x720, 1920x1080 and 2560x1080, with a
## hosted crew of the pilot plus two bots (crew line-up, Add bot / skill / Remove); then the main menu, settings and the
## debrief board at 1280x720. Shots: test_logs/shots/rescale_<screen>_<w>x<h>.png. Runs only under -Visual.

const VISUAL := true
const PATH := "user://test_visual_hangar_sizes.cfg"
const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080)]

var sc: ShotCheck


func setup() -> void:
	sc = ShotCheck.new(self)
	if not ShotCheck.available():
		print("test_visual_hangar_sizes needs a renderer: run .\\test_runner.ps1 -Visual")
		finish()
		return
	GameSettings.path = PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	Session.set_profile("Visual", "chicken", "strider")
	check(Session.host_enet(test_port(24733)), "hosts a crew for the line-up")
	Session.add_bot("average")
	Session.add_bot("veteran")
	Session.add_bot("brawler")
	var fe := (load(Boot.MENU_SCENE) as PackedScene).instantiate() as FrontEnd
	add_child(fe)
	await frames(20)
	for sz: Vector2i in SIZES:
		get_window().size = sz
		await frames(10)
		fe.show_screen("hangar")
		await frames(60)
		var img := await sc.grab("rescale_hangar_%dx%d" % [sz.x, sz.y])
		if img != null:
			print("rescale shot %dx%d: image %dx%d, canvas %s" % [sz.x, sz.y, img.get_width(), img.get_height(),
				get_tree().root.get_visible_rect().size])
			sc.not_blank(img, Rect2(0.0, 0.0, 0.3, 1.0), "hangar panel at %s" % sz)
	# The weapon picker open (left side slot) at 1920x1080: the choices and, while choosing, the highlighted weapon's specs.
	get_window().size = Vector2i(1920, 1080)
	await frames(10)
	fe.show_screen("hangar")
	await frames(30)
	var pick: OptionButton = fe.weapon_picks.get("side_l")
	if pick != null:
		pick.show_popup()
		await frames(20)
		var pm := pick.get_popup()
		if pm.item_count > 2:
			pm.set_focused_item(2)   # highlight the third choice (what a hover does)
		await frames(10)
		await sc.grab("rescale_picker_open_1920x1080")
		pm.hide()
		await frames(5)
	get_window().size = SIZES[0]
	await frames(10)
	for s: String in ["main", "settings"]:
		fe.show_screen(s)
		await frames(30)
		await sc.grab("rescale_%s_1280x720" % s)
	NetMission.last_debrief = NetMission.clean_debrief(DebriefStats.stub(Session.crew()))
	fe.show_screen("debrief")
	await frames(60)
	await sc.grab("rescale_debrief_1280x720")
	NetMission.clear_debrief()
	fe.show_screen("hangar")
	Session.leave()
	await frames(2)
	fe.queue_free()
	await frames(2)
	finish()
