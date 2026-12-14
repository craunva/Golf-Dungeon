class_name PaletteMesher
extends RefCounted
## Runtime builder for the palette low-poly look Casey picked on 2026-12-11
## (style A of tools/make_style_tests.gd): flat-shaded faces that sample one
## 128 x 16 swatch texture (32 colours x 4 tones), vertex colours for soft
## ambient occlusion, and an additive glow surface for flames, halos and
## floor light pools. Every face also gets painted-atlas coordinates in UV2,
## so a later painted look is a material swap (like the chapter 1 barrow).
##
## Plain data only (SurfaceTool arrays, no nodes), so generated scenery is
## built on a thread (MoundBuilder); `make_mesh` turns the arrays into an
## ArrayMesh on the main thread.
##
## The swatch keys, their order (the palette's columns) and the painted
## regions are copied from make_style_tests.gd: keep them in step.

const MAT_PATH := "res://assets/style_test/palette_mat.tres"
const GLOW_PATH := "res://assets/style_test/glow_mat.tres"

const KEYS := ["earth", "stone", "flag", "wood", "wood_dark", "moss", "iron", "gold", "clay", "bone", "cloth",
		"rune", "root", "fur", "paint_red", "paint_cream", "paint_blue", "paint_black", "wax", "sack", "stem", "leaf",
		"dark", "flame", "flame_core", "ember", "glow_green", "glow_purple", "rune_glow", "cap_glow"]
const EMISSIVE := ["flame", "flame_core", "ember", "glow_green", "glow_purple", "rune_glow", "cap_glow"]
## Painted atlas region per key (UV2), as make_style_tests.gd REGION.
const REGION := {
	"earth": 0, "stone": 1, "flag": 2, "wood": 3, "wood_dark": 4, "moss": 5, "iron": 6, "gold": 7,
	"clay": 8, "bone": 9, "cloth": 10, "rune": 11, "root": 4, "fur": 14, "paint_red": 13, "paint_cream": 13,
	"paint_blue": 13, "paint_black": 13, "wax": 9, "sack": 13, "stem": 9, "leaf": 5, "dark": 4,
}
const TEX_M := 1.6

var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()
## func(p: Vector3, n: Vector3) -> float, 0-1 (1 = open). Unset: no AO.
var ao: Callable
## Extra shade on every face drawn while set (1 = none): recesses (CryptProps).
var dim := 1.0
## func(p: Vector3) -> float, a per-vertex brightness while set (gradients
## such as eye sockets, CryptProps). Unset: none.
var shade: Callable
## Optional colour multiplier at a point (Vector3 -> Color): smooth hue drift
## across big surfaces such as ground, blended per vertex.
var tint: Callable
var main_st := SurfaceTool.new()
var glow_st := SurfaceTool.new()
var tris := 0
var glow_tris := 0


func _init(seed_value := 1) -> void:
	rng.seed = seed_value
	noise.seed = seed_value
	noise.frequency = 0.35
	main_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	glow_st.begin(Mesh.PRIMITIVE_TRIANGLES)


## One flat face (3 or 4 points, any winding) facing `n`, in swatch `key`,
## `tone` 0-3 (light to dark). `vary` adds a little noise to the shade.
func face(pts: Array, n: Vector3, key: String, tone := 1, vary := 0.0) -> void:
	if pts.size() == 4:
		if ((pts[2] as Vector3) - (pts[0] as Vector3)).cross((pts[1] as Vector3) - (pts[0] as Vector3)).dot(n) < 0.0:
			pts = [pts[0], pts[3], pts[2], pts[1]]
	elif ((pts[2] as Vector3) - (pts[0] as Vector3)).cross((pts[1] as Vector3) - (pts[0] as Vector3)).dot(n) < 0.0:
		pts = [pts[0], pts[2], pts[1]]
	var col_i := KEYS.find(key)
	var uv := Vector2((col_i + 0.5) / 32.0, (clampi(tone, 0, 3) + 0.5) / 4.0)
	var glow := key in EMISSIVE
	var uv2 := [] if glow else _painted_uvs(pts, n, key)
	var order := [0, 1, 2] if pts.size() == 3 else [0, 1, 2, 0, 2, 3]
	for i in order:
		var p: Vector3 = pts[i]
		var c := Color.WHITE
		if not glow:
			var k := lerpf(0.35, 1.0, ao.call(p, n) if ao.is_valid() else 1.0) * dim
			if shade.is_valid():
				k *= shade.call(p)
			if vary > 0.0:
				k *= 1.0 + vary * (noise.get_noise_3d(p.x * 0.55, p.y * 0.8, p.z * 0.55) * 1.3
						+ noise.get_noise_3d(p.x * 2.1, p.y * 2.1, p.z * 2.1 + 60.0) * 0.5)
			k = clampf(k, 0.0, 1.0)
			c = Color(k, k, k)
			if tint.is_valid():
				var t: Color = tint.call(p, n)
				c = Color(clampf(k * t.r, 0.0, 1.0), clampf(k * t.g, 0.0, 1.0), clampf(k * t.b, 0.0, 1.0))
		main_st.set_color(c)
		main_st.set_normal(n)
		main_st.set_uv(uv)
		main_st.set_uv2(Vector2.ZERO if glow else uv2[i])
		main_st.add_vertex(p)
	tris += 1 if pts.size() == 3 else 2


