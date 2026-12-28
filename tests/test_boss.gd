extends SceneTree
## Chapter 1 boss fight, step 1 (BossFight, Casey 2026-12-18):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_boss.gd
## Three sealed rune cups in order, the co-op hold-in-cup rule, downed
## golfers staying down, a wipe restarting the whole fight, the three attack
## shapes (sword wedge, grave-wind with cover, slam with the gold ring and
## enrage), and the test arena in real play.

var failures := 0

const BOSS := Vector3(0, 0, -14)
# Cup 1 sits inside the first sword sweep (40 degrees right of the facing).
const C1 := Vector3(5.8, 0, -7.1)
const C2 := Vector3(4.6, 0, -11)
const C3 := Vector3(0, 0, -12)
const S1 := Vector3(4.8, 0, -7.4)
const S2 := Vector3(3.6, 0, -11)
const S3 := Vector3(1, 0, -12)
const IN_WEDGE_1 := Vector3(3.86, 0, -9.4)    # round 1 sweep (right)
const IN_WEDGE_2 := Vector3(-3.86, 0, -9.4)   # round 2 sweep (left)
const SAFE := Vector3(0, 0, -3)               # between the two sweeps


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_three_cups()
	_test_coop_hold()
	_test_downed_stay_down()
	_test_wipe()
	_test_gale_cover()
	_test_slam_ring()
	_test_plan_and_copy()
	_test_hole18()
	_test_cover_fits()
	_test_carved_boards()
	await _test_king()
	await _test_live()
	await _test_slope_guard()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _fight(entries: Array) -> BossFight:
	var r := BossFight.new()
	var enemies := [
		{"id": 10, "kind": CombatRules.SHIELD, "pos": Vector3(-2, 0, -5), "r": 0},
		{"id": 13, "kind": CombatRules.SHIELD, "pos": Vector3(2, 0, -5), "r": 0},
		{"id": 11, "kind": CombatRules.CASTER, "pos": Vector3(5, 0, -11), "r": 0},
		{"id": 12, "kind": CombatRules.RUNE_STONE, "pos": Vector3(0, 0, -10), "r": 0}]
	r.setup(entries, Vector3.ZERO, C1, 0, enemies, 3, CombatRules.Clear.BOSS)
	r.setup_boss({"at": BOSS, "r": 0, "arena": 15.0, "cups": {1: C1, 2: C2, 3: C3}, "lane_cup": Vector3.INF,
			"steps": {1: S1, 2: S2, 3: S3}, "guards": {10: 1, 13: 1, 11: 2, 12: 3}, "need": {13: 2},
			"blockers": [{"pos": Vector3(0, 0, -8), "radius": 0.4}], "rings": [Vector3(3, 0, -6)], "item_stage": {}})
	r.start()
	return r


func _next(r: BossFight) -> void:
	r.enemy_phase()
	r.next_round()


func _boss_mark(r: BossFight) -> Dictionary:
	for m in r.marks:
		if int(m.enemy) == BossFight.BOSS_ID:
			return m
	return {}


func _test_three_cups() -> void:
	var r := _fight([{"id": 1, "name": "A", "hearts": 9, "max_hearts": 9}])
	_check(r.stage == 1 and r.cup_sealed() and r.cup == C1 and r.alive_enemies() == 1,
			"phase 1: its rune cup is sealed, one guard (the co-op extra is absent alone)")
	_check(not r.knock(11), "a later phase's guard can't be knocked over yet")
	r.shot_done(1, r.round, C1, true)
	_check(not r.player(1).holed and r.stage == 1, "a ball reported in the sealed cup doesn't count")
	_next(r)
	r.shot_done(1, r.round, Vector3(-2, 0, -5.3), false, 0, [10])
	_check(not r.cup_sealed(), "knocking the phase's guards breaks the seal")
	_next(r)
	r.shot_done(1, r.round, C1, true)
	var p := r.player(1)
	_check(r.stage == 2 and r.hits_landed == 1 and not p.holed and p.pos == S1 and r.cup == C2 and r.cup_sealed(),
			"holing out is a hit: phase 2, the ball comes out on the rune step, the next cup is sealed")
	_next(r)
	r.shot_done(1, r.round, Vector3(5, 0, -10.6), false, 0, [11])
	_next(r)
	r.shot_done(1, r.round, C2, true)
	_check(r.stage == 3 and r.player(1).pos == S2, "second cup: phase 3")
	_next(r)
	r.shot_done(1, r.round, Vector3(0, 0, -9.7), false, 0, [12])
	_next(r)
	r.shot_done(1, r.round, C3, true)
	var b := r.scoreboard()[0]
	_check(r.defeated and r.is_finished() and r.hits_landed == 3 and r.player(1).strokes == 7,
			"third cup: the Mound-King is defeated and the hole ends; strokes carried through (%d)" % r.player(1).strokes)
	_check(b.no_par and b.over_par == 0 and not b.glory and r.stroke_limit() > 100, "no par, no glory, no stroke limit")


