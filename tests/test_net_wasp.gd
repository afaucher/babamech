extends NetTest
const QUIET_SECTION := true   # TEST-ONLY QuietSectionFixture (docs/testing.md "Fixtures"): no director, no objectives
## The Wasp across machines (docs/design/wasp-hover.md section 3 and build step 4): a real crew mission of 2, once per
## link (off, coast). Host A flies a Strider with a repair drone; client B picks the Wasp (Session.set_profile before the
## hello, as the hangar does). No new streamed state: the puppet's landed / flying pose comes from the snapshot's
## grounded flag (MechController.grounded() = landed for a hover body), its fans from the mirrored fan HP
## (MechPuppet -> PlayerTarget.sync_fans), its altitude from the streamed 3D position.
## 1. Both machines see each other's chassis (A's puppet of B is a Wasp in hover mode, B's puppet of A a Strider); B
##    starts landed (on its legs, ~0 m over the floor) and A's puppet shows it landed.
## 2. B climbs, strafes, holds and lands: A's puppet follows in 3D (rising while B climbs, within POS_TOL at each settled
##    point, the altitude agreeing), flying (not grounded) in the air and landed again after the touchdown.
## 3. B's own machine damages its right fan (the owner applies it): A's puppet target shows the same fan fraction.
## 4. In the air B loses that fan: downed on both machines (A: puppet target disabled, one working fan, no flight); B drops
##    onto its legs and A's puppet lands with it.
## 5. A launches its repair drone beside B: B's own machine revives (both fans back, can fly), B lifts off and A sees it fly.
## 6. B goes down again and holds the respawn key: redeployed on its legs, fully restored, A agrees on its position.

const PEERS := 2
const SEED := 11
const POS_TOL := 1.0              ## m: a puppet vs its owner, both settled
const HP_TOL := 0.012             ## component fraction: one snapshot step (1/254) plus rounding
const LIFE := 8.0                 ## s: the drone's life here (overrides the catalog's 60 on every machine)

var td: MissionScene
var world: CombatWorld


