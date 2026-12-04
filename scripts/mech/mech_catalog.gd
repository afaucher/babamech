class_name MechCatalog
extends RefCounted
## Placeholder data: heads, chassis and weapons (docs/design/decisions.md "Mechs"). All numbers are first guesses for the
## scaffold; nothing is balanced. Pure data + helpers, no nodes.
##
## WEAPONS carry the three fields the design names: weight (t, a penalty), passive_heat (heat/s while carried) and
## active_heat (heat per shot / use). Heat is the primary limit: a chassis sheds `cooling` heat/s and shuts down at
## `heat_cap`. A weapon fits a hardpoint whose `mount` is in its `mounts`.

const HEADS := {
	"chicken": {"name": "Chicken", "color": Color(0.96, 0.94, 0.88)},
	"pickle": {"name": "Pickle", "color": Color(0.42, 0.62, 0.22)},
	"corn": {"name": "Corn", "color": Color(0.98, 0.82, 0.25)},
	"dog": {"name": "Dog", "color": Color(0.66, 0.46, 0.28)},
	"duck": {"name": "Duck", "color": Color(0.2, 0.42, 0.26)},
}
const HEAD_ORDER := ["chicken", "pickle", "corn", "dog", "duck"]

const WASP_MAX_ITEM_WEIGHT := 7.0
const CHASSIS := {
	"strider": {
		"name": "Strider",
		"blurb": "Medium biped. Reverse-jointed legs, nose cockpit, five hardpoints.",
		"base_weight": 38.0,
		"max_weight": 30.0,    ## weapons over this slow the mech (the penalty is not built yet)
		"heat_cap": 100.0,
		"cooling": 9.0,
		"hardpoints": [
			{"id": "side_l", "label": "Left side", "mount": "side"},
			{"id": "side_r", "label": "Right side", "mount": "side"},
			{"id": "shoulder_l", "label": "Left shoulder", "mount": "shoulder"},
			{"id": "shoulder_r", "label": "Right shoulder", "mount": "shoulder"},
			{"id": "back", "label": "Back", "mount": "back"},
		],
		"default_loadout": {"side_l": "laser", "side_r": "autocannon", "shoulder_l": "rockets", "shoulder_r": "", "back": "mortar"},
		## The Strider's numbers are MechController's defaults (test_chassis_movement pins them: the Strider must not change).
		"movement": {"walk_speed": 12.0, "run_speed": 22.0, "strafe_scale": 1.0, "accel": 30.0, "turn_rate": 1.8,
			"climb_speed": 10.0, "thrust_accel": 34.0, "air_control": 0.35, "thrust_heat": 24.0, "auto_burn_heat": 24.0,
			"walk_heat": 2.5, "run_heat": 9.0, "reboot_heat": 35.0, "reboot_time": 1.2, "safe_land_speed": 10.0,
			"hard_land_speed": 18.0, "auto_land_speed": 16.0, "capsule_radius": 2.2, "capsule_height": 8.0},
	},
	## Heavy biped on long forward-kneed legs (docs/design/chassis-rules.md): a slow heavy gun platform. In CHASSIS_ORDER
	## (each pilot picks their own chassis in the hangar); bots stay on BOT_CHASSIS_ORDER until the bot phase.
	## A hardpoint may list several `mounts` (hardpoint_mounts): its side guns take every
	## side and shoulder weapon; `mount` stays the hardware kind (the side mount). `yaw_in_max` (deg): the most a weapon on
	## the hardpoint may turn inward, toward the hull (it only bites on the swivel's 120 deg arc: the guns hang beside the
	## wedge nose, and past 55 deg inward the swivel's boom meets it; test_hardpoint_contact_bulwark). WeaponMount reads it
	## (WeaponMount.hardpoint_range: the barrel's range is the weapon's range cut by the hardpoint's).
	"bulwark": {
		"name": "Bulwark",
		"blurb": "Heavy gun platform: slow, heavily armoured, five hardpoints. Two side guns take any side or shoulder weapon, a belly turret takes side weapons, two back mounts. Weak, hot thrusters: a short climb costs most of its heat.",
		"base_weight": 55.0,
		"max_weight": 40.0,
		"heat_cap": 130.0,
		"cooling": 12.0,
		## The highest roof (m above the ground) a BOT plans to climb with this chassis (BotNavigator.drop_roofs_above) and
		## the mark of a chassis whose bots plan no glides (BotRoutePlanner.fit_body); 0 / absent = no limit. A planning
		## margin only, not a movement rule: the pilot's climb is limited by heat (bot_hop_height()).
		"bot_hop_height": 6.0,
		"hardpoints": [
			{"id": "side_l", "label": "Left side gun", "mount": "side", "mounts": ["side", "shoulder"], "yaw_in_max": 55.0},
			{"id": "side_r", "label": "Right side gun", "mount": "side", "mounts": ["side", "shoulder"], "yaw_in_max": 55.0},
			{"id": "back_l", "label": "Left back", "mount": "back"},
			{"id": "back_r", "label": "Right back", "mount": "back"},
			## The belly turret (docs/design/bulwark-effectiveness.md option A, built 2026-11-25, kept by the user): a turret
			## under the keel between the thighs, key 5. Hardware kind "belly" (BulwarkMeshes' pintle turret), takes the side
			## weapons only (compact guns; no rocket / missile pods or railgun under a 3 m belly). Its arc is cut in data where
			## the keel, legs and ground are: yaw +-30 (the side guns' arc; it cuts only the swivel's 120 deg boom arc, swept
			## no wider), pitch -10 (its park pose in the heat shutdown slump, nose down, stays off the ground)
			## / +15 (the flak's top against the bearing ring). test_hardpoint_contact_bulwark sweeps it.
			{"id": "belly", "label": "Belly turret", "mount": "belly", "mounts": ["side"], "yaw_in_max": 30.0,
				"yaw_out_max": 30.0, "pitch_down_max": 10.0, "pitch_up_max": 15.0},
		],
		"default_loadout": {"side_l": "autocannon", "side_r": "rockets", "back_l": "mortar", "back_r": "radiator", "belly": "gatling"},
		## Slow and heavy (test_chassis_movement measures every target): two thirds of the Strider's speeds, a side-step
		## strafe (no hip twist: the feet step sideways), 61 % of its turn rate, a slower pick-up. Weak, hot thrust (user
		## playtest 2026-11-25: no hop ceiling, heat limits height): thrust 30 - gravity 22 = 8 m/s^2 of lift, and the pilot's
		## thrust heats 64 /s (80 until playtest R2.3, 2026-11-26: 20 % less) against cooling 12, so a cold Bulwark burns
		## ~2.5 s (~25 m up, ~34 m peak) before it shuts down; a 6 m ledge costs ~62 and a 12 m roof ~82 of its 130 heat, a
		## 30 m roof is still out of reach climbing a wall (it shuts down at the top; test_chassis_movement). The automatic
		## landing burn keeps the old 30 /s (auto_burn_heat) so long falls still land under the fall-damage speed
		## (test_auto_land_bulwark). The capsule: radius 3.6 (7.2 m across: the hull and pods are 9 m wide and 7.5 m
		## deep, a capsule cannot be wider than tall; the pods overhang it by 0.9 m a side above the hull deck), height 8 as
		## the Strider's (the same deck clearance).
		"movement": {"walk_speed": 8.0, "run_speed": 14.0, "strafe_scale": 0.8, "accel": 14.0, "turn_rate": 1.1,
			"climb_speed": 7.0, "thrust_accel": 30.0, "air_control": 0.25, "thrust_heat": 64.0, "auto_burn_heat": 30.0,
			"walk_heat": 3.0, "run_heat": 10.0, "reboot_heat": 45.0, "reboot_time": 1.6, "safe_land_speed": 10.0,
			"hard_land_speed": 18.0, "auto_land_speed": 16.0, "capsule_radius": 3.6, "capsule_height": 8.0},
	},
	##   wasp: the light hover chassis (docs/design/chassis-rules.md, docs/design/wasp-hover.md). Playable since build step
	##   4+6 (2026-11-28; was a DRAFT_CHASSIS). "No heavy weapons": no single item over max_item_weight 7 (fits() checks it
	##   per hardpoint: the chin turret takes 6 at most, light guns only). The numbers marked TBD are placeholders. Its
	##   "movement" block drives MechController's hover branch.
	"wasp": {
		"name": "Wasp",
		"blurb": "Light hover gunship: two big tilting lift fans, three light guns, mini legs to land on. No heavy weapons.",
		"move": "hover",
		"base_weight": 24.0,   ## TBD
		"max_weight": 18.0,    ## TBD
		"max_item_weight": WASP_MAX_ITEM_WEIGHT,
		## Its two lift fans are the damage components in the leg slots (leg_l / leg_r: the codec's ids, PlayerTarget's
		## CORE_COMPONENTS, so a dead fan downs it like a leg); their names (component_label).
		"component_labels": {"leg_l": "Left fan", "leg_r": "Right fan"},
		"heat_cap": 90.0,      ## TBD
		"cooling": 9.0,        ## TBD
		"hardpoints": [
			## Ids are the wire's hardpoint slots (NetMechCodec.MOUNTS, docs/design/wasp-hover.md section 3: no packet growth):
			## side_l / side_r the stubs, belly the chin turret; the labels are the Wasp's. Keys 1-3 in this order.
			## Stub wing roots on the flanks under the fans (WaspMeshes' stub mount: the Strider side mount's block on a longer
			## root): compact side weapons, the catalog's arcs except the swivel's wide boom, cut where it meets the hull
			## (inward) and the fan ring above it (outward, up): yaw_in_max / yaw_out_max / pitch_up_max bite only on its wide arc
			## (tests/test_hardpoint_contact_wasp sweeps every item against the fans across their tilt).
			{"id": "side_l", "label": "Left stub", "mount": "stub", "mounts": ["side"], "max_item_weight": WASP_MAX_ITEM_WEIGHT,
				"yaw_in_max": 45.0, "yaw_out_max": 60.0, "pitch_up_max": 45.0},
			{"id": "side_r", "label": "Right stub", "mount": "stub", "mounts": ["side"], "max_item_weight": WASP_MAX_ITEM_WEIGHT,
				"yaw_in_max": 45.0, "yaw_out_max": 60.0, "pitch_up_max": 45.0},
			## The chin turret under the nose, on a short neck (Wasp steps 4+6: it fights from above): light side weapons only
			## (weight 6 at most: no autocannon or flak, whose tall receivers would meet the bearing ring), its arc cut in data:
			## yaw +-30, pitch down 45 in flight (the neck drops the receiver clear of the belly), up 10 (the receiver's top
			## under the bearing); landed (pitch_down_landed_max / pitch_up_landed_max, WeaponMount.landed) 5 down to level, so every gun stays over the
			## ground (tests/test_hardpoint_contact_wasp).
			{"id": "belly", "label": "Chin turret", "mount": "chin", "mounts": ["side"], "max_item_weight": 6.0,
				"yaw_in_max": 30.0, "yaw_out_max": 30.0, "pitch_down_max": 45.0, "pitch_up_max": 10.0, "pitch_down_landed_max": 5.0, "pitch_up_landed_max": 0.0},
		],
		## Light guns only (build step 3, 2026-11-28): a laser and a swivel boom on the stubs, a gatling on the chin (14 of 18 t).
		"default_loadout": {"side_l": "laser", "side_r": "swivel", "belly": "gatling"},
		## Hover flight (docs/design/wasp-hover.md section 1; every number (tune) in the `hover` lab; tests/test_hover_movement):
		## cruise 16 / boost 24 m/s forward and sideways alike (strafe_scale 1), accel 22, a half turn in 1.2 s (turn_rate
		## pi / 1.2), climb / descend 9 m/s (climb_rate) eased at climb_accel 18, a light-hovercraft drift with no input
		## (hover_drag 0.6 /s x speed + hover_brake 3 m/s^2: from cruise it stops in ~2.4 s over ~15 m), holds at least
		## hover_height 3 m above the surface under it, looks hover_ahead 1.6 s ahead for a rising roof (1.2 until W1.1,
		## 2026-11-28: the hold now aims only hover_height over a roof, so it must start up earlier). Heat: walk_heat at
		## cruise .. run_heat at boost or a full climb, nothing hovering in place, cooling x landed_cooling 1.5 landed.
		## reboot_heat 30 (a third of its 90 cap, as the Strider's 35 of 100). Capsule r 2.2 (the Strider's: it fits the same
		## alleys) x 5 m. Not used by the hover branch (kept so the shared keys stay complete): climb_speed (the walkers'
		## step-up), thrust_accel, air_control, thrust_heat, auto_burn_heat, auto_land_speed.
		"movement": {"walk_speed": 16.0, "run_speed": 24.0, "strafe_scale": 1.0, "accel": 22.0, "turn_rate": PI / 1.2,
			"climb_speed": 10.0, "thrust_accel": 0.0, "air_control": 1.0, "thrust_heat": 0.0, "auto_burn_heat": 0.0,
			"walk_heat": 2.5, "run_heat": 9.0, "reboot_heat": 30.0, "reboot_time": 1.2, "safe_land_speed": 10.0,
			"hard_land_speed": 18.0, "auto_land_speed": 16.0, "capsule_radius": 2.2, "capsule_height": 5.0,
			"climb_rate": 9.0, "climb_accel": 18.0, "hover_drag": 0.6, "hover_brake": 3.0, "hover_height": 3.0,
			"hover_ahead": 1.6, "landed_cooling": 1.5},
	},
}
## The hangar's chassis, in display order (each pilot picks their own).
const CHASSIS_ORDER := ["strider", "bulwark", "wasp"]
## The chassis a bot may fly (BotLoadout): Strider and Wasp (Bulwark waits until its bot phase).
const BOT_CHASSIS_ORDER := ["strider", "wasp"]
## Chassis whose ART is built but which nothing can play yet: kept OUT of CHASSIS, so every `CHASSIS.has` gate treats the
## id as unknown and falls back to the Strider. MechModel shows one only when asked to (MechModel.show_drafts). Empty since
## the Wasp became playable (2026-11-28); the mechanism (and the `drafts` parameters) stays for the next draft.
const DRAFT_CHASSIS := {}
## The keys of a chassis' "movement" block (MechController.apply_chassis applies them; heat_cap / cooling come from the
## chassis entry itself; gravity is the world's, not the chassis').
const MOVEMENT_KEYS := ["walk_speed", "run_speed", "strafe_scale", "accel", "turn_rate", "climb_speed", "thrust_accel",
	"air_control", "thrust_heat", "auto_burn_heat", "walk_heat", "run_heat", "reboot_heat", "reboot_time", "safe_land_speed",
	"hard_land_speed", "auto_land_speed"]
