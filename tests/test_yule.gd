extends SceneTree
## The Longest Night's pieces (Christmas bonus chapter, step 2, 2026-12-20):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_yule.gd
## Lanterns light when a ball rolls past and then heal; the snowman lobs over
## walls and leaves fresh snow; the nutcracker only falls from behind; the Lad
## hides in one of the presents; the Door-Slammer's door bats a rolling ball.

const Workshop := preload("res://scripts/editor/workshop.gd")
const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")
const WorkshopPalette := preload("res://scripts/editor/workshop_palette.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_lantern_rules()
	_test_snowman_rules()
	_test_nutcracker_rules()
	_test_present_rules()
	_test_hole_objects()
	_test_door_sums()
	var old := [CombatReferee.enemy_phase_time, CombatReferee.settle_time]
	CombatReferee.enemy_phase_time = 0.9   # long enough for a snowball to land
	CombatReferee.settle_time = 0.05
	await _test_lantern_play()
	await _test_snowman_play()
	await _test_nutcracker_play()
	await _test_presents_play()
	await _test_door_play()
	_test_snow_edit()
	await _test_workshop()
	CombatReferee.enemy_phase_time = old[0]
	CombatReferee.settle_time = old[1]
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _rules(enemies: Array, items: Array = [], spots: Array = [], clear := CombatRules.Clear.HOLE_OUT) -> CombatRules:
	var r := CombatRules.new()
	r.setup([{"id": 1, "name": "A"}], Vector3.ZERO, Vector3(0, 0, -20), 3, enemies, 3, clear, items, spots)
	r.start()
	return r


## One round of plain data: the stroke ends at `pos`, the enemy phase runs,
## the next round starts.
func _round(r: CombatRules, pos: Vector3, touched: Array = []) -> void:
	r.shot_done(1, r.round, pos, false, 0, touched)
	r.enemy_phase()
	r.next_round()


# ---------------------------------------------------------------- rules

func _test_lantern_rules() -> void:
	var r := _rules([], [], [{"id": 7, "pos": Vector3(0, 0, -2), "lantern": true}])
	_check(r.spots.size() == 1 and r.spots[0].lantern and not r.spots[0].lit and r.spots[0].charges == -1, "a lantern starts dark, with no limit on its healing")
	r.player(1).hearts = 2
	_round(r, Vector3(0, 0, -1))
	_check(r.marks.is_empty() and not r.spots[0].lit, "a dark lantern heals nobody, even with a golfer hurt")
	r.shot_done(1, r.round, Vector3(0, 0, -4), false, 0, [7])
	_check(r.spots[0].lit and r.marks.size() == 1 and r.marks[0].effect == "heal", "a ball rolling past lights it, and its ring heals from that round on")
	r.enemy_phase()
	r.next_round()
	_check(r.player(1).hearts == 2 and r.marks.size() == 1, "a ball that rolled on is not healed; the ring stays")
	_round(r, Vector3(0.2, 0, -2.1))
	_check(r.player(1).hearts == 3 and r.spots[0].charges == -1 and r.marks.is_empty(), "a ball resting in a lit lantern's ring gets a heart back; nobody hurt, no ring")
	var back := CombatRules.from_dict(r.to_dict())
	_check(back.spots[0].lit and back.spots[0].lantern, "the lit lantern goes out to the other machines")
	var r2 := _rules([], [], [{"id": 7, "pos": Vector3(0, 0, -2), "lantern": true}, {"id": 8, "pos": Vector3(0, 0, -6), "charges": 2}])
	_check(r2.spots[1].lit and not r2.spots[1].lantern and r2.spots[1].charges == 2, "a plain heal spot is unchanged")
	r2.shot_done(1, 1, Vector3(0.3, 0, -2.2), false)
	_check(r2.spots[0].lit, "a ball that stops beside a dark lantern lights it")
	_check(not r2.touch(7, 1) and r2.enemies.is_empty(), "touching a lit lantern again does nothing")


func _test_snowman_rules() -> void:
	var r := _rules([{"id": 3, "kind": CombatRules.SNOWMAN, "pos": Vector3(0, 0, -4)}])
	var m: Dictionary = r.marks[0]
	_check(r.marks.size() == 1 and m.get("snow", false) and (m.center as Vector3).distance_to(Vector3.ZERO) < 0.01 and m.radius == CombatRules.SNOWBALL_RADIUS,
			"a ball 4 m away: the snowball is marked on it")
	_round(r, Vector3(0, 0, -0.3))
	_check(r.player(1).hearts == 2, "a ball still in the circle loses a heart")
	_round(r, Vector3(0, 0, -3))
	_check((r.marks[0].center as Vector3).distance_to(Vector3(0, 0, -1)) < 0.01, "a ball 1 m away: the throw goes 3 m, over its head")
	_round(r, Vector3(0, 0, -3))
	_check(r.player(1).hearts == 2, "so a ball close to the snowman is safe")
	_round(r, Vector3(0, 0, 6))
	_check((r.marks[0].center as Vector3).distance_to(Vector3(0, 0, 1)) < 0.01, "a ball 10 m away: the throw falls short at 5 m")
	# With the hole's physics at hand, a spot with no floor is not thrown at.
	var bare := _rules([])
	bare.reach_fn = func(_c: Vector3, _radius: float) -> Array:
		var none := []
		none.resize(CombatRules.ZONE_SPOKES)
		none.fill(0.0)
		return none
	_check(bare._snowball({"id": 3, "pos": Vector3(0, 0, -4)}).is_empty(), "no floor where it would land: no throw")
	r.knock(3, 1)
	_check(r.marks.is_empty() and r.alive_enemies() == 0, "knocked over: its throw is cancelled")


func _test_nutcracker_rules() -> void:
	var r := _rules([{"id": 3, "kind": CombatRules.NUTCRACKER, "pos": Vector3(0, 0, -3), "r": 0}])
	var m: Dictionary = r.marks[0]
	_check(CombatRules.in_mark(m, Vector3(0, 0, -2.2)) and CombatRules.in_mark(m, Vector3(0.4, 0, -2.3)), "the nutcracker's cone covers the floor in front of him")
	_check(not CombatRules.in_mark(m, Vector3(0, 0, -3.8)) and not CombatRules.in_mark(m, Vector3(0.9, 0, -3.0)) and not CombatRules.in_mark(m, Vector3(0, 0, -1.7)),
			"not behind him, beside him or past its reach")
	var turned := _rules([{"id": 3, "kind": CombatRules.NUTCRACKER, "pos": Vector3(0, 0, -3), "r": 90}])
	_check(CombatRules.in_mark(turned.marks[0], Vector3(0.8, 0, -3)) and not CombatRules.in_mark(turned.marks[0], Vector3(0, 0, -2.2)), "the cone turns with him")
	_round(r, Vector3(0.1, 0, -2.4))
	_check(r.player(1).hearts == 2, "a ball resting in the cone loses a heart")
	# A rail cuts the cone like any zone.
	var short := []
	short.resize(CombatRules.ZONE_SPOKES)
	short.fill(0.5)
	var cut := CombatRules.cone_reach(short, CombatRules.NUT_RADIUS, Vector3(0, 0, 1), CombatRules.NUT_HALF)
	_check(float(cut.max()) == 0.5 and cut.count(0.0) > CombatRules.ZONE_SPOKES / 2, "a rail in front cuts the cone short; behind him it reaches nothing")


func _test_present_rules() -> void:
	var items := [{"id": 5, "kind": CombatRules.PRESENT, "pos": Vector3(1, 0, -2)}, {"id": 6, "kind": CombatRules.PRESENT, "pos": Vector3(-1, 0, -5)},
			{"id": 9, "kind": CombatRules.PRESENT, "pos": Vector3(0, 0, -8), "group": 2}]
	var r := _rules([{"id": 4, "kind": CombatRules.PRESENT_LAD, "pos": Vector3(0, 0, -6)}], items, [], CombatRules.Clear.SEALED)
	_check(r.marks.is_empty() and r.cup_sealed(), "the Lad in the presents marks no attack; he seals the cup like any enemy")
	r.player(1).hearts = 2
	r.shot_done(1, 1, Vector3(1.2, 0, -2.2), false, 0, [5])
	_check(r.items[0].taken and not r.items[1].taken and r.enemy(4).alive and r.cup_sealed(), "a wrong present pops alone and the cup stays sealed")
	_check(r.player(1).hearts == 2, "a present is not a healing item")
	r.enemy_phase()
	r.next_round()
	r.shot_done(1, 2, Vector3(0, 0, -5.6), false, 0, [4])
	_check(not r.enemy(4).alive and r.items[1].taken and not r.cup_sealed(), "his own present: he is beaten, the others of his group pop, the seal breaks")
	_check(not r.items[2].taken, "presents of another group stay wrapped")


## The new objects come out of a hole file as the right rules pieces and nodes.
func _test_hole_objects() -> void:
	var h := _lane(4)
	h.add_object("lantern", 0, 0, -1, 180, {"offset": [0.0, 0.0]})
	h.add_object("snowman", 0, 0, -2, 0, {"offset": [0.5, 0.0]})
	h.add_object("nutcracker", 0, 0, -2, 0, {"offset": [-0.5, 0.0]})
	h.add_object("door_slammer", 0, 0, -3, 0, {})
	h.add_object("present", 0, 0, -3, 0, {"offset": [0.7, -0.6]})
	h.add_object("present_lad", 0, 0, -3, 0, {"offset": [-0.7, -0.6]})
	h.refresh()
	var back := HoleData.from_json(h.to_json())
	_check(back != null and back.objects.size() == h.objects.size() and back.load_warnings.is_empty(), "the new objects save and load")
	_check(CombatRules.enemies_from_hole(h).map(func(e): return e.kind) == ["snowman", "nutcracker", "door_slammer", "present_lad"],
			"snowman, nutcracker, Door-Slammer and the Lad in the presents are the hole's enemies")
	_check(CombatRules.items_from_hole(h).size() == 1 and CombatRules.items_from_hole(h)[0].kind == CombatRules.PRESENT, "a decoy present is an item")
	_check(CombatRules.spots_from_hole(h).size() == 1 and CombatRules.spots_from_hole(h)[0].get("lantern", false), "a lantern is a heal spot that starts dark")
	var holder := Node3D.new()
	root.add_child(holder)
	var built := HoleBuilder.build(h, holder)
	_check((built.enemies as Dictionary).size() == 3 and (built.presents as Dictionary).size() == 2 and (built.doors as Dictionary).size() == 1
			and (built.pickups as Dictionary).size() == 1, "built: three cutouts, two presents, a door and a lantern")
	var door: Door = (built.doors as Dictionary).values()[0]
	_check(door.lad == (built.enemies as Dictionary)[door_id(h)] and door.manned(), "the door's Lad is the Door-Slammer's cutout")
	var lad_box: Present = (built.presents as Dictionary).values().filter(func(p): return p.has_lad)[0]
	_check(lad_box.get_node_or_null("Model/CapTip") != null, "the Lad's present shows the tip of his cap")
	_check(built.snow != null and not (built.snow as SnowField).has_snow(Vector2(0, -3)), "a hole with a snowman has a snow field over all of it, empty at first")
	var planner := HolePlanner.new(h)
	_check(planner.obstacles.size() >= 8, "the planner sees the cutouts, the door frame and the presents (%d obstacles)" % planner.obstacles.size())
	holder.free()
	for kind in [CombatRules.SNOWMAN, CombatRules.NUTCRACKER, CombatRules.DOOR_SLAMMER, CombatRules.PRESENT_LAD]:
		var pictures: Array = Cutout.textures(kind)
		_check(Cutout.is_carved(kind) and pictures.size() == 2 and Cutout.pixels(pictures[0]).get_used_rect().size.x > 60,
				"%s has a carved picture of its own" % kind)
	# His back is carved and painted too: the gilt of his wind-up key is there
	# and not on a plain plank (the snowman's back).
	var gold := {}
	for kind in [CombatRules.NUTCRACKER, CombatRules.SNOWMAN]:
		var img := Cutout.pixels(Cutout.textures(kind)[1])
		var n := 0
		for y in range(0, img.get_height(), 2):
			for x in range(0, img.get_width(), 2):
				var c := img.get_pixel(x, y)
				if c.a > 0.5 and c.r > 0.6 and c.g > 0.42 and c.b < 0.3 and c.r - c.b > 0.38:
					n += 1
		gold[kind] = n
	_check(Cutout.carved_behind(CombatRules.NUTCRACKER) and not Cutout.carved_behind(CombatRules.SNOWMAN)
			and gold[CombatRules.NUTCRACKER] > 80 and gold[CombatRules.SNOWMAN] < 10,
			"the nutcracker's back is carved, with his wind-up key (%d gilt samples, a bare plank %d)" % [gold[CombatRules.NUTCRACKER], gold[CombatRules.SNOWMAN]])


func door_id(h: HoleData) -> int:
	for i in h.objects.size():
		if h.objects[i].type == "door_slammer":
			return i
	return -1


# ---------------------------------------------------------------- real play

## A straight lane north of the tee, `cells` long, with a cup at its end.
func _lane(cells: int) -> HoleData:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0)
	for z in range(1, cells):
		h.add_tile("straight", 0, 0, -z)
	h.add_tile("cup", 0, 0, -cells)
	h.par = 3
	h.refresh()
	return h


