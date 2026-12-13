class_name CryptProps
extends RefCounted
## Bone props in the palette low-poly look (2026-12-12): a proper skull, long
## bones with knobbed ends, a bone pile, a whole skeleton asleep on its back
## in a nightcap, and the crypt wall niche it sleeps in. Everything is drawn
## into a PaletteMesher, so a prop costs no draw call of its own: the mound
## builder adds it to the room mesh, and HoleBuilder makes one palette mesh
## per prop that merge_static folds into the hole's palette surface.
##
## Frames: the skull's +y is the crown, +z the face. The skeleton lies along
## +x (head end) facing up, its sides along z, with the viewer on -z. The
## niche stands on the floor: x along the wall, +z into the wall, the room on
## -z, origin at the middle of its footprint.

const NICHE_SIZE := Vector3(1.94, 1.8, 0.62)   # footprint and height (collision)
const NICHE_OPEN := Vector2(1.7, 0.54)         # the slot the skeleton lies in
const NICHE_SILL := 0.64                       # slot floor above the ground
const _Z0 := -0.055                             # wall line relative to the footprint middle


# ============================================================ shapes

## A faceted ellipsoid: `rings` bands from crown to foot, `sides` round.
## `thetas` / `phis` (radians, crown to foot / round from +x towards +z)
## replace the even spacing where given; `warp` moves each point (frame space);
## `cut` (point -> bool, before the warp) leaves out every face with a corner cut.
static func ellipsoid(pm: PaletteMesher, xf: Transform3D, c: Vector3, r: Vector3, key: String, tone := 1,
		rings := 4, sides := 8, thetas: Array = [], phis: Array = [], warp := Callable(), inward := false,
		cut := Callable()) -> void:
	if thetas.is_empty():
		for i in rings + 1:
			thetas.append(PI * i / rings)
	if phis.is_empty():
		for s in sides:
			phis.append(TAU * s / sides)
	rings = thetas.size() - 1
	sides = phis.size()
	var grid := []
	var gone := []
	for th in thetas:
		var row := []
		var grow := []
		for ph in phis:
			var q := c + Vector3(sin(th) * cos(ph) * r.x, cos(th) * r.y, sin(th) * sin(ph) * r.z)
			grow.append(cut.is_valid() and cut.call(q))
			row.append(warp.call(q) if warp.is_valid() else q)
		grid.append(row)
		gone.append(grow)
	for i in rings:
		for s in sides:
			var a: Vector3 = grid[i][s]
			var b: Vector3 = grid[i][(s + 1) % sides]
			var cc: Vector3 = grid[i + 1][(s + 1) % sides]
			var d: Vector3 = grid[i + 1][s]
			if int(gone[i][s]) + int(gone[i][(s + 1) % sides]) + int(gone[i + 1][(s + 1) % sides]) + int(gone[i + 1][s]) >= 1:
				continue
			var pts := [a, b, cc, d]
			if i == 0:
				pts = [a, cc, d]
			elif i == rings - 1:
				pts = [a, b, cc]
			_face(pm, xf, pts, c, key, tone, inward)


## A tube through `pts` (radius per point, one key or a key per segment),
## flat faces, capped ends.
static func tube(pm: PaletteMesher, xf: Transform3D, pts: Array, radii: Array, keys, sides := 5, tone := 1, caps := true) -> void:
	var n := pts.size()
	if n < 2:
		return
	var rings := []
	var t0: Vector3 = ((pts[1] as Vector3) - (pts[0] as Vector3)).normalized()
	var nrm := t0.cross(Vector3.UP)
	if nrm.length() < 0.1:
		nrm = t0.cross(Vector3.RIGHT)
	nrm = nrm.normalized()
	for i in n:
		var t: Vector3 = ((pts[mini(i + 1, n - 1)] as Vector3) - (pts[maxi(i - 1, 0)] as Vector3)).normalized()
		nrm = (nrm - t * nrm.dot(t)).normalized()
		var bn := t.cross(nrm)
		var ring := []
		var rad: float = radii[i] if i < radii.size() else radii[radii.size() - 1]
		for s in sides:
			var a := TAU * s / sides
			ring.append((pts[i] as Vector3) + (nrm * cos(a) + bn * sin(a)) * rad)
		rings.append(ring)
	for i in n - 1:
		var key: String = keys if keys is String else (keys as Array)[i % (keys as Array).size()]
		var mid := ((pts[i] as Vector3) + (pts[i + 1] as Vector3)) / 2.0
		for s in sides:
			_face(pm, xf, [rings[i][s], rings[i][(s + 1) % sides], rings[i + 1][(s + 1) % sides], rings[i + 1][s]], mid, key, tone)
	if caps:
		for e in [[0, -1], [n - 1, 1]]:
			var ring: Array = rings[e[0]]
			if (ring[0] as Vector3).distance_to(pts[e[0]]) < 0.0005:
				continue
			var key: String = keys if keys is String else (keys as Array)[0 if e[0] == 0 else (n - 2) % (keys as Array).size()]
			var inner: Vector3 = (pts[e[0]] as Vector3) - ((pts[mini(e[0] + 1, n - 1)] as Vector3) - (pts[maxi(e[0] - 1, 0)] as Vector3)).normalized() * float(e[1]) * 0.01
			for s in sides:
				_face(pm, xf, [pts[e[0]], ring[s], ring[(s + 1) % sides]], inner, key, maxi(tone - 1, 0))