## The extra keys of a hover chassis' "movement" block (MechController.apply_chassis applies them when the entry's "move" is
## "hover"; MechController's hover branch reads them).
const HOVER_KEYS := ["climb_rate", "climb_accel", "hover_drag", "hover_brake", "hover_height", "hover_ahead", "landed_cooling"]
## THE COLLIDER (user 2026-11-29 "Lets do jolt+tight"; MechFit, docs/design/chassis-concepts/build/hitboxes/fit_report.md).
## A mech's movement collider is derived from its art on every machine (nothing streamed): a walking capsule fitted to the
## lower body (stepping, floor snap, slopes) and one box per rigid part (hull, nose, pods, mounts, the pilot's head, the
## fans, the back items) riding its part's node as the rig poses it; legs, twisting hips and the guns on side / shoulder /
## belly / stub / chin hardpoints stay outside (rule 5.4). The "movement" block's capsule_radius / capsule_height are NOT
## that capsule: they are the older, wider planning numbers bots, sites and LOS probes still read (walk_capsule(id) is
## the live one). tests/test_mech_envelope.gd guards the shell against the posed meshes.


## The movement collider's worst-case bounds in the mech's local frame (feet = 0, +Y up, -Z forward: position.z is the
## front, end.z the back): the walking capsule and every shell box over every pilot head, every back item and every pose
## the body takes (a walker's full run lean in any direction, sway and bob; the Wasp's bank and fan tilt). MechFit.envelope.
static func body_box(id: String, drafts: bool = false) -> AABB:
	return MechFit.envelope(_fit_id(id, drafts))["box"]


