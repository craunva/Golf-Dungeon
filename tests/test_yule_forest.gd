extends SceneTree
## The Longest Night, step 4 (2026-12-20): the winter-night theme, the forest
## path's generator profile (snow, lanterns, the chapter's own enemies) and
## the snowy forest round the front nine.
##   godot --headless --path . -s res://tests/test_yule_forest.gd

const KINDS := ["snowman", "nutcracker", "door_slammer", "present_lad"]

var failures := 0
var prof: Dictionary
## Nine holes as a run of the chapter makes them, made once for every test.
var holes: Array[HoleData] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	prof = HoleGenerator.profile_from("holly_path")
	_test_theme()
	_test_ramp()
	_test_generated()
	_test_placer()
	_test_easy_forks()
	var layout := _test_forest_plan()
	_test_forest_build(layout)
	_test_village()
	await _test_stage(layout)
	_test_chapter()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_theme() -> void:
	print("Winter-night theme")
	var y := HoleTheme.get_theme("yule")
	var d := HoleTheme.get_theme("dungeon")
	_check(y.rail_material(0) is ShaderMaterial and y.rail_material(0) == y.rail_material(1) and y.rail_material(0) == y.rail_material(2),
			"every rail of a winter hole shares one snow-topped material (one draw)")
	var post := y.post_material() as ShaderMaterial
	_check(post != null and post != y.rail_material(0) and is_equal_approx(float(post.get_shader_parameter("stripes")), 1.0),
			"corner posts are candy-striped")
	_check(d.rail_material(1) == d.material("stone_light", 1) and d.post_material() == d.material("stone_light", 2),
			"other themes keep their stone rails and posts")
	var lamp := y.make_torch(true)
	_check(lamp.find_children("*", "OmniLight3D", true, false).size() == 1 and lamp.get_child_count() == 5,
			"a winter hole's torch is a lamp post with its light")
	lamp.free()
	var parent := Node3D.new()
	get_root().add_child(parent)
	var h := HoleData.new()
	y.build_environment(parent, h)
	var we := parent.find_children("*", "WorldEnvironment", true, false)
	_check(we.size() == 1 and (we[0] as WorldEnvironment).environment.background_mode == Environment.BG_SKY
			and (we[0] as WorldEnvironment).environment.sky.sky_material is ShaderMaterial, "the sky is the night sky with its aurora, indoors or out")
	_check(parent.find_children("*", "Snowfall", true, false).size() == 1, "and snow falls")
	var m := y.mood("outdoor")
	_check(is_equal_approx(float(m.ambient_energy), (we[0] as WorldEnvironment).environment.ambient_light_energy),
			"walking between holes keeps the same night light (the chapter stage blends to the theme's mood)")
	parent.free()


func _test_ramp() -> void:
	print("How the pressure ramps")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var early := {"max": 0, "other": 0, "focus": 0, "some": 0}
	for i in 200:
		var p := HoleGenerator.yule_plan(0.1, rng)
		early.max = maxi(early.max, p.kinds.size())
		early.other += p.kinds.filter(func(k): return k != CombatRules.SNOWMAN).size()
		early.focus += 1 if p.focus else 0
		early.some += 1 if not p.kinds.is_empty() else 0
		if p.heal or p.mead:
			early.other += 1
	_check(early.max <= 2 and early.other == 0 and early.focus == 0 and early.some > 40 and early.some < 200,
			"holes 1 to 3: a snowman or two at most, never a combat hole, never a heal spot or Mead Horn")
	var mid := {"door": 0, "nut": 0, "lad": 0, "focus": 0, "max": 0}
	var late := {"door": 0, "nut": 0, "lad": 0, "focus": 0, "max": 0, "bad": 0, "sum": 0}
	var coop_sum := 0
	for i in 300:
		for pair in [[0.5, mid], [0.9, late]]:
			var p := HoleGenerator.yule_plan(pair[0], rng)
			var t: Dictionary = pair[1]
			t.door += p.kinds.count(CombatRules.DOOR_SLAMMER)
			t.nut += p.kinds.count(CombatRules.NUTCRACKER)
			t.lad += p.kinds.count(CombatRules.PRESENT_LAD)
			t.focus += 1 if p.focus else 0
			t.max = maxi(t.max, p.kinds.size())
			if pair[0] > 0.8:
				t.sum += p.kinds.size()
				if p.kinds.count(CombatRules.DOOR_SLAMMER) > 1 or p.kinds.count(CombatRules.PRESENT_LAD) > 1 \
						or p.kinds.any(func(k): return not (k in KINDS)) or p.heal or p.mead:
					t.bad += 1
		coop_sum += HoleGenerator.yule_plan(0.9, rng, {}, 3).kinds.size()
	_check(mid.door == 0 and mid.nut > 0 and mid.lad > 0 and mid.focus > 0 and mid.max <= 3,
			"holes 4 to 6: nutcrackers, a Lad in the presents and the first combat holes, no door yet")
	_check(late.door > 60 and late.max <= 4 and late.bad == 0 and late.focus > mid.focus,
			"holes 7 to 9: up to four, a Door-Slammer on many, only the chapter's own four kinds")
	_check(coop_sum > late.sum, "three golfers get more of them than one (%d against %d over 300 holes)" % [coop_sum, late.sum])


