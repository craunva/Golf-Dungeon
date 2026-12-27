extends SceneTree
## Performance guards (Quest 2 pass, 2026-12-02): godot --headless --fixed-fps 90 --path . -s res://tests/test_perf.gd
## The static mesh merge in HoleBuilder keeps every triangle, material,
## shadow setting and collision shape, leaves moving and animated things
## alone, and keeps a busy hole's mesh count (draw calls) down. Load time:
## the baked floor collision is the live CSG floor's, triangle for triangle,
## also when a run bakes it ahead on a thread; unchanged enemy zones are
## reused instead of traced again. The numbers
## themselves come from tools/perf_probe.gd (see HANDOVER.md "Performance").

var failures := 0

## Most mesh surfaces a hole may draw after the merge (the busiest hand-made
## and generated holes were about 30-45 until 2026-12-26, 18 since). Raising it costs Quest 2 frame time.
const MAX_SURFACES := 30


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for path in ["res://holes/crypt_sampler.json", "res://holes/tile_showroom.json", "res://holes/sculpt_sampler.json",
			"res://holes/bridge_sampler.json", "res://holes/moving_sampler.json"]:
		_test_merge_keeps_everything(HoleData.load_json(path))
	await _test_moving_parts_still_move()
	_test_busy_hole_budget()
	for path in ["res://holes/crypt_sampler.json", "res://holes/tile_showroom.json", "res://holes/sculpt_sampler.json",
			"res://holes/bridge_sampler.json", "res://holes/v_room.json"]:
		await _test_floor_matches_live_csg(HoleData.load_json(path))
	_test_floor_baked_ahead()
	await _test_zone_reuse()
	_test_shadow_quality()
	_test_quest_preset()
	_test_pictures_ahead()
	for path in ["res://holes/tile_showroom.json", "res://holes/sculpt_sampler.json", "res://holes/curve_sampler.json"]:
		_test_one_felt(HoleData.load_json(path))
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## Enemy pictures are painted ahead on a thread (the run director does it
## for the next hole), and the main thread then only uploads them.
func _test_pictures_ahead() -> void:
	var kind := CombatRules.BOWLER
	var t := Thread.new()
	t.start(func(): Cutout.prepare([kind]))
	t.wait_to_finish()
	Cutout._images_lock.lock()
	var ready: bool = Cutout._images.has(kind)
	Cutout._images_lock.unlock()
	_check(ready, "a kind's pictures can be painted on a thread")
	Cutout._textures.erase(kind)
	var t0 := Time.get_ticks_usec()
	var tex: Array = Cutout.textures(kind)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	var img: Image = Cutout._images[kind][0]
	_check(tex.size() == 2 and (tex[0] as Texture2D).get_size() == Vector2(img.get_size()) and ms < 10.0,
			"textures() uses the painted pictures (%.1f ms)" % ms)


## Quest pass 3 (2026-12-10): the key light uses 4 shadow splits on PC and
## 2 on Android (Quest), set by a project setting with an `.android` override.
func _test_shadow_quality() -> void:
	_check(int(ProjectSettings.get_setting(HoleTheme.SHADOW_SPLITS_SETTING, 0)) == 4
			and HoleTheme.shadow_mode() == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, "4 shadow splits on PC")
	var text := FileAccess.get_file_as_string("res://project.godot")
	_check(text.contains("quality/kept_hole_view.android="), "and how far off kept holes are drawn on Quest")
	_check(text.contains("quality/shadow_splits.android=2"), "project.godot keeps the Android override to 2 splits (the open editor can drop it on save)")
	var holder := Node3D.new()
	root.add_child(holder)
	HoleTheme.get_theme("dungeon").build_environment(holder, HoleData.load_json("res://holes/crypt_sampler.json"))
	var moon := holder.get_node("Moonlight") as DirectionalLight3D
	_check(moon.directional_shadow_mode == HoleTheme.shadow_mode(), "the hole's key light follows the setting")
	holder.free()


