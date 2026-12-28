extends SceneTree
## Chapter 2 "The Ascent" (2026-12-21), the random half so far:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_ascent.gd
## The "wreck reef" generator profile lays wind lanes on plain level
## straights and the holes still plan within par; WindPlacer's rules (which
## way a cross lane blows beside an open edge, where a tail lane's horn
## stands); the planner refuses a wind putt that also crosses a jump; the
## night "reef" theme; the chapter file and its run with no barrows; the
## reef scenery (ReefPlan, ReefBuilder, ReefFar): a floating rock a hole
## with no shoulder where a ball can roll off, wrecks clear of greens and
## walks, gangways still laid, far rocks never level with the holes; the
## reef's enemy looks (ghost oarsmen, raven, barrel-roller): other pictures
## on the same kinds, sizes and rules. The handcrafted half so far: the
## fleet course style (FleetCourse: ships, a pier and the Eagle's Field as
## decks to walk, whole under a green but open round its cup, a mast clear
## of the green, a gangplank to the next hole's deck unless the decks
## touch), the dawn "fleet" theme, and a chapter in two places (the reef
## below, the fleet above): only the side being played is shown, no walkway
## joins them, and the game swaps night for dawn at the first fleet hole.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_profile_holes()
	_test_placer()
	_test_planner_jump()
	_test_theme()
	_test_chapter()
	_test_reef()
	_test_looks()
	_test_fleet()
	_test_longship()
	_test_props()
	_test_two_sides()
	await _test_fleet_run()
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
	_check(def != null and def.id == "chapter_2" and def.theme == "reef" and def.scenery == "reef" and def.preview
			and String(def.generator.name) == "wreck_reef" and not def.bonus, "chapter 2 loads: reef theme, wreck reef holes, reef scenery, a preview")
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
	_check(d.chapter != null and d.chapter.mound_groups.is_empty() and not d.chapter.forest and d.chapter.reef,
			"its run has no barrows and no forest: it is laid out as the reef")
	_check(d.state.length == 18 and String(d.state.gen_profile.name) == "wreck_reef", "18 holes, made by the wreck reef profile")
	RunDirector.stop(self)


