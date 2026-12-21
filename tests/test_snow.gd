extends SceneTree
## Fresh snow (SnowField, the bonus chapter's gimmick, 2026-12-20):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_snow.gd
## Snow saves with the hole and moves with it, slows a real ball until it is
## ploughed, rolls like felt along a track, keeps the cup clear, and the
## planner and bot allow for it.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_format()
	_test_placing()
	_test_field()
	await _test_roll()
	await _test_shared_tracks()
	await _test_planner_and_bot()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## A straight lane north of the tee, `cells` long, with a cup at its end.
func _lane(cells: int) -> HoleData:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0)
	for z in range(1, cells):
		h.add_tile("straight", 0, 0, -z)
	h.add_tile("cup", 0, 0, -cells)
	h.refresh()
	return h


func _test_format() -> void:
	var h := _lane(4)
	_check(not h.to_json().contains("snow"), "a hole without snow saves no snow list")
	h.add_snow(-4, -20, 8, 12)
	h.add_snow_rect(Rect2(-0.5, -7.0, 1.0, 0.75))
	var back := HoleData.from_json(h.to_json())
	_check(back.snow.size() == 2 and back.snow[0] == {"x": -4, "z": -20, "w": 8, "d": 12} and back.snow[1] == {"x": -2, "z": -28, "w": 4, "d": 3},
			"snow survives a save and load (%s)" % [back.snow])
	var old := h.to_dict()
	old.version = 6
	old.erase("snow")
	var from_old := HoleData.from_dict(old)
	_check(from_old != null and from_old.snow.is_empty() and from_old.tiles.size() == h.tiles.size(), "a version 6 file loads, with no snow")
	var bad := h.to_dict()
	bad.snow = [{"x": 0, "z": 0, "w": 0, "d": 4}, {"x": 0, "z": 0}, "snow", {"x": 1, "z": 2, "w": 3, "d": 4}]
	var from_bad := HoleData.from_dict(bad)
	_check(from_bad.snow == [{"x": 1, "z": 2, "w": 3, "d": 4}] and from_bad.load_warnings.size() == 3, "bad snow patches are skipped with a warning")
	_check(h.duplicate_hole().snow == h.snow, "a copy of the hole keeps its snow")


## Snow laid exactly over one tile stays over that tile however the chapter
## map moves and turns the hole.
func _test_placing() -> void:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0)
	h.add_tile("plaza", 0, 0, -1)
	h.add_tile("room_cup", 2, 0, -1)
	h.add_tile("plaza", 1, 0, -1)
	h.add_snow(4, -12, 8, 8)   # the plaza at cell (1, -1)
	h.refresh()
	var ok := true
	for rot in 4:
		for o in [Vector3i.ZERO, Vector3i(7, 2, -5)]:
			var w := ChapterLayout.placed(h, o, rot)
			var want := Rect2()
			var plazas := 0
			for t in w.tiles:
				if t.t == "plaza":
					plazas += 1
			# The snowed plaza is the one beside the cup tile.
			var cup_cell := Vector2i.ZERO
			for t in w.tiles:
				if t.t == "room_cup":
					cup_cell = Vector2i(t.x, t.z)
			for t in w.tiles:
				if t.t == "plaza" and (Vector2i(t.x, t.z) - cup_cell).length() == 1:
					want = Rect2(Vector2(t.x, t.z) * TileCatalog.CELL - Vector2(1, 1), Vector2(2, 2))
			var got := SnowField.rects_of(w)
			ok = ok and plazas == 2 and got.size() == 1 and got[0].is_equal_approx(want)
	_check(ok, "snow moves and turns with its hole (ChapterLayout.placed)")


