extends TestCase
## Sweep drone stragglers (docs/design/balance-r218-bulwark.md proposal 3, docs/design/pacing-director.md 1.5a): a sweep
## whose deck has only 1..MissionRules.SWEEP_DRONE_STRAGGLERS scout drones left (and no wave owed) counts done after
## SWEEP_DRONE_GRACE s of mission time (facts.t); a non-drone hostile, a third drone or a wave owed resets the timer; the
## drones are not removed (the rules only stop waiting on them). Plus MissionFlow's "drones" fact counts only scout
## drones (enemy_type "drone", not the drop drone), by spawn_deck.

const GRACE := MissionRules.SWEEP_DRONE_GRACE


func setup() -> void:
	_lone_drones()
	_drone_and_trooper()
	_third_drone_resets()
	_wave_owed_resets()
	_drones_stay()
	_no_clock()
	_drones_fact()
	finish()


## Deck 0: a sweep (primary); deck 1: a flag primary so the mission stays on after the sweep.
func _rules() -> MissionRules:
	var mp := MissionPlan.new()
	mp.deck_count = 2
	mp.objectives = [
		{"id": "d0_p", "type": "sweep", "deck": 0, "role": "primary", "site": {"x": 0.0, "s": 0.0}, "radius": 0.0,
			"needs": [], "params": {}},
		{"id": "d1_p", "type": "flag", "deck": 1, "role": "primary", "site": {"x": 0.0, "s": 0.0}, "radius": 14.0,
			"needs": [], "params": {"hold": 20.0}}]
	return MissionRules.make(SectionPlan.make({"seed": 3.0, "decks": 2.0}), {"plan": mp})


func _facts(t: float, alive: int, drones: int, waves_left: int = 0) -> Dictionary:
	return {"t": t, "enemies": [alive, 0], "drones": [drones, 0], "waves_left": [waves_left, 0],
		"crew": [{"peer": 1, "downed": false, "deck": 0, "x": 0.0, "s": 0.0}]}


## Steps the rules from t0 to t1 in 0.5 s ticks with the same counts; the first t at which the sweep is done (-1 never).
func _run(m: MissionRules, t0: float, t1: float, alive: int, drones: int, waves_left: int = 0) -> float:
	var t := t0
	while t <= t1 + 0.001:
		m.evaluate(_facts(t, alive, drones, waves_left))
		if m.obj_state("d0_p") == "done":
			return t
		t += 0.5
	return -1.0


## (a) 1 or 2 scout drones left: done SWEEP_DRONE_GRACE s after they became the only hostiles, not before.
func _lone_drones() -> void:
	for n in [1, 2]:
		var m := _rules()
		m.evaluate(_facts(0.0, 5, 1))       # a fight: a trooper squad and a drone
		eq(m.obj_state("d0_p"), "active", "%d drone(s): the sweep is active" % n)
		var done_at := _run(m, 10.0, 60.0, n, n)
		near(done_at, 10.0 + GRACE, 0.01, "%d drone(s) left from t 10: the sweep is done at t 10 + grace" % n)
		eq(m.outcome, "", "%d drone(s): the mission goes on (deck 1's flag)" % n)
		eq(m.left_on(0), n, "%d drone(s): still counted alive on the deck" % n)


## (b) a drone plus a trooper: the sweep stays open however long.
func _drone_and_trooper() -> void:
	var m := _rules()
	eq(_run(m, 0.0, 200.0, 2, 1), -1.0, "a drone and a trooper: the sweep never ends on the grace")
	eq(m.obj_state("d0_p"), "active", "drone + trooper: still active")
	# The trooper dies: the grace starts from then.
	near(_run(m, 200.5, 300.0, 1, 1), 200.5 + GRACE, 0.01, "the trooper dies at t 200.5: done a grace later")