func run_host() -> void:
	net_timeout = 150.0
	var lo := Session.local_loadout()
	lo["back"] = "repair_drone"
	Session.set_profile(Session.player_name, Session.local_head(), "strider", "", lo)
	if not check(await until(func() -> bool: return Session.roster.size() == peers, 30.0), "the crew gathers"):
		return
	check(Session.mission.host_launch(SEED), "the host launches the mission")
	if not await _load_and_go():
		return
	if not check(await wait_reports("ready", 1, 40.0), "the client is ready"):
		return
	var b: int = peers_with("ready")[0]
	eq(str(Session.roster[b]["chassis"]), "wasp", "the host accepted B's Wasp (roster chassis)")
	var pb: MechPuppet = td.crew_sync.puppets.get(b)
	var tb: PlayerTarget = td.crew_sync.targets.get(b)
	if not check(pb != null and tb != null, "the host has B's puppet and target"):
		return
	# 1. Chassis on both machines, the landed start.
	eq(pb.mech.chassis_id, "wasp", "A's puppet of B is a Wasp (controller)")
	eq(MechSpawn.rig_of(pb.mech).model.chassis_id, "wasp", "and its model")
	check(pb.mech.hover_mode, "A's puppet of B is in hover mode")
	eq(tb.chassis, "wasp", "A's target for B is the Wasp's (fans in the leg slots)")
	var rb: Dictionary = reported(b, "ready")
	eq(str(rb["own"]), "wasp", "B flies a Wasp")
	eq(str(rb["host"]), "strider", "B's puppet of A is a Strider")
	check(bool(rb["grounded"]) and float(rb["alt"]) < 0.6, "B starts landed on its legs (alt %.2f)" % float(rb["alt"]))
	check(await until(func() -> bool: return pb.mech.grounded(), 5.0), "A's puppet shows B landed")
	eq(pb.mech.working_fans(), 2, "A's puppet: two working fans")
	# 2. Climb, strafe, land: the puppet follows in 3D.
	var y0 := pb.mech.altitude()
	command(b, "fly", {"key": "fly1", "climb": 1.0, "move": Vector2.ZERO, "t": 1.5})
	var rising := 0
	var last := pb.mech.altitude()
	var t := 0.0
	while t < 1.5:
		await sleep(0.1)
		t += 0.1
		var a := pb.mech.altitude()
		if a > last + 0.05:
			rising += 1
		last = a
	check(rising >= 5, "A's puppet rises while B climbs (%d rising samples)" % rising)
	await wait_reports("fly1", 1, 10.0)
	await _agree_pos(b, pb, "after the climb", "pos1")
	check(not pb.mech.grounded() and pb.mech.altitude() > y0 + 6.0, "A's puppet is flying (alt %.1f)" % pb.mech.altitude())
	# (0.6 s: since the full-body collider, 2026-11-29, a 1.2 s strafe took the 9.7 m fan deck over a ledge on the entry
	# bay's side, where it rested 9.5 m up instead of landing)
	command(b, "fly", {"key": "fly2", "climb": 0.0, "move": Vector2(1, 0), "t": 0.6})
	await wait_reports("fly2", 1, 10.0)
	await _agree_pos(b, pb, "after the strafe", "pos2")
	command(b, "fly", {"key": "fly3", "climb": -1.0, "move": Vector2.ZERO, "t": 6.0, "until_landed": true})
	await wait_reports("fly3", 1, 15.0)
	check(bool((reported(b, "fly3") as Dictionary)["grounded"]), "B landed")
	check(await until(func() -> bool: return pb.mech.grounded(), 3.0), "A's puppet shows B landed again")
	await _agree_pos(b, pb, "after the landing", "pos3")
	# 3. Fan damage on the owner shows here.
	command(b, "hurt", {"key": "hurt1", "comp": "leg_r", "amount": 40.0})
	if check(await wait_reports("hurt1", 1, 10.0), "B hurt its right fan"):
		var want := float((reported(b, "hurt1") as Dictionary)["frac"])
		check(want < 0.9, "B's right fan took damage (%.2f)" % want)
		check(await until(func() -> bool: return absf(float(tb.component_fractions().get("leg_r", -1.0)) - want) < HP_TOL, 3.0),
			"A's puppet target shows B's right fan at %.2f (%.2f)" % [want, float(tb.component_fractions().get("leg_r", -1.0))])
		check(not tb.disabled and pb.mech.working_fans() == 2, "one damaged fan still flies")
	# 4. Fan loss in the air downs it on both machines.
	command(b, "fly", {"key": "fly4", "climb": 1.0, "move": Vector2.ZERO, "t": 1.0})
	await wait_reports("fly4", 1, 10.0)
	command(b, "hurt", {"key": "hurt2", "comp": "leg_r", "amount": 1000.0, "fall": true})
	check(await until(func() -> bool: return tb.disabled, 5.0), "A sees B downed (fan loss)")
	check(pb.mech.working_fans() == 1 and pb.mech.downed and not pb.mech.can_fly(), "A's puppet: one fan, downed, cannot fly")
	var pm := MechSpawn.rig_of(pb.mech).model
	check(pm.fan_broken(1) and not pm.fan_broken(-1), "A's puppet shows B's right fan destroyed (bent guard, jammed rotor)")
	if check(await wait_reports("hurt2", 1, 15.0), "B fell"):
		var h: Dictionary = reported(b, "hurt2")
		check(bool(h["disabled"]) and bool(h["grounded"]) and float(h["alt"]) < 0.6, "B is down on its legs (%s)" % [h])
	check(await until(func() -> bool: return pb.mech.grounded(), 3.0), "A's puppet dropped onto its legs")
	# 5. A's drone revives B; B lifts off.
	td.mech.global_position = pb.mech.global_position + pb.mech.global_basis.x * 8.0 + pb.mech.up() * 1.0
	td.mech.velocity = Vector3.ZERO
	MechSpawn.rig_of(td.mech).gait.reset([])
	await sleep(0.5)
	var rack := td.combat.rack
	var n := rack.hardpoints.find("back") + 1
	check(n > 0 and rack.activate(n), "A launches its repair drone")
	check(await until(func() -> bool: return not tb.disabled, 12.0), "A sees B revived")
	check(await until(func() -> bool: return pb.mech.working_fans() == 2 and pb.mech.can_fly(), 3.0), "A's puppet: both fans back, can fly")
	check(not pm.fan_broken(1), "A's puppet: the right fan looks whole again")
	command(b, "fly", {"key": "fly5", "climb": 1.0, "move": Vector2.ZERO, "t": 1.0})
	if check(await wait_reports("fly5", 1, 10.0), "B tried to lift off"):
		var f: Dictionary = reported(b, "fly5")
		check(not bool(f["grounded"]) and float(f["alt"]) > 2.0, "B lifted off after the revive (alt %.1f)" % float(f["alt"]))
	check(await until(func() -> bool: return not pb.mech.grounded() and pb.mech.altitude() > 2.0, 3.0), "A sees B fly again")
	# 6. Redeploy: down again, hold respawn.
	check(await until(func() -> bool: return world.drone_of("player1") == null, LIFE + 6.0), "A's drone flew home")
	command(b, "hurt", {"key": "hurt3", "comp": "leg_l", "amount": 1000.0, "hold": true})
	check(await until(func() -> bool: return tb.redeploying, DownedRules.RESPAWN_HOLD + 6.0), "A sees B redeploying")
	check(await until(func() -> bool: return not tb.disabled, DownedRules.RESPAWN_PENALTY + 5.0), "A sees B redeployed")
	await sleep(1.0)
	command(b, "state", {})
	if check(await wait_reports("state", 1, 10.0), "B reports after the redeploy"):
		var s: Dictionary = reported(b, "state")
		check(bool(s["grounded"]) and float(s["alt"]) < 0.6, "B redeployed on its legs (alt %.2f)" % float(s["alt"]))
		check(bool(s["can_fly"]), "B can fly after the redeploy")
		for k: String in (s["hp"] as Dictionary):
			near(float(s["hp"][k]), 1.0, 0.01, "B's %s at full" % k)
		var off := pb.mech.global_position.distance_to(s["pos"] as Vector3)
		print("[net_wasp] %s: B redeployed at %s; A's puppet %.2f m off" % [link, s["pos"], off])
		check(off < POS_TOL, "A agrees on B's redeploy position (%.2f m)" % off)
		check(pb.mech.grounded(), "A's puppet shows B landed at its redeploy point")
	command(b, "finish", {})
	check(await wait_done(1, 20.0), "the client is done")