func _test_reef() -> void:
	print("The reef round the holes")
	var lay := ChapterLayout.new()
	lay.theme = "reef"
	lay.reef = true
	var count := 5
	for i in count:
		var h := HoleGenerator.generate(2 + i % 3, 9100 + i, HoleGenerator.DEFAULT_ATTEMPTS, 0.3, null, false, {"profile": "wreck_reef"})
		if h == null or lay.place_next(h) == null:
			_check(false, "reef hole %d is made and placed" % (i + 1))
			return
	_check(lay.scenery.size() == count and lay.scenery.all(func(e): return e.kind == "reef" and e.holes == [int(e.index)]),
			"one floating rock a hole, planned as the hole is placed")
	var greens := {}
	var walks := {}
	for pl in lay.placements:
		for c in pl.cells:
			greens[c] = true
	for con in lay.connectors:
		for c in con.cells:
			walks[c] = true
	var drop_wrong := 0
	var drops := 0
	var on_green := 0
	var wreck_wrong := 0
	var wrecks := 0
	var kept := 0
	var sunk := true
	for e in lay.scenery:
		var h: HoleData = lay.hole(int(e.index))
		var rock := {}
		for c in (e.shoulder as Array) + (e.shoulder2 as Array):
			rock[c] = true
			on_green += 1 if greens.has(c) else 0
		for edge in h.open_edges:
			var out: Vector2i = Vector2i(int(edge.x), int(edge.z)) + TileCatalog.DIR_VEC[String(edge.d)]
			drops += 1
			drop_wrong += 1 if rock.has(out) else 0
		sunk = sunk and float(e.top) < h.min_floor_y() and float(e.top) > h.min_floor_y() - 0.2
		if not (e.wreck as Dictionary).is_empty():
			wrecks += 1
			for c in e.wreck_cells:
				wreck_wrong += 1 if greens.has(c) or walks.has(c) else 0
				kept += 1 if lay.near_extra.has(c) and lay.blocked_extra.has(c) else 0
	_check(drops > 0 and drop_wrong == 0, "no rock lies straight out of an open edge: a ball that rolls off drops clear (%d edges)" % drops)
	_check(on_green == 0 and sunk, "the shoulders keep off every green and sit just under their own hole's lowest felt")
	_check(wrecks > 0 and wreck_wrong == 0 and kept > 0, "wrecks (%d of %d rocks) lie clear of every green and walk, their cells kept for them" % [wrecks, count])
	var plain: Variant = MoundPlan.to_plain(lay.scenery[0])
	var back: Dictionary = MoundPlan.from_plain(JSON.parse_string(JSON.stringify(plain)))
	var b0 := MoundBuilder.build(lay.scenery[0])
	var b1 := MoundBuilder.build(back)
	var node := MoundBuilder.make_node(b0)
	get_root().add_child(node)
	var shapes := node.find_children("*", "CollisionShape3D", true, false).size()
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	var faces := (meshes[0] as MeshInstance3D).mesh.get_faces().size() if meshes.size() == 1 else 0
	_check(faces > 900 and shapes == 0, "a rock builds as one mesh (%d triangles) with nothing for a ball or a player to hit" % (faces / 3))
	_check(MoundBuilder.make_mesh(b1).get_faces().size() == faces, "a co-op guest builds the same rock from the plan it is sent")
	node.free()
	var copy := ChapterLayout.new()
	copy.merge_dict(lay.to_dict())
	_check(copy.reef, "the reef flag travels with the layout")
	var root := Node3D.new()
	get_root().add_child(root)
	var st := ChapterStage.new()
	st.layout = lay
	st.theme = HoleTheme.get_theme("reef")
	root.add_child(st)
	st.show_hole(0)
	_check(st.scenery_nodes.has("reef0") and st.needs_walkway(1), "on hole 1 its rock stands, and a gangway is still laid to hole 2")
	var far := st.get_node_or_null("ReefFar") as ReefFar
	_check(far != null and far.count() > 10 and far.get_child_count() == ReefFar.VARIANTS.size(),
			"far rocks hang all round (%d of them, %d draws)" % [far.count() if far else 0, far.get_child_count() if far else 0])
	# Never level with the holes: over a wide patch of sky, every far rock
	# is clear above the tallest hole or clear below the deepest hole rock.
	var lo := far.level_y
	var drift := 0.0
	for i in count:
		drift = maxf(drift, absf(lay.hole(i).min_floor_y() - lo))
	_check(is_equal_approx(lay.hole(0).min_floor_y(), lo) and drift < ReefFar.DRIFT,
			"the far rocks hang by the first hole's level, and the later holes stay near it (%.1f m off at most)" % drift)
	var level_wrong := 0
	var seen := 0
	var same := true
	for sx in range(-6, 7):
		for sz in range(-6, 7):
			var list := ReefFar.rocks_in(far.run_seed, Vector2i(sx, sz), far.level_y)
			var again := ReefFar.rocks_in(far.run_seed, Vector2i(sx, sz), far.level_y)
			same = same and list.size() == again.size()
			for n in list.size():
				seen += 1
				var xf: Transform3D = list[n].xf
				var reach: Array = ReefFar.span(int(list[n].variant))
				var scale := xf.basis.get_scale().y
				var top := xf.origin.y + float(reach[0]) * scale
				var tip := xf.origin.y - float(reach[1]) * scale
				same = same and n < again.size() and (again[n].xf as Transform3D).is_equal_approx(xf)
				if not (tip > lo + ReefFar.DRIFT + 8.0 or top < lo - ReefFar.DRIFT - float(ReefBuilder.DEPTH[1]) - 4.0):
					level_wrong += 1
	_check(seen > 100 and level_wrong == 0, "none of %d far rocks is level with the holes or their rocks" % seen)
	_check(same, "and they stand where they stood: the same sky for the same run")
	root.free()


