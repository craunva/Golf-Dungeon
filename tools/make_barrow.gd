extends "res://tools/make_style_tests.gd"
## Writes res://scenery/barrow.tscn, chapter 1's Viking burial mound chamber
## (see scripts/scenery/scenery.gd), in the palette low-poly style Casey
## picked on 2026-12-11 (style A of tools/make_style_tests.gd, whose shapes,
## swatches and lighting this reuses).
##   godot --headless --path . -s res://tools/make_barrow.gd
## Needs the palette textures (make_style_tests.gd --textures) imported once.
## Running it again overwrites hand edits to the scene.
##
## Every face also carries painted-atlas coordinates in UV2 (`dual_uv`), so a
## later switch to painted textures is a material swap (sample UV2 with
## assets/style_test/painted_atlas.png), or rebuild with style "b" for baked
## light too.
##
## Layout (inside 22 x 26 m, long axis north-south, entrance in the south
## wall). Every chapter 1 hole fits in the middle 12 x 20 m (|x| < 6.2,
## |z| < 10.2), so props keep to the bands outside it:
##  north  the burial longship with shields, runestones either side, urns,
##         corruption mushrooms and wisps (green-purple = corruption);
##  west   the store (barrels, crates, a coin chest, sacks), a weapon rack, a
##         bench with a fur;
##  east   a brazier, firewood, barrels, shields on the posts;
##  south  the doorway with torch poles, sacks, a troll's club;
##  corners four standing stones. Warm torches on the southern posts = safe.
## Placeholders for the Meshy showpieces are empty nodes with meta
## "placeholder" (what goes there).

const HOLE_HALF := Vector2(6.2, 10.2)


func _run_tool() -> void:
	W = 22.0
	L = 26.0
	POST_X = 10.1
	POST_Z = [-9.75, -6.5, -3.25, 0.0, 3.25, 6.5, 9.75]
	door_path = [Vector3(0, 0, 12.6), Vector3(0.1, 0, 11.6), Vector3(-0.1, 0, 10.8)]
	dual_uv = true
	style = "a"
	mesh_path = "res://assets/barrow/room.res"
	scene_path = "res://scenery/barrow.tscn"
	DirAccess.make_dir_recursive_absolute("res://assets/barrow")
	_begin_room()
	room.name = "Barrow"
	_mood()
	_light_sources()
	_layout()
	quit(0 if _finish_room() else 1)


func _in_hole(p: Vector3, pad: float) -> bool:
	return absf(p.x) < HOLE_HALF.x + pad and absf(p.z) < HOLE_HALF.y + pad


func _hole_shadow() -> void:
	pass   # the hole changes; Scenery centres the room on each one


func _torch_spots() -> Array:
	return [
		[Vector3(-POST_X + 0.28, 1.95, 3.25), Vector3.RIGHT],
		[Vector3(-POST_X + 0.28, 1.95, 9.75), Vector3.RIGHT],
		[Vector3(POST_X - 0.28, 1.95, 3.25), Vector3.LEFT],
		[Vector3(POST_X - 0.28, 1.95, 9.75), Vector3.LEFT],
		[Vector3(-1.9, 1.55, L / 2.0 - 0.8), Vector3.BACK],
		[Vector3(1.9, 1.55, L / 2.0 - 0.8), Vector3.BACK],
	]


func _light_sources() -> void:
	var warm := Color(1.0, 0.55, 0.22)
	for t in _torch_spots():
		lights.append([(t[0] as Vector3) + Vector3(0, 0.5, 0), warm, 1.4, 5.0])
	lights.append([Vector3(8.6, 1.3, -6.0), Color(1.0, 0.5, 0.18), 2.4, 7.0])     # brazier
	lights.append([Vector3(-6.4, 1.6, -10.6), Color(0.45, 1.0, 0.35), 1.4, 5.5])   # runestone wisps
	lights.append([Vector3(6.4, 1.6, -10.6), Color(0.45, 1.0, 0.35), 1.4, 5.5])
	lights.append([Vector3(0, 1.8, -11.0), Color(0.7, 0.35, 1.0), 1.0, 5.0])      # over the ship