## A box between two corners in `xf`'s frame.
static func block(pm: PaletteMesher, xf: Transform3D, lo: Vector3, hi: Vector3, key: String, tone := 1, skip: Array = []) -> void:
	pm.box(xf * Transform3D(Basis.IDENTITY, (lo + hi) / 2.0), (hi - lo).abs(), key, tone, skip)


## Angles from `lo` to `hi` (both kept): `coarse` steps, `fine` ones in [flo, fhi].
static func _dense(lo: float, hi: float, coarse: float, fine: float, flo: float, fhi: float) -> Array:
	var out := [lo]
	var a := lo
	while a < hi - 1e-5:
		a = minf(a + (fine if a >= flo - 1e-5 and a < fhi - 1e-5 else coarse), hi)
		if a > flo and out[out.size() - 1] < flo - 1e-5:
			a = flo   # land on the fine band's start
		out.append(a)
	return out


## One flat face, its normal pointing away from `inside` (in xf's frame).
static func _face(pm: PaletteMesher, xf: Transform3D, pts: Array, inside: Vector3, key: String, tone: int, flip := false) -> void:
	var a: Vector3 = pts[0]
	var nn := ((pts[2] as Vector3) - a).cross((pts[1] as Vector3) - a)
	if nn.length_squared() < 1e-14:
		if pts.size() == 4:
			nn = ((pts[3] as Vector3) - a).cross((pts[2] as Vector3) - a)
		if nn.length_squared() < 1e-14:
			return
	nn = nn.normalized()
	var mid := Vector3.ZERO
	for p in pts:
		mid += p
	mid /= pts.size()
	if (nn.dot(mid - inside) < 0.0) != flip:
		nn = -nn
	var w := []
	for p in pts:
		w.append(xf * (p as Vector3))
	pm.face(w, (xf.basis * nn).normalized(), key, tone)


## A flat patch lying on a convex surface, nudged out along `n` (sockets, nose).
static func _decal(pm: PaletteMesher, xf: Transform3D, centre: Vector3, rim: Array, n: Vector3, key: String, tone := 3) -> void:
	for i in rim.size():
		var w := [xf * centre, xf * (rim[i] as Vector3), xf * (rim[(i + 1) % rim.size()] as Vector3)]
		pm.face(w, (xf.basis * n).normalized(), key, tone)


# ============================================================ bones

## A long bone from `a` to `b`: a waisted shaft and two knobs at each end.
static func long_bone(pm: PaletteMesher, xf: Transform3D, a: Vector3, b: Vector3, r: float, knobs := true, key := "bone") -> void:
	var d := b - a
	tube(pm, xf, [a, a + d * 0.12, a + d * 0.5, a + d * 0.88, b], [r * 1.45, r * 1.05, r * 0.85, r * 1.05, r * 1.45], key, 5, 0)
	if not knobs:
		return
	var side := d.cross(Vector3.UP)
	if side.length() < 0.001:
		side = d.cross(Vector3.RIGHT)
	side = side.normalized() * r * 0.75
	for e in [a, b]:
		for sg in [-1.0, 1.0]:
			ellipsoid(pm, xf, (e as Vector3) + side * sg, Vector3.ONE * r * 1.15, key, 0, 3, 5)


