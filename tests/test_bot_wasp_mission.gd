extends "res://tests/wasp_bot_case.gd"
## The mission bot in a WASP plays a whole solo plan-mode mission (tests/wasp_bot_case.gd, tests/bot_obj_case.gd):
## no cheat, bonuses off, it must WIN (every primary, the extraction hold, exit bay) within `limit` s of game time.
## Env WASP_SEED=<n> plays another seed for multi-seed win-rate surveys.

const SERIAL := true   # a bot-played mission: alone after the batch
const TEST_TIMEOUT := 600   # test_runner: wall s (limit / 2x speed + load + slack)


func _init() -> void:
	seed_n = 1
	goal_id = ""
	limit = 950.0
	super()
