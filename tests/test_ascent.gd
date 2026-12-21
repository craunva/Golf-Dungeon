extends SceneTree
## Chapter 2 "The Ascent" (2026-12-21), the random half so far:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_ascent.gd
## The "wreck reef" generator profile lays wind lanes on plain level
## straights and the holes still plan within par; WindPlacer's rules (which
## way a cross lane blows beside an open edge, where a tail lane's horn
## stands); the planner refuses a wind putt that also crosses a jump; the
## night "reef" theme; the chapter file and its run with no barrows.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_profile_holes()
	_test_placer()
	_test_planner_jump()
	_test_theme()
	_test_chapter()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _winds(h: HoleData) -> Array:
	return h.objects.filter(func(o): return WindField.is_wind(o))


func _test_profile_holes() -> void:
	var prof := HoleGenerator.profile_from("wreck_reef")
	_check(float(prof.wind) > 0.0 and String(prof.theme) == "reef" and float(prof.open_min) > 0.0,
			"the wreck reef profile asks for wind, the reef theme and some open edges at every difficulty")
	_check(float(HoleGenerator.DEFAULT_PROFILE.wind) == 0.0 and float(HoleGenerator.DEFAULT_PROFILE.open_min) == 0.0,
			"the default profile has no wind and no open-edge floor")
	var plain := HoleGenerator.generate(2, 4242)
	_check(plain != null and _winds(plain).is_empty() and int(plain.get_meta("generator").wind) == 0, "a default hole has no wind")
	var with := 0
	var lanes_ok := true
	var par_ok := true
	var look_ok := true
	var made := 0
	for s: int in [11, 12, 13]:
		var d: int = 2 + (int(s) % 2)
		var h := HoleGenerator.generate(d, 9000 + s, HoleGenerator.DEFAULT_ATTEMPTS, 0.3, null, false, {"profile": "wreck_reef"})
		if h == null:
			continue
		made += 1
		var winds := _winds(h)
		if not winds.is_empty():
			with += 1
		if int(h.get_meta("generator").wind) != winds.size():
			lanes_ok = false
		var lay := HoleLayout.new(h)
		for o in winds:
			var lane := WindField.lane_of(o)
			# Its middle and both ends along the fairway are on level floor at its own height.
			for q: Vector2 in [Vector2.ZERO, Vector2(0, lane.half.y - 0.1), Vector2(0, -(lane.half.y - 0.1)),
					Vector2(lane.half.x - 0.1, 0), Vector2(-(lane.half.x - 0.1), 0)]:
				var y := lay.floor_at(WindField.from_lane(lane, q))
				if is_nan(y) or absf(y - float(lane.y)) > 0.002:
					lanes_ok = false
			var t: Dictionary = h.tiles[lay.tile_at_point(lane.c)]
			if String(t.t) != "straight":
				lanes_ok = false
		var p: Dictionary = HoleGenerator.params(d)
		var shots := HolePlanner.new(h).tee_shots()
		if shots < 1 or h.par < int(p.par[0]) or h.par > int(p.par[1]) or HoleGenerator.par_for(shots) > int(p.par[1]):
			par_ok = false
		if h.theme != "reef" or h.enclosure != "open_sky":
			look_ok = false
	_check(made == 3, "three wreck reef holes are made")
	_check(with >= 2, "most wreck reef holes get wind (%d of %d)" % [with, made])
	_check(lanes_ok, "every lane lies on a plain, level straight and the hole's record counts them")
	_check(par_ok, "the planner plays each within its difficulty's par, wind and all")
	_check(look_ok, "the holes are saved in the reef theme under the open sky")
	var open_low := HoleGenerator._Walk.new(2, 1, null, 0.3, false, prof)
	_check(float(open_low.p.open_share) >= float(prof.open_min) and float(HoleGenerator.params(2).open_share) == 0.0,
			"open_min leaves rails off at a difficulty that has none of its own")


