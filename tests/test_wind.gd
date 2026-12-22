extends SceneTree
## Wind lanes (WindField, chapter 2's gimmick, 2026-12-21):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_wind.gd
## A lane is a hole object that moves and turns with its hole, pushes a real
## ball the way it blows (across, with and against a putt) and nothing
## outside it, shows as a sheet with gusts and a horn, and the planner and
## bot aim off for it. The workshop places and resizes one.

const Workshop := preload("res://scripts/editor/workshop.gd")
const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")
const WorkshopPalette := preload("res://scripts/editor/workshop_palette.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_lanes()
	_test_look()
	await _test_roll()
	await _test_planner_and_bot()
	await _test_workshop()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## A green three cells wide and `cells` long north of the tee, railed all round.
func _green(cells: int) -> HoleData:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0)
	for z in range(1, cells + 1):
		for x in [-1, 0, 1]:
			h.add_tile("plaza", x, 0, -z)
	h.refresh()
	return h


## A wind lane by its middle in hole metres (on cell centres here).
func _wind(h: HoleData, mid: Vector2, size: Vector2, r: int, more := {}) -> void:
	var cell := Vector2i(roundi(mid.x / TileCatalog.CELL), roundi(mid.y / TileCatalog.CELL))
	var off := TileCatalog.unrotate_point(mid - Vector2(cell) * TileCatalog.CELL, r)
	var params := {"size": [size.x, size.y], "offset": [off.x, off.y]}
	params.merge(more)
	h.add_object(WindField.TYPE, cell.x, 0, cell.y, r, params)


func _test_lanes() -> void:
	var h := _green(4)
	_check(WindField.from_hole(h) == null, "a hole without wind has no wind field")
	_wind(h, Vector2(0, -4), Vector2(2, 6), 270)   # blowing east across the whole green, 2 m of the way up it
	var f := WindField.from_hole(h)
	_check(f != null and f.lanes.size() == 1 and (f.lanes[0].dir as Vector2).is_equal_approx(Vector2(1, 0)), "a lane turned 270 blows east")
	_check(f.in_lane(Vector2(2.9, -3.1)) and f.in_lane(Vector2(-2.9, -4.9)) and not f.in_lane(Vector2(0, -2.9)) and not f.in_lane(Vector2(0, -5.1)) and not f.in_lane(Vector2(3.1, -4)),
			"its size is [across, along] the wind")
	var push := f.accel_at(Vector3(0, 0.02, -4))
	_check(push.is_equal_approx(Vector3(BallPhysics.WIND_ACCEL, 0, 0)) and f.accel_at(Vector3(0, 0.02, -2)) == Vector3.ZERO,
			"inside it the push is WIND_ACCEL along the wind, outside nothing")
	_check(f.accel_at(Vector3(0, 1.0, -4)) == push and f.accel_at(Vector3(0, WindField.HEIGHT + 0.5, -4)) == Vector3.ZERO and f.accel_at(Vector3(0, -1.0, -4)) == Vector3.ZERO,
			"it pushes a ball in the air above the lane, not one far over or under it")
	_check(f.crosses(Vector2(0, 0), Vector2(0, -7)) and not f.crosses(Vector2(0, 0), Vector2(0.5, -2.5)), "a line through the lane crosses it, one short of it does not")
	var back := HoleData.from_json(h.to_json())
	_check(back != null and back.load_warnings.is_empty() and WindField.from_hole(back).lanes[0].half == f.lanes[0].half, "a wind lane saves and loads with the hole")
	# Overlapping lanes add up.
	_wind(h, Vector2(0, -4), Vector2(2, 2), 0, {"strength": 0.6})
	var both := WindField.from_hole(h).accel_at(Vector3(0, 0.02, -4))
	_check(both.is_equal_approx(Vector3(BallPhysics.WIND_ACCEL, 0, -0.6)), "where two lanes overlap their pushes add")
	# The chapter map moves and turns the hole: the lane stays over the same
	# floor and blows the same way relative to it.
	var one := _green(4)
	_wind(one, Vector2(2, -6), Vector2(2, 2), 270)   # over the plaza at (1, -3), blowing away from the middle column
	var ok := true
	for rot in 4:
		for o in [Vector3i.ZERO, Vector3i(5, 2, -3)]:
			var w := ChapterLayout.placed(one, o, rot)
			var lane: Dictionary = WindField.from_hole(w).lanes[0]
			# The way the turned green runs, from its tee and the tile next to it.
			var tee := Vector2(w.tee.x, w.tee.z)
			var north := Vector2.ZERO   # the way the green runs from the tee
			for t in w.tiles:
				if t.t != "tee" and Vector2(t.x, t.z).distance_to(tee / TileCatalog.CELL) < 1.01:
					north = (Vector2(t.x, t.z) * TileCatalog.CELL - tee).normalized()
			var east := Vector2(-north.y, north.x)
			var want := tee + north * 6.0 + east * 2.0
			if not (lane.c as Vector2).is_equal_approx(want) or not (lane.dir as Vector2).is_equal_approx(east) or not is_equal_approx(float(lane.y), w.tee.y):
				ok = false
				print("    rot %d offset %s: lane at %s blowing %s, wanted %s blowing %s" % [rot, o, lane.c, lane.dir, want, east])
	_check(ok, "a lane moves and turns with its hole")
	# A boss may turn the wind: the lane's rectangle stays.
	f.set_wind(0, Vector2(0, 1), 2.0)
	_check(f.rev == 1 and f.accel_at(Vector3(2.5, 0.02, -4)).is_equal_approx(Vector3(0, 0, 2.0)) and not f.in_lane(Vector2(0, -5.5)), "set_wind turns the wind without moving the lane")


