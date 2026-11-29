extends TestCase
## The Wasp's weapons (docs/design/wasp-hover.md build step 3; MechCatalog DRAFT_CHASSIS "wasp": three light guns on the
## wire's hardpoint ids side_l / side_r (the stubs) and belly (the chin turret), keys 1-3, no item over weight 7, the chin
## 6). Headless, fixed step, no wall clock; world geometry off (CombatWorld.use_physics false): shots meet hit spheres
## only; TargetDummy posts (mass "static"); the shooter's own PlayerTarget registered (never hit).
## A. A Wasp model (show_drafts, mech scale 2) standing at the origin facing -Z, a WeaponRack driven through its methods:
##  - slots / keys: one slot per hardpoint in catalog order (1 side_l, 2 side_r, 3 belly), number keys toggle them;
##  - weight: every item a hardpoint offers weighs at most 7 (the chin 6), sanitize_loadout empties a heavier pick, the
##    default loadout is light guns within max_weight and every slot holds a built weapon;
##  - hardpoint ranges from the catalog (the stubs' inward / outward cut, the chin's pitch cut);
##  - per item and hardpoint: it mounts, each record leaves the turned barrel's muzzle along the barrel, damage lands on a
##    dummy 30 m (and 80 m when in range) ahead, never on the own mech;
##  - ammo / heat / cooldown: every weapon held 3 s on a Wasp slot and on a Strider side slot gives the same numbers.
## B. A real flying Wasp (MechSpawn, drafts) strafing at its hold height (the hull banks): each slot alone fires its default
##    weapon at a dummy (the stubs at one on the ground ahead and below, the chin at one level ahead), every shot leaves the
##    banked hardpoint's turned muzzle, the shots land, firing heats the mech.

const DT := 1.0 / 60.0
const SCALE := 2.0
const SHOOTER := "wasp_t"
const HOLD_T := 3.0
const IDS := ["side_l", "side_r", "belly"]

var world: CombatWorld
var model: MechModel
var mech: MechController
var rack: WeaponRack
var own: PlayerTarget
var dmg := {}
var own_hits := 0


func setup() -> void:
	timeout_sec = 400.0
	Combat.FIXED_ARC_ENABLED = false
	WeaponRegistry.set_disabled([])
	_weights()
	await _build("wasp", MechCatalog.sanitize_loadout("wasp", {}, true))
	_slots()
	_ranges()
	await _items()
	_teardown()
	await _same_as_strider()
	await _flying()
	finish()


# --- Fixture -----------------------------------------------------------------------------------------------------

func _build(chassis: String, loadout: Dictionary) -> void:
	_teardown()
	world = CombatWorld.new()
	world.use_physics = false
	world.mission_seed = 5
	add_child(world)
	world.hit_landed.connect(_on_hit)
	model = MechModel.new()
	model.show_drafts = true
	model.scale = Vector3.ONE * SCALE
	add_child(model)
	model.configure("chicken", chassis, loadout)
	mech = MechController.new()          # not in the tree: heat changes only through the weapons
	mech.apply_chassis(chassis, true)
	rack = WeaponRack.new()
	rack.auto_step = false
	rack.manual_aim = true
	add_child(rack)
	rack.bind(world, mech, model, null, SHOOTER, 1)
	own = PlayerTarget.new()
	add_child(own)
	own.bind(world, null, model, SHOOTER, 1)
	world.register(own)
	rack.slot_disabled = own.is_slot_destroyed
	await frames(2)


func _on_hit(t: CombatTarget, h: Hit) -> void:
	dmg[t.target_id] = float(dmg.get(t.target_id, 0.0)) + h.damage
	if t.target_id == SHOOTER:
		own_hits += 1


func _teardown() -> void:
	for n: Node in [rack, model, own, world]:
		if n != null and is_instance_valid(n):
			n.queue_free()
	if mech != null and is_instance_valid(mech) and not mech.is_inside_tree():
		mech.free()
	rack = null
	model = null
	own = null
	world = null
	mech = null
	dmg.clear()
	own_hits = 0


