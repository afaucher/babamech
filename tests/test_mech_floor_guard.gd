extends TestCase
## A walker never ends a step below the floor it stands on (MechController._floor_guard). Found by the collision survey
## under Jolt + the tight fit (seed 9 deck 2, an arcade's 9.75 m gallery over the sidewalk): a Strider placed where its
## walking capsule fits but its shell (body top 12.02 m) is in the slab overhead was pushed DOWN out of it by the physics'
## depenetration (Jolt and GodotPhysics alike), through the sidewalk into the 8 m deck slab, and came to rest 1.5 - 2 m
## under the floor, "on the floor". A placement (respawn, a dev jump) or anything pressing the body from above can do it.
## Flat world (+Y up), one static body: a floor slab 8 m thick (top y 0) and a gallery slab (y GALLERY_Y .. +3) over
## x < 0. A real Strider (MechSpawn.make) stepped by hand:
## (a) placed under the gallery, standing still: the feet stay on the floor (y >= -SLACK) every step;
## (b) from there, walking out (+X): never below the floor on the way, and it gets out from under the gallery;
## (c) control: standing and walking on the open floor, the feet stay at the floor's top (the guard leaves it alone).

const DT := 1.0 / 60.0
const GALLERY_Y := 9.75      ## the arcade's gallery soffit over the sidewalk (seed 9 deck 2)
const SLACK := 0.1           ## m below the floor's top a foot may be (contact slop)

var _body: StaticBody3D


func setup() -> void:
	_body = StaticBody3D.new()
	add_child(_body)
	_box(Vector3(0, -4.0, 0), Vector3(120, 8, 120))                    # the deck slab, 8 m thick
	_box(Vector3(-30.0, GALLERY_Y + 1.5, 0), Vector3(60, 3, 120))      # the gallery: x -60 .. 0, y 9.75 .. 12.75
	var m := MechSpawn.make("chicken", "strider", {}, 1)
	add_child(m)
	await frames(2)
	m.set_physics_process(false)
	print("[floor_guard] engine %s, body top %.2f, gallery soffit %.2f" % [str(ProjectSettings.get_setting("physics/3d/physics_engine")), m.body_top(), GALLERY_Y])
	check(m.body_top() > GALLERY_Y, "the Strider's body is taller than the gallery's clearance (the case)")
	# (a) Placed under the gallery (the capsule fits, the shell is in the slab), standing.
	_place(m, Vector3(-6.0, 0.0, 0.0))
	var lo := INF
	for i in 60:
		m.step(DT)
		lo = minf(lo, m.global_position.y)
	print("[floor_guard] (a) under the gallery, standing: lowest feet y %.3f, ends %s" % [lo, str(m.global_position)])
	check(lo >= -SLACK, "(a) placed under the gallery, the feet never go under the floor (lowest %.3f)" % lo)
	# (b) Walking out (+X) from there.
	lo = INF
	m.move_input = Vector2(0, 1)
	for i in 150:
		m.step(DT)
		lo = minf(lo, m.global_position.y)
	m.move_input = Vector2.ZERO
	print("[floor_guard] (b) walking out: lowest feet y %.3f, ends %s" % [lo, str(m.global_position)])
	check(lo >= -SLACK, "(b) walking out from under it, never under the floor (lowest %.3f)" % lo)
	check(m.global_position.x > 2.0, "(b) and it gets out from under the gallery (x %.2f)" % m.global_position.x)
	near(m.global_position.y, 0.0, SLACK, "(b) standing on the floor out there")
	# (c) Control: the open floor, standing then walking.
	_place(m, Vector3(20.0, 0.0, 0.0))
	var hi := -INF
	lo = INF
	for i in 30:
		m.step(DT)
	m.move_input = Vector2(0, 1)
	m.global_basis = Basis(Vector3(-1, 0, 0), Vector3.UP, Vector3(0, 0, -1))   # facing +Z: along the open floor
	for i in 120:
		m.step(DT)
		lo = minf(lo, m.global_position.y)
		hi = maxf(hi, m.global_position.y)
	m.move_input = Vector2.ZERO
	print("[floor_guard] (c) open floor: feet y %.3f .. %.3f" % [lo, hi])
	check(lo >= -SLACK and hi <= SLACK, "(c) on the open floor the feet stay at its top (%.3f .. %.3f)" % [lo, hi])
	m.queue_free()
	_body.queue_free()
	finish()


## Put the mech at p facing +X, still.
func _place(m: MechController, p: Vector3) -> void:
	m.global_transform = Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), p)
	m.velocity = Vector3.ZERO
	m.move_input = Vector2.ZERO


func _box(center: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = center
	_body.add_child(cs)