func _test_look() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var h := _green(4)
	_wind(h, Vector2(0, -4), Vector2(2, 6), 270)
	_wind(h, Vector2(0, -7), Vector2(2, 2), 0, {"horn": false})
	var built := HoleBuilder.build(h, world)
	var lanes: Array[Node] = []
	for n in (built.root as Node).get_children():
		if n is WindLane:
			lanes.append(n)
	_check(built.wind != null and (built.wind as WindField).lanes.size() == 2 and lanes.size() == 2, "the builder hands the ball's wind over and draws each lane")
	# The floor under a lane is plain felt (Casey): the gusts alone show it,
	# so they reach both its edges and keep inside it.
	var gusts := (lanes[0] as Node).get_node_or_null("Gusts") as MeshInstance3D
	var left := INF
	var right := -INF
	var low := INF
	for v: Vector3 in (gusts.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] if gusts else PackedVector3Array()):
		left = minf(left, v.x)
		right = maxf(right, v.x)
		low = minf(low, v.y)
	_check((lanes[0] as Node).find_children("*", "MeshInstance3D", false, false) == [gusts], "a lane lays nothing on the floor: its gusts are its only mesh")
	_check(left >= -1.0 and left < -0.9 and right <= 1.0 and right > 0.9 and low > 0.0 and low < 0.15,
			"the gusts fill a 2 m lane from edge to edge, down to the felt (%.2f to %.2f, from %.2f up)" % [left, right, low])
	(built.wind as WindField).set_wind(0, (built.wind as WindField).lanes[0].dir, 2.0 * BallPhysics.WIND_ACCEL)
	(lanes[0] as WindLane)._apply()
	_check(is_equal_approx(float((gusts.material_override as ShaderMaterial).get_shader_parameter("strength")), 2.0), "a stronger wind shows in its gusts")
	_check((lanes[1] as Node).get_node_or_null("Horn") == null, "a lane with horn off has no horn")
	# The horn, before the builder merges its pieces into the hole's meshes.
	var loose := Node3D.new()
	root.add_child(loose)
	var horn := (HoleBuilder.build(h, loose, null, {"merge": false}).root as Node).find_child("Horn", true, false)
	_check(horn != null and (horn.find_child("Lur", true, false) != null) == PaletteModels.has("wind_horn") and horn.find_children("*", "MeshInstance3D", true, false).size() >= 3,
			"a lane's horn is the Blender lur when that model is there, a plain horn when not (on its post, under its pennant)")
	loose.free()
	var walls := 0
	for n in (lanes[0] as Node).find_children("*", "CollisionShape3D", true, false):
		walls += 1
	_check(walls == 0, "nothing of a lane can be hit")
	world.free()
	var plain := Node3D.new()
	root.add_child(plain)
	_check(HoleBuilder.build(_green(2), plain).wind == null, "a hole without wind builds none")
	plain.free()


## Real putts on `h`: each [from, dir, speed] in turn, from rest. Returns
## where each came to rest. `wait` first lets a placed ball lie that long.
func _putts(h: HoleData, putts: Array, wait := 0.0) -> Array[Vector3]:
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
	var out: Array[Vector3] = []
	for p in putts:
		ball.place(p[0])
		for i in 6 + int(wait * 90.0):
			await physics_frame
		if float(p[2]) > 0.0:
			ball.putt(p[1], float(p[2]))
			var t := 0.0
			await physics_frame
			while not ball.at_rest and t < 30.0:
				await physics_frame
				t += 1.0 / 90.0
		out.append(ball.global_position)
	vp.queue_free()
	return out