## Adds an object at a point of the hole (metres).
func _put(h: HoleData, type: String, at: Vector3, r := 0, params := {}) -> int:
	var cell := Vector2i(roundi(at.x / TileCatalog.CELL), roundi(at.z / TileCatalog.CELL))
	var local := TileCatalog.unrotate_point(Vector2(at.x, at.z) - Vector2(cell) * TileCatalog.CELL, r)
	var p := params.duplicate()
	p["offset"] = [local.x, local.y]
	h.add_object(type, cell.x, 0, cell.y, r, p)
	return h.objects.size() - 1


func _game(h: HoleData) -> Node:
	h.refresh()
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
	root.add_child(game)
	current_scene = game
	for i in 5:
		await physics_frame
	return game


func _wait(cond: Callable, seconds := 15.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < seconds * 1000:
		await physics_frame
	return cond.call()


## Sets the ball down at `at` once the next putt is ready.
func _place(game: Node, at: Vector3) -> void:
	await _wait(func(): return game.can_putt(), 6.0)
	game.ball.place(at)
	for i in 4:
		await physics_frame


## Putts and waits until the next putt is ready (or the hole is over).
func _stroke(game: Node, from: Vector3, dir: Vector3, speed: float) -> void:
	var cp: CombatPlay = game.combat
	await _wait(func(): return game.can_putt(), 6.0)
	if from != Vector3.INF:
		await _place(game, from)
	var round_no := cp.rules.round
	game.take_putt(dir.normalized(), speed)
	await _wait(func(): return cp.rules.is_finished() or (cp.rules.round > round_no and cp.rules.phase == CombatRules.PHASE_PLAYER))


func _end(game: Node) -> void:
	game.queue_free()
	await process_frame
	await physics_frame


func _test_lantern_play() -> void:
	var h := _lane(5)
	var id := _put(h, "lantern", Vector3(0.3, 0, -3), 0)
	var game: Node = await _game(h)
	var cp: CombatPlay = game.combat
	var pk: Pickup = cp.pickups.get(id)
	_check(pk != null and pk.kind == "lantern" and not pk.lit and not pk.get_node("Model/Pool").visible, "the lantern stands dark, no pool of light")
	CombatSound.played.clear()
	cp.referee.rules.player(1).hearts = 2
	_check(cp.mark_count() == 0 and cp.rules.marks.is_empty(), "a golfer is hurt, but a dark lantern shows no healing ring")
	await _stroke(game, Vector3.INF, Vector3.FORWARD, BallPhysics.speed_for_distance(5.0))
	_check(pk.lit and pk.get_node("Model/Pool").visible and cp.rules.spots[0].lit, "a ball rolling through its ring lights it, here and in the rules")
	_check(CombatSound.played.has("bell"), "with a crackle of fire")
	_check(cp.rules.marks.size() == 1 and cp.mark_count() >= 1 and cp.rules.player(1).hearts == 2, "the healing ring is drawn; the ball rolled on and was not healed")
	await _stroke(game, Vector3(0.3, 0.03, -4.4), Vector3.BACK, BallPhysics.speed_for_distance(1.3))
	_check(cp.rules.player(1).hearts == 3, "a hurt golfer's ball stopping in the lit ring is healed (%s)" % [game.ball.global_position])
	_check(cp.rules.marks.is_empty(), "nobody hurt any more: no ring")
	game.reset_hole()
	await physics_frame
	_check(not pk.lit and not cp.rules.spots[0].lit, "the hole started over: the lantern is dark again")
	await _end(game)


func _test_snowman_play() -> void:
	var h := _lane(5)
	var id := _put(h, "snowman", Vector3(-0.5, 0, -4), 0)
	var game: Node = await _game(h)
	var cp: CombatPlay = game.combat
	var snow: SnowField = game.ball.snow
	_check(snow != null and not snow.has_snow(Vector2(0, -0.2)), "no snow anywhere at first")
	_check(cp.mark_count() == 1 and CombatRules._flat(cp.rules.marks[0].center, h.tee) < 0.01, "the snowman marks his throw on the ball at the tee")
	CombatSound.played.clear()
	await _stroke(game, Vector3.INF, Vector3.FORWARD, BallPhysics.speed_for_distance(0.25))
	_check(cp.rules.player(1).hearts == 2, "the ball stayed in the circle: a heart lost")
	_check(snow.is_fresh(Vector2(0, -0.1)) and snow.is_fresh(Vector2(0.3, 0.2)) and not snow.has_snow(Vector2(0, -1.2)),
			"and fresh snow lies where the snowball landed")
	_check(CombatSound.played.has("snowball"), "with a soft thump")
	_check(holder_has(game, "Snow"), "the snow is drawn")
	# From 1 m away the throw goes over the ball; then a putt knocks him over.
	await _stroke(game, Vector3(-0.5, 0.03, -3.0), Vector3.FORWARD, BallPhysics.speed_for_distance(0.05))
	_check(cp.rules.player(1).hearts == 2, "a ball close to him is not hit")
	await _stroke(game, Vector3(-0.5, 0.03, -3.0), Vector3.FORWARD, 2.0)
	_check((cp.cutouts[id] as Cutout).knocked and not cp.rules.enemy(id).alive, "a ball knocks the snowman over")
	_check(snow.is_fresh(Vector2(-0.5, -4.15)), "and he bursts into a patch of snow")
	await _end(game)


func holder_has(game: Node, node_name: String) -> bool:
	return game.find_child(node_name, true, false) != null


func _test_nutcracker_play() -> void:
	var h := _lane(5)
	var id := _put(h, "nutcracker", Vector3(0, 0, -3), 0)   # facing the tee
	var game: Node = await _game(h)
	var cp: CombatPlay = game.combat
	var nut: Cutout = cp.cutouts[id]
	CombatSound.played.clear()
	await _stroke(game, Vector3.INF, Vector3.FORWARD, 3.0)
	_check(not nut.knocked and cp.rules.enemy(id).alive, "a ball into the nutcracker's front leaves him standing")
	_check(game.ball.global_position.z > -2.9, "and bounces off him (%.2f)" % game.ball.global_position.z)
	_check(CombatSound.played.has("clack") and not CombatSound.played.has("knock"), "with a wooden clack")
	await _stroke(game, Vector3(0, 0.03, -4.5), Vector3.BACK, 3.0)
	_check(nut.knocked and not cp.rules.enemy(id).alive, "a ball into his back knocks him over")
	await _end(game)


func _test_presents_play() -> void:
	var h := _lane(6)
	h.clear = "sealed"
	var decoy := _put(h, "present", Vector3(0, 0, -2.5))
	var other := _put(h, "present", Vector3(0.6, 0, -8.0))
	var lad := _put(h, "present_lad", Vector3(0, 0, -5.0))
	var game: Node = await _game(h)
	var cp: CombatPlay = game.combat
	_check(cp.presents.size() == 3 and cp.cutouts.is_empty() and cp.rules.enemies.size() == 1 and cp.is_sealed(), "three presents, one enemy among them, the cup sealed")
	CombatSound.played.clear()
	await _stroke(game, Vector3.INF, Vector3.FORWARD, 3.0)
	_check((cp.presents[decoy] as Present).popped and not (cp.presents[lad] as Present).popped and not (cp.presents[other] as Present).popped,
			"a wrong present pops alone")
	_check(game.ball.global_position.z > -2.4 and cp.rules.enemy(lad).alive and cp.is_sealed(), "the ball bounced off it and the Lad is still hidden (%.2f)" % game.ball.global_position.z)
	_check(CombatSound.played.has("pop"), "with a pop")
	await _stroke(game, Vector3(0, 0.03, -4.0), Vector3.FORWARD, 3.0)
	_check((cp.presents[lad] as Present).popped and (cp.presents[other] as Present).popped and not cp.rules.enemy(lad).alive,
			"his own present: he is beaten and the last present pops too")
	_check(not cp.is_sealed(), "the cup's seal breaks")
	await _wait(func(): return (cp.presents[decoy] as Present).collision_layer == 0 and (cp.presents[lad] as Present).collision_layer == 0, 2.0)
	await _stroke(game, Vector3(0, 0.03, -1.0), Vector3.FORWARD, BallPhysics.speed_for_distance(5.5))
	_check(game.ball.global_position.z < -5.5, "popped presents are gone: the ball rolls through where they stood (%.2f)" % game.ball.global_position.z)
	game.reset_hole()
	await physics_frame
	_check(not (cp.presents[lad] as Present).popped and not (cp.presents[decoy] as Present).popped and cp.is_sealed(), "the hole started over: all wrapped again")
	await _end(game)


## The swinging leaf's sums (Door.swept, Door.foresee): the leaf never passes
## a ball, whichever way it swings (Casey, 2026-12-20: the door hit the ball
## once and then went through it).
func _test_door_sums() -> void:
	var dt := 1.0 / 90.0
	var spin := PI / 2 / Door.SLAM_TIME
	var r := 0.4
	var at := func(deg: float) -> Vector2: return Vector2(sin(deg_to_rad(deg)), cos(deg_to_rad(deg))) * r
	var hit: Array = Door.swept(at.call(33.0), Vector2.ZERO, deg_to_rad(30.0), deg_to_rad(35.0), spin, Door.KICK_MAX, Door.SWAT_BOUNCE, dt)
	_check(hit.size() == 3 and hit[2] == 1 and Door.bearing_of(hit[0]) > deg_to_rad(35.0) and absf((hit[0] as Vector2).length() - r) < 0.001,
			"a ball the shutting leaf reaches is set in front of it, as far from the hinge as it was")
	_check(hit.size() == 3 and (hit[1] as Vector2).length() >= spin * r, "and leaves at least as fast as the leaf moves there")
	_check(Door.swept(at.call(70.0), Vector2.ZERO, deg_to_rad(30.0), deg_to_rad(35.0), spin, Door.KICK_MAX, Door.SWAT_BOUNCE, dt).is_empty(),
			"a ball further round is not touched yet")
	# A fast ball coming up behind the leaf: a tick ago it was behind, now its centre is past the leaf.
	var v: Vector2 = (at.call(36.0) - at.call(20.0)) / dt
	hit = Door.swept(at.call(36.0), v, deg_to_rad(30.0), deg_to_rad(35.0), spin, 99.0, Door.SWAT_BOUNCE, dt)
	_check(hit.size() == 3 and hit[2] == -1 and Door.bearing_of(hit[0]) < deg_to_rad(35.0), "a fast ball from behind the leaf stays behind it")
	_check(hit.size() == 3 and (hit[1] as Vector2).length() < v.length(), "and comes off its back slower")
	# The swing back open pushes the other way.
	hit = Door.swept(at.call(40.0), Vector2.ZERO, deg_to_rad(45.0), deg_to_rad(41.0), -spin, Door.KICK_MAX, 1.0, dt)
	_check(hit.size() == 3 and hit[2] == 1 and Door.bearing_of(hit[0]) < deg_to_rad(41.0) and (hit[1] as Vector2).y > 0.0,
			"the opening leaf pushes a ball in its way back out from the doorway")
	_check(Door.bearing_of(Vector2(0.005, -0.165)) > PI / 2 and Door.bearing_of(Vector2(-0.005, -0.165)) > PI / 2,
			"a ball just past the hinge on the far side is ahead of the leaf, on either side of straight")
	var seen: Dictionary = Door.foresee(Vector2(0, 3.0), Vector2(0, -1.0))
	_check(seen.caught < 0.0 and not seen.through, "he foresees nothing for a ball out of reach")
	_check(Door.foresee(Vector2(0, 0.2), Vector2.ZERO).through, "and that the leaf would carry a ball lying at the threshold on through")
	_check(not Door.foresee(Vector2(0, -0.3), Vector2.ZERO).through, "but not a ball lying on the far side")


func _test_door_play() -> void:
	# The door opens away from the tee: it shuts in the face of a ball coming up the lane.
	var h := _lane(6)
	var id := _put(h, "door_slammer", Vector3(0, 0, -5), 180)
	var game: Node = await _game(h)
	var cp: CombatPlay = game.combat
	var door: Door = cp.doors[id]
	var lad: Cutout = cp.cutouts[id]
	_check(door.state == Door.State.OPEN and door.slams == 0 and cp.mark_count() == 0, "the door stands open and the Door-Slammer marks no attack")
	_check(lad.global_position.distance_to(Vector3(0.72, 0, -5.42)) < 0.01 and cp.rules.enemy(id).pos.distance_to(lad.global_position) < 0.01,
			"he stands beside the open door, past the frame (%s)" % lad.global_position)
	CombatSound.played.clear()
	# The fastest the ball goes while the door is at work. And how often the
	# swinging leaf and the ball change sides (never).
	var fastest := [0.0]
	var clips := [0]
	var was := [false, 0.0]
	var watch := func() -> void:
		if door.state != Door.State.OPEN:
			fastest[0] = maxf(fastest[0], game.ball.linear_velocity.length())
		var p: Vector3 = door.global_transform.affine_inverse() * game.ball.global_position
		var a := Vector2(p.x + Door.WIDTH / 2, p.z)
		var inside: bool = (door.state == Door.State.SLAM or door.state == Door.State.OPENING) and a.length() < Door.WIDTH - 0.03 and a.length() > 0.08
		var lead: float = Door.bearing_of(a) - (PI / 2 + door.angle())
		if inside and was[0] and signf(lead) != signf(was[1]) and absf(lead) > 0.02 and absf(was[1]) > 0.02:
			clips[0] += 1
		was[0] = inside
		was[1] = lead
	physics_frame.connect(watch)
	await _stroke(game, Vector3.INF, Vector3.FORWARD, BallPhysics.speed_for_distance(7.0))
	_check(door.slams == 1 and CombatSound.played.has("door"), "a ball rolling up to the doorway sets it off, with a bang (%d)" % door.slams)
	_check(game.ball.global_position.z > -5.0, "the door shut in its face: the ball did not get through (%.2f)" % game.ball.global_position.z)
	await _place(game, Vector3(0, 0.03, -1.0))
	await _wait(func(): return door.state == Door.State.OPEN, 4.0)
	_check(door.state == Door.State.OPEN, "with the ball well away it swings open again")
	# A ball lying close to the doorway: he shuts the door on it and holds it.
	await _place(game, Vector3(0, 0.03, -4.2))
	await _wait(func(): return door.state == Door.State.SHUT, 3.0)
	for i in 150:
		await physics_frame
	_check(door.slams == 2 and door.state == Door.State.SHUT, "he shuts the door on a ball lying close by and holds it shut (%d slams, state %d)" % [door.slams, door.state])
	await _stroke(game, Vector3.INF, Vector3.FORWARD, 4.0)
	_check(game.ball.global_position.z > -5.0, "so a putt from there meets a shut door (%.2f)" % game.ball.global_position.z)
	await _place(game, Vector3(0, 0.03, -1.0))
	await _wait(func(): return door.state == Door.State.OPEN, 4.0)
	# From the far side of the door the open leaf is in the way: it catches
	# the ball early in its swing and swats it aside, and never passes it.
	await _place(game, Vector3(0.3, 0.03, -7.0))
	await _wait(func(): return door.state == Door.State.OPEN, 4.0)
	fastest[0] = 0.0
	clips[0] = 0
	var slams := door.slams
	await _stroke(game, Vector3.INF, Vector3.BACK, 2.5)
	_check(door.slams == slams + 1, "a ball coming back through the leaf's swing sets it off too (%d)" % door.slams)
	_check(fastest[0] <= Door.KICK_MAX + 0.05 and fastest[0] > 2.6, "the slam swats the ball away, never faster than the cap (%.2f m/s)" % fastest[0])
	_check(clips[0] == 0, "the leaf never passes through the ball (%d times)" % clips[0])
	var b: Vector3 = game.ball.global_position
	_check(b.z < -5.0, "and the swat does not send it on through the doorway (%s)" % b)
	_check(absf(b.x) < 1.0 and b.y > -0.2 and b.z > -12.5, "and the ball stays on the hole (%s)" % b)
	# Knock the Lad over: the door hangs open for good.
	await _stroke(game, Vector3(0.72, 0.03, -3.5), Vector3.FORWARD, 3.0)
	_check(lad.knocked and not door.manned(), "a ball knocks the Door-Slammer over (%s)" % game.ball.global_position)
	await _place(game, Vector3(0, 0.03, -3.5))
	await _wait(func(): return door.state == Door.State.OPEN, 4.0)
	slams = door.slams
	await _stroke(game, Vector3.INF, Vector3.FORWARD, BallPhysics.speed_for_distance(4.0))
	_check(door.slams == slams and game.ball.global_position.z < -6.5, "with him down the door stays open and the ball rolls through (%.2f)" % game.ball.global_position.z)
	physics_frame.disconnect(watch)
	await _end(game)


# ---------------------------------------------------------------- workshop

## Fresh snow as the workshop edits it: fine squares in, rectangles saved.
func _test_snow_edit() -> void:
	var ed := HoleEdit.new()   # tee (0,0), straight (0,-1), cup (0,-2): floor x -1..1 m, z -5..1 m
	var block: Array[Vector2i] = []
	for z in range(-10, -6):
		for x in range(-2, 2):
			block.append(Vector2i(x, z))
	_check(ed.paint_snow(block) and ed.hole.snow == [{"x": -2, "z": -10, "w": 4, "d": 4}], "a painted block of snow is saved as one rectangle (%s)" % [ed.hole.snow])
	_check(not ed.paint_snow(block), "painting it again changes nothing")
	var off: Array[Vector2i] = [Vector2i(30, 30), Vector2i(-3, -9)]
	_check(ed.paint_snow(off) and ed.snow_at(Vector2i(-3, -9)) and not ed.snow_at(Vector2i(30, 30)), "snow only goes where there is floor")
	var hole_in: Array[Vector2i] = [Vector2i(0, -9)]
	_check(ed.paint_snow(hole_in, false) and not ed.snow_at(Vector2i(0, -9)) and ed.snow_at(Vector2i(1, -9)) and ed.snow_cells().size() == 16, "one square cleared out of the middle")
	var back := HoleData.from_json(ed.hole.to_json())
	_check(back != null and HoleEdit.new(back).snow_cells().keys().size() == 16 and back.load_warnings.is_empty(), "it saves and loads the same squares (%d rectangles)" % ed.hole.snow.size())
	ed.undo()
	_check(ed.snow_at(Vector2i(0, -9)), "undo puts the square back")
	_check(HoleEdit.pack_snow({Vector2i(0, 0): true, Vector2i(1, 0): true, Vector2i(0, 1): true, Vector2i(1, 1): true, Vector2i(5, 1): true}).size() == 2, "rows with the same run join into one rectangle")
	for type in ["snowman", "nutcracker", "door_slammer", "present_lad", "present", "lantern"]:
		if not HoleEdit.OBJECTS.has(type) or WorkshopPalette.group_of(type) == "Props":
			_check(false, "%s is in the workshop's palette" % type)
	_check(ed.place_object("door_slammer", Vector2(0, -2), 180, true) >= 0 and ed.place_object("lantern", Vector2(0.5, -1), 0, true) >= 0, "the workshop places a Door-Slammer and a lantern")


func _test_workshop() -> void:
	WorkshopBase.AUTOSAVE = "user://test_yule_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://test_yule_autosave_path.txt"
	WorkshopBase.force_vr = true
	WorkshopBase.session = HoleEdit.new()
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	for i in 2:
		await physics_frame
	ws.pointer.global_transform = Transform3D(Basis.looking_at(Vector3.UP, Vector3.BACK), Vector3(0, 1.2, 0))
	var edit: HoleEdit = ws.edit
	var r: XRController3D = ws.right
	var at := func(p: Vector3) -> void:
		r.global_transform = Transform3D(Basis.IDENTITY, ws.content.to_global(p) + Vector3(0, 0.01, 0) - Workshop.TIP_OFFSET)
	var input := func(inp: Dictionary) -> void:
		ws.fake_input[r.name] = inp
		for i in 2:
			await physics_frame
	_check("snow" in ws._tool_buttons and "snow" in WorkshopBase.TOOLS, "the workshop has a Snow tool")
	ws.set_tool("snow")
	at.call(Vector3(-0.4, 0, -2.1))
	await input.call({})
	_check(ws.fine_cursor.visible, "the snow brush shows its footprint")
	var undo_before := edit._undo.size()
	await input.call({"trigger": 1.0})
	at.call(Vector3(0.1, 0, -2.1))
	await input.call({"trigger": 1.0})
	at.call(Vector3(0.6, 0, -2.1))
	await input.call({"trigger": 1.0})
	await input.call({})
	_check(edit.snow_cells().size() >= 10 and edit.snow_at(Vector2i(0, -9)), "a trigger drag lays fresh snow (%d squares)" % edit.snow_cells().size())
	_check(edit._undo.size() == undo_before + 1, "the whole drag is one undo step")
	for i in 3:
		await physics_frame
	_check(ws.hole_root.get_node_or_null("SnowSheet") != null, "the snow shows on the model")
	var laid := edit.snow_cells().size()
	await input.call({"trigger": 1.0})
	await input.call({})
	_check(edit.snow_cells().size() < laid and not edit.snow_at(Vector2i(2, -9)), "a drag that starts on snow clears it (%d left)" % edit.snow_cells().size())
	await input.call({"stick": Vector2(1, 0)})
	await input.call({})
	_check(ws.fine_size == 4, "stick right makes the snow brush bigger")
	ws.set_tool("paint")
	ws.set_brush("present_lad")
	at.call(Vector3(0.4, 0, -0.5))
	await input.call({})
	_check(ws.ghost.visible and ws.ghost.get_child_count() > 0, "a present shows as a ghost before it is placed")
	await input.call({"trigger": 1.0})
	await input.call({})
	_check(edit.hole.objects.any(func(o): return o.type == "present_lad"), "and the trigger places it")
	for i in 3:
		await physics_frame
	_check(not ws.hole_root.find_children("*", "Present", true, false).is_empty() or ws.hole_root.find_child("Present*", true, false) != null, "it is built into the model")
	ws.queue_free()
	await process_frame
