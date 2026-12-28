extends SceneTree
## Looks that broke unnoticed before the marketing quality check (2026-12-23):
## godot --headless --path . -s res://tests/test_polish.gd
## The outdoors of a run shows the dusk sky and depth haze whatever hole the
## run began on, the ground goes on under a green's half-covered cells but
## never over a cup, attack warnings carry runes and arrows, and a
## walkway's flagstones lie at the walked height.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_dusk()
	_test_half_covered()
	_test_zone()
	await _test_zone_edge()
	_test_flags()
	_test_props()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_dusk() -> void:
	var game := Node3D.new()
	root.add_child(game)
	var theme := HoleTheme.get_theme("dungeon")
	theme.build_environment(game, HoleData.new())   # an indoor first hole
	var stage := ChapterStage.new()
	stage.theme = theme
	game.add_child(stage)
	var e: Environment = (game.get_node("Environment") as WorldEnvironment).environment
	stage._outside = 0.0
	stage._apply_mood()
	_check(e.fog_mode == Environment.FOG_MODE_EXPONENTIAL and e.fog_height_density > 0.0, "inside a barrow: close fog with a low mist")
	stage._outside = 1.0
	stage._apply_mood()
	_check(e.background_mode == Environment.BG_SKY and e.sky != null and is_equal_approx(e.background_energy_multiplier, 1.0),
			"out of doors the dusk sky shows, though the run began indoors")
	_check(e.fog_mode == Environment.FOG_MODE_DEPTH and e.fog_height_density == 0.0, "with haze only far off, no mist over the green")
	game.free()


func _test_half_covered() -> void:
	var h := HoleData.new()
	h.theme = "dungeon"
	h.add_tile("tee", 0, 0, 0)
	h.add_tile("curve", 0, 0, -1)
	h.add_tile("cup", 0, 0, -2)
	h.refresh()
	var cells: Array = [Vector2i(0, 0), Vector2i(0, -1), Vector2i(0, -2)]
	var fill := MoundPlan.half_covered(h, cells, h.min_floor_y() - MoundPlan.SINK)
	_check(fill.has(Vector2i(0, -1)), "the ground goes on under a curved tile")
	_check(not fill.has(Vector2i(0, 0)) and not fill.has(Vector2i(0, -2)), "not under whole tiles, never over the cup")
	# A free-shaped green with the cup near its edge: the cup's cell is only
	# half covered. A barrow leaves it bare; the snowy forest lays ground there
	# and cuts it open round the cup (found 2026-12-28: the sky showed as a
	# dark patch beside the Longest Night's rounded greens).
	var ed := HoleEdit.new()
	var round := PackedVector2Array()
	for i in 32:
		round.append(Vector2(0.6, -4.0) + Vector2.from_angle(TAU * i / 32) * 1.2)
	ed.fill_shape(round, 0.0)
	ed.place_object("cup", Vector2(0.3, -4.0), 0.0, false)
	ed.hole.refresh()
	var green: Array = [Vector2i(0, -2), Vector2i(1, -2)]
	var ground := ed.hole.min_floor_y() - MoundPlan.SINK
	_check(not MoundPlan.half_covered(ed.hole, green, ground).has(Vector2i(0, -2)), "a free-shaped green: no ground in the cup's own cell by default")
	var snow := MoundPlan.half_covered(ed.hole, green, ground, true)
	_check(snow.has(Vector2i(0, -2)) and snow.has(Vector2i(1, -2)), "the forest takes the cup's cell too")
	var spots := HoleBuilder._cut_spots(ed.hole, HoleLayout.new(ed.hole))
	var parts := PaletteMesher.cut_quad([Vector3(-1, ground, -5), Vector3(1, ground, -5), Vector3(1, ground, -3), Vector3(-1, ground, -3)], spots)
	var area := 0.0
	var capped := false
	for q: Array in parts:
		area += absf((q[2] as Vector3).x - (q[0] as Vector3).x) * absf((q[2] as Vector3).z - (q[0] as Vector3).z)
		capped = capped or (minf(q[0].x, q[2].x) < 0.3 and maxf(q[0].x, q[2].x) > 0.3 and minf(q[0].z, q[2].z) < -4.0 and maxf(q[0].z, q[2].z) > -4.0)
	_check(parts.size() > 1 and not capped and absf(area - (4.0 - pow(PaletteMesher.CUP_GAP * 2.0, 2))) < 0.001, "and its snow there is laid in %d pieces that leave the cup open" % parts.size())


