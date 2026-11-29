extends TestCase
## A SINKING RAMP'S MOUTH CANNOT BE HOPPED OVER SIDEWAYS (playtest R2.30a, 2026-11-28). Over a top part's first metres
## (from the mouth until the ribbon is CityStreets.MOUTH_DROP below the deck) each parapet is a raised wall
## CityStreets.MOUTH_TOP over the deck, drawn and collided alike (it was an invisible guard before). On the real stack of a
## few sections, at every top part's raised stretch (a third and two thirds of the way along it, past the end pylon), a
## real Strider and a real Bulwark (MechSpawn, stepped by hand: StuckProbe) start beside each parapet, on the ramp's lane
## and on the deck outside the floor hole, face the parapet, and hop at it: thrust while pressing toward it until HOP_RISE
## up (an apex of ~4-5.5 m, which clears the ordinary 2.5 m parapet guard by far), then keep pressing for 2 s and land. Each
## must land on the side it started: on the ramp's lane (not over the parapet onto the deck), or on the deck (not in the
## cut). Heights are limited by heat alone (no hop ceiling), so a long burn clears any wall; this is about a hop.

const SEEDS := [9, 4]
const DT := 1.0 / 60.0
## m over the start where the thrust is cut: the apex is then ~5.5 m over the start (Strider; the coast adds ~2.5 m), over
## the ordinary 2.5 m parapet guard with room to spare and under the raised parapet's 6.5 m. At 3.5 m a Strider from the
## deck peaks at 6.5-6.6 m and does clear it (heat alone limits height: a long burn clears any wall).
const HOP_RISE := 3.0
const PUSH := 120              ## steps pressing toward the parapet after the cut
const LAND := 360              ## steps at most to land after that
const AT: Array[float] = [1.0 / 3.0, 2.0 / 3.0]     ## where along the raised stretch past the pylon

var hops := 0


func setup() -> void:
	timeout_sec = 240.0
	for seed_: int in SEEDS:
		await _section(seed_)
	print("[mouth_guard] %d hops" % hops)
	check(hops >= 16, "enough hops ran (%d)" % hops)
	finish()


func _section(seed_: int) -> void:
	var stack := CityStack.new()
	add_child(stack)
	stack.build(SectionPlan.make({"seed": seed_}))
	await get_tree().physics_frame
	await get_tree().physics_frame
	for chassis: String in ["strider", "bulwark"]:
		var m := MechSpawn.make("chicken", chassis)
		add_child(m)
		await get_tree().physics_frame
		m.set_physics_process(false)
		for k in stack.decks.size():
			var pr := StuckProbe.new(m, stack.deck_ring(k))
			for r: Dictionary in stack.decks[k].plan.ramps:
				var mg := CityStreets.mouth_guard(r)
				if is_nan(mg.x):
					continue
				var dir := signf(mg.y - mg.x)
				var sp := mg.x + dir * CityStreets.END_L
				for t: float in AT:
					var s := lerpf(sp, mg.y, t)
					for side: float in [-1.0, 1.0]:
						_hop(pr, seed_, k, r, chassis, s, side, true)
						_hop(pr, seed_, k, r, chassis, s, side, false)
		m.queue_free()
		await get_tree().physics_frame
	stack.queue_free()
	await frames(2)


## One hop at the parapet on `side` (-1: x0, +1: x1) at s, from the ramp's lane (`on_ramp`) or the deck outside the hole.
func _hop(pr: StuckProbe, seed_: int, k: int, r: Dictionary, chassis: String, s: float, side: float, on_ramp: bool) -> void:
	var x0 := float(r["x0"])
	var x1 := float(r["x1"])
	var xo := x0 if side < 0.0 else x1
	var cap := pr.radius()
	var where := "seed %d deck %d ramp x %.0f..%.0f s %.1f, the %s from %s beside the %s parapet" % [seed_, k, x0, x1, s,
			chassis, "the ramp" if on_ramp else "the deck", "x0" if side < 0.0 else "x1"]
	var start := Vector3.INF
	var x := 0.0
	for gap: float in [0.4, 1.5, 3.0]:     # the deck beside a hole may have a railing, a sign or a tree near the curb
		x = xo - side * (CityStreets.PARAPET_W + cap + gap) if on_ramp else xo + side * (CityDims.HOLE_CURB + cap + gap)
		start = pr.stand(x, s, 12.0)
		if not on_ramp and start != Vector3.INF and pr.rk.world_to_arc(start).z > 0.8:
			start = Vector3.INF          # on a podium or a roof beside the hole, not the deck
		if start != Vector3.INF or on_ramp:
			break
	if start == Vector3.INF:
		check(not on_ramp, "%s: a start point fits on the lane (x %.1f)" % [where, x])
		print("[mouth_guard] %s: no room to stand on the deck there, skipped" % where)
		return
	var m := pr.mech
	pr.place(start)
	for i in 10:
		m.step(DT)
	var h0 := pr.rk.world_to_arc(m.global_position).z
	pr.face(Vector2(side if on_ramp else -side, 0.0))      # toward the parapet
	m.move_input = Vector2(0, 1)
	m.thrust_input = true
	var apex := h0
	var n := 0
	while n < 180 and pr.rk.world_to_arc(m.global_position).z - h0 < HOP_RISE:
		m.step(DT)
		n += 1
	m.thrust_input = false
	for i in PUSH:
		m.step(DT)
		apex = maxf(apex, pr.rk.world_to_arc(m.global_position).z)
	m.move_input = Vector2.ZERO
	n = 0
	while not m.grounded() and n < LAND:
		m.step(DT)
		n += 1
	hops += 1
	var a := pr.rk.world_to_arc(m.global_position)
	print("[mouth_guard] %s: apex %.1f m over the deck, landed at x %.2f h %.2f" % [where, apex, a.x, a.z])
	check(apex - h0 > CityStreets.PARAPET_GUARD + 1.0, "%s: the hop rose %.1f m (it would clear the ordinary parapet guard)" % [where, apex - h0])
	if on_ramp:
		var inner := (x1 - x0) * 0.5 - CityStreets.PARAPET_W + 0.05
		check(absf(a.x - (x0 + x1) * 0.5) < inner and a.z > CityPlan.ramp_height(r, a.y) - 0.5,
				"%s: lands on the ramp's lane, not over the raised parapet (at x %.2f s %.2f h %.2f, apex %.1f)" % [where, a.x, a.y, a.z, apex])
	else:
		var outside := a.x < x0 if side < 0.0 else a.x > x1
		check(outside and a.z > -0.3, "%s: lands on the deck, not in the cut (at x %.2f s %.2f h %.2f, apex %.1f)" % [where, a.x, a.y, a.z, apex])
