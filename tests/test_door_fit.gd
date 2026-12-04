extends TestCase
## BULKHEAD DOORS FIT THE 40 m SPINE (R2.11a, docs/design/city-spine.md "As built: bulkhead doors"; plan data only). On
## the real section plan (spine ramp_a 10 | avenue 14 | rail 6 | ramp_b 10) of seeds 1..30, on deck 0's two arc-end walls
## (road door + tram door 1.7 m apart) and the exit deck's: for every road door (MissionWorld.door_fit, plan_bay_span,
## MissionGateDoor.leaf_pose):
## - open, both leaves stand wholly beside the clear opening (inside the wall);
## - the leaves' pocket (open leaves) never crosses another gate's opening or a tram tunnel with its plates;
## - its bunker frame stops at the middle between two openings that would overlap (reach), and the sign pier, if any,
##   stands on a side with room;
## - its staging bay (interior + PLATE) stays clear of every tram tunnel (with its plates) and of the deck's corners and is
##   at least BAY_MIN_W wide (20 m clear after MARGIN); the exit bay holds four Bulwark (r 3.6) stand points
##   (MissionWorld.grid_layout); the ENTRY bay (R2.31, _entry) is ENTRY_BAY_W x ENTRY_BAY_DEPTH, clear of the tunnel,
##   the other bays and the air doors, and holds the 2..4 slots of slot_layout (entry_points);
## - the wall's gates: one road door per spine end, a tram door in both deck-0 arc-end walls, none doubled.

const SEEDS := 30

var doors := 0
var merged := 0
var deepest := 0.0
var air_over_entry := 0


func setup() -> void:
	for seed_ in range(1, SEEDS + 1):
		var sec := SectionPlan.make({"seed": seed_})
		var exit_k := sec.deck_count - 1
		var ks := [0] if exit_k == 0 else [0, exit_k]
		for k: int in ks:
			_deck(seed_, sec, k)
	print("[door_fit] %d road doors checked, %d beside a tram door; deepest entry slot %.2f m behind the door (widest shell); %d air doors stand over an entry bay's widened part" % [doors, merged, deepest, air_over_entry])
	check(doors > 60, "enough road doors (%d)" % doors)
	check(merged >= SEEDS, "every deck 0 entry door (and every s1 spine door not collapsed) stands beside its tram door (%d)" % merged)
	finish()


func _deck(seed_: int, sec: SectionPlan, k: int) -> void:
	var plan := CityPlan.for_deck(sec, k)
	var e := plan.extent
	for w: Dictionary in plan.boundary():
		var side := int(w["side"])
		if side < 2:
			continue
		var tag := "seed %d deck %d side %d" % [seed_, k, side]
		var gates: Array = w["gates"]
		var trams := gates.filter(func(g: Dictionary) -> bool: return str(g["kind"]) == "tram_door")
		eq(trams.size(), 1 if k == 0 else 0, "%s: %s tram door in this arc-end wall" % [tag, "one" if k == 0 else "no"])
		var spine_x := sec.lane_x("avenue")
		var on_avenue := gates.filter(func(g: Dictionary) -> bool:
			var m := (float(g["a"]) + float(g["b"])) * 0.5
			return str(g["kind"]) != "tram_door" and m > spine_x.x and m < spine_x.y)
		eq(on_avenue.size(), 1, "%s: exactly one road door on the spine's main road" % tag)
		for g: Dictionary in gates:
			if str(g["kind"]) != "blast_door":
				continue
			doors += 1
			_door(tag, plan, w, g, trams, e)