## Painted atlas coordinates (4 x 4 regions of a 1024 px atlas), world-ish
## mapped so big surfaces tile.
func _painted_uvs(pts: Array, n: Vector3, key: String) -> Array:
	var region: int = REGION.get(key, 13)
	var u := Vector3.RIGHT
	var v := Vector3.FORWARD
	if absf(n.y) <= 0.7:
		u = Vector3.BACK if absf(n.x) > absf(n.z) else Vector3.RIGHT
		v = Vector3.UP
	var out := []
	const INSET := 6.0 / 256.0
	for p in pts:
		var t := Vector2(fposmod((p as Vector3).dot(u) / TEX_M, 1.0), 1.0 - fposmod((p as Vector3).dot(v) / TEX_M, 1.0))
		out.append(Vector2((region % 4 + INSET + t.x * (1.0 - 2.0 * INSET)) / 4.0, (region / 4 + INSET + t.y * (1.0 - 2.0 * INSET)) / 4.0))
	return out


## A box under `xf`; `skip` leaves faces out by their outward axis ("-y" ...).
## Sides are a tone darker than the top (the crisp low-poly read).
func box(xf: Transform3D, size: Vector3, key: String, tone := 1, skip: Array = []) -> void:
	var h := size / 2.0
	for ax in [["+x", Vector3.RIGHT], ["-x", Vector3.LEFT], ["+y", Vector3.UP], ["-y", Vector3.DOWN],
			["+z", Vector3.BACK], ["-z", Vector3.FORWARD]]:
		if ax[0] in skip:
			continue
		var nn: Vector3 = ax[1]
		var u := Vector3(nn.y, nn.z, nn.x).abs()
		var v := nn.cross(u).abs()
		var c := nn * h
		var hu := u * h
		var hv := v * h
		var t := mini(tone + 1, 3) if absf(nn.y) < 0.5 else tone
		face([xf * (c - hu - hv), xf * (c + hu - hv), xf * (c + hu + hv), xf * (c - hu + hv)],
				(xf.basis * nn).normalized(), key, t)


## A Blender-made prop (PaletteModels, res://assets/blender/<name>.glb) under
## `xf`, copied into the palette surface: its swatch UVs, painted UV2 and baked
## AO are kept, and this mesher's `ao`, `dim` and `shade` darken it as they
## would a face. Returns false when the model is missing (callers fall back).
func model(xf: Transform3D, name: String) -> bool:
	var m := PaletteModels.arrays(name)
	if m.is_empty():
		return false
	var pos: PackedVector3Array = m.pos
	var nrm: PackedVector3Array = m.nrm
	var uv: PackedVector2Array = m.uv
	var uv2: PackedVector2Array = m.uv2
	var col: PackedColorArray = m.col
	var nb := xf.basis.inverse().transposed()
	for i: int in m.idx:
		var p := xf * pos[i]
		var n := (nb * nrm[i]).normalized()
		var c := col[i] if i < col.size() else Color.WHITE
		var k := c.r
		if c.a > 0.5:   # baked AO in r; alpha 0 marks emissive faces, left alone
			k *= lerpf(0.35, 1.0, ao.call(p, n) if ao.is_valid() else 1.0) * dim
			if shade.is_valid():
				k *= shade.call(p)
		k = clampf(k, 0.0, 1.0)
		main_st.set_color(Color(k, k, k))
		main_st.set_normal(n)
		main_st.set_uv(uv[i])
		main_st.set_uv2(uv2[i] if i < uv2.size() else Vector2.ZERO)
		main_st.add_vertex(p)
	tris += int(m.tris)
	return true