func _test_looks() -> void:
	print("The reef's enemies")
	var reef := HoleTheme.get_theme("reef")
	_check(reef.enemy_looks == {CombatRules.SHIELD: "oarsmen", CombatRules.CASTER: "raven", CombatRules.BOWLER: "barrel_roller",
			CombatRules.RUNE_STONE: "great_horn"}
			and HoleTheme.get_theme("dungeon").enemy_looks.is_empty(),
			"on the reef the shield wall, caster, troll bowler and rune stone wear other pictures; the barrow's wear their own")
	for kind: String in reef.enemy_looks:
		var look := String(reef.enemy_looks[kind])
		var own: Image = Cutout.pixels(Cutout.textures(kind)[0])
		var img: Image = Cutout.pixels(Cutout.textures(look)[0])
		var differ := 0
		var foot := 0
		for y in range(0, img.get_height(), 4):
			for x in range(0, img.get_width(), 4):
				differ += 1 if not img.get_pixel(x, y).is_equal_approx(own.get_pixel(x, y)) else 0
		for x in img.get_width():
			foot += 1 if img.get_pixel(x, img.get_height() - 4).a > 0.9 else 0
		_check(Cutout.base_of(look) == kind and img.get_size() == own.get_size() and differ > 400
				and img.get_pixel(0, 0).a < 0.1 and foot > img.get_width() / 8,
				"%s: its own picture on the %s's board size, carved down to its foot" % [look, kind])
		_check(Cutout.picture_size(look) == Cutout.picture_size(kind) and Cutout.body_width(look) == Cutout.body_width(kind)
				and absf(Cutout.height_of(look) - Cutout.height_of(kind)) < 0.05,
				"%s stands %.2f m, within 5 cm of the %s the planner goes by (%.2f m)" % [look, Cutout.height_of(look), kind, Cutout.height_of(kind)])
	var made: Dictionary = _lane_hole(3)
	var h: HoleData = made.h
	h.objects.append({"type": CombatRules.SHIELD, "x": 0, "y": 0, "z": -2, "r": 0, "params": {}})
	h.objects.append({"type": CombatRules.SLIME, "x": 0, "y": 0, "z": -3, "r": 0, "params": {}})
	var holder := Node3D.new()
	root.add_child(holder)
	h.theme = "reef"
	var built := HoleBuilder.build(h, holder)
	var wall: Cutout = built.enemies[0]
	var slime: Cutout = built.enemies[1]
	var top := 0.0
	for p in (wall.get_node("Board") as CollisionShape3D).shape.points:
		top = maxf(top, p.y)
	_check(wall.kind == CombatRules.SHIELD and wall.look == "oarsmen" and is_equal_approx(top, Cutout.height_of("oarsmen")),
			"a shield wall built on a reef hole is still a shield wall, in the oarsmen's picture and outline")
	_check(slime.look == CombatRules.SLIME, "a kind the reef has no look for wears its own")
	holder.free()
	holder = Node3D.new()
	root.add_child(holder)
	h.theme = "dungeon"
	var plain: Cutout = HoleBuilder.build(h, holder).enemies[0]
	_check(plain.look == CombatRules.SHIELD, "the same hole in the barrow's theme has the plain shield wall")
	_check(Cutout.make(0, CombatRules.SLIME, "raven").look == CombatRules.SLIME, "a look is only worn by its own kind")
	holder.free()


## The walk floor's height under (x, z), -INF where there is none.
func _floor_under(faces: PackedVector3Array, x: float, z: float) -> float:
	var best := -INF
	var p := Vector2(x, z)
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i + 1]
		var c := faces[i + 2]
		if not Geometry2D.point_is_inside_triangle(p, Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z)):
			continue
		var n := (b - a).cross(c - a)
		if absf(n.y) > 1e-6:
			best = maxf(best, a.y - (n.x * (x - a.x) + n.z * (z - a.z)) / n.y)
	return best


