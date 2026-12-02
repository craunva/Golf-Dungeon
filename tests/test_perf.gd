extends SceneTree
## Performance guards (Quest 2 pass, 2026-12-02): godot --headless --fixed-fps 90 --path . -s res://tests/test_perf.gd
## The static mesh merge in HoleBuilder keeps every triangle, material,
## shadow setting and collision shape, leaves moving and animated things
## alone, and keeps a busy hole's mesh count (draw calls) down. The numbers
## themselves come from tools/perf_probe.gd (see HANDOVER.md "Performance").

var failures := 0

## Most mesh surfaces a hole may draw after the merge (the busiest hand-made
## and generated holes are about 30-45). Raising it costs Quest 2 frame time.
const MAX_SURFACES := 70


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for path in ["res://holes/crypt_sampler.json", "res://holes/tile_showroom.json", "res://holes/sculpt_sampler.json",
			"res://holes/bridge_sampler.json", "res://holes/moving_sampler.json"]:
		_test_merge_keeps_everything(HoleData.load_json(path))
	await _test_moving_parts_still_move()
	_test_busy_hole_budget()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


var _theme: HoleTheme


func _build(h: HoleData, merge: bool) -> Node3D:
	var holder := Node3D.new()
	root.add_child(holder)
	if _theme == null:
		_theme = HoleTheme.get_theme(h.theme)   # one theme, so both builds share material instances
	HoleBuilder.build(h, holder, _theme, {"merge": merge})
	return holder


## {material id + shadow: triangles} over every plain mesh (not the CSG floor).
func _census(holder: Node3D) -> Dictionary:
	var out := {"meshes": 0, "surfaces": 0, "tris": {}, "shapes": 0, "transparent_merged": 0, "box": AABB()}
	var first := true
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
			var key := "%s:%d" % [_mat_key(mat), mi.cast_shadow]
			out.tris[key] = out.tris.get(key, 0) + count / 3
			if mi.name.begins_with("Merged") and mat is BaseMaterial3D and (mat as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				out.transparent_merged += 1
		var box := mi.global_transform * mi.get_aabb()
		out.box = box if first else (out.box as AABB).merge(box)
		first = false
	out.shapes = holder.find_children("*", "CollisionShape3D", true, false).size()
	return out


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
	_check(a.tris == b.tris, "%s: every triangle is kept, per material and shadow setting" % h.hole_name)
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
			grain_ok = grain_ok and (n as MeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
					and (n as Node3D).transform == Transform3D.IDENTITY
	var had_grain := plain.find_children("*", "MeshInstance3D", true, false).any(func(m): return m.material_override is ShaderMaterial 			and m.material_override.shader == HoleBuilder.GRAIN_SHADER)
	if had_grain:
		_check(grain_seen and grain_ok, "%s: the slope-line overlays merge in hole space and cast no shadow" % h.hole_name)
	plain.free()
	merged.free()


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