func _test_coop_hold() -> void:
	var r := _fight([{"id": 1, "name": "A"}, {"id": 2, "name": "B"}])
	_check(r.alive_enemies() == 2, "two golfers: an extra guard in phase 1")
	r.shot_done(1, r.round, SAFE, false, 0, [10, 13])
	r.shot_done(2, r.round, SAFE, false)
	_next(r)
	r.shot_done(1, r.round, SAFE, false)
	r.shot_done(2, r.round, SAFE, false)
	_next(r)
	r.shot_done(1, r.round, C1, true)   # round 3: the right-hand sweep again
	_check(r.stage == 1 and r.player(1).holed and r.hits_landed == 0, "one ball in: no hit yet, it waits in the cup")
	r.shot_done(2, r.round, SAFE, false)
	var m := _boss_mark(r)
	_check(not m.is_empty() and CombatRules.in_mark(m, C1), "the sweep covers the cup this round")
	_next(r)
	_check(r.player(1).hearts == 3 and r.player(1).holed, "the ball in the cup is safe from it")
	r.shot_done(2, r.round, C1, true)
	_check(r.stage == 2 and r.player(1).pos == S1 and r.player(2).pos == S1 and not r.player(1).holed,
			"the hit lands when every living golfer is in: both come out on the rune step")


func _test_downed_stay_down() -> void:
	var r := _fight([{"id": 1, "name": "A"}, {"id": 2, "name": "B", "hearts": 1}])
	r.shot_done(1, r.round, SAFE, false, 0, [10, 13])
	r.shot_done(2, r.round, IN_WEDGE_1, false)
	_next(r)
	_check(r.player(2).fallen, "B rested in the sweep and went down")
	r.shot_done(1, r.round, C1, true)
	_check(r.stage == 2 and r.player(2).fallen, "a downed golfer doesn't block the hit, and stays down into phase 2")
	_next(r)
	r.shot_done(1, r.round, IN_WEDGE_1, false)
	_check(not r.player(2).fallen and r.player(2).hearts == 1, "a teammate's ball at the cairn revives them")


func _test_wipe() -> void:
	var r := _fight([{"id": 1, "name": "A", "hearts": 1}, {"id": 2, "name": "B", "hearts": 1}])
	r.shot_done(1, r.round, IN_WEDGE_1, false, 0, [10])
	r.shot_done(2, r.round, IN_WEDGE_1, false, 0, [13])
	r.enemy_phase()
	_check(r.player(1).fallen and r.player(2).fallen and not r.is_finished(), "everyone down: the hole doesn't end")
	r.next_round()
	var a := r.player(1)
	_check(r.restarts == 1 and r.stage == 1 and not a.fallen and a.hearts == 1 and a.max_hearts == 3 and a.pos == Vector3.ZERO,
			"a wipe restarts the whole fight from the tee with the hearts the party began with")
	_check(r.alive_enemies() == 2 and r.cup_sealed() and r.phase == CombatRules.PHASE_PLAYER, "guards back up, cup sealed again")
	# On the victory lane after he falls, a wipe is a loss too (Casey).
	var lane := _fight([{"id": 1, "name": "A", "hearts": 1}])
	lane.plan.lane_cup = Vector3(0, 0, -20)
	lane.stage = 3
	lane.cup = C3
	lane.knock(12)
	lane.shot_done(1, lane.round, C3, true)
	_check(lane.defeated and lane.stage == BossFight.LANE and not lane.is_finished(), "he falls: on to the lane cup")
	_next(lane)
	lane.shot_done(1, lane.round, lane.player(1).pos, false, 1, [], 1)   # into a trap: last heart
	_next(lane)
	_check(lane.restarts == 1 and lane.stage == 1 and not lane.defeated and lane.player(1).strokes == 0,
			"falling on the lane restarts the whole fight, strokes from 0")