func _test_fleet() -> void:
	print("The fleet course")
	var shape := func(hole: int, pos: Vector3, size: Vector2, dressing: String) -> Dictionary:
		return {"kind": "terrace", "pos": pos, "yaw": 0.0, "size": size, "hole": hole, "note": "", "dressing": dressing, "name": "T%d" % hole}
	var plan := {"style": "fleet", "seed": 3, "area": Rect2(-30, -100, 90, 130), "shapes": [
			shape.call(10, Vector3(0, 0, 0), Vector2(8, 22), "ship"),
			shape.call(11, Vector3(20, 2, -10), Vector2(8, 22), "ship_aft"),
			shape.call(12, Vector3(20, 4, -50), Vector2(8, 16), "pier"),
			shape.call(13, Vector3(20, 4, -73), Vector2(24, 24), "field")]}
	var made: Dictionary = _lane_hole(3)
	var arr := ChapterArrangement.fit_to_course([made.h], plan, null, 10)
	var e: Dictionary = arr.entries[0]
	var hole := ChapterLayout.placed(made.h, e.offset, int(e.rot))
	var bare := Course.build(plan, {})
	var built := Course.build(plan, {"pads": Course.pads_from([hole])})
	var faces: PackedVector3Array = built.floor_faces
	_check(bare.has("planks") and int(bare.tris) > 2000 and int(bare.tris) < 56000,
			"a course in the fleet style is built by FleetCourse (%d triangles for two ships, a pier and the field)" % int(bare.tris))
	var deck := 0.0 - FleetCourse.SINK
	_check(absf(hole.tee.x) < 1.01 and absf(hole.tee.y) < 0.001 and hole.cup.z < hole.tee.z,
			"a hole fitted to a ship lies along its deck at the deck's height, played towards the bow")
	_check(absf(_floor_under(faces, hole.tee.x, hole.tee.z) - deck) < 0.01 and absf(_floor_under(faces, 4.0, 0.0) - deck) < 0.01
			and _floor_under(faces, 9.0, 0.0) == -INF and absf(_floor_under(faces, 20.0, -50.0) - (4.0 - FleetCourse.SINK)) < 0.01
			and absf(_floor_under(faces, 26.0, -73.0) - (4.0 - FleetCourse.SINK)) < 0.01,
			"the walk floor: under the green and beside it on the ship, on the pier and the field, and none past the ship's side")
	# The Eagle's Field: stone only as far as hole 18's round green (a ball
	# off its rim falls into the sky), a landing where the pier comes in, the
	# harbour gate just past the far rim with an apron behind it.
	var rim := 12.0 - FleetCourse.FIELD_TRIM
	var gate_z := -73.0 - rim - FleetCourse.GATE_OUT
	var stone := 4.0 - FleetCourse.SINK
	var gate_walls: Array = (built.walls as Array).filter(func(w): return absf((w[0] as Vector3).z - gate_z) < 0.01 and absf((w[0] as Vector3).x - 20.0) < 4.7)
	var door_clear := gate_walls.all(func(w): return absf((w[0] as Vector3).x - 20.0) - (w[1] as Vector3).x / 2.0 >= FleetCourse.GATE_DOOR.x / 2.0 - 0.01)
	_check(absf(_floor_under(faces, 20.0 + rim - 0.6, -73.0) - stone) < 0.01 and _floor_under(faces, 20.0 + rim + 0.4, -73.0) == -INF
			and absf(_floor_under(faces, 20.5, -73.0 + rim + 1.5) - stone) < 0.01 and absf(_floor_under(faces, 20.5, gate_z - 5.0) - stone) < 0.01,
			"the Eagle's Field: stone to the green's rim and open sky past it, a landing towards the pier, an apron behind the gate")
	_check(gate_walls.size() == 2 and door_clear, "the harbour gate's wall is walked through only at its doorway")
	_check(int(built.tris) > int(bare.tris) and int(built.tris) - int(bare.tris) < 60,
			"the deck is planked on under a green (other decks show no holes) and only split open round the cup (%d more triangles)" % (int(built.tris) - int(bare.tris)))
	var pad := {}
	for c in ChapterLayout.footprint(hole):
		pad[c] = true
	var masts: Array = (built.walls as Array).filter(func(w): return (w[1] as Vector3).is_equal_approx(Vector3(0.6, 3.0, 0.6)))
	var bare_masts: Array = (bare.walls as Array).filter(func(w): return (w[1] as Vector3).is_equal_approx(Vector3(0.6, 3.0, 0.6)))
	var on_green := masts.any(func(w): return pad.has(Vector2i(roundi((w[0] as Vector3).x / 2.0), roundi((w[0] as Vector3).z / 2.0))))
	_check(masts.size() == 2 and bare_masts.size() == 2 and not on_green
			and bare_masts.any(func(w): return Vector2((w[0] as Vector3).x, (w[0] as Vector3).z).length() < 0.1)
			and masts.all(func(w): return absf((w[0] as Vector3).x) < 0.1 or absf((w[0] as Vector3).x - 20.0) < 0.1),
			"each ship has a mast you cannot walk through: amidships on a bare deck, moved along the centreline clear of a green")
	var planks: Array = built.planks
	var ok_planks := planks.size() == 2
	for pl in planks:
		var a: Vector3 = pl[0]
		var b: Vector3 = pl[1]
		var along := a.lerp(b, 0.4)   # (not the middle: that lies on the seam between its two triangles)
		var side := Vector3(b.z - a.z, 0, a.x - b.x).normalized() * 0.3
		var f := _floor_under(faces, along.x + side.x, along.z + side.z)
		ok_planks = ok_planks and b.y > a.y and absf(f - along.y) < 0.15
	_check(ok_planks, "a gangplank climbs from each hole's deck to the next one's, a floor to walk, and none where the pier meets the field")
	var grid: Dictionary = built.grid
	var at := func(x: float, z: float) -> float:
		return (built.heights as PackedFloat32Array)[int((z - float(grid.z0)) / 2.0) * int(grid.nx) + int((x - float(grid.x0)) / 2.0)]
	_check(absf(float(at.call(0.0, 0.0)) - deck) < 0.01 and float(at.call(-20.0, 20.0)) < -30.0,
			"the ground heights are a deck's where one lies and far below in the open sky")
	var t := HoleTheme.get_theme("fleet")
	_check(t.id == "fleet" and t.palette.has("env_dawn") and t.tile_kit and t.kit_set == "ship_" and t.enemy_looks == HoleTheme.get_theme("reef").enemy_looks,
			"the fleet theme: dawn, the tile kit in ship's timber, the reef's enemy looks")
	TileKit.use(t)
	var timber := TileKit.piece("tile_rail_a")
	var lacking := TileKit.piece("tile_no_such_piece")
	TileKit.use(HoleTheme.get_theme("dungeon"))
	_check(timber == ("ship_rail_a" if PaletteModels.has("ship_rail_a") else "tile_rail_a") and lacking == "tile_no_such_piece"
			and TileKit.piece("tile_rail_a") == "tile_rail_a",
			"the kit lays the theme's own set where it has the piece, the stonework's where not, and stone again in the dungeon")
	var holder := Node3D.new()
	root.add_child(holder)
	t.build_environment(holder, HoleData.test_hole())
	var env := holder.get_node("Environment") as WorldEnvironment
	var sky_mat := env.environment.sky.sky_material as ShaderMaterial if env.environment.sky else null
	_check(sky_mat != null and sky_mat.shader == HoleTheme.DAWN_SKY and holder.get_node_or_null("Moonlight") != null,
			"it hangs the dawn sky and a key light whatever the hole's enclosure")
	holder.free()