## Quest build (2026-12-14): the "Meta Quest" export preset is OpenXR with
## Gradle, arm64 only, ships the hole JSON and leaves the dev tools out.
func _test_quest_preset() -> void:
	var cfg := ConfigFile.new()
	_check(cfg.load("res://export_presets.cfg") == OK, "export_presets.cfg loads")
	_check(cfg.get_value("preset.0", "name", "") == "Meta Quest" and cfg.get_value("preset.0", "platform", "") == "Android", "preset 0 is the Meta Quest Android preset")
	var opt := "preset.0.options"
	_check(cfg.get_value(opt, "xr_features/xr_mode", 0) == 1 and cfg.get_value(opt, "gradle_build/use_gradle_build", false), "Quest preset uses OpenXR and Gradle (the Khronos loader needs Gradle)")
	_check(cfg.get_value(opt, "architectures/arm64-v8a", false) and not cfg.get_value(opt, "architectures/x86_64", true), "Quest preset is arm64 only")
	var include := str(cfg.get_value("preset.0", "include_filter", ""))
	_check(include.contains("*.json") and include.contains("*.cfg"), "Quest preset ships hole JSON and cfg files")
	var exclude := str(cfg.get_value("preset.0", "exclude_filter", ""))
	for folder in ["addons/godot_ai/*", "tests/*", "tools/*", "docs/*"]:
		_check(exclude.contains(folder), "Quest preset leaves out " + folder)


var _theme: HoleTheme


func _build(h: HoleData, merge: bool) -> Node3D:
	var holder := Node3D.new()
	root.add_child(holder)
	if _theme == null:
		_theme = HoleTheme.get_theme(h.theme)   # one theme, so both builds share material instances
	HoleBuilder.build(h, holder, _theme, {"merge": merge})
	return holder