func _test_gale_cover() -> void:
	var r := _fight([{"id": 1, "name": "A"}, {"id": 2, "name": "B"}])
	r.stage = 2
	r.knock(11)   # no caster circles in the way
	r.stage_round = 1
	r.marks.clear()
	r._mark()
	_check(_boss_mark(r).is_empty(), "no grave-wind on the first round of phase 2")
	r.stage_round = 2
	r.marks.clear()
	r._mark()
	var m := _boss_mark(r)
	_check(m.get("color") == "purple" and m.get("effect") == "push_damage", "every other round: a purple gale")
	var hide := Vector3(0, 0, -6.5)   # behind the stone at (0, -8), seen from the throne
	var open := Vector3(2, 0, -6.5)
	r.player(1).pos = hide
	r.player(2).pos = open
	r.players.map(func(p): p.shot = true)
	r.enemy_phase()
	var b := r.player(2)
	_check(r.player(1).hearts == 3, "a ball in a stone's shadow is safe from the gale")
	_check(b.hearts == 2 and CombatRules._flat(b.pos, BOSS) > CombatRules._flat(open, BOSS) + 0.9,
			"a ball in the open loses a heart and is blown away from the boss")


func _test_slam_ring() -> void:
	var r := _fight([{"id": 1, "name": "A"}, {"id": 2, "name": "B"}])
	r.stage = 3
	r.knock(12)
	r.stage_round = 3
	r.marks.clear()
	r._mark()
	r.player(1).pos = Vector3(3, 0, -6.3)
	r.player(2).pos = Vector3(0, 0, -6)
	r.players.map(func(p): p.shot = true)
	r.enemy_phase()
	_check(r.player(1).hearts == 3 and r.player(2).hearts == 2, "the slam spares the ball in the gold ring, hits the other")
	var solo := _fight([{"id": 1, "name": "A"}])
	_check(r.ring_radius < solo.ring_radius, "the ring is smaller for a bigger party (%.2f vs %.2f m)" % [r.ring_radius, solo.ring_radius])
	r.phase = CombatRules.PHASE_PLAYER
	r.stage_round = r.enrage_after + 1
	r.marks.clear()
	r._mark()
	_check(r.enrage_after == BossFight.ENRAGE and CombatRules.in_mark(_boss_mark(r), Vector3(3, 0, -6)),
			"after %d rounds in phase 3 the ring stops appearing" % r.enrage_after)
	var hard := _fight([{"id": 1, "name": "A", "hearts": 1, "max_hearts": 1}])
	_check(hard.enrage_after == BossFight.ENRAGE_HARD, "Hard enrages after %d" % hard.enrage_after)


