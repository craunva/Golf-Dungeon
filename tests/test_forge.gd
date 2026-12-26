extends SceneTree
## The Club Forge's hazards (chapter 5, 2026-12-24):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_forge.gd
## Conveyor belts carry a ball along (up a ramp too) and the planner aims
## over them; trip hammers block the lane while down, let a ball through
## while up and bat one out from under them; bellows puff on a rhythm; the
## bellows dwarf blows a resting ball off its line, and a belt takes it on.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_belt_data()
	_test_hammer_cycle()
	_test_puff()
	_test_dwarf_rules()
	_test_plans()
	_test_fight()
	_test_floor()
	await _test_dwarf_live()
	await _test_fight_live()
	await _test_hammer_on_ball()   # at the real pace: the parts' clock counts physics frames
	var old := HoleBot.speed_up(4)
	await _test_belt_roll()
	await _test_planner()
	HoleBot.restore(old)
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## A green three cells wide and `cells` long north of the tee.
func _green(cells: int) -> HoleData:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0)
	for z in range(1, cells + 1):
		for x in [-1, 0, 1]:
			h.add_tile("plaza", x, 0, -z)
	h.refresh()
	return h


## Builds `h`, putts from `from` and returns the ball where it came to rest
## (or after `most` seconds). `at_time` is the parts' clock at the putt.
func _putt(h: HoleData, from: Vector3, dir: Vector3, speed: float, at_time := 0.0, most := 20.0) -> Dictionary:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.size = Vector2i(4, 4)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	var world := Node3D.new()
	vp.add_child(world)
	var built := HoleBuilder.build(h, world)
	var ball := GolfBall.new()
	world.add_child(ball)
	ball.out_of_bounds_y = -2.0
	ball.cups = built.cups
	ball.wind = built.wind
	ball.place(from)
	MovingPart.clock_origin = Engine.get_physics_frames() - roundi(at_time * 90.0) + 6
	for i in 6:
		await physics_frame
	var top := 0.0
	if speed > 0.0:
		ball.putt(dir, speed)
	await physics_frame
	var t := 0.0
	while t < most and (speed <= 0.0 or not ball.at_rest):
		await physics_frame
		t += 1.0 / 90.0
		top = maxf(top, ball.linear_velocity.length() if not ball.freeze else 0.0)
	var out := {"p": ball.global_position, "rest": ball.at_rest, "t": t, "top": top, "built": built}
	vp.queue_free()
	return out


func _test_belt_data() -> void:
	var h := _green(4)
	h.add_object("belt", 0, 0, -2, 270, {"size": [1.0, 4.0], "speed": 0.9})
	var f := WindField.from_hole(h)
	_check(f != null and f.lanes.is_empty() and f.belts.size() == 1 and (f.belts[0].dir as Vector2).is_equal_approx(Vector2(1, 0)), "a belt turned 270 runs east, and is no wind")
	_check(not f.belt_at(Vector2(1.9, -4.4)).is_empty() and f.belt_at(Vector2(0, -4.6)).is_empty(), "its size is [across, along]")
	var back := HoleData.from_json(h.to_json())
	_check(back.load_warnings.is_empty() and is_equal_approx(float(WindField.from_hole(back).belts[0].speed), 0.9), "a belt saves and loads with its speed")
	f.set_belt(0, Vector2(-1, 0), 1.2)
	_check((f.belts[0].dir as Vector2).is_equal_approx(Vector2(-1, 0)) and f.rev == 1, "a belt can be thrown into reverse")


func _test_hammer_cycle() -> void:
	var m := MovingPart.create("hammer", {"period": 4.0, "lift": 0.5, "down": 0.4}, Transform3D.IDENTITY, HoleTheme.get_theme("dungeon"))
	var up := 0
	for i in 100:
		if m.offset_at(i * 0.04).y > 0.06:
			up += 1
	_check(is_zero_approx(m.offset_at(0.8).y) and is_equal_approx(m.offset_at(3.4).y, 0.5) and up > 48 and up < 62,
			"a hammer lies on the lane, is hauled up and hangs (clear of a ball %d%% of its cycle)" % up)
	m.free()


func _test_puff() -> void:
	var h := _green(4)
	h.add_object("wind", 0, 0, -2, 0, {"size": [2.0, 4.0], "strength": 1.2, "pulse": [4.0, 0.5, 0.0], "bellows": true})
	var f := WindField.from_hole(h)
	_check(is_equal_approx(WindField.puff(f.lanes[0], 1.0), 1.0) and is_zero_approx(WindField.puff(f.lanes[0], 3.0)), "bellows blow for their share of the cycle and rest for the remainder")
	_check(f.accel2(Vector2(0, -4)) == Vector2.ZERO and not f.in_lane(Vector2(0, -4)), "the planner putts between the puffs: a lane that puffs counts as still")


