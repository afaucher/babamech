extends TestCase
## The menus navigate, the hangar saves a loadout, and solo hosting works: Play with no Steam (a test run never starts
## Steam) opens an ENet crew of one and lands on the hangar with this pilot in the crew; Leave goes back.

const PATH := "user://test_menu_settings.cfg"
const PORT := 28990


func setup() -> void:
	GameSettings.path = PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	Session.telemetry_dir = "user://net_tests"
	Session.set_profile("Solo", "dog", "strider")
	var fe := (load(Boot.MENU_SCENE) as PackedScene).instantiate() as FrontEnd
	add_child(fe)
	await frames(2)
	eq(fe.screen, "main", "opens on the main menu")
	for b: Button in [fe.btn_play, fe.btn_join, fe.btn_settings, fe.btn_lab, fe.btn_quit]:
		check(b != null and b.visible and not b.disabled, "main menu button %s" % (b.text if b != null else "?"))
	check(fe.stage.models.size() == 1, "the preview shows one mech beside the menu")

	# Hangar offline (the solo fallback when no port is free): pick a weapon, it is saved.
	fe.show_screen("hangar")
	await frames(1)
	check(fe.chassis_pick != null and fe.weapon_picks.size() == 5, "the hangar has a chassis pick and five hardpoints")
	check(fe.stage.in_bay and fe.stage.bay != null and fe.stage.bay.visible, "the hangar shows the assault boat's bay")
	eq(fe.stage.models.size(), 1, "one mech stands in a cradle")
	eq(fe.stage.bay.state, "prep", "the bay starts in prep")
	fe.stage.set_alert(true)
	eq(fe.stage.bay.state, "alert", "launch puts the bay on alert")
	fe.stage.set_alert(false)
	await _clamps_clear(fe.stage)
	fe.show_screen("hangar")
	var pick: OptionButton = fe.weapon_picks["side_l"]
	var flamer := -1
	for i in pick.item_count:
		if pick.get_item_text(i).begins_with("Flamer"):
			flamer = i
	check(flamer > 0, "the left arm offers the flamer")
	pick.select(flamer)
	pick.item_selected.emit(flamer)
	await frames(1)
	eq(str((GameSettings.load_settings()["loadout"] as Dictionary).get("side_l", "")), "flamer", "the loadout is saved")
	check(fe.stats_label.text.contains("Weight"), "the loadout readout shows weight and heat")
	await _two_railguns(fe)
	await _back_equipment(fe)
	fe.btn_leave.pressed.emit()
	await frames(1)
	eq(fe.screen, "main", "Back from the offline hangar returns to the main menu")
	check(not fe.stage.in_bay and not fe.stage.bay.visible, "the main menu is back on the turntable")

	# Solo host: Session opens a crew of one. (The menu's Play uses DEFAULT_PORT; the test uses its own port to stay
	# clear of a running game, through the same calls.)
	var port := test_port(PORT)
	check(Session.host_enet(port), "an ENet crew opens on port %d" % port)
	await frames(2)
	eq(fe.screen, "hangar", "a started session shows the hangar")
	check(Session.online() and Session.hosting, "hosting")
	eq(Session.roster.size(), 1, "a crew of one")
	eq(str(Session.local_entry().get("head", "")), "dog", "the roster carries this pilot's head")
	eq(fe.crew_list.get_child_count(), 3, "the crew list shows the pilot, the open seats and the host's bot row (Add bot)")
	check(fe.btn_add_bot != null, "the host gets Add bot (docs/design/hangar-bots.md)")
	await _bot_preview(fe)
	check(fe.btn_launch != null and not fe.btn_launch.disabled, "the host can launch")
	fe.btn_leave.pressed.emit()
	await frames(3)
	check(not Session.online(), "Leave closes the crew")
	eq(fe.screen, "main", "and returns to the main menu")
	eq(Session.last_reason, NetSession.CREW_CLOSED, "the host closed it")
	fe.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	finish()


