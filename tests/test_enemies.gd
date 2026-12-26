extends SceneTree
## Combat phase 2 variety tests:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_enemies.gd
## The patroller (slides along its track, purple strip, hits and nudges a
## ball aside, turns back at the end), the shield wall (yellow push, no
## damage; off an edge costs a heart), the troll bowler (red lane every other
## round), green heal spots (limited charges), recovery items (Mead Horn,
## Brazier: heal only), hole objects and the builder palette, the
## generator's plan by progress and healing placement, the pictures, and
## real play in main.tscn: a shield wall shoves the resting ball and a
## patroller steps along its track.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_patroller()
	_test_shield()
	_test_bowler()
	_test_heal_spot()
	_test_items()
	_test_hole_objects()
	_test_generator()
	_test_level_spots()
	_test_pictures()
	await _test_board_height()
	await _test_live()
	await _test_seam_lane()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


const CUP := Vector3(0, 0, -10)


func _rules(enemies: Array, hearts := 3, items: Array = [], spots: Array = []) -> CombatRules:
	var r := CombatRules.new()
	r.setup([{"id": 1, "name": "A"}, {"id": 5, "name": "B"}], Vector3.ZERO, CUP, 3, enemies, hearts,
			CombatRules.Clear.HOLE_OUT, items, spots)
	r.start()
	return r


## Both golfers shoot (A to `a`, B to `b`) and the enemy phase runs.
func _round(r: CombatRules, a: Vector3, b: Vector3) -> void:
	r.shot_done(1, r.round, a, false)
	r.shot_done(5, r.round, b, false)
	r.enemy_phase()


func _test_patroller() -> void:
	var r := _rules([{"id": 2, "kind": CombatRules.PATROLLER, "pos": Vector3(0, 0, -3), "r": 0, "travel": 1.5}])
	var m: Dictionary = r.marks[0]
	_check(m.kind == "strip" and m.color == "purple" and (m.to as Vector3).distance_to(Vector3(0.5, 0, -3)) < 0.001,
			"the patroller marks a purple strip to its next stop, half a metre along its track")
	_round(r, Vector3(0, 0, -1), Vector3(0.5, 0, -3))
	var b := r.player(5)
	_check(b.hearts == 2 and absf(b.pos.z + 3.0) > CombatRules.PATROL_WIDTH / 2 and absf(b.pos.x - 0.5) < 0.001,
			"a ball on its path loses a heart and is nudged aside, out of its way (%s)" % b.pos)
	_check(r.hits.any(func(h): return h.player == 5 and h.has("to")) and r.player(1).hearts == 3, "the other ball is untouched")
	_check(r.enemy(2).pos.distance_to(Vector3(0.5, 0, -3)) < 0.001, "then it steps along its track")
	r.next_round()
	_check((r.marks[0].to as Vector3).distance_to(Vector3(0, 0, -3)) < 0.001,
			"at the end of its track (0.75 m out) it turns back")
	var turned := _rules([{"id": 2, "kind": CombatRules.PATROLLER, "pos": Vector3(0, 0, -3), "r": 90, "travel": 1.0}])
	_check((turned.marks[0].to as Vector3).distance_to(Vector3(0, 0, -3.5)) < 0.001,
			"turned 90 degrees, its track turns with it (it never turns to face anyone)")
	var walled := _rules([{"id": 2, "kind": CombatRules.PATROLLER, "pos": Vector3(0, 0, -3), "r": 0, "travel": 1.5}])
	walled.slide_fn = func(from: Vector3, dir: Vector3, dist: float) -> Dictionary:
		var d := minf(dist, 0.3) if dir.x > 0.0 else dist   # a rail 0.3 m to the east
		return {"pos": from + dir * d, "dist": d, "fell": false}
	walled._mark()
	_check((walled.marks[0].to as Vector3).distance_to(Vector3(-0.5, 0, -3)) < 0.001, "a rail in the way turns it back early")