## Attack warnings (ZonePatch): one mesh each, runes round the edge, arrows the
## way a push goes, and nothing floating over them.
func _test_zone() -> void:
	var glyphs := func(z: Node3D) -> Array:   # [centre, top] of each glyph on the patch
		var a := ((z.get_node("Fill") as MeshInstance3D).mesh as ArrayMesh).surface_get_arrays(0)
		var out := []
		for i in range(0, a[Mesh.ARRAY_VERTEX].size(), 3):
			if a[Mesh.ARRAY_TEX_UV2][i].x > 0.5 and (i / 3) % 2 == 0:
				var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX].slice(i, i + 3)   # left top, right top, right bottom
				out.append([(v[0] + v[2]) / 2, (v[1] - v[2]).normalized()])
		return out
	var z := ZonePatch.make_zone(Vector3.ZERO, 0.6, Color.RED, true)
	var found: Array = glyphs.call(z)
	_check(ZonePatch.parts(z).size() == 1 and z.find_children("*", "Label3D", true, false).is_empty(), "a zone is one mesh, no floating mark")
	_check(found.size() >= 14 and found.all(func(g): return (g[0] as Vector3).length() < 0.6), "runes stand inside its edge (%d)" % found.size())
	_check(found.slice(-4).all(func(g): return (g[1] as Vector3).dot((g[0] as Vector3).normalized() * Vector3(1, 0, 1)) < -0.9),
			"an aimed one has four arrows closing in")
	z.free()
	# A cone (the nutcracker's): every rune inside it, none on the empty side.
	z = ZonePatch.make_zone(Vector3.ZERO, 1.1, Color.RED, false, CombatRules.cone_reach([], 1.1, Vector3.BACK, 40.0))
	_check(glyphs.call(z).all(func(g): return (g[0] as Vector3).z > 0.0), "a cone's runes stay in the cone")
	z.free()
	z = ZonePatch.make_strip(Vector3.ZERO, Vector3(0, 0, 1), 0.9, Color.YELLOW, Vector3.BACK)
	found = glyphs.call(z)
	_check(found.size() >= 4 and found.all(func(g): return (g[1] as Vector3).z > 0.95), "a push's arrows point the way it shoves")
	z.free()
	var m := {"kind": "field", "center": Vector3.ZERO, "radius": 6.0, "push_from": Vector3.ZERO,
			"cut": [{"kind": "strip", "a": Vector3(2, 0, 0), "b": Vector3(5, 0, 0), "width": 0.8}]}
	z = ZonePatch.make_area(m, Color.PURPLE)
	found = glyphs.call(z)
	_check(found.size() > 20 and found.all(func(g): return (g[1] as Vector3).dot((g[0] as Vector3).normalized()) > 0.9),
			"the grave-wind's arrows blow away from the throne (%d)" % found.size())
	_check(found.all(func(g): return CombatRules.in_mark(m, g[0])), "and none lies in the cover behind a stone")
	z.free()


## A boss's zone goes right up to a round floor's edge, and never past it.
func _test_zone_edge() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = HoleBuilder.FLOOR_LAYER
	var shape := CollisionShape3D.new()
	var disc := CylinderShape3D.new()
	disc.radius = 3.0
	disc.height = 0.4
	shape.shape = disc
	shape.position.y = -0.2
	body.add_child(shape)
	root.add_child(body)
	for i in 3:
		await physics_frame
	var z := ZonePatch.make_area({"kind": "field", "center": Vector3.ZERO, "radius": 6.0, "cut": []}, Color.RED, root.world_3d.direct_space_state)
	var area := 0.0
	var far := 0.0
	for mi: MeshInstance3D in z.find_children("*", "MeshInstance3D", true, false):
		var a := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var kind: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		for i in range(0, idx.size(), 3):
			if kind[idx[i]].x > 0.5:
				continue
			area += absf((v[idx[i + 1]] - v[idx[i]]).cross(v[idx[i + 2]] - v[idx[i]]).y) / 2.0
			for k in 3:
				far = maxf(far, Vector2(v[idx[i + k]].x, v[idx[i + k]].z).length())
	_check(area > PI * 9.0 * 0.98 and far < 3.02, "a boss's zone fills a round floor to its edge (%.0f%%, out to %.2f of 3 m)" % [area / (PI * 9.0) * 100.0, far])
	z.free()
	body.free()


func _test_flags() -> void:
	var con := {"cells": [Vector2i(0, 0), Vector2i(0, -1)], "level": 0, "level_to": 0, "enter": Vector2i(0, 1), "exit": Vector2i(0, -2), "to": 1}
	var walk := ChapterStage.build_walkway(con, HoleTheme.get_theme("dungeon"))
	var top := -INF
	for mi: MeshInstance3D in walk.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh:
			top = maxf(top, (mi.transform * mi.mesh.get_aabb()).end.y)
	var y := ChapterLayout.level_y(0)
	_check(absf(top - y) < 0.01, "a walkway's paving lies at the walked height (%.3f m off)" % (top - y))
	walk.free()


## Props are named in code and modelled in Blender: a name without a model
## would only leave a gap. And nothing glows but flames (Casey, 2026-12-24).
func _test_props() -> void:
	var names := {}
	for kind in ["rack", "chest", "seat", "grave", "log"]:   # "barrow_" + kind in MoundBuilder._set_piece
		names["barrow_" + kind] = true
	var re := RegEx.create_from_string("\"((?:barrow|mound|sign)_[a-z_]*[a-z])\"")
	for path in ["res://scripts/scenery/mound_builder.gd", "res://scripts/hub/hub_station.gd"]:
		for m in re.search_all(FileAccess.get_file_as_string(path)):
			names[m.get_string(1)] = true
	names.erase("barrow_")
	var missing := []
	var glowing := []
	for n: String in names:
		var a := PaletteModels.arrays(n) if PaletteModels.has(n) else {}
		if a.is_empty():
			missing.append(n)
		elif not n.contains("candle") and Array(a.col).any(func(col: Color) -> bool: return col.a < 0.5):
			glowing.append(n)
	_check(names.size() > 25 and missing.is_empty(), "all %d barrow props, stones and signs have a model %s" % [names.size(), missing])
	_check(glowing.is_empty(), "none but the candles glows %s" % [glowing])
	var kinds := {}
	for t in MoundBuilder.CLUTTER.values():
		for k in t:
			kinds[k] = true
	_check(not kinds.has("skull") and not kinds.has("bones"), "no bone piles lie about in the barrows")
