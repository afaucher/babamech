extends TestCase
## Nothing on another deck shadows the deck the daylight is on (playtest W2.3; CityStack "Shadows from other decks").
## The daylight sits above every ceiling, so no slab can occlude it: deck meshes are kept out by the rig's caster mask
## (each deck on its own layer), and geometry on the ALWAYS layers (mechs, enemies, wrecks) by CityStack.gate_casters,
## which switches off cast_shadow on whatever stands on a deck above the active one and gives it back its own setting.
## Headless (properties only; test_visual_shadow_leak shows it in pixels).

var stack: CityStack


func setup() -> void:
	timeout_sec = 240.0
	var early := _box(GeometryInstance3D.SHADOW_CASTING_SETTING_ON, 1)    # in the tree before the stack: the first scan
	add_child(early)
	stack = CityStack.new()
	add_child(stack)
	stack.build(SectionPlan.make({"seed": 1}))
	stack.set_active_deck(1)

	# The rig: the daylight lights and takes shadows from the active deck's layer and the ALWAYS layers only, and every
	# deck mesh is on its own deck's layer alone.
	eq(stack.rig.sun.shadow_caster_mask, CityLightRig.ALWAYS | CityStack.deck_layer(1), "caster mask: deck 1 + ALWAYS")
	eq(stack.rig.sun.light_cull_mask, CityLightRig.ALWAYS | CityStack.deck_layer(1), "cull mask: deck 1 + ALWAYS")
	var stray := 0
	for k in stack.decks.size():
		for g in stack.decks[k].find_children("*", "GeometryInstance3D", true, false):
			if (g as GeometryInstance3D).layers != CityStack.deck_layer(k):
				stray += 1
	eq(stray, 0, "every deck mesh is on its deck's layer only")

	var actor := Node3D.new()      # an enemy / a mech: layer 1, outside the stack, added after the build (node_added)
	var on := _box(GeometryInstance3D.SHADOW_CASTING_SETTING_ON, 1)
	var only := _box(GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, 1)
	var none := _box(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, 1)
	var head := _box(GeometryInstance3D.SHADOW_CASTING_SETTING_ON, 1 << 19)     # layer 20: the pilot head
	var decky := _box(GeometryInstance3D.SHADOW_CASTING_SETTING_ON, CityStack.deck_layer(0))   # a deck layer: not ours
	for g in [on, only, none, head, decky]:
		actor.add_child(g)
	add_child(actor)
	var x: float = stack.decks[0].plan.avenue_x().x

	# On deck 0, above the active deck 1: no shadow.
	_place(actor, 0, x)
	_place(early, 0, x + 6.0)
	stack.gate_casters(true)
	eq(on.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "deck above: a caster stops casting")
	eq(only.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "deck above: a shadows-only caster too")
	eq(head.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "deck above: layer 20 too")
	eq(early.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "deck above: a geometry that was there before the stack")
	eq(none.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "a non-caster stays a non-caster")
	check(not none.has_meta(CityStack.CASTER_OFF), "a non-caster is not marked")
	eq(decky.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "a deck-layer mesh is left to the rig's masks")
	eq(stack.casters_off(), 4, "four geometries switched off")

	# On the active deck: its own setting back, exactly.
	_place(actor, 1, x)
	stack.gate_casters(true)
	eq(on.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "active deck: casts again")
	eq(only.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "active deck: shadows-only again")
	eq(head.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "active deck: the head casts again")
	check(not on.has_meta(CityStack.CASTER_OFF), "restored geometries are unmarked")

	# Below the active deck: casts (it can only shade what is below it).
	_place(actor, 2, x)
	stack.gate_casters(true)
	eq(on.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "deck below: casts")

	# The round-robin pass in _process gets there on its own.
	_place(actor, 0, x)
	await frames(4)
	eq(on.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "_process: switched off within a few frames")

	# The active deck follows the camera: the deck above becomes the active one -> everything on it casts.
	stack.set_active_deck(0)
	eq(on.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "set_active_deck(0): deck 0's actors cast")
	eq(early.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "set_active_deck(0): and the early one")
	stack.set_active_deck(1)
	eq(on.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "set_active_deck(1): off again")

	# The switch off (the look before W2.3), then on.
	stack.gate_casters_on = false
	stack.gate_casters(true)
	eq(stack.casters_off(), 0, "gate off: nothing switched off")
	eq(only.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "gate off: own settings back")
	stack.gate_casters_on = true
	stack.gate_casters(true)
	eq(stack.casters_off(), 4, "gate on: off again")

	# A freed geometry is dropped; the stack leaving the tree gives every setting back.
	none.queue_free()
	await frames(1)
	stack.gate_casters(true)
	remove_child(stack)
	eq(on.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "stack gone: casters restored")
	eq(only.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY, "stack gone: shadows-only restored")
	stack.queue_free()
	finish()


func _box(mode: GeometryInstance3D.ShadowCastingSetting, layers: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(4, 4, 4)
	mi.mesh = bm
	mi.cast_shadow = mode
	mi.layers = layers      # before it enters the tree
	return mi


## Stand `n` on deck k's floor (2 m up) at arc x on the deck's first road s.
func _place(n: Node3D, k: int, x: float) -> void:
	var s := stack.decks[k].plan.extent.position.y + 60.0
	n.global_position = stack.from_deck_arc(k, x, s, 2.0)
