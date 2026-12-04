extends TestCase
## VISUAL: nothing on another deck shadows the deck the camera is on (playtest W2.3, "shadows from the above level on
## the ceiling and sometimes on the floor"). A live solo stack drive, seed 1, the mech on deck 1 (the middle deck: the
## daylight lights and shadows deck 1). Every live enemy of deck 0 (the deck above) is moved onto deck 0's floor right
## above the views below, then the combat, traffic and crowds are frozen and the HUD hidden. Shots in test_logs/shots/:
##   shadow_leak_floor      deck 1's road where the sun threw those enemies' shadows down through the slab
##   shadow_leak_ceiling    deck 1's ceiling where those shadows cross it, from the sun's side (the sunlit girder edges)
##   shadow_leak_mech       the mech on deck 1 and its own shadow (deck 1's own shadows: must stay)
## each also as `_before` (CityStack.gate_casters_on = false: the look before the fix) and `_ref` (deck 0's enemies
## hidden: an invisible node casts nothing, i.e. the picture with no leak). The checks: the floor's _before differs from
## _ref (the scene shows the leak), every view matches its _ref (tiny differences only), and the mech's own shadow is
## still there (shadow_leak_mech differs from shadow_leak_mech_noshadow, the daylight's shadows off). Copies of the
## before / after shots: docs/design/city-spine/shadow_leak_{before,after}_{floor,ceiling,mech}.png.
## Runs only under `.\test_runner.ps1 -Visual` (hidden desktop, takes the GPU lock).

const VISUAL := true
const DECK := 1
const MATCH_BIG := 0.004          ## at most this share of sampled pixels may differ (> 0.04 luminance) from _ref

var sc: ShotCheck