func _test_field() -> void:
	var h := _lane(4)
	h.add_snow_rect(Rect2(-1, -6, 2, 3))
	var f := SnowField.from_hole(h)
	_check(SnowField.from_hole(_lane(3)) == null, "no snow, no field")
	_check(f.has_snow(Vector2(0, -4.5)) and f.has_snow(Vector2(-0.98, -4.5)) and f.has_snow(Vector2(0.5, -3.02)) and f.has_snow(Vector2(-0.9, -3.1))
			and not f.has_snow(Vector2(0, -2.8)) and not f.has_snow(Vector2(0, -6.2)),
			"snow lies inside its rectangle (right up to its sides, corners rounded by a few cm) and not beyond its fringe")
	# A drift saved as stepped rows (a round one painted with the brush) has a smooth edge.
	var st := _lane(4)
	st.add_snow_rect(Rect2(0, -5, 1, 0.25))
	st.add_snow_rect(Rect2(0.25, -4.75, 1, 0.25))
	var sf := SnowField.from_hole(st)
	_check(sf.has_snow(Vector2(0.22, -4.72)) and not sf.has_snow(Vector2(0.06, -4.56)) and sf.has_snow(Vector2(0.5, -4.87)),
			"the notch of a step in the snow's edge is filled in")
	_check(f.is_fresh(Vector2(0, -4.5)) and is_equal_approx(f.fresh_ahead(Vector2(0, -4.5), Vector2(0, -1)), 1.0)
			and f.fresh_ahead(Vector2(0, -1.0), Vector2(0, -1)) == 0.0, "fresh snow drags, bare felt does not")
	var before := f.rev
	f.pack_line(Vector2(0, -3), Vector2(0, -6))
	_check(f.rev > before and not f.is_fresh(Vector2(0, -4.5)) and f.has_snow(Vector2(0, -4.5)) and f.is_fresh(Vector2(0.3, -4.5)),
			"a ploughed line is packed, the snow beside it still fresh")
	_check(f.fresh_ahead(Vector2(0, -4.0), Vector2(0, -1)) == 0.0 and f.fresh_ahead(Vector2(0, -4.0), Vector2(1, 0)) > 0.9,
			"along the track there is no drag; turning off it there is")
	f.cover(Vector2(0, -4.5), 0.3)
	_check(f.is_fresh(Vector2(0, -4.5)) and not f.is_fresh(Vector2(0, -3.5)), "new snow covers a track where it lands")
	f.reset()
	_check(f.packed_texels() == 0 and f.is_fresh(Vector2(0, -3.5)), "reset takes every track away")
	# The builder's field keeps the cup clear, and draws one sheet.
	var world := Node3D.new()
	root.add_child(world)
	var hc := _lane(3)
	hc.add_snow_rect(Rect2(-1, -7, 2, 3))
	var built := HoleBuilder.build(hc, world)
	var bf: SnowField = built.snow
	var cup := Vector2(hc.cup.x, hc.cup.z)
	var sheet := (built.root as Node).get_node_or_null("Snow") as SnowLayer
	_check(bf != null and not bf.has_snow(cup) and not bf.has_snow(cup + Vector2(HoleBuilder.CUP_RADIUS, 0)) and bf.has_snow(cup + Vector2(0.3, 0)),
			"the cup is kept clear of snow")
	_check(sheet != null and sheet.mesh.get_surface_count() == 1 and sheet.field == bf, "the hole draws its snow as one sheet")
	bf.reset()
	_check(not bf.has_snow(cup), "the cup stays clear after a reset")
	world.free()
	var plain := Node3D.new()
	root.add_child(plain)
	var pb := HoleBuilder.build(_lane(3), plain)
	_check(pb.snow == null and (pb.root as Node).get_node_or_null("Snow") == null, "a hole without snow builds none")
	plain.free()


## One real putt up a lane; returns how far the ball rolled. `prep` may
## change the built hole's field first.
func _putt(h: HoleData, speed: float, prep := Callable()) -> Dictionary:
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
	ball.cups = built.cups
	ball.snow = built.snow
	ball.place(h.tee)
	if prep.is_valid():
		prep.call(built.snow)
	for i in 6:
		await physics_frame
	var rolls: Array[float] = []
	for k in 2:
		ball.place(h.tee)
		for i in 6:
			await physics_frame
		ball.putt(Vector3.FORWARD, speed)
		var t := 0.0
		await physics_frame
		while not ball.at_rest and t < 30.0:
			await physics_frame
			t += 1.0 / 90.0
		rolls.append(h.tee.z - ball.global_position.z)
	var out := {"first": rolls[0], "second": rolls[1], "packed": (built.snow as SnowField).packed_texels() if built.snow else 0,
			"side": absf(ball.global_position.x - h.tee.x)}
	vp.queue_free()
	return out


func _test_roll() -> void:
	var old := HoleBot.speed_up(4)
	var bare := _lane(9)
	var snowy := _lane(9)
	snowy.add_snow_rect(Rect2(-1, -17, 2, 16))   # everything from 1 m past the tee
	var speed := 4.0
	var felt: Dictionary = await _putt(bare, speed)
	var snow: Dictionary = await _putt(snowy, speed)
	_check(felt.first > 5.0 and absf(felt.second - felt.first) < 0.05, "on felt the same putt rolls the same twice (%.2f m, %.2f m)" % [felt.first, felt.second])
	_check(snow.first < felt.first * 0.7 and snow.first > 1.5, "fresh snow cuts the roll short (%.2f m against %.2f m on felt)" % [snow.first, felt.first])
	_check(snow.packed > 100 and snow.side < 0.02, "the ball ploughs a track and snow never steers it (%d texels, %.3f m off line)" % [snow.packed, snow.side])
	_check(snow.second > snow.first + 0.3 and snow.second < felt.first, "the second putt along the track rolls further (%.2f m, then %.2f m)" % [snow.first, snow.second])
	# A lane ploughed end to end rolls like felt.
	var packed: Dictionary = await _putt(snowy, speed, func(f: SnowField): f.pack_line(Vector2(0, 0), Vector2(0, -17)))
	_check(absf(packed.first - felt.first) < 0.08, "a track rolls like felt (%.2f m against %.2f m)" % [packed.first, felt.first])
	HoleBot.restore(old)


