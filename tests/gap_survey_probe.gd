extends TestCase
## PROBE (not in -TestAll): the building-gap distribution of R2.30c (docs/design/collision-survey.md "Layout"). Section
## seeds 1-100 (default stack, every deck) and stand-alone districts 1-20: every facing gap between two buildings whose
## width reaches below 7.5 m (GapCheck), binned, with the cause in CityPlan. Run: .\test_runner.ps1 -TestName gap_survey_probe
## Environment BABAMECH_GAP_SEEDS=n limits the section seeds (default 100); BABAMECH_GAP_OFF=1 plans without the gap rule
## (CityPlan param gap_close 0: the layout before R2.30c).

const TEST_TIMEOUT := 900

var bins := {}        ## cause -> {"3-5": n, "5-7.5": n, "<3 top": n}
var examples := {}
var crossing := 0
var plan_ms := 0.0
var plans := 0
var footpaths := 0
var band_pairs := 0
var ctx_pairs := 0
var band_ground := 0


func setup() -> void:
	timeout_sec = 900.0
	var n := 100
	if OS.get_environment("BABAMECH_GAP_SEEDS") != "":
		n = int(OS.get_environment("BABAMECH_GAP_SEEDS"))
	var ov := {"gap_close": 0.0} if OS.get_environment("BABAMECH_GAP_OFF") == "1" else {}
	var band_total := 0
	var ctx_total := 0
	var hist := {}
	for seed_ in range(1, n + 1):
		var sec := SectionPlan.make({"seed": seed_})
		for k in sec.deck_count:
			var t0 := Time.get_ticks_usec()
			var plan := CityPlan.for_deck(sec, k, ov)
			plan_ms += float(Time.get_ticks_usec() - t0) / 1000.0
			plans += 1
			footpaths += plan.footpaths.size()
			var r := _plan(plan, "sec %d deck %d" % [seed_, k], hist)
			band_total += r.x
			ctx_total += r.y
	for seed_ in range(1, 21):
		var plan := CityPlan.make({"seed": seed_, "gap_close": ov.get("gap_close", 1.0)})
		var r := _plan(plan, "district %d" % seed_, hist)
		band_total += r.x
		ctx_total += r.y
	print("[gaps] in band [3, 5): %d   context [5, 7.5): %d   walls crossing: %d   footpaths: %d   section plan mean %.1f ms" % [band_total, ctx_total, crossing, footpaths, plan_ms / maxf(plans, 1.0)])
	print("[gaps] building pairs: in band %d (tier pairs at ground %d), context %d" % [band_pairs, band_ground, ctx_pairs])
	var keys := bins.keys()
	keys.sort()
	for c: String in keys:
		print("[gaps] %-40s %s" % [c, str(bins[c])])
		for e: String in (examples[c] as Array):
			print("[gaps]      e.g. %s" % e)
	var hk := hist.keys()
	hk.sort()
	for h: float in hk:
		print("[gaps] w_hi %.1f: %d" % [h, hist[h]])
	finish()


func _plan(plan: CityPlan, label: String, hist: Dictionary) -> Vector2i:
	var nb := 0
	var nc := 0
	var pb := {}
	var pc := {}
	for g: Dictionary in GapCheck.gaps(plan, GapCheck.CONTEXT_HI):
		var bin := ""
		if GapCheck.in_band(g):
			bin = "3-5"
			nb += 1
			pb[Vector2i(int(g["a"]), int(g["b"]))] = true
			if g["ground"]:
				band_ground += 1
		elif float(g["w_hi"]) >= GapCheck.BAND_HI:
			bin = "5-7.5"
			nc += 1
			pc[Vector2i(int(g["a"]), int(g["b"]))] = true
		else:
			if float(g["w_hi"]) < 0.0:
				crossing += 1
				if crossing <= 5:
					print("[gaps] walls cross: %s: %s" % [label, GapCheck.describe(plan, g)])
			continue      # entirely under 3 m: a crack / footpath
		var key := snappedf(float(g["w_hi"]), 0.5)
		hist[key] = int(hist.get(key, 0)) + 1
		var c := _cause(plan, g)
		if not bins.has(c):
			bins[c] = {"3-5": 0, "5-7.5": 0}
			examples[c] = []
		bins[c][bin] += 1
		if bin == "3-5" and (examples[c] as Array).size() < 3:
			(examples[c] as Array).append("%s: %s" % [label, GapCheck.describe(plan, g)])
	band_pairs += pb.size()
	ctx_pairs += pc.size()
	return Vector2i(nb, nc)


## How gap g arises in the plan: the two lots' gap along its axis and what made it.
func _cause(plan: CityPlan, g: Dictionary) -> String:
	var ba: Dictionary = plan.buildings[int(g["a"])]
	var bb: Dictionary = plan.buildings[int(g["b"])]
	var la: Rect2 = plan.lots[ba["lot"]]["rect"]
	var lb: Rect2 = plan.lots[bb["lot"]]["rect"]
	var ax := int(g["axis"])
	var lot_gap := maxf(lb.position[ax] - la.end[ax], la.position[ax] - lb.end[ax])
	var tag := ""
	if ba["style"] == "tower" or bb["style"] == "tower":
		tag = "downtown"
	elif int(g["ta"]) < 0 or int(g["tb"]) < 0:
		tag = "core"
	elif not g["ground"] or int(g["ta"]) > 0 or int(g["tb"]) > 0:
		tag = "upper tier (%s/%s)" % [g["ka"] if g["ka"] != "" else ba["style"], g["kb"] if g["kb"] != "" else bb["style"]]
	elif plan.lots[ba["lot"]]["block"] != plan.lots[bb["lot"]]["block"]:
		tag = "other block"
	elif absf(lot_gap) < 0.05:
		tag = "row: lots touch (setback + lean)"
	elif absf(lot_gap - 3.0) < 0.05:
		tag = "lot gap 3.0 (%s)" % ("carve, pillar" if ba["pillar"] or bb["pillar"] else "split")
	elif absf(lot_gap - 4.5) < 0.05 or absf(lot_gap - 6.0) < 0.05:
		tag = "lot gap %.1f (split)" % lot_gap
	elif absf(lot_gap - plan.alley_band()) < 0.05:
		tag = "alley"
	else:
		tag = "lot gap %.1f" % lot_gap
	return "%s %s" % [tag, "x" if ax == 0 else "s"]
