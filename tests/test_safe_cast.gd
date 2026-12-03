extends TestCase
## SafeCast (scripts/mech/motion/safe_cast.gd): cast_motion with GodotPhysics' start-inside rule under Jolt. Jolt's
## cast_motion skips every body the probe starts inside; a deck's district collision is ONE StaticBody3D with thousands of
## shapes, so a probe starting on its floor saw none of it. Here one static body holds a floor slab and a wall (and a
## second body a far wall); a 0.5 m sphere starting 0.2 m into the floor and swept 20 m along -Z must stop at the wall of
## the SAME body (its face at z -10: the centre stops at -9.5, fraction 0.475). Also: no overlap at the start = the plain
## cast exactly; a probe inside a shape for the whole motion = the plain result (ignored, as GodotPhysics did); a probe
## leaving its start shape straight into another shape of the body stops at once; the query object is restored. The
## plain cast_motion's result is printed (under Jolt it reports the bug: the whole 20 m free).

const R := 0.5


func setup() -> void:
	var holder := Node3D.new()
	add_child(holder)
	var body := StaticBody3D.new()
	holder.add_child(body)
	_box(body, Vector3(0, -0.5, 0), Vector3(60, 1, 60))       # shape 0: the floor slab (top at y 0)
	_box(body, Vector3(0, 2, -10.5), Vector3(20, 4, 1))       # shape 1: a wall, face at z -10
	_box(body, Vector3(30, 5, 0), Vector3(2, 10, 2))          # shape 2: a pillar (the "inside all the way" case)
	_box(body, Vector3(-30, 1, 0), Vector3(4, 2, 4))          # shape 3: a block
	_box(body, Vector3(-33, 1, 0), Vector3(2, 2, 4))          # shape 4: a block touching shape 3 (x -34..-32)
	var far := StaticBody3D.new()
	holder.add_child(far)
	_box(far, Vector3(0, 2, -30.5), Vector3(20, 4, 1))        # another body: a far wall, face at z -30
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := holder.get_world_3d().direct_space_state
	print("[safe_cast] physics engine: %s" % str(ProjectSettings.get_setting("physics/3d/physics_engine")))
	var sph := SphereShape3D.new()
	sph.radius = R
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sph
	# 1. Starting 0.2 m into the floor, along -Z: the wall of the same body stops it.
	q.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0.3, 0))
	q.motion = Vector3(0, 0, -20)
	var plain := space.cast_motion(q)
	var safe := SafeCast.cast_motion(space, q)
	print("[safe_cast] start in the floor, 20 m to -Z: plain cast_motion %s, SafeCast %s (want 0.475)" % [str(plain), str(safe)])
	near(float(safe[0]), 0.475, 0.01, "starting inside the floor shape, the probe still stops at the wall of the same body")
	check(float(safe[1]) >= float(safe[0]), "unsafe >= safe")
	eq(q.transform.origin, Vector3(0, 0.3, 0), "the query's transform is restored")
	eq(q.motion, Vector3(0, 0, -20), "and its motion")
	# 2. Clear of everything at the start: exactly the plain cast (the far wall of the other body beyond the wall).
	q.transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0))
	plain = space.cast_motion(q)
	safe = SafeCast.cast_motion(space, q)
	eq(safe, plain, "no overlap at the start: SafeCast is cast_motion")
	near(float(safe[0]), 0.475, 0.01, "and it stops at the wall")
	# 3. Inside the pillar for the whole motion (2 m up inside a 10 m pillar): the shape it starts in is ignored.
	q.transform = Transform3D(Basis.IDENTITY, Vector3(30, 3, 0))
	q.motion = Vector3(0, 2, 0)
	safe = SafeCast.cast_motion(space, q)
	near(float(safe[0]), 1.0, 1e-4, "inside the start shape all the way: free (GodotPhysics' rule)")
	# 4. Out of the start block straight into the block touching it: stopped at once.
	q.transform = Transform3D(Basis.IDENTITY, Vector3(-30, 1, 0))
	q.motion = Vector3(-6, 0, 0)
	safe = SafeCast.cast_motion(space, q)
	print("[safe_cast] start in a block, into the block beside it: SafeCast %s" % str(safe))
	check(float(safe[0]) * 6.0 <= 1.6, "leaving the start block into the next one, it stops at the joint (%.2f m)" % (float(safe[0]) * 6.0))
	# 5. Starting in the floor, straight down 3 m: the floor it starts in is ignored, nothing else is there.
	q.transform = Transform3D(Basis.IDENTITY, Vector3(5, 0.3, 5))
	q.motion = Vector3(0, -3, 0)
	safe = SafeCast.cast_motion(space, q)
	near(float(safe[0]), 1.0, 1e-4, "down out of the floor it starts in: free")
	# 6. Starting in the floor toward the far wall of the OTHER body beyond the near wall's end (x 15): stops at -29.5.
	q.transform = Transform3D(Basis.IDENTITY, Vector3(5, 0.3, -15))
	q.motion = Vector3(0, 0, -20)
	safe = SafeCast.cast_motion(space, q)
	near(float(safe[0]), 14.5 / 20.0, 0.01, "and another body's wall beyond it as cast_motion finds it")
	holder.queue_free()
	finish()


func _box(body: StaticBody3D, center: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = center
	body.add_child(cs)
