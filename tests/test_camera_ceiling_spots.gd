extends TestCase
## The chase camera under the real deck ceiling (W1.5 ceiling cover + ChaseCamera's sphere probes and ceiling easing),
## at the spots Environment's ceiling audit named, on the real seed-1 stack with its mission world (CityStack.build +
## setup_mission). At each spot a Wasp climbs (Space held) until its hold stops it under the ceiling, and a Strider thrusts
## up into the ceiling (heat cleared each frame); the real ChaseCamera (driven once per physics frame after the mech moved,
## as tests/test_camera_ceiling.gd does) first follows the climb, then sweeps its pitch over the full range (min..max,
## PITCH_PERIOD s a cycle) while its yaw turns through 360 degrees, the climb held all the while. Every frame:
##  - the camera point and the four corners of its near plane are not inside any collider and nothing on layer 1 (the mech
##    left out) lies between them and the camera's pivot (rays pivot -> point; and anchor -> pivot);
##  - the camera is not above the slab's underside at its own (x, s) on the deck it is in: the first down-facing face at or
##    above ceiling - SLAB_BAND a ray up from under the ceiling meets there. In an opening (no such face: through-holes,
##    ramp openings) it is counted, not failed: the camera may rise into it while its sight line holds (it does, up to
##    ~14 m over the ceiling plane, into the deck above). Frames in the air gap between a hanging part's top and the slab
##    (over a duct) are counted too.
## Penetration = how far past the first surface along the ray the point is (m). The worst per spot / chassis is printed
## with its frame, pitch and yaw (yaw: degrees turned since the sweep started). A sanity check per run: a point 1 m into
## the slab over the spot reads as a penetration from the pivot (the check does see the ceiling cover).
## Spots: (deck, arc x, s) in that deck's arc coordinates (CityStack.from_deck_arc). The mech stands on the top surface under
## the spot (floor, ramp or roof, found from 3.5 m under the ceiling down, as the audit's rays start); a spot where its
## capsule does not fit or that is not under deck k's own ceiling moves to the nearest point within REACH m that is, and
## says so.
## REPORTED, not asserted: seed 4, ramp 0, on the ramp under the rim beam where it leaves its opening (W1.5 left that beam
## without a solid over the ramp: CityDistrict.over_ramp; with today's plan the ramp passes ~21 m under it there).

const SPOTS := [
	{"name": "duct", "seed": 1, "deck": 2, "x": -110.7, "s": 167.5},
	{"name": "girder", "seed": 1, "deck": 0, "x": -126.7, "s": -179.7},
	{"name": "pillar flare", "seed": 1, "deck": 1, "x": -4.7, "s": -140.1},
	{"name": "soffit at an opening", "seed": 1, "deck": 1, "x": 69.3, "s": -76.1},
	{"name": "through-hole side", "seed": 1, "deck": 1, "x": -64.5, "s": -87.3},
]
const CHASSIS := ["wasp", "strider"]
const LAYER := 1               ## the world's collision layer (the ceiling cover, walls, decks)
const TOL := 0.005             ## m a point may sit past a surface (float noise)
const REACH := 3.0             ## m a spot may move to find room for the capsule
const CLIMB_MAX := 8.0         ## s at most of climbing before the sweep (it stops at the ceiling well before)
const SWEEP := 9.0             ## s of sweeping (yaw 360 degrees over it)
const PITCH_PERIOD := 1.8      ## s per pitch cycle min -> max -> min
const SLAB_BAND := 0.5         ## m under the ceiling height a down-facing face counts as the slab's underside

var _stacks: Dictionary = {}   ## seed -> CityStack


func _init() -> void:
	timeout_sec = 600.0


