extends "res://tests/bot_obj_case.gd"
## Shared body of test_bot_wasp_*: tests/bot_obj_case.gd (the mission bot ALONE plays a solo plan-mode stack mission,
## no cheat) with the local mech a WASP (hover gunship: MechCatalog "wasp").
## Env WASP_SEED overrides `seed_n` for multi-seed win-rate surveys.

var chassis := "wasp"
var loadout := {}
var _saved_path := ""


func setup() -> void:
	var v := OS.get_environment("WASP_SEED")
	if v.is_valid_int():
		seed_n = int(v)
	_saved_path = GameSettings.path
	if Boot.test_settings_file == "":
		GameSettings.path = "user://test_settings/wasp_bot_p%d.cfg" % OS.get_process_id()
	var d := GameSettings.DEFAULTS.duplicate(true)
	d["chassis"] = chassis
	d["loadout"] = loadout if not loadout.is_empty() else BotProfile.get_loadout(chassis)
	GameSettings.save_settings(d)
	print("[Test] chassis %s, loadout %s, seed %d" % [chassis, str(d["loadout"]), seed_n])
	await super.setup()


func _restore() -> void:
	super._restore()
	if _saved_path != "":
		GameSettings.path = _saved_path