## A loose bone lying on the floor at `xf` (along x), `len` long.
static func floor_bone(pm: PaletteMesher, xf: Transform3D, len: float) -> void:
	var r := len * 0.065
	long_bone(pm, xf, Vector3(-len / 2.0, r * 1.5, 0), Vector3(len / 2.0, r * 1.5, 0), r)


## A heap of bones and a skull or two on the floor, about `size` across.
static func bone_pile(pm: PaletteMesher, xf: Transform3D, size := 0.5, skulls := 1) -> void:
	var rng := pm.rng
	var n := 4 + int(size * 6.0)
	for i in n:
		var a := rng.randf_range(0, TAU)
		var q := Vector3(rng.randf_range(-0.5, 0.5) * size, 0, rng.randf_range(-0.5, 0.5) * size)
		var lift := 0.0 if i < n / 2 else 0.025   # the later ones lie across the first
		var bx := Transform3D(Basis(Vector3.UP, a) * Basis(Vector3.BACK, rng.randf_range(-0.08, 0.08)), q + Vector3(0, lift, 0))
		floor_bone(pm, xf * bx, rng.randf_range(0.5, 0.85) * size)
	for i in skulls:
		var q := Vector3(rng.randf_range(-0.2, 0.2) * size, 0, rng.randf_range(-0.2, 0.2) * size)
		floor_skull(pm, xf * Transform3D(Basis(Vector3.UP, rng.randf_range(-1.2, 1.2) + (PI if i % 2 else 0.0)), q), size * 0.36)


## A skull resting on the floor at `xf` (looking along -z, slightly tipped),
## about `s` metres wide... scale 1 is a 0.19 m skull.
static func floor_skull(pm: PaletteMesher, xf: Transform3D, s := 0.19, jaw := true) -> void:
	var k := s / 0.19
	var b := Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(-12)) * Basis(Vector3.BACK, deg_to_rad(8))
	skull(pm, xf * Transform3D(b.scaled(Vector3.ONE * k), Vector3(0, 0.115 * k, 0)), jaw)