func setup() -> void:
	var t0 := Time.get_ticks_msec()
	for sp: Dictionary in SPOTS:
		var stack: CityStack = await _stack(int(sp["seed"]))
		for ch: String in CHASSIS:
			var r: Dictionary = await _run(stack, ch, int(sp["deck"]), float(sp["x"]), float(sp["s"]), -1.0, str(sp["name"]))
			_assert(r)
	_drop_stack(1)
	# The known exception: seed 4, ramp 0 under its opening's rim beam (reported only).
	var st4: CityStack = await _stack(4)
	var rim := _rim_spot(st4)
	if rim.is_empty():
		print("[cam spots] seed 4: no ramp leaves an opening under a cut rim beam (nothing to report)")
	else:
		print("[cam spots] seed 4 ramp %d: rim spot deck %d x %.1f s %.1f on the ramp at h %.1f, under its rim beam" % [
			int(rim["ci"]), int(rim["deck"]), float(rim["x"]), float(rim["s"]), float(rim["h"])])
		for ch: String in CHASSIS:
			await _run(st4, ch, int(rim["deck"]), float(rim["x"]), float(rim["s"]), float(rim["h"]),
					"seed 4 ramp %d rim beam (REPORT ONLY)" % int(rim["ci"]))
	_drop_stack(4)
	print("[cam spots] total %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	finish()


func _stack(seed_: int) -> CityStack:
	if _stacks.has(seed_):
		return _stacks[seed_]
	var t0 := Time.get_ticks_msec()
	var stack := CityStack.new()
	add_child(stack)
	stack.build(SectionPlan.make({"seed": seed_}))
	for d in stack.decks:
		d.props.set_physics_process(false)
	stack.setup_mission(MissionLab.make_plan(stack))
	for i in 3:
		await get_tree().physics_frame
	print("[cam spots] seed %d: %d decks + mission world in %d ms" % [seed_, stack.decks.size(), Time.get_ticks_msec() - t0])
	_stacks[seed_] = stack
	return stack


func _drop_stack(seed_: int) -> void:
	if _stacks.has(seed_):
		(_stacks[seed_] as CityStack).queue_free()
		_stacks.erase(seed_)


func _assert(r: Dictionary) -> void:
	var what := "%s / %s" % [r["what"], r["chassis"]]
	if not check(bool(r["placed"]), "%s: the spot (or a point within %.0f m) has room for the mech" % [what, REACH]):
		return
	check(float(r["worst"]) <= TOL, "%s: the camera and its near plane stay out of every collider, in sight of the pivot (worst %.3f m: %s)" % [
			what, float(r["worst"]), str(r["worst_at"])])
	check(float(r["above"]) <= TOL, "%s: the camera never ends above the ceiling's underside (worst %.3f m: %s)" % [
			what, float(r["above"]), str(r["above_at"])])
	check(int(r["frames"]) > int(SWEEP * 50.0), "%s: swept %d frames" % [what, int(r["frames"])])


# --- One run -----------------------------------------------------------------------------------------------------

func _run(stack: CityStack, chassis: String, deck: int, x: float, s: float, h_hint: float, what: String) -> Dictionary:
	var out := {"what": what, "chassis": chassis, "placed": false, "worst": 0.0, "worst_at": "-", "above": 0.0,
		"above_at": "-", "frames": 0}
	var d := stack.decks[deck]
	var ceil_h := d.plan.p("ceiling")
	var slab := d.plan.site.slab
	var hint := 0.0 if h_hint < 0.0 else h_hint
	var m := MechSpawn.make("chicken", chassis, {}, 1)
	m.ring = stack.ring()
	add_child(m)
	await frames(2)
	var space := stack.get_world_3d().direct_space_state
	var cap := m._capsule_shape()
	var at := _reach(stack, space, m, cap, deck, x, s, hint)
	if at.is_empty():
		print("[cam spots] %s / %s: NO ROOM for the capsule within %.0f m of deck %d x %.1f s %.1f" % [what, chassis, REACH, deck, x, s])
		m.queue_free()
		await frames(2)
		return out
	out["placed"] = true
	var moved := Vector2(float(at["x"]) - x, float(at["s"]) - s).length()
	if moved > 0.01:
		print("[cam spots] %s / %s: spot moved %.2f m to x %.2f s %.2f (the capsule did not fit at the given point)" % [
			what, chassis, moved, float(at["x"]), float(at["s"])])
	var pos := stack.from_deck_arc(deck, float(at["x"]), float(at["s"]), float(at["h"]) + 0.3)
	var rf := stack.ring()
	m.global_transform = Transform3D(rf.basis_at(pos, rf.tangent_at(pos)), pos)
	m.velocity = Vector3.ZERO
	if m.hover_mode:
		m.set_landed(true)
	for i in 30:
		await get_tree().physics_frame
	var cam := ChaseCamera.new()
	add_child(cam)
	cam.set_process(false)   # driven below, once per physics frame, after the mech moved
	cam.target = m
	cam.reset_behind()
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	for i in 5:
		cam._process(dt)
	var st := {"worst": 0.0, "worst_at": "-", "above": 0.0, "above_at": "-", "frame": 0, "yaw": 0.0, "holes": 0,
		"skipped": 0, "cam_h_max": -INF, "under_min": INF, "off_deck": 0, "gap": 0, "gap_max": 0.0, "rise": -INF, "rise_at": "-"}
	# Climb until the ceiling stops it (vertical speed ~0 for 0.5 s), the camera following at its default pitch.
	var still := 0
	var n_climb := int(round(CLIMB_MAX / dt))
	for i in n_climb:
		_push(m)
		await get_tree().physics_frame
		m.heat = 0.0
		cam._process(dt)
		_check(stack, space, deck, cam, m, st)
		still = still + 1 if absf(m.velocity.dot(m.up())) < 0.2 and i > 60 else 0
		if still > 30:
			break
	var top := d.ring.world_to_arc(d.to_local(m.global_position))
	var head_room := _ray_up(space, m, m.global_position + m.up() * cap.height, ceil_h + slab + 1.0, d)
	# Sanity: the check sees the ceiling. A point 1 m into the slab straight over the spot (deck k's own ceiling covers it:
	# _reach) reads as a penetration from the pivot.
	var pv := _pivot(space, cam, m)
	var into := stack.from_deck_arc(deck, float(at["x"]), float(at["s"]), ceil_h + 1.0)
	var sq := PhysicsRayQueryParameters3D.create(pv[1], into, LAYER, [m.get_rid()])
	var sh := space.intersect_ray(sq)
	check(not sh.is_empty() and into.distance_to(sh["position"]) > 0.9, "%s / %s: sanity: a point 1 m into the slab over the spot reads as a penetration (%s)" % [
		what, chassis, ("%.2f m" % into.distance_to(sh["position"])) if not sh.is_empty() else "no hit"])
	# Sweep: pitch over the full range, yaw through 360 degrees, the climb held.
	var n := int(round(SWEEP / dt))
	var dyaw := TAU / float(n)
	var p_lo := cam.pitch_min
	var p_hi := cam.pitch_max
	for i in n:
		_push(m)
		var t := float(i) * dt
		cam.pitch = lerpf(p_lo, p_hi, 0.5 - 0.5 * cos(TAU * t / PITCH_PERIOD))
		cam.look_dir = cam.look_dir.rotated(m.up(), dyaw)
		st["yaw"] = float(st["yaw"]) + rad_to_deg(dyaw)
		await get_tree().physics_frame
		m.heat = 0.0
		cam._process(dt)
		_check(stack, space, deck, cam, m, st)
		out["frames"] = int(out["frames"]) + 1
	m.climb_input = 0.0
	m.thrust_input = false
	out["worst"] = st["worst"]
	out["worst_at"] = st["worst_at"]
	out["above"] = st["above"]
	out["above_at"] = st["above_at"]
	print("[cam spots] %s / %s at deck %d x %.1f s %.1f: feet stopped at h %.2f (ceiling %.1f, %s free over the head); pitch %.2f..%.2f; worst penetration %.3f m (%s); above the slab's underside %.3f m (%s); camera highest h %.2f on this deck, lowest slab underside over it %.2f; frames: %d in an opening, %d on another deck, %d in the gap over a hanging part (up to %.2f m over its bottom), %d probed from the camera, %d without an underside probe; highest over this deck's ceiling plane %.2f m (%s); stood on h %.2f" % [
		what, chassis, deck, float(at["x"]), float(at["s"]), top.z, ceil_h, ("%.2f m" % head_room) if head_room < INF else "open",
		p_lo, p_hi, float(st["worst"]), str(st["worst_at"]), float(st["above"]), str(st["above_at"]), float(st["cam_h_max"]),
		float(st["under_min"]), int(st["holes"]), int(st["off_deck"]), int(st["gap"]), float(st["gap_max"]), int(st.get("from_cam", 0)), int(st["skipped"]), float(st["rise"]),
		str(st["rise_at"]), float(at["h"])])
	cam.target = null
	cam.queue_free()
	m.queue_free()
	await frames(2)
	return out


func _push(m: MechController) -> void:
	if m.hover_mode:
		m.climb_input = 1.0
	else:
		m.thrust_input = true


## The nearest point within REACH of (x, s) on deck k where the mech's capsule (0.2 m fatter) stands on the top surface
## under the spot (a ray down from 3.5 m under the ceiling, as Environment's audit starts its rays, to h - 3: the floor, a
## ramp or a roof the mech can fly / jump onto) under deck k's own ceiling (a ray up from it meets the ceiling, not an opening: the spot is about that ceiling):
## {x, s, h} or {} (then why the candidates failed is printed).
func _reach(stack: CityStack, space: PhysicsDirectSpaceState3D, m: MechController, cap: CapsuleShape3D, k: int,
		x: float, s: float, h: float) -> Dictionary:
	var cands: Array = []
	var step := 0.25
	var nr := int(REACH / step)
	for i in range(-nr, nr + 1):
		for j in range(-nr, nr + 1):
			var o := Vector2(i, j) * step
			if o.length() <= REACH + 1e-3:
				cands.append(o)
	cands.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length_squared() < b.length_squared())
	var shape := CapsuleShape3D.new()
	shape.radius = cap.radius + 0.2
	shape.height = maxf(cap.height + 0.4, shape.radius * 2.0 + 0.01)
	var rf := stack.ring()
	var rq := PhysicsRayQueryParameters3D.new()
	rq.collision_mask = LAYER
	rq.exclude = [m.get_rid()]
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = shape
	sq.collision_mask = LAYER
	sq.exclude = [m.get_rid()]
	var why := {"no floor": 0, "open above": 0}
	var ceil_h := stack.decks[k].plan.p("ceiling")
	for o: Vector2 in cands:
		var cx := x + o.x
		var cs := s + o.y
		rq.from = stack.from_deck_arc(k, cx, cs, ceil_h - 3.5)   # the top surface under the spot: a floor, a ramp or a roof
		rq.to = stack.from_deck_arc(k, cx, cs, h - 3.0)
		var hit := space.intersect_ray(rq)
		if hit.is_empty() or (hit["normal"] as Vector3).dot(rf.up_at(hit["position"])) < 0.7:
			why["no floor"] = int(why["no floor"]) + 1
			continue
		var fh: float = stack.decks[k].ring.world_to_arc(stack.decks[k].to_local(hit["position"])).z
		var c := stack.from_deck_arc(k, cx, cs, fh + 0.35 + shape.height * 0.5)
		sq.transform = Transform3D(rf.basis_at(c, rf.tangent_at(c)), c)
		var blk := space.intersect_shape(sq, 1)
		if not blk.is_empty():
			var nm := _name(blk[0])
			why[nm] = int(why.get(nm, 0)) + 1
			continue
		rq.from = stack.from_deck_arc(k, cx, cs, fh + 0.5)
		rq.to = stack.from_deck_arc(k, cx, cs, ceil_h + stack.decks[k].plan.site.slab + 1.0)
		if space.intersect_ray(rq).is_empty():
			why["open above"] = int(why["open above"]) + 1
			continue
		return {"x": cx, "s": cs, "h": fh}
	print("[cam spots] deck %d x %.1f s %.1f: no candidate within %.0f m: %s" % [k, x, s, REACH, str(why)])
	return {}


