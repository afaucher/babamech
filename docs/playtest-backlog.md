# Next milestone backlog

Feedback the user has given but said **not to start yet**, plus the independent code audit. When the user says go,
route each item to its owner and move it out of here. Newest batch first.

## 2026-11-28, Wasp playtest 1 (seed 72245, solo, ended on deck 2 at about 13 min): ROUTED 2026-11-28
Routed when the user said "Let's do the rest of the wasp playtest feedback":
- Mech: W1.1, W1.2, W1.5 (camera side), W1.6a (mech colliders), Wasp visuals review.
- Environment: W1.5 (slab colliders), W1.6 / W1.6a (one larger cargo entry and exit door, every door fits every chassis).
- Missions: W1.8 (follow-up waits for the door to shut; approved), W1.7, review of the 8 m zone rule.
- Engine: W1.9.
- W1.3 / W1.4 logging: approved and being built by Engine and Missions.
On 2026-11-28 the user said: "resume the work we paused, keeping the new feedback for the next milestone."
The user: "Generally it worked pretty well. The biggest issue was with the camera and the ceiling and the floatiness
sometimes fights you." The round's godot.log was rotated away by test runs, so only the net notes timeline survives.
- **W1.1 Height hold follows the terrain (Mech).** With no climb input, `_step_hover` holds its height above the surface
  under it, with a 1.2 s look-ahead (`mech_controller.gd` header, line 41). Flying over a building at a 6 m hold climbs
  over the roof and on into the slab, and it sinks back after: the floatiness. Proposal: hold the height relative to the
  deck floor, and let an obstacle only push the Wasp to `hover_height` clearance over it, dropping back after.
- **W1.2 Ceiling margin and camera (Mech, camera).** The hold stops 0.5 m under the slab (`HEAD_MARGIN`), but the chase
  pivot is about 6 m above the feet, so the boom hits the ceiling and snaps in. Proposal: keep enough headroom for the
  camera (pivot plus a margin), and near a ceiling ease the boom in and flatten the pitch instead of snapping.
- **W1.3 Played rounds keep their own log (Engine).** godot.log keeps only 5 files, and test runs push out the user's
  round. Write each played mission's log, flow and combat lines to its own file that tests don't rotate.
- **W1.4 Check from the timeline (Missions).** Wave gaps of 66 s, 76 s and 107 s against the 45 s quiet cap, which
  counts from order to contact, so leftover enemies may explain them. Three `air` drop-ship waves log 0 units: confirm
  it's only how they're logged.
- **W1.5 Camera goes through the ceiling (camera, city).** The user: "I think our colliders don't cover all the ceiling,
  so you wind up penetrating." Audit the deck slab's underside for collision gaps (city/stack slab colliders against the
  visible mesh: openings, seams, lit panels, beams), and check that the chase camera's ray and shape cast use the mask
  the slab is on. Fix the colliders so the camera can't see through the ceiling anywhere a mech can reach.
  This isn't Wasp-only: it also happens when a walker thrusts up to the ceiling, and the Wasp just gets there more
  often. So it's a general camera and collider bug, not part of the Wasp work.
- **W1.6 The entry door is too small for the Wasp (Missions, Mech).** The user: "The door you spawn through, the drone
  fit through only by passing its head through the wall (collider mismatch). We might need one larger cargo door for
  the entrance and exit." Check the door's collider against its visible frame, and the Wasp's hull against the opening.
  Proposal to decide: one larger cargo door for the entry and exit bays (the road doors are 12.8×9 m today).
- **W1.6a No ducking: doors big enough for every mech (user, 2026-11-28).** "No ducking needed, we just need a large
  enough door for all the mechs to walk in." Drop the auto-duck idea. Every door a crew mech must pass through (entry
  and exit, road doors, bays, lift cars) fits every chassis at its flying or walking height with margin. Also audit
  the mechs' colliders against their visible bodies (Wasp hull and head, Bulwark, Strider), so the opening a mech
  needs is what it looks like it needs.
- **W1.7 Wave bay doors open before the enemies spawn (Missions).** The user: "Sometimes the doors opened before the
  enemies spawned so they still pop in." Units must exist behind the closed door before it starts to open. Check the
  timing between the door opening and the squad spawning.
- **W1.8 A second wave appeared in an open bay (Missions).** The user: "One time it looked like a second round of
  enemies spawned in the bay while the door was still [open]." Units must never spawn in a bay the player can see into.
  The timeline shows the same gate reused within about 10 s (d0_gate_s0_2 at 45.7 s and again at 55.8 s, d1_shaft_3
  at 302 s and 313 s), which is a likely cause.