func _door(tag: String, plan: CityPlan, w: Dictionary, g: Dictionary, trams: Array, e: Rect2) -> void:
	var mid := (float(g["a"]) + float(g["b"])) * 0.5
	var ch := CityWalls.clear_half(g)
	var sx := MissionWorld._u_to_x(int(w["side"]))
	var fit := MissionWorld.door_fit(w, g)
	var door := MissionGateDoor.new()
	door.half = ch
	door.slide = int(fit["slide"])
	var tag2 := "%s door at %.1f (slide %d, pier %d)" % [tag, mid, door.slide, int(fit["pier"])]
	# Open leaves in wall u (each leaf `half` wide, centred on its pose's x in frame X).
	var leaves: Array[Vector2] = []
	for lp: Array in door.leaf_pose(1.0):
		var xc := float(lp[0])
		var u0 := mid + sx * (xc - ch * 0.5)
		var u1 := mid + sx * (xc + ch * 0.5)
		leaves.append(Vector2(minf(u0, u1), maxf(u0, u1)))
	for lv in leaves:
		check(lv.y <= mid - ch + 1e-3 or lv.x >= mid + ch - 1e-3, "%s: an open leaf (%.2f..%.2f) is clear of the opening (%.2f..%.2f)" % [
				tag2, lv.x, lv.y, mid - ch, mid + ch])
	var near_tram := false
	for g2: Dictionary in w["gates"]:
		if is_equal_approx(float(g2["a"]), float(g["a"])):
			continue
		var tram := str(g2["kind"]) == "tram_door"
		var pad := CityWalls.TUNNEL_PLATE if tram else 0.0
		var o := Vector2(float(g2["a"]) - pad, float(g2["b"]) + pad)
		for lv in leaves:
			check(lv.y <= o.x + 1e-3 or lv.x >= o.y - 1e-3, "%s: an open leaf (%.2f..%.2f) stays out of the %s at %.2f..%.2f" % [
					tag2, lv.x, lv.y, "tram tunnel" if tram else "next opening", o.x, o.y])
		if tram and absf((float(g2["a"]) + float(g2["b"])) * 0.5 - mid) < 20.0:
			near_tram = true
	if near_tram:
		merged += 1
		check(int(fit["slide"]) != 0, "%s: beside the tram door both leaves slide to the free side" % tag2)
		check(min(float(fit["reach_lo"]), float(fit["reach_hi"])) < INF, "%s: its frame and the tram door's meet as one pier" % tag2)
	# The staging bay (only a road door with a bay: every blast_door on an arc-end wall).
	var sp := MissionWorld.plan_bay_span(plan, w, g)
	var plate := MissionGateDoor.PLATE
	var b0 := mid + sp.x - plate          # plan_bay_span is in wall u, relative to mid-gate
	var b1 := mid + sp.y + plate
	check(sp.y - sp.x >= MissionGateDoor.BAY_MIN_W - 1e-3, "%s: the bay is %.2f m wide inside (>= %.0f)" % [tag2, sp.y - sp.x, MissionGateDoor.BAY_MIN_W])
	check(b0 >= e.position.x + 2.0 - 1e-3 and b1 <= e.end.x - 2.0 + 1e-3, "%s: the bay (%.2f..%.2f) stays 2 m inside the deck (%.2f..%.2f)" % [
			tag2, b0, b1, e.position.x, e.end.x])
	for t: Dictionary in trams:
		var o := Vector2(float(t["a"]) - CityWalls.TUNNEL_PLATE, float(t["b"]) + CityWalls.TUNNEL_PLATE)
		check(b1 <= o.x + 1e-3 or b0 >= o.y - 1e-3, "%s: the bay with its plates (%.2f..%.2f) misses the tram tunnel (%.2f..%.2f)" % [
				tag2, b0, b1, o.x, o.y])
	var role := str(g.get("role", ""))
	if role == "entry":
		_entry(tag2, plan, w, g, sp, trams, e, sx, ch)
	elif role == "exit":
		# The exit bay's four stand points (MissionWorld.grid_layout, facing in): shells inside the bay, apart.
		var xs := MissionWorld.plan_entry_span(plan, w, g)      # the bay as built (a tunnel side moved out, W1.6)
		_cargo_side(tag2 + " exit", w, g, xs, sp, ch)
		var lay := MissionWorld.grid_layout(xs.x if sx > 0.0 else -xs.y, xs.y if sx > 0.0 else -xs.x, ch, ch + CityWalls.reveal(g), 4)
		_fits(tag2 + " exit", lay, (xs.x if sx > 0.0 else -xs.y), (xs.y if sx > 0.0 else -xs.x), MissionGateDoor.BAY_DEPTH, ch + CityWalls.reveal(g), false)
	# W1.6: every road door keeps 0.5 m jambs in its gate (13.0 m clear in a 14 m gate, 11.0 in a 12 m perimeter one), and
	# its bay reaches past both jamb lines (a tunnel-squeezed side on the tunnel's plate).
	var gw := float(g["b"]) - float(g["a"])
	near(2.0 * ch, gw - 2.0 * CityWalls.CARGO_REVEAL, 1e-3, "%s: %.1f m clear in its %.1f m gate (W1.6)" % [tag2, 2.0 * ch, gw])
	check(2.0 * ch >= (13.0 if gw >= 14.0 - 1e-3 else 11.0) - 1e-3, "%s: %.1f m clear (>= 13 in a 14 m gate, >= 11 in a 12 m one)" % [tag2, 2.0 * ch])
	if role != "exit":
		_cargo_side(tag2, w, g, MissionWorld.plan_entry_span(plan, w, g), sp, ch)
	door.free()