func _load(loadout: Dictionary) -> void:
	model.configure("chicken", model.chassis_id, loadout)
	own.bind(world, null, model, SHOOTER, 1)
	rack.mech.heat = 0.0
	rack.mech.shutdown = false
	rack.rebuild()
	await frames(1)


func _step(n: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cb := func(rec: Dictionary) -> void: out.append(rec)
	world.fired.connect(cb)
	for i in n:
		rack.step(DT)
		world.advance(DT)
	world.fired.disconnect(cb)
	return out


func _hp(id: String) -> Node3D:
	return model.find_child("HP_" + id, true, false) as Node3D


func _slot_of(id: String) -> int:
	return rack.hardpoints.find(id) + 1


func _dummy(id: String, at: Vector3, r: float = 3.0) -> TargetDummy:
	var d := TargetDummy.new()
	d.name = id
	d.target_id = id
	d.mass_class = "static"
	d.add_hit_sphere("body", Vector3(0, 1.9, 0), r)
	add_child(d)
	d.global_position = at
	world.register(d)
	return d


func _drop(d: TargetDummy) -> void:
	world.unregister(d)
	d.queue_free()


# --- A. Catalog, slots, ranges, every item -------------------------------------------------------------------------

func _weights() -> void:
	var e := MechCatalog.entry("wasp")
	eq(str(e.get("move", "")), "hover", "the Wasp is the hover chassis (the bot hook)")
	var ids: Array = (e["hardpoints"] as Array).map(func(h: Dictionary) -> String: return str(h["id"]))
	eq(ids, IDS, "the Wasp's hardpoints are the wire's ids, in key order")
	for id: String in IDS:
		check(id in NetMechCodec.COMPONENTS and id in NetMechCodec.MOUNTS, "%s rides in the codec (components and mounts)" % id)
	for hp: Dictionary in e["hardpoints"]:
		var cap := float(hp.get("max_item_weight", INF))
		check(cap <= MechCatalog.WASP_MAX_ITEM_WEIGHT, "%s: a weight cap (%.0f)" % [hp["id"], cap])
		var items := MechCatalog.items_for(hp)
		check(items.size() >= 3, "%s offers light weapons (%s)" % [hp["id"], str(items)])
		for w: String in items:
			check(float(MechCatalog.weapon(w)["weight"]) <= cap, "%s: %s weighs %.0f <= %.0f" % [hp["id"], w, float(MechCatalog.weapon(w)["weight"]), cap])
		for w: String in ["railgun", "mortar", "rockets", "missiles"]:
			check(not w in items, "%s: no %s" % [hp["id"], w])
	var belly: Dictionary = (e["hardpoints"] as Array)[2]
	check(not MechCatalog.fits(belly, "autocannon") and not MechCatalog.fits(belly, "flak"), "the chin takes no 7 t item")
	var heavy := MechCatalog.sanitize_loadout("wasp", {"side_l": "autocannon", "side_r": "railgun", "belly": "flak"}, true)
	eq(str(heavy), str({"side_l": "autocannon", "side_r": "", "belly": ""}), "sanitize: the railgun and the chin's flak emptied, a 7 t stub gun kept")
	var dl := MechCatalog.sanitize_loadout("wasp", {}, true)
	eq(str(dl), str(e["default_loadout"]), "the default loadout is valid as it stands")
	var total := 0.0
	for id: String in IDS:
		var w := str(dl[id])
		check(w != "" and WeaponRegistry.built(w) and not MechCatalog.is_equipment(w), "default %s: a built light gun (%s)" % [id, w])
		total += float(MechCatalog.weapon(w).get("weight", 0.0))
	check(total <= float(e["max_weight"]), "the default loadout weighs %.0f of %.0f t" % [total, float(e["max_weight"])])
	eq(str(WeaponRegistry.playable_loadout("wasp", dl)["notes"]), "[]", "no substitutions (a Strider-shaped note list for a draft is empty)")


func _slots() -> void:
	eq(rack.hardpoints, IDS, "one slot per Wasp hardpoint, catalog order")
	eq(rack.slot_count(), 3, "three slots")
	for k in 3:
		eq(MechCatalog.slot_key("wasp", IDS[k]), k + 1, "%s is key %d" % [IDS[k], k + 1])
	for k in 3:
		check(rack.enabled[k], "slot %d starts selected" % (k + 1))
		rack.press_slot(k + 1, 10.0 + k)
		check(not rack.enabled[k], "key %d deselects %s" % [k + 1, IDS[k]])
		rack.press_slot(k + 1, 20.0 + k)
		check(rack.enabled[k], "key %d selects it again" % (k + 1))
	var rows := rack.slots()
	eq(rows.size(), 3, "three HUD rows")


func _ranges() -> void:
	var l := WeaponMount.hardpoint_range("wasp", "side_l")
	var r := WeaponMount.hardpoint_range("wasp", "side_r")
	near(l.x, -60.0, 1e-6, "left stub: 60 deg outward")
	near(l.y, 45.0, 1e-6, "left stub: 45 deg inward")
	near(r.x, -45.0, 1e-6, "right stub: 45 deg inward (mirrored)")
	near(r.y, 60.0, 1e-6, "right stub: 60 deg outward")
	check(l.z == INF, "the stubs pitch down as the weapon allows (the hull is above them)")
	var b := WeaponMount.hardpoint_range("wasp", "belly")
	near(b.z, 45.0, 1e-6, "the chin: 45 deg down in flight (the swan neck, Wasp steps 4+6)")
	near(b.x, -30.0, 1e-6, "the chin: 30 deg to the left")
	near(b.y, 30.0, 1e-6, "the chin: 30 deg to the right")
	eq(WeaponMount.landed_pitch("wasp", "belly"), Vector2(5.0, 0.0), "landed: 5 deg down to level (over the ground)")
	eq(WeaponMount.landed_pitch("wasp", "side_l"), Vector2(INF, INF), "the stubs have no landed cap")
	var wm := WeaponMount.new()
	wm.setup("gatling", "belly", "t", 1, MechCatalog.weapon("gatling"))
	wm.set_hardpoint_range(b)
	wm.pitch_down_landed = 5.0
	wm.pitch_up_landed = 0.0
	near(wm.aim_range().z, 45.0, 1e-6, "flying: the gatling pitches 45 down on the chin")
	wm.landed = true
	near(wm.aim_range().z, 5.0, 1e-6, "landed: 5 down")
	near(wm.aim_range().w, 0.0, 1e-6, "landed: no pitch up")
	near(b.w, 10.0, 1e-6, "the chin: 10 deg up")


func _items() -> void:
	for hpd: Dictionary in MechCatalog.entry("wasp")["hardpoints"]:
		var id := str(hpd["id"])
		for w: String in MechCatalog.items_for(hpd):
			await _load({id: w})
			var i := _slot_of(id) - 1
			eq(rack.weapons[i], w, "%s/%s mounts" % [id, w])
			var m: WeaponMount = rack.mounts[i]
			if not check(m != null and m.built(), "%s/%s has a built mount" % [id, w]):
				continue
			check(_hp(id).get_node_or_null("Weapon_" + w) != null, "%s/%s: the weapon model is under HP_%s" % [id, w, id])
			var st := world.stats(w)
			for dist: float in ([30.0] if float(st["range"]) < 80.0 else [30.0, 80.0]):
				await _fire_at(id, w, i, dist)


func _fire_at(id: String, w: String, i: int, dist: float) -> void:
	var hp := _hp(id)
	var m: WeaponMount = rack.mounts[i]
	var st := world.stats(w)
	var did := "d_%s_%s_%d" % [id, w, int(dist)]
	# A post straight ahead of the hardpoint, its middle at the hardpoint's height (the chin's pitch cut is 8 deg).
	var d := _dummy(did, Vector3(hp.global_position.x, hp.global_position.y - 1.9, hp.global_position.z - dist))
	rack.aim_point = d.global_position + Vector3(0, 1.9, 0)
	rack.mech.heat = 0.0
	rack.mech.shutdown = false
	m.cooldown = 0.0
	m.ammo = rack.ammo_max[i]
	dmg.erase(did)
	_step(30)
	var expect: Array = []
	var cb := func(rec: Dictionary) -> void:
		if rec["hardpoint"] == id and expect.is_empty():
			expect.append(WeaponPose.muzzle(hp, m.aim_yaw, m.aim_pitch, float(st["muzzle"])))
			expect.append(Combat.arc_dir(hp.global_basis, Vector2(m.aim_yaw, m.aim_pitch)))
	world.fired.connect(cb)
	rack.set_trigger(true)
	var hold := 1.4 if float(st.get("charge", 0.0)) > 0.0 or float(st.get("spin_up", 0.0)) > 0.0 else 0.4
	var recs := _step(int(hold / DT))
	rack.set_trigger(false)
	var speed := float(st.get("speed", 0.0))
	recs.append_array(_step(int((dist / speed + 0.8 if speed > 0.0 else 0.8) / DT)))
	world.fired.disconnect(cb)
	recs = recs.filter(func(r: Dictionary) -> bool: return r["hardpoint"] == id)
	if check(recs.size() > 0, "%s/%s fires at %d m (%s)" % [id, w, int(dist), m.hold_reason]):
		var r: Dictionary = recs[0]
		if m.pivoting() and expect.size() == 2:
			var off := (r["origin"] as Vector3).distance_to(expect[0] as Vector3)
			check(off < (0.2 if w == "swivel" else 0.05), "%s/%s: the shot leaves the turned muzzle (%.3f m off)" % [id, w, off])
			check(rad_to_deg((r["dir"] as Vector3).angle_to(expect[1] as Vector3)) < 1.0, "%s/%s: along the barrel" % [id, w])
	check(float(dmg.get(did, 0.0)) > 0.0, "%s/%s: damage lands at %d m (%.1f)" % [id, w, int(dist), float(dmg.get(did, 0.0))])
	eq(own_hits, 0, "%s/%s: the own mech is never hit" % [id, w])
	_drop(d)


func _same_as_strider() -> void:
	var seen := {}
	for hpd: Dictionary in MechCatalog.entry("wasp")["hardpoints"]:
		for w: String in MechCatalog.items_for(hpd):
			if seen.has(w):
				continue
			seen[w] = true
			var got := {}
			for chassis: String in ["wasp", "strider"]:
				var hpid := str(hpd["id"]) if chassis == "wasp" else "side_l"
				if chassis == "strider" and not MechCatalog.fits(MechCatalog.chassis("strider")["hardpoints"][0], w):
					continue
				await _build(chassis, {hpid: w})
				var i := _slot_of(hpid) - 1
				rack.aim_point = _hp(hpid).global_position + Vector3(0, 0, -100.0)
				rack.set_trigger(true)
				var recs := _step(int(HOLD_T / DT))
				rack.set_trigger(false)
				var m: WeaponMount = rack.mounts[i]
				got[chassis] = [recs.size(), m.ammo, snappedf(rack.mech.heat, 1e-3), snappedf(m.cooldown, 1e-4), m.shot_index]
				_teardown()
			if got.size() == 2:
				eq(got["wasp"], got["strider"], "%s: shots, ammo, heat, cooldown, shot index as on the Strider" % w)
				check(int((got["wasp"] as Array)[0]) > 0, "%s: it fired" % w)


# --- B. Firing from the air ----------------------------------------------------------------------------------------

func _flying() -> void:
	var floor_b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1200, 1, 1200)
	cs.shape = box
	floor_b.add_child(cs)
	floor_b.position = Vector3(0, -0.5, 0)
	add_child(floor_b)
	world = CombatWorld.new()
	world.use_physics = false
	world.mission_seed = 5
	add_child(world)
	world.hit_landed.connect(_on_hit)
	var w := MechSpawn.make("chicken", "wasp", MechCatalog.sanitize_loadout("wasp", {}, true), 1, "", true)
	add_child(w)
	await frames(3)
	w.global_position = Vector3(0, 12, 0)
	w.set_landed(false)
	var rig := MechSpawn.rig_of(w)
	model = rig.model
	mech = w
	rack = WeaponRack.new()
	rack.auto_step = false
	rack.manual_aim = true
	add_child(rack)
	rack.bind(world, w, model, null, SHOOTER, 1)
	own = PlayerTarget.new()
	add_child(own)
	own.bind(world, w, model, SHOOTER, 1)
	world.register(own)
	rack.slot_disabled = own.is_slot_destroyed
	for i in 90:
		await get_tree().physics_frame
	check(not w.grounded() and w.altitude() > 2.5, "the Wasp flies (%.1f m)" % w.altitude())
	var body := model.find_child("Body", false, false) as Node3D
	for k in 3:
		var id: String = IDS[k]
		var wpn := str(rack.weapons[k])
		var st := world.stats(wpn)
		var hp := _hp(id)
		var m: WeaponMount = rack.mounts[k]
		for j in 3:
			rack.enabled[j] = j == k
		# The stubs shoot down at a post on the ground 25 m ahead; the chin (8 deg of pitch down) at one level with it.
		var did := "air_%s" % id
		var level := id == "belly"
		dmg.erase(did)
		var heat0 := w.heat
		var recs: Array[Dictionary] = []
		var worst := 0.0
		var bank := 0.0
		var peak := 0.0
		var cb := func(rec: Dictionary) -> void:
			if rec["hardpoint"] != id:
				return
			recs.append(rec)
			var exp_o := WeaponPose.muzzle(hp, m.aim_yaw, m.aim_pitch, float(st["muzzle"]))
			worst = maxf(worst, (rec["origin"] as Vector3).distance_to(exp_o))
		world.fired.connect(cb)
		var d: TargetDummy = null
		var t := 0.0
		var fire_t := 3.0
		while t < fire_t + 2.0:
			w.move_input = Vector2(1.0 if fmod(t, 1.0) < 0.5 else -1.0, 0.0)   # jinking sideways: the hull banks both ways
			await get_tree().physics_frame
			own.tick(DT)
			t += DT
			if d == null:   # a post fixed in the world, 25 m ahead of where the Wasp starts
				var ahead := w.global_position + w.forward() * 25.0
				d = _dummy(did, Vector3(ahead.x, (hp.global_position.y - 1.9) if level else 0.0, ahead.z), 3.0)
			rack.aim_point = d.global_position + Vector3(0, 1.9, 0)
			rack.set_trigger(t > 0.3 and t < fire_t)
			rack.step(DT)
			world.advance(DT)
			bank = maxf(bank, absf(body.rotation.z))
			peak = maxf(peak, w.heat)
		rack.set_trigger(false)
		world.fired.disconnect(cb)
		w.move_input = Vector2.ZERO
		print("  air %s/%s: %d shots, muzzle off %.3f m, bank %.3f rad, damage %.1f, heat peak %.1f" % [id, wpn, recs.size(),
			worst, bank, float(dmg.get(did, 0.0)), peak])
		check(recs.size() > 0, "air %s/%s fires (%s)" % [id, wpn, m.hold_reason])
		check(bank > 0.04, "air %s: the hull banks in the strafe (%.3f rad)" % [id, bank])
		check(worst < (0.25 if wpn == "swivel" else 0.08), "air %s/%s: every shot leaves the banked hardpoint's turned muzzle (%.3f m)" % [id, wpn, worst])
		check(float(dmg.get(did, 0.0)) > 0.0, "air %s/%s: the shots land (%.1f)" % [id, wpn, float(dmg.get(did, 0.0))])
		check(peak >= heat0 + minf(float(st["active_heat"]), 9.0) * 0.6, "air %s/%s: firing heats the Wasp (peak %.1f from %.1f)" % [id, wpn, peak, heat0])
		eq(own_hits, 0, "air %s: the own mech is never hit" % id)
		_drop(d)
		w.reset_heat()
		for i in 30:
			await get_tree().physics_frame
	for j in 3:
		rack.enabled[j] = true
	rack.queue_free()
	own.queue_free()
	w.queue_free()
	world.queue_free()
	floor_b.queue_free()
	rack = null
	own = null
	model = null
	mech = null
	world = null
	await frames(2)
