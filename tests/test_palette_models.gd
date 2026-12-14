extends SceneTree
## Blender props: godot --headless --path . -s res://tests/test_palette_models.gd
## A model exported by tools/blender/palette.py loads as plain arrays, keeps
## the palette data (every UV at a swatch cell centre, painted UV2 inside the
## atlas, AO in the vertex colour with alpha 0 only on emissive swatches, and
## the runestone has none: it is carved plain stone),
## stays inside a prop budget, stands on the ground facing the room, and
## PaletteMesher.model copies it into the one palette surface (no extra draw
## call); a missing model returns false so callers fall back.

## Triangle budget for one set piece (Quest 2; a mound is ~35-60k).
const MAX_TRIS := 1500

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_runestone()
	_test_hall()
	_test_hub_props()
	_test_mesher()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## The mead hall's shell (tools/blender/hall.py): palette data like any
## prop, the hall's size, a budget the Quest can carry, and the roof patch
## that covers the ruined holes.
const HALL_MAX_TRIS := 45000
## The hall furniture and floor (tools/blender/hub_props.py): each loads,
## stays small, and sits on the ground (no part under the floor).
const HUB_PROPS := {"table_head": 2000, "table_part1": 1500, "table_part2": 1500, "table_wreck1": 800,
		"table_wreck2": 800, "table_second": 2200, "hearth": 2000, "hearth_cold": 600, "hearth_fire": 1200,
		"mead_barrels": 2500, "hall_floor": 4000, "continue_stone": 500, "guest_stone": 500, "challenge_board": 2000,
		"cosmetics": 3000, "options_post": 1200, "hall_torches": 1500, "hall_banners": 3500}


func _test_hub_props() -> void:
	var total := 0
	for name: String in HUB_PROPS:
		var m := PaletteModels.arrays(name)
		_check(not m.is_empty(), "%s.glb loads" % name)
		if m.is_empty():
			continue
		total += m.tris
		_check(m.tris <= int(HUB_PROPS[name]), "%s in budget (%d of %d)" % [name, m.tris, HUB_PROPS[name]])
		var low := INF
		for v: Vector3 in m.pos:
			low = minf(low, v.y)
		# standing stones are set up to 0.12 m into the earth
		_check(low > -0.15, "%s sits on the floor (lowest %.3f)" % [name, low])
	print("  hub props: %d triangles" % total)



func _test_hall() -> void:
	var m := PaletteModels.arrays("hall_shell")
	_check(not m.is_empty(), "hall_shell.glb loads")
	if m.is_empty():
		return
	_check(m.tris > 10000 and m.tris <= HALL_MAX_TRIS, "hall shell triangles in budget (%d of %d)" % [m.tris, HALL_MAX_TRIS])
	var off_cell := 0
	var ao_min := 1.0
	for i in (m.uv as PackedVector2Array).size():
		var uv: Vector2 = m.uv[i]
		var cx := uv.x * 32.0 - 0.5
		var cy := uv.y * 4.0 - 0.5
		if absf(cx - roundf(cx)) > 0.02 or absf(cy - roundf(cy)) > 0.02:
			off_cell += 1
		ao_min = minf(ao_min, (m.col[i] as Color).r)
	_check(off_cell == 0, "hall: every UV at a swatch cell centre (%d off)" % off_cell)
	_check(ao_min < 0.7, "hall: corners darkened by the baked occlusion (darkest %.2f)" % ao_min)
	var aabb := AABB((m.pos as PackedVector3Array)[0], Vector3.ZERO)
	for p: Vector3 in m.pos:
		aabb = aabb.expand(p)
	_check(absf(aabb.size.x - 13.6) < 1.0 and absf(aabb.size.z - 16.6) < 1.0 and aabb.end.y > 5.6 and aabb.end.y < 6.5,
			"hall: 13 x 16 m inside, ridge about 5.7 m (%.1f x %.1f x %.1f)" % [aabb.size.x, aabb.size.z, aabb.end.y])
	var patch := PaletteModels.arrays("hall_roof_patch")
	_check(not patch.is_empty() and patch.tris > 100, "the roof patch for the mended hall loads (%d triangles)" % patch.get("tris", 0))