func _test_roll() -> void:
	var old := HoleBot.speed_up(4)
	var north := Vector3.FORWARD
	var calm := _green(5)
	var felt := await _putts(calm, [[Vector3.ZERO, north, 3.5]])
	# Across: a lane over the whole width, 1.5 m deep, blowing east.
	var cross := _green(5)
	_wind(cross, Vector2(0, -4), Vector2(1.5, 6), 270)
	var c := await _putts(cross, [[Vector3.ZERO, north, 4.2], [Vector3.ZERO, north, 5.5]])
	_check(absf(felt[0].x) < 0.02 and c[0].x > 0.25 and c[1].x > 0.08 and c[1].x < c[0].x,
			"a cross wind carries a putt downwind of its line, a firm one less (%.2f m at 4.2 m/s, %.2f m at 5.5 m/s, %.3f m on felt)" % [c[0].x, c[1].x, felt[0].x])
	_check(c[0].z < -5.0 and c[1].z < c[0].z, "and it still rolls on up the green (%.2f m, %.2f m)" % [-c[0].z, -c[1].z])
	# With and against: lanes up the middle column, from 3 m to 7 m.
	var tail := _green(5)
	_wind(tail, Vector2(0, -5), Vector2(2, 4), 0)
	var head := _green(5)
	_wind(head, Vector2(0, -5), Vector2(2, 4), 180)
	var t := await _putts(tail, [[Vector3.ZERO, north, 3.5], [Vector3(0, 0, -2.5), north, 1.2]])
	var hd := await _putts(head, [[Vector3.ZERO, north, 3.5], [Vector3(0, 0, -2.5), north, 1.5]])
	_check(t[0].z < felt[0].z - 0.8 and hd[0].z > felt[0].z + 0.4, "a tail wind lengthens the putt and a head wind shortens it (%.2f m, %.2f m, %.2f m on felt)" % [-t[0].z, -hd[0].z, -felt[0].z])
	_check(t[1].z < -7.0, "a tail wind carries a soft putt to the lane's end (%.2f m)" % -t[1].z)
	_check(hd[1].z > -3.0, "a head wind sends back a putt too soft to get through (it lies at %.2f m, the lane starts at 3)" % -hd[1].z)
	# A ball at rest is not moved, and nothing stops in a lane this strong.
	var still := await _putts(cross, [[Vector3(0, 0, -4), north, 0.0]], 1.0)
	_check(still[0].distance_to(Vector3(0, GolfBall.RADIUS, -4)) < 0.01, "a ball lying in a lane stays where it is until it is hit")
	var dribble := await _putts(cross, [[Vector3(0, 0, -2.75), north, 1.3]])
	_check(dribble[0].x > 2.7, "a putt that dies in the lane is carried to the downwind rail and comes to rest there (%s)" % dribble[0].snapped(Vector3.ONE * 0.01))
	# A breeze weaker than the felt's hold lets a ball stop in it.
	var breeze := _green(5)
	_wind(breeze, Vector2(0, -4), Vector2(1.5, 6), 270, {"strength": 0.25})
	var soft := await _putts(breeze, [[Vector3(0, 0, -2.75), north, 1.3]])
	_check(WindField.from_hole(breeze).in_lane(Vector2(soft[0].x, soft[0].z)) and soft[0].x < 1.0, "a ball can stop in a light breeze (%s)" % soft[0].snapped(Vector3.ONE * 0.01))
	HoleBot.restore(old)