## (c) a third drone arriving (or a non-drone, a wave) resets the timer.
func _third_drone_resets() -> void:
	var m := _rules()
	eq(_run(m, 0.0, 15.0, 2, 2), -1.0, "two drones for 15 s: not yet")
	m.evaluate(_facts(15.5, 3, 3))
	eq(m.obj_state("d0_p"), "active", "a third drone arrives: still active")
	eq(_run(m, 16.0, 30.0, 3, 3), -1.0, "three drones: no grace at all")
	# Back to two at t 30: the grace starts over (not counted from t 0).
	near(_run(m, 30.0, 80.0, 2, 2), 30.0 + GRACE, 0.01, "back to two drones at t 30: done at t 30 + grace")
	# A trooper turning up mid-grace resets it too.
	var r := _rules()
	eq(_run(r, 0.0, 12.0, 1, 1), -1.0, "one drone for 12 s: not yet")
	r.evaluate(_facts(12.5, 2, 1))
	near(_run(r, 13.0, 60.0, 1, 1), 13.0 + GRACE, 0.01, "a trooper at t 12.5 (killed by 13): done at t 13 + grace")


## A wave still owed to the deck holds the sweep open and resets the timer like a hostile.
func _wave_owed_resets() -> void:
	var m := _rules()
	eq(_run(m, 0.0, 100.0, 1, 1, 1), -1.0, "one drone and a wave owed: never done")
	near(_run(m, 100.5, 200.0, 1, 1, 0), 100.5 + GRACE, 0.01, "the wave is no longer owed: done a grace later")


## (d) the drones are still alive after the sweep completes: the done latches with them reported alive, the rules
## never ask anything to despawn, and a later drone count changes nothing.
func _drones_stay() -> void:
	var m := _rules()
	near(_run(m, 0.0, 40.0, 2, 2), GRACE, 0.01, "two drones: done at the grace")
	for t in [21.0, 30.0, 60.0, 120.0]:
		m.evaluate(_facts(t, 2, 2))
		eq(m.obj_state("d0_p"), "done", "t %s: the sweep stays done with the drones alive" % t)
		eq(m.left_on(0), 2, "t %s: both drones still alive on deck 0 (the rules don't remove them)" % t)
	check((m.state()["done"] as Array).has("d0_p"), "state(): the sweep is done for clients")
	eq(m.net_fields().get("_straggle_t", -1), Net.PRIVATE, "the straggler timer is PRIVATE (never sent)")
	# A client mirrors the host's state: done without any timer of its own.
	var c := _rules()
	c.apply_state(m.state())
	eq(c.obj_state("d0_p"), "done", "client: the sweep's done comes through the replicated state")
	eq(c.left_on(0), 2, "client: the drones are still counted alive")
	m.evaluate(_facts(130.0, 4, 1))
	eq(m.obj_state("d0_p"), "done", "more hostiles after the sweep: still done (latched)")


## Without facts.t the timer never runs (the old rule: done only at 0 alive).
func _no_clock() -> void:
	var m := _rules()
	for i in 100:
		m.evaluate({"enemies": [1, 0], "drones": [1, 0], "waves_left": [0, 0],
			"crew": [{"peer": 1, "downed": false, "deck": 0, "x": 0.0, "s": 0.0}]})
	eq(m.obj_state("d0_p"), "active", "no facts.t: no grace")
	# Without the drones fact (older callers, tests): the old rule.
	var o := _rules()
	for t in range(0, 100):
		o.evaluate({"t": float(t), "enemies": [1, 0], "crew": [{"peer": 1, "downed": false, "deck": 0, "x": 0.0, "s": 0.0}]})
	eq(o.obj_state("d0_p"), "active", "no drones fact: the sweep waits for 0 alive")


## MissionFlow's "drones" fact: scout drones only (not the drop drone, not troopers), by spawn_deck, clamped to the decks.
func _drones_fact() -> void:
	var flow := MissionFlow.new()
	var units: Array = []
	var specs := [[EnemyDrone.new(), 0], [EnemyDrone.new(), 0], [EnemyDrone.new(), 2], [EnemyTrooper.new(), 0],
		[EnemyDropDrone.new(), 1], [EnemyDrone.new(), 9]]
	for sp: Array in specs:
		var e: EnemyBase = sp[0]
		e.spawn_deck = int(sp[1])
		units.append(e)
	eq(flow._drones_per_deck(units, 3), [2, 0, 2] as Array[int], "drones per deck: 2 on deck 0, none on 1 (drop drone), "
		+ "2 on deck 2 (one clamped from deck 9)")
	eq((units[4] as EnemyBase).enemy_type, "dropship", "the drop drone is not a scout drone")
	for e: EnemyBase in units:
		e.free()
	flow.free()