func _test_belt_roll() -> void:
	# Along: a soft putt onto the belt rides it to its far end.
	var h := _green(6)
	h.add_object("belt", 0, 0, -3, 0, {"size": [2.0, 6.0], "speed": 0.9})   # from 3 m to 9 m
	var soft := await _putt(h, Vector3(0, 0, -2.4), Vector3.FORWARD, 1.0)
	_check(soft.rest and soft.p.z < -9.0 and soft.p.z > -10.2, "a soft putt onto a belt is carried to its end (%.2f m)" % -soft.p.z)
	var back := _green(6)
	back.add_object("belt", 0, 0, -3, 180, {"size": [2.0, 6.0], "speed": 0.9})
	var weak := await _putt(back, Vector3(0, 0, -2.4), Vector3.FORWARD, 1.6)
	_check(weak.rest and weak.p.z > -3.0, "a belt running back returns a putt too soft to cross it (%.2f m)" % -weak.p.z)
	# Up a ramp.
	var r := HoleData.new()
	r.add_tile("tee", 0, 0, 0)
	r.add_tile("plaza", 0, 0, -1)
	r.add_tile("ramp", 0, 0, -2)
	r.add_tile("plaza", 0, 1, -4)
	r.add_tile("plaza", 0, 1, -5)
	r.refresh()
	r.add_object("belt", 0, 0, -2, 0, {"size": [1.2, 3.0], "speed": 0.9, "offset": [0, 0]})
	var climbed := await _putt(r, Vector3(0, 0, -1.4), Vector3.FORWARD, 1.5)
	_check(climbed.rest and climbed.p.y > TileCatalog.STEP - 0.05, "a belt carries a ball up a ramp it was hit too softly to climb (%s)" % climbed.p.snapped(Vector3.ONE * 0.01))


func _test_hammer_on_ball() -> void:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0)
	for z in range(1, 5):
		h.add_tile("plaza", 0, 0, -z)
	h.refresh()
	h.add_object("hammer", 0, 0, -2, 0, {"size": [1.7, 0.3, 0.4], "lift": 0.5, "down": 0.45, "period": 4.0, "span": 2.0})
	# Down at 0..1.8 s: stopped. Up at 2.8..3.8 s: through.
	var shut := await _putt(h, Vector3(0, 0, -2.5), Vector3.FORWARD, 2.6, 0.2)
	var open := await _putt(h, Vector3(0, 0, -2.5), Vector3.FORWARD, 2.6, 2.7)
	_check(shut.p.z > -3.8 and open.p.z < -4.4, "a hammer on the lane sends a putt back, a raised one lets it by (%.2f m, %.2f m)" % [-shut.p.z, -open.p.z])
	# Lying a little beyond the middle, struck.
	var lying := await _putt(h, Vector3(0, 0, -4.1), Vector3.FORWARD, 0.0, 3.0, 3.0)
	_check(lying.p.z < -4.6 and absf(lying.p.x) < 0.3 and lying.p.y < 0.1 and lying.top < 3.5,
			"a ball lying under it is batted out along the lane (%s, at most %.1f m/s)" % [lying.p.snapped(Vector3.ONE * 0.01), lying.top])


## The generator's own machine steps (ForgeSteps), on a profile made here.
## The bellows dwarf at (0, 0, -6), facing the tee.
func _dwarf(ball: Vector3) -> CombatRules:
	var r := CombatRules.new()
	r.setup([{"id": 1, "name": "A"}], Vector3.ZERO, Vector3(0, 0, -12), 3,
			[{"id": 2, "kind": CombatRules.BELLOWS_DWARF, "pos": Vector3(0, 0, -6), "r": 0}])
	r.start()
	r.shot_done(1, r.round, ball, false)
	r.enemy_phase()
	return r


