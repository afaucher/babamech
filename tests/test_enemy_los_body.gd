extends TestCase
## ENEMY SIGHT vs THE TARGET MECH'S OWN BODY (2026-11-29). EnemyBase._check_los leaves the target mech's own collider (its
## MechController: the walking capsule and the Body_<i> boxes, one CharacterBody3D) out of the sight ray, and only a hit
## within LOS_MECH_REACH of the aim point counts as reaching it. Before, the ray met the mech's own body boxes and the
## torso read as hidden (a right-leg hit bias), and the workaround (a reach as wide as the whole body) let a wall beside
## the mech count as "seen", so enemies fired into the wall. For the Bulwark, the Strider and the Wasp on a flat floor:
##  - from the left, right, front and back (trooper eye 1.85 m) the unexcluded ray WOULD stop on the mech's own body, yet
##    _check_los sees the torso and _sight_offset returns the torso (ZERO);
##  - a tall wall against the mech's right side, the enemy beyond it: the ray meets the wall closer to the aim point than
##    the old whole-body reach, and _check_los is false and _sight_offset NAN (no shot into the wall); the same enemy
##    with the wall gone sees the torso;
##  - a PlayerTarget with no mech bound (the weapon range lab) still gets a sight answer.

const EYE_H := 1.85
const DIST := 30.0


func setup() -> void:
	var floor_b := StaticBody3D.new()
	var fcs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	fcs.shape = box
	floor_b.add_child(fcs)
	floor_b.position = Vector3(0, -0.5, 0)
	add_child(floor_b)
	for ch: String in ["bulwark", "strider", "wasp"]:
		await _run(ch)
	await _no_mech()
	finish()


func _run(ch: String) -> void:
	var world := CombatWorld.new()
	add_child(world)
	var mech := MechSpawn.make("chicken", ch, MechCatalog.chassis(ch)["default_loadout"] as Dictionary, 1)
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
	var tp: Vector3 = pt.wc_centers[0] if pt.wc_n > 0 else pt.world_spheres()[0]["center"]
	var right := pt.global_basis.x.normalized()
	var fwd := -pt.global_basis.z.normalized()

	# 1. Open floor, four bearings: the mech's own body is in the way of the raw ray, never of the sight ray.
	for b: Array in [["right", right], ["left", -right], ["front", fwd], ["back", -fwd]]:
		var eye: Vector3 = (b[1] as Vector3) * DIST + Vector3.UP * EYE_H
		var q := PhysicsRayQueryParameters3D.create(eye, tp)
		var raw := space.intersect_ray(q)
		var raw_body: bool = not raw.is_empty() and raw["collider"] == mech
		var raw_gap := tp.distance_to(raw["position"] as Vector3) if not raw.is_empty() else 0.0
		if b[0] == "left" or b[0] == "right":
			check(raw_body and raw_gap > EnemyBase.LOS_MECH_REACH, "%s %s: the raw ray stops on the mech's own body %.2f m short of the aim point" % [
				ch, b[0], raw_gap])
		var seen := enemy._check_los(eye, tp, space, pt)
		check(seen, "%s %s: _check_los sees the torso through its own body (raw hit on the mech: %s)" % [ch, b[0], raw_body])
		var off := enemy._sight_offset(eye, pt, tp, space)
		check(not is_nan(off.x) and off.length() < 0.01, "%s %s: _sight_offset picks the torso (%s)" % [ch, b[0], off])

	# 2. A tall wall against the mech's right side; the enemy beyond it on the right.
	var hw := mech.body_half_width()
	var wall := StaticBody3D.new()
	var wcs := CollisionShape3D.new()
	var wbox := BoxShape3D.new()
	wbox.size = Vector3(0.5, 30.0, 40.0)
	wcs.shape = wbox
	wall.add_child(wcs)
	add_child(wall)
	wall.global_position = pt.global_position + right * (hw + 0.1 + 0.25) + Vector3.UP * 15.0
	await get_tree().physics_frame
	await get_tree().physics_frame
	var eye_r := right * DIST + Vector3.UP * EYE_H
	var c0: Vector3 = pt.hit_shapes[0]["center"]
	var old_reach := MechCatalog.body_reach(ch, true) + Vector2(c0.x, c0.z).length()   # the reverted workaround's
	var blocked := not enemy._check_los(eye_r, tp, space, pt)
	var gap := eye_r.distance_to(tp) - enemy._los_hit_d
	check(blocked, "%s: a wall beside the mech blocks the sight ray (hit %.2f m short of the aim point)" % [ch, gap])
	check(enemy._los_hit_d > 0.0 and gap < old_reach and gap > EnemyBase.LOS_MECH_REACH,
		"%s: the wall is inside the old whole-body reach %.2f (hit %.2f m short of the aim point)" % [ch, old_reach, gap])
	var off_w := enemy._sight_offset(eye_r, pt, tp, space)
	check(is_nan(off_w.x), "%s: no head / leg line past the wall either (%s)" % [ch, off_w])
	print("[los] %s: half width %.2f, wall hit %.2f m short of the aim point, old reach %.2f, blocked %s" % [ch, hw, gap,
		old_reach, blocked])
	remove_child(wall)
	wall.free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(enemy._check_los(eye_r, tp, space, pt), "%s: the same enemy with the wall gone sees the torso" % ch)

	enemy.free()
	pt.queue_free()
	mech.queue_free()
	world.queue_free()
	await frames(3)


func _no_mech() -> void:
	var world := CombatWorld.new()
	add_child(world)
	var pt := PlayerTarget.new()
	add_child(pt)
	pt.bind(world, null, null, "lab", 1)
	world.register(pt)
	pt.position = Vector3(0, 0, -60)
	pt.tick(0.0)
	await get_tree().physics_frame
	var space := get_viewport().get_world_3d().direct_space_state
	var enemy := EnemyBase.new()
	enemy.world = world
	var tp := enemy._target_aim_center(pt)
	check(enemy._check_los(Vector3.UP * EYE_H, tp, space, pt), "no mech bound: a clear line is seen")
	enemy.free()
	pt.queue_free()
	world.queue_free()
	await frames(2)