## {material id: triangles drawn} over every plain mesh (not the CSG floor),
## and `casts`: how many triangles cast a shadow (twice for a sheet that does
## from both sides).
func _census(holder: Node3D) -> Dictionary:
	var out := {"meshes": 0, "surfaces": 0, "tris": {}, "casts": 0, "shapes": 0, "transparent_merged": 0, "box": AABB()}
	var first := true
	var corners := {}
	for n in holder.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		out.meshes += 1
		for i in mi.mesh.get_surface_count():
			out.surfaces += 1
			var mat := mi.get_active_material(i)
			var a: Array = mi.mesh.surface_get_arrays(i)
			var idx = a[Mesh.ARRAY_INDEX]
			var count: int = (idx as PackedInt32Array).size() if idx != null and (idx as PackedInt32Array).size() > 0 else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				var both := mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED or HoleBuilder._two_sided(mat)
				out.casts += count / 3 * (2 if both else 1)
			if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				continue
			if mat == HoleBuilder.plain_material():
				# Plain colours share one mesh, each part's colour in its corners.
				var cols: PackedColorArray = a[Mesh.ARRAY_COLOR]
				for k in count:
					var ck := "plain " + cols[idx[k] if count != cols.size() else k].to_html(false)
					corners[ck] = corners.get(ck, 0) + 1
			else:
				var key := "plain " + _stored((mat as StandardMaterial3D).albedo_color) if HoleBuilder._plain_colour(mat) else _mat_key(mat)
				out.tris[key] = out.tris.get(key, 0) + count / 3
			if mi.name.begins_with("Merged") and mat is BaseMaterial3D and (mat as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				out.transparent_merged += 1
		var box := mi.global_transform * mi.get_aabb()
		out.box = box if first else (out.box as AABB).merge(box)
		first = false
	for ck in corners:
		out.tris[ck] = out.tris.get(ck, 0) + corners[ck] / 3
	out.shapes = holder.find_children("*", "CollisionShape3D", true, false).size()
	return out


## A colour as a mesh keeps it in its corners: 8 bits, cut off, not rounded.
func _stored(c: Color) -> String:
	return Color8(int(c.r * 255.0), int(c.g * 255.0), int(c.b * 255.0)).to_html(false)


## Materials made fresh per build (a moving part's iron) differ by instance
## between two builds, so compare what they look like.
func _mat_key(mat: Material) -> String:
	if mat is BaseMaterial3D:
		var b := mat as BaseMaterial3D
		return "%s %s %d %d" % [b.get_class(), b.albedo_color.to_html(), b.shading_mode, b.cull_mode]
	if mat is ShaderMaterial:
		return "shader %s %s" % [(mat as ShaderMaterial).shader.resource_path, (mat as ShaderMaterial).get_shader_parameter("felt_color")]
	return "none" if mat == null else mat.get_class()


func _test_merge_keeps_everything(h: HoleData) -> void:
	var plain := _build(h, false)
	var merged := _build(h, true)
	var a := _census(plain)
	var b := _census(merged)
	_check(b.meshes * 2 < a.meshes, "%s: merging cuts the mesh nodes (%d -> %d)" % [h.hole_name, a.meshes, b.meshes])
	_check(a.tris == b.tris, "%s: every triangle is kept, per material" % h.hole_name)
	_check(a.casts == b.casts and a.casts > 0, "%s: and every one that casts a shadow (%d, %d)" % [h.hole_name, a.casts, b.casts])
	var shades := merged.find_children("Merged*", "MeshInstance3D", true, false).filter(func(m): return m.get_parent().find_child("Shadow", false, false) != null and m.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_check(shades.is_empty(), "%s: the shadows are one mesh of their own" % h.hole_name)
	if a.tris != b.tris:
		print("    plain ", a.tris, "
    merged ", b.tris)
	_check(a.shapes == b.shapes, "%s: collision shapes untouched (%d)" % [h.hole_name, b.shapes])
	var box_a: AABB = a.box
	var box_b: AABB = b.box
	_check(box_a.position.is_equal_approx(box_b.position) and box_a.size.is_equal_approx(box_b.size), "%s: same bounds (nothing moved)" % h.hole_name)
	_check(b.transparent_merged == 0, "%s: no see-through material is merged (it needs sorting)" % h.hole_name)
	var grain_ok := true
	var grain_seen := false
	for n in merged.find_children("Merged*", "MeshInstance3D", true, false):
		var m: Material = (n as MeshInstance3D).material_override
		if m is ShaderMaterial and (m as ShaderMaterial).shader == HoleBuilder.GRAIN_SHADER:
			grain_seen = true
			grain_ok = grain_ok and (n as Node3D).transform == Transform3D.IDENTITY
	var had_grain := plain.find_children("*", "MeshInstance3D", true, false).any(func(m): return m.material_override is ShaderMaterial 			and m.material_override.shader == HoleBuilder.GRAIN_SHADER)
	if had_grain:
		_check(grain_seen and grain_ok, "%s: the felt (slope-line shader) merges in hole space" % h.hole_name)
	plain.free()
	merged.free()


## Casey (2026-12-12): every floor tile the same colour, only the slope
## stripes differ. Every felt surface (slab tops, slope overlays, small floor,
## curved banks) uses the one felt material, lit as if level.
func _test_one_felt(h: HoleData) -> void:
	var holder := _build(h, false)
	var felt := HoleBuilder.felt_material(_theme)
	var seen := 0
	var odd: Array[String] = []
	for n in holder.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var nm := String(mi.name)
		var mat: Material = null
		if mi.mesh != null and mi.mesh.resource_name in ["Slab", "Sculpt", "Deck"]:
			mat = mi.get_active_material(0)   # felt on top, stone on the sides
		elif nm in ["FeltShape", "FeltSlope", "SculptFeltShape", "BankFelt"]:
			mat = mi.material_override
		else:
			continue
		seen += 1
		if mat != felt:
			odd.append(nm)
	_check(seen > 0 and odd.is_empty(), "%s: all %d felt surfaces share one material %s" % [h.hole_name, seen, odd])
	# Its turf texture averages to no change, so the green keeps its colour, and
	# has mipmaps, so it does not shimmer.
	var im := HoleBuilder.FELT_GRAIN.get_image()
	var smooth := im.has_mipmaps()
	var last := im.get_data().slice(-3 if im.get_format() == Image.FORMAT_RGB8 else -4)   # the 1 x 1 mipmap
	var c := Color8(last[0], last[1], last[2])
	_check(smooth and absf(c.r - 0.5) < 0.03 and absf(c.g - 0.5) < 0.03, "the turf texture averages to middle grey (%.3f, %.3f)" % [c.r, c.g])
	_check(felt is ShaderMaterial and (felt as ShaderMaterial).get_shader_parameter("level_light") != false, "%s: the felt is lit as if level (slopes keep its colour)" % h.hole_name)
	holder.free()


func _test_moving_parts_still_move() -> void:
	var h := HoleData.load_json("res://holes/moving_sampler.json")
	var holder := _build(h, true)
	var parts := holder.find_children("*", "MovingPart", true, false)
	var ok := parts.size() == 3
	for p in parts:
		var meshes := (p as Node).find_children("*", "MeshInstance3D", true, false)
		ok = ok and meshes.size() >= 1 and meshes.size() <= 3
	_check(ok, "each moving part keeps its own (merged) pieces as children, so they move with it")
	# The sliding wall moves all the time: its merged pieces stay put on it.
	var wall: Node3D = parts.filter(func(p): return p.kind == "sliding_wall")[0]
	var piece: Node3D = wall.find_children("*", "MeshInstance3D", true, false)[0]
	var off0 := piece.global_position - wall.global_position
	var at0 := wall.global_position
	for i in 45:
		await physics_frame
	var off1 := piece.global_position - wall.global_position
	_check(wall.global_position.distance_to(at0) > 0.05 and off0.is_equal_approx(off1),
			"the sliding wall's pieces slide with it (moved %.2f m)" % wall.global_position.distance_to(at0))
	holder.free()


## The busiest generated hole the perf probe uses keeps its draw surfaces down.
func _test_busy_hole_budget() -> void:
	var h: HoleData = load("res://tools/perf_probe.gd").busy_hole()
	_check(h != null, "the probe's busy combat hole generates")
	if h == null:
		return
	var holder := _build(h, true)
	var c := _census(holder)
	var cutouts := holder.find_children("*", "Cutout", true, false).size()
	_check(cutouts >= 3, "it has enemies (%d cutouts)" % cutouts)
	_check(c.surfaces <= MAX_SURFACES, "a busy combat hole draws at most %d mesh surfaces (%d)" % [MAX_SURFACES, c.surfaces])
	holder.free()


## Load time (2026-12-02): the floor collision is the CSG union baked off the
## tree. It must be exactly what the live CSG floor gave (same triangles), so
## the ball rolls the same.
func _test_floor_matches_live_csg(h: HoleData) -> void:
	var holder := _build(h, true)
	var floor_body: StaticBody3D = holder.find_child("Floor", true, false)
	var shape: ConcavePolygonShape3D = (floor_body.get_node("FloorShape") as CollisionShape3D).shape
	_check(floor_body.collision_layer == 1 | HoleBuilder.FLOOR_LAYER, "%s: the floor body is on the floor layers" % h.hole_name)
	# The old way: a live CSG combiner in the tree with the slab meshes and cup cuts.
	var layout := HoleLayout.new(h)
	var sl: Array[Sculpt] = []
	if not h.sculpt.is_empty():
		sl.assign(Sculpt.all(h))
	var comb := CSGCombiner3D.new()
	comb.use_collision = true
	for m in HoleBuilder._floor_meshes(h, h.min_floor_y() - HoleBuilder.BASE_THICKNESS, sl, null, null, {}):
		var piece := CSGMesh3D.new()
		piece.mesh = m
		comb.add_child(piece)
	for c in HoleBuilder._cup_spots(h, layout):
		comb.add_child(HoleBuilder._cup_cutter(c, null))
	root.add_child(comb)
	await process_frame   # a live CSG works out its shape on the next frames
	await process_frame
	var live := comb.bake_collision_shape()
	_check(live != null and _tri_set(live.get_faces()) == _tri_set(shape.get_faces()),
			"%s: floor collision is the same %d triangles the live CSG floor had" % [h.hole_name, shape.get_faces().size() / 3])
	var cut := holder.find_child("CupCut", true, false) as CSGCombiner3D
	_check(cut != null and not cut.use_collision, "%s: the cup holes are cut in a small visual-only CSG" % h.hole_name)
	comb.free()
	holder.free()


## Triangles as sorted, rounded vertex triples (winding and order ignored).
func _tri_set(f: PackedVector3Array) -> Array:
	var out := []
	for i in range(0, f.size(), 3):
		var t := [f[i].snapped(Vector3.ONE * 1e-4), f[i + 1].snapped(Vector3.ONE * 1e-4), f[i + 2].snapped(Vector3.ONE * 1e-4)]
		t.sort()
		out.append(var_to_str(t))
	out.sort()
	return out


## A run bakes the next hole's floor on its thread; build then uses it, and
## an edit afterwards makes build bake again.
func _test_floor_baked_ahead() -> void:
	var h := HoleData.load_json("res://holes/crypt_sampler.json")
	var th := Thread.new()
	th.start(func(): HoleBuilder.bake_floor(h))
	th.wait_to_finish()
	HoleBuilder.release_bake(h)
	var baked: Dictionary = h.get_meta(HoleBuilder.FLOOR_META, {})
	_check(not baked.is_empty() and not baked.has("csg") and (baked.faces as PackedVector3Array).size() > 0,
			"the floor bakes on a thread, and its CSG nodes are freed on the main thread")
	var fresh := _build(HoleData.load_json("res://holes/crypt_sampler.json"), true)
	var used := _build(h, true)
	var faces_of := func(n: Node) -> PackedVector3Array:
		return ((n.find_child("FloorShape", true, false) as CollisionShape3D).shape as ConcavePolygonShape3D).get_faces()
	_check(faces_of.call(used) == baked.faces and _tri_set(faces_of.call(used)) == _tri_set(faces_of.call(fresh)),
			"build uses the baked floor, and it matches one built on the spot")
	var a := _census(fresh)
	var b := _census(used)
	_check(a.tris == b.tris, "the baked slab meshes look the same (same triangles per material)")
	h.tiles[0].y += 1   # an edit after baking
	var edited := _build(h, true)
	_check(faces_of.call(edited) != baked.faces, "an edit after baking builds the floor again")
	for n in [fresh, used, edited]:
		n.free()


## Enemy zones: a mark that has not changed keeps its patch (each one is a
## few hundred floor raycasts), and with nothing moving on the hole a zone's
## reach is traced once.
func _test_zone_reuse() -> void:
	var h := HoleData.load_json("res://holes/crypt_sampler.json")
	for e in CombatRules.place_enemies(h, 5, [CombatRules.SLIME, CombatRules.CASTER]):
		h.objects.append(CombatRules.enemy_object(e))
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
	root.add_child(game)
	var cp: CombatPlay = game.combat
	var cuts: Array = cp.cutouts.values()
	var woods := cuts.map(func(c): return (c.find_child("Picture", true, false) as MeshInstance3D).material_override.shader)
	_check(cuts.size() == 2 and woods[0] == woods[1], "cutouts share their materials (nothing new to set up per cutout)")
	_check(cuts.all(func(c): return c.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY).size() == 1),
			"a cutout is one draw: picture, back and stand (and its shadow)")
	for kind in ["heal_spot", "mead_horn"]:
		var pk := Pickup.make(0, kind)
		root.add_child(pk)
		var model: Node = pk.get_node("Model")
		var one := func() -> bool: return model.get_children().filter(func(n): return not n.is_queued_for_deletion() and n is MeshInstance3D).size() == 1
		_check(one.call(), "a %s is one draw" % kind)
		if kind == "heal_spot":
			pk.spend()
			var cols: PackedColorArray = model.get_children().filter(func(n): return n is MeshInstance3D)[0].mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
			_check(one.call() and cols.count(cols[0]) == cols.size(), "and goes grey all over once used up")
			pk.restore()
			_check(one.call(), "and is itself again when the hole restarts")
		pk.free()
	var t0 := Time.get_ticks_msec()
	while (cp.rules == null or cp.rules.marks.is_empty()) and Time.get_ticks_msec() - t0 < 5000:
		await process_frame
	var before := cp._marks_root.get_children().filter(func(n): return not n.is_queued_for_deletion())
	var d := cp.rules.to_dict()
	d.version = cp.rules.version + 1
	cp.apply_state(d)   # a new state with the same marks (as after a shot report)
	await process_frame
	var after := cp._marks_root.get_children().filter(func(n): return not n.is_queued_for_deletion())
	_check(before.size() == 2 and after == before, "unchanged marks keep their patches (%d)" % after.size())
	var m: Dictionary = cp.rules.marks[0]
	var traced := cp._trace_reach(m.center, m.radius)
	_check(cp.zone_reach(m.center, m.radius) == traced and cp._reach_cache.size() >= 1,
			"a zone's reach is cached and the same as tracing it again")
	game.free()
	await process_frame
	var mh := HoleData.load_json("res://holes/moving_sampler.json")
	var g2: Node = load("res://main.tscn").instantiate()
	g2.hole_data = mh
	root.add_child(g2)
	await process_frame
	(g2.combat as CombatPlay).zone_reach(mh.tee, 0.5)
	_check((g2.combat as CombatPlay)._reach_cache.is_empty(), "with moving parts on the hole, reach is traced every time")
	g2.free()
	await process_frame