func _layout() -> void:
	_walls()
	_timber()
	_entrance()
	for t in _torch_spots().slice(0, 4):
		_wall_torch(t[0], t[1])
	_post_shields()
	_barrow_grave()
	_standing_stones()
	_barrow_store()
	_barrow_west()
	_barrow_east()
	_barrow_south()
	_barrow_wisps()
	_boulders()
	_floor()


## Shields on the northern posts, both walls, facing into the room.
func _post_shields() -> void:
	var cols := [["paint_blue", "paint_cream"], ["paint_red", "paint_black"], ["paint_cream", "paint_red"],
			["paint_black", "paint_cream"], ["paint_red", "paint_cream"]]
	var i := 0
	for z: float in [-9.75, -6.5, -3.25, 0.0]:
		for side: int in [-1, 1]:
			var ks: Array = cols[i % cols.size()]
			i += 1
			_shield(Transform3D(Basis(Vector3.UP, -side * PI / 2.0), Vector3(side * (POST_X - 0.22), 2.5, z)), 0.34, ks[0], ks[1])


func _marker(what: String, at: Vector3) -> void:
	var n := Node3D.new()
	n.name = "Placeholder"
	n.position = at
	n.set_meta("placeholder", what)
	room.add_child(n, true)


## North end: the burial longship along the wall, runestones either side,
## urns, treasure and corruption mushrooms.
func _barrow_grave() -> void:
	var c := Vector3(0.0, 0.42, -11.55)
	_hull(Transform3D(Basis.IDENTITY, c), 8.0, 1.9, 0.85)
	var shield_keys := [["paint_red", "paint_cream"], ["paint_black", "paint_cream"], ["paint_blue", "paint_cream"], ["paint_red", "paint_black"]]
	for i in 7:
		var ks: Array = shield_keys[i % shield_keys.size()]
		_shield(Transform3D(Basis(Vector3.RIGHT, -0.15), c + Vector3(-2.7 + i * 0.9, 0.26, 0.92)), 0.33, ks[0], ks[1])
	for i in 22:
		var a := TAU * i / 22.0
		var p := c + Vector3(cos(a) * 4.7, -0.42, sin(a) * 1.25)
		if p.z < -L / 2.0 + 0.4 or p.z > -HOLE_HALF.y - 0.2:
			continue
		rock(Transform3D(Basis(Vector3.UP, a), p), rng.randf_range(0.2, 0.36), 0.24, "stone", 1.0, 0.6, 6, 2)
	for i in 16:
		var p := c + Vector3(rng.randf_range(-2.2, 2.2), 0.08, rng.randf_range(-0.3, 0.3))
		lathe(Transform3D(Basis(Vector3.RIGHT, rng.randf_range(-0.3, 0.3)), p), [Vector2(0.0, 0.0), Vector2(0.06, 0.0), Vector2(0.06, 0.015), Vector2(0.0, 0.015)], "gold", 6)
	lathe(Transform3D(Basis.IDENTITY, c + Vector3(0.4, -0.05, 0)), [Vector2(0.0, 0.0), Vector2(0.45, 0.02), Vector2(0.3, 0.18), Vector2(0.0, 0.24)], "gold", 7, [], false)
	shadow_box(c, Vector2(4.0, 1.0), 0.6)
	_marker("Meshy: burial longship, clinker planks, carved dragon prow, shields along the side", c)
	# Runestones either side, runes glowing with corruption.
	for side: int in [-1, 1]:
		var rs := Vector3(side * 6.4, 0, -11.2)
		var rxf := Transform3D(Basis(Vector3.UP, side * 0.3), rs)
		rock(rxf, 2.6, 0.58, "rune", 0.4, 0.7, 7, 4)
		var face_n := (rxf.basis * Vector3.BACK).normalized()
		for k in 15:
			var t := k / 14.0
			var p := rxf * Vector3(sin(t * TAU * 1.2) * 0.2, 0.5 + t * 1.6, 0.24 - t * 0.03)
			var b := Basis.looking_at(-face_n, Vector3.UP).rotated(face_n, rng.randf_range(-0.6, 0.6))
			box(Transform3D(b, p), Vector3(0.04, 0.13, 0.02), "rune_glow", 1)
		halo(rxf * Vector3(0, 1.3, 0.4), 1.6, Color(0.4, 1.0, 0.3, 0.12), 2)
		shadow_round(rs, 0.75, 0.5)
		_marker("Meshy: carved runestone, serpent band of runes, red paint", rs)
		for i in 10:
			var a := rng.randf_range(-PI, PI)
			var p := rs + Vector3(cos(a) * rng.randf_range(0.7, 1.5), 0, sin(a) * rng.randf_range(0.5, 1.1))
			if absf(p.x) > W / 2.0 - 0.3 or p.z < -L / 2.0 + 0.3 or _in_hole(p, 0.1):
				continue
			_mushroom(p, rng.randf_range(0.07, 0.15))
	# Urns by the ship's ends.
	var prof := [Vector2(0.1, 0), Vector2(0.2, 0.08), Vector2(0.26, 0.25), Vector2(0.22, 0.42), Vector2(0.12, 0.5), Vector2(0.14, 0.56)]
	for p: Vector3 in [Vector3(-4.9, 0, -10.6), Vector3(-5.3, 0, -11.3), Vector3(4.8, 0, -10.6), Vector3(5.2, 0, -11.4)]:
		var sc := rng.randf_range(0.8, 1.15)
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * sc), p), prof, "clay", 8, ["", "", "paint_black", "", "clay"])
		shadow_round(p, 0.28 * sc, 0.45)
		_marker("Meshy: clay burial urn", p)
	for i in 8:
		var p := Vector3(rng.randf_range(-4.0, 4.0), 0, rng.randf_range(-12.6, -10.4))
		if absf(p.z - c.z) < 1.0 and absf(p.x) < 3.8:
			continue
		_mushroom(p, rng.randf_range(0.05, 0.1))