## The farthest the movement collider reaches from the capsule's (up) axis in the same worst case (m): the half-width a
## mech needs turning on the spot (two mechs' axes need twice it between them). MechFit.envelope.
static func body_reach(id: String, drafts: bool = false) -> float:
	return float(MechFit.envelope(_fit_id(id, drafts))["reach"])


## The live walking capsule (radius, height; bottom at the feet) with the default loadout: MechFit's fit to the lower
## body, what MechController.apply_chassis builds (not the movement block's capsule_radius / capsule_height).
static func walk_capsule(id: String, drafts: bool = false) -> Vector2:
	return MechFit.envelope(_fit_id(id, drafts))["capsule"]


static func _fit_id(id: String, drafts: bool) -> String:
	return id if CHASSIS.has(id) or (drafts and DRAFT_CHASSIS.has(id)) else "strider"

## Combat stats (docs/design/weapons.md §3; first pass, tuned in the `weapon_range` lab). Every weapon has (WEAPON_STATS):
##   kind, damage (per hit), rate (shots/s; inside a salvo for salvo weapons), salvo (shots per trigger cycle), reload
##   (s after a salvo), speed (m/s; 0 = instant / ballistic), range (m), falloff_start (m) / falloff_min (share of damage
##   left at range), spread (deg, cone half-angle), knockback (Δv m/s along the shot, before the target's mass class),
##   splash_damage / splash_radius (m), target_heat (heat added to the target per hit), ammo (-1 = unlimited), growth
##   (drawn size multiplier) / growth_full (m to reach it), size (m, drawn launch size), trail (s of trail), impact_radius
##   (m, ImpactFx R), muzzle (model units ahead of the mount point where shots leave). active_heat is per trigger cycle:
##   per shot, per salvo for salvo weapons. Optional: explosive, prop_blast (splash Δv on city props only,
##   default splash_knockback), and the per-weapon extras.
##   slew (°/s): how fast a direct-fire weapon pivots at its mount toward the aim point (weapons.md §4.4; default
##   Combat.PIVOT_SLEW; pivot range Combat.PIVOT_YAW / _PITCH_DOWN / _PITCH_UP unless the entry sets yaw_arc /
##   pitch_down / pitch_up). The mortar does not pivot; the swivel uses its own wide arc.
const WEAPONS := {
	"laser": {"name": "Side Laser", "mounts": ["side"], "weight": 4.0, "passive_heat": 0.5, "active_heat": 9.0,
		"note": "Straight beam; needs line of sight from the hardpoint.",
		"kind": "beam", "damage": 55.0, "rate": 0.8, "salvo": 1, "reload": 0.0, "speed": 0.0, "range": 150.0,
		"falloff_start": 80.0, "falloff_min": 0.5, "spread": 0.0, "knockback": 8.0, "splash_damage": 0.0, "splash_radius": 0.0,
		"target_heat": 0.0, "ammo": -1, "growth": 2.86, "growth_full": 150.0, "size": 0.35, "trail": 0.0, "impact_radius": 2.0,
		"muzzle": 1.07, "charge": 0.15, "beam_time": 0.3, "slew": 180.0},
	"autocannon": {"name": "Autocannon", "mounts": ["side", "shoulder"], "weight": 7.0, "passive_heat": 0.3, "active_heat": 1.5,
		"note": "Slow heavy shells with a real kick.",
		"kind": "shell", "damage": 22.0, "rate": 2.5, "salvo": 1, "reload": 0.0, "speed": 70.0, "range": 220.0,
		"falloff_start": 120.0, "falloff_min": 0.6, "spread": 0.4, "knockback": 3.0, "splash_damage": 6.0, "splash_radius": 1.5,
		"target_heat": 0.0, "ammo": -1, "growth": 3.5, "growth_full": 120.0, "size": 0.6, "trail": 0.45, "impact_radius": 1.6,
		"muzzle": 1.46, "slew": 180.0},
	"gatling": {"name": "Rotary Gatling", "mounts": ["side"], "weight": 6.0, "passive_heat": 0.4, "active_heat": 0.45,
		"note": "Close-range hose; spins up, blooms.",
		"kind": "bullet", "damage": 6.0, "rate": 12.0, "salvo": 1, "reload": 0.0, "speed": 85.0, "range": 200.0,
		"falloff_start": 60.0, "falloff_min": 0.5, "spread": 1.2, "knockback": 1.1, "splash_damage": 0.0, "splash_radius": 0.0,
		"target_heat": 0.0, "ammo": -1, "growth": 3.5, "growth_full": 120.0, "size": 0.5, "trail": 0.2, "impact_radius": 1.1,
		"muzzle": 1.02, "spin_up": 0.6, "spin_hold": 1.0, "spread_max": 4.0, "bloom": 0.25, "bloom_recover": 3.0, "slew": 180.0},
	"swivel": {"name": "Swivel Boom", "mounts": ["side"], "weight": 4.0, "passive_heat": 0.3, "active_heat": 1.0,
		"note": "Off-axis twin slugs on a tracking boom.",
		"kind": "slug", "damage": 12.0, "rate": 4.0, "salvo": 1, "reload": 0.0, "speed": 75.0, "range": 160.0,
		"falloff_start": 80.0, "falloff_min": 0.5, "spread": 0.8, "knockback": 1.6, "splash_damage": 0.0, "splash_radius": 0.0,
		"target_heat": 0.0, "ammo": -1, "growth": 3.5, "growth_full": 120.0, "size": 0.5, "trail": 0.3, "impact_radius": 1.0,
		"muzzle": 1.25, "yaw_arc": 120.0, "pitch_down": 40.0, "pitch_up": 60.0, "slew": 240.0},
	"rockets": {"name": "Rocket Pod", "mounts": ["shoulder"], "weight": 6.0, "passive_heat": 0.2, "active_heat": 10.0,
		"note": "Salvo of dumb-fire rockets.",
		"kind": "rocket", "damage": 26.0, "rate": 10.0, "salvo": 6, "reload": 4.0, "speed": 45.0, "range": 250.0,
		"falloff_start": 250.0, "falloff_min": 1.0, "spread": 3.5, "knockback": 0.4, "splash_damage": 18.0, "splash_radius": 4.0,
		"target_heat": 0.0, "ammo": 36, "growth": 2.0, "growth_full": 120.0, "size": 0.9, "trail": 1.2, "impact_radius": 2.5,
		"muzzle": 0.46, "explosive": true, "wobble": 0.6, "prop_blast": 3.0, "slew": 120.0},
	"missiles": {"name": "Guided Missiles", "mounts": ["shoulder"], "weight": 7.0, "passive_heat": 0.4, "active_heat": 8.0,
		"note": "Guided: follows your crosshair while it flies.",
		"kind": "missile", "damage": 30.0, "rate": 3.33, "salvo": 3, "reload": 5.0, "speed": 35.0, "range": 350.0,
		"falloff_start": 350.0, "falloff_min": 1.0, "spread": 0.0, "knockback": 0.6, "splash_damage": 12.0, "splash_radius": 5.0,
		"target_heat": 0.0, "ammo": 18, "growth": 2.8, "growth_full": 120.0, "size": 1.0, "trail": 1.2, "impact_radius": 3.0,
		"muzzle": 0.46, "explosive": true, "speed_max": 55.0, "turn_rate": 120.0, "lifetime": 9.0, "designator_heat": 1.5, "slew": 120.0},
	"mortar": {"name": "Mortar", "mounts": ["back"], "weight": 9.0, "passive_heat": 0.4, "active_heat": 18.0,
		"note": "Indirect fire over buildings.",
		"kind": "arc", "damage": 80.0, "rate": 0.2857, "salvo": 1, "reload": 0.0, "speed": 0.0, "range": 250.0,
		"falloff_start": 250.0, "falloff_min": 1.0, "spread": 0.0, "knockback": 4.0, "splash_damage": 50.0, "splash_radius": 8.0,
		"target_heat": 0.0, "ammo": 6, "growth": 3.0, "growth_full": 120.0, "size": 0.9, "trail": 0.5, "impact_radius": 6.0,
		"muzzle": 1.3, "explosive": true, "min_range": 30.0, "flight_base": 2.0, "flight_per_100": 1.0, "scatter_max": 3.0,
		"splash_knockback": 4.0, "splash_lift": 3.0, "apex_min": 10.0, "apex_max": 28.0, "prop_blast": 8.0},
	"railgun": {"name": "Coil Railgun", "mounts": ["shoulder"], "weight": 14.0, "passive_heat": 1.0, "active_heat": 30.0,
		"note": "One big charged shot; pierces. 18 rounds.",
		"kind": "slug", "damage": 200.0, "rate": 0.25, "salvo": 1, "reload": 0.0, "speed": 200.0, "range": 400.0,
		"falloff_start": 400.0, "falloff_min": 1.0, "spread": 0.0, "knockback": 14.0, "splash_damage": 0.0, "splash_radius": 0.0,
		"target_heat": 0.0, "ammo": 18, "growth": 1.5, "growth_full": 120.0, "size": 1.0, "trail": 1.5, "impact_radius": 3.5,
		"muzzle": 2.05, "charge": 1.0, "pierce": 3, "pierce_loss": 0.25, "cancel_heat": 10.0, "charge_steps": 4, "slew": 90.0},
	# Flamer (W3.1, 2026-12-03: reach 45 -> 58 m, a concentrated jet): `size` is the jet's tongue width (m) and with range
	# and spread sizes BOTH the drawn Stream (FlamerFx) and the chunks' hit radius (FlameChunk.jet_radius / jet_edge).
	# growth / growth_full are not read by the flamer (kept neutral for WEAPON_STATS).
	"flamer": {"name": "Flamer", "mounts": ["side", "shoulder"], "weight": 3.0, "passive_heat": 1.0, "active_heat": 0.6,
		"note": "Short range; a focused jet that overheats the target.",
		"kind": "flame", "damage": 1.5, "rate": 10.0, "salvo": 1, "reload": 0.0, "speed": 45.0, "range": 58.0,
		"falloff_start": 58.0, "falloff_min": 1.0, "spread": 1.5, "knockback": 0.0, "splash_damage": 0.0, "splash_radius": 0.0,
		"target_heat": 2.2, "ammo": -1, "growth": 1.0, "growth_full": 58.0, "size": 1.2, "trail": 0.0, "impact_radius": 0.0,
		"muzzle": 0.85, "slew": 180.0},
	# Flak (weapons.md §3.10): a fast straight shell with a proximity fuse. Armed after arm_distance m, it bursts where its
	# path passes closest to a hit sphere within fuse_radius m of it (any target CombatWorld.spares doesn't spare), on any
	# contact, and at the end of its range. Direct damage only on an actual strike, on top of the splash. armor_mult: both
	# direct and splash damage x 0.35 on an armoured target (CombatTarget.armored; CombatWorld.armor_scaled).
	"flak": {"name": "Flak Cannon", "mounts": ["side", "shoulder"], "weight": 7.0, "passive_heat": 0.5, "active_heat": 2.2,
		"note": "Proximity-fused shells: bursts beside aircraft, on contact or at range.",
		"kind": "flak", "damage": 6.0, "rate": 1.5, "salvo": 1, "reload": 0.0, "speed": 140.0, "range": 220.0,
		"falloff_start": 220.0, "falloff_min": 1.0, "spread": 0.4, "knockback": 0.4, "splash_damage": 16.0, "splash_radius": 8.0,
		"target_heat": 0.0, "ammo": 160, "growth": 3.5, "growth_full": 120.0, "size": 0.6, "trail": 0.3, "impact_radius": 2.5,
		"muzzle": 1.46, "explosive": true, "fuse_radius": 6.0, "arm_distance": 12.0, "splash_knockback": 0.4, "prop_blast": 0.4,
		"slew": 180.0, "armor_mult": 0.35},
	# --- Back-mount EQUIPMENT (docs/design/back-equipment.md). Entries in this table so loadouts, the hello profile,
	# sanitize_loadout and loadout_stats carry them unchanged; NOT in WEAPON_ORDER (weapons_for / the hangar list weapons
	# only: offer EQUIPMENT_ORDER via equipment_for). `equipment`: "active" (the slot key activates it) or "passive".
	# Never fires on the trigger; no behaviour in WeaponRegistry; no mesh yet (MechParts gives an empty node).
	"repair_drone": {"name": "Repair Drone", "mounts": ["back"], "weight": 6.0, "passive_heat": 0.0, "active_heat": 15.0,
		"note": "Key 5 selects, click launches: circles you 60 s, repairs mechs within 30 m, docks; revives you if you go down. 2 per mission.",   # item_note: the real key
		"kind": "equipment", "equipment": "active", "ammo": -1, "muzzle": 0.0,
		"charges": 2, "life": 60.0, "hover": 6.0, "radius": 30.0, "heal_rate": 0.01, "follow": 0.4, "rise": 0.5,
		"orbit": 5.0, "orbit_period": 6.0, "dock": 1.5,
		"self_revive_time": 4.0},   # s of beam a self-revive takes (DownedRules.REVIVE_TIME today; RepairDrone scales its dt)
	"radiator": {"name": "Radiator Fins", "mounts": ["back"], "weight": 5.0, "passive_heat": 0.0, "active_heat": 0.0,
		"note": "Passive: +3 heat/s cooling.",
		"kind": "equipment", "equipment": "passive", "ammo": -1, "muzzle": 0.0, "cooling_bonus": 3.0},
	"ammo_bin": {"name": "Ammo Bin", "mounts": ["back"], "weight": 6.0, "passive_heat": 0.0, "active_heat": 0.0,
		"note": "Passive: +50% ammo on every limited-ammo weapon (whole salvos).",
		"kind": "equipment", "equipment": "passive", "ammo": -1, "muzzle": 0.0, "ammo_bonus": 0.5},
}
## Back-mount equipment the hangar offers (entries of WEAPONS with an `equipment` field), in display order.
const EQUIPMENT_ORDER := ["repair_drone", "radiator", "ammo_bin"]
## Weapons the hangar offers.
const WEAPON_ORDER := ["laser", "autocannon", "gatling", "swivel", "rockets", "missiles", "flamer", "mortar", "railgun", "flak"]
## Every stat a weapon entry carries (test_combat checks them all).
const WEAPON_STATS := ["name", "mounts", "weight", "passive_heat", "active_heat", "kind", "damage", "rate", "salvo", "reload",
	"speed", "range", "falloff_start", "falloff_min", "spread", "knockback", "splash_damage", "splash_radius", "target_heat", "ammo",
	"growth", "growth_full", "size", "trail", "impact_radius", "muzzle"]