## W1.6: the cargo door's bay (`es`, as built) reaches at least the door's jamb line on both sides (a crew mech in the bay
## sees and passes the full clear opening); a side a tram tunnel squeezed in the standard span (`std`) moved out to the
## tunnel's side plate, any other side kept.
func _cargo_side(tag: String, w: Dictionary, g: Dictionary, es: Vector2, std: Vector2, ch: float) -> void:
	check(es.x <= -ch + 1e-3 and es.y >= ch - 1e-3, "%s: the bay (%.2f..%.2f from mid-door) reaches past the jamb lines (+-%.2f)" % [tag, es.x, es.y, ch])
	var mid := (float(g["a"]) + float(g["b"])) * 0.5
	for t: Dictionary in w["gates"]:
		if str(t["kind"]) != "tram_door":
			continue
		var t0 := float(t["a"]) - CityWalls.TUNNEL_PLATE - mid
		var t1 := float(t["b"]) + CityWalls.TUNNEL_PLATE - mid
		if t0 >= 0.0 and std.y < ch:
			near(es.y, t0, 1e-3, "%s: the tunnel-side wall stands on the tunnel's side plate" % tag)
		elif t1 <= 0.0 and std.x > -ch:
			near(es.x, t1, 1e-3, "%s: the tunnel-side wall stands on the tunnel's side plate" % tag)