## Chapter 1's hole 18 is the fight (step 4): a valid boss hole with its
## three cups and phase guards spread over the big field.
func _test_hole18() -> void:
	var h := HoleData.load_json("res://holes/dungeon/c1_18_golfhalla.json")
	var plan := BossFight.plan_from_hole(h)
	var lo := Vector2(INF, INF)
	var hi := -lo
	for t in h.tiles:
		if t.t == "plaza":
			lo = Vector2(minf(lo.x, t.x), minf(lo.y, t.z))
			hi = Vector2(maxf(hi.x, t.x), maxf(hi.y, t.z))
	var size := (hi - lo + Vector2.ONE) * TileCatalog.CELL
	var per_stage := [0, 0, 0, 0]
	for st in (plan.guards as Dictionary).values():
		per_stage[int(st)] += 1
	_check(h.clear == "boss" and plan.warnings.is_empty() and (plan.cups as Dictionary).size() == 3
			and HoleValidator.check(h, false).ok, "hole 18 is a valid boss hole with its rune cups and the jetty cup (%s)" % [plan.warnings])
	# Casey's sketch (2026-12-18): smaller than the first 34 x 26 m field.
	_check(size.x <= 32 and size.y <= 20 and size.x * size.y >= 400 and per_stage[1] == 4 and per_stage[2] == 3 and per_stage[3] == 3,
			"on a %d x %d m field with three guards a phase, four in phase 1 (one co-op extra in 1 and 2) %s" % [size.x, size.y, per_stage])
	# Casey (2026-12-18): a phase 1 guard hovered over the slope. Every guard,
	# cup, step and prop stands on flat floor at its own height.
	var lay := HoleLayout.new(h)
	var off := []
	for o: Dictionary in h.objects:
		if o.type in ["gate", "beacon", "boss", "torch"]:   # torches stand on the corner kerbs
			continue
		var q := HoleBuilder.object_point(o)
		var f := lay.floor_at(Vector2(q.x, q.z))
		var flat := true
		for d: Vector2 in [Vector2(0.45, 0), Vector2(-0.45, 0), Vector2(0, 0.45), Vector2(0, -0.45)]:
			flat = flat and absf(lay.floor_at(Vector2(q.x, q.z) + d) - f) < 0.02
		if is_nan(f) or absf(f - q.y) > 0.03 or not flat:
			off.append("%s at (%.1f, %.1f)" % [o.type, q.x, q.z])
	_check(off.is_empty(), "every guard, cup and prop of hole 18 stands on flat floor %s" % [off])
	# Step 5: the gate, the lane down to the jetty, the beacon.
	var lane: Vector3 = plan.lane_cup
	var c3: Vector3 = plan.cups[3]
	var throne: Vector3 = plan.at
	_check(lane != Vector3.INF and lane.z > throne.z + 4.0 and CombatRules._flat(lane, c3) > 8.0 and CombatRules._flat(lane, c3) < 16.0,
			"the jetty cup is out on the pier behind the throne (%.0f m from the last rune cup)" % CombatRules._flat(lane, c3))
	var holder := Node3D.new()
	root.add_child(holder)
	var built := HoleBuilder.build(h, holder, HoleTheme.get_theme("dungeon"))
	_check((built.held_gates as Array).size() == 1 and (built.beacons as Array).size() == 1,
			"it builds one gate held for the boss and one beacon")
	holder.free()


func _test_plan_and_copy() -> void:
	var h := HoleData.load_json("res://holes/boss_test.json")
	_check(h != null and h.clear == "boss" and h.load_warnings.is_empty(), "the test arena loads as a boss hole (format v%d)" % HoleData.VERSION)
	var p := BossFight.plan_from_hole(h)
	var stages := [0, 0, 0, 0]
	for id in p.guards:
		stages[p.guards[id]] += 1
	_check(p.cups.size() == 3 and p.steps.size() == 3 and stages == [0, 3, 3, 3] and p.need.size() == 2
			and p.blockers.size() == 4 and p.rings.size() == 3 and p.item_stage.size() == 1 and p.warnings.is_empty(),
			"its plan: 3 cups, 3 rune steps, 3 guards a phase (2 co-op extras), 4 cover stones, 3 rings, the phase 3 brazier")
	var r := _fight([{"id": 1, "name": "A"}])
	r.shot_done(1, r.round, SAFE, false, 0, [10])
	_next(r)
	r.shot_done(1, r.round, C1, true)
	var back := CombatRules.from_dict(r.to_dict())
	_check(back is BossFight and (back as BossFight).stage == 2 and back.cup == C2 and (back as BossFight).plan.cups.size() == 3,
			"the co-op copy is a BossFight with the phase and plan")


