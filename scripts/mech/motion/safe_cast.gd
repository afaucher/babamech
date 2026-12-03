class_name SafeCast
extends RefCounted
## cast_motion as GodotPhysics did it, under Jolt (2026-11-29, Environment's finding). Jolt's
## PhysicsDirectSpaceState3D.cast_motion skips EVERY body the shape starts inside, where GodotPhysics skipped only the
## shapes it starts in. A deck's district collision is one StaticBody3D with ~2300 shapes, so a probe that starts
## touching any of them (a floor, a curb, a ceiling part) saw no district at all. move_and_slide / move_and_collide
## recover first and are not affected.
##
## SafeCast.cast_motion(space, q) gives cast_motion's [safe, unsafe] fractions with GodotPhysics' rule (ignore only the
## shapes the probe starts in):
##  1. the plain cast_motion: right for every body the probe does not start inside, and its hit bounds the rest;
##  2. one intersect_shape at the start: nothing there, the plain cast is the answer (the common case: one extra query);
##  3. else S = the shapes it starts in (body + shape index). Along a straight sweep the overlap with a convex shape is one
##     interval from the start, so the union over S is [0, t_exit]: found by bisection (BISECT queries); 1 when the probe
##     stays in S all the way (sliding along the floor it starts in);
##  4. up to min(t_exit, the plain hit) the sweep is MARCHED: intersect_shape every 0.9 x the probe's own thickness along
##     the motion (so no point of the swept volume is skipped; at most MARCH steps, longer steps past that), looking for a
##     shape not in S (a wall of the same body ahead); the first one met is refined by bisection (its entry);
##  5. if it left S before the plain hit with nothing met, the cast is repeated from EXIT_EPS past t_exit (recursively, at
##     most DEPTH times: it may start touching the next shape).
## The answer is the nearest of these. Deterministic, read-only (nothing disabled or moved); `q` is restored. Cost: one
## intersect_shape extra when the probe starts clear; ~BISECT + the march when it starts inside something.

const BISECT := 10           ## bisection steps (1/1024 of the span)
const EXIT_EPS := 0.01       ## m past the exit the repeated cast starts (just touching is "inside" to Jolt)
const DEPTH := 3             ## recursion limit
const MAX_HITS := 32         ## shapes read per intersect_shape
const MARCH := 48            ## march steps at most (past that the step grows with the span)


## cast_motion(q) with GodotPhysics' start-inside rule (see the header). [safe, unsafe] fractions of q.motion.
static func cast_motion(space: PhysicsDirectSpaceState3D, q: PhysicsShapeQueryParameters3D) -> PackedFloat32Array:
	return _cast(space, q, DEPTH)


static func _cast(space: PhysicsDirectSpaceState3D, q: PhysicsShapeQueryParameters3D, depth: int) -> PackedFloat32Array:
	var res := space.cast_motion(q)
	var m := q.motion
	var mlen := m.length()
	if depth <= 0 or mlen < 1e-6:
		return res
	var start := space.intersect_shape(q, MAX_HITS)
	if start.is_empty():
		return res
	var plain_s := 1.0 if res.is_empty() else float(res[0])
	var plain_u := 1.0 if res.is_empty() else float(res[1])
	var inside := {}
	for h: Dictionary in start:
		inside[_key(h)] = true
	var xf0 := q.transform
	var out := PackedFloat32Array([plain_s, plain_u])
	# 3. Where it leaves the shapes it starts in.
	var t_exit := 1.0
	if not _overlaps(space, q, xf0.translated(m), inside, true):
		var lo := 0.0
		var hi := 1.0
		for i in BISECT:
			var mid := (lo + hi) * 0.5
			if _overlaps(space, q, xf0.translated(m * mid), inside, true):
				lo = mid
			else:
				hi = mid
		t_exit = minf(hi + EXIT_EPS / mlen, 1.0)
	# 4. March to the first shape not in S, up to the exit or the plain hit.
	var span := minf(t_exit, plain_s)
	var step := clampf(0.9 * _thickness(q, m / mlen) / mlen, 1e-4, 1.0)
	step = maxf(step, span / float(MARCH))
	var prev := 0.0
	var t := 0.0
	while t < span - 1e-6:
		t = minf(t + step, span)
		if _overlaps(space, q, xf0.translated(m * t), inside, false):
			var a := prev
			var b := t
			for i in BISECT:
				var mid := (a + b) * 0.5
				if _overlaps(space, q, xf0.translated(m * mid), inside, false):
					b = mid
				else:
					a = mid
			q.transform = xf0
			return PackedFloat32Array([minf(plain_s, a), minf(plain_u, b)])
		prev = t
	if t_exit >= plain_s or t_exit >= 1.0:
		q.transform = xf0
		return out
	# 5. Left S with nothing met: the rest of the motion from just past the exit.
	q.transform = xf0.translated(m * t_exit)
	q.motion = m * (1.0 - t_exit)
	var r2 := _cast(space, q, depth - 1)
	q.transform = xf0
	q.motion = m
	var s2 := t_exit + (1.0 if r2.is_empty() else float(r2[0])) * (1.0 - t_exit)
	var u2 := t_exit + (1.0 if r2.is_empty() else float(r2[1])) * (1.0 - t_exit)
	return PackedFloat32Array([minf(plain_s, s2), minf(plain_u, u2)])


## The probe's extent along unit `dir` (m): what one march step may advance without skipping any point it sweeps.
static func _thickness(q: PhysicsShapeQueryParameters3D, dir: Vector3) -> float:
	var b := q.transform.basis
	var s := q.shape
	if s is SphereShape3D:
		return 2.0 * (s as SphereShape3D).radius
	if s is BoxShape3D:
		var h := (s as BoxShape3D).size * 0.5
		return 2.0 * (absf(dir.dot(b.x.normalized())) * h.x * b.x.length() + absf(dir.dot(b.y.normalized())) * h.y * b.y.length()
			+ absf(dir.dot(b.z.normalized())) * h.z * b.z.length())
	if s is CapsuleShape3D:
		var c := s as CapsuleShape3D
		return 2.0 * (c.radius + absf(dir.dot(b.y.normalized())) * maxf(c.height * 0.5 - c.radius, 0.0))
	return 0.5


## The probe at `xf` overlaps one of `inside`'s shapes (`want` true) or a shape not among them (`want` false).
static func _overlaps(space: PhysicsDirectSpaceState3D, q: PhysicsShapeQueryParameters3D, xf: Transform3D,
		inside: Dictionary, want: bool) -> bool:
	q.transform = xf
	for h: Dictionary in space.intersect_shape(q, MAX_HITS):
		if inside.has(_key(h)) == want:
			return true
	return false


static func _key(h: Dictionary) -> String:
	return "%d:%d" % [(h["rid"] as RID).get_id(), int(h["shape"])]