func setup() -> void:
	timeout_sec = 300.0
	sc = ShotCheck.new(self)
	if not ShotCheck.available():
		print("test_visual_shadow_leak needs a renderer: run .\\test_runner.ps1 -Visual")
		finish()
		return
	var td := (load(MissionScene.SCENE) as PackedScene).instantiate() as MissionScene
	td.city_mode = MissionScene.MODE_STACK
	td.seed_value = 1
	add_child(td)
	await frames(10)
	var stack := td.stack
	if not check(stack != null and stack.decks.size() > DECK and td.combat != null, "a stack drive with its combat"):
		finish()
		return
	var d := stack.decks[DECK]
	var e := d.plan.extent
	var av := d.plan.avenue_x()
	var mx := (av.x + av.y) * 0.5
	var ch: float = d.plan.p("ceiling")
	td.drive_override = true
	td.mech.move_input = Vector2.ZERO
	td.mech.global_position = stack.from_deck_arc(DECK, mx + 2.0, e.position.y + 140.0, 0.5)
	td.mech.velocity = Vector3.ZERO
	td.cam.reset_behind()
	await frames(60)
	eq(stack.active_deck, DECK, "the daylight is on the mech's deck")
	td.combat.process_mode = Node.PROCESS_MODE_DISABLED      # frozen: no AI, no shots, no flight
	for n in get_tree().get_nodes_in_group("ambient_life"):
		n.process_mode = Node.PROCESS_MODE_DISABLED           # traffic and crowds stand still: a view and its _ref compare
	for c in td.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).visible = false                   # no HUD in the shots

	# Deck 0's enemies onto deck 0's floor right above the floor view's target, spread on a 14 m grid.
	var sun_to := -stack.rig.sun.global_transform.basis.z.normalized()   # the way the light travels
	var floor_at := stack.from_deck_arc(DECK, mx + 4.0, e.position.y + 60.0, 0.0)
	var above := _toward_light(stack, floor_at, sun_to, stack.section.radius_of(0))
	var a0 := stack.to_deck_arc(above)
	var moved: Array[Node3D] = []
	for en: EnemyBase in td.combat.squad.enemies:
		if not is_instance_valid(en) or en.destroyed() or int(stack.to_deck_arc(en.global_position)["deck"]) != 0:
			continue
		var i := moved.size()
		var p := stack.from_deck_arc(0, float(a0["x"]) + float(i % 3 - 1) * 14.0, float(a0["s"]) + float(i / 3 - 1) * 14.0, 0.2)
		var up := stack.ring().up_at(p)
		en.global_transform = Transform3D(Basis.looking_at(up.cross(Vector3.RIGHT).normalized(), up), p)
		moved.append(en)
	print("[shadow_leak] moved %d deck-0 enemies above %s" % [moved.size(), str(a0)])
	check(moved.size() >= 3, "deck 0 has enemies to move (%d)" % moved.size())
	var ceil_at := _toward_light(stack, above, -sun_to, stack.section.radius_of(DECK) - (ch - 2.0))   # where they cross the girders

	var cam := Camera3D.new()
	cam.fov = 70.0
	cam.far = 900.0
	add_child(cam)
	cam.make_current()
	var af := stack.to_deck_arc(floor_at)
	var am := stack.to_deck_arc(td.mech.global_position)
	# The ceiling where those shadows cross it, from the sun's side (the girder faces the daylight reaches face that way),
	# at mech eye height, from the first spot 20-65 m off with a clear line to it.
	var cup := stack.ring().up_at(ceil_at)
	var to_sun := (-sun_to - cup * (-sun_to).dot(cup)).normalized()
	var ceil_eye := Vector3.ZERO
	var space := get_viewport().world_3d.direct_space_state
	for dist: float in [30.0, 40.0, 50.0, 25.0, 60.0, 20.0, 65.0]:
		var ap := stack.to_deck_arc(ceil_at + to_sun * dist)
		var eye := stack.from_deck_arc(DECK, float(ap["x"]), float(ap["s"]), 7.0)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, ceil_at))
		if hit.is_empty() or (hit["position"] as Vector3).distance_to(ceil_at) < 8.0:
			ceil_eye = eye
			break
	if ceil_eye == Vector3.ZERO:
		ceil_eye = stack.from_deck_arc(DECK, float(af["x"]) - 6.0, float(af["s"]) - 45.0, 7.0)
	var views := {
		"floor": [stack.from_deck_arc(DECK, float(af["x"]) - 6.0, float(af["s"]) - 45.0, 18.0), floor_at],
		"ceiling": [ceil_eye, ceil_at],
		"mech": [stack.from_deck_arc(DECK, float(am["x"]) - 14.0, float(am["s"]) - 22.0, 12.0), td.mech.global_position],
	}
	for vn: String in views:
		var v: Array = views[vn]
		cam.look_at_from_position(v[0], v[1], stack.ring().up_at(v[0]))
		stack.gate_casters_on = false       # the look before the fix: every caster on, wherever it stands
		stack.gate_casters(true)
		await frames(20)
		var before := await sc.grab("shadow_leak_%s_before" % vn)
		stack.gate_casters_on = true
		stack.gate_casters(true)
		await frames(6)
		var img := await sc.grab("shadow_leak_%s" % vn)
		sc.not_blank(img, Rect2(0.1, 0.1, 0.8, 0.8), "the %s view" % vn)
		for n in moved:
			n.visible = false
		await frames(6)
		var ref := await sc.grab("shadow_leak_%s_ref" % vn)
		for n in moved:
			n.visible = true
		var dd := _diff(img, ref)
		var db := _diff(before, ref)
		print("[shadow_leak] %s: before vs no deck-0 enemies %s, after %s" % [vn, str(db), str(dd)])
		if vn == "ceiling":
			stack.rig.sun.visible = false
			await frames(6)
			var dark := await sc.grab("shadow_leak_ceiling_nosun")
			stack.rig.sun.visible = true
			print("[shadow_leak] ceiling vs no daylight: %s" % str(_diff(img, dark)))
		if vn == "floor":
			check(float(db["big"]) > MATCH_BIG, "the scene shows the leak with the gate off (%s)" % db["big"])
			check(stack.casters_off() >= moved.size(), "deck 0's enemies' meshes are switched off (%d)" % stack.casters_off())
		check(float(dd["big"]) <= MATCH_BIG, "%s: nothing from deck 0 shadows deck 1 (%s of pixels differ, at most %s)" % [vn, dd["big"], MATCH_BIG])
		if vn == "mech":
			stack.rig.sun.shadow_enabled = false
			await frames(6)
			var flat := await sc.grab("shadow_leak_mech_noshadow")
			stack.rig.sun.shadow_enabled = true
			var dm := _diff(img, flat)
			print("[shadow_leak] mech vs daylight shadows off: %s" % str(dm))
			check(float(dm["big"]) > 0.01, "deck 1 keeps its own shadows, the mech's among them (%s)" % dm["big"])
	td.queue_free()
	await frames(2)
	finish()


## The point on the line from `from` along `dir` whose distance from the ring axis is `dist` (bisection).
func _toward_light(stack: CityStack, from: Vector3, dir: Vector3, dist: float) -> Vector3:
	var lo := 0.0
	var hi := 400.0
	var r := stack.ring()
	var s0 := signf(r.dist_to_axis(from) - dist)
	for i in 50:
		var mid := (lo + hi) * 0.5
		if signf(r.dist_to_axis(from - dir * mid) - dist) == s0:
			lo = mid
		else:
			hi = mid
	return from - dir * lo


## Mean luminance difference and the share of pixels (sampled every 4th) differing by more than 0.04.
func _diff(a: Image, b: Image) -> Dictionary:
	var n := 0
	var big := 0
	var sum := 0.0
	for y in range(0, a.get_height(), 4):
		for x in range(0, a.get_width(), 4):
			var dd := absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance())
			sum += dd
			n += 1
			if dd > 0.04:
				big += 1
	return {"mean": snappedf(sum / n, 0.0001), "big": snappedf(float(big) / n, 0.0001)}
