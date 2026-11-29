extends TestCase
## BOTS WALK OUT OF THE ENTRY BAY FROM EVERY SLOT PAST IDLE CREWMATES (R2.31 shallow rework, 2026-11-28). A solo
## plan-mode mission (section seed SEED, the real stack and mission world, MissionScene.offline_crew 2): the offline
## crew's second mech (a Strider, as the hangar bots) is taken off puppet and driven by a CrewBot (its MissionBot, the
## game's bot pilot: MissionBot._bay_out_dir walks it out of the entry bay); the local mech (a Bulwark, test settings file)
## has no input and stands still. For each crew size n = 1..4 and each of its slots k (CityStack.entry_bay_slots(n)): the
## bot's mech starts in slot k facing its way, the local Bulwark stands idle in the first other slot and static Bulwark
## capsules (r 3.6, 8 m) in the rest (n = 1: the local mech parks in the bay's far back corner, off the way), the entry door
## open; within LIMIT s of game time the bot must stand PAST m in front of the door plane. Reports each run's time and,
## when it fails, where the bot stood and its last bay log line. Does not edit or depend on the bots' code beyond the
## public CrewBot / MissionBot wiring used by the game and tests/test_bot_bulwark_mixed.gd.

const TEST_TIMEOUT := 600
const SEED := 1
const LIMIT := 20.0
const PAST := 6.0
const SPEED := 2.0
const LIFT := 0.0

var _saved_path := ""


func _init() -> void:
	timeout_sec = 560.0


func setup() -> void:
	_saved_path = GameSettings.path
	if Boot.test_settings_file == "":
		GameSettings.path = "user://test_settings/bay_bots_p%d.cfg" % OS.get_process_id()
	var d := GameSettings.DEFAULTS.duplicate(true)
	d["chassis"] = "bulwark"
	d["loadout"] = BotProfile.get_loadout("bulwark")
	GameSettings.save_settings(d)
	MissionScene.solo_launch = {"seed": SEED, "mode": MissionScene.MODE_STACK}
	MissionScene.bot_profile = ""
	MissionScene.dev_bot_travel = false
	MissionScene.offline_crew = 2
	Engine.time_scale = SPEED
	var td := (load(MissionScene.SCENE) as PackedScene).instantiate() as MissionScene
	add_child(td)
	var w := 0.0
	while not td.loaded and w < 60.0:
		await get_tree().process_frame
		w += get_process_delta_time()
	await frames(4)
	if not check(td.mission != null and td.stack != null and td.stack.spawn_in_bay(), "the drive has its mission world and entry bay"):
		_restore(td)
		return
	var local := td.mech
	var bot_m: MechController = null
	for p: int in td.mechs:
		if td.mechs[p] != local:
			bot_m = td.mechs[p]
	if not check(bot_m != null, "the offline crew has a second mech"):
		_restore(td)
		return
	eq(local.chassis_id, "bulwark", "the idle local mech is a Bulwark")
	bot_m.puppet = false
	var cb := CrewBot.new()
	cb.name = "CrewBot_bay"
	td.add_child(cb)
	cb.setup(td, -2, bot_m, "veteran")
	cb.start()
	var mw := td.stack.mission
	var e := mw.entry_door()
	var door := mw.door_nodes()[MissionWorld.ENTRY_ID] as MissionGateDoor
	var runs := 0
	var passed := 0
	var worst := 0.0
	for n in range(1, 5):
		var slots := td.stack.entry_bay_slots(n)
		for k in n:
			var tag := "crew %d slot %d (%s bot)" % [n, k, bot_m.chassis_id]
			var statics: Array[StaticBody3D] = []
			var parked := false
			for j in n:
				if j == k:
					continue
				if not parked:
					_place(local, slots[j])
					parked = true
				else:
					statics.append(_idle(td, slots[j]))
			if not parked:     # alone: the local mech off the way, in the bay's far back corner
				var a := door.arc(door.ix0 + 5.0, door.bay_depth - 5.0)
				_place(local, Transform3D(slots[0].basis, td.stack.from_deck_arc(int(e["deck"]), a.x, a.y, 0.3)))
			_place(bot_m, slots[k])
			await get_tree().physics_frame
			# The entry door open (Missions may have shut it once the bay emptied in an earlier run).
			if not bool(mw.source_state(MissionWorld.ENTRY_ID)["passable"]):
				mw.open_source(MissionWorld.ENTRY_ID, mw.now, 1.0e6, mw.now)
				var ww := 0.0
				while not bool(mw.source_state(MissionWorld.ENTRY_ID)["passable"]) and ww < 15.0:
					await get_tree().physics_frame
					ww += Engine.time_scale / float(Engine.physics_ticks_per_second)
			var tt := 0.0
			var out := false
			var fr := e["frame"] as Transform3D
			while tt < LIMIT:
				await get_tree().physics_frame
				tt += Engine.time_scale / float(Engine.physics_ticks_per_second)
				if (fr.affine_inverse() * bot_m.global_position).z > PAST:
					out = true
					break
			runs += 1
			var l := fr.affine_inverse() * bot_m.global_position
			if out:
				passed += 1
				worst = maxf(worst, tt)
			print("[bay_bots] %s: %s after %.1f s (at x %.1f, %.1f m %s the door plane)" % [tag, "OUT" if out else "STILL IN",
					tt, l.x, absf(l.z), "past" if l.z > 0.0 else "behind"])
			check(out, "%s: the bot walks out past the door within %.0f s (stands at x %.1f depth %.1f)" % [tag, LIMIT, l.x, -l.z])
			for b in statics:
				b.queue_free()
			await get_tree().physics_frame
	print("[bay_bots] %d / %d runs out, slowest %.1f s" % [passed, runs, worst])
	_restore(td)


func _place(m: MechController, xf: Transform3D) -> void:
	m.global_transform = xf
	m.velocity = Vector3.ZERO


func _idle(td: MissionScene, xf: Transform3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 3.6
	cap.height = 8.0
	cs.shape = cap
	body.add_child(cs)
	td.add_child(body)
	body.global_transform = Transform3D(xf.basis, xf.origin + xf.basis.y * 4.0)
	return body


func _restore(td: MissionScene) -> void:
	Engine.time_scale = 1.0
	MissionScene.offline_crew = 0
	MissionScene.solo_launch = {}
	GameSettings.path = _saved_path
	if td != null:
		td.queue_free()
	await frames(2)
	finish()
