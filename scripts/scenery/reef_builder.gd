class_name ReefBuilder
extends MoundBuilder
## Builds one ReefPlan entry (chapter 2's Wreck Reef): a floating rock as a
## shell round the hole (a mossy shoulder beside the railed sides, flanks
## that bulge and then taper to a point far below), a wrecked longship hung
## on its side, and a few planks and a barrel left on the shoulder. Made by
## MoundBuilder.build (kind "reef"): one palette mesh, no collision (balls
## and golfers never touch it), no glow.
##
## Budget (Quest 2; up to three entries show at once): about 7,000
## triangles an entry.

## The flank in rings from the top down: how far in towards the rock's axis
## each ring is drawn (1 = straight under the edge) and how deep it lies, as
## a share of the rock's depth.
## Drawn in and out again, so the rock stands in ledges.
const RING_IN := [1.0, 0.985, 0.86, 0.9, 0.62, 0.66, 0.36, 0.16]
const RING_DEEP := [0.0, 0.06, 0.13, 0.34, 0.44, 0.66, 0.76, 1.0]
## The rock's depth from its size (m): at least, at most.
const DEPTH := [7.0, 16.0]
## The shoulder's corners sag by up to this much (m): where only the first
## ring meets, and where only the second does.
const SAG := 0.5
const SAG_OUTER := 1.7
## Rock and moss in the night's colours (the palette's stone is warm).
## Shoulder corners away from the green move up to about this far sideways (m).
const JITTER := 0.6
const ROCK_TINT := Color(0.62, 0.66, 0.86)
## The Blender rocks: dressing for a hole's rock, and the far rocks by radius.
const DRESS_PARTS := ["reef_crag_a", "reef_crag_b", "reef_crag_c", "reef_hang_a", "reef_hang_b"]
## The Blender wrecks (this long, m; `wreck` scales them) and what they left.
const WRECK_PARTS := ["reef_wreck_a", "reef_wreck_b", "reef_wreck_far"]
const WRECK_LONG := 15.0
const LITTER := ["reef_planks_a", "reef_planks_b", "reef_oars", "reef_anchor", "barrow_barrel_a", "barrow_crate_a", "fleet_shield_a", "fleet_shield_c"]
const TUFTS := ["reef_tuft_a", "reef_tuft_b"]
const FAR_MODELS := {7.0: "reef_rock_a", 9.0: "reef_rock_b", 8.0: "reef_rock_c"}
## A cluster of hanging points under every this many edges of the outline.
const HANG_EVERY := 7
const MOSS_TINT := Color(0.66, 0.66, 0.62)

var _top := 0.0
var _mine := {}
var _shoulder := {}
var _axis := Vector2.ZERO
var _depth := 10.0


func grow() -> void:
	_top = float(plan.top)
	for c in plan.hole_cells:
		_mine[c as Vector2i] = true
	for c in plan.shoulder:
		_shoulder[c as Vector2i] = 1
	for c in plan.get("shoulder2", []):
		_shoulder[c as Vector2i] = 2
	var mid: Vector3 = plan.mid
	_axis = Vector2(mid.x, mid.z) + Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))
	var far := 2.0
	for c: Vector2i in _mine.keys() + _shoulder.keys():
		far = maxf(far, (Vector2(c) * 2.0 - _axis).length() + 1.0)
	_depth = clampf(far * 1.15, DEPTH[0], DEPTH[1])
	_rock()
	_left_behind()
	if not (plan.wreck as Dictionary).is_empty():
		var w: Dictionary = plan.wreck
		var xf := Transform3D(Basis(Vector3.UP, float(w.yaw)) * Basis(Vector3.RIGHT, float(w.roll)) * Basis(Vector3.BACK, float(w.pitch)), w.at)
		wreck(xf, float(w.length))
	_dress()


