class_name CrewBody
extends RefCounted
## THE WIDEST CREW MECH, for anything the world lays out for the crew (spawn slots, bay and lift-car slots, the fit and
## reach floods, depot stand spots, seats): one read of MechCatalog's movement collider over every playable chassis
## (MechCatalog.CHASSIS_ORDER), so the spacing follows the shell when the art changes. Never copy these numbers.
## Which one to use:
##   - widest_half_width(): MechCatalog.body_box's half-width (x), the widest chassis (the Bulwark). A mech walking STRAIGHT
##     through a passage sweeps 2 x this: corridor and gap widths, the fit / reach floods' disc, two mechs abreast.
##   - widest_reach(): MechCatalog.body_reach, the widest chassis. The room a mech sweeps TURNING ON THE SPOT (lean, sway,
##     bank included): a disc round a slot it may spin in.
##   - widest_box(): the union of every chassis' MechCatalog.body_box (feet = 0, -Z forward): the worst-case footprint of
##     a mech whatever its chassis (front from the Strider, back and width from the Bulwark): shell-to-shell spacing of
##     slots whose heading is known (rows in line, side by side, an idle mech as an obstacle).
## Static, cached (the first call builds MechFit's off-tree models once per chassis, ~1 s for all three); the same on
## every machine (derived from the shipped art, rounded up to SNAP so a float wobble cannot move a layout).

const SNAP := 0.01               ## m: the values are rounded UP to this (plan data must agree on every machine)

static var _cache: Dictionary = {}


## The widest playable chassis' half-width (m): max over chassis of MechCatalog.body_box(id)'s |x| extent.
static func widest_half_width() -> float:
	if not _cache.has("hw"):
		var hw := 0.0
		for id: String in MechCatalog.CHASSIS_ORDER:
			var b := MechCatalog.body_box(id)
			hw = maxf(hw, maxf(-b.position.x, b.end.x))
		_cache["hw"] = _up(hw)
	return float(_cache["hw"])


## The widest playable chassis' turning reach (m): max over chassis of MechCatalog.body_reach(id).
static func widest_reach() -> float:
	if not _cache.has("reach"):
		var r := 0.0
		for id: String in MechCatalog.CHASSIS_ORDER:
			r = maxf(r, MechCatalog.body_reach(id))
		_cache["reach"] = _up(r)
	return float(_cache["reach"])


## The union of every playable chassis' MechCatalog.body_box (feet = 0, +Y up, -Z forward: position.z is the front),
## each face rounded outward to SNAP.
static func widest_box() -> AABB:
	if not _cache.has("box"):
		var box: Variant = null
		for id: String in MechCatalog.CHASSIS_ORDER:
			var b := MechCatalog.body_box(id)
			box = b if box == null else (box as AABB).merge(b)
		var u := box as AABB
		var lo := Vector3(-_up(-u.position.x), -_up(-u.position.y), -_up(-u.position.z))
		var hi := Vector3(_up(u.end.x), _up(u.end.y), _up(u.end.z))
		_cache["box"] = AABB(lo, hi - lo)
	return _cache["box"]


## The widest box's reach in front of the feet (m, along -Z: the Strider's nose) and behind them (m, along +Z).
static func widest_front() -> float:
	return -widest_box().position.z


static func widest_back() -> float:
	return widest_box().end.z


static func _up(v: float) -> float:
	return ceilf(v / SNAP - 1e-6) * SNAP