func _test_generated() -> void:
	print("The forest path's random holes")
	for i in 9:
		holes.append(RunState.make_hole(77, i, 1 + (i * 3) / 8, i / 8.0, 9, {"profile": prof, "players": 1}))
	_check(not holes.has(null), "nine holes are made")
	if holes.has(null):
		return
	var look := 0
	var bare := 0
	var off := 0
	var wrong := 0
	var par_out := 0
	var lamps := 0
	var invalid := 0
	for i in 9:
		var h := holes[i]
		look += 1 if h.theme == "yule" and h.enclosure == "open_sky" else 0
		bare += 1 if h.snow.is_empty() else 0
		# Snow is flat: every half-square corner of a patch, just inside its rim,
		# has level floor under it at the patch's own height (so none lies over
		# a rounded wall, a cut corner, a mound or a step).
		var lay := HoleLayout.new(h)
		for s in h.snow:
			var a := Vector2(int(s.x), int(s.z)) * Sculpt.Q
			var b := a + Vector2(int(s.w), int(s.d)) * Sculpt.Q
			var nx := maxi(1, ceili((b.x - a.x) / 0.125))
			var nz := maxi(1, ceili((b.y - a.y) / 0.125))
			var level := lay.floor_at((a + b) / 2.0)
			var ok := not is_nan(level)
			for ix in nx + 1:
				for iz in nz + 1:
					var q := Vector2(lerpf(a.x + 0.02, b.x - 0.02, float(ix) / nx), lerpf(a.y + 0.02, b.y - 0.02, float(iz) / nz))
					var f := lay.floor_at(q)
					ok = ok and not is_nan(f) and absf(f - level) < 0.001
			off += 0 if ok else 1
		for o in h.objects:
			if (o.type in HoleBuilder.ENEMY_TYPES and not (o.type in KINDS)) or o.type in ["heal_spot", "mead_horn"]:
				wrong += 1
			lamps += 1 if o.type == "lantern" else 0
		var pr: Array = HoleGenerator.params(1 + (i * 3) / 8).par
		par_out += 1 if h.par < int(pr[0]) or h.par > 5 else 0
		invalid += 0 if HoleValidator.check(h).ok and HolePlanner.new(h).tee_shots() >= 1 else 1
	_check(look == 9, "all in the winter-night look, under the open sky")
	_check(bare == 0, "fresh snow on every one")
	_check(off == 0, "snow only on level floor, never over a rounded wall, a cut corner or a step (%d patches off)" % off)
	_check(wrong == 0, "only the chapter's own enemies, and no healing but lanterns")
	_check(lamps >= 5, "lanterns beside the route on most (%d on nine holes)" % lamps)
	_check(par_out == 0 and invalid == 0, "every hole passes the builder's check, plays, and keeps a par in range")
	# Every side rail stays on: an open side by a banked bend read as rails
	# that did not join (Casey), so the hardest holes are checked too.
	# (The lip between two terraces is no side rail: it has floor on both sides.)
	var all := holes.duplicate()
	for seed in [3, 17, 41]:
		for i in [6, 7, 8]:
			all.append(RunState.make_hole(seed, i, HoleGenerator.MAX_DIFFICULTY, 1.0, 9, {"profile": prof, "players": 2}))
	var open := 0
	for h in all:
		if h == null:
			open += 1
			continue
		var lay := HoleLayout.new(h)
		for e in h.open_edges:
			open += 0 if lay.cells2.has(Vector2i(int(e.x), int(e.z)) + TileCatalog.DIR_VEC[String(e.d)]) else 1
	_check(open == 0, "no side rail is left off, even on the hardest holes (%d open sides)" % open)