## The bay's shoulder clamps and brace arms (HangarBay.fit_clamps) clear every crew mech's measured box: open (Launch),
## mid-swing, and closed (stored) (where they must also actually reach it: at most CLOSE_MAX off). A crew of four with
## the widest weapons, in the chicken-leg stance and the forward one.
const CLEAR_TOL := 0.01     ## m of overlap still counted as touching (box rounding)
const CLOSE_MAX := 0.2      ## m: a closed clamp's pad stops at most this far from the mech

func _clamps_clear(stage: MechStage) -> void:
	var wide := {"side_l": "autocannon", "side_r": "gatling", "shoulder_l": "railgun", "shoulder_r": "missiles", "back": "mortar"}
	var heads := MechCatalog.HEAD_ORDER
	var entries: Array = []
	for i in 4:
		entries.append({"head": heads[i % heads.size()], "chassis": "strider", "name": "P%d" % (i + 1),
			"loadout": wide if i % 2 == 0 else {}})
	stage.show_mechs(entries, true)
	await frames(2)
	var bay := stage.bay
	for bend: float in [-1.0, 1.0]:
		for m in bay.models:
			m.leg_bend = bend
			m.rebuild()
		bay.fit_clamps()
		var legs := "chicken" if bend < 0.0 else "forward"
		for phase: String in ["open", "mid", "closed"]:
			bay.set_clamps({"open": 0.0, "mid": 0.5, "closed": 1.0}[phase])   # stored = closed; Launch opens them
			await frames(2)
			var worst := INF
			var widest := 0.0
			for i in 4:
				worst = minf(worst, bay.clamp_clearance(i))
				for g: float in bay.pad_gaps(i):
					widest = maxf(widest, g)
			check(worst > -CLEAR_TOL, "bay %s legs, %s: clamps and brace arms clear the mechs (closest %.3f m)" % [legs, phase, worst])
			if phase == "closed":
				check(widest <= CLOSE_MAX, "bay %s legs, closed: every clamp closes onto its mech (farthest %.3f m)" % [legs, widest])
			print("clamp clearance %s %s: closest mesh %.3f m, farthest pad %.3f m" % [legs, phase, worst, widest])
	bay.set_clamps(1.0)


## W3.3: two of the same weapon (two railguns on the Strider's shoulders) stay fitted after the picker change: nothing in
## the hangar empties or greys a second one.
func _two_railguns(fe: FrontEnd) -> void:
	for hp: String in ["shoulder_l", "shoulder_r"]:
		var pick: OptionButton = fe.weapon_picks[hp]
		var at := -1
		for i in pick.item_count:
			if pick.get_item_text(i).begins_with(str(MechCatalog.weapon("railgun")["name"])):
				at = i
		if not check(at > 0, "the %s slot offers the railgun" % hp):
			return
		pick.select(at)
		pick.item_selected.emit(at)
		await frames(1)
	var l: Dictionary = GameSettings.load_settings()["loadout"]
	eq([str(l.get("shoulder_l", "")), str(l.get("shoulder_r", ""))], ["railgun", "railgun"], "two railguns stay fitted (saved)")
	eq([str(fe._loadout().get("shoulder_l", "")), str(fe._loadout().get("shoulder_r", ""))], ["railgun", "railgun"],
		"two railguns stay fitted (the hangar's loadout)")
	fe.show_screen("hangar")
	await frames(1)
	for hp: String in ["shoulder_l", "shoulder_r"]:
		var pick: OptionButton = fe.weapon_picks[hp]
		check(pick.get_item_text(pick.selected).begins_with(str(MechCatalog.weapon("railgun")["name"])), "%s still shows the railgun" % hp)
		for i in pick.item_count:
			check(not pick.is_item_disabled(i), "%s: no greyed-out choice (%s)" % [hp, pick.get_item_text(i)])


