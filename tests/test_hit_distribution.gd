extends TestCase
## HIT DISTRIBUTION guard (2026-11-29: the full-body colliders read as cover to enemy sight; in the user's round a Bulwark
## took 20 of 39 hits on its right leg, enemies on its left could not see it). A Bulwark, a Strider and a Wasp, each with
## its catalog default loadout, a real PlayerTarget on a flat floor, shot by a trooper rifle (eye 1.85 m) and a breacher
## scatter (eye 4.3 m, a 5-pellet fan) from BEARINGS bearings at DISTS ranges: the REAL EnemyBase._sight_offset picks
## what it sees (torso / head / a leg / nothing), the shooter aims there, throws the weapon's spread, and
## CombatWorld.first_hit (the one hit path) says which component the shot meets. Asserts, per chassis and weapon:
##  - the mech is seen from every bearing at every range (nothing on an open floor hides it: its own collider is no cover);
##  - leg_l and leg_r are hit within LEG_RATIO of each other, and neither takes more than LEG_SHARE of the mech hits
##    (the capsule-only baseline: 8-11 % a leg, the torso ~80 %).
## Prints the table ("[hits]" lines). Deterministic (a seeded generator for the spread).

const SHOOTERS := [["enemy_troop_rifle", 1.85, 1.6], ["enemy_scatter", 4.3, 3.9]]   # weapon, eye h, muzzle h
const DISTS := [12.0, 20.0, 34.0, 50.0, 78.0]
const BEARINGS := 24
const SHOTS := 12
const LEG_RATIO := 2.0       ## the more-hit leg takes at most this many times the other's hits
const LEG_SHARE := 0.25      ## a leg takes at most this share of the hits on the mech


func _init() -> void:
	timeout_sec = 180.0


func setup() -> void:
	var floor_b := StaticBody3D.new()
	var fcs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600, 1, 600)
	fcs.shape = box
	floor_b.add_child(fcs)
	floor_b.position = Vector3(0, -0.5, 0)
	add_child(floor_b)
	for ch: String in ["bulwark", "strider", "wasp"]:
		await _run(ch, MechCatalog.chassis(ch)["default_loadout"] as Dictionary)
	finish()


func _run(ch: String, lo: Dictionary) -> void:
	var world := CombatWorld.new()
	add_child(world)
	var mech := MechSpawn.make("chicken", ch, lo, 1)
	add_child(mech)
	await frames(5)
	var pt := PlayerTarget.new()
	add_child(pt)
	pt.bind(world, mech, MechSpawn.rig_of(mech).model, "player1", 1)
	world.register(pt)
	pt.tick(0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_viewport().get_world_3d().direct_space_state
	var enemy := EnemyBase.new()
	enemy.world = world
	print("[hits] %s: LOS reach %.2f m from the aim point (EnemyBase.LOS_MECH_REACH; the mech's body is excluded)" % [ch, EnemyBase.LOS_MECH_REACH])
	for sh: Array in SHOOTERS:
		var wid: String = sh[0]
		var st := EnemyCatalog.weapon(wid)
		var los := {"torso": 0, "head": 0, "legs": 0, "none": 0}
		var unseen: Array[String] = []
		var hits := {}
		var rng := RandomNumberGenerator.new()
		rng.seed = 138061
		for d: float in DISTS:
			for bi in BEARINGS:
				var ang := TAU * float(bi) / BEARINGS     # 0 = ahead (-z), +90 deg = the mech's right (+x)
				var flat := Vector3(sin(ang), 0.0, -cos(ang))
				var eye := flat * d + Vector3.UP * float(sh[1])
				var muz := flat * d + Vector3.UP * float(sh[2])
				var tp: Vector3 = pt.wc_centers[0] if pt.wc_n > 0 else pt.world_spheres()[0]["center"]
				var off := enemy._sight_offset(eye, pt, tp, space)
				var kind := "torso"
				if is_nan(off.x):
					kind = "none"
					unseen.append("%.0f m at %.0f deg" % [d, rad_to_deg(ang)])
				elif off.length() > 0.01:
					kind = "head" if off.dot(pt.up) > 0.0 and absf(off.dot(pt.global_basis.x)) < 0.5 else "legs"
				los[kind] += 1
				if kind == "none" or d > float(st.get("range", 100.0)):
					continue
				var aim := tp + off
				for k in SHOTS:
					var pellets := maxi(int(st.get("pellets", 1)), 1)
					var base := (aim - muz).normalized()
					for p in pellets:
						var dir := base
						if pellets > 1:
							var frac := float(p) / float(pellets - 1) - 0.5
							dir = base.rotated(Vector3.UP, deg_to_rad(float(st.get("fan_deg", 7.5)) * frac))
						dir = Combat.spread_dir(dir, float(st.get("spread", 0.0)), rng)
						var h := world.first_hit(muz, muz + dir * float(st.get("range", 100.0)), Combat.PROJECTILE_RADIUS, "enemy_x")
						var comp := "miss"
						if not h.is_empty():
							comp = str(h["component"]) if h.get("target") != null else "ground/wall"
						hits[comp] = int(hits.get(comp, 0)) + 1
		var tot := 0
		for k: String in hits:
			if k != "miss" and k != "ground/wall":
				tot += int(hits[k])
		var pct := {}
		for k: String in hits:
			pct[k] = "%d (%.0f%%)" % [hits[k], 100.0 * float(hits[k]) / maxf(tot, 1)]
		print("[hits] %-8s %-18s sight: %s; hits (%% of the mech's): %s" % [ch, wid, str(los), str(pct)])
		var tag := "%s / %s" % [ch, wid]
		check(unseen.is_empty(), "%s: seen from every bearing at every range (unseen %d: %s)" % [tag, unseen.size(),
			str(unseen.slice(0, 6))])
		var ll := int(hits.get("leg_l", 0))
		var lr := int(hits.get("leg_r", 0))
		check(maxf(ll, lr) <= LEG_RATIO * maxf(minf(ll, lr), 1.0), "%s: leg_l and leg_r hit alike (%d / %d)" % [tag, ll, lr])
		check(float(maxi(ll, lr)) <= LEG_SHARE * float(maxi(tot, 1)), "%s: no leg takes over %.0f %% of the hits (%d / %d of %d)" % [
			tag, LEG_SHARE * 100.0, ll, lr, tot])
		check(tot > 0, "%s: the shots hit the mech" % tag)
	enemy.free()
	pt.queue_free()
	mech.queue_free()
	world.queue_free()
	await frames(3)