# --- The per-frame check -----------------------------------------------------------------------------------------

func _check(stack: CityStack, space: PhysicsDirectSpaceState3D, deck: int, cam: ChaseCamera, m: MechController,
		st: Dictionary) -> void:
	st["frame"] = int(st["frame"]) + 1
	var where := "frame %d pitch %.2f yaw %.0f" % [int(st["frame"]), cam.pitch, float(st["yaw"])]
	var pv := _pivot(space, cam, m)
	var anchor: Vector3 = pv[0]
	var pivot: Vector3 = pv[1]
	var ex := [m.get_rid()]
	var rq := PhysicsRayQueryParameters3D.new()
	rq.collision_mask = LAYER
	rq.exclude = ex
	rq.hit_back_faces = true
	var pq := PhysicsPointQueryParameters3D.new()
	pq.collision_mask = LAYER
	pq.exclude = ex
	# The near plane's corners (fov is vertical: KEEP_HEIGHT).
	var asp := 16.0 / 9.0
	var vs := cam.get_viewport().get_visible_rect().size
	if vs.y > 0.0:
		asp = vs.x / vs.y
	var hh := cam.near * tan(deg_to_rad(cam.fov) * 0.5)
	var hw := hh * asp
	var xf := cam.global_transform
	var pts := {"camera": xf.origin}
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			pts["corner %+d%+d" % [int(sx), int(sy)]] = xf * Vector3(sx * hw, sy * hh, -cam.near)
	# anchor -> pivot
	pq.position = pivot
	if not space.intersect_point(pq, 1).is_empty():
		_worse(st, "worst", "worst_at", 9.99, "%s: the pivot is inside %s" % [where, _name(space.intersect_point(pq, 1)[0])])
	rq.from = anchor
	rq.to = pivot
	var ha := space.intersect_ray(rq)
	if not ha.is_empty():
		_worse(st, "worst", "worst_at", pivot.distance_to(ha["position"]), "%s: anchor -> pivot crosses %s" % [where, _name(ha)])
	for k: String in pts:
		var q: Vector3 = pts[k]
		rq.from = pivot
		rq.to = q
		var h := space.intersect_ray(rq)
		if not h.is_empty():
			_worse(st, "worst", "worst_at", q.distance_to(h["position"]), "%s: pivot -> %s crosses %s" % [where, k, _name(h)])
		pq.position = q
		var inside := space.intersect_point(pq, 1)
		if not inside.is_empty() and h.is_empty():
			_worse(st, "worst", "worst_at", 9.99, "%s: %s inside %s (pivot in it too)" % [where, k, _name(inside[0])])
	# Above the ceiling's underside at the camera's own (x, s), on the deck the camera is in (it may rise through an opening
	# into the deck above: then that deck's ceiling counts, and the frame is counted as off the spot's deck)?
	var ca := stack.to_deck_arc(xf.origin)
	var kc := int(ca["deck"])
	var dc := stack.decks[kc]
	var ceil_c := dc.plan.p("ceiling")
	var cx := float(ca["x"])
	var cs := float(ca["s"])
	var ch := float(ca["h"])
	if kc != deck:
		st["off_deck"] = int(st["off_deck"]) + 1
	var d0 := stack.decks[deck]
	var rise := d0.ring.world_to_arc(d0.to_local(xf.origin)).z - d0.plan.p("ceiling")
	if rise > float(st["rise"]):
		st["rise"] = rise
		st["rise_at"] = where
	else:
		st["cam_h_max"] = maxf(float(st["cam_h_max"]), ch)
	var under := Vector2(INF, INF)
	var probed := false
	for h0: float in [ceil_c - 6.0, ceil_c - 4.0, ceil_c - 2.6]:
		var p0 := dc.to_global(dc.ring.arc_to_world(cx, cs, h0))
		pq.position = p0
		if not space.intersect_point(pq, 1).is_empty():
			continue
		probed = true
		under = _underside(space, dc, rq, p0, cx, cs, ceil_c, ceil_c + dc.plan.site.slab + 1.0)
		break
	if not probed:   # under the camera is solid at every start (beside a pillar's flare): probe up from the camera itself
		pq.position = xf.origin
		if space.intersect_point(pq, 1).is_empty():
			probed = true
			st["from_cam"] = int(st.get("from_cam", 0)) + 1
			under = _underside(space, dc, rq, xf.origin, cx, cs, ceil_c, ceil_c + dc.plan.site.slab + 1.0)
	if not probed:
		st["skipped"] = int(st["skipped"]) + 1
		return
	if under.y == INF:
		st["holes"] = int(st["holes"]) + 1
	else:
		if kc == deck:
			st["under_min"] = minf(float(st["under_min"]), under.y)
		if ch > under.y:
			_worse(st, "above", "above_at", ch - under.y, "%s: camera on deck %d h %.2f, the slab's underside at its x %.1f s %.1f is h %.2f" % [
				where, kc, ch, cx, cs, under.y])
	if under.y < INF and under.x < ch and ch < under.y:   # over a hanging part's top, under the slab: in the air gap between them
		st["gap"] = int(st["gap"]) + 1
		st["gap_max"] = maxf(float(st["gap_max"]), ch - under.x)