func run_client() -> void:
	net_timeout = 150.0
	Session.set_profile(Session.player_name, Session.local_head(), "wasp")   # the hangar's path: chassis in the profile
	var why := await connect_client()
	if not check(why == "", "welcomed (%s)" % why):
		return
	if not check(await until(func() -> bool: return not Session.mission.params.is_empty(), 40.0), "the host's launch arrives"):
		return
	if not await _load_and_go():
		return
	await sleep(0.5)
	var host_m := td.mech_of(1)
	report("ready", {"own": td.rig.model.chassis_id, "host": MechSpawn.rig_of(host_m).model.chassis_id if host_m != null else "",
		"grounded": td.mech.grounded(), "alt": td.mech.altitude()})
	var m := td.mech
	var pt := td.combat.player_target
	while true:
		var c := await wait_command(120.0)
		if not check(not c.is_empty(), "the host's next command arrives"):
			return
		var data: Dictionary = c.get("data", {}) if c.get("data") is Dictionary else c
		match str(c["cmd"]):
			"finish":
				return
			"fly":
				m.climb_input = float(data["climb"])
				m.move_input = data["move"]
				var tt := 0.0
				while tt < float(data["t"]):
					await get_tree().physics_frame
					tt += get_physics_process_delta_time()
					if bool(data.get("until_landed", false)) and m.grounded():
						break
				m.climb_input = 0.0
				m.move_input = Vector2.ZERO
				await sleep(1.2)   # settle (the drift stops, the height hold catches)
				report(str(data["key"]), {"pos": m.global_position, "alt": m.altitude(), "grounded": m.grounded()})
			"pos":
				report(str(data["key"]), {"pos": m.global_position, "alt": m.altitude()})
			"hurt":
				pt.apply_damage(float(data["amount"]), str(data["comp"]), "test")
				if bool(data.get("hold", false)):
					pt.respawn_held = true
					await until(func() -> bool: return pt.redeploying, DownedRules.RESPAWN_HOLD + 3.0)
					pt.respawn_held = false
					continue
				if bool(data.get("fall", false)):
					await until(func() -> bool: return m.grounded(), 10.0)
					await sleep(0.3)
				var mx := float(pt.max_hp.get(str(data["comp"]), 1.0))
				report(str(data["key"]), {"frac": float(pt.hp.get(str(data["comp"]), 0.0)) / mx, "disabled": pt.disabled,
					"grounded": m.grounded(), "alt": m.altitude()})
			"state":
				report("state", {"pos": m.global_position, "alt": m.altitude(), "grounded": m.grounded(), "can_fly": m.can_fly(),
					"hp": pt.component_fractions()})