static func head_name(id: String) -> String:
	return str((HEADS.get(id, {}) as Dictionary).get("name", id.capitalize()))


static func chassis(id: String) -> Dictionary:
	return CHASSIS.get(id, CHASSIS["strider"])


## A playable chassis' entry, or a draft's (DRAFT_CHASSIS); the Strider's for an unknown id. For the art (MechModel), the
## loadout helpers and the gameplay readers that take the chassis id of an already BUILT mech (MechModel.chassis_id /
## MechController.chassis_id only hold a draft id when the drafts gate let it through: the rack, the hit volumes, the HUD);
## a chassis id from settings or the wire goes through chassis(), which knows only the playable ones.
static func entry(id: String) -> Dictionary:
	return DRAFT_CHASSIS[id] if DRAFT_CHASSIS.has(id) else chassis(id)


## The display name of damage component `comp` on a chassis: the entry's `component_labels` (the Wasp's fans), else
## Torso / Pilot / Left leg / Right leg, else the hardpoint's label, else the id.
static func component_label(chassis_id: String, comp: String) -> String:
	var e := entry(chassis_id)
	var own: Dictionary = e.get("component_labels", {})
	if own.has(comp):
		return str(own[comp])
	var base := {"torso": "Torso", "head": "Pilot", "leg_l": "Left leg", "leg_r": "Right leg"}
	if base.has(comp):
		return str(base[comp])
	for hp: Dictionary in e["hardpoints"]:
		if str(hp["id"]) == comp:
			return str(hp.get("label", comp))
	return comp