func _standing_stones() -> void:
	var spots := [Vector3(-8.6, 0, -10.6), Vector3(8.7, 0, -10.4), Vector3(-8.5, 0, 10.7), Vector3(8.6, 0, 10.5)]
	for i in spots.size():
		var lean := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.03, 0.08))
		rock(Transform3D(lean.rotated(Vector3.UP, rng.randf_range(0, TAU)), spots[i] - Vector3(0, 0.1, 0)), rng.randf_range(2.1, 2.6), 0.5,
				"moss" if i == 1 else "stone", 0.6, 0.55, 7, 3)
		shadow_round(spots[i], 0.6, 0.5)
		for k in 4:
			var a := rng.randf_range(0, TAU)
			_tuft(spots[i] + Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.55, 0.8))


## West band, north: barrels, crates, a coin chest, sacks.
func _barrow_store() -> void:
	var barrel := [Vector2(0.27, 0.0), Vector2(0.32, 0.2), Vector2(0.34, 0.42), Vector2(0.32, 0.64), Vector2(0.27, 0.84)]
	var bands := ["iron", "wood", "wood", "iron"]
	for p: Vector3 in [Vector3(-10.4, 0, -8.2), Vector3(-10.35, 0, -7.45), Vector3(-9.65, 0, -7.9)]:
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), barrel, "wood", 8, bands)
		shadow_round(p, 0.36, 0.5)
	lathe(Transform3D(Basis(Vector3.UP, rng.randf()), Vector3(-10.4, 0.84, -7.85)), barrel, "wood", 8, bands)
	for cr in [[Vector3(-10.35, 0.3, -5.6), 0.6, 0.1], [Vector3(-10.3, 0.82, -5.55), 0.44, 0.5], [Vector3(-9.6, 0.25, -5.1), 0.5, -0.3]]:
		_crate(Transform3D(Basis(Vector3.UP, cr[2]), cr[0]), cr[1])
		shadow_box(Vector3(cr[0].x, 0, cr[0].z), Vector2(cr[1] * 0.55, cr[1] * 0.55), 0.5)
	var ch := Vector3(-8.5, 0, -6.6)
	var cxf := Transform3D(Basis(Vector3.UP, PI / 2.0 + 0.2), ch + Vector3(0, 0.25, 0))
	box(cxf, Vector3(0.8, 0.5, 0.5), "wood", 1, [], "long")
	for sx: float in [-0.3, 0.3]:
		box(cxf * Transform3D(Basis.IDENTITY, Vector3(sx, 0, 0)), Vector3(0.06, 0.52, 0.52), "iron", 1)
	var lid := cxf * Transform3D(Basis(Vector3.RIGHT, -1.9), Vector3(0, 0.25, -0.25)) * Transform3D(Basis.IDENTITY, Vector3(0, 0.0, 0.25))
	box(lid, Vector3(0.8, 0.08, 0.5), "wood", 0, [], "long")
	box(cxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.2, 0)), Vector3(0.72, 0.1, 0.42), "gold", 1)
	for i in 20:
		var p := ch + Vector3(rng.randf_range(0.25, 0.9), 0.01, rng.randf_range(-0.4, 0.4))
		lathe(Transform3D(Basis(Vector3.RIGHT, rng.randf_range(-0.2, 0.2)), p), [Vector2(0.0, 0.0), Vector2(0.05, 0.0), Vector2(0.05, 0.012), Vector2(0.0, 0.012)], "gold", 6)
	shadow_box(ch, Vector2(0.3, 0.45), 0.55)
	for p: Vector3 in [Vector3(-9.4, 0, -9.0), Vector3(-8.7, 0, -8.6)]:
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), [Vector2(0.24, 0.0), Vector2(0.3, 0.12), Vector2(0.27, 0.36), Vector2(0.12, 0.5), Vector2(0.06, 0.56), Vector2(0.1, 0.62)], "sack", 7)
		shadow_round(p, 0.32, 0.45)