## The Blender rocks (tools/blender/reef_props.py), when they are there:
## a knot of crags on a few of the shoulder's outer cells (never under the
## wreck), clusters of hanging points under the rim. Looks only, like the
## rest of the rock. Drawn last, so a rock without them is otherwise the same.
func _dress() -> void:
	if not have_models(DRESS_PARTS):
		return
	tint = _stone_or_moss
	var under := {}
	for c in plan.get("wreck_cells", []):
		under[c as Vector2i] = true
	var outer: Array = MoundPlan._sorted(_shoulder.keys()).filter(func(c: Vector2i) -> bool: return int(_shoulder[c]) == 2 and not under.has(c))
	for i in mini(4, outer.size()):
		var c: Vector2i = outer.pop_at(rng.randi_range(0, outer.size() - 1))
		var y := minf(minf(_corner_y(c), _corner_y(c + Vector2i(1, 0))), minf(_corner_y(c + Vector2i(0, 1)), _corner_y(c + Vector2i(1, 1))))
		var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * rng.randf_range(0.8, 1.3)), Vector3(c.x * 2.0, y, c.y * 2.0))
		model(xf, DRESS_PARTS[(i + rng.randi_range(0, 1)) % 3], Callable(), true)
	# Under the rim: every few edges of the outline, a cluster hung from the
	# flank's second ledge.
	var k := 0
	for c: Vector2i in MoundPlan._sorted(_mine.keys() + _shoulder.keys()):
		for d: Vector2i in DIRS:
			if _in(c + d):
				continue
			k += 1
			if k % HANG_EVERY != 0:
				continue
			var a := c + Vector2i(maxi(d.x, 0) if d.x != 0 else 0, maxi(d.y, 0) if d.y != 0 else 0)
			var b := a + (Vector2i(0, 1) if d.x != 0 else Vector2i(1, 0))
			var at := (_ring(a, 4) + _ring(b, 4)) / 2.0
			at = Vector3(lerpf(at.x, _axis.x, 0.12), at.y, lerpf(at.z, _axis.y, 0.12))
			var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * rng.randf_range(1.0, 1.7)), at)
			model(xf, "reef_hang_a" if rng.randf() < 0.5 else "reef_hang_b", Callable(), true)
	tint = Callable()


## Rock's colour on a face that looks sideways or down, moss's on one that
## looks up: what a Blender rock is tinted with.
func _stone_or_moss(p: Vector3, n: Vector3) -> Color:
	return _moss_tint(p, n) if n.y > 0.6 else _rock_tint(p, n)


static func have_models(parts: Array) -> bool:
	for part: String in parts:
		if not ResourceLoader.exists(PaletteModels.DIR + part + ".glb"):
			return false
	return true


## Is the cell part of the rock's top outline (green or shoulder)?
func _in(c: Vector2i) -> bool:
	return _mine.has(c) or _shoulder.has(c)


## Height of the rock's top at a corner of the cell grid (corner k is shared
## by cells k - (1, 1) .. k): level where it touches the green, sagging where
## only shoulder meets it.
func _corner_y(k: Vector2i) -> float:
	var inner := false
	for o: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i.ZERO]:
		if _mine.has(k + o):
			return _top
		inner = inner or int(_shoulder.get(k + o, 0)) == 1
	var wob := noise.get_noise_2d(k.x * 3.1 + 9.0, k.y * 3.1) * 0.5 + 0.5
	return _top - (SAG * (0.3 + 0.7 * wob) if inner else SAG_OUTER * (0.45 + 0.55 * wob))


## Corners that do not touch the green are nudged about, so the rock's
## outline is not the cell grid's.
func _corner(k: Vector2i) -> Vector3:
	var p := Vector3((k.x - 0.5) * 2.0, _corner_y(k), (k.y - 0.5) * 2.0)
	for o: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i.ZERO]:
		if _mine.has(k + o):
			return p
	p.x += noise.get_noise_2d(k.x * 5.3 + 70.0, k.y * 5.3) * JITTER * 2.0
	p.z += noise.get_noise_2d(k.x * 5.3, k.y * 5.3 + 70.0) * JITTER * 2.0
	return p


## Point q of the grid twice as fine (even q: cell corner q / 2). Between
## corners the ground heaves a little, but not along the outline or the green,
## where other faces meet the straight edge.
func _half(q: Vector2i) -> Vector3:
	var k := Vector2i(floori(q.x / 2.0), floori(q.y / 2.0))
	var odd := q - k * 2
	if odd == Vector2i.ZERO:
		return _corner(k)
	if odd == Vector2i.ONE:
		var mid := (_corner(k) + _corner(k + Vector2i(1, 0)) + _corner(k + Vector2i(0, 1)) + _corner(k + Vector2i(1, 1))) / 4.0
		return mid + _heave(q)
	var p := (_corner(k) + _corner(k + odd)) / 2.0
	# The two cells either side of this edge.
	return p + _heave(q) if _shoulder.has(k) and _shoulder.has(k - Vector2i(odd.y, odd.x)) else p