func _load_and_go() -> bool:
	check(await until(func() -> bool: return Session.mission.seconds_to_load() <= 0.0, 10.0), "start_t comes on the shared clock")
	td = (load(MissionScene.SCENE) as PackedScene).instantiate() as MissionScene
	add_child(td)
	await frames(2)
	if not check(td.crewed and td.crew_sync != null and td.combat.net != null and td.downed != null, "the crew mission runs"):
		return false
	td.combat.squad.clear_enemies()
	td.combat.enemies.clear()
	td.drive_override = true
	td.mech.move_input = Vector2.ZERO
	world = td.combat.world
	world.overrides["repair_drone"] = {"life": LIFE}
	if not check(await until(func() -> bool: return Session.mission.phase == NetMission.RUNNING and not td.held, 40.0),
			"the load barrier passes"):
		return false
	if not check(await until(func() -> bool: return td.crew_sync.puppets.size() == peers - 1, 10.0), "the puppets exist"):
		return false
	td.combat.squad.clear_enemies()
	await sleep(0.6)   # the landed start settles (MechController.set_landed's settle step)
	return true


## B's settled position (asked now) against A's puppet of it.
func _agree_pos(b: int, pb: MechPuppet, tag: String, key: String) -> void:
	await sleep(0.4)   # the interpolation delay: the puppet shows the settled state
	command(b, "pos", {"key": key})
	if not await wait_reports(key, 1, 10.0):
		return
	var r: Dictionary = reported(b, key)
	var off := pb.mech.global_position.distance_to(r["pos"] as Vector3)
	print("[net_wasp] %s %s: B alt %.2f, A's puppet alt %.2f, %.2f m off (B at %s, A's own mech at %s)" % [link, tag, float(r["alt"]),
		pb.mech.altitude(), off, str(pb.mech.global_position), str(td.mech.global_position) if td.mech != null else "-"])
	check(off < POS_TOL, "%s: A's puppet within %.1f m of B (%.2f)" % [tag, POS_TOL, off])
	check(absf(pb.mech.altitude() - float(r["alt"])) < POS_TOL, "%s: the altitudes agree (%.2f vs %.2f)" % [tag, pb.mech.altitude(), float(r["alt"])])
