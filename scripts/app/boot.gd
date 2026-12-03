class_name Boot
extends Node
## Entry point (from cast). A plain run opens the MENU (front end). Command-line options (after `--`):
##   --run-test <name>     run res://tests/<name>.gd and quit (test_runner.ps1)
##   --scene <res path>    open a specific scene instead of the menu (the lab: res://scenes/lab.tscn)
##   --settings-file <p>   read and write settings at this path instead of user://settings.cfg (tests, run.ps1 -Crew)
##   --quality <q>         low | medium | high: the graphics quality for this run, over the saved setting (not saved)
##   --head <id>           play this head for this run without saving it (run.ps1 -Crew gives each window its own)
##   --menu-shot <png>     save a screenshot of the menu after --menu-after seconds (default 1.5) and quit
##   --menu-screen <s>     open the menu on main | settings | hangar
##   --crew-shot <png>     (run.ps1 -Crew -ShotDir) save a screenshot once --crew-size players are in, then quit
##   --seed <N>            the mission seed: the test drive's city (solo, default 1), and the Launch (host or solo; without
##                         it the Launch rolls a fresh random seed and broadcasts it)
##   --stack               accepted and ignored: the multi-deck section stack is the only city (`--district` is gone)
##   --objectives          accepted and ignored: objectives are the only mission mode (user 2026-11-25 "Cut the legacy
##                         modes."; `--no-objectives` is gone and ignored too)
##   --no-renderer-relaunch  this process is the first launch's Compatibility relaunch (GraphicsQuality): don't again
##   --dev-pretend-integrated  DEV, hidden: treat the GPU as integrated (exercises that relaunch and the LOW auto quality)
##   --no-combat-log       no [Flow] damage lines in missions (CombatLog.FLAG, read by scripts/mission/pacing/combat_log.gd)
##   --net-host, --net-join <ip[:port]>, --net-port <P>, --net-link <preset>, --net-name <name>
##                         online dev flags (NetSession); the menu opens on the hangar once the crew is up.

const MENU_SCENE := "res://scenes/menu.tscn"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--run-test")
	if i >= 0 and i + 1 < args.size():
		_run_test(args[i + 1])
		return
	var file := arg_value(args, "--settings-file")
	if file != "":
		GameSettings.path = file
	GraphicsQuality.override_level = quality_flag(args)
	GraphicsQuality.pretend_integrated = args.has(GraphicsQuality.PRETEND_FLAG)
	var settings := GameSettings.load_settings()
	# First launch on an integrated GPU in an exported build: write override.cfg and start again as Compatibility, once.
	if GraphicsQuality.first_launch_relaunch(str(settings["renderer"])):
		get_tree().quit()
		return
	GameSettings.apply(settings, not args.has("--menu-shot") and not args.has("--crew-shot"))
	var renderer_note := GraphicsQuality.sync_renderer(str(settings["renderer"]))   # override.cfg for the next launch
	print("[Graphics] %s, quality %s%s, renderer %s%s" % [GraphicsQuality.adapter_note(), GraphicsQuality.name_of(GraphicsQuality.level()),
		" (--quality)" if GraphicsQuality.override_level >= 0 else "", GraphicsQuality.renderer_current(),
		(": " + renderer_note) if renderer_note != "" else ""]
		+ (" (first-launch relaunch)" if args.has(GraphicsQuality.NO_RELAUNCH_FLAG) else ""))
	# The profile goes into the session before NetSession's dev flags open a crew with it (they run deferred).
	var head := arg_value(args, "--head")
	var accent := arg_value(args, "--accent")   # run-only, like --head (run.ps1 -Crew gives each window its own)
	Session.set_profile(str(settings["player_name"]), head if MechCatalog.HEADS.has(head) else str(settings["head"]),
		str(settings["chassis"]), accent if LowPolyPalette.ACCENTS.has(accent) else str(settings["accent"]),
		settings["loadout"] as Dictionary)
	get_tree().change_scene_to_file.call_deferred(route(args))


## The scene a command line opens.
static func route(args: PackedStringArray) -> String:
	var explicit := arg_value(args, "--scene")
	return explicit if explicit != "" else MENU_SCENE