func _test_placer() -> void:
	print("Door-Slammer, presents and lanterns by rule")
	if holes.has(null):
		return
	var doors := 0
	var door_bad := 0
	var gifts := 0
	var gift_bad := 0
	var lamp_bad := 0
	var lamps := 0
	for i in 9:
		var h := holes[i].duplicate_hole()
		h.objects.assign(h.objects.filter(func(o): return o.type == "torch" or o.type == "kicker" or o.type == "block"))
		var rng := RandomNumberGenerator.new()
		rng.seed = 100 + i
		var cells := YulePlacer._tiles_by_cell(h)
		var dist := YulePlacer._from_tee(h, cells)
		var d := YulePlacer.door(h, rng)
		if not d.is_empty():
			doors += 1
			var door: Dictionary = d[0]
			var wall: Dictionary = d[1]
			var c := Vector2i(door.x, door.z)
			var back := Vector2i(TileCatalog.rotate_point(Vector2(0, 1), int(door.r)).round())
			var lane := TileCatalog.CELL - 2.0 * HoleBuilder.WALL_THICKNESS
			var filled := Door.WIDTH + 2.0 * Door.JAMB + float(wall.params.size[0])
			if door.type != "door_slammer" or wall.type != "block" or String(cells[c].t) != "straight" \
					or not dist.has(c + back) or int(dist[c + back]) >= int(dist[c]) or absf(filled - lane) > 0.01 \
					or float(door.params.offset[0]) <= 0.0 or float(wall.params.offset[0]) >= 0.0:
				door_bad += 1
		var planner := HolePlanner.new(h)
		var p := YulePlacer.presents(h, rng, planner)
		if not p.is_empty():
			gifts += 1
			var at: Array = p.map(func(o): return YulePlacer.at(o))
			var ok: bool = p[0].type == "present_lad" and p.size() >= 2 and p.size() <= 4 and p.slice(1).all(func(o): return o.type == "present")
			for a in at.size():
				ok = ok and (at[a] as Vector2).distance_to(Vector2(h.cup.x, h.cup.z)) >= 1.8 and planner.clearance(at[a]) >= 0.28
				for b in range(a + 1, at.size()):
					ok = ok and (at[a] as Vector2).distance_to(at[b]) >= 0.69
			gift_bad += 0 if ok else 1
		var l := YulePlacer.lanterns(h, rng, planner, 2)
		lamps += l.size()
		for o in l:
			var ring := YulePlacer.at(o)
			if not o.params.has("post") or planner.clearance(ring) < 0.2 or ring.distance_to(Vector2(h.tee.x, h.tee.z)) < 2.0:
				lamp_bad += 1
		if l.size() == 2 and YulePlacer.at(l[0]).distance_to(YulePlacer.at(l[1])) < 4.0:
			lamp_bad += 1
	_check(doors >= 2 and door_bad == 0, "the door stands across a plain lane, its leaf toward the tee, a low wall filling the lane beside it (%d of 9 holes had a lane)" % doors)
	_check(gifts >= 5 and gift_bad == 0, "the Lad's presents: his own and one to three more, apart from each other, clear of the cup and the rails")
	_check(lamps >= 9 and lamp_bad == 0, "lanterns stand on the fairway beside a rail, away from the tee and from each other")