## A rough rock: rings of jittered points, wider at the foot.
func rock(xf: Transform3D, height: float, radius: float, key: String, flat := 1.0, taper := 0.6, sides := 7,
		rings := 3) -> void:
	var pts := []
	for r in rings + 1:
		var f := float(r) / rings
		var ring := []
		var rad := radius * lerpf(1.0, taper, f)
		for s in sides:
			var a := TAU * s / sides + rng.randf_range(-0.15, 0.15)
			var k := rad * rng.randf_range(0.84, 1.1)
			ring.append(Vector3(cos(a) * k, f * height + rng.randf_range(-0.04, 0.04) * height, sin(a) * k * flat))
		pts.append(ring)
	var top := Vector3(rng.randf_range(-0.1, 0.1) * radius, height * 1.05, 0)
	for r in rings:
		for s in sides:
			var a: Vector3 = pts[r][s]
			var b: Vector3 = pts[r][(s + 1) % sides]
			var c: Vector3 = pts[r + 1][(s + 1) % sides]
			var d: Vector3 = pts[r + 1][s]
			var out := ((a + b + c + d) / 4.0 - Vector3(0, (a.y + c.y) / 2.0, 0)).normalized()
			var nn := (c - a).cross(b - a).normalized()
			if nn.dot(out) < 0:
				nn = -nn
			var tone := 1 + (1 if rng.randf() < 0.45 else 0) + (1 if r == 0 and rng.randf() < 0.5 else 0)
			face([xf * a, xf * b, xf * c, xf * d], (xf.basis * nn).normalized(), key, tone)
	for s in sides:
		var a: Vector3 = pts[rings][s]
		var b: Vector3 = pts[rings][(s + 1) % sides]
		var nn := (b - a).cross(top - a).normalized()
		if nn.y < 0:
			nn = -nn
		face([xf * a, xf * b, xf * top], (xf.basis * nn).normalized(), key, 0)


## A turned shape: `profile` is (radius, height) from the foot up;
## `keys_by_ring` overrides the swatch per band.
func lathe(xf: Transform3D, profile: Array, key: String, sides := 8, keys_by_ring: Array = [], cap := true) -> void:
	for i in profile.size() - 1:
		var p0: Vector2 = profile[i]
		var p1: Vector2 = profile[i + 1]
		var k: String = keys_by_ring[i] if i < keys_by_ring.size() and keys_by_ring[i] != "" else key
		for s in sides:
			var a0 := TAU * s / sides
			var a1 := TAU * (s + 1) / sides
			var a := Vector3(cos(a0) * p0.x, p0.y, sin(a0) * p0.x)
			var b := Vector3(cos(a1) * p0.x, p0.y, sin(a1) * p0.x)
			var c := Vector3(cos(a1) * p1.x, p1.y, sin(a1) * p1.x)
			var d := Vector3(cos(a0) * p1.x, p1.y, sin(a0) * p1.x)
			var mid := (a0 + a1) / 2.0
			var slope := p1 - p0
			var nn := (xf.basis * Vector3(cos(mid) * slope.y, -slope.x, sin(mid) * slope.y)).normalized()
			if p0.x < 0.001:
				face([xf * a, xf * c, xf * d], nn, k, 1 + (i % 2))
			elif p1.x < 0.001:
				face([xf * a, xf * b, xf * c], nn, k, 1 + (i % 2))
			else:
				face([xf * a, xf * b, xf * c, xf * d], nn, k, 1 + (i % 2))
	if cap:
		var top: Vector2 = profile[profile.size() - 1]
		if top.x > 0.001:
			for s in sides:
				var a0 := TAU * s / sides
				var a1 := TAU * (s + 1) / sides
				face([xf * Vector3(0, top.y, 0), xf * Vector3(cos(a0) * top.x, top.y, sin(a0) * top.x),
						xf * Vector3(cos(a1) * top.x, top.y, sin(a1) * top.x)], (xf.basis * Vector3.UP).normalized(), key, 0)