func _test_dwarf_rules() -> void:
	print("The bellows dwarf")
	var r := _dwarf(Vector3(0.4, 0, -4.4))
	var p: Dictionary = r.player(1)
	var out := Vector2(0.4, 1.6).normalized() * CombatRules.PUFF_PUSH
	_check(Vector2(p.pos.x - 0.4, p.pos.z + 4.4).distance_to(out) < 0.01 and p.hearts == CombatRules.DEFAULT_HEARTS,
			"a ball resting in his cone is blown straight away from him, and it costs no heart")
	for spot: Vector3 in [Vector3(0, 0, -7), Vector3(1.6, 0, -4.8), Vector3(0, 0, -6 + CombatRules.PUFF_RADIUS + 0.2)]:
		_check(_dwarf(spot).player(1).pos == spot, "behind him, beside the cone and past its end a ball lies still (%s)" % spot)
	var near := CombatRules.new()
	near.setup([{"id": 1, "name": "A"}], Vector3.ZERO, Vector3(0, 0, -12), 3,
			[{"id": 2, "kind": CombatRules.BELLOWS_DWARF, "pos": Vector3(0, 0, -2), "r": 0}])
	near.start()
	_check(near.marks.size() == 1 and not CombatRules.in_mark(near.marks[0], Vector3.ZERO), "his puff never reaches the tee")
	var edge := _dwarf(Vector3(0, 0, -20))
	edge.next_round()
	edge.slide_fn = func(from: Vector3, dir: Vector3, _d: float) -> Dictionary: return {"pos": from + dir * 0.3, "dist": 0.3, "fell": true}
	edge.shot_done(1, edge.round, Vector3(0, 0, -4.5), false)
	edge.enemy_phase()
	_check(edge.player(1).hearts == CombatRules.DEFAULT_HEARTS - 1 and edge.player(1).pos == Vector3(0, 0, -4.5), "blown over an edge: a heart, and the ball is put back")


## In the game: the puff rolls the ball onto a belt, which takes it to its end.
func _test_dwarf_live() -> void:
	print("The bellows dwarf in play")
	var h := _green(6)
	h.add_tile("cup", 0, 0, -7)
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.BELLOWS_DWARF, "pos": Vector3(-1.2, 0, -4 * TileCatalog.CELL), "r": 90}))
	h.add_object("belt", 1, 0, -4, 180, {"size": [0.8, 2.0], "speed": 0.8})
	h.refresh()
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
	root.add_child(game)
	current_scene = game
	for i in 8:
		await physics_frame
	var cp: CombatPlay = game.combat
	var z := -4 * TileCatalog.CELL
	var at := Vector3(0.2, 0, z)
	var belt: Dictionary = game.ball.wind.belts[0]
	_check(cp.cutouts.size() == 1 and cp.mark_count() == 1, "he stands on the hole with his cone marked")
	var c := cp.carry(Vector3(belt.c.x, 0, z))
	_check(not c.fell and c.pos.z > z + 0.9 and game.ball.wind.belt_at(Vector2(c.pos.x, c.pos.z), 0.0).is_empty(), "a ball left on a belt rides to its end (%s)" % c.pos)
	game.ball.place(at)
	cp.referee.shot_done(cp.my_id(), cp.rules.round, at, false)
	for i in 200:
		await physics_frame
		if cp.rules.round > 1:
			break
	var me := cp.rules.player(cp.my_id())
	_check(me.pos.x > 0.9 and me.pos.z > z + 0.9, "his puff rolls the ball onto the belt and it is carried on (%s)" % me.pos)
	_check((game.ball.global_position - me.pos).length() < 0.05 and me.hearts == CombatRules.DEFAULT_HEARTS, "the ball lies where the rules have it, no heart lost")
	game.queue_free()
	await process_frame


func _test_plans() -> void:
	print("Generated machines")
	var plan := {"name": "t", "guards": [3, 3], "steps": [["lead", {"n": 1, "turn": 0.0}], ["machines", {"n": 2, "kinds": ["hammer"]}], ["machines", {"n": 1, "kinds": ["bellows"]}]],
			"cup": ["chamber", {"w": 4, "d": 4, "decor": ["line"], "cup": "far"}], "par": [2, 5]}
	var opts := {"profile": {"name": "t", "theme": "forge", "plans": [plan]}, "plan": plan, "t": 0.8}
	var made := 0
	var whole := 0
	var on_belt := 0
	for s in 3:
		var h := HoleGenerator.generate(4, 100 + s, HoleGenerator.DEFAULT_ATTEMPTS, 0.7, null, false, opts)
		if h == null:
			continue
		made += 1
		var kinds := h.objects.map(func(o): return String(o.type))
		if kinds.count("hammer") == 2 and kinds.count("belt") == 1 and kinds.count("wind") == 1 and HoleValidator.check(h).ok:
			whole += 1
		var field := WindField.from_hole(h)
		for o in h.objects:
			if String(o.type) in HoleBuilder.ENEMY_TYPES:
				var at := HoleBuilder.object_point(o)
				on_belt += 0 if field.belt_at(Vector2(at.x, at.z)).is_empty() else 1
	_check(made == 3 and whole == 3, "a plan's hammers, belt and bellows are on every hole it makes (%d of %d of 3)" % [whole, made])
	_check(on_belt == 0, "and no enemy stands on a belt")