## Difficulty 1 never fits a fork in its par, so it must not ask for one (it
## burned every fork attempt first: 5 to 10 s for one hole).
func _test_easy_forks() -> void:
	print("Difficulty 1 and forks")
	var seed := 0
	while HoleGenerator._unit_mix(seed + 0x2545F491) >= 0.1:
		seed += 1
	var h := HoleGenerator.generate(1, seed, HoleGenerator.DEFAULT_ATTEMPTS, 0.0)
	_check(h != null and int(h.get_meta("generator", {}).get("attempt", 999)) < 40,
			"a difficulty 1 seed that rolled a fork is made in a few attempts (%s)" % (str(h.get_meta("generator", {}).get("attempt", "?")) if h else "none"))


func _forest_layout(count: int) -> ChapterLayout:
	var lay := ChapterLayout.new()
	lay.theme = "yule"
	lay.forest = true
	lay.forest_last = count - 1
	for i in count:
		if lay.place_next(holes[i]) == null:
			return null
	return lay


func _test_forest_plan() -> ChapterLayout:
	print("The forest round the holes")
	if holes.has(null):
		return null
	var lay := _forest_layout(9)
	_check(lay != null, "all nine holes find a place in the forest")
	if lay == null:
		return null
	var ids: Array = lay.scenery.map(func(e): return String(e.id))
	_check(lay.scenery.size() == 9 and lay.scenery.all(func(e): return e.kind == "forest") and ids[0] == "forest0" and ids[8] == "forest8",
			"one forest entry a hole, the last hole's planned at once")
	_check(lay.scenery[3].holes == [3, 4] and lay.scenery[8].holes == [8], "an entry stays while its hole or the next is played")
	var floor := ChapterLayout.level_y(lay.forest_level)
	var level := true
	for i in 9:
		level = level and is_equal_approx(lay.hole(i).min_floor_y(), floor)
	_check(level, "every green's lowest floor is on the one forest floor")
	var owned := {}
	var twice := 0
	var ridge := {}
	var ridge_out := 0
	var spots := 0
	var spots_bad := 0
	for e in lay.scenery:
		var mine := {}
		for c in ForestPlan.cells_of(e):
			twice += 1 if owned.has(c) else 0
			owned[c] = true
			mine[c] = true
		for c: Vector2i in ForestPlan.raised_of(e):
			ridge[c] = true
			ridge_out += 0 if mine.has(c) else 1
		for c in e.spots:
			spots += 1
			spots_bad += 1 if ridge.has(c) or not mine.has(c) else 0
	var under := 0
	for p in lay.placements:
		for c in p.cells:
			under += 1 if owned.has(c) else 0
	_check(twice == 0 and under == 0, "no ground is laid twice and none under a green (it would show in the cup and in pits)")
	_check(ridge_out == 0 and ridge.size() > 100, "the ridge of pines stands on the entry's own ground (%d cells)" % ridge.size())
	var walk_bad := 0
	for con in lay.connectors:
		for c in con.cells:
			walk_bad += 1 if ridge.has(c) or not owned.has(c) else 0
	_check(walk_bad == 0, "every walk to the next tee is on level snow, never over the ridge")
	_check(spots >= 5 and spots_bad == 0, "the villagers left something beside most greens, on level ground (%d spots)" % spots)
	var kept := true
	for c in owned:
		kept = kept and lay.near_extra.has(c)
	for c in ridge:
		kept = kept and lay.blocked_extra.has(c)
	_check(kept, "later holes keep off the ground and later walks off the ridge")
	# Snow lies under the corner a curved or diagonal tile leaves bare (Casey,
	# 2026-12-20: "curved corner pieces seem to leave a gap in the floor of the scenery").
	for kind in ["curve", "diagonal"]:
		var bent := HoleData.new()
		bent.add_tile("tee", 0, 0, 0)
		bent.add_tile("straight", 0, 0, -1)
		bent.add_tile(kind, 0, 0, -2)
		bent.add_tile("cup", 1, 0, -2, 90)
		bent.refresh()
		var two := ChapterLayout.new()
		two.theme = "yule"
		two.forest = true
		two.forest_last = 1
		var placed := two.place_next(bent) != null and two.place_next(holes[0]) != null
		var want_fill: Array = []
		if placed:
			for t in two.hole(0).tiles:
				if String(t.t) == kind:
					want_fill.append(Vector2i(t.x, t.z))
		_check(placed and two.scenery[0].fill == want_fill and want_fill.size() == 1, "snow is laid under the bare corner of a %s tile, and under no whole tile" % kind)
	# Co-op: the guest gets the plan as plain values and must see the same forest.
	var json := JSON.stringify(lay.to_dict())
	var guest := ChapterLayout.from_dict(JSON.parse_string(json))
	var same := guest.forest and guest.forest_level == lay.forest_level and guest.scenery.size() == 9
	for i in mini(guest.scenery.size(), 9):
		same = same and ForestPlan.cells_of(guest.scenery[i]) == ForestPlan.cells_of(lay.scenery[i]) \
				and ForestPlan.raised_of(guest.scenery[i]) == ForestPlan.raised_of(lay.scenery[i])
	_check(same, "a co-op guest gets the same forest plan")
	var built_host := MoundBuilder.build(lay.scenery[2])
	var built_guest := MoundBuilder.build(guest.scenery[2]) if guest.scenery.size() > 2 else {}
	_check(int(built_guest.get("tris", -1)) == int(built_host.tris) and (built_guest.get("boards", []) as Array).size() == (built_host.boards as Array).size(),
			"and builds the same mesh from it (%d triangles)" % int(built_host.tris))
	return lay