## A low-poly flame (two nested teardrops) with an optional halo.
func flame(p: Vector3, h: float, w: float, halo_size := 0.0) -> void:
	var b := Basis(Vector3.UP, rng.randf_range(0, TAU))
	lathe(Transform3D(b, p), [Vector2(0.0, 0.0), Vector2(w * 0.5, h * 0.18), Vector2(w * 0.42, h * 0.45),
			Vector2(w * 0.18, h * 0.78), Vector2(0.0, h)], "flame", 5, [], false)
	lathe(Transform3D(b.rotated(Vector3.UP, 0.6), p + Vector3(0, h * 0.04, 0)), [Vector2(0.0, 0.0), Vector2(w * 0.3, h * 0.15),
			Vector2(w * 0.22, h * 0.42), Vector2(0.0, h * 0.68)], "flame_core", 4, [], false)
	if halo_size > 0.0:
		halo(p + Vector3(0, h * 0.45, 0), halo_size, Color(1.0, 0.55, 0.2, 0.55))


## A ball of low-poly faces (wisps, caps, heaps).
func blob(xf: Transform3D, r: float, key: String, squash := 1.0, sides := 6) -> void:
	var prof := [Vector2(0, -r * squash)]
	for i in range(1, 4):
		var a := -PI / 2.0 + PI * i / 4.0
		prof.append(Vector2(cos(a) * r, sin(a) * r * squash))
	prof.append(Vector2(0, r * squash))
	lathe(xf, prof, key, sides, [], false)


## A grass tuft: a few thin blades.
func tuft(p: Vector3) -> void:
	var n := rng.randi_range(4, 6)
	for k in n:
		var a := TAU * k / n + rng.randf_range(-0.3, 0.3)
		var h := rng.randf_range(0.12, 0.26)
		var lean := Vector3(cos(a), 0, sin(a)) * h * 0.45
		var side := Vector3(-sin(a), 0, cos(a)) * 0.03
		var base := p + Vector3(cos(a), 0, sin(a)) * 0.03
		var tip := base + Vector3(0, h, 0) + lean
		var nn := (tip - base).cross(side).normalized()
		face([base - side, base + side, tip], nn, "moss" if k % 2 else "leaf", 0)
		face([base + side, base - side, tip], -nn, "moss" if k % 2 else "leaf", 1)


## Glow: crossed soft quads round `p` (sRGB colour, alpha = strength).
func halo(p: Vector3, size: float, col: Color, planes := 3) -> void:
	for i in planes:
		var a := PI * i / planes
		var side := Vector3(cos(a), 0, sin(a)) * size / 2.0
		var up := Vector3(0, size / 2.0, 0)
		glow_quad([p - side - up, p + side - up, p + side + up, p - side + up], col)
	var x := Vector3(size / 2.0, 0, 0)
	var z := Vector3(0, 0, size / 2.0)
	glow_quad([p - x - z, p + x - z, p + x + z, p - x + z], col)


## A pool of light on the floor (fakes a torch with no real light).
func pool(p: Vector3, size: float, col: Color) -> void:
	var x := Vector3(size / 2.0, 0, 0)
	var z := Vector3(0, 0, size / 2.0)
	var y := Vector3(0, 0.03, 0)
	glow_quad([p - x - z + y, p + x - z + y, p + x + z + y, p - x + z + y], col)


func glow_quad(pts: Array, col: Color) -> void:
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for i in [0, 1, 2, 0, 2, 3]:
		glow_st.set_color(col)
		glow_st.set_uv(uvs[i])
		glow_st.set_normal(Vector3.UP)
		glow_st.add_vertex(pts[i])
	glow_tris += 2


## The built surfaces as plain arrays (thread-safe): {main, glow, tris, glow_tris}.
func commit() -> Dictionary:
	var out := {"tris": tris, "glow_tris": glow_tris, "main": [], "glow": []}
	if tris > 0:
		out.main = main_st.commit_to_arrays()
	if glow_tris > 0:
		out.glow = glow_st.commit_to_arrays()
	return out


## Main thread: arrays from `commit` as one ArrayMesh (palette surface, then glow).
static func make_mesh(arrays: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if not (arrays.main as Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays.main)
		mesh.surface_set_material(mesh.get_surface_count() - 1, load(MAT_PATH))
	if not (arrays.glow as Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays.glow)
		mesh.surface_set_material(mesh.get_surface_count() - 1, load(GLOW_PATH))
	return mesh