## The skull (scale 1: about 0.19 m wide, 0.24 m tall with its jaw).
## `open` drops the jaw (m) for a snore.
static func skull(pm: PaletteMesher, xf: Transform3D, jaw := true, open := 0.0) -> void:
	var cran_c := Vector3(0, 0.03, -0.015)
	var cran_r := Vector3(0.095, 0.092, 0.112)
	var face_c := Vector3(0, -0.034, 0.03)
	var face_r := Vector3(0.078, 0.056, 0.074)
	# Front of the skull at (x, y): the forward-most of the two shells.
	var front := func(x: float, y: float) -> float:
		var z := -1.0
		for e in [[cran_c, cran_r], [face_c, face_r]]:
			var c: Vector3 = e[0]
			var r: Vector3 = e[1]
			var q := 1.0 - pow((x - c.x) / r.x, 2) - pow((y - c.y) / r.y, 2)
			if q > 0.0:
				z = maxf(z, c.z + r.z * sqrt(q))
		return z
	var on := func(x: float, y: float, lift := 0.0025) -> Vector3:
		return Vector3(x, y, front.call(x, y) + lift)
	# Eye sockets: real holes into a hollow skull (Casey, 2026-12-12; no
	# shading tricks, no rims). Both shells are drawn finely over the eyes;
	# every point inside a socket is moved out onto the socket's round wall,
	# deeper the nearer the middle it was, so the shells themselves form the
	# tunnel, which opens into a dark hollow inside the head.
	var sockets := [Vector2(-0.039, 0.002), Vector2(0.039, 0.002)]
	var srad := Vector2(0.027, 0.029)
	const DEPTH := 0.07
	var inside := func(q: Vector3) -> bool:
		if q.z <= 0.0:
			return false
		for e: Vector2 in sockets:
			if Vector2((q.x - e.x) / srad.x, (q.y - e.y) / srad.y).length() < 1.0:
				return true
		return false
	var dent := func(q: Vector3, eps: float) -> Vector3:
		if q.z <= 0.0:
			return q
		for e: Vector2 in sockets:
			var v := Vector2((q.x - e.x) / srad.x, (q.y - e.y) / srad.y)
			var d := v.length()
			if d >= 1.0:
				continue
			var dir := v / d if d > 0.0001 else Vector2.RIGHT
			var x := e.x + dir.x * srad.x
			var y := e.y + dir.y * srad.y
			return Vector3(x, y, front.call(x, y) - (1.0 - d) * DEPTH - eps)
		return q
	for e in [[cran_c, cran_r, 0, 0.0], [face_c, face_r, 1, 0.0015]]:
		var c: Vector3 = e[0]
		var r: Vector3 = e[1]
		# Fine bands across the eyes, coarse elsewhere.
		var y_hi := clampf((0.036 - c.y) / r.y, -1.0, 1.0)
		var y_lo := clampf((-0.032 - c.y) / r.y, -1.0, 1.0)
		var thetas := _dense(0.0, PI, PI / 6.0, PI / 28.0, acos(y_hi), acos(y_lo))
		var phis := _dense(0.0, TAU, PI / 6.0, PI / 28.0, PI * 0.22, PI * 0.78)
		phis.pop_back()
		ellipsoid(pm, xf, c, r, "bone", e[2], 0, 0, thetas, phis, dent.bind(e[3]), false, inside)
	# The socket walls: a short round tunnel from the rim into the head.
	for e: Vector2 in sockets:
		var rings := []
		for k in 3:
			var ring := []
			for i in 24:
				var a := TAU * i / 24.0
				var x := e.x + cos(a) * srad.x
				var y := e.y + sin(a) * srad.y
				ring.append(Vector3(x, y, front.call(x, y) - DEPTH * k / 2.0 - 0.0005))
			rings.append(ring)
		for k in 2:
			for i in 24:
				var j := (i + 1) % 24
				var q := [rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]]
				var mid: Vector3 = ((q[0] as Vector3) + (q[2] as Vector3)) / 2.0
				_face(pm, xf, q, Vector3(e.x, e.y, mid.z), "bone", 2, true)
	# The inside of the head, seen through the sockets.
	# A flush collar of skull surface round each hole covers the notches the
	# cut faces leave (it lies on the true surface, just over the facets).
	var mid_c := Vector3(0, -0.01, -0.02)
	for e: Vector2 in sockets:
		var rings := []
		for f in [1.0, 1.25, 1.55]:
			var ring := []
			for i in 24:
				var a := TAU * i / 24.0
				ring.append(on.call(e.x + cos(a) * srad.x * f, e.y + sin(a) * srad.y * f, 0.0009 if f < 1.5 else 0.0002))
			rings.append(ring)
		for k in 2:
			for i in 24:
				var j := (i + 1) % 24
				_face(pm, xf, [rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]], mid_c, "bone", 0)
	var was := pm.dim
	pm.dim = was * 0.5
	ellipsoid(pm, xf, Vector3(0, 0.02, -0.03), Vector3(0.08, 0.075, 0.09), "bone", 3, 6, 12, [], [], Callable(), true)
	pm.dim = was
	# A brow ridge over the sockets (catches the light). No cheekbones (Casey, 2026-12-12).
	for sx in [-1.0, 1.0]:
		tube(pm, xf, [on.call(sx * 0.014, 0.031, 0.001), on.call(sx * 0.04, 0.036, 0.003), on.call(sx * 0.066, 0.022, 0.001)],
				[0.006, 0.0085, 0.006], "bone", 4, 0)
	# The nose: an upside-down heart.
	var nose := [Vector2(0, -0.022), Vector2(0.007, -0.03), Vector2(0.015, -0.05), Vector2(0.008, -0.058), Vector2(0, -0.053),
			Vector2(-0.008, -0.058), Vector2(-0.015, -0.05), Vector2(-0.007, -0.03)]
	var nrim := []
	for q in nose:
		nrim.append(on.call(q.x, q.y))
	_decal(pm, xf, on.call(0.0, -0.043), nrim, Vector3.BACK, "dark", 3)
	# The mouth: a dark band, upper teeth in front of it.
	var mrim := []
	for i in 7:
		var x := -0.05 + i * (0.1 / 6.0)
		mrim.append(on.call(x, -0.068))
	for i in 7:
		var x := 0.05 - i * (0.1 / 6.0)
		mrim.append(on.call(x * 0.9, -0.088 - open * 0.5))
	_decal(pm, xf, on.call(0.0, -0.078), mrim, Vector3.BACK, "dark", 3)
	for i in 7:
		var x := -0.042 + i * 0.014
		var p: Vector3 = on.call(x, -0.071, -0.002)
		var tb := Basis(Vector3.UP, -x * 9.0)
		pm.box(xf * Transform3D(tb, p + Vector3(0, -0.004, 0)), Vector3(0.0115, 0.017 if absf(x) < 0.03 else 0.013, 0.012), "bone", 0)
	if not jaw:
		return
	var jo := Vector3(0, -open, -open * 0.3)
	ellipsoid(pm, xf, Vector3(0, -0.112, 0.042) + jo, Vector3(0.056, 0.02, 0.046), "bone", 1, 3, 8)
	for sx in [-1.0, 1.0]:
		tube(pm, xf, [Vector3(sx * 0.042, -0.11, 0.022) + jo, Vector3(sx * 0.058, -0.1, -0.002) + jo, Vector3(sx * 0.062, -0.065, -0.022) + jo * 0.3],
				[0.015, 0.015, 0.013], "bone", 5, 1)
	for i in 6:
		var x := -0.035 + i * 0.014
		var z: float = front.call(x * 0.9, -0.086) - 0.006
		pm.box(xf * Transform3D(Basis(Vector3.UP, -x * 9.0), Vector3(x, -0.094, z) + jo), Vector3(0.011, 0.012, 0.011), "bone", 0)


