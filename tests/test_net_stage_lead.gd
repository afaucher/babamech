extends NetTest
## W1.7 over the wire, a crew of 2 (host + c1), once per link (off, coast): every unit of a group exists on the CLIENT
## (its puppet, from EnemySync's "add") at least MARGIN s before its door / hatch starts to open there (the door order is
## a scheduled effect at open_at on the shared clock), on every source kind: gate bay, lift car, ramp, shaft (orders made
## as the director makes them: MissionFlow.dispatch_order, open_at = now + TELEGRAPH[kind]) and an air door (a dropship,
## EnemySquad.request_dropship). The client's puppet first appears where the host created the unit (its hidden start:
## the "add" carries the start, never the goal spot in the open). The host's own units exist from the order.

const PEERS := 2
const SEED := 1
const PLAN := {"hold": 6.0, "linger": 600.0}
const DIRECTOR := {"rest_first": 100000.0, "rest_last": 100000.0, "arrival_rest": 100000.0, "quiet_cap": 100000.0,
	"scout_every": 100000.0, "call_every": 100000.0, "patrols": 0}
const MARGIN := 0.3               ## s a puppet must exist before its door begins to open
const POS_TOL := 3.0              ## m: the puppet's first spot vs the host's creation spot
const UNITS := 4

var td: MissionScene
var sync: EnemySync
var seen := {}                    ## client: net id -> [host_time, wave, type, position]


func run_host() -> void:
	net_timeout = 300.0
	MissionFlow.test_plan = PLAN
	MissionFlow.test_director = DIRECTOR
	if not check(await until(func() -> bool: return Session.roster.size() == peers, 30.0), "the crew gathers"):
		return
	check(Session.mission.host_launch(SEED), "the host launches the mission")
	if not await _load_and_go():
		return
	var sq := td.combat.squad
	for e in sq.enemies:
		e.ai_mode = "idle"
	if not check(await wait_reports("ready", peers - 1, 40.0), "the client has the enemy manifest"):
		return
	var c1 := _peer_named("c1")
	var mf := td.mission
	var mw := td.stack.mission
	var created := {}             # net id -> [t, wave, pos]
	sq.enemy_spawned.connect(func(e: EnemyBase) -> void:
		created[e.net_id] = [Session.host_time(), e.wave, e.global_position])
	var cases := []               # [kind, wave, source, open_at]
	var srcs := _sources()
	print("[stage lead] sources %s" % str(srcs))
	for kind: String in ["gate", "lift", "shaft", "ramp"]:
		if not check(srcs.has(kind), "seed %d has a %s source" % [SEED, kind]):
			continue
		var sid := str(srcs[kind][0])
		var k := int(srcs[kind][1])
		var wid := "nl_" + kind
		mf.director._groups.append(PacingDirector._record({"id": wid, "share": 0.0, "theme": "light", "units": UNITS,
			"source": sid}, k, "patrol"))
		var t := Session.host_time()
		var open_at := t + float((mf.director.options["telegraph"] as Dictionary).get(kind, PacingDirector.MIN_LEAD))
		mf.dispatch_order({"wave": wid, "deck": k, "source": sid, "open_at": open_at, "max_units": UNITS, "reason": "test"}, t)
		cases.append([kind, wid, sid, open_at])
		await until(func() -> bool: return Session.host_time() >= open_at + 4.0, 30.0)
	# A dropship out of an air door on the entry deck.
	var deck := int(td.stack.section.entry["deck"])
	var ds := sq.request_dropship(td.stack.entry_transform().origin, deck)
	var air_id := ""
	var ds_n := -1
	if check(ds != null, "a dropship is called in on the entry deck"):
		air_id = str((ds.get("_air_in") as Dictionary).get("id", ""))
		ds_n = ds.net_id
		var oa := float(mw.source_state(air_id)["open_at"])
		cases.append(["air", "", air_id, oa])
		check(oa - float(created.get(ds_n, [INF])[0]) >= EnemyDropDrone.AIR_STAGE_LEAD - 0.05,
			"host: the ship exists %.2f s before its door opens" % (oa - float(created.get(ds_n, [INF])[0])))
		await until(func() -> bool: return Session.host_time() >= oa + 3.0, 30.0)
	await sleep(1.0)
	command(c1, "report", {"key": "final"})
	if not await wait_reports("final", 1, 20.0):
		_finish_all()
		return
	var r: Dictionary = reported(c1, "final")
	var theirs: Dictionary = r["seen"]
	var opened: Array = r["opened"]
	for c: Array in cases:
		var kind := str(c[0])
		var wid := str(c[1])
		var sid := str(c[2])
		var host_oa := float(c[3])
		var client_oa := INF
		for o: Array in opened:
			if str(o[1]) == sid and (kind == "air" or str(o[0]) == wid):
				client_oa = float(o[2])
		check(client_oa < INF, "%s: c1 scheduled the door / hatch %s" % [kind, sid])
		near(client_oa, host_oa, 0.01, "%s: c1's open_at is the host's (a scheduled effect)" % kind)
		var ns: Array = []
		for n: Variant in created:
			var cr: Array = created[n]
			if (kind == "air" and int(n) == ds_n) or (kind != "air" and str(cr[1]) == wid):
				ns.append(int(n))
		check(not ns.is_empty(), "%s: the host created the group" % kind)
		var worst := INF
		var missing := 0
		var far := 0
		for n: int in ns:
			var hc: Array = created[n]
			check(float(hc[0]) <= host_oa - MARGIN, "%s: host unit %d exists %.2f s before open_at" % [kind, n, host_oa - float(hc[0])])
			var cs: Variant = theirs.get(str(n), theirs.get(n))
			if not (cs is Array):
				missing += 1
				continue
			worst = minf(worst, client_oa - float((cs as Array)[0]))
			if (cs[3] as Vector3).distance_to(hc[2] as Vector3) > POS_TOL:
				far += 1
				print("[stage lead] %s unit %d: c1 first at %s, host created at %s" % [kind, n, str(cs[3]), str(hc[2])])
		eq(missing, 0, "%s: every unit reached c1" % kind)
		print("[stage lead] %s: %d units, c1 had them %.2f s before the door / hatch opened" % [kind, ns.size(), worst])
		check(worst >= MARGIN, "%s: on c1 every unit existed >= %.1f s before its door / hatch opened (%.2f)" % [kind, MARGIN, worst])
		eq(far, 0, "%s: c1's puppets first appear where the host created them (the hidden start)" % kind)
	_finish_all()