func _heave(q: Vector2i) -> Vector3:
	return Vector3(noise.get_noise_2d(q.x * 7.1, q.y * 7.1 + 11.0) * 0.6, minf(noise.get_noise_2d(q.x * 6.3 + 50.0, q.y * 6.3) * 0.3 - 0.03, 0.05),
			noise.get_noise_2d(q.x * 7.1 + 23.0, q.y * 7.1) * 0.6)


## The ground at (u, v), 0 to 1 across shoulder cell c.
func _lie(c: Vector2i, u: float, v: float) -> Vector3:
	var o := Vector2i(int(u >= 0.5), int(v >= 0.5))
	var fu := u * 2.0 - o.x
	var fv := v * 2.0 - o.y
	var a := _half(c * 2 + o).lerp(_half(c * 2 + o + Vector2i(1, 0)), fu)
	return a.lerp(_half(c * 2 + o + Vector2i(0, 1)).lerp(_half(c * 2 + o + Vector2i(1, 1)), fu), fv)


## The middle of the edge between corners a and b on flank ring j, set back
## into the rock (`d`: the way the edge faces) by a chip of its own: never
## out past the edge.
func _chip(a: Vector2i, b: Vector2i, j: int, d: Vector2i) -> Vector3:
	var m := (_ring(a, j) + _ring(b, j)) / 2.0
	var s := a + b
	var back := (noise.get_noise_3d(s.x * 2.9, j * 6.1, s.y * 2.9 + 17.0) * 0.5 + 0.5) * 1.1
	return m + Vector3(-d.x * back, noise.get_noise_3d(s.x * 2.9 + 60.0, j * 6.1, s.y * 2.9) * _depth * 0.06, -d.y * back)


## Corner k on flank ring j: drawn in towards the rock's axis and down, with
## a wobble that belongs to the corner, so neighbouring pieces share it.
func _ring(k: Vector2i, j: int) -> Vector3:
	var c := _corner(k)
	if j == 0:
		return c
	var wob := noise.get_noise_3d(k.x * 2.3, j * 4.7, k.y * 2.3)
	var wob2 := noise.get_noise_3d(k.x * 2.3 + 40.0, j * 4.7, k.y * 2.3)
	var s := float(RING_IN[j]) * (1.0 + wob * 0.12)
	# Never out past the edge it hangs under: a ball dropping off an open edge falls clear.
	s = minf(s, 0.99)
	var xz := _axis + (Vector2(c.x, c.z) - _axis) * s
	return Vector3(xz.x, _top - _depth * float(RING_DEEP[j]) * (1.0 + wob2 * 0.14), xz.y)


func _rock_tint(p: Vector3, _n: Vector3) -> Color:
	var k := 0.9 + noise.get_noise_3d(p.x * 0.2, p.y * 0.25, p.z * 0.2) * 0.16
	return Color(ROCK_TINT.r * k, ROCK_TINT.g * k, ROCK_TINT.b * k)


func _moss_tint(p: Vector3, _n: Vector3) -> Color:
	var k := 0.88 + noise.get_noise_2d(p.x * 0.5 + 20.0, p.z * 0.5) * 0.14
	return Color(MOSS_TINT.r * k, MOSS_TINT.g * k, MOSS_TINT.b * k)


## How worn the moss is at a point: bare rock shows in broad patches.
func _bareness(p: Vector3) -> float:
	return noise.get_noise_2d(p.x * 0.4, p.z * 0.4 + 30.0)