## A nightcap on the skull (skull frame): blue and cream bands from a brim
## round the crown, a long cone flopping over towards `droop` (skull frame),
## a pompom at the tip.
static func nightcap(pm: PaletteMesher, xf: Transform3D, droop := Vector3(-1, -0.3, 0), up := Vector3(0, 0.88, -0.47)) -> void:
	var c := Vector3(0, 0.05, -0.03)
	up = up.normalized()
	var side := (droop - up * droop.dot(up)).normalized()
	var back := up.cross(side).normalized()
	# Brim: a fat ring round the crown.
	var ring := []
	var rr := []
	var u := side
	var v := back
	for i in 15:
		var a := TAU * i / 14.0
		ring.append(c + (u * cos(a) + v * sin(a)) * Vector3(1.0, 1.0, 1.0) * 0.1)
		rr.append(0.017)
	tube(pm, xf, ring, rr, "paint_cream", 5, 0, false)
	# The cap: a bent cone along a curve.
	var p0 := c + up * 0.005
	var p1 := c + up * 0.15
	var p2 := c + up * 0.24 + side * 0.08
	var p3 := c + up * 0.2 + side * 0.32 - back * 0.03
	var pts := []
	var radii := []
	var n := 14
	for i in n + 1:
		var t := float(i) / n
		var q := p0.lerp(p1, t).lerp(p1.lerp(p2, t), t).lerp(p1.lerp(p2, t).lerp(p2.lerp(p3, t), t), t)
		pts.append(q)
		radii.append(lerpf(0.1, 0.01, pow(t, 0.7)))
	tube(pm, xf, pts, radii, ["paint_blue", "paint_blue", "paint_cream"], 9, 1, false)
	ellipsoid(pm, xf, p3 + side * 0.015, Vector3.ONE * 0.038, "paint_cream", 0, 4, 7)