## Cover as big as the shelter it casts (Casey, 2026-12-26), in every fight that has it.
func _test_cover_fits() -> void:
	for f in [["dungeon/c1_18_golfhalla", "dungeon", 7], ["fleet/c2_18_eagles_field", "fleet", 4], ["forge/c5_18_forge_masters_floor", "forge", 6]]:
		var h := HoleData.load_json("res://holes/%s.json" % f[0])
		var theme := HoleTheme.get_theme(f[1])
		TileKit.use(theme)
		var stands := BossFight.cover_stands(h)
		var strips := {}
		if EagleFight.is_eagle(h):
			var e := EagleFight.new()
			e.plan = EagleFight.eagle_plan(h)
			for c in e.lee_strips():
				strips[(c.a as Vector3).snapped(Vector3.ONE * 0.01)] = c
		else:
			var b := BossFight.new()
			b.plan = BossFight.plan_from_hole(h)
			for c in b.cover_shadows():
				strips[(c.a as Vector3).snapped(Vector3.ONE * 0.01)] = c
		var worst := 0.0
		var foot_out := 0.0
		for i in stands:
			var o: Dictionary = h.objects[i]
			var at := HoleBuilder.object_point(o)
			var strip: Dictionary = strips[at.snapped(Vector3.ONE * 0.01)]
			var u: Vector3 = (strip.b - strip.a).normalized()
			var side := Vector3(-u.z, 0, u.x)
			var body := StaticBody3D.new()
			if o.type == "rock":
				HoleBuilder._add_rock(body, at, float(o.params.radius), o.r, theme, float(o.params.get("height", 0.0)), stands[i])
			else:
				HoleBuilder._add_prop(o.type, body, body, at, o.r, o.params, theme, null, stands[i])
			var lo := INF
			var hi := -INF
			for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
				for v in mi.mesh.get_faces():
					var q := mi.transform * v - at
					lo = minf(lo, q.dot(side))
					hi = maxf(hi, q.dot(side))
					# What a ball can reach is no wider than what it bounces off.
					if o.type == "rock" and q.y < HoleBuilder.BALL_RADIUS * 2:
						foot_out = maxf(foot_out, Vector2(q.x, q.z).length() - float(o.params.radius) * 0.9)
			var half := float(strip.width) / 2
			worst = maxf(worst, maxf(absf(hi - half), absf(lo + half)))
			body.free()
		_check(stands.size() == f[2] and strips.size() == f[2] and worst < 0.03 and foot_out < 0.02,
				"%s: %d pieces of cover, each as wide as its safe strip (%.0f mm off at most), its foot where the ball bounces" % [h.hole_name, stands.size(), worst * 1000])


## Every board a boss (or the forest) can show is a carved picture with its
## relief, the shape its grid says: a missing or misnamed one would only show
## up as a blank board halfway through a fight.
func _test_carved_boards() -> void:
	var boards := {"mound_king_throne": MoundKing.THRONE_GRID}
	for pose in MoundKing.POSES:
		boards["mound_king_seated_" + pose] = MoundKing.SEATED_GRID
		boards["mound_king_standing_" + pose] = MoundKing.STANDING_GRID
	for n in 4:
		boards["mound_king_crown_%d" % n] = MoundKing.CROWN_GRID
	for pose in WindEagle.POSES:
		boards["wind_eagle_dark_" + pose] = WindEagle.GRID
		boards["wind_eagle_gold_" + pose] = WindEagle.GRID
	for pose in ForgeMaster.POSES:
		boards["forge_master_dark_" + pose] = ForgeMaster.GRID
		boards["forge_master_warm_" + pose] = ForgeMaster.GRID
	for n in [1, 2, 3]:
		boards["wind_eagle_tail_%d" % n] = WindEagle.TAIL_GRID
		boards["forge_master_mask_%d" % n] = ForgeMaster.MASK_GRID
	for pose in [PrankPile.PEEK, PrankPile.THROW, PrankPile.DISMAY]:
		boards["prank_lad_" + pose] = Vector2i(128, 128)
	for kind in YuleAnimals.KINDS:
		boards["yule_" + kind] = Vector2i(128, int(YuleAnimals.KINDS[kind][0]))
	var bad := []
	for key in MoundKing.KEYS:
		if not boards.has("mound_king_" + key):
			bad.append("mound_king_" + key)
	for key in WindEagle.KEYS:
		if not boards.has("wind_eagle_" + key):
			bad.append("wind_eagle_" + key)
	for key in ForgeMaster.KEYS:
		if not boards.has("forge_master_" + key):
			bad.append("forge_master_" + key)
	for board: String in boards:
		var grid: Vector2i = boards[board]
		if not (ResourceLoader.exists(CarvedArt.DIR + board + "_front.png") and ResourceLoader.exists(CarvedArt.DIR + board + "_normal.png")):
			bad.append(board)
			continue
		var front := CarvedArt.picture(board)
		var relief := CarvedArt.picture(board, "normal")
		if front.get_size() != relief.get_size() or absf(front.get_width() / float(front.get_height()) - grid.x / float(grid.y)) > 0.02:
			bad.append(board)
	_check(bad.is_empty(), "all %d boss and forest boards are carved pictures with a relief, shaped like their grids %s" % [boards.size(), bad])
	var mat := CarvedArt.material("mound_king_seated_idle")
	CarvedArt.wear(mat, "mound_king_standing_raised")
	_check(mat.normal_enabled and mat.albedo_texture == CarvedArt.picture("mound_king_standing_raised")
			and mat.normal_texture == CarvedArt.picture("mound_king_standing_raised", "normal"), "a pose change swaps picture and relief together")
	var seen := CarvedArt.pixels(CarvedArt.picture("mound_king_seated_idle"))
	_check(seen.get_pixel(2, 2).a < 0.1 and seen.get_pixel(seen.get_width() / 2, seen.get_height() / 2).a > 0.9,
			"a board is sawn away round the figure")


