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
		"dark", "flame", "flame_core", "ember", "glow_green", "glow_purple", "rune_glow", "cap_glow", "snow", "pine"]
const EMISSIVE := ["flame", "flame_core", "ember", "glow_green", "glow_purple", "rune_glow", "cap_glow"]
## Painted atlas region per key (UV2), as make_style_tests.gd REGION.
const REGION := {
	"earth": 0, "stone": 1, "flag": 2, "wood": 3, "wood_dark": 4, "moss": 5, "iron": 6, "gold": 7,
	"clay": 8, "bone": 9, "cloth": 10, "rune": 11, "root": 4, "fur": 14, "paint_red": 13, "paint_cream": 13,
	"paint_blue": 13, "paint_black": 13, "wax": 9, "sack": 13, "stem": 9, "leaf": 5, "dark": 4, "snow": 13, "pine": 5,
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
## A colour every face is multiplied by (white = none): the sunken barrows
## and the sea floor of the bonus chapter wash everything blue-green.
var wash := Color.WHITE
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
		if wash != Color.WHITE and not glow:
			c = Color(c.r * wash.r, c.g * wash.g, c.b * wash.b)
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


## One kelp strand (the bonus chapter's sea floor, Course and the sunken
## barrows' surface): a narrow ribbon of leaves swaying up from a holdfast,
## `s` about its height in 4 m.
func kelp(p: Vector3, s: float) -> void:
	var h := 4.0 * s
	var n := 6
	var lean := Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6))
	var yaw := rng.randf_range(0, TAU)
	var side := Vector3(cos(yaw), 0, sin(yaw)) * 0.22 * minf(s, 1.6)
	var prev_a := p - side
	var prev_b := p + side
	for i in range(1, n + 1):
		var t := float(i) / n
		var mid := p + Vector3(0, h * t, 0) + lean * t * t + Vector3(sin(t * 5.0 + yaw) * 0.25, 0, cos(t * 4.0 + yaw) * 0.2)
		var w := side * (1.0 - 0.6 * t) * (1.0 + 0.3 * sin(t * 9.0))
		var a := mid - w
		var b := mid + w
		var nn := (b - prev_a).cross(prev_b - prev_a).normalized()
		face([prev_a, prev_b, b, a], nn, "leaf" if i % 2 else "moss", 1)
		face([prev_a, a, b, prev_b], -nn, "leaf" if i % 2 else "moss", 2)
		prev_a = a
		prev_b = b
	blob(Transform3D(Basis.IDENTITY, p + Vector3(0, 0.05, 0)), 0.22, "root", 0.6, 5)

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
## `warp`, if given, moves each placed vertex (course space in, course space
## out): FleetCourse presses a bulwark flat with it where a gangplank lands.
## `tinted`: this mesher's `tint` colours it as it would a face (the reef's
## night rock).
func model(xf: Transform3D, name: String, warp := Callable(), tinted := false) -> bool:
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
		if warp.is_valid():
			p = warp.call(p)
		var n := (nb * nrm[i]).normalized()
		var c := col[i] if i < col.size() else Color.WHITE
		var k := c.r
		if c.a > 0.5:   # baked AO in r; alpha 0 marks emissive faces, left alone
			k *= lerpf(0.35, 1.0, ao.call(p, n) if ao.is_valid() else 1.0) * dim
			if shade.is_valid():
				k *= shade.call(p)
		k = clampf(k, 0.0, 1.0)
		var out := Color(k * wash.r, k * wash.g, k * wash.b) if c.a > 0.5 else Color(k, k, k)
		if tinted and tint.is_valid() and c.a > 0.5:
			var t: Color = tint.call(p, n)
			out = Color(clampf(out.r * t.r, 0.0, 1.0), clampf(out.g * t.g, 0.0, 1.0), clampf(out.b * t.b, 0.0, 1.0))
		main_st.set_color(out)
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


## Half-width of the square left out of scenery ground under a cup or pipe
## mouth: wider than the cup (so the earth never caps it), narrower than the
## cup's dark bottom plate (so nothing shows through past it).
const CUP_GAP := HoleBuilder.CUP_RADIUS + 0.03