## A skeleton asleep on its back (along x, head at +x), hands folded on its
## chest, head on a pillow in a nightcap. About 1.44 m long, 0.3 m high.
static func sleeping_skeleton(pm: PaletteMesher, xf: Transform3D, pillow := true) -> void:
	if pillow:
		# A puffy pillow.
		ellipsoid(pm, xf, Vector3(0.58, 0.035, 0), Vector3(0.15, 0.04, 0.22), "wax", 1, 5, 12)
		ellipsoid(pm, xf, Vector3(0.6, 0.055, 0.0), Vector3(0.1, 0.025, 0.15), "wax", 0, 3, 10)
	# Head: face up, turned a little to the viewer (-z), mouth open a crack.
	var sb := Basis(Vector3(0, 0.5, 0.866), Vector3(1, 0, 0), Vector3(0, 0.866, -0.5))
	var head := xf * Transform3D(sb, Vector3(0.55, 0.165, 0))
	skull(pm, head, true, 0.008)
	# The cap droops towards the viewer and down over the pillow's edge.
	nightcap(pm, head, sb.inverse() * Vector3(0, -0.12, -1.0), Vector3(0, 1, -0.12))
	# Neck and spine.
	for i in 3:
		ellipsoid(pm, xf, Vector3(0.45 - i * 0.03, 0.11 - i * 0.022, 0), Vector3(0.012, 0.016, 0.02), "bone", 1, 3, 6)
	for i in 10:
		var x := 0.38 - i * 0.034
		var big := i >= 6
		ellipsoid(pm, xf, Vector3(x, 0.04, 0), Vector3(0.014, 0.02, 0.026) * (1.3 if big else 1.0), "bone", 1, 3, 6)
		if big:
			pm.box(xf * Transform3D(Basis.IDENTITY, Vector3(x, 0.05, 0)), Vector3(0.012, 0.012, 0.09), "bone", 1)
	# Ribcage: six pairs from the spine round to the breastbone, the last two
	# floating short.
	var widths := [0.095, 0.115, 0.13, 0.135, 0.13, 0.12]
	for i in 6:
		var x := 0.37 - i * 0.038
		var w: float = widths[i]
		var reach := 1.0 if i < 4 else 0.62
		for sz in [-1.0, 1.0]:
			var pts := []
			var radii := []
			for k in 8:
				var t := float(k) / 7.0 * reach
				var a := t * PI * 0.92
				pts.append(Vector3(x - t * 0.06 - (0.012 if i < 4 else 0.0) * t, 0.045 + (1.0 - cos(a)) * 0.075, sz * (0.02 + sin(a) * w)))
				radii.append(0.0085 if k > 0 else 0.011)
			tube(pm, xf, pts, radii, "bone", 4, 0)
	tube(pm, xf, [Vector3(0.39, 0.2, 0), Vector3(0.3, 0.2, 0), Vector3(0.2, 0.19, 0)], [0.016, 0.014, 0.008], "bone", 4, 0)
	# Collarbones, upper arms, forearms up to hands folded on the chest.
	for sz in [-1.0, 1.0]:
		tube(pm, xf, [Vector3(0.4, 0.19, sz * 0.02), Vector3(0.42, 0.16, sz * 0.09), Vector3(0.4, 0.12, sz * 0.165)], [0.01, 0.011, 0.012], "bone", 4, 0)
		ellipsoid(pm, xf, Vector3(0.395, 0.1, sz * 0.172), Vector3.ONE * 0.022, "bone", 0, 3, 6)
		long_bone(pm, xf, Vector3(0.38, 0.09, sz * 0.18), Vector3(0.16, 0.085, sz * 0.2), 0.014)
		var wrist := Vector3(0.26, 0.205, sz * 0.055)
		long_bone(pm, xf, Vector3(0.165, 0.09, sz * 0.19), wrist, 0.009)
		long_bone(pm, xf, Vector3(0.16, 0.08, sz * 0.205), wrist + Vector3(-0.01, -0.012, sz * 0.012), 0.007, false)
		ellipsoid(pm, xf, wrist + Vector3(0.012, 0.01, -sz * 0.012), Vector3(0.022, 0.009, 0.02), "bone", 1, 3, 6)
		for f in 4:
			var base := wrist + Vector3(0.0 + f * 0.012, 0.012, -sz * 0.022)
			var tip := base + Vector3(0.006, 0.004, -sz * 0.048)
			tube(pm, xf, [base, base.lerp(tip, 0.5) + Vector3(0, 0.006, 0), tip], [0.0045, 0.004, 0.0035], "bone", 4, 0)
	# Pelvis: two flared wings, the sacrum and the hip sockets.
	ellipsoid(pm, xf, Vector3(0.0, 0.04, 0), Vector3(0.045, 0.024, 0.035), "bone", 1, 3, 6)
	for sz in [-1.0, 1.0]:
		var wing := xf * Transform3D(Basis(Vector3.RIGHT, sz * 0.7), Vector3(0.025, 0.07, sz * 0.072))
		ellipsoid(pm, wing, Vector3.ZERO, Vector3(0.05, 0.011, 0.055), "bone", 0, 3, 8)
		ellipsoid(pm, xf, Vector3(-0.03, 0.055, sz * 0.078), Vector3.ONE * 0.02, "bone", 1, 3, 6)
		tube(pm, xf, [Vector3(-0.025, 0.055, sz * 0.075), Vector3(-0.05, 0.085, sz * 0.04), Vector3(-0.055, 0.09, 0)], [0.012, 0.011, 0.012], "bone", 4, 1)
	# Legs and feet (toes up).
	for sz in [-1.0, 1.0]:
		long_bone(pm, xf, Vector3(-0.03, 0.05, sz * 0.085), Vector3(-0.35, 0.05, sz * 0.1), 0.017)
		ellipsoid(pm, xf, Vector3(-0.355, 0.085, sz * 0.1), Vector3(0.018, 0.012, 0.018), "bone", 0, 3, 6)
		long_bone(pm, xf, Vector3(-0.365, 0.05, sz * 0.098), Vector3(-0.64, 0.045, sz * 0.105), 0.015)
		long_bone(pm, xf, Vector3(-0.37, 0.04, sz * 0.122), Vector3(-0.63, 0.035, sz * 0.128), 0.007, false)
		var heel := Vector3(-0.665, 0.045, sz * 0.11)
		ellipsoid(pm, xf, heel, Vector3(0.024, 0.03, 0.028), "bone", 1, 3, 6)
		ellipsoid(pm, xf, Vector3(-0.674, 0.09, sz * 0.112), Vector3(0.016, 0.034, 0.03), "bone", 0, 3, 6)
		for t in 4:
			var tz: float = sz * (0.112 + (t - 1.5) * 0.015)
			var base := Vector3(-0.676, 0.112, tz)
			var tip := Vector3(-0.684, 0.148, tz + sz * (t - 1.5) * 0.004 + sz * 0.006)
			tube(pm, xf, [base, tip], [0.0075, 0.0065], "bone", 4, 0)
			ellipsoid(pm, xf, tip, Vector3.ONE * 0.008, "bone", 0, 2, 5)