func _test_planner_and_bot() -> void:
	# A lane one cell wide with its east side open beside a cross wind
	# blowing east: a straight putt at the cup goes over the edge.
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0)
	for z in range(1, 5):
		h.add_tile("plaza", 0, 0, -z)
	h.add_object("cup", 0, 0, -4, 0, {})
	h.par = 2
	_wind(h, Vector2(0, -4), Vector2(1.5, 2), 270)
	h.add_open_edge(0, 0, -2, "e")
	h.add_open_edge(0, 0, -3, "e")
	h.refresh()
	var pl := HolePlanner.new(h)
	var in_lane := 0
	for w in pl.waypoints.slice(1):
		if pl._wind.in_lane(Vector2(w.x, w.z)):
			in_lane += 1
	_check(in_lane == 0 and pl.waypoints.size() > 5, "the planner stops nowhere inside a lane (%d points)" % pl.waypoints.size())
	var a := Vector2(0, 0)
	var b := Vector2(0, -6.5)
	var shot := pl.wind_shot(a, b, false)
	_check(not shot.is_empty() and (shot.dir as Vector2).x < -0.02 and float(shot.speed) > 2.0, "a putt through the cross wind is aimed upwind of its target (%s)" % [shot])
	if not shot.is_empty():
		var old := HoleBot.speed_up(4)
		var d: Vector2 = shot.dir
		var rest := await _putts(h, [[Vector3.ZERO, Vector3(d.x, 0, d.y), float(shot.speed)]])
		_check(Vector2(rest[0].x, rest[0].z).distance_to(b) < 0.3, "and the real ball stops by the target (%.2f m off)" % Vector2(rest[0].x, rest[0].z).distance_to(b))
		HoleBot.restore(old)
	_check(pl.tee_shots() >= 1 and pl.tee_shots() <= 2, "the planner finds its way to the cup (%d putts)" % pl.tee_shots())
	var old2 := HoleBot.speed_up(4)
	var bot := HoleBot.new()
	root.add_child(bot)
	var res: Dictionary = await bot.play(h, 5)
	_check(res.ok and res.falls == 0, "the bot holes out through the wind without falling (%d strokes, %d falls%s)" % [res.strokes, res.falls, "" if res.ok else ", " + str(res.reason)])
	bot.queue_free()
	# The test greens load and the bot plays them.
	for path in ["res://holes/wind_lab.json", "res://holes/wind_deck.json"]:
		var hole := HoleData.load_json(path)
		var lanes := 0 if hole == null or WindField.from_hole(hole) == null else WindField.from_hole(hole).lanes.size()
		_check(lanes >= 2, "%s loads with its wind (%d lanes)" % [path.get_file(), lanes])
		if hole == null:
			continue
		var b2 := HoleBot.new()
		root.add_child(b2)
		var r2: Dictionary = await b2.play(hole, hole.par + 4)
		_check(r2.ok, "the bot holes out on %s (%d strokes, %d falls%s)" % [path.get_file(), r2.strokes, r2.falls, "" if r2.ok else ", " + str(r2.reason)])
		b2.queue_free()
	HoleBot.restore(old2)


func _test_workshop() -> void:
	_check(HoleEdit.OBJECTS.has(WindField.TYPE) and WorkshopPalette.group_of(WindField.TYPE) == "Moving" and WorkshopPalette.brush_label(WindField.TYPE) == "Wind lane",
			"the wind lane is in the workshop's palette")
	# Mirroring a copy flips the wind and its horn's side.
	var ed := HoleEdit.new()
	var placed := ed.place_object(WindField.TYPE, Vector2(0, -2), 270, true)
	_check(placed >= 0, "the workshop places a wind lane")
	ed.set_object_param(placed, "horn_x", 1.3)
	var clip := ed.clip_from(ed.select_box(Vector2i(-4, -4), Vector2i(4, 4)), Vector2i.ZERO)
	var flipped := HoleEdit.mirror_clip(clip)
	var mo: Dictionary = {}
	for item in flipped.objects:
		if WindField.is_wind(item.o):
			mo = item.o
	_check(not mo.is_empty() and int(mo.r) == 90 and is_equal_approx(float(mo.params.horn_x), -1.3), "a mirrored lane blows the other way and its horn changes sides")
	WorkshopBase.AUTOSAVE = "user://test_wind_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://test_wind_autosave_path.txt"
	WorkshopBase.force_vr = true
	WorkshopBase.session = ed
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	for i in 2:
		await physics_frame
	ws.part_index = placed
	_check(ws.part_summary().begins_with("Wind lane: 2.0 m long, 1.5 m wide"), "its settings show under the objects (%s)" % ws.part_summary())
	var ok: bool = ws.adjust_part("travel", 1.0) and ws.adjust_part("width", -1.0) and ws.adjust_part("period", -0.5)
	var lane := WindField.lane_of(ed.hole.objects[placed])
	_check(ok and is_equal_approx(lane.half.y, 1.25) and is_equal_approx(lane.half.x, 0.5) and is_equal_approx(float(lane.accel), BallPhysics.WIND_ACCEL + WindField.STRENGTH_STEP),
			"Longer, Narrower and Faster change its length, width and push (%s, %.2f)" % [lane.half * 2.0, float(lane.accel)])
	for i in 4:
		await physics_frame
	var shown := 0
	for n in ws.find_children("*", "", true, false):
		if n is WindLane:
			shown += 1
	_check(shown >= 1, "the lane shows on the workshop's model")
	ws.queue_free()
	for i in 2:
		await physics_frame