## A ground quad split round cups: `pts` are the corners (x0,z0), (x1,z0),
## (x1,z1), (x0,z1) of an axis-aligned square; `cuts` are cup centres.
## Returns the quads (same corner order, heights bilinear, so the outer edges
## match the whole quad's) that cover it with a CUP_GAP square left open at
## each cut that lies in it and would sit lower than the ground (a cup above
## the ground, on a bridge, keeps it whole). [pts] when nothing is cut.
static func cut_quad(pts: Array, cuts: Array) -> Array:
	var a: Vector3 = pts[0]
	var c: Vector3 = pts[2]
	var x0 := minf(a.x, c.x)
	var x1 := maxf(a.x, c.x)
	var z0 := minf(a.z, c.z)
	var z1 := maxf(a.z, c.z)
	var hy := func(x: float, z: float) -> float:
		var u := (x - a.x) / (c.x - a.x)
		var v := (z - a.z) / (c.z - a.z)
		return lerpf(lerpf((pts[0] as Vector3).y, (pts[1] as Vector3).y, u), lerpf((pts[3] as Vector3).y, (pts[2] as Vector3).y, u), v)
	var gaps: Array = []
	for q: Vector3 in cuts:
		if q.x + CUP_GAP <= x0 or q.x - CUP_GAP >= x1 or q.z + CUP_GAP <= z0 or q.z - CUP_GAP >= z1:
			continue
		var g := float(hy.call(clampf(q.x, x0, x1), clampf(q.z, z0, z1)))
		if g < q.y - HoleBuilder.CUP_DEPTH - 0.05:
			continue
		gaps.append(Rect2(q.x - CUP_GAP, q.z - CUP_GAP, CUP_GAP * 2.0, CUP_GAP * 2.0))
	if gaps.is_empty():
		return [pts]
	var xs := [x0, x1]
	var zs := [z0, z1]
	for r: Rect2 in gaps:
		for x in [r.position.x, r.end.x]:
			if x > x0 and x < x1 and not xs.has(x):
				xs.append(x)
		for z in [r.position.y, r.end.y]:
			if z > z0 and z < z1 and not zs.has(z):
				zs.append(z)
	xs.sort()
	zs.sort()
	var out: Array = []
	for i in xs.size() - 1:
		for j in zs.size() - 1:
			var mid := Vector2((xs[i] + xs[i + 1]) / 2.0, (zs[j] + zs[j + 1]) / 2.0)
			var open := false
			for r: Rect2 in gaps:
				open = open or r.has_point(mid)
			if open:
				continue
			var sx: Array = [xs[i], xs[i + 1], xs[i + 1], xs[i]]
			var sz: Array = [zs[j], zs[j], zs[j + 1], zs[j + 1]]
			# Keep the winding of the corners given.
			if a.x > c.x:
				sx = [xs[i + 1], xs[i], xs[i], xs[i + 1]]
			if a.z > c.z:
				sz = [zs[j + 1], zs[j + 1], zs[j], zs[j]]
			var q: Array = []
			for k in 4:
				q.append(Vector3(sx[k], hy.call(sx[k], sz[k]), sz[k]))
			out.append(q)
	return out


## Whether any triangle of built `arrays` (commit's "main") passes over
## (x, z) between heights `lo` and `hi` (tests: nothing caps a cup).
static func covers(arrays: Array, x: float, z: float, lo: float, hi: float) -> bool:
	if arrays.is_empty():
		return false
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx = arrays[Mesh.ARRAY_INDEX]
	var n: int = (idx as PackedInt32Array).size() if idx != null else v.size()
	var p := Vector2(x, z)
	for t in range(0, n, 3):
		var a := v[idx[t]] if idx != null else v[t]
		var b := v[idx[t + 1]] if idx != null else v[t + 1]
		var c := v[idx[t + 2]] if idx != null else v[t + 2]
		if minf(a.y, minf(b.y, c.y)) > hi or maxf(a.y, maxf(b.y, c.y)) < lo:
			continue
		if minf(a.x, minf(b.x, c.x)) > x or maxf(a.x, maxf(b.x, c.x)) < x \
				or minf(a.z, minf(b.z, c.z)) > z or maxf(a.z, maxf(b.z, c.z)) < z:
			continue
		var bc := Geometry2D.point_is_inside_triangle(p, Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z))
		if not bc:
			continue
		# Height of the face at p (barycentric).
		var v0 := Vector2(b.x - a.x, b.z - a.z)
		var v1 := Vector2(c.x - a.x, c.z - a.z)
		var v2 := p - Vector2(a.x, a.z)
		var den := v0.x * v1.y - v1.x * v0.y
		if absf(den) < 1e-9:
			continue
		var s := (v2.x * v1.y - v1.x * v2.y) / den
		var u := (v0.x * v2.y - v2.x * v0.y) / den
		var y := a.y + s * (b.y - a.y) + u * (c.y - a.y)
		if y >= lo and y <= hi:
			return true
	return false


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