func _rock() -> void:
	# The shoulder's top, each cell in quarters.
	for c: Vector2i in MoundPlan._sorted(_shoulder.keys()):
		for q in 4:
			var o := Vector2i(q % 2, q / 2)
			var g := [_half(c * 2 + o), _half(c * 2 + o + Vector2i(1, 0)), _half(c * 2 + o + Vector2i(1, 1)), _half(c * 2 + o + Vector2i(0, 1))]
			for t: Array in ([[0, 1, 2], [0, 2, 3]] if (o.x + o.y) % 2 == 0 else [[0, 1, 3], [1, 2, 3]]):
				var tri: Array = [g[t[0]], g[t[1]], g[t[2]]]
				var nn := ((tri[2] as Vector3) - (tri[0] as Vector3)).cross((tri[1] as Vector3) - (tri[0] as Vector3)).normalized()
				if nn.y < 0.0:
					nn = -nn
				# Moss near the green, bare rock in patches further out and on steep faces.
				var m := ((tri[0] as Vector3) + (tri[1] as Vector3) + (tri[2] as Vector3)) / 3.0
				var worn := _bareness(m)
				var bare := nn.y < 0.74 or worn > (0.12 if int(_shoulder[c]) == 2 else 0.3)
				tint = _rock_tint if bare else _moss_tint
				face(tri, nn, "stone" if bare else "moss", 2 if bare or worn < -0.15 else 1)
	# Moss under the green's cells it only half covers (curves, cut corners).
	tint = _moss_tint
	for c: Vector2i in plan.get("fill", []):
		face([_corner(c), _corner(c + Vector2i(1, 0)), _corner(c + Vector2i(1, 1)), _corner(c + Vector2i(0, 1))], Vector3.UP, "moss", 1)
	# The flanks: under every edge of the outline, ring by ring, then a fan to the point.
	tint = _rock_tint
	var tip := Vector3(_axis.x, _top - _depth * 1.12, _axis.y)
	var rings := RING_IN.size()
	for c: Vector2i in MoundPlan._sorted(_mine.keys() + _shoulder.keys()):
		for d: Vector2i in DIRS:
			if _in(c + d):
				continue
			# The two corners of this edge.
			var a := c + Vector2i(maxi(d.x, 0) if d.x != 0 else 0, maxi(d.y, 0) if d.y != 0 else 0)
			var b := a + (Vector2i(0, 1) if d.x != 0 else Vector2i(1, 0))
			# Which way round the strip's faces run (the same all the way down).
			var turn := signf(Vector3.DOWN.cross(_corner(b) - _corner(a)).dot(Vector3(d.x, 0, d.y)))
			_flank([_ring(a, 0), _ring(b, 0), _chip(a, b, 1, d)], 0, turn)
			_flank([_ring(a, 0), _chip(a, b, 1, d), _ring(a, 1)], 0, turn)
			_flank([_ring(b, 0), _ring(b, 1), _chip(a, b, 1, d)], 0, turn)
			for j in range(1, rings - 2):
				var m0 := _chip(a, b, j, d)
				var m1 := _chip(a, b, j + 1, d)
				_flank([_ring(a, j), m0, m1, _ring(a, j + 1)], j, turn)
				_flank([m0, _ring(b, j), _ring(b, j + 1), m1], j, turn)
			var low := _chip(a, b, rings - 2, d)
			_flank([_ring(a, rings - 2), low, _ring(a, rings - 1)], rings - 2, turn)
			_flank([low, _ring(b, rings - 2), _ring(b, rings - 1)], rings - 2, turn)
			_flank([low, _ring(b, rings - 1), _ring(a, rings - 1)], rings - 2, turn)
			_flank([_ring(a, rings - 1), _ring(b, rings - 1), tip], rings - 1, turn)


## One piece of flank, faceted (a quad as two triangles). `turn`: which way
## round its points run seen from outside; 0 = facing away from the rock's axis.
func _flank(pts: Array, j: int, turn := 0.0) -> void:
	var tris_of: Array = [[pts[0], pts[1], pts[2]]]
	if pts.size() == 4:
		tris_of.append([pts[0], pts[2], pts[3]])
	for tri: Array in tris_of:
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		var nn := (c - a).cross(b - a)
		if nn.length_squared() < 1e-8:
			continue
		nn = nn.normalized()
		var mid := (a + b + c) / 3.0
		var out := Vector3(mid.x - _axis.x, 0.0, mid.z - _axis.y)
		if turn != 0.0:
			nn *= turn
		elif nn.dot(out) < 0.0 or (out.length() < 0.3 and nn.y > 0.0):
			nn = -nn
		var tone := clampi(1 + j / 3 + (1 if noise.get_noise_3d(mid.x * 0.7, mid.y * 0.7, mid.z * 0.7) > 0.15 else 0), 0, 3)
		if nn.y > 0.75:   # moss on the ledges
			tint = _moss_tint
			face([a, b, c], nn, "moss", 2)
			tint = _rock_tint
		else:
			face([a, b, c], nn, "stone", tone)