## True for a hover chassis (entry "move" "hover": the Wasp).
static func is_hover(id: String) -> bool:
	return str(entry(id).get("move", "")) == "hover"


## The heaviest single item a chassis takes (INF = no limit: the Strider, the Bulwark).
static func max_item_weight(id: String) -> float:
	return float(entry(id).get("max_item_weight", INF))


## The chassis' movement block plus its heat_cap / cooling (the Strider's for an unknown id). `drafts`: a DRAFT_CHASSIS id
## gives its own block (the hover lab and tests), else the Strider's.
static func movement(id: String, drafts: bool = false) -> Dictionary:
	var c := entry(id) if drafts else chassis(id)
	var out: Dictionary = (c.get("movement", CHASSIS["strider"]["movement"]) as Dictionary).duplicate()
	out["heat_cap"] = float(c["heat_cap"])
	out["cooling"] = float(c["cooling"])
	return out


## The highest roof (m above the ground) bots plan to climb with chassis `id`; 0 = no limit (the Strider). A chassis with a
## limit is also planned without glides (BotRoutePlanner.fit_body). It replaced MechController.thrust_ceiling for the
## bots on 2026-11-25 (same 6 m for the Bulwark): the mech itself has no ceiling, its climb is limited by heat.
static func bot_hop_height(id: String) -> float:
	return float(chassis(id).get("bot_hop_height", 0.0))