func _test_king() -> void:
	var k := MoundKing.make()
	root.add_child(k)
	await process_frame
	var meshes := k.find_children("*", "MeshInstance3D", true, false)
	_check(meshes.size() <= 4, "the Mound-King is %d draw calls (plinth, throne, figure, crown)" % meshes.size())
	var fig := k.get_node("Tipper/Figure") as MeshInstance3D
	var seated := k.figure_height()
	k.show_state(MoundKing.RAISED, true, 0)
	_check((fig.material_override as StandardMaterial3D).albedo_texture == MoundKing.texture("standing_raised")
			and seated > 2.8 and seated < 3.6 and k.figure_height() > 3.8,
			"seated %.1f m, standing %.1f m; the staff-raised board shows" % [seated, k.figure_height()])
	k.show_state(MoundKing.FORWARD, true, 1)
	var crown := k.get_node("Tipper/Crown") as MeshInstance3D
	for i in 4:
		await process_frame
	_check((crown.material_override as StandardMaterial3D).albedo_texture == MoundKing.texture("crown_1")
			and absf((k.get_node("Tipper") as Node3D).rotation.x) > 0.01, "a hit cracks the crown and jolts him back")
	k.topple()
	await create_timer(1.6).timeout
	_check(k.fallen and not (k.get_node("Tipper") as Node3D).visible, "defeated: he topples back and crumbles")
	k.stand_up()
	_check(not k.fallen and (k.get_node("Tipper") as Node3D).visible, "and stands again if the fight starts over")
	k.queue_free()


## Which of the boss hole's flags show, by cup.
func _shown_flags(cp: CombatPlay) -> Array:
	var out := []
	for i in cp.boss_flags.size():
		if (cp.boss_flags[i] as Node3D).visible:
			out.append(i)
	_check(cp.boss_flags.size() == cp._cups.size(), "a flag for each of the boss hole's cups")
	return out


## Casey (2026-12-21): a phase 1 shield stands above the slope by the tee,
## turned so a putt at him from the tee glances down the slope into zone 1.
func _test_slope_guard() -> void:
	var h := HoleData.load_json("res://holes/dungeon/c1_18_golfhalla.json")
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
	root.add_child(game)
	current_scene = game
	for i in 6:
		await physics_frame
	var cp: CombatPlay = game.combat
	var b := cp.rules as BossFight
	var guard := {}
	for e in b.enemies:
		if b.is_live(e) and e.kind == CombatRules.SHIELD and absf(e.pos.y - h.tee.y) < 0.05:
			guard = e
	_check(not guard.is_empty(), "a phase 1 shield stands up top by the tee, level with it")
	if guard.is_empty():
		game.queue_free()
		return
	var to: Vector3 = guard.pos - h.tee
	to.y = 0
	game.take_putt(to.normalized(), BallPhysics.speed_for_distance(to.length() + 6.0))
	var rested := [false]
	game.ball.came_to_rest.connect(func(): rested[0] = true)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 20000 and not rested[0]:
		await physics_frame
	var p: Vector3 = game.ball.global_position
	var down := false
	for e in (cp.rules as BossFight).enemies:
		if e.id == guard.id:
			down = not e.alive
	# Zone 1 is the low floor west of the slope (hole x < 9.5, a step down).
	_check(down and p.x < 9.5 and p.y < h.tee.y - 0.3,
			"a putt at him from the tee knocks him over and glances down the slope into zone 1 (rests at %.1f, %.1f, %.2f m down)" % [p.x, p.z, h.tee.y - p.y])
	game.queue_free()
	await process_frame