## West band, south: weapon rack and a bench with a fur.
func _barrow_west() -> void:
	var rk := Vector3(-10.5, 0, -1.6)
	for dz: float in [-0.7, 0.7]:
		box(Transform3D(Basis.IDENTITY, rk + Vector3(0.1, 0.8, dz)), Vector3(0.1, 1.6, 0.1), "wood_dark", 1)
	box(Transform3D(Basis.IDENTITY, rk + Vector3(0.1, 1.45, 0)), Vector3(0.1, 0.08, 1.6), "wood_dark", 1)
	box(Transform3D(Basis.IDENTITY, rk + Vector3(0.1, 0.4, 0)), Vector3(0.1, 0.08, 1.6), "wood_dark", 1)
	for i in 4:
		var sxf := Transform3D(Basis(Vector3.FORWARD, -0.12), rk + Vector3(0.28, 1.0, -0.5 + i * 0.33))
		box(sxf, Vector3(0.04, 2.0, 0.04), "wood", 1)
		rock(sxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.98, 0)), 0.26, 0.05, "iron", 0.3, 0.05, 4, 1)
	var axf := Transform3D(Basis(Vector3.FORWARD, -0.1), rk + Vector3(0.3, 0.75, 0.62))
	box(axf, Vector3(0.05, 1.3, 0.05), "wood", 0)
	box(axf * Transform3D(Basis.IDENTITY, Vector3(0, 0.55, 0.12)), Vector3(0.03, 0.26, 0.24), "iron", 0)
	shadow_box(rk + Vector3(0.2, 0, 0), Vector2(0.25, 0.8), 0.45)
	var bn := Vector3(-9.3, 0, 6.0)
	var bxf := Transform3D(Basis.IDENTITY, bn + Vector3(0, 0.42, 0))
	box(bxf, Vector3(0.45, 0.08, 1.7), "wood", 1)
	for dz: float in [-0.65, 0.65]:
		box(bxf * Transform3D(Basis.IDENTITY, Vector3(0, -0.22, dz)), Vector3(0.38, 0.4, 0.08), "wood_dark", 1)
	for i in 4:
		var z0 := -0.55 + i * 0.27
		var z1 := z0 + 0.27
		var y := 0.47
		for k in 3:
			var xs := [-0.32, -0.24, 0.24, 0.3]
			var ys := [y - 0.2, y, y, y - 0.22]
			var a := bn + Vector3(xs[k], ys[k], z0)
			var b := bn + Vector3(xs[k + 1], ys[k + 1], z0)
			var cc := bn + Vector3(xs[k + 1], ys[k + 1], z1)
			var d := bn + Vector3(xs[k], ys[k], z1)
			var nn := (cc - a).cross(b - a).normalized()
			if nn.y < 0:
				nn = -nn
			face([a, b, cc, d], nn, "fur", 1 + (k % 2))
	shadow_box(bn, Vector2(0.3, 0.9), 0.45)
	_banner(Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(-POST_X + 0.45, PLATE_Y - 0.05, 1.6)), 1.0, 1.75)