## The Blender longship (tools/blender/fleet_props.py) on a fleet course's
## decks, and the plain hull FleetCourse draws without it.
func _test_longship() -> void:
	print("The modelled longship")
	var shape := func(hole: int, pos: Vector3, size: Vector2, dressing: String) -> Dictionary:
		return {"kind": "terrace", "pos": pos, "yaw": 0.0, "size": size, "hole": hole, "note": "", "dressing": dressing, "name": "T%d" % hole}
	var plan := {"style": "fleet", "seed": 3, "area": Rect2(-30, -100, 90, 130), "shapes": [
			shape.call(10, Vector3(0, 0, 0), Vector2(8, 22), "ship"),
			shape.call(11, Vector3(24, 2, -10), Vector2(12, 18), "ship")]}
	var plain := Course.build(plan, {"hull": "plain"})
	var hull := 4.0 + FleetCourse.SIDE
	_check(int(plain.tris) > 1500 and (plain.planks as Array).size() == 1
			and is_equal_approx(FleetCourse.beam_at(0.0, 11.0, hull), hull) and is_equal_approx(FleetCourse.beam_at(11.0 - FleetCourse.FLAT, 11.0, hull), hull)
			and FleetCourse.beam_at(11.0, 11.0, hull) > 4.2 and FleetCourse.beam_at(11.0 + FleetCourse.BOW, 11.0, hull) < 0.2,
			"without the models a ship is the plain hull: full beam along the terrace's straight, wider than the terrace at its ends, drawn in to the stem")
	var have := true
	for part: String in FleetCourse.MODEL_PARTS:
		have = have and ResourceLoader.exists(PaletteModels.DIR + part + ".glb")
	if not have:
		print("  (the longship's models are not exported here: the modelled ship is not checked)")
		return
	var built := Course.build(plan, {})
	_check(int(built.tris) > int(plain.tris) + 4000 and int(built.tris) < int(plain.tris) + 16000
			and (built.floor_faces as PackedVector3Array) == (plain.floor_faces as PackedVector3Array) and (built.walls as Array).size() == (plain.walls as Array).size(),
			"with them it is the Blender longship (%d triangles for two against %d), on the same deck, walk floor and mast posts" % [int(built.tris), int(plain.tris)])
	# The harbour (tools/blender/harbour_props.py): the same walls to meet and
	# floors to walk as the grey-box gate, towers, apron and bridge.
	var harbour := {"style": "fleet", "seed": 3, "area": Rect2(-30, -100, 90, 130), "shapes": [shape.call(18, Vector3(20, 4, -73), Vector2(24, 24), "field")]}
	var grey := Course.build(harbour, {"hull": "plain"})
	var stone := Course.build(harbour, {})
	var same_walls := (grey.walls as Array).size() == (stone.walls as Array).size()
	for i in mini((grey.walls as Array).size(), (stone.walls as Array).size()):
		same_walls = same_walls and (grey.walls[i][0] as Vector3).is_equal_approx(stone.walls[i][0]) and (grey.walls[i][1] as Vector3).is_equal_approx(stone.walls[i][1])
	if FleetCourse.HARBOUR_PARTS.all(func(part: String) -> bool: return ResourceLoader.exists(PaletteModels.DIR + part + ".glb")):
		_check(int(stone.tris) > int(grey.tris) + 3000 and int(stone.tris) < int(grey.tris) + 24000 and same_walls
				and (stone.floor_faces as PackedVector3Array) == (grey.floor_faces as PackedVector3Array),
				"the harbour's gate, towers, apron and bridge are the Blender models (%d triangles against %d), with the grey-box's walls and floors" % [int(stone.tris), int(grey.tris)])
		if PaletteModels.has(FleetCourse.GOLFHALLA):
			var nodes := Course.make_nodes(stone)
			var far := nodes.get_node_or_null("Far") as MeshInstance3D
			_check(far != null and far.material_override == FleetCourse.haze_material() and not grey.has("far"),
					"Golfhalla is one far mesh of its own, washed in haze; the grey-box draws it in the course's mesh")
			nodes.free()
	else:
		print("  (the harbour's models are not exported here: the modelled harbour is not checked)")
	# The bulwark is pressed flat where the gangplank comes aboard, and
	# stands everywhere else along the straight of the hull.
	var pos: PackedVector3Array = (built.main as Array)[Mesh.ARRAY_VERTEX]
	var pl: Array = (built.planks as Array)[0]
	var a: Vector3 = pl[0]
	var b: Vector3 = pl[1]
	var out := Vector2(b.x - a.x, b.z - a.z).normalized()
	var cross := Vector2(a.x, a.z) + out * FleetCourse.PLANK_INSET
	var in_gap := 0.0
	var at_rail := 0.0
	for v in pos:
		if v.y < -FleetCourse.SINK + 0.2 or v.y > 1.2 or absf(v.x) > hull + 0.3 or absf(v.z) > 9.0 or absf(v.x) < hull - 0.4:
			continue
		if Vector2(v.x, v.z).distance_to(cross) < FleetCourse.GANGWAY - 0.3:
			in_gap = maxf(in_gap, v.y + FleetCourse.SINK)
		elif Vector2(v.x, v.z).distance_to(cross) > FleetCourse.GANGWAY + FleetCourse.GANGWAY_EASE + 0.3:
			at_rail = maxf(at_rail, v.y + FleetCourse.SINK)
	# (The gangplank's own stringers lie in the gap, up to 0.35 m.)
	_check(in_gap < 0.4 and at_rail > FleetCourse.BULWARK - 0.05,
			"its bulwark stands %.2f m along the deck and is pressed flat where the gangplank comes aboard" % at_rail)