## The ENTRY bay (R2.31): plan_entry_span is ENTRY_BAY_W wide, the standard span's tram-side wall kept, 2 m inside the
## deck, clear of the tram tunnel and of every other gate's standard bay (+ plates), and every air door of the wall (at its
## sill height) stays 1 m clear of its footprint or, over its widened part, above all its plates; its depth is ENTRY_BAY_DEPTH; its slots for 2,
## 3 and 4 mechs (slot_layout: entry_points) stand inside the bay with their shells apart (_fits), at most 25 m behind the door, facing
## at most SLOT_TURN off straight out (test_bay_walkout finds and sweeps every way out in the real world).
func _entry(tag: String, plan: CityPlan, w: Dictionary, g: Dictionary, sp: Vector2, trams: Array, e: Rect2, sx: float, ch: float) -> void:
	var mid := (float(g["a"]) + float(g["b"])) * 0.5
	var plate := MissionGateDoor.PLATE
	var es := MissionWorld.plan_entry_span(plan, w, g)
	var wide := MissionWorld._entry_widen(plan, w, g)
	near(wide.y - wide.x, MissionWorld.ENTRY_BAY_W, 0.01, "%s: the entry bay is %.2f m wide inside before the tunnel side (R2.31)" % [tag, wide.y - wide.x])
	check(is_equal_approx(wide.x, sp.x) or is_equal_approx(wide.y, sp.y), "%s: the entry bay keeps the standard bay's tram-side wall (%s vs %s)" % [tag, wide, sp])
	eq(MissionWorld.plan_bay_depth(g), MissionWorld.ENTRY_BAY_DEPTH, "%s: the entry bay is ENTRY_BAY_DEPTH deep" % tag)
	_cargo_side(tag, w, g, es, wide, ch)
	var b0 := mid + es.x - plate
	var b1 := mid + es.y + plate
	check(b0 >= e.position.x + 2.0 - 1e-3 and b1 <= e.end.x - 2.0 + 1e-3, "%s: the entry bay (%.2f..%.2f) stays 2 m inside the deck" % [tag, b0, b1])
	for t: Dictionary in trams:
		# W1.6: the bay's own plate stands on the tunnel's side plate (the same box); its interior stays out of both.
		var o := Vector2(float(t["a"]) - CityWalls.TUNNEL_PLATE, float(t["b"]) + CityWalls.TUNNEL_PLATE)
		check(mid + es.y <= o.x + 1e-3 or mid + es.x >= o.y - 1e-3, "%s: the entry bay's interior (%.2f..%.2f) misses the tram tunnel with its plates (%.2f..%.2f)" % [tag, mid + es.x, mid + es.y, o.x, o.y])
		check(b1 <= float(t["a"]) + 1e-3 or b0 >= float(t["b"]) - 1e-3, "%s: the entry bay's plates (%.2f..%.2f) stay out of the tram tunnel (%.2f..%.2f)" % [tag, b0, b1, float(t["a"]), float(t["b"])])
	for g2: Dictionary in w["gates"]:
		if is_equal_approx(float(g2["a"]), float(g["a"])) or str(g2["kind"]) != "blast_door":
			continue
		var m2 := (float(g2["a"]) + float(g2["b"])) * 0.5
		var s2 := MissionWorld.plan_bay_span(plan, w, g2)
		check(b1 + 0.5 <= m2 + s2.x - plate + 1e-3 or b0 - 0.5 >= m2 + s2.y + plate - 1e-3, "%s: the entry bay keeps 0.5 m off the gate at %.1f's bay" % [tag, m2])
	for ad: Dictionary in MissionAirDoors.doors(plan):
		if int(ad["side"]) != int(w["side"]):
			continue
		var c := float(ad["c"])
		var hw := MissionAirDoors.half()
		if c + hw + 1.0 <= b0 or c - hw - 1.0 >= b1:
			continue
		# Over the entry bay's widened part (the air door rule reads the standard span): its recess's floor plate stands
		# above every plate of the bay (roof 18 m + PLATE, sides and back to + 0.5 m more), the two rooms 1.8 m apart.
		air_over_entry += 1
		var bay_top := MissionGateDoor.BAY_H + MissionGateDoor.PLATE + 0.5
		check(MissionAirDoors.SILL - MissionGateDoor.PLATE >= bay_top, "%s: the air door at %.1f over the entry bay (%.2f..%.2f): its floor plate (%.1f m) above the bay's plates (%.1f m)" % [
				tag, c, b0, b1, MissionAirDoors.SILL - MissionGateDoor.PLATE, bay_top])
	var ix0 := es.x if sx > 0.0 else -es.y
	var ix1 := es.y if sx > 0.0 else -es.x
	for n in range(2, 5):
		var lay := MissionWorld.slot_layout(ix0, ix1, ch, ch + CityWalls.reveal(g), n, MissionWorld.ENTRY_BAY_DEPTH)
		eq(lay.size(), n, "%s: %d entry slots" % [tag, n])
		var want := MissionWorld.entry_points(ix0, ix1, MissionWorld.ENTRY_BAY_DEPTH, n)
		if check(want.size() == n, "%s: crew %d has its entry points (the bay fits them)" % [tag, n]):
			near(float(lay[n - 1]["depth"]), (want[n - 1] as Vector2).y, 0.01, "%s: crew %d stands in entry_points (not the grid fallback)" % [tag, n])
		_fits("%s entry crew %d" % [tag, n], lay, ix0, ix1, MissionWorld.ENTRY_BAY_DEPTH, ch + CityWalls.reveal(g), true)
		for sl: Dictionary in lay:
			var turn := 0.0 if is_nan(float(sl["aim"])) else absf(atan2(float(sl["aim"]) - float(sl["x"]), float(sl["depth"])))
			check(turn <= MissionWorld.SLOT_TURN + 1e-3, "%s entry crew %d: slot (%.2f, %.2f) faces at most SLOT_TURN off straight out" % [tag, n, float(sl["x"]), float(sl["depth"])])
			check(float(sl["depth"]) <= 25.0 + 1e-3, "%s entry crew %d: slot (%.2f, %.2f) at most 25 m behind the door" % [tag, n, float(sl["x"]), float(sl["depth"])])
			deepest = maxf(deepest, float(sl["depth"]))


## Slots of `lay` (facing out, or in) stand inside the bay ix0..ix1 x `depth` behind a throat of half `w_out`: the widest
## crew shell (MissionWorld.slot_quad: CrewBody.widest_box at the slot's heading) SLOT_CLEAR off the walls
## (MissionWorld.shell_in_bay), every two shells SHELL_GAP apart (MissionWorld.quad_gap).
func _fits(tag: String, lay: Array, ix0: float, ix1: float, depth: float, w_out: float, facing_out: bool) -> void:
	for a in lay.size():
		var sl: Dictionary = lay[a]
		var qa := MissionWorld.slot_quad(sl, facing_out)
		check(MissionWorld.shell_in_bay(qa, ix0, ix1, w_out, depth), "%s: slot %d at (%.2f, %.2f): its shell stands inside the bay %.2f..%.2f x %.1f" % [
				tag, a, float(sl["x"]), float(sl["depth"]), ix0, ix1, depth])
		for b in a:
			var gap := MissionWorld.quad_gap(qa, MissionWorld.slot_quad(lay[b], facing_out))
			check(gap >= MissionWorld.SHELL_GAP - 1e-3, "%s: slots %d / %d's shells are %.2f m apart" % [tag, a, b, gap])