func _test_shield() -> void:
	var r := _rules([{"id": 3, "kind": CombatRules.SHIELD, "pos": Vector3(0, 0, -3), "r": 0}])
	var m: Dictionary = r.marks[0]
	_check(m.color == "yellow" and m.effect == "push" and (m.push_dir as Vector3).distance_to(Vector3(0, 0, 1)) < 0.001,
			"the shield wall marks a yellow push strip in front of it")
	_round(r, Vector3(0, 0, -2.6), Vector3(1.0, 0, -2.6))
	var a := r.player(1)
	_check(a.hearts == 3 and absf(a.pos.z - (-2.6 + CombatRules.PUSH_DIST)) < 0.001, "a ball in front is shoved a metre away, no heart lost")
	_check(is_equal_approx(r.player(5).pos.z, -2.6), "a ball beside the wall stays put")
	var edge := _rules([{"id": 3, "kind": CombatRules.SHIELD, "pos": Vector3(0, 0, -3), "r": 0}])
	edge.slide_fn = func(from: Vector3, _dir: Vector3, dist: float) -> Dictionary:
		return {"pos": from, "dist": 0.4 if dist > 0.8 else dist, "fell": dist > 0.8}
	_round(edge, Vector3(0, 0, -2.6), Vector3(0, 0, -1))
	_check(edge.player(1).hearts == 3 and edge.player(1).strokes == 2 and is_equal_approx(edge.player(1).pos.z, -2.6),
			"shoved off an edge: a stroke and no heart, and the ball stays where it rested")
	var pit := _rules([{"id": 3, "kind": CombatRules.SHIELD, "pos": Vector3(0, 0, -3), "r": 0}])
	pit.slide_fn = func(from: Vector3, _dir: Vector3, dist: float) -> Dictionary:
		return {"pos": from, "dist": 0.4 if dist > 0.8 else dist, "fell": dist > 0.8, "trap": dist > 0.8}
	_round(pit, Vector3(0, 0, -2.6), Vector3(0, 0, -1))
	_check(pit.player(1).hearts == 2 and pit.player(1).strokes == 2, "shoved into a trap: a stroke and a heart")
	var last := _rules([{"id": 3, "kind": CombatRules.SHIELD, "pos": Vector3(0, 0, -3), "r": 0}])
	last.slide_fn = edge.slide_fn
	last.player(1).strokes = last.stroke_limit() - 2
	_round(last, Vector3(0, 0, -2.6), Vector3(0, 0, -1))
	_check(last.player(1).picked_up and last.player(1).strokes == last.stroke_limit() and last.player(1).hearts == 2,
			"a shove that brings the last stroke picks the ball up at the stroke limit")


func _test_bowler() -> void:
	var r := _rules([{"id": 4, "kind": CombatRules.BOWLER, "pos": Vector3(0, 0, -6), "r": 0}])
	var m: Dictionary = r.marks[0]
	_check(m.color == "red" and m.get("boulder", false) and absf(m.b.x) < 0.001 and m.b.z > -1.0 and m.b.z <= -0.39,
			"the troll bowler marks a red lane straight out in front of it, stopping short of the tee (ends at z %.2f)" % m.b.z)
	_round(r, Vector3(0, 0, -3), Vector3(0.5, 0, -3))
	_check(r.player(1).hearts == 2 and r.player(5).hearts == 3, "the boulder hits the ball in its lane, not the one beside it")
	r.next_round()
	_check(r.marks.is_empty(), "the next round it fetches a new boulder: no lane")
	_round(r, Vector3(0, 0, -3), Vector3(0.5, 0, -3))
	r.next_round()
	_check(r.marks.size() == 1, "and the round after that it bowls again")


func _test_heal_spot() -> void:
	var r := _rules([], 3, [], [{"id": 7, "pos": Vector3(0, 0, -3), "charges": 2}])
	_check(r.marks.is_empty(), "a heal spot stays dark while nobody is hurt")
	r.player(5).hearts = 1
	r._mark()
	_check(r.marks.size() == 1 and r.marks[0].color == "green", "once someone is hurt it marks a green zone")
	_round(r, Vector3(0.2, 0, -3), Vector3(0.1, 0, -3.2))
	_check(r.player(5).hearts == 2 and r.player(1).hearts == 3 and r.spots[0].charges == 1,
			"a hurt golfer resting inside gains a heart (never above the most), one charge used")
	r.next_round()
	_round(r, Vector3(0.2, 0, -3), Vector3(0.1, 0, -3.2))
	_check(r.player(5).hearts == 3 and r.spots[0].charges == 0, "second charge")
	r.player(5).hearts = 1
	r.next_round()
	_check(r.marks.is_empty(), "used up, it heals no more")