static func weapon(id: String) -> Dictionary:
	return WEAPONS.get(id, {})


## Weapon ids that fit a mount, in display order.
static func weapons_for(mount: String) -> Array[String]:
	var out: Array[String] = []
	for id: String in WEAPON_ORDER:
		if mount in (WEAPONS[id]["mounts"] as Array):
			out.append(id)
	return out


## True for back-mount equipment (repair_drone, radiator, ammo_bin): never fires on the trigger.
static func is_equipment(id: String) -> bool:
	return WEAPONS.has(id) and (WEAPONS[id] as Dictionary).has("equipment")


## Equipment ids that fit a mount, in display order (the hangar lists weapons_for(mount) + equipment_for(mount)).
static func equipment_for(mount: String) -> Array[String]:
	var out: Array[String] = []
	for id: String in EQUIPMENT_ORDER:
		if mount in (WEAPONS[id]["mounts"] as Array):
			out.append(id)
	return out


## The slot key (1-based: the weapon rows' numbers, WeaponRack's slots) of hardpoint `hp_id` on a chassis: its place in
## the chassis' hardpoint list (the Strider's back is 5, the Bulwark's back_l 3 / back_r 4, the Wasp's chin 3); 0 if it has
## none.
static func slot_key(chassis_id: String, hp_id: String) -> int:
	var hps: Array = entry(chassis_id)["hardpoints"]
	for i in hps.size():
		if str(hps[i]["id"]) == hp_id:
			return i + 1
	return 0