## Planks, a barrel and a shield left lying on the shoulder.
func _left_behind() -> void:
	tint = Callable()
	var spots: Array = MoundPlan._sorted(_shoulder.keys())
	if spots.is_empty():
		return
	if have_models(LITTER + TUFTS):
		_litter(spots)
		return
	var want := rng.randi_range(2, 4)
	for i in want:
		var c: Vector2i = spots[rng.randi_range(0, spots.size() - 1)]
		var y := minf(minf(_corner_y(c), _corner_y(c + Vector2i(1, 0))), minf(_corner_y(c + Vector2i(0, 1)), _corner_y(c + Vector2i(1, 1))))
		var p := Vector3(c.x * 2.0 + rng.randf_range(-0.5, 0.5), y, c.y * 2.0 + rng.randf_range(-0.5, 0.5))
		var turn := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		match rng.randi_range(0, 3):
			0, 1:
				var long := rng.randf_range(0.9, 1.7)
				box(Transform3D(turn * Basis(Vector3.BACK, rng.randf_range(-0.12, 0.12)), p + Vector3(0, 0.05, 0)),
						Vector3(long, 0.05, 0.2), "wood" if rng.randf() < 0.5 else "wood_dark", rng.randi_range(1, 2))
			2:
				lathe(Transform3D(turn * Basis(Vector3.RIGHT, PI / 2.0), p + Vector3(0, 0.22, 0)),
						[Vector2(0.0, -0.32), Vector2(0.18, -0.32), Vector2(0.23, 0.0), Vector2(0.18, 0.32), Vector2(0.0, 0.32)],
						"wood", 7, ["", "wood_dark", "wood_dark", ""])
			3:
				lathe(Transform3D(turn * Basis(Vector3.RIGHT, rng.randf_range(0.0, 0.25)), p + Vector3(0, 0.05, 0)),
						[Vector2(0.0, 0.0), Vector2(0.34, 0.0), Vector2(0.34, 0.03), Vector2(0.0, 0.06)],
						["paint_red", "paint_blue", "paint_cream"][rng.randi_range(0, 2)], 8, ["", "wood_dark", ""])