## East band: a brazier, firewood, barrels, a banner.
func _barrow_east() -> void:
	var k := Vector3(8.6, 0, -6.0)
	for i in 3:
		var a := TAU * i / 3.0
		var foot := k + Vector3(cos(a) * 0.45, 0, sin(a) * 0.45)
		var top := k + Vector3(0, 0.85, 0)
		var dir := top - foot
		box(Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), (foot + top) / 2.0), Vector3(0.05, 0.05, dir.length()), "iron", 2)
	lathe(Transform3D(Basis.IDENTITY, k + Vector3(0, 0.7, 0)), [Vector2(0.0, 0.0), Vector2(0.2, 0.03), Vector2(0.38, 0.2), Vector2(0.42, 0.24)], "iron", 8)
	_coals(k + Vector3(0, 0.9, 0), 0.22)
	flame(k + Vector3(0, 0.9, 0), 0.65, 0.45, 0.0)
	flame(k + Vector3(0.15, 0.88, 0.1), 0.4, 0.25, 0.0)
	halo(k + Vector3(0, 1.25, 0), 1.6, Color(1.0, 0.5, 0.15, 0.5))
	pool(k, 4.0, Color(1.0, 0.45, 0.15, 0.3))
	shadow_round(k, 0.5, 0.35)
	var fw := Vector3(10.4, 0, 1.6)
	for row in 4:
		for j in 6 - row:
			var p := fw + Vector3(0, 0.08 + row * 0.15, -0.4 + j * 0.16 + row * 0.08)
			lathe(Transform3D(Basis(Vector3.FORWARD, PI / 2.0).rotated(Vector3.UP, rng.randf_range(-0.05, 0.05)), p + Vector3(0.4, 0, 0)), [Vector2(0.075, 0.0), Vector2(0.075, 0.8), Vector2(0.0, 0.8)], "wood", 5, ["wood_dark"], true)
	shadow_box(fw, Vector2(0.45, 0.6), 0.5)
	var barrel := [Vector2(0.27, 0.0), Vector2(0.32, 0.2), Vector2(0.34, 0.42), Vector2(0.32, 0.64), Vector2(0.27, 0.84)]
	for p: Vector3 in [Vector3(10.35, 0, -1.6), Vector3(10.4, 0, -2.4), Vector3(9.7, 0, -2.0)]:
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), barrel, "wood", 8, ["iron", "wood", "wood", "iron"])
		shadow_round(p, 0.36, 0.5)
	_banner(Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(POST_X - 0.45, PLATE_Y - 0.05, 4.9)), 1.0, 1.75)