## The camera's anchor and pivot this frame, as ChaseCamera._process computes them (stage 1 + the ceiling pull-down).
func _pivot(space: PhysicsDirectSpaceState3D, cam: ChaseCamera, m: MechController) -> Array:
	var up := m.up()
	var right := cam.look_dir.cross(up).normalized()
	var cur_shoulder := lerpf(cam.shoulder, cam.zoom_shoulder, cam.zoom_amount) + cam.fit_extra.x
	var anchor := m.global_position + up * cam.anchor_height
	var pivot := m.global_position + up * (cam.height + cam.fit_extra.y) + right * cur_shoulder
	var rad := cam.probe_radius()
	var d1 := pivot - anchor
	var l1 := d1.length()
	if l1 > 1e-4:
		var dir1 := d1 / l1
		var free1 := cam._free_along(space, anchor, dir1 * (l1 + cam.collide_margin), rad)
		pivot = anchor + dir1 * clampf(free1 - cam.collide_margin, 0.0, l1)
	if cam._ceil_room < 0.0:
		pivot -= up * minf(-cam._ceil_room, maxf((pivot - anchor).dot(up), 0.0))
	return [anchor, pivot]


## Straight up at (x, s) from p0 to h_top on deck d: Vector2(h of the first down-facing face, h of the first down-facing
## face at or above ceil - SLAB_BAND: the slab's underside), INF for what is not met (an opening).
func _underside(space: PhysicsDirectSpaceState3D, d: CityDistrict, rq: PhysicsRayQueryParameters3D, p0: Vector3,
		x: float, s: float, ceil_h: float, h_top: float) -> Vector2:
	var top := d.to_global(d.ring.arc_to_world(x, s, h_top))
	var up := (top - p0).normalized()
	var from := p0
	var out := Vector2(INF, INF)
	for _i in 12:
		rq.from = from
		rq.to = top
		var h := space.intersect_ray(rq)
		if h.is_empty():
			return out
		if (h["normal"] as Vector3).dot(up) < -0.3:
			var hz: float = d.ring.world_to_arc(d.to_local(h["position"])).z
			out.x = minf(out.x, hz)
			if hz >= ceil_h - SLAB_BAND:
				out.y = hz
				return out
		from = (h["position"] as Vector3) + up * 0.01
	return out