## The same with the Blender props, and grass on the moss.
func _litter(spots: Array) -> void:
	var clear := {}
	for c in plan.get("wreck_cells", []):
		clear[c as Vector2i] = true
	var free := spots.filter(func(c: Vector2i) -> bool: return not clear.has(c))
	var first := rng.randi_range(0, LITTER.size() - 1)
	for i in mini(rng.randi_range(3, 5), free.size()):
		var c: Vector2i = free[rng.randi_range(0, free.size() - 1)]
		var u := rng.randf_range(0.3, 0.7)
		var v := rng.randf_range(0.3, 0.7)
		var p := _lie(c, u, v)
		# Lying on the slope it is on.
		var up := (_lie(c, u, v + 0.25) - _lie(c, u, v - 0.25)).cross(_lie(c, u + 0.25, v) - _lie(c, u - 0.25, v)).normalized()
		var x := up.cross(Vector3.BACK).normalized()
		var lie := Basis(x, up, x.cross(up)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
		var name: String = LITTER[(first + i) % LITTER.size()]
		if name.begins_with("fleet_shield"):
			lie = lie * Basis(Vector3.BACK, PI / 2.0 - 0.12)
			p += up * 0.05
		elif name.begins_with("barrow_barrel") and rng.randf() < 0.6:
			lie = lie * Basis(Vector3.BACK, PI / 2.0)
			p += up * 0.24
		model(Transform3D(lie, p - up * 0.03), name)
	tint = _moss_tint
	for c: Vector2i in spots:
		for i in rng.randi_range(0, 3 if int(_shoulder[c]) == 1 else 1):
			var u := rng.randf_range(0.08, 0.92)
			var v := rng.randf_range(0.08, 0.92)
			var p := _lie(c, u, v)
			if _bareness(p) > 0.1:
				continue   # bare rock
			model(Transform3D(Basis(Vector3.UP, rng.randf_range(-0.5, 0.5)).scaled(Vector3.ONE * rng.randf_range(0.7, 1.3)), p),
					TUFTS[int(rng.randf() < 0.6)], Callable(), true)
	tint = Callable()


## A wrecked longship: the keel line along local x, the gunwale amidships at
## y = 0, the beam along z. Strakes are missing in patches and most of the
## stern half is down to its ribs; a broken mast leans with a rag of sail.
## `far` (ReefFar's rocks): planking, stem, mast and sail only.
## The Blender wrecks when they are there, else the plain hull below.
func wreck(xf: Transform3D, length: float, far := false) -> void:
	tint = Callable()
	if have_models(WRECK_PARTS):
		model(xf.scaled_local(Vector3.ONE * length / WRECK_LONG), WRECK_PARTS[2 if far else rng.randi_range(0, 1)])
		return
	var n := 12
	var beam := length * ReefPlan.BEAM
	var rings: Array = []
	for i in n + 1:
		var t := float(i) / n
		var x := -length / 2.0 + length * t
		var w := sin(PI * t) * beam + 0.08
		var depth := length * 0.03 + sin(PI * t) * length * 0.055
		var rise := pow(absf(t - 0.5) * 2.0, 3.0) * length * 0.11
		rings.append([Vector3(x, rise, -w), Vector3(x, rise - depth * 0.35, -w * 0.9), Vector3(x, rise - depth * 0.75, -w * 0.6),
				Vector3(x, rise - depth, 0), Vector3(x, rise - depth * 0.75, w * 0.6), Vector3(x, rise - depth * 0.35, w * 0.9), Vector3(x, rise, w)])
	var broken := rng.randf_range(0.5, 0.7)   # from here to the stern little planking is left
	for i in n:
		var t := (i + 0.5) / n
		for k in 6:
			var gone := rng.randf() < (0.75 if t > broken else 0.2)
			if gone:
				continue
			var a: Vector3 = rings[i][k]
			var b: Vector3 = rings[i + 1][k]
			var c: Vector3 = rings[i + 1][k + 1]
			var d: Vector3 = rings[i][k + 1]
			var nn := (c - a).cross(b - a).normalized()
			var mid := (a + c) / 2.0
			if nn.dot(Vector3(0, mid.y + length * 0.02, mid.z).normalized()) < 0.0:
				nn = -nn
			face([xf * a, xf * b, xf * c, xf * d], (xf.basis * nn).normalized(), "wood", 1 + (k % 2))
			face([xf * a, xf * b, xf * c, xf * d], (xf.basis * -nn).normalized(), "wood_dark", 2)
	# Ribs and keel: what is left when the planks are gone.
	for i in range(1, n):
		if far:
			break
		for k in 6:
			if i % 2 == 1 and float(i) / n < broken:
				continue   # every other rib where the planking still hides them
			_beam(xf, rings[i][k], rings[i][k + 1], 0.14, "wood_dark", 2)
	for i in n:
		if not far:
			_beam(xf, rings[i][3], rings[i + 1][3], 0.2, "wood_dark", 3)
	# The stem: up from the bow in a curve to a curled head.
	var bow: Vector3 = rings[n][3]
	var up := length * 0.2
	var pts := [bow, bow + Vector3(up * 0.25, up * 0.5, 0), bow + Vector3(up * 0.3, up * 0.95, 0), bow + Vector3(up * 0.1, up * 1.15, 0)]
	for i in pts.size() - 1:
		_beam(xf, pts[i], pts[i + 1], 0.2 - i * 0.03, "wood_dark", 2)
	# A few shields still on the gunwale that faces up.
	var cols := [["paint_red", "paint_cream"], ["paint_blue", "paint_cream"], ["paint_black", "paint_red"], ["paint_cream", "paint_blue"]]
	for i in range(2, n - 2):
		if far or rng.randf() < 0.45 or float(i) / n > broken:
			continue
		var g: Vector3 = (rings[i][6] as Vector3).lerp(rings[i + 1][6], 0.5)
		var ks: Array = cols[i % cols.size()]
		lathe(xf * Transform3D(Basis(Vector3.RIGHT, PI / 2.0), g + Vector3(0, -0.3, 0.06)),
				[Vector2(0.0, 0.0), Vector2(0.4, 0.0), Vector2(0.4, 0.04), Vector2(0.0, 0.07)], ks[0], 8, ["", ks[1], ""])
	# The mast, snapped, with the yard and a rag of sail.
	var foot := Vector3(-length * 0.05, -length * 0.08, 0)
	var head := foot + Vector3(length * 0.05, length * 0.42, length * 0.03)
	_beam(xf, foot, head, 0.24, "wood", 2)
	var yard_a := head + Vector3(0, -length * 0.06, -beam * 1.1)
	var yard_b := head + Vector3(0, -length * 0.02, beam * 0.9)
	_beam(xf, yard_a, yard_b, 0.12, "wood", 1)
	var hang := Vector3(length * 0.02, -length * 0.2, 0)
	var s0 := yard_a.lerp(yard_b, 0.1)
	var s1 := yard_a.lerp(yard_b, 0.75)
	var quad := [xf * s0, xf * s1, xf * (s1 + hang * 0.6), xf * (s0 + hang)]
	var sn := (xf.basis * Vector3.RIGHT).normalized()
	face(quad, sn, "cloth", 2)
	face(quad, -sn, "cloth", 3)


## A square timber from a to b (hull space), `thick` on a side.
func _beam(xf: Transform3D, a: Vector3, b: Vector3, thick: float, key: String, tone: int) -> void:
	var d := b - a
	var long := d.length()
	if long < 0.01:
		return
	var y := d / long
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.BACK).normalized()
	var z := x.cross(y)
	box(xf * Transform3D(Basis(x, y, z), (a + b) / 2.0), Vector3(thick, long, thick), key, tone)