## W3.2: a seated bot's hangar preview is the mech that deploys: the host picks the next mission's seed in the lobby
## (Session.lobby_seed) and writes BotLoadout.pick(seed, slot, skill) into the bot's entry; the bay shows that chassis
## and loadout, the crew line names the chassis, a skill change re-picks, and the launch uses that seed.
func _bot_preview(fe: FrontEnd) -> void:
	var id := Session.add_bot("average")
	await frames(2)
	if not check(id < 0, "a bot is seated"):
		return
	check(Session.lobby_seed > 0, "the hangar chose the next mission's seed (%d)" % Session.lobby_seed)
	var pick := BotLoadout.pick(Session.lobby_seed, -id, "average")
	var e: Dictionary = Session.bots[id]
	eq(str(e["chassis"]), str(pick["chassis"]), "the bot's entry carries the chassis that deploys")
	eq(e["loadout"], pick["loadout"], "the bot's entry carries the loadout that deploys")
	var shown: Array = fe.stage.models.map(func(m: MechModel) -> String: return m.chassis_id)
	check(shown.has(str(pick["chassis"])), "the bay shows the bot's chassis (%s in %s)" % [pick["chassis"], shown])
	var line := ""
	for c in fe.crew_list.get_children():
		for l: Node in [c] + c.find_children("*", "Label", true, false):
			if l is Label and (l as Label).text.contains(str(e["name"])):
				line = (l as Label).text
	check(line.contains(str(MechCatalog.chassis(str(pick["chassis"]))["name"])), "the crew line names the chassis (%s)" % line)
	Session.set_bot_skill("brawler")
	await frames(2)
	var close := BotLoadout.pick(Session.lobby_seed, -id, "brawler")
	eq(Session.bots[id]["loadout"], close["loadout"], "a skill change re-picks (brawler kits)")
	var seed_ := Session.lobby_seed
	eq(FrontEnd.launch_seed(PackedStringArray()), seed_, "the launch uses the seed the preview was picked from")
	eq(Session.lobby_seed, 0, "and the next hangar rolls a fresh one")
	Session.remove_bot(id)
	Session.set_bot_skill("average")
	await frames(2)


## Back-mount equipment in the hangar (docs/design/back-equipment.md): the back slot offers the mortar AND every
## equipment item; picking the radiator is saved, reaches the session's profile, and raises the cooling shown by its
## cooling_bonus (MechCatalog.loadout_stats does not count it; FrontEnd.hangar_stats does).
func _back_equipment(fe: FrontEnd) -> void:
	var back: OptionButton = fe.weapon_picks["back"]
	var texts: Array[String] = []
	for i in back.item_count:
		texts.append(back.get_item_text(i))
	check(texts.any(func(t: String) -> bool: return t.begins_with("Mortar")), "the back slot still offers the mortar")
	for id: String in MechCatalog.equipment_for("back"):
		var nm := str(MechCatalog.weapon(id)["name"])
		check(texts.any(func(t: String) -> bool: return t.begins_with(nm)), "the back slot offers %s" % nm)
	check(texts.any(func(t: String) -> bool: return t.contains("key 5")), "the active drone's label names its key")
	check(texts.any(func(t: String) -> bool: return t.contains("passive")), "passive equipment is labelled passive")
	var chassis := str(fe.settings["chassis"])
	var before := FrontEnd.hangar_stats(chassis, fe._loadout())
	var rad := texts.find(texts.filter(func(t: String) -> bool: return t.begins_with("Radiator"))[0])
	back.select(rad)
	back.item_selected.emit(rad)
	await frames(1)
	eq(str((GameSettings.load_settings()["loadout"] as Dictionary).get("back", "")), "radiator", "the radiator pick is saved")
	eq(str(Session.local_loadout().get("back", "")), "radiator", "the radiator survives Session.set_profile / clean_loadout")
	var after := FrontEnd.hangar_stats(chassis, fe._loadout())
	var bonus := float(MechCatalog.weapon("radiator")["cooling_bonus"])
	near(float(after["cooling"]), float(MechCatalog.chassis(chassis)["cooling"]) + bonus, 0.001, "the radiator adds its cooling_bonus")
	check(float(after["cooling"]) > float(before["cooling"]), "the shown cooling rises with the radiator")
	check(fe.stats_label.text.contains("cooling %.1f/s" % float(after["cooling"])), "the readout shows the raised cooling")
	near(float(MechCatalog.loadout_stats(chassis, fe._loadout())["cooling"]), float(MechCatalog.chassis(chassis)["cooling"]),
		0.001, "(the catalog's loadout_stats leaves cooling at the chassis value)")