## The small Blender props (tools/blender/ascent_props.py, reef_props.py):
## each is drawn when its model is there and a plain stand-in when not.
func _test_props() -> void:
	print("The small Blender props")
	_check(not PaletteModels.has("no_such_model") and PaletteModels.mesh("no_such_model") == null, "a model that is not there gives no mesh")
	var theme := HoleTheme.get_theme("fleet")
	var tall := Beacon.make(theme)
	var low := Beacon.make(theme, true, 1.5)
	var stand := tall.get_node_or_null("Stand") as MeshInstance3D
	var have := PaletteModels.has("beacon_post")
	_check((stand != null) == have and low.get_node_or_null("Stand") == null and tall.get_child_count() > 1 and low.get_child_count() > 1,
			"a beacon of the usual height stands on the Blender stand when it is there (%s), any other on the plain pole" % have)
	if stand:
		_check(stand.mesh == PaletteModels.mesh("beacon_post") and stand.mesh.get_surface_count() == 1 and absf(stand.get_aabb().end.y - Beacon.MODEL_HEIGHT) < 0.8,
				"the stand is one shared mesh, one draw, as tall as the plain pole (%.2f m)" % stand.get_aabb().end.y)
	tall.free()
	low.free()
	# A far rock of each size, modelled or not, is about its radius across
	# and hangs below its top.
	for v: Array in ReefFar.VARIANTS:
		var rock := ReefBuilder.far_rock(5, float(v[0]), false)
		var box := PaletteMesher.make_mesh(rock).get_aabb()
		var across := maxf(box.size.x, box.size.z) / 2.0
		_check(int(rock.tris) > 60 and int(rock.tris) < 900 and across > float(v[0]) * 0.7 and across < float(v[0]) * 1.5 and box.position.y < -float(v[0]) * 0.5,
				"a far rock of %d m is %.1f m across and hangs %.1f m (%d triangles)" % [int(v[0]), across, -box.position.y, int(rock.tris)])