func _test_live() -> void:
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = HoleData.load_json("res://holes/boss_test.json")
	root.add_child(game)
	current_scene = game
	for i in 6:
		await physics_frame
	var cp: CombatPlay = game.combat
	var b := cp.rules as BossFight
	_check(b != null and cp.is_sealed() and game.ball.cups.is_empty(), "in play: a BossFight, every cup sealed")
	var live := 0
	var hidden := 0
	for e in b.enemies:
		var c := cp.cutouts[e.id] as Cutout
		if b.is_live(e):
			live += 1
			_check(c.visible, "phase 1 guard %d stands" % e.id)
		elif c.is_dormant():
			hidden += 1
	_check(live == 2 and hidden == 7, "other phases' guards and the co-op extra are put away (%d live, %d away)" % [live, hidden])
	_check(_shown_flags(cp) == [0], "only phase 1's flag shows (Casey: the other flags made the fight hard to read) %s" % [_shown_flags(cp)])
	var zone: Node3D = null
	for z in cp._marks_root.get_children():
		if int(z.get_meta("cells", 0)) > 0:
			zone = z
	_check(zone != null, "the sword sweep is drawn on the floor")
	_check(game.glance_text().contains("phase 1 of 3") and not game.glance_text().contains("Par"), "the HUD shows the boss pips and phase, and no par")
	var king := cp.boss_board
	_check(king != null and king.pose == MoundKing.RAISED and not king.standing,
			"the Mound-King sits on his throne, staff raised while his sweep is marked")
	var d := cp.rules.to_dict()
	d.phase = CombatRules.PHASE_ENEMY
	d.marks = []
	cp._sync_king(CombatRules.from_dict(d) as BossFight, cp.rules)
	_check(king.pose == MoundKing.FORWARD and CombatSound.played.has("sweep"), "and points it forward when the attack fires, with the sweep's sound")
	# His gate and the beacon follow the fight (a held gate and a beacon given to CombatPlay).
	var gate := MovingPart.create("gate", {"hold": "boss"}, Transform3D.IDENTITY, HoleTheme.get_theme("dungeon"))
	var beacon := Beacon.make(HoleTheme.get_theme("dungeon"))
	game.add_child(gate)
	game.add_child(beacon)
	cp.boss_gates = [gate]
	cp.beacons = [beacon]
	d = cp.rules.to_dict()
	d.boss.defeated = true
	d.boss.stage = BossFight.LANE
	cp._sync_king(CombatRules.from_dict(d) as BossFight, cp.rules)
	_check(gate.is_open() and not beacon.lit, "he falls: the gate opens, the beacon waits for the last cup")
	_check(CombatSound.played.has("grind") and CombatSound.played.has("lift") and CombatSound.played.has("crumble"),
			"with the gate grinding, the corruption lifting and him crumbling (%s)" % [CombatSound.played])
	d.phase = CombatRules.PHASE_FINISHED
	cp._sync_king(CombatRules.from_dict(d) as BossFight, cp.rules)
	_check(beacon.lit and CombatSound.last_played == "catch", "the last cup sunk: the beacon is lit (and catches with a whoomp)")
	cp._sync_king(cp.rules as BossFight, null)
	_check(not gate.is_open(), "the fight from the start: the gate is shut again")
	beacon.douse()
	cp.boss_gates = []
	cp.beacons = []
	gate.queue_free()
	beacon.queue_free()
	for e in b.live_guards():
		cp.referee.rules.knock(e.id)
		(cp.cutouts[e.id] as Cutout).knock_down()
	for i in 3:
		await physics_frame
	var cup1: Vector3 = b.stage_cup(1)
	_check(game.ball.cups.size() == 1 and CombatRules._flat(game.ball.cups[0], cup1) < 0.05, "guards down: only phase 1's cup opens")
	game.ball.place(cup1 + Vector3(0, 0, 0.8))
	for i in 3:
		await physics_frame
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(0.8))
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 15000 and (cp.rules as BossFight).stage == 1:
		await physics_frame
	for i in 6:
		await physics_frame
	b = cp.rules as BossFight
	var step: Vector3 = b.plan.steps[1]
	_check(b.stage == 2 and not game.is_holed and CombatRules._flat(game.ball.global_position, step) < 0.1,
			"holing it lands the hit: our ball is out on the rune step, ready to putt (stage %d)" % b.stage)
	var caster_up := false
	for e in b.enemies:
		if b.is_live(e) and (cp.cutouts[e.id] as Cutout).visible:
			caster_up = true
	_check(caster_up and game.ball.cups.is_empty() and game.can_putt(), "phase 2's guards stand and its cup is sealed")
	_check(king.cracks == 1, "his crown has one crack")
	_check(_shown_flags(cp) == [1], "and only phase 2's flag shows now %s" % [_shown_flags(cp)])
	game.queue_free()
	await process_frame