## m of free air straight up from p (to h_top on deck d), INF when open.
func _ray_up(space: PhysicsDirectSpaceState3D, m: MechController, p: Vector3, h_top: float, d: CityDistrict) -> float:
	var a := d.ring.world_to_arc(d.to_local(p))
	var rq := PhysicsRayQueryParameters3D.new()
	rq.collision_mask = LAYER
	rq.exclude = [m.get_rid()]
	rq.from = p
	rq.to = d.to_global(d.ring.arc_to_world(a.x, a.y, h_top))
	var h := space.intersect_ray(rq)
	return p.distance_to(h["position"]) if not h.is_empty() else INF


func _worse(st: Dictionary, key: String, at_key: String, v: float, msg: String) -> void:
	if v > float(st[key]):
		st[key] = v
		st[at_key] = msg


static func _name(hit: Dictionary) -> String:
	var c = hit.get("collider")
	var n := "?"
	if c is Node:
		var p := (c as Node).get_parent()
		n = "%s/%s" % [p.name if p != null else "", (c as Node).name]
	return "%s shape %d" % [n, int(hit.get("shape", -1))]


# --- Seed 4: ramp 0 under its opening's rim beam -------------------------------------------------------------------

## Where a ramp leaves an opening under its rim beam's cut (CityStreets.rim_cuts): {ci, deck, x, s, h} on the ramp; the
## lowest connector index first ("ramp 0").
func _rim_spot(stack: CityStack) -> Dictionary:
	var best := {}
	for k in range(1, stack.decks.size()):
		var d := stack.decks[k]
		var scale := stack.section.radius_of(k) / stack.section.radius_of(k - 1)
		print("[cam spots] seed %d deck %d: %d ceiling parts left without a solid over a ramp (CityDistrict.ceil_open_over_ramps)" % [
			int(stack.section.p("seed")), k, d.ceil_open_over_ramps])
		for r0: Rect2 in stack.decks[k - 1].plan.floor_cuts():
			var o := Rect2(r0.position.x, r0.position.y * scale, r0.size.x, r0.size.y * scale)
			for side in 2:
				var sa := o.position.y - CityDims.RIM if side == 0 else o.end.y
				var sm := sa + CityDims.RIM * 0.5
				for r: Dictionary in d.plan.ramps:
					var x0 := maxf(float(r["x0"]), o.position.x)
					var x1 := minf(float(r["x1"]), o.end.x)
					if x1 - x0 < 1.0:
						continue
					var span := CityStreets.ramp_span(r, d.plan.site.slab)
					if sm < span.x or sm > span.y:
						continue
					var ci := int(r["connector"])
					var rh := CityPlan.ramp_height(r, sm)
					print("[cam spots] seed %d deck %d ramp %d (%s) at its opening's %s edge s %.1f: ramp h %.1f, rim beam bottom h %.1f" % [
						int(stack.section.p("seed")), k, ci, str(r["role"]), "-s" if side == 0 else "+s", sm, rh,
						d.plan.p("ceiling") - CityStreets.RIM_DROP])
					if rh > d.plan.p("ceiling") - CityStreets.RIM_DROP - 0.5:
						continue      # the ramp is in the slab there (passing through the opening), not under the beam
					if best.is_empty() or ci < int(best["ci"]) or (ci == int(best["ci"]) and rh > float(best["h"])):
						best = {"ci": ci, "deck": k, "x": (x0 + x1) * 0.5, "s": sm, "h": rh}
	return best