## A lane of plain straights north of the tee: {h, spots}.
func _lane_hole(cells: int) -> Dictionary:
	var h := HoleData.new()
	h.add_tile("tee", 0, 0, 0)
	var spots: Array = []
	for z in range(1, cells + 1):
		h.add_tile("straight", 0, 0, -z)
		spots.append({"cell": Vector2i(0, -z), "heading": "n", "y": 0})
	h.add_tile("cup", 0, 0, -(cells + 1), 180)
	h.refresh()
	return {"h": h, "spots": spots}


func _test_placer() -> void:
	var made := _lane_hole(1)
	var h: HoleData = made.h
	h.add_open_edge(0, 0, -1, "e")
	h.refresh()
	var rng := RandomNumberGenerator.new()
	var prof := HoleGenerator.profile_from("wreck_reef")
	var off := true
	var away := true
	var shape := true
	for s in 12:
		rng.seed = 100 + s
		prof.wind_off_edge = 20.0   # always off the edge
		var o: Dictionary = WindPlacer.lanes(h, made.spots, rng, 3, prof).lanes[0]
		var lane := WindField.lane_of(o)
		if not (lane.dir as Vector2).is_equal_approx(Vector2(1, 0)) or float(lane.accel) > WindPlacer.EDGE_MAX + 0.001:
			off = false
		if absf(lane.half.y * 2.0 - TileCatalog.CELL) > 0.001 or lane.half.x * 2.0 > 1.5 + 0.001 or lane.half.x * 2.0 < 1.0 - 0.001 \
				or absf(lane.c.x) > 0.001 or absf(lane.c.y + 2.0) > TileCatalog.CELL / 2.0 - lane.half.x + 0.03:
			shape = false
		rng.seed = 100 + s
		prof.wind_off_edge = 0.0    # never: in from the edge, towards the rail
		o = WindPlacer.lanes(h, made.spots, rng, 3, prof).lanes[0]
		if not (WindField.lane_of(o).dir as Vector2).is_equal_approx(Vector2(-1, 0)):
			away = false
	_check(off, "beside an open edge a cross lane can blow off it, no stronger than EDGE_MAX")
	_check(away, "or in from the edge, towards the rail")
	_check(shape, "a cross lane is the fairway wide, 1 to 1.5 m deep, inside its cell")

	# Two straights in a row can take a lane along them; its horn stands outside a rail.
	made = _lane_hole(2)
	prof = HoleGenerator.profile_from("wreck_reef")
	var along := 0
	var horn_ok := true
	var tail_only := true
	var heads := 0
	for s in 40:
		for d: int in [1, 4]:
			rng.seed = 500 + s
			var plan := WindPlacer.lanes(made.h, made.spots, rng, d, prof)
			for o: Dictionary in plan.lanes:
				var lane := WindField.lane_of(o)
				if lane.half.y * 2.0 < 2.5:
					continue   # a cross lane
				along += 1
				var head := (lane.dir as Vector2).is_equal_approx(Vector2(0, 1))
				if head:
					heads += 1
					if d < WindPlacer.HEAD_FROM or float(lane.accel) > WindPlacer.HEAD_MAX + 0.001:
						tail_only = false
				if not bool(lane.horn) or absf(absf(float(lane.horn_x)) - WindPlacer.HORN_SIDE) > 0.001 \
						or absf(lane.c.y + 3.0) > 0.001 or absf(lane.c.x) > 0.001:
					horn_ok = false
	_check(along > 0 and heads > 0, "straights in a row get tail and head lanes (%d, %d against the route)" % [along, heads])
	_check(horn_ok, "a lane along the fairway sits on the seam with its horn outside the rail")
	_check(tail_only, "head winds only from difficulty %d, no stronger than HEAD_MAX" % WindPlacer.HEAD_FROM)
	var want_ok := true
	for d in range(1, 6):
		rng.seed = d
		var want := int(WindPlacer.lanes(made.h, made.spots, rng, d, prof).want)
		if want < int(WindPlacer.COUNT[d - 1][0]) or want > int(WindPlacer.COUNT[d - 1][1]):
			want_ok = false
	_check(want_ok, "a hole asks for its difficulty's number of lanes")