func _test_items() -> void:
	var r := _rules([], 3, [{"id": 8, "kind": CombatRules.MEAD, "pos": Vector3(0, 0, -2)}])
	r.shot_done(1, 1, Vector3(0.3, 0, -2), false)
	_check(not r.items[0].taken, "a golfer at full hearts leaves the Mead Horn for someone who needs it")
	r.player(5).hearts = 1
	r.shot_done(5, 1, Vector3(-0.3, 0, -2.2), false)
	_check(r.items[0].taken and r.player(5).hearts == 3, "a hurt golfer stopping by it drinks: hearts full")
	var b := _rules([], 3, [{"id": 9, "kind": CombatRules.BRAZIER, "pos": Vector3(0, 0, -2)}])
	b.player(5).hearts = 1
	b.shot_done(1, 1, Vector3(0.2, 0, -2), false)
	_check(b.items[0].taken and b.player(5).hearts == 3, "the Brazier refills every living golfer, lit by anyone")
	var d := CombatRules.from_dict(b.to_dict())
	_check(d.items.size() == 1 and d.items[0].taken, "items travel with the state")


func _hole_with_all() -> HoleData:
	var h := HoleData.load_json("res://holes/test_hole.json")
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.PATROLLER, "pos": Vector3(0, 0, -4.6), "r": 0, "travel": 1.0}))
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.SHIELD, "pos": Vector3(0, 0, -3.2), "r": 0}))
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.BOWLER, "pos": Vector3(0.6, 0, -5.4), "r": 0}))
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.MEAD, "pos": Vector3(-0.6, 0, -1.2)}))
	var heal := CombatRules.enemy_object({"kind": "heal_spot", "pos": Vector3(0.5, 0, -1.0)})
	heal.params["charges"] = 2
	h.objects.append(heal)
	return h


func _test_hole_objects() -> void:
	for t in ["patroller", "shield_wall", "troll_bowler", "heal_spot", "mead_horn", "brazier"]:
		_check(HoleEdit.OBJECTS.has(t), "%s is on the builder's Objects palette" % t)
	var h := HoleData.from_json(_hole_with_all().to_json())
	var en := CombatRules.enemies_from_hole(h)
	_check(en.size() == 3 and en[0].kind == CombatRules.PATROLLER and is_equal_approx(float(en[0].travel), 1.0),
			"enemies come from the saved hole, with the patroller's track length")
	_check(CombatRules.items_from_hole(h).size() == 1 and CombatRules.spots_from_hole(h).size() == 1, "and the Mead Horn and heal spot")
	var root3 := Node3D.new()
	root.add_child(root3)
	var built := HoleBuilder.build(h, root3, HoleTheme.get_theme("dungeon"))
	_check(built.enemies.size() == 3 and built.pickups.size() == 2 and root3.find_child("PatrolTrack", true, false) != null,
			"HoleBuilder builds the cutouts, the pickups and the patroller's track groove")
	var pk: Pickup = built.pickups.values()[0]
	_check(pk.find_children("*", "CollisionObject3D", true, false).is_empty(), "pickups have no collision: the ball rolls through")
	root3.queue_free()
	var plain := HolePlanner.new(HoleData.load_json("res://holes/test_hole.json")).obstacles.size()
	_check(HolePlanner.new(h).obstacles.size() == plain + 3, "the planner sees the three new boards as obstacles")


func _test_generator() -> void:
	var rng := RandomNumberGenerator.new()
	var count := [{}, {}]
	for k in 2:
		rng.seed = 7
		for i in 600:
			var plan := HoleGenerator.combat_plan(0.0 if k == 0 else 1.0, rng)
			for kind in plan.kinds:
				count[k][kind] = int(count[k].get(kind, 0)) + 1
			for x in ["heal", "mead"]:
				if plan[x]:
					count[k][x] = int(count[k].get(x, 0)) + 1
	for kind in [CombatRules.PATROLLER, CombatRules.SHIELD, CombatRules.BOWLER]:
		_check(not count[0].has(kind) and int(count[1].get(kind, 0)) > 20, "%s: none early, some late (%d)" % [kind, int(count[1].get(kind, 0))])
	_check(int(count[1].get("heal", 0)) > 40 and int(count[1].get("mead", 0)) > 30,
			"late holes sometimes get a heal spot or a Mead Horn (%d, %d of 600)" % [int(count[1].get("heal", 0)), int(count[1].get("mead", 0))])
	var h: HoleData = null
	for s in range(1, 30):
		h = HoleGenerator.generate(3, s, 20, 0.0)
		if h:
			h.objects = h.objects.filter(func(o): return not (o.type in HoleBuilder.ENEMY_TYPES or o.type in HoleBuilder.PICKUP_TYPES))
			var planner := HolePlanner.new(h)
			var put := CombatRules.place_extras(h, 3, [CombatRules.MEAD], [], planner)
			if put.is_empty():
				continue
			var p: Vector3 = put[0].pos
			_check(CombatRules._flat(p, h.tee) >= 1.8 and CombatRules._flat(p, h.cup) >= 1.8, "the Mead Horn goes away from tee and cup")
			var line := HolePlanner.new(h).next_shot(h.tee)
			_check(not line.is_empty() and CombatRules._flat(p, line.target) > 0.5, "and off the first planned putt's stop")
			break