## The Forge-Master's rules (ForgeFight) on the hole as its tool lays it (not
## the saved one, which may be edited by hand).
func _boss_hole() -> HoleData:
	return (load("res://tools/make_forge_masters_floor.gd") as GDScript).call("make")


func _test_fight() -> void:
	print("The Forge-Master's rules")
	var h := _boss_hole()
	_check(ForgeFight.is_forge(h) and HoleValidator.check(h, false).ok, "his floor is a whole boss hole of his kind")
	var plan := ForgeFight.forge_plan(h)
	_check((plan.warnings as Array).is_empty() and (plan.forge.belts as Array).size() == 4, "the plan has all it needs, and four belts")
	var ref := CombatReferee.new()
	ref.setup([{"id": 1, "name": "A"}], h)
	var r := ref.rules as ForgeFight
	_check(r != null and r.boss_title() == "Forge-Master", "the referee runs his fight")
	var field := WindField.from_hole(h)
	r.apply_belts(field)
	var first: Vector2 = field.belts[0].dir
	var slow := float(field.belts[0].speed)
	var rev := field.rev
	r.apply_belts(field)
	_check(field.rev == rev, "belts that already run right are left alone")
	r.stage_round = 2
	r.apply_belts(field)
	_check((field.belts[0].dir as Vector2).is_equal_approx(-first), "the next round they run the other way")
	r.stage = 3
	r.apply_belts(field)
	_check(float(field.belts[0].speed) > slow, "and faster in a later phase")
	# Blows to one side, the other, the middle; the pour in the middle, then round it.
	r.stage = 1
	var at := r.boss_pos()
	var struck := []
	for n in 3:
		r.stage_round = n + 1
		var m := r.boss_mark()
		var hits := []
		for deg in [40, 0, -40]:
			hits.append(CombatRules.in_mark(m, at + CombatRules.facing(deg) * 9.0))
		struck.append(hits)
	_check(struck == [[true, false, false], [false, false, true], [false, true, false]], "his blows go left, right and straight ahead (%s)" % [struck])
	r.stage = 2
	r.stage_round = 2
	var gale := r.boss_mark()
	var anvil: Vector3 = plan.blockers[0].pos
	var out := (anvil - at).normalized()
	_check(CombatRules.in_mark(gale, anvil - out * 1.0) and not CombatRules.in_mark(gale, anvil + out * 1.0), "a ball behind an anvil is sheltered from the bellows")
	r.stage = 3
	r.stage_round = 1
	var none := r.boss_mark().is_empty()
	r.stage_round = 2
	var inner := r.boss_mark()
	r.stage_round = 4
	var outer := r.boss_mark()
	var eye := r.eye_pos()
	_check(none and CombatRules.in_mark(inner, eye) and not CombatRules.in_mark(inner, eye + Vector3(8, 0, 0))
			and not CombatRules.in_mark(outer, eye) and CombatRules.in_mark(outer, eye + Vector3(8, 0, 0)), "the pour takes the middle, then all round it")
	var copy := CombatRules.from_dict(r.to_dict())
	_check(copy is ForgeFight and (copy as ForgeFight).belt_turn() == r.belt_turn(), "a co-op copy is his fight, its belts the same")
	r.stage = BossFight.LANE
	r.defeated = true
	r.apply_belts(field)
	var b: Dictionary = field.belts[0]
	_check(field.belt_at(b.c, b.y).is_empty(), "freed: the belts stand still and are floor")
	ref.free()