func _test_two_sides() -> void:
	print("A chapter in two places")
	var def := ChapterDef.load_file("res://chapters/chapter_2.json")
	_check(def.course != "" and def.course_theme == "fleet" and def.holes.size() == 9 and def.subset(3).course_theme == "fleet",
			"chapter 2 gives its handcrafted half a course and its own theme (kept by a test play of part of it)")
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, 7, RunState.LENGTH, def)
	var lay: ChapterLayout = d.chapter
	_check(lay.block_theme == "fleet" and lay.block_from == 9 and lay.theme_of(8) == "reef" and lay.theme_of(9) == "fleet"
			and not lay.same_side(8, 9) and lay.same_side(0, 8) and lay.same_side(9, 17),
			"its run: holes 1 to 9 in the reef theme, 10 to 18 in the fleet's, two sides")
	var back := ChapterLayout.new()
	back.merge_dict(lay.to_dict())
	var twin := lay.copy()
	_check(back.block_theme == "fleet" and back.block_from == 9 and twin.block_theme == "fleet" and twin.block_from == 9,
			"a co-op guest's copy of the layout knows the two sides too")
	RunDirector.stop(self)
	var one := ChapterLayout.new()
	one.theme = "dungeon"
	one.set_arranged(9, def.arranged_plan())
	_check(one.theme_of(12) == "dungeon" and one.same_side(8, 9), "a chapter with no course theme is one place, as before")