func _test_pictures() -> void:
	for kind in [CombatRules.PATROLLER, CombatRules.SHIELD, CombatRules.BOWLER]:
		var img: Image = (Cutout.textures(kind)[0] as ImageTexture).get_image()
		var foot := 0
		for x in img.get_width():
			if img.get_pixel(x, img.get_height() - 4).a > 0.9:
				foot += 1
		_check(img.get_pixel(0, 0).a < 0.1 and foot > img.get_width() / 8,
				"%s picture: clear corner, painted down to its foot" % kind)


## The board the ball meets is as tall as the picture (Casey, 2026-12-13: a
## jumping ball flew through the top half of a cutout): a ball in the air
## just under the picture's top bounces back, one just over it flies past.
func _test_board_height() -> void:
	var floor := StaticBody3D.new()
	var fcs := CollisionShape3D.new()
	var fbox := BoxShape3D.new()
	fbox.size = Vector3(6, 0.1, 6)
	fcs.shape = fbox
	floor.add_child(fcs)
	floor.position = Vector3(40, -0.05, 0)
	root.add_child(floor)
	for kind in HoleBuilder.ENEMY_TYPES:
		var top := Cutout.height_of(kind)
		var pic := Cutout.picture_size(kind)
		_check(top > 0.45 and top <= Cutout.LIFT + pic.y + 0.001,
				"%s board stands %.2f m, up to its picture's top (picture %.2f m)" % [kind, top, Cutout.LIFT + pic.y])
		var c := Cutout.make(0, kind)
		c.position = Vector3(40, 0, 0)
		root.add_child(c)
		var under := await _air_shot(top - 0.06)
		var over := await _air_shot(top + 0.03)
		_check(not under and over, "%s: a flying ball just under its top bounces off, just over flies past" % kind)
		c.queue_free()
	floor.queue_free()
	await physics_frame


## Fires a ball level at a cutout at (40, 0, 0) from in front at height
## `h` (6 m/s): true when it got through to the far side.
func _air_shot(h: float) -> bool:
	var ball := GolfBall.new()
	ball.out_of_bounds_y = -5.0
	root.add_child(ball)
	ball.place(Vector3(40, 0, 0.35))
	for i in 3:
		await physics_frame
	ball.putt(Vector3(0, 0, -1), 6.0, 20.0)
	ball.global_position.y = h + 0.0125 + GolfBall.RADIUS   # it falls ~1 cm on the way
	for i in 40:
		await physics_frame
		if ball.global_position.z < -0.3 or ball.linear_velocity.z > 0.5:
			break
	var through := ball.global_position.z < -0.1
	ball.queue_free()
	await physics_frame
	return through


func _test_live() -> void:
	var old := [CombatReferee.enemy_phase_time, CombatReferee.settle_time]
	CombatReferee.enemy_phase_time = 0.6
	CombatReferee.settle_time = 0.05
	var h := HoleData.load_json("res://holes/test_hole.json")
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.SHIELD, "pos": Vector3(0, 0, -3.2), "r": 0}))
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.PATROLLER, "pos": Vector3(0, 0, -4.8), "r": 0, "travel": 1.0}))
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
	root.add_child(game)
	current_scene = game
	for i in 5:
		await physics_frame
	var cp: CombatPlay = game.combat
	var t0 := Time.get_ticks_msec()
	while cp.rules == null or cp.rules.marks.size() < 2:
		await physics_frame
		if Time.get_ticks_msec() - t0 > 5000:
			break
	_check(cp.rules.marks.size() == 2 and cp.mark_count() == 2, "both enemies marked their strips")
	var shield: Dictionary = cp.rules.marks.filter(func(m): return m.color == "yellow")[0]
	_check(float(shield.a.z) > -3.2 and float(shield.b.z) - float(shield.a.z) > 0.5, "the yellow strip lies in front of the wall")
	var planner := HolePlanner.new(h)
	game.take_putt(Vector3.FORWARD, planner.speed_for(Vector2(0, 0), Vector2(0, -2.7)))
	t0 = Time.get_ticks_msec()
	var rest := Vector3.INF
	while cp.rules.round < 2 and Time.get_ticks_msec() - t0 < 15000:
		if cp.rules.phase == CombatRules.PHASE_ENEMY and rest == Vector3.INF:
			rest = cp.rules.hits[0].get("to", Vector3.INF) if not cp.rules.hits.is_empty() else Vector3.ZERO
		await physics_frame
	var at: Vector3 = game.ball.global_position
	_check(rest != Vector3.INF and rest != Vector3.ZERO and at.z > -2.0 and cp.rules.player(1).hearts == 3,
			"the wall shoved the resting ball about a metre back towards the tee, no heart lost (ball at %s)" % at)
	var pat: Cutout = cp.cutouts[h.objects.size() - 1]
	for i in 30:
		await physics_frame
	_check(absf(pat.global_position.x - 0.5) < 0.02 and pat.facing().distance_to(Vector3(0, 0, 1)) < 0.01,
			"the patroller slid half a metre along its track, still facing the same way")
	game.queue_free()
	await process_frame
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]