## Step 5: from ChapterLayout.village_from on (the handcrafted back nine) the
## forest is the village of Holly Haven: a house on the foot of the ridge.
func _test_village() -> void:
	print("The village round the back nine")
	if holes.has(null):
		return
	var lay := ChapterLayout.new()
	lay.theme = "yule"
	lay.forest = true
	lay.forest_last = 8
	lay.village_from = 4
	var placed := true
	for i in 9:
		placed = placed and lay.place_next(holes[i]) != null
	_check(placed, "nine holes find a place with the village round the last five")
	if not placed:
		return
	var play := {}
	for p in lay.placements:
		for c in p.cells:
			play[c] = true
	for con in lay.connectors:
		for c in con.cells:
			play[c] = true
	var forest_ok := true
	var houses := 0
	var bad := 0
	for e in lay.scenery:
		var k := int(e.index)
		if k < 4:
			forest_ok = forest_ok and int(e.village) == -1 and (e.house as Dictionary).is_empty()
			continue
		bad += 0 if int(e.village) == k - 4 else 1
		if (e.house as Dictionary).is_empty():
			continue
		houses += 1
		var hc: Vector2i = e.house.cell
		var own := {}
		for c in ForestPlan.cells_of(e):
			own[c] = true
		for x in range(-2, 3):
			for z in range(-2, 3):
				var c := hc + Vector2i(x, z)
				bad += 1 if play.has(c) or not own.has(c) else 0
				bad += 0 if lay.blocked_extra.has(c) else 1
		# Its front looks at the green: the nearest cell of the hole is on that side.
		var front: Vector2i = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)][int(e.house.turn)]
		var nearest := Vector2i(999, 999)
		for c: Vector2i in lay.placements[k].cells:
			if Vector2(c - hc).length() < Vector2(nearest).length():
				nearest = c - hc
		bad += 0 if nearest.x * front.x + nearest.y * front.y > 0 else 1
	_check(forest_ok, "the forest before the village has no houses")
	_check(houses >= 3 and bad == 0, "village entries have a house on their own ground, clear of every green and walk, no walk may cross it, its front to the green (%d houses in 5 entries)" % houses)
	var guest := ChapterLayout.from_dict(JSON.parse_string(JSON.stringify(lay.to_dict())))
	var same := guest.scenery.size() == lay.scenery.size()
	var over := 0
	for i in mini(guest.scenery.size(), lay.scenery.size()):
		if i < 4:
			continue
		var a := MoundBuilder.build(lay.scenery[i])
		var b := MoundBuilder.build(guest.scenery[i])
		same = same and int(a.tris) == int(b.tris) and (a.boxes as Array).size() == (b.boxes as Array).size()
		over += 1 if int(a.tris) > ForestBuilder.TRI_BUDGET + 2500 else 0
	_check(same, "a co-op guest builds the same village")
	_check(over == 0, "and a village entry keeps within the forest's triangle budget")