- **W1.9 Weapon specs show only while choosing (Engine, hangar).** The user: "ideally we don't show each weapon's specs
  after selection, just during. That would allow the whole menu to be more compact." Drop the detail line under each
  loadout slot. Show the full specs inside the weapon picker (per option, or for the highlighted one) while choosing.
  The panel can then shrink, and 1280×720 may fit without scrolling.
- **W1.10 Found by Mech's Wasp visuals review (2026-11-28), not routed.** The shots are in
  docs/design/chassis-concepts/build/wasp_review/.
  - The HUD help line at the top has no shadow or outline, so it's unreadable over bright ceilings (MissionScene help
    layer, Engine).
  - The DOWN banner covers the middle of the mech, on every chassis (Missions or Engine).
  - Minor (Engine's hangar pass): the debrief bay doesn't show the clamps; a bot's crew line doesn't name its chassis;
    the weapon spec card covers your own mech while a picker is open.
  - Mech is fixing its own findings: the HUD state line (LANDED while downed, no state while flying, THRUST on a
    Wasp), the dead fan's guard not bent, and the bay light blowing out the view at lift-off.
- **W2.0 TOP PRIORITY (user, 2026-11-29): "One of the biggest visible glitches now is the mech/environment collisions
  and the camera penetrations."** The tight-fit collider prototype (Mech) and the camera / ceiling work (W1.2, W1.5)
  are the levers. The playtest of the prototype must judge both.
- **W3 feedback round (user, 2026-11-30): ROUTED 2026-12-03** (user: "Do those now"): W3.1 + W3.3 Weapons, W3.2
  Engine. Also routed the same day: W2.1 + W1.10 Engine, W2.3 Environment, W2.4 Missions; entry bay widened to ~42 m and
  bigger lift cars (user decided both) to Environment. Ramp-end guards still "decide later":
  - **W3.1 Flamethrower reach (Weapons).** "Extend the effective range of the flamethrower a bit more. It should be a
    more concentrated stream." A longer effective range and a tighter stream.
  - **W3.2 Bot preview shows the wrong mech (Engine, hangar).** "When adding bots, the preview always shows only a single
    mech, but that isn't what deploys. Let's show the mech the bot will actually use and their loadout." The hangar
    preview and crew line show each bot's real chassis and loadout (BotLoadout / BotProfile pick).
  - **W3.3 No weapon combining (Weapons, Engine).** "When adding two coil guns they combine, leaving a slot empty. This
    doesn't make sense. Let's just add each weapon. No combining." Each slot keeps its own weapon; remove the paired
    or merged-weapon behaviour.
- **W2.5 DECIDED 2026-11-29: Jolt physics + tight-fit colliders (user: "Lets do jolt+tight").** The user playtested
  both and said "They both feel good". Mech leads; Environment has the boundary leak and survey pins, Missions has
  spacing / depots / bay bots, antigravity has bot routing by body, Engine has the project setting. The ramp-end guards
  are still the user's decision (Bulwark 1.5 m, Wasp 1.0 m too wide at the guards). User, 2026-11-29: "Decide later".
  Ramps stay unchanged for now.
- **W2.3 Shadows from the deck above (user, 2026-11-29, recorded).** "You can see shadows from the above level on the
  ceiling and sometimes on the floor of the current [deck]." The upper deck's geometry casts through the slab into
  the current deck. Likely the key light's shadow casting or the slab not occluding it (Environment, CityLightRig).
  Possibly the same cause as R2.5's diagonal shadow band. Keep the look identical apart from removing the leak.
- **W2.4 Troops killed mid-drop freeze in the air (user, 2026-11-29, recorded).** "If you shoot troops when dropping
  through the hole their corpse sticks in the air." Troops shot while falling through a shaft or floor hole leave a
  wreck or corpse hanging where they died. The death or wreck needs to keep falling, or settle on the floor below,
  on every machine (Missions, enemy wreck fx / troop death).
- **W2.1 Round log doesn't record the chassis or loadout (recorded 2026-11-29, not started).** The round of seed
  138061 (Bulwark, twin radiators, triple lasers) had no chassis, loadout or equipment line. Log them at launch for
  every pilot.
- **W2.2 Right leg takes most hits (being checked, read-only; no tuning).** On the Bulwark in seed 138061 the right
  leg took 20 of 39 hits, the left leg 3. Mech is making hitbox wireframe images per chassis and explaining how the
  hit component is chosen.
- **Mech's collider proposals: DECIDED 2026-11-29.** The user: "The colliders on the mechs should cover their whole
  body." Routed to Mech; how to cover the barrels in (e) is to be proposed. The original list:
  - (a) Wasp capsule 5 m → 8 m tall, once the doors are 12.3 m+.
  - (b) Wasp fan shapes (Mech says skip).
  - (c) Bulwark pod box.
  - (d) Strider capsule up to ~11.8 m.
  - (e) amend chassis rule 5.4, since barrels stick out 2–4.2 m past the collider.
- Already open from Mech's handoff: the 8 m zone rule (`ZONE_ALT`) is Mech's reading and
  touches Missions' files, so it needs review; the Wasp HUD, hangar and mission visuals haven't been rendered or reviewed.

## 2026-11-25, round 2: ROUTED 2026-11-26 (user: "start on the rest of the playtest feedback")
Every item except R2.8 (door language, waiting on the user) has been sent to its owner session.
| # | Feedback | Likely owner |
|---|---|---|
| R2.1 | The repair drone doesn't repair destroyed weapons. | Weapons (repair_drone) |
| R2.24 | Troops appeared on the ground with no drop-ship, near an INBOUND marker that wasn't at any door. Suspected causes: the drop-ship's in-deck fallback (used when a deck has no usable air door) spawning troops without a visible ship, or the ship not syncing or rendering. Fix: (1) check drop-ship sync (host and clients see the ship arrive, unload and leave); (2) drop-ships always arrive and leave through air doors, so guarantee every deck at least one usable air door and remove the in-deck fallback; (3) no unit ever appears in the open with no visible source. The INBOUND marker should then always sit at a real opening (door, lift, air door, ramp, shaft). | Missions (drop-ship AI, sources) + Environment (air-door placement) + Engine (sync). **Missions part done 2026-11-27 (uncommitted):** in-deck fallback and the teleport to an in-deck point removed (no usable air door: no ship; a door that never opens: removed in its recess); troops created in the ship's bay; ramp / shaft / lift groups arrive through their connector; INBOUND on the real opening, "Dropship, <side> air door" alert (pacing-director.md 1.6c). Open: Environment's >= 1 usable air door per deck. |
| R2.25 | **Next milestone (user, 2026-11-26): getting stuck, both fixes.** (a) A collision survey: run the `test_ramp_stuck` harness over every collider kind (props, depots, plinths, barriers, signs, ramp ends, gate frames), looking for collision that sticks out past the visible mesh, step-height boxes a mech climbs onto and can't leave, and inside corners that wedge the capsule; fix what it finds (this absorbs R2.19 and R2.23). (b) A safety net in the mech controller: if the player pushes against something without moving for about a second, nudge the mech free. Keep it deterministic and owner-side (owner authority), with no teleporting through walls. Bots already have a version. | Environment (survey) + Mech (controller) + Missions (depot collision) |
| R2.23 | Stuck on a supply depot: the user's mech ended up on or against the depot kiosk and couldn't move off it. Screenshot: `C:\Users\alexa\AppData\Local\Temp\claude\90b5a00aafa79186\14f6db35-c9b4-4539-a32f-21058a6abbc4\images\4.webp`. Fix the depot collision (likely the box the game adds around the kiosk, or a low ledge that pins the capsule); a mech must never get trapped on or beside one. Same class of bug as the ramp-end snag; do it with the low-corner survey (R2.19), which this makes higher priority. **Built 2026-11-27 (Missions, uncommitted):** reproduced on real decks (a Strider / Bulwark walking into a corner of the 4.35 m box sank into it: 0 m any way; 17 in 3700 approaches); cause: the box top in the capsule's straight side (the pin band). Collision now `SupplyDepot.collision_shape`: visible footprint incl. roof overhang (6.6 x 4.5), walls + flat top at 6.2 m (above every straight side), edges on the ring's up; 0 traps in 9100 runs. Placement footprint 6.6 x 4.7 (`footprint_half`). Tests: test_supply_depot G (flat: 3 chassis, every approach / strafe / drop / thrust / knock leaves within 3 s; seed 7 decks: never pinned). Side effects: a mech can land on the invisible top 1.85 m above the visible roof; the camera's clearance rays see the taller body. test_collision_survey can drop "depot" from KNOWN (Environment's file). | Missions (depot collision) + Environment (survey harness) |
| R2.31 | Entry bay front-row spawn slots are only 7.4 m apart (narrower than a Strider), so a back-row human pilot can't walk out past idle front-row mechs (an AFK player, say). Bots already step around. The cause is the bay sitting off-centre on the 40 m plan (the same cause as the Bulwark's 0.08 m door clearance). Fix the bay or slot layout so every slot has a clear walk-out. Held for after the pause. | Environment |
| R2.30 | **Decided 2026-11-27 (user: "your picks are fine"), from the collision survey:** (a) ramp-mouth guards become visible: a solid bollard or end block extending the parapet, replacing the invisible collision; (b) keep the checkpoint arms and booths at ramp and lift heads; (c) close building gaps under ~5 m (merge buildings, or narrow to a footpath under 3 m that mechs can't enter), so no 4 m wedge alleys remain. Not started (pause). | Environment |
| R2.29 | Objectives get placed in alleys mechs can't reach (flags, relays, depots and the like in 4 m gaps). Rule: every objective site, zone, depot and pickup is placed only where the widest mech (Bulwark) can stand and reach by walking from the deck's arrival point; unreachable spots are a keepout. Use SiteFit's widest-mech rule, plus a reachability check on the walk graph, and a test across seeds that every placed objective is reachable. Pairs with the alley question (close or widen gaps under ~5 m; the main session recommends closing them). | Missions (placement) + Environment (alley widths) |
| R2.28 | Remove the yellow cordon barricades in front of blast doors (user, 2026-11-26: "I can't think of anywhere they should be."). SENT to Environment. | Environment (+ Missions for the `cordon` encounter site) |
| R2.26 | Remove the "STAGGER", "OVERHEAT" and "DROP" text and the heat bar over enemies (user, 2026-11-26). Keep the HP bar. Tags are set in `enemy_base.gd:2472`, `enemy_drone.gd:585` and `enemy_drop_drone.gd:814`, and drawn by `EnemyStatusBar`. Overheating must then read from the unit itself (see R2.27). **BUILT 2026-11-26** (Missions subagent): `EnemyStatusBar` is the HP bar only (shown once damaged, hidden on a wreck; it no longer appears at full HP for a stagger / overheat); tags, heat bar and the `heat_ratio` that fed them are gone. | Missions (enemy looks) |
| R2.27 | **Approved by the user 2026-11-26.** Diegetic enemy overheat, replacing the text and heat bar. Mirror the player mech: its "heat" radiator surfaces glow with heat, and on shutdown it slumps (MechRig sag). For enemies: (1) the always-lit VENT_GLOW fins brighten with heat (dim when cool, white-hot near shutdown); (2) on shutdown, optics and lamps go dark, striders and troopers sag, turret and tank barrels droop, drones and gunships wobble or sink, with heat shimmer or steam venting from the fins; (3) on reboot, lights flicker back and the barrel comes up. Sound comes from the unit (power-down whine, spin-up). Keep it readable from the play camera. **BUILT 2026-11-26** (Missions subagent): `EnemyHeatLook` + `EnemyGlow` (docs/design/enemy-ai-structure.md "Overheat look"): fins glow with heat via instance uniforms on one shared shader, optics dark + eased slump / droop / flier wobble + steam on shutdown, flicker and rise on reboot; driven by the existing `overheated` / `rebooted` moments (the squad events CombatAudio already plays) on host and clients; no wire change (heat is already a u8 in the enemy stream). Audio retune stays with Weapons. | Missions (enemy looks) + Weapons (audio) |
| R2.21 | Remove the dark green circle drawn on the ground around a mech while it's being repaired. | Weapons (repair drone look) |
| R2.22 | Lift doors get a real interior: enemies spawn inside the lift car's space and walk out when it opens, like the gate staging bays (seeded loose formation, staged dormant until the doors open). | Missions (staging) + Environment (lift geometry). **Done 2026-11-27 (uncommitted):** Environment's car (usable 14 x 16 x 9.6 m, doorway 10 x 9 m) on every lift; lift groups stage inside it and roll out (verified on all 16 lifts of seeds 1, 4, 7, 22, 403112: dormant until passable, out in under 3 s, none left inside, follow-up loads work, INBOUND at the lift door). The car holds 4 striders / 7-9 troopers; lift load stays 4. Crew mechs are never shut in a bay or car (MissionBays rule 5: held open with no limit, re-opened if shut on a pilot, the director avoids an occupied door). Not checked in a real window. |
| R2.20 | The repair drone's tether to its owner should be longer, so you can repair nearby mechs without standing right next to them. | Weapons (repair_drone) |
| R2.18 | **CLOSED 2026-11-27 (user): leave the Bulwark as is; it can be a harder chassis to play.** The bot-side fixes landed (balance-r218-bulwark.md "After bot fixes"); the remaining roughly 2.4× damage gap is the chassis, by design. Bulwark balance against gunships and snipers (from bot runs, 2026-11-26). A Bulwark bot wins seed 22's defend, but the full mission times out at 950 s; deck 2's sweep took 600 s with 5 deaths. Damage taken: gunships 2177, snipers 1805, breachers 494, tanks 463. Possibly made worse by antigravity's new enemy anti-air (gunships now altitude-match). Also from Missions: a defend relay can sit in an 8 m alley, too tight for wide mechs. | Missions (enemy tuning) + Mech (Bulwark) |
| R2.19 | Survey other low box corners (props, depots, plinths) for the hidden-collision pinning flaw found at a seed 9 ramp end (now fixed there): a read-only sweep with the `test_ramp_stuck` harness, fixes proposed afterwards. | Environment |
| R2.17 | A deck ramp ends in the middle of an intersection: its parapets end inside a junction on the spine, next to the tracks. Screenshot: `C:\Users\alexa\AppData\Local\Temp\claude\90b5a00aafa79186\14f6db35-c9b4-4539-a32f-21058a6abbc4\images\3.webp`. Move it about 6 m (20 ft) so it ends clear of the intersection and its crosswalks. Check every ramp end against junctions across seeds, and fold it into the spine rethink (R2.11). **Missions (plan) part done 2026-11-27 (uncommitted):** a ramp keeps its whole-row span but its slope run ends `SectionPlan.RAMP_END_PAST_BOX` (6 m) past the junction box at both ends (inset = the cross road's half width + 6 m from the cross line: 13 m on a 14 m cross road; `ramp_end_inset(j)`), so clear of the zebra and at the stop line; stored as `run_top` / `run_foot` (angles) on ramp connectors, `ramp_run(ci, k)`; floor cut / landing (`connector_rect`), bridges, the ramp-foot vehicle rule, arrival / departure and MissionRules.route() follow it; grade limit 0.20 on the run (max fitted 0.196; no default plan changed its row count, seeds 1-300 x 2 / 3 / 5 decks). Open: Environment (CityPlan ramps read the run, collision, walk graph). | Environment + Missions (section plan ramp placement) |
| R2.2 | Sending one repair drone blocks both drone slots, even when you have two. | Weapons (back equipment) |
| R2.9 | Self-revive: when you're downed with a charged repair drone, one of them (only one) auto-launches and revives you. It's a normal downing and a normal repair; it just happens to be your drone. You can still redeploy if you want (no change to the prompt). Reverses the "a drone never revives its launcher" rule. Bots get it too. | Weapons (+ Missions downed rules, Engine bots) |
| R2.13 | The objective panel still doesn't work. The user's layout, one section per deck, all decks always listed:<br>`Deck 1:` / `  Clear hostiles, waves 2/3` / `  Raise the flag: 0%`<br>`Deck 2:` / `  Proceed to deck 2` (all an unvisited deck shows)<br>`Deck 3:` / `  Proceed to deck 3`<br>After going down early, deck 1 keeps its objectives where you left them (`Raise the flag: 23%`), deck 2 now lists its objectives because you've visited it, and deck 3 stays "Proceed to deck 3". Show the current deck without a separate "DECK X OF Y" line, e.g. highlight the current deck's header and dim the others, or a ▶ marker. Replaces the current "PROCEED TO DECK N (dim, last)" design. **BUILT 2026-11-26 (Missions subagent, uncommitted):** one section per deck, every deck listed, the viewer's deck header marked, unvisited decks "Proceed to deck n", the next step amber with one route hint, fitted to 40 % of the height (mission-objectives.md §9 "Objective panel"). Not yet seen by the user in a live game. | Missions (objective panel) |
| R2.14 | Damage HUD (mech diagram): remove the red X on destroyed parts, since black already says destroyed. Remove the "0 / 130" line under the diagram: it's heat in raw units (heat / cap, `mech_diagram.gd:689`, `mech_hud.gd:424`), a duplicate of the heat %. | Engine / Weapons (mech_hud, mech_diagram) |
| R2.15 | Debrief screen after combat, with scores. Today a won mission shows "Mission complete" and drops back to the hangar. Proposal: a debrief before the hangar. Mission outcome and time, objectives done (primary and bonus), then a row per pilot (bots included): kills (by type), damage dealt and taken, accuracy, revives given, downs, depot cores used, lowest HP. A few crew awards (most damage, most revives, closest call), then Continue → hangar. Same data on every machine (host-collected); the combat log already has most of it. **Missions (data): built 2026-11-27, uncommitted**: host-side MissionStats feeds the debrief at the outcome (docs/design/debrief-stats.md). | Missions (data) + Engine (UI) |
| R2.15a | Debrief layout (user, refines R2.15): shown in the hangar itself, not a separate screen. Pilot names across the top row, one stat per row. Model it on bridge-to-friendship's between-rounds board: `C:\Users\alexa\.gemini\antigravity\scratch\bridge-to-friendship\implementation_plans\m19_stats_and_scoreboard.md` and `scripts/sim/world/stat_registry.gd`. It has host-authoritative replicated counters, a stat registry, every hit carrying its source, ranking kept separate from stats, and ties shown as joint ranks. "Next" returns to loadout selection for the next mission, still in the hangar. **Missions (counters): done 2026-11-27 (uncommitted)**: MissionFlow calls Session.mission.end(end_reason(), debrief) at the outcome, host and solo; leavers kept with left: true; extra keys flat + labels. | Engine (hangar UI) + Missions (counters) |
| R2.16 | Settings: add a screen resolution option. Review font sizes and how densely information is packed in the lobby (hangar) menu. | Engine (FrontEnd / GameSettings) |
| R2.12 | Redeploying brings you back fully healed and rearmed (all components, ammo, heat cleared). Confirmed by the user; was 50% structure with ammo unchanged (downed_rules.gd RESPAWN_STRUCTURE). **Built 2026-11-27 (Missions, uncommitted):** `DownedRules.RESPAWN_STRUCTURE` 1.0 + `RESPAWN_REARM`; PlayerTarget `_finish_redeploy` sets every component full (destroyed rebuilt, weapons usable), heat 0, shutdown cleared; `DownedCrew._respawned` (the owner's on_respawn) calls `WeaponRack.refill_ammo` (ammo + drone charges). Revive unchanged (30 %). Tests: test_downed (B, E, G tot=100, H, H3), test_net_downed (structure agreed on every machine incl. a rebuilt hardpoint; ammo is owner-only, not replicated). | Missions (downed / redeploy) + Weapons (ammo) |
| R2.10 | Extraction (agreed design): a third party opens the exit road door. Once you're in the zone it takes 30 s; waves try to stop you. HUD progress only, no station lamps. The door then opens normally and you walk out. **Missions done 2026-11-27 (uncommitted):** hold 30 s (MissionPlan default; plan checksums move), hold rules as before (one standing mech in the zone counts, enemies change nothing, empty = paused); at 100 % the host orders `door_exit` open (replicated `mission.wave` door order; `exit` in mission.state); "won" once every standing pilot is in the exit bay (capsule radius past the door plane; downed / redeploying never block); director beats of 2 groups every 12 / 10 / 9 / 8 s from quick sources, on through the walk-out; HUD "Hold the exit: 40%" then "Exit through the door" + EXIT waypoint; the ally's lines once each; entry door shut through the barrier, opened at start_at, shut by the host once its bay is empty (reopened on re-entry). docs/design/mission-objectives.md §9 "The exit", pacing-director.md 1.5 / 1.5c. Not verified by eye or ear (siren, the ally strip's colour). | Missions |
| R2.11 | Spine, tram and bulkhead rethink (design note only, in progress): sealable section doors (open normally, shut in a boarding), mechs in one road door and out another, the train on a single track and level with a small station and its own door (it runs only while that door is open), the road door locked down for now, no blue curtain, the central highway cut down, all lane directions consistent. **Missions (plan, phase b) done 2026-11-27 (uncommitted):** spine 10 / 14 / 6 / 10 (`SPINE_W` 40), rail lane kind `rail` on deck 0 and `verge` elsewhere (`lane_kind`, `spine_lanes`, deck_view strips), gates `road_door` (role entry / exit) on the avenue lane, other spine ends role `none` (blast_door wave gate or collapsed), `tram_door` (3.8 x 4.6) in both deck-0 arc ends on the rail lane, every gate carries `h`; the 48.8 m spine gates are gone; every section checksum re-pinned. Open: Environment wiring (lane kind into CityPlan lanes, run fields). | Environment + Missions |
| R2.3 | The Bulwark's thruster heat is a bit too much: dial it back 20% (80 → 64 heat/s). | Mech |
| R2.4 | An enemy got stuck in a gate when it closed, so the wave's last enemy was behind a locked door (it blocks a sweep or clear). The door must not close until every staged unit is out, and a unit left inside must be pushed out or counted as gone. | Missions (staging / pacing) + Environment (gate doors). **Missions part done 2026-11-27 (uncommitted):** MissionBays holds an occupied door (replicated holds), pushes out after 30 s, withdraws what is left (no kill), no walking back in, sealed / stuck staged groups withdrawn, re-orders never snap the leaves shut (pacing-director.md 1.6b). Open: Environment's `bay_contains`, collision-free closing leaves. |
| R2.5 | A strange diagonal shadow band, seen in a few spots: in the user's shot (deck 03, a wall gate) it falls across the bunker frame, the door and the wall, with no obvious caster. The user suspects a ceiling strip. Likely a directional key light catching overhead structure (ceiling light strips, the deck above, a spine or pillar beam). Find the caster; fix it by making that geometry not cast shadows, or by moving the light. Don't change the overall look without a before/after. Second example: deck 03, on a pillar core with a lift (sign "DECK 03" above the door), the same shadow band from the ceiling across the tower face. Screenshot: `C:\Users\alexa\AppData\Local\Temp\claude\90b5a00aafa79186\14f6db35-c9b4-4539-a32f-21058a6abbc4\images\2.webp`. | Environment (CityLightRig) |
| R2.7 | Aim circles: the blue aim circles turn orange when the aim point is beyond the selected weapon's effective range (e.g. the laser). A hint only: firing still works. | Weapons (crosshair / HUD) |
| R2.8 | **DECIDED 2026-11-26: no marking.** All doors look identical; wave bays get no visible difference. The user: "the world is not built for the game. It is a real place and reflects its normal use." No "seal a bay" objective either. Previously proposed: barricades only on doors that never open; wave bays visibly marked; sealing a bay as an earnable objective. Background: blast doors, wave bays, portals, the former rubble gate, air doors and lift doors as catalogued 2026-11-25. Today's cordon blocks sit in front of wave bays too, and the mission-section.md fiction is stale. | Missions + Environment, once decided |
| R2.6 | Bot teammates don't wait for help. A hurt bot should stay within range of a crewmate's repair drone while it's being repaired (it can keep moving and fighting; clarified by the user 2026-11-26), but today it doesn't stay near the drone, and a downed bot redeploys instead of waiting for a revive when a crewmate with a drone can reach it. | Engine (MissionBot) |

## Mission variety phase 2 (next after the refactor; design refresh first)
Per mission-objectives.md §7: Heavy artillery, Help the local defense forces, reserve turrets and site doors. Refresh
the design against decisions made since phase 1 (the pacing director replaced fixed waves; no non-diegetic enemy
indicators; the friendly-fire guard and bots), with 3x3 grids for the artillery gun and the friendly defenders.
- **Artillery impact (user, 2026-11-26):** match the mortar's impact warning for now (same telegraph as the
  enemy and player mortar shell), not a new marked circle.
- Phase 3 (political center, military output, evacuate VIPs) stays queued; the APC escort question is still open.

## Queued next for Mech: DONE 2026-11-28 (Wasp playable, 7ae217d; follow-ups are W1.x)
- **Wasp (drone-style hover chassis):** iterate on the body and the idea until the user is happy: 3x3 grids, user
  picks, in-engine reviews. Hover movement, networking and AI are designed with Engine and Missions before gameplay
  is built (chassis-rules.md).

## Code organization audit: DONE (refactor sweep tiers 1-3, eb82019 / daa4d1c)
A second, read-only review by a cloud session, about whether code is in the right classes and folders. It's on remote
branch `origin/ccr-8e014eac-5544o3` (commit 18666a3) as `docs/code-organization-audit.md`, not merged here. Read it with
`git show origin/ccr-8e014eac-5544o3:docs/code-organization-audit.md`. Its verdict: the layering is sound and net/ is
clean, but a dozen classes are really several classes, private members are read widely, several things are
implemented twice, and folders follow session ownership rather than features (mission code is spread over three
folders, `game/` is a catch-all). It proposes a tiered plan; items marked [owners] need the owning sessions and the
user (folder layout) to agree first, items marked [cheap] are mechanical. Line numbers refer to 3dbbb31, so expect
drift: a lot changed since (enemy AI merge, legacy-mode cut). Pick it up after the current milestone, together with
the large-file splits (audit 1, item 7).
**User, 2026-11-26:** "Once everything is stable, let's do 7 + the new code audit in one sweep." Sequence: a clean full
run → commit → the sweep (folder layout needs the user's agreement first).

## Code audit (2026-11-25): DONE except item 7, which the refactor sweep (tiers 1-3) is now doing with the org audit
Full text: [code-audit-2026-11.md](code-audit-2026-11.md). It was reviewed statically at 3dbbb31, without running the
tests, so verify each finding before fixing it. The audit's top items, in its order:
1. **The leaver decoy:** a player who drops mid-mission leaves a frozen, unkillable mech that enemies keep shooting.
   Nothing outside `scripts/net/` handles `peer_left` (`crew_sync.gd:39-56`). Engine.
2. **Enemy alert state:** staggered or overheated enemies re-alert on every hit, then forget they were fighting
   (`enemy_base.gd:441`). Missions (enemy AI).
3. **Mortar on curved decks:** the mortar uses world up for its arc, knockback and range (`mortar_shell.gd:97-150`).
   Weapons.
4. **Remote shot copies:** `CombatWorld.remove_shot` is only called by tests, so one shot can land twice in co-op.
   Weapons.
5. **Duplicated enemy AI:** merge the three copies of the enemy AI state machine and add a flier base class.
   Missions.
6. **Dead paths:** delete the spawn-wave stub, the closed-source pacing path and about 28 unreferenced functions.
   Decide whether the old clear-and-extract and district modes stay (most headless tests still run the non-default
   mode). Your decision, then owners. **Decided 2026-11-25 ("Cut the legacy modes."); mission side DONE 2026-11-26**:
   MissionRules has one mode (a section always has a plan), `--no-objectives` and the objectives setting are gone
   (`--objectives` a no-op), every mission-side and narrow test runs the objectives mode or the TEST-ONLY
   QuietSectionFixture (docs/testing.md "Fixtures"). **Engine side DONE 2026-11-26** (uncommitted): TestDrive
   objectives / MODE_DISTRICT / district branches, Session.objectives, the hangar box, MissionBot's non-plan paths
   and all 8 shims (incl. `legacy_clear_rules.gd`) removed. Bot tests run objectives mode with a forced all-sweep
   plan. Item 5 (enemy AI merge plus flier base) also DONE 2026-11-26.
7. **Large files:** split the ten files over 1,200 lines, starting with `city_plan.gd` (3,042) and `enemy_base.gd`
   (2,815), and rename the production TestDrive scene. Owners per file.
8. **Test timeouts:** fix the 42 tests whose timeout never applies (`test_case.gd:14-24`). No GitHub CI (user, 2026-11-25).
   Engine.

Also high impact in the audit:
- a trooper firing from cover cancels its own telegraph;
- pruned attack slots are never cleared;
- drop-ship troopers can hunt the defend relay;
- pacing scales from the live roster, not the launch crew;
- props and air doors are outside the load checksum.

There are also about 20 medium and low bugs, including:
- destroyed hardpoints still absorbing shots;
- the release export shipping `tests/`;
- `build.ps1` killing every running babamech;
- the fall-damage cap using Strider leg HP for every chassis.

Plus the dead-code, maintainability and organization sections.

## 2026-11-25, round 1: DONE (all 11 built in the 9a103cb milestone)
| # | Feedback (user's words, lightly edited) | Likely owner |
|---|---|---|
| 1 | The legs can get in sync so you wind up hopping instead of walking. A normal walk should be one foot planted, one moving. | Mech (Gait) |
| 2 | Just one sign above doors, not 3. No hanging signs above holes (shafts / ceiling openings). Normal traffic takes the ramp, so that's where the sign goes. | Environment (CitySigns) |
| 3 | Mission menu: "v1" / "v2" aren't clear. Maybe objectives on decks you haven't visited yet read "Proceed to deck 2", and once you get there the other objectives open up. | Missions (objective panel) |
| 4 | The artificial limit on the Bulwark's jump height doesn't make sense. Instead, its thrusters build heat much faster, so you're more limited but can still push it. | Mech (chassis / thrusters) |
| 5 | The hangar needs a rework: higher detail, and a more logical story for how the mechs get out. | Engine (hangar UI / MechStage); look needs a 3x3 grid |
| 6 | The Bulwark has tiny arms that come down in the hangar, and it's unclear what's happening. Is it a brace for boarding? Make it read, or rethink it. Those arms also z-fight in the hangar scene. | Mech (Bulwark model / hangar pose) |
| 7 | The Bulwark is less combat-effective than intended: it lost shoulder and arm hardpoints, and its back slots don't make up for it. Reconsider; maybe a 3rd hardpoint under the body. | Mech (chassis rules) + Weapons (balance) |
| 8 | Mortar ammo is too limited ("3 shots is just too few"), which also hurts the Bulwark's back-slot trade-off. Double mortar ammo for everyone. | Weapons |
| 9 | Main menu: the backdrop is good, but a player mech on a rotating pedestal makes no sense in that scene. Place the mech in a way that fits it. | Engine (menu backdrop / MechStage) |
| 10 | Main menu: the stars seem to bleed through the wall. Checked with a menu shot (main session, nothing changed): faint dots do show over the dark wall panels. The stars are opaque, depth-tested and 1500 m out, so they shouldn't bleed. The dots are most likely the in-room dust motes (additive, `menu_backdrop.gd` `_dust`) drifting in front of the wall. Confirm by rendering with dust off, then decide: keep the dust out of the wall's screen area, dim it, or limit it to the window's light shaft. | Engine (menu backdrop) |
| 11 | Disable audio in headless mode (tests, headless bots): no audio driver and no sound playback when `--headless`. | Engine (Boot / test runner) |