## Enemies stand on level floor only: one saved over a dip or a bowl hovered
## at the tile's height and the ball rolled under it (Casey, 2026-12-20).
func _test_level_spots() -> void:
	print("Enemies keep off dips, bowls and mounds")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for shape in ["room_dip", "room_mound", "bowl"]:
		var h := HoleData.new()
		h.add_tile("tee", 0, 0, 0)
		for z in range(-1, -4, -1):
			for x in range(-1, 2):
				h.add_tile(shape if Vector2i(x, z) == Vector2i(0, -2) else ("room_cup" if Vector2i(x, z) == Vector2i(1, -3) else "plaza"), x, 0, z)
		h.refresh()
		var planner := HolePlanner.new(h)
		var lay := HoleLayout.new(h)
		var mid := Vector2(0, -2) * TileCatalog.CELL
		var s := CombatRules._spot_in_cell(planner, Vector3(mid.x, planner.floor_y(mid), mid.y), rng)
		var flat := s != Vector3.INF and absf(lay.floor_at(Vector2(s.x, s.z)) - s.y) < 0.012 and is_zero_approx(s.y) and Vector2(s.x, s.z).distance_to(mid) > 0.7
		if shape == "bowl":
			_check(s == Vector3.INF or flat, "nothing stands in a bowl")
		else:
			_check(flat, "in a room with a %s in the middle it stands in a corner, on level floor" % ("dip" if shape == "room_dip" else "mound"))
		var on_floor := true
		var n := 0
		for seed in 12:
			for e in CombatRules.place_enemies(h, seed, [CombatRules.SLIME, CombatRules.SLIME, CombatRules.SLIME], planner):
				n += 1
				on_floor = on_floor and CombatRules.level_floor(planner, Vector2(e.pos.x, e.pos.z), CombatRules.enemy_object(e).y * TileCatalog.STEP)
		_check(n > 0 and on_floor, "every enemy placed on that hole stands on the floor it is saved at (%d placed)" % n)
	var lane := HoleData.new()
	lane.add_tile("tee", 0, 0, 0)
	lane.add_tile("straight", 0, 0, -1)
	lane.add_tile("dip", 0, 0, -2)
	lane.add_tile("straight", 0, 0, -3)
	lane.add_tile("cup", 0, 0, -4)
	lane.refresh()
	var lp := HolePlanner.new(lane)
	var dip := Vector2(0, -2) * TileCatalog.CELL
	_check(CombatRules._spot_in_cell(lp, Vector3(dip.x, lp.floor_y(dip), dip.y), rng) == Vector3.INF, "and none beside a dip in a lane, where there is no level floor")


## A lane crossing a cell edge of an open room runs its full length: a floor
## ray down a seam of the baked floor's triangles used to slip through, so the
## troll's lane on Troll Hall stopped 0.7 m out as if the floor ended there.
func _test_seam_lane() -> void:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0)
	for z in range(-1, -5, -1):
		for x in range(-2, 3):
			h.add_tile("room_cup" if Vector2i(x, z) == Vector2i(-2, -4) else "plaza", x, 0, z)
	h.refresh()
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
	root.add_child(game)
	current_scene = game
	for i in 5:
		await physics_frame
	var cp: CombatPlay = game.combat
	var r: Dictionary = cp.slide(Vector3(3.75, 0, -6), Vector3.LEFT, 6.0)
	_check(not r.fell and absf(float(r.dist) - 6.0) < 0.01,
			"a lane across the room's cell edges runs its full 6 m (got %.2f m, fell %s)" % [float(r.dist), r.fell])
	game.queue_free()
	await process_frame