func _test_planner_jump() -> void:
	# Tee, a plain straight, a wall jump (kicker and low wall as the generator lays them), two more straights.
	var made := _lane_hole(4)
	var h: HoleData = made.h
	h.add_object("kicker", 0, 0, -2, 0, {"offset": [0.0, 0.45], "size": [1.6, 0.12, 0.4]})
	h.add_object("low_wall", 0, 0, -2, 0, {"offset": [0.0, -0.05], "size": [1.2, 0.06, 0.12]})
	h.refresh()
	var a := Vector2(0, -1.0)   # short of the lane, which starts at -1.25
	var b := Vector2(0, -6)
	var calm := HolePlanner.new(h)
	_check(not calm.jumpers.is_empty() and calm.shot_ok(a, b, false), "without wind the planner putts over the wall jump")
	h.add_object(WindField.TYPE, 0, 0, -1, 270, {"size": [1.5, 2.0], "strength": 1.0})
	h.refresh()
	var blown := HolePlanner.new(h)
	_check(blown.wind_shot(a, b, false).is_empty() and not blown.shot_ok(a, b, false),
			"a putt through a wind lane and over a jump is refused (the wind sums know no jumps)")
	_check(blown.shot_ok(Vector2(0, -3.2), Vector2(0, -6), false), "the jump alone is still fine on the same hole")


func _test_theme() -> void:
	var t := HoleTheme.get_theme("reef")
	_check(t.id == "reef" and t.palette.has("env_night") and t.palette.has("env_cloud"), "the reef theme is a night under cloud")
	_check(t.rail_material(0) == t.rail_material(2) and t.rail_material(0) != t.material("stone_light", 0)
			and t.post_material() != t.rail_material(0), "in grey-box its rails are one ship's-oak material and its posts another")
	_check(t.kit_material() != HoleTheme.get_theme("dungeon").kit_material(), "and the tile kit's stonework is recoloured to the reef's rock")
	var h := HoleData.test_hole()
	var holder := Node3D.new()
	root.add_child(holder)
	t.build_environment(holder, h)
	var env := holder.get_node("Environment") as WorldEnvironment
	var sky_mat := env.environment.sky.sky_material as ShaderMaterial if env.environment.sky else null
	_check(sky_mat != null and sky_mat.shader == HoleTheme.CLOUD_SKY, "it hangs the overcast sky")
	_check(holder.get_node_or_null("Snowfall") == null, "no snow falls on the reef")
	holder.free()
	holder = Node3D.new()
	root.add_child(holder)
	HoleTheme.get_theme("yule").build_environment(holder, h)
	var yule_sky := (holder.get_node("Environment") as WorldEnvironment).environment.sky.sky_material as ShaderMaterial
	_check(holder.get_node_or_null("Snowfall") != null and yule_sky.shader == HoleTheme.NIGHT_SKY, "The Longest Night keeps its stars and snowfall")
	holder.free()


func _test_chapter() -> void:
	var def := ChapterDef.load_file("res://chapters/chapter_2.json")
	_check(def != null and def.id == "chapter_2" and def.theme == "reef" and def.scenery == "open" and def.preview
			and String(def.generator.name) == "wreck_reef" and not def.bonus, "chapter 2 loads: reef theme, wreck reef holes, open scenery, a preview")
	if def == null:
		return
	var old_progress := ChapterDef.progress_path
	ChapterDef.progress_path = "user://test_ascent_progress.cfg"
	DirAccess.remove_absolute(ChapterDef.progress_path)
	var list := ChapterDef.all()
	var k := list.map(func(c): return c.id).find("chapter_2")
	_check(k == 1 and ChapterDef.is_unlocked(list, k), "it is the second chapter and open before chapter 1 is cleared, as a preview")
	def.preview = false
	var locked: Array[ChapterDef] = [list[0], def]
	_check(not ChapterDef.is_unlocked(locked, 1), "without the preview key it waits for chapter 1")
	def.preview = true
	ChapterDef.progress_path = old_progress
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, 7, RunState.LENGTH, def)
	_check(d.chapter != null and d.chapter.mound_groups.is_empty() and not d.chapter.forest, "its run has no barrows and no forest")
	_check(d.state.length == 18 and String(d.state.gen_profile.name) == "wreck_reef", "18 holes, made by the wreck reef profile")
	RunDirector.stop(self)