## Stands in for main.gd: CombatPlay only asks it for the ball.
class Game extends Node3D:
	var ball: GolfBall


## Co-op: another golfer's ball, shown rolling from the positions it sends,
## ploughs this machine's snow too (CombatPlay._plough).
func _test_shared_tracks() -> void:
	var h := _lane(4)
	h.add_snow_rect(Rect2(-1, -6, 2, 4))
	var game := Game.new()
	root.add_child(game)
	var built := HoleBuilder.build(h, game)
	game.ball = GolfBall.new()
	game.add_child(game.ball)
	game.ball.snow = built.snow
	game.ball.place(h.tee)
	var ghost := Node3D.new()
	game.add_child(ghost)
	for i in 4:
		await physics_frame
	var cp := CombatPlay.new()
	cp.game = game
	var r := {"node": ghost}
	var f: SnowField = built.snow
	var y := h.tee.y + GolfBall.RADIUS
	for z in [-2.5, -2.8, -3.1, -3.4, -3.7]:
		ghost.global_position = Vector3(0.3, y, z)
		cp._plough(r)
	_check(not f.is_fresh(Vector2(0.3, -3.25)) and not f.is_fresh(Vector2(0.3, -3.6)) and f.is_fresh(Vector2(0.0, -3.25)),
			"another golfer's rolling ball ploughs the same track here")
	var packed := f.packed_texels()
	for z in [-4.0, -4.3, -4.6]:
		ghost.global_position = Vector3(0.3, y + 0.4, z)
		cp._plough(r)
	_check(f.packed_texels() == packed and f.is_fresh(Vector2(0.3, -4.3)), "a ball in the air leaves the snow alone")
	ghost.global_position = Vector3(-0.4, y, -5.5)
	cp._plough(r)
	_check(f.is_fresh(Vector2(-0.05, -4.9)) and not f.is_fresh(Vector2(-0.4, -5.5)), "landing does not draw a track through the air")
	cp.free()
	game.free()


func _test_planner_and_bot() -> void:
	var bare := _lane(4)
	var snowy := _lane(4)
	snowy.add_snow_rect(Rect2(-1, -4, 2, 2))
	var a := Vector2(0, 0)
	var b := Vector2(0, -4.5)
	var pb := HolePlanner.new(bare)
	var ps := HolePlanner.new(snowy)
	var vb := pb.speed_for(a, b)
	var vs := ps.speed_for(a, b)
	_check(vb > 0.0 and vs > vb * 1.15 and ps.crosses_snow(a, b) and not pb.crosses_snow(a, b) and not ps.crosses_snow(a, Vector2(0, -1.5)),
			"the planner putts harder through snow (%.2f m/s against %.2f m/s)" % [vs, vb])
	# A putt near the end of the planner's reach on felt: snow all the way stops it short.
	var far := _lane(8)
	var reach := HolePlanner.new(far).flat_reach * 0.9
	var target := Vector2(0, -reach)
	var far_ok := HolePlanner.new(far).shot_ok(a, target, false)
	far.add_snow_rect(Rect2(-1, -15, 2, 14))
	_check(far_ok and not HolePlanner.new(far).shot_ok(a, target, false),
			"a putt the snow would stop short is not planned (%.1f m)" % reach)
	# The bot plays the snow test hole and one that is snow from tee to cup.
	var old := HoleBot.speed_up(4)
	var test_hole := HoleData.load_json("res://holes/snow_test.json")
	_check(test_hole != null and test_hole.snow.size() >= 2, "holes/snow_test.json loads with its snow")
	var white := _lane(4)
	white.add_snow_rect(Rect2(-1, -7, 2, 6))
	for pair in [[test_hole, "the snow test hole"], [white, "a lane of snow"]]:
		var bot := HoleBot.new()
		root.add_child(bot)
		var res: Dictionary = await bot.play(pair[0], 6)
		_check(res.ok, "the bot holes out on %s (%d strokes%s)" % [pair[1], res.strokes, "" if res.ok else ", " + str(res.reason)])
		bot.queue_free()
	HoleBot.restore(old)