## The great hall's floors (ForgeCourse): paving beside a kerb, none beside an
## open rim, where the ball must fall in the melt.
func _test_floor() -> void:
	print("The hall's floors")
	var h := _boss_hole()
	var plan := {"area": Rect2(-30, -45, 60, 60), "seed": 3, "stream": PackedVector2Array(), "style": "forge",
			"shapes": [{"kind": "terrace", "hole": 18, "pos": Vector3(0, 0, -12), "size": Vector2(24, 24), "yaw": 0.0, "note": "", "dressing": ""}]}
	var built := Course.build(plan, {"pads": Course.pads_from([h])})
	var eye := Vector3(0, 0, -11.5)
	var faces: PackedVector3Array = built.floor_faces
	var paved := func(p: Vector3) -> bool:
		for i in range(0, faces.size(), 3):
			if Geometry2D.point_is_inside_triangle(Vector2(p.x, p.z), Vector2(faces[i].x, faces[i].z), Vector2(faces[i + 1].x, faces[i + 1].z), Vector2(faces[i + 2].x, faces[i + 2].z)):
				return true
		return false
	_check(paved.call(eye + Vector3(-11, 0, 0)) and paved.call(Vector3(0, 0, -23.4)), "there is paving behind a kerb, and under the Forge-Master")
	_check(not paved.call(eye + Vector3(cos(PI * 0.21), 0, -sin(PI * 0.21)) * 10.8) and not paved.call(eye + Vector3(-cos(PI * 0.21), 0, -sin(PI * 0.21)) * 10.8),
			"and none past an open rim")
	_check(built.has("lake") and float(built.lake.y) < -1.0, "the lake lies under it")
	_check((built.pours as Array).all(func(p: Array) -> bool: return not paved.call(p[0]) and (p[0] as Vector3).y > 5.0), "no metal is poured on a floor")
	# The forge's stones wear soot: nothing of the barrow's moss.
	var moss := (PaletteMesher.KEYS.find("moss") + 0.5) / 32.0
	TileKit.use(HoleTheme.get_theme("forge"))
	var green := (TileKit.RAILS + ["tile_rock_a", "tile_rock_b"]).filter(func(m: String) -> bool:
		return Array(PaletteModels.arrays(TileKit.piece(m)).uv).any(func(uv: Vector2) -> bool: return absf(uv.x - moss) < 0.01))
	_check(green.is_empty(), "no moss on the forge's rails and rocks %s" % str(green))
	TileKit.use(HoleTheme.get_theme("dungeon"))


func _test_fight_live() -> void:
	print("The Forge-Master in play")
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = _boss_hole()
	root.add_child(game)
	current_scene = game
	for i in 8:
		await physics_frame
	var cp: CombatPlay = game.combat
	var b := cp.rules as ForgeFight
	var master := cp.forge_board
	_check(b != null and master != null and cp.is_sealed(), "the hole plays his fight, the cup sealed")
	if b == null or master == null:
		return
	_check(master.pose == ForgeMaster.RAISED and master.plates == 3, "his hammer is raised while a blow is marked, his mask whole")
	b.stage = 3
	b.stage_round = 2
	b.hits_landed = 2
	cp._sync_boss()
	_check(master.plates == 1 and master.up and (game.ball.wind.belts[0].dir as Vector2).dot(game.ball.wind.belts[0].ax) < 0.0,
			"phase 3: one plate left, he has stepped up, and the belts run back")
	b.stage = BossFight.LANE
	b.hits_landed = 3
	b.defeated = true
	cp._sync_boss()
	_check(master.freed and not master._mask.visible and (cp.boss_gates[0] as MovingPart).is_open(), "freed: the mask is gone and the grate lifts")
	game.queue_free()
	await process_frame


func _test_planner() -> void:
	# A belt across the line to the cup: aimed off for it.
	var h := _green(5)
	h.add_object("belt", 0, 0, -2, 270, {"size": [1.0, 5.6], "speed": 0.8})
	h.add_object("cup", 0, 0, -4, 0, {})
	h.par = 2
	h.refresh()
	var pl := HolePlanner.new(h)
	var on := pl.waypoints.filter(func(w): return not pl._wind.belt_at(Vector2(w.x, w.z)).is_empty()).size()
	_check(on == 0, "the planner never means to stop on a belt")
	var shot := pl.wind_shot(Vector2.ZERO, Vector2(0, -7), false)
	_check(not shot.is_empty() and (shot.dir as Vector2).x < -0.01, "a putt over a belt running east is aimed west of its target (%s)" % [shot])
	if not shot.is_empty():
		var d: Vector2 = shot.dir
		var res := await _putt(h, Vector3.ZERO, Vector3(d.x, 0, d.y), float(shot.speed))
		_check(Vector2(res.p.x, res.p.z).distance_to(Vector2(0, -7)) < 0.35, "and the real ball stops by it (%.2f m off)" % Vector2(res.p.x, res.p.z).distance_to(Vector2(0, -7)))
	var bot := HoleBot.new()
	root.add_child(bot)
	var played: Dictionary = await bot.play(h, 6)
	_check(played.ok, "the bot holes out over the belt (%d strokes%s)" % [played.strokes, "" if played.ok else ", " + str(played.reason)])
	bot.queue_free()
