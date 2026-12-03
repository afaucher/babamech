extends TestCase
## PROBE (not in -TestAll): which decks may carry downtown arcades at a crew clearance of 9.5 vs 13 m (CityPlan
## arcade_ok: the gallery's clear height h1 - FLOOR_H), and how many arcades the plans have now (sections 1-40 x 2/3/5).
## Run: .\test_runner.ps1 -TestName arcade_probe

const TEST_TIMEOUT := 900


func setup() -> void:
	timeout_sec = 900.0
	var decks := 0
	var zones := 0
	var ok95 := 0
	var ok13 := 0
	var arcades := 0
	var clears := {}
	for seed_ in range(1, 41):
		for nd: int in [2, 3, 5]:
			var sec := SectionPlan.make({"seed": seed_, "decks": nd})
			for k in sec.deck_count:
				var plan := CityPlan.for_deck(sec, k)
				decks += 1
				var h0 := float(plan.band_floors(0)) * CityPlan.FLOOR_H
				var h1 := float(plan.band_floors(1)) * CityPlan.FLOOR_H
				var high := h1 > h0 + 0.1 and h1 <= plan.stand_limit() + 0.01
				var has_dt := false
				for b: Dictionary in plan.buildings:
					if str(b["style"]) == "tower":
						has_dt = true
					if str(b.get("base", "")) == "arcade":
						arcades += 1
				if not has_dt:
					continue
				zones += 1
				var key := "%.2f" % (h1 - CityPlan.FLOOR_H)
				clears[key] = int(clears.get(key, 0)) + 1
				if high and h1 - CityPlan.FLOOR_H >= 9.5:
					ok95 += 1
				if high and h1 - CityPlan.FLOOR_H >= 13.0:
					ok13 += 1
	print("[arcade] %d decks, %d with a downtown zone; arcade_ok at 9.5: %d, at 13: %d; arcades in the plans now (BRIDGE_CLEAR %.1f): %d; gallery clear heights: %s" % [
			decks, zones, ok95, ok13, CityPlan.BRIDGE_CLEAR, arcades, str(clears)])
	finish()
