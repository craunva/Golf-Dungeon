extends SceneTree
## Looks that broke unnoticed before the marketing quality check (2026-12-23):
## godot --headless --path . -s res://tests/test_polish.gd
## The outdoors of a run shows the dusk sky and depth haze whatever hole the
## run began on, the ground goes on under a green's half-covered cells but
## never over a cup, danger zones carry runes mapped from above, and a
## walkway's flagstones lie at the walked height.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_dusk()
	_test_half_covered()
	_test_zone()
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


func _test_zone() -> void:
	var z := CombatPlay.make_zone(Vector3.ZERO, 0.6, Color.RED)
	var fill := z.get_node("Fill") as MeshInstance3D
	var m := fill.material_override as StandardMaterial3D
	var normals = (fill.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	_check(m.albedo_texture != null and m.uv1_world_triplanar, "a danger zone carries the runes, mapped by the world")
	_check(normals != null and (normals as PackedVector3Array)[0].y > 0.99, "seen from above (without normals they smear)")
	z.free()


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