func _test_runestone() -> void:
	var m := PaletteModels.arrays("runestone")
	_check(not m.is_empty(), "runestone.glb loads")
	if m.is_empty():
		return
	var n: int = (m.pos as PackedVector3Array).size()
	_check(m.tris > 100 and m.tris <= MAX_TRIS, "triangles in budget (%d)" % m.tris)
	_check((m.uv as PackedVector2Array).size() == n and (m.uv2 as PackedVector2Array).size() == n
			and (m.col as PackedColorArray).size() == n, "UV, UV2 and colour on every vertex")
	var off_cell := 0
	var bad_alpha := 0
	var bad_uv2 := 0
	var glow_i := PaletteMesher.KEYS.find("rune_glow")
	var glow_faces := 0
	for i in n:
		var uv: Vector2 = m.uv[i]
		var cx := uv.x * 32.0 - 0.5
		var cy := uv.y * 4.0 - 0.5
		if absf(cx - roundf(cx)) > 0.02 or absf(cy - roundf(cy)) > 0.02:
			off_cell += 1
		var key: String = PaletteMesher.KEYS[clampi(int(roundf(cx)), 0, PaletteMesher.KEYS.size() - 1)]
		var emissive := key in PaletteMesher.EMISSIVE
		var c: Color = m.col[i]
		if (c.a < 0.5) != emissive:
			bad_alpha += 1
		if int(roundf(cx)) == glow_i:
			glow_faces += 1
		var uv2: Vector2 = m.uv2[i]
		if not emissive and (uv2.x < 0.0 or uv2.x > 1.0 or uv2.y < 0.0 or uv2.y > 1.0):
			bad_uv2 += 1
	_check(off_cell == 0, "every UV at a swatch cell centre (%d off)" % off_cell)
	_check(bad_alpha == 0, "alpha 0 exactly on emissive swatches (%d wrong)" % bad_alpha)
	_check(bad_uv2 == 0, "painted UV2 inside the atlas (%d out)" % bad_uv2)
	_check(glow_faces == 0, "no glowing runes (Casey, 2026-12-14: subtle, no glow)")
	var aabb := AABB((m.pos as PackedVector3Array)[0], Vector3.ZERO)
	for p: Vector3 in m.pos:
		aabb = aabb.expand(p)
	_check(aabb.size.y > 1.5 and aabb.size.y < 2.1, "about 1.7 m tall (%.2f)" % aabb.size.y)
	_check(aabb.position.y < 0.0 and aabb.position.y > -0.3, "foot buried a little (%.2f)" % aabb.position.y)
	_check(aabb.size.x < 2.0 and aabb.size.z < 1.5, "footprint fits the set piece box (%.2f x %.2f)" % [aabb.size.x, aabb.size.z])
	# The carved face (the "dark" swatch: the cut marks) faces -z, the
	# room side in MoundBuilder.
	var rune := PaletteMesher.KEYS.find("dark")
	var facing := 0.0
	var marks := 0
	for i in n:
		var uv: Vector2 = m.uv[i]
		if int(roundf(uv.x * 32.0 - 0.5)) == rune:
			facing += (m.nrm[i] as Vector3).z
			marks += 1
	_check(marks > 100, "has carved marks (%d vertices)" % marks)
	_check(facing < 0.0, "carved face looks to -z")


func _test_mesher() -> void:
	var pm := PaletteMesher.new(1)
	pm.box(Transform3D.IDENTITY, Vector3.ONE, "stone")
	var before := pm.tris
	_check(pm.model(Transform3D(Basis(Vector3.UP, 0.5), Vector3(3, 0, 0)), "runestone"), "model() adds the runestone")
	_check(pm.tris - before == int(PaletteModels.arrays("runestone").tris), "triangle count carried over")
	_check(not pm.model(Transform3D.IDENTITY, "no_such_prop"), "missing model returns false")
	var mesh := PaletteMesher.make_mesh(pm.commit())
	_check(mesh.get_surface_count() == 1, "box and model share one surface")
	# Set piece path: MoundBuilder's runestone uses it.
	var b := MoundBuilder.new(3)
	b._runestone(Transform3D.IDENTITY)
	_check(b.tris == int(PaletteModels.arrays("runestone").tris), "MoundBuilder runestone is the Blender one")