## Waits for main.tscn showing hole `index` with its rules running.
func _wait_game(index: int, seconds := 20.0) -> Node:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < seconds * 1000:
		await physics_frame
		var g := current_scene
		if g and is_instance_valid(g) and g.get("combat") != null and g.combat.rules != null and int(g.get("hole_index")) == index \
				and g.combat.rules.phase == CombatRules.PHASE_PLAYER:
			for i in 5:
				await physics_frame
			return g
	return null


func _test_fleet_run() -> void:
	print("From the reef up to the fleet in a run")
	var def := ChapterDef.load_file("res://chapters/chapter_2.json")
	def.random_holes = 1   # one reef hole, then the fleet: the cut without making nine holes
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, 21, 3, def)
	d.start()
	var game: Node = await _wait_game(0)
	_check(game != null, "the run loads its reef hole")
	if game == null:
		RunDirector.stop(self)
		return
	var stage: ChapterStage = game.stage
	_check(game.theme.id == "reef" and stage.built.has(0) and not stage.built.has(1) and not stage.scenery_nodes.has("course")
			and not stage.needs_walkway(1),
			"on the reef only the reef is built: not the fleet's first hole, its course, or a walkway up to it")
	d.state.index = 1
	await d._go_to(1)
	game = await _wait_game(1)
	_check(game != null, "the run moves on to the first fleet hole")
	if game == null:
		RunDirector.stop(self)
		return
	stage = game.stage
	var envs := game.get_children().filter(func(n): return n is WorldEnvironment)
	var sky: Sky = (envs[0] as WorldEnvironment).environment.sky if envs.size() == 1 else null
	_check(game.theme.id == "fleet" and stage.theme.id == "fleet" and sky != null
			and (sky.sky_material as ShaderMaterial).shader == HoleTheme.DAWN_SKY,
			"there the game swaps the night for the fleet's dawn: one environment, the dawn sky")
	_check(stage.built.has(1) and stage.built.has(2) and not stage.built.has(0) and stage.walks.is_empty()
			and stage.scenery_nodes.has("course") and stage.scenery_nodes.size() == 1,
			"and only the fleet is built: this hole and the next on the course, no reef hole, rock or walkway")
	var far := stage.get_children().filter(func(n): return n is ReefFar)
	_check(far.all(func(n): return not n.visible), "the reef's far rocks are not shown above the cloud")
	_check(game.ball.out_of_bounds_y > game.hole.min_floor_y() - 0.5 and game.ball.global_position.distance_to(game.hole.tee) < 0.5,
			"the ball waits on the fleet hole's tee, and is out as soon as it sinks into the deck")
	RunDirector.stop(self)
	await process_frame