func _test_forest_build(lay: ChapterLayout) -> void:
	print("Building the forest")
	if lay == null:
		return
	var over := 0
	var worst := 0
	var no_floor := 0
	var animals := 0
	var lids := 0
	for e in lay.scenery:
		var b := MoundBuilder.build(e)
		lay.scenery_built[e.id] = b
		worst = maxi(worst, int(b.tris))
		# The budget stops the cheap pines; a prop or a path laid before it can overshoot a little.
		over += 1 if int(b.tris) > ForestBuilder.TRI_BUDGET + 2500 else 0
		no_floor += 0 if (b.boxes as Array).any(func(x): return x[0] == "floor") else 1
		animals += (b.boards as Array).size()
		lids += 0 if (b.lid as Dictionary).is_empty() else 1
		for bd in b.boards:
			over += 0 if YuleAnimals.KINDS.has(bd.kind) else 100
	_check(over == 0 and worst > 2000, "every entry is within its triangle budget (largest %d)" % worst)
	_check(no_floor == 0, "and has level snow to walk on")
	_check(animals >= 3, "cardboard animals stand on the slopes (%d in nine entries)" % animals)
	_check(lids == 8, "every entry but the last lays snow over the next hole's spot")
	# A path up to a raised tee climbs evenly, round a corner too.
	var climb := ForestBuilder.new(1)
	climb.ground_y = 0.0
	var w := {"cells": [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1)], "ys": [0.75, 1.5, 2.25], "y0": 0.0, "y1": 3.0,
			"enter": Vector2i(0, -1), "exit": Vector2i(2, 1)}
	var way: Array = []   # heights along the middle of the path
	var turn := ForestBuilder._bank_of(w, 1)
	for t in 9:
		way.append(climb._bank_y(ForestBuilder._bank_of(w, 0), Vector2(0, t / 4.0 - 1.0)))
	for t in 9:
		way.append(climb._bank_y(turn, Vector2(1, -1) + Vector2.from_angle(PI - t * PI / 16.0) * 1.0))
	for t in 9:
		way.append(climb._bank_y(ForestBuilder._bank_of(w, 2), Vector2(t / 4.0 - 1.0, 0)))
	var steep := 0.0
	for i in way.size() - 1:
		steep = maxf(steep, absf(way[i + 1] - way[i]))
	_check(is_zero_approx(way[0]) and is_equal_approx(way[-1], 3.0) and steep < 0.2, "the path climbs to a raised tee without a step (largest %.2f m)" % steep)
	# Entries meet level: the ground is at the forest floor along every edge.
	var fb := ForestBuilder.new(1)
	fb.plan = lay.scenery[0]
	fb.grow()
	var edge_up := 0
	var high := 0.0
	for c: Vector2i in fb.owned:
		for o in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
			var k: Vector2i = c + o
			var y := fb._corner_y(k)
			high = maxf(high, y - fb.ground_y)
			var open := false
			for q in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i.ZERO]:
				open = open or not fb.owned.has(k + q)
			if open and absf(y - fb.ground_y) > 0.001:
				edge_up += 1
	_check(edge_up == 0 and high > 0.6 and high < 3.0, "the ridge rises inside the entry and is level at its edge (crest %.1f m)" % high)
	var node := MoundBuilder.make_node(lay.scenery_built["forest0"])
	var lid := node.get_node_or_null("Lid")
	_check(lid != null and int(lid.get_meta("hole")) == 1 and node.find_children("Animal_*", "MeshInstance3D", true, false).size() == (lay.scenery_built["forest0"].boards as Array).size(),
			"an entry's node carries its lid and its animal boards")
	node.free()
	var glimpse := ForestBuilder.village_glimpse()
	_check(glimpse.find_children("*", "MeshInstance3D", true, false).size() == 1, "the village glimpse is one mesh")
	glimpse.free()