## South band: sacks, a troll's club, a grave mound with a sword.
func _barrow_south() -> void:
	for p: Vector3 in [Vector3(6.2, 0, 12.1), Vector3(6.8, 0, 12.4), Vector3(5.6, 0, 12.5)]:
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), [Vector2(0.24, 0.0), Vector2(0.3, 0.12), Vector2(0.27, 0.36), Vector2(0.12, 0.5), Vector2(0.06, 0.56), Vector2(0.1, 0.62)], "sack", 7)
		shadow_round(p, 0.32, 0.45)
	var club := Transform3D(Basis(Vector3.RIGHT, -0.35), Vector3(4.2, 0, 12.6))
	lathe(club, [Vector2(0.05, 0.0), Vector2(0.06, 0.6), Vector2(0.16, 1.1), Vector2(0.18, 1.35), Vector2(0.0, 1.5)], "wood", 6)
	for j in 5:
		var a := TAU * j / 5.0
		rock(club * Transform3D(Basis(Vector3.FORWARD, PI / 2.0).rotated(Vector3.UP, a), Vector3(cos(a) * 0.15, 1.2, sin(a) * 0.15)), 0.1, 0.03, "iron", 1.0, 0.1, 4, 1)
	shadow_round(Vector3(4.2, 0, 12.5), 0.25, 0.4)
	var gm := Vector3(-5.2, 0, 12.0)
	rock(Transform3D(Basis(Vector3.UP, 0.4), gm), 0.35, 0.8, "earth", 0.7, 0.5, 8, 2)
	var sw := Transform3D(Basis(Vector3.FORWARD, 0.08), gm + Vector3(0.1, 0.55, 0))
	box(sw, Vector3(0.07, 0.9, 0.015), "iron", 0)
	box(sw * Transform3D(Basis.IDENTITY, Vector3(0, 0.5, 0)), Vector3(0.3, 0.05, 0.05), "gold", 1)
	box(sw * Transform3D(Basis.IDENTITY, Vector3(0, 0.63, 0)), Vector3(0.04, 0.22, 0.04), "wood_dark", 1)
	shadow_round(gm, 0.8, 0.35)


func _barrow_wisps() -> void:
	var spots := [[Vector3(-6.8, 2.1, -10.2), "glow_green"], [Vector3(-5.6, 1.5, -11.6), "glow_green"],
			[Vector3(6.1, 1.8, -10.0), "glow_green"], [Vector3(7.2, 2.6, -11.4), "glow_green"],
			[Vector3(-2.2, 1.7, -11.3), "glow_purple"], [Vector3(0.6, 2.2, -12.0), "glow_purple"],
			[Vector3(2.9, 1.4, -11.0), "glow_purple"]]
	for s in spots:
		var p: Vector3 = s[0]
		blob(Transform3D(Basis(Vector3.UP, rng.randf()), p), 0.07, s[1], 1.0, 5)
		halo(p, 0.75, Color(0.5, 1.0, 0.35, 0.6) if s[1] == "glow_green" else Color(0.7, 0.35, 1.0, 0.6))