# --- Far rocks (ReefFar) -----------------------------------------------------

## How deep a far rock of `radius` hangs under its top (m), unscaled.
static func far_depth(radius: float) -> float:
	return radius * 1.5


## Mesh arrays of a round floating rock `radius` across at the top (its top
## at y = 0, hanging down), with a wreck lying on it if `ship`. For ReefFar,
## which draws many of them far off; main thread or not.
static func far_rock(seed_value: int, radius: float, ship: bool) -> Dictionary:
	var b := ReefBuilder.new(seed_value)
	var sides := 10
	var deep := far_depth(radius)
	var modelled := String(FAR_MODELS.get(radius, ""))
	if modelled != "" and have_models([modelled]):
		# The Blender rock of this size, in the night's colours.
		b.tint = b._stone_or_moss
		b.model(Transform3D.IDENTITY, modelled, Callable(), true)
		if ship:
			var long := radius * 1.7
			b.wreck(Transform3D(Basis(Vector3.UP, 0.6) * Basis(Vector3.RIGHT, 0.35), Vector3(0, long * 0.1, 0)), long, true)
		return b.commit()
	var rim: Array = []
	for i in sides:
		var a := TAU * i / sides
		var r := radius * (0.8 + 0.4 * (b.noise.get_noise_2d(cos(a) * 3.0, sin(a) * 3.0) * 0.5 + 0.5))
		rim.append(Vector3(cos(a) * r, -0.6 * (b.noise.get_noise_2d(i * 3.7, 5.0) * 0.5 + 0.5), sin(a) * r))
	b._axis = Vector2.ZERO
	b._top = 0.0
	b.tint = b._moss_tint
	var crown := Vector3(0, 0.5, 0)
	for i in sides:
		var p0: Vector3 = rim[i]
		var p1: Vector3 = rim[(i + 1) % sides]
		var nn := (p1 - crown).cross(p0 - crown).normalized()
		if nn.y < 0.0:
			nn = -nn
		b.tint = b._moss_tint if i % 3 != 0 else b._rock_tint
		b.face([crown, p0, p1], nn, "moss" if i % 3 != 0 else "stone", 1 + i % 2)
	b.tint = b._rock_tint
	var rings := RING_IN.size()
	var tip := Vector3(radius * 0.1, -deep * 1.12, -radius * 0.08)
	for i in sides:
		var prev: Array = [rim[i], rim[(i + 1) % sides]]
		for j in range(1, rings):
			var next: Array = []
			for q in 2:
				var k := (i + q) % sides
				var base: Vector3 = rim[k]
				var wob := b.noise.get_noise_3d(k * 2.3, j * 4.7, 9.0)
				var s_in := float(RING_IN[j]) * (1.0 + wob * 0.14)
				next.append(Vector3(base.x * s_in, -deep * float(RING_DEEP[j]) * (1.0 + b.noise.get_noise_3d(k * 2.3 + 40.0, j * 4.7, 9.0) * 0.14), base.z * s_in))
			b._flank([prev[0], prev[1], next[1], next[0]], j - 1)
			prev = next
		b._flank([prev[0], prev[1], tip], rings - 1)
	if ship:
		var length := radius * 1.7
		b.wreck(Transform3D(Basis(Vector3.UP, 0.6) * Basis(Vector3.RIGHT, 0.35), Vector3(0, length * 0.1, 0)), length, true)
	return b.commit()