## The crypt wall niche (see the frame at the top): dressed stone courses, a
## projecting sill, a lintel with a little rune plaque, a dark recess with
## rounded top corners, and the skeleton asleep in it. `candle` adds a stub
## at its feet, `glow` a soft halo round the candle (the
## glow surface: a second, transparent draw).
static func wall_niche(pm: PaletteMesher, xf: Transform3D, candle := true, glow := false) -> void:
	var rng := pm.rng
	var f := xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, -_Z0))   # wall line frame
	var hx := NICHE_SIZE.x / 2.0
	var ox := NICHE_OPEN.x / 2.0
	var y0 := NICHE_SILL
	var y1 := NICHE_SILL + NICHE_OPEN.y
	var zf := -0.3     # front face
	var zb := 0.25     # back of the stonework
	var zr := 0.2      # back of the recess
	# Plinth, two courses below the slot, sill.
	block(pm, f, Vector3(-hx - 0.02, 0, zf - 0.06), Vector3(hx + 0.02, 0.16, zb), "stone", 2, ["-y"])
	var course := func(ya: float, yb: float, xa: float, xb: float, skip: Array) -> void:
		var x := xa
		while x < xb - 0.01:
			var w := minf(rng.randf_range(0.35, 0.7), xb - x)
			if xb - (x + w) < 0.18:
				w = xb - x
			var inset := rng.randf_range(-0.012, 0.012)
			block(pm, f, Vector3(x + 0.006, ya + 0.006, zf + inset), Vector3(x + w - 0.006, yb - 0.006, zb), "stone", rng.randi_range(0, 2), skip)
			x += w
	# Mortar behind the blocks (shows in the joints).
	block(pm, f, Vector3(-hx, 0.16, zf + 0.012), Vector3(hx, y0, zb), "stone", 3, ["-y", "+y"])
	course.call(0.16, 0.4, -hx, hx, ["-y"])
	course.call(0.4, y0 - 0.02, -hx, hx, ["-y"])
	block(pm, f, Vector3(-ox - 0.06, y0 - 0.04, zf - 0.07), Vector3(ox + 0.06, y0, zr), "flag", 0, ["-y"])
	# Piers either side of the slot.
	for sx in [-1.0, 1.0]:
		var xa: float = -hx if sx < 0 else ox
		var xb: float = -ox if sx < 0 else hx
		block(pm, f, Vector3(xa, y0, zf + 0.012), Vector3(xb, y1, zb), "stone", 3, ["-y", "+y"])
		var ym := y0 + rng.randf_range(0.22, 0.32)
		for seg in [[y0, ym], [ym, y1]]:
			block(pm, f, Vector3(xa + 0.006, seg[0] + 0.006, zf + rng.randf_range(-0.01, 0.01)), Vector3(xb - 0.006, seg[1] - 0.006, zb), "stone", rng.randi_range(0, 2),
					["-y", "+x" if sx < 0 else "-x"])
	# Lintel and a rune plaque, a course above, a cornice.
	block(pm, f, Vector3(-hx, y1, zf - 0.02), Vector3(hx, y1 + 0.24, zb), "stone", 1)
	block(pm, f, Vector3(-0.3, y1 + 0.05, zf - 0.035), Vector3(0.3, y1 + 0.19, zf - 0.01), "flag", 0, ["+z"])
	for i in 5:
		var x := -0.22 + i * 0.11
		pm.box(f * Transform3D(Basis(Vector3.BACK, rng.randf_range(-0.5, 0.5)), Vector3(x, y1 + 0.12, zf - 0.037)), Vector3(0.012, 0.075, 0.004), "dark", 3)
		pm.box(f * Transform3D(Basis(Vector3.BACK, rng.randf_range(0.6, 1.0) * (1 if i % 2 else -1)), Vector3(x + 0.015, y1 + 0.12, zf - 0.037)), Vector3(0.01, 0.04, 0.004), "dark", 3)
	var top := y1 + 0.24
	block(pm, f, Vector3(-hx, top, zf + 0.012), Vector3(hx, NICHE_SIZE.y - 0.1, zb), "stone", 3, ["-y", "+y"])
	course.call(top, NICHE_SIZE.y - 0.1, -hx, hx, ["-y"])
	block(pm, f, Vector3(-hx - 0.04, NICHE_SIZE.y - 0.1, zf - 0.08), Vector3(hx + 0.04, NICHE_SIZE.y, zb), "flag", 1)
	# The recess, darker inside.
	pm.dim = 0.55
	pm.face([f * Vector3(-ox, y0, zr), f * Vector3(ox, y0, zr), f * Vector3(ox, y1, zr), f * Vector3(-ox, y1, zr)], (f.basis * Vector3.FORWARD).normalized(), "stone", 3)
	pm.dim = 0.75
	for sx in [-1.0, 1.0]:
		var x: float = sx * ox
		pm.face([f * Vector3(x, y0, zf), f * Vector3(x, y0, zr), f * Vector3(x, y1, zr), f * Vector3(x, y1, zf)], (f.basis * Vector3(-sx, 0, 0)).normalized(), "stone", 2)
	pm.face([f * Vector3(-ox, y1, zf), f * Vector3(ox, y1, zf), f * Vector3(ox, y1, zr), f * Vector3(-ox, y1, zr)], (f.basis * Vector3.DOWN).normalized(), "stone", 3)
	# Rounded top corners: a wedge in each.
	for sx in [-1.0, 1.0]:
		var xo: float = sx * ox
		var xi: float = sx * (ox - 0.13)
		var yl := y1 - 0.13
		pm.dim = 1.0
		pm.face([f * Vector3(xo, y1, zf - 0.001), f * Vector3(xi, y1, zf - 0.001), f * Vector3(xo, yl, zf - 0.001)], (f.basis * Vector3.FORWARD).normalized(), "stone", 1)
		pm.dim = 0.7
		pm.face([f * Vector3(xi, y1, zf), f * Vector3(xo, yl, zf), f * Vector3(xo, yl, zr), f * Vector3(xi, y1, zr)],
				(f.basis * Vector3(-sx, -1, 0)).normalized(), "stone", 2)
	pm.dim = 0.92
	# Shifted towards the feet so the nightcap stays inside the slot (Casey).
	sleeping_skeleton(pm, f * Transform3D(Basis.IDENTITY, Vector3(-0.07, y0, -0.04)))
	pm.dim = 1.0
	if candle:
		var cp := f * Vector3(-ox + 0.07, y0, zf + 0.07)
		pm.lathe(Transform3D(f.basis, cp), [Vector2(0.03, 0.0), Vector2(0.026, 0.05), Vector2(0.024, 0.065), Vector2(0.0, 0.07)], "wax", 6)
		pm.lathe(Transform3D(f.basis, cp), [Vector2(0.05, 0.0), Vector2(0.05, 0.008), Vector2(0.0, 0.01)], "wax", 6)
		pm.flame(cp + f.basis * Vector3(0, 0.07, 0), 0.07, 0.035, 0.45 if glow else 0.0)