## An item's catalog note with its key number for where it is mounted ("Key 5 selects" -> "Key 3 selects" on the
## Bulwark's left back). `key` 0 leaves the note as it is.
static func item_note(w: String, key: int = 0) -> String:
	var n := str(weapon(w).get("note", ""))
	return n.replace("Key 5", "Key %d" % key) if key > 0 else n


## The mount kinds a hardpoint accepts: its `mounts` list when it has one, else its single `mount`.
static func hardpoint_mounts(hp: Dictionary) -> Array:
	return hp.get("mounts", [hp["mount"]])


## True when weapon / equipment `w` fits hardpoint `hp` (one of its mount kinds is in the item's `mounts`, and it weighs no
## more than the hardpoint's `max_item_weight`, if it has one: the Wasp's "no heavy weapons").
static func fits(hp: Dictionary, w: String) -> bool:
	if not WEAPONS.has(w):
		return false
	if float(WEAPONS[w].get("weight", 0.0)) > float(hp.get("max_item_weight", INF)):
		return false
	for m: Variant in hardpoint_mounts(hp):
		if m in (WEAPONS[w]["mounts"] as Array):
			return true
	return false


## Everything a hardpoint takes, in display order: the weapons, then the equipment (weapons_for + equipment_for over its
## mount kinds, without repeats).
static func items_for(hp: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for id: String in WEAPON_ORDER + EQUIPMENT_ORDER:
		if fits(hp, id):
			out.append(id)
	return out


## A loadout made valid for a chassis: every hardpoint present, unknown or misfit weapons emptied. An empty saved
## loadout gets the chassis default. `drafts`: a DRAFT_CHASSIS id is itself (MechModel with show_drafts), else the Strider
## (gameplay: a draft is not playable). An item over the chassis' max_item_weight is emptied too.
static func sanitize_loadout(chassis_id: String, loadout: Dictionary, drafts: bool = false) -> Dictionary:
	var c := entry(chassis_id) if drafts else chassis(chassis_id)
	var src: Dictionary = loadout if not loadout.is_empty() else c["default_loadout"]
	var heavy := float(c.get("max_item_weight", INF))
	var out := {}
	for hp: Dictionary in c["hardpoints"]:
		var w := str(src.get(hp["id"], ""))
		var ok := w != "" and fits(hp, w) and float(WEAPONS[w].get("weight", 0.0)) <= heavy
		out[hp["id"]] = w if ok else ""
	return out


## Totals for the hangar's readout: weapon weight, passive heat/s, the hottest single use, the chassis limits, and the
## equipment's cooling_bonus (heat/s, the radiator; `cooling` stays the chassis value, FrontEnd.hangar_stats adds it).
static func loadout_stats(chassis_id: String, loadout: Dictionary) -> Dictionary:
	var c := chassis(chassis_id)
	var weight := 0.0
	var passive := 0.0
	var peak := 0.0
	var count := 0
	var bonus := 0.0
	for w: Variant in loadout.values():
		var d := weapon(str(w))
		if d.is_empty():
			continue
		count += 1
		weight += float(d["weight"])
		passive += float(d["passive_heat"])
		peak = maxf(peak, float(d["active_heat"]))
		bonus += float(d.get("cooling_bonus", 0.0))
	return {"weapons": count, "weight": weight, "max_weight": float(c["max_weight"]), "overweight": weight > float(c["max_weight"]),
		"passive_heat": passive, "cooling": float(c["cooling"]), "net_cooling": float(c["cooling"]) - passive,
		"peak_heat": peak, "heat_cap": float(c["heat_cap"]), "cooling_bonus": bonus}