## The --quality flag's level (GraphicsQuality.LOW / MEDIUM / HIGH), or -1 (none or unknown).
static func quality_flag(args: PackedStringArray) -> int:
	var v := arg_value(args, "--quality")
	return GraphicsQuality.from_name(v, -1) if v != "" else -1


## The value after `key`, or "".
static func arg_value(args: PackedStringArray, key: String) -> String:
	var i := args.find(key)
	if i >= 0 and i + 1 < args.size():
		return args[i + 1]
	return ""


## A test never reads or writes the player's real settings (user://settings.cfg: their hangar loadout, graphics,
## controls): GameSettings.path goes to a fresh per-test file under user://test_settings/ (removed first, so every run
## starts from GameSettings.DEFAULTS: the chassis' default loadout), unless the command line names one with
## --settings-file. Tests that need their own file still set GameSettings.path themselves.
## One file per test name (and net link / role / index) AND per OS process id, so parallel runs never share one, not even
## two runs of the same test (R2.18: two bot runs started together shared a settings file and one loaded the other's
## chassis). Files older than TEST_SETTINGS_TTL are pruned so the folder doesn't grow with every process id.
## Boot.test_settings_file: the file this process got (tests that write their own settings use it).
const TEST_SETTINGS_DIR := "user://test_settings"
const TEST_SETTINGS_TTL := 6 * 3600   ## s
static var test_settings_file := ""


func _isolate_test_settings(test_name: String) -> void:
	var args := OS.get_cmdline_user_args()
	var file := arg_value(args, "--settings-file")
	if file == "":
		var role := arg_value(args, "--net-role")
		var idx := arg_value(args, "--net-index")
		var tag := test_name + ("_%s_%s%s" % [arg_value(args, "--net-link"), role, idx] if role != "" else "")
		tag += "_p%d" % OS.get_process_id()
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_SETTINGS_DIR))
		_prune_test_settings()
		file = "%s/%s.cfg" % [TEST_SETTINGS_DIR, tag]
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	GameSettings.path = file
	test_settings_file = file


## Deletes per-process test settings files older than TEST_SETTINGS_TTL (finished runs; a live run's file is newer).
static func _prune_test_settings() -> void:
	var now := int(Time.get_unix_time_from_system())
	for f: String in DirAccess.get_files_at(TEST_SETTINGS_DIR):
		var p := "%s/%s" % [TEST_SETTINGS_DIR, f]
		if f.ends_with(".cfg") and now - int(FileAccess.get_modified_time(p)) > TEST_SETTINGS_TTL:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


## W1.4: a test process never writes telemetry / notes where played rounds keep theirs (NetTelemetry.DIR, user://net, pruned
## at 40 files: test crews used to push the played round's CSV and notes out). Each test gets
## TEST_NET_DIR/<test>[_<link>_<role><index>] (Session.telemetry_dir; a test may still pick its own). Its godot output goes
## to test_runner.ps1's --log-file (test_logs/godot/), never user://logs, so it doesn't rotate the player's godot.log; and
## RoundLog stays off under --run-test.
const TEST_NET_DIR := "user://test_net"
static var test_telemetry_dir := ""


func _isolate_test_telemetry(test_name: String) -> void:
	var args := OS.get_cmdline_user_args()
	var role := arg_value(args, "--net-role")
	var tag := test_name + ("_%s_%s%s" % [arg_value(args, "--net-link"), role, arg_value(args, "--net-index")] if role != "" else "")
	test_telemetry_dir = "%s/%s" % [TEST_NET_DIR, tag]
	var sess := Net.session()
	if sess != null:
		sess.telemetry_dir = test_telemetry_dir


func _run_test(test_name: String) -> void:
	_isolate_test_settings(test_name)
	_isolate_test_telemetry(test_name)
	var path := "res://tests/%s.gd" % test_name
	if not ResourceLoader.exists(path):
		push_error("No such test: " + path)
		print(">>> [TEST FAILED] %s <<<" % test_name)
		get_tree().quit(2)
		return
	var script: GDScript = load(path)
	if script == null or not script.can_instantiate():
		push_error("Test failed to load (parse error?): " + path)
		print(">>> [TEST FAILED] %s <<<" % test_name)
		get_tree().quit(3)
		return
	var t: Node = script.new()
	t.name = test_name
	get_tree().root.add_child.call_deferred(t)