func run_client() -> void:
	net_timeout = 300.0
	MissionFlow.test_plan = PLAN
	MissionFlow.test_director = DIRECTOR
	var why := await connect_client()
	if not check(why == "", "welcomed (%s)" % why):
		return
	if not check(await until(func() -> bool: return not Session.mission.params.is_empty(), 40.0), "the host's launch arrives"):
		return
	if not await _load_and_go():
		return
	if not check(await until(func() -> bool: return sync.has_manifest and td.combat.squad.enemies.size() > 0, 15.0),
			"the enemy manifest arrives"):
		return
	td.combat.squad.enemy_spawned.connect(func(e: EnemyBase) -> void:
		if e.net_id > 0 and not seen.has(e.net_id):
			seen[e.net_id] = [Session.host_time(), e.wave, e.enemy_type, e.global_position])
	report("ready", {})
	while true:
		var c := await wait_command(200.0)
		if not check(not c.is_empty(), "the host's next command arrives"):
			return
		match str(c["cmd"]):
			"finish":
				return
			"report":
				var op: Array = []
				for o: Dictionary in td.mission.opened:
					op.append([str(o["wave"]), str(o["source"]), float(o["open_at"])])
				var s2 := {}
				for n: int in seen:
					s2[str(n)] = seen[n]
				report(str(c["key"]), {"seen": s2, "opened": op})


func _sources() -> Dictionary:
	var mf := td.mission
	var out := {}
	for k in mf.plan.deck_count:
		for s: Dictionary in mf.plan.deck_sources(k):
			var id := str(s["id"])
			var kind := str(s["kind"])
			if out.has(kind):
				continue
			if kind == "gate" or kind == "lift":
				if not mf.source_bay(id).is_empty():
					out[kind] = [id, k]
			elif (kind == "ramp" or kind == "shaft") and mf._can_stage(id, k):
				out[kind] = [id, k]
	return out


func _load_and_go() -> bool:
	check(await until(func() -> bool: return Session.mission.seconds_to_load() <= 0.0, 10.0), "start_t comes on the shared clock")
	td = (load(MissionScene.SCENE) as PackedScene).instantiate() as MissionScene
	add_child(td)
	await frames(2)
	if not check(td.crewed and td.enemy_sync != null and td.mission != null and td.mission.director != null,
			"the crew mission runs in plan mode with EnemySync"):
		return false
	td.drive_override = true
	td.mech.move_input = Vector2.ZERO
	td.combat.player_target.auto_respawn_delay = -1.0
	sync = td.enemy_sync
	return check(await until(func() -> bool: return Session.mission.phase == NetMission.RUNNING and not td.held, 40.0),
		"the load barrier passes")


func _finish_all() -> void:
	for e: Dictionary in Session.crew():
		if int(e["peer"]) != 1:
			command(int(e["peer"]), "finish", {})
	check(await wait_done(peers - 1, 20.0), "the clients are done")


func _peer_named(n: String) -> int:
	for e: Dictionary in Session.crew():
		if str(e["name"]) == n:
			return int(e["peer"])
	return -1