func _test_stage(lay: ChapterLayout) -> void:
	print("Playing through the forest")
	if lay == null:
		return
	var root := Node3D.new()
	get_root().add_child(root)
	var st := ChapterStage.new()
	st.layout = lay
	st.theme = HoleTheme.get_theme("yule")
	root.add_child(st)
	st.show_hole(0)
	_check(st.scenery_nodes.has("forest0") and st.scenery_nodes.has("forest1") and not st.scenery_nodes.has("forest2"),
			"on hole 1 the forest stands round it and round hole 2")
	_check(not st.needs_walkway(1) and st.walks.is_empty(), "no stone walkway is laid: the snow is the way over")
	var lid0 := st.scenery_nodes["forest0"].get_node("Lid") as Node3D
	var lid1 := st.scenery_nodes["forest1"].get_node("Lid") as Node3D
	_check(not lid0.visible and lid1.visible, "snow covers the spot of hole 3, which is not built yet, and not hole 2, which is")
	var casts := func(k: int) -> int:
		return (st.built[k].holder as Node).find_children("*", "GeometryInstance3D", true, false).filter(
				func(g): return (g as GeometryInstance3D).visible and (g as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF).size()
	_check(casts.call(0) > 0 and casts.call(1) == 0, "only the green being played casts shadows")
	_check(is_equal_approx(st.scenery_floor_y(0), lay.hole(0).min_floor_y() - HoleBuilder.BASE_THICKNESS), "a ball that drops off the green is out at the bottom of its base")
	_check(st.get_node_or_null("VillageGlimpse") == null, "the village is not in sight yet")
	st.show_hole(1)
	st.drop_behind()
	await process_frame
	_check(casts.call(1) > 0 and casts.call(2) == 0 and casts.call(0) == 0 and st.built.has(0), "on hole 2 its shadows come back, hole 1 stays without any")
	var own0 := st.scenery_nodes["forest0"].get_node_or_null("LidOwn") as Node3D
	var own1 := st.scenery_nodes["forest1"].get_node_or_null("LidOwn") as Node3D
	_check(own0 != null and not own0.visible and own1 != null and not own1.visible, "no snow lies over a hole that stands")
	(st.built[0].holder as Node3D).visible = false
	st._sync_lids()
	_check(own0.visible, "and it does where hole 1 isn't drawn, not a pit in its shape")
	# From here as on Quest without the kept holes: what goes when it is far off.
	ChapterStage.keep_all = false
	_check(st.scenery_nodes.has("forest0") and st.scenery_nodes.has("forest2"), "the ground the path came over stays")
	st.show_hole(6)
	st.drop_behind()
	await process_frame
	var g := st.get_node_or_null("VillageGlimpse") as Node3D
	var tee: Vector3 = lay.hole(6).tee
	_check(g != null and g.visible and g.position.z < tee.z - 40.0, "from hole 7 the village shows to the north")
	var far := ChapterStage.glimpse_spot(lay, 5).z - lay.hole(5).tee.z
	var near := ChapterStage.glimpse_spot(lay, 8).z - lay.hole(8).tee.z
	_check(near > far - 0.01, "and is no further off by hole 9 (%.0f m, then %.0f m)" % [-far, -near])
	# Snow laid for an earlier hole stays while it lies beside the green being
	# played (it left a dark gap behind the tee), and goes once it is far off.
	var away: Array = (lay.placements[0].cells as Array).map(func(c): return c + Vector2i(200, 0))
	_check(ForestPlan.near(lay.scenery[0], lay.placements[0].cells, 3) and not ForestPlan.near(lay.scenery[0], away, ChapterStage.FOREST_KEEP),
			"an entry knows whether its snow lies beside a green")
	var wrong := 0
	var kept := 0
	var gone := 0
	for i in range(2, 9):
		st.show_hole(i)
		st.drop_behind()
		for e in lay.scenery:
			if int(e.index) >= i:
				continue
			var beside := ForestPlan.near(e, lay.placements[i].cells, ChapterStage.FOREST_KEEP)
			var by_hole: bool = (e.holes as Array).has(i)
			wrong += 0 if st.scenery_nodes.has(e.id) == (beside or by_hole) else 1
			kept += 1 if beside and not by_hole else 0
			gone += 0 if beside or by_hole else 1
		await process_frame
	var far_wrong := 0
	var far_seen := 0
	for e in lay.scenery:
		if int(e.index) >= 8:
			continue
		var full: bool = st.scenery_nodes.has(e.id)
		var far_node := st.far_nodes.get(e.id) as MeshInstance3D
		var far_shown: bool = far_node != null and far_node.visible
		far_seen += 1 if far_shown else 0
		far_wrong += 0 if far_shown == (not full and ForestPlan.near(e, lay.placements[8].cells, ChapterStage.FOREST_FAR)) else 1
		if far_shown and far_node.mesh.get_faces().size() / 3 > 2 * (ForestPlan.cells_of(e).size() + (e.hole_cells as Array).size()):
			far_wrong += 1
	_check(far_wrong == 0 and far_seen > 0, "where a forest was taken away flat snow stays, so no pit shows behind the golfers (%d on hole 9)" % far_seen)
	_check(wrong == 0 and gone > 0, "earlier holes' snow stands while it is within %d cells of the green being played (%d times in this run), and is dropped when far (%d times)" % [ChapterStage.FOREST_KEEP, kept, gone])
	ChapterStage.keep_all = true
	st.free()
	# A co-op guest makes its scenery itself: the next hole's on a thread, or
	# the game stood still so long that the host dropped them (2026-12-24).
	lay.scenery_built.clear()
	st = ChapterStage.new()
	st.layout = lay
	st.theme = HoleTheme.get_theme("yule")
	st.guest = true
	root.add_child(st)
	st.show_hole(3)
	_check(st.scenery_nodes.has("forest3") and not st.scenery_nodes.has("forest4"), "a co-op guest's next forest doesn't hold the hole up")
	var t0 := Time.get_ticks_msec()
	while not st.scenery_nodes.has("forest4") and Time.get_ticks_msec() - t0 < 30000:
		await process_frame
	_check(st.scenery_nodes.has("forest4"), "and stands once its thread has made it")
	root.free()
	await process_frame


func _test_chapter() -> void:
	print("The chapter file")
	var def := ChapterDef.load_file("res://chapters/bonus_longest_night.json")
	_check(def != null and def.bonus and def.theme == "yule" and def.scenery == "forest", "The Longest Night loads: bonus, winter night, forest")
	if def == null:
		return
	_check(String(def.generator.get("enemy_set", "")) == "yule" and float(def.generator.get("snow", 0.0)) >= 1.0 and String(def.generator.get("theme", "")) == "yule",
			"its random holes use the forest path's profile")
	_check(ChapterDef.from_dict({"id": "x"}).scenery == "", "other chapters keep their barrows")
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, 3, RunState.LENGTH, def)
	_check(d.chapter.forest and d.chapter.mound_groups.is_empty() and d.chapter.forest_last == 17, "a run of it is a forest chapter, no barrows")
	_check(d._needed(0) == [0, 1, 2] and d._needed(17) == [17], "each hole waits for the two after it (the path and the next clearing)")
	_check(d.chapter.village_from == def.random_holes, "the handcrafted half stands in the village")
	# The handcrafted holes: each file loads, passes the loose check a run makes and
	# leaves a way to walk up to its tee (nothing here pins their design).
	var named := 0
	var broken: Array = []
	for path in def.holes:
		if String(path) == "":
			continue
		named += 1
		var h := HoleData.load_json(String(path)) if FileAccess.file_exists(String(path)) else null
		var ways := {}
		if h:
			h.refresh()
			var dir := h.tee_direction()
			ways = ChapterLayout.tee_ways(ChapterLayout._cell_of(h.tee), Vector2i(roundi(dir.x), roundi(dir.z)), ChapterLayout.footprint(h))
		if h == null or not HoleValidator.check(h, false).ok or h.theme != "yule" or ways.is_empty():
			broken.append(String(path).get_file())
	_check(named >= 8 and broken.is_empty(), "its handcrafted holes load and a run can walk to each tee (%d holes%s)" % [named, "" if broken.is_empty() else ", broken: %s" % [broken]])
	RunDirector.stop(self)