## Boulders along the footing.
func _boulders() -> void:
	for i in 40:
		var side := rng.randi_range(0, 3)
		var p: Vector3
		match side:
			0: p = Vector3(rng.randf_range(-W / 2, W / 2), 0, -L / 2.0 + rng.randf_range(0.2, 0.6))
			1: p = Vector3(rng.randf_range(-W / 2, W / 2), 0, L / 2.0 - rng.randf_range(0.2, 0.6))
			2: p = Vector3(-W / 2.0 + rng.randf_range(0.2, 0.6), 0, rng.randf_range(-L / 2, L / 2))
			_: p = Vector3(W / 2.0 - rng.randf_range(0.2, 0.6), 0, rng.randf_range(-L / 2, L / 2))
		if side == 1 and absf(p.x) < 2.2:
			continue
		rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p - Vector3(0, 0.05, 0)),
				rng.randf_range(0.15, 0.4), rng.randf_range(0.18, 0.36), "stone", 1.0, 0.5, 6, 2)


func _real_lights() -> void:
	var g := Node3D.new()
	g.name = "Lights"
	room.add_child(g)
	var fl := load("res://scripts/scenery/flicker_light.gd")
	var torch := OmniLight3D.new()
	torch.name = "TorchLight"
	torch.light_color = Color("#ffa24a")
	torch.light_energy = 2.4
	torch.omni_range = 15.0
	torch.omni_attenuation = 1.2
	torch.position = Vector3(0, 3.0, 5.5)
	torch.set_script(fl)
	torch.set_meta("flicker", 0.06)
	g.add_child(torch)
	var wisp := OmniLight3D.new()
	wisp.name = "WispLight"
	wisp.light_color = Color("#9fe07a")
	wisp.light_energy = 1.7
	wisp.omni_range = 10.0
	wisp.position = Vector3(0, 2.2, -10.5)
	wisp.set_script(fl)
	wisp.set_meta("flicker", 0.08)
	g.add_child(wisp)


func _colliders() -> void:
	var g := Node3D.new()
	g.name = "Collision"
	room.add_child(g)
	_col(g, "floor", Vector3(0, -0.1, 0), Vector3(W + 1.0, 0.2, L + 1.0))
	_col(g, "wall", Vector3(0, 1.25, -L / 2.0 - 0.3), Vector3(W + 1.0, 2.5, 0.6))
	_col(g, "wall", Vector3(0, 1.25, L / 2.0 + 0.3), Vector3(W + 1.0, 2.5, 0.6))
	_col(g, "wall", Vector3(-W / 2.0 - 0.3, 1.25, 0), Vector3(0.6, 2.5, L + 1.0))
	_col(g, "wall", Vector3(W / 2.0 + 0.3, 1.25, 0), Vector3(0.6, 2.5, L + 1.0))
	_col(g, "wall", Vector3(0, 0.6, -11.55), Vector3(8.2, 1.2, 2.0))             # ship
	for side: int in [-1, 1]:
		_col(g, "wall", Vector3(side * 6.4, 1.2, -11.2), Vector3(1.2, 2.4, 0.9))  # runestones
	for p: Vector3 in [Vector3(-8.6, 0, -10.6), Vector3(8.7, 0, -10.4), Vector3(-8.5, 0, 10.7), Vector3(8.6, 0, 10.5)]:
		_col(g, "wall", p + Vector3(0, 1.2, 0), Vector3(1.0, 2.4, 0.8))           # standing stones
	_col(g, "wall", Vector3(-9.9, 0.6, -6.9), Vector3(1.6, 1.2, 3.2))             # store
	_col(g, "wall", Vector3(-10.3, 0.8, -1.6), Vector3(0.6, 1.6, 1.6))            # rack
	_col(g, "wall", Vector3(8.6, 0.6, -6.0), Vector3(1.0, 1.2, 1.0))              # brazier
	_col(g, "wall", Vector3(10.3, 0.5, -0.4), Vector3(0.8, 1.0, 3.2))             # barrels, firewood
	for side: int in [-1, 1]:
		for z: float in POST_Z:
			_col(g, "wall", Vector3(side * POST_X, 1.5, z), Vector3(0.4, 3.0, 0.4))
	_col(g, "wall", Vector3(0, 1.2, L / 2.0 - 0.1), Vector3(3.0, 2.4, 0.6))      # doorway: not a way out
