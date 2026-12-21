class_name TileKit
extends RefCounted
## The tile kit's stonework: Blender pieces (tools/blender/tile_kit.py, the
## palette low-poly look) laid along rails, arcs, posts and floor edges in
## place of the grey-box boxes, for themes with `tile_kit` on. Looks only:
## HoleBuilder makes the same collision shapes either way.
##
## Every piece uses the shared palette material, so merge_static folds a whole
## hole's stonework into one mesh. The pieces keep the painted-atlas UV2, so
## a painted look later is a material swap (`material`).

const RAILS := ["tile_rail_a", "tile_rail_b", "tile_rail_c", "tile_rail_d"]
const SHORTS := ["tile_short_a", "tile_short_b"]
const BASES := ["tile_base_a", "tile_base_b", "tile_base_c"]
const POSTS := ["tile_post_b", "tile_post_b", "tile_post_a"]   # one in three is banded
const STAKES := ["tile_stake_a", "tile_stake_b"]
## Modelled lengths (m); a run is cut into whole pieces, stretched to fit.
const RAIL_LENGTH := 0.65
const SHORT_LENGTH := 0.25
const BASE_HEIGHT := 0.3
const ARC_LENGTH := 0.25       # stones on an arc: short, so they hug the curve
const MORTAR_INSET := 0.015     # the dark bed seen between two stones


static func material() -> Material:
	return load(PaletteMesher.MAT_PATH)


## Collects pieces into one palette surface.
class Bag:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var col := PackedColorArray()

	## A model with every point put through `place` (Vector3 -> Vector3), its
	## flat normals worked out again. `turned` turns it half round first.
	func add(model: String, place: Callable, turned := false) -> void:
		var a := PaletteModels.arrays(model)
		if a.is_empty():
			return
		var flip := Vector3(-1, 1, -1) if turned else Vector3.ONE
		var idx: PackedInt32Array = a.idx
		for t in range(0, idx.size(), 3):
			var p: Array[Vector3] = []
			for k in 3:
				p.append(place.call((a.pos[idx[t + k]] as Vector3) * flip))
			# Front faces wind clockwise.
			var n := (p[2] - p[0]).cross(p[1] - p[0])
			if n.length_squared() < 1e-14:
				continue   # squeezed flat at the end of a course
			n = n.normalized()
			for k in 3:
				pos.append(p[k])
				nrm.append(n)
				uv.append(a.uv[idx[t + k]])
				uv2.append(a.uv2[idx[t + k]] if not a.uv2.is_empty() else Vector2.ZERO)
				col.append(a.col[idx[t + k]] if not a.col.is_empty() else Color.WHITE)

	## As `add` for a plain move, turn or stretch, in packed-array maths: a hole
	## has a few hundred stones, and a call per point was most of the build.
	func add_at(model: String, xf: Transform3D, turned := false) -> void:
		var a := TileKit._unrolled(model)
		if a.is_empty():
			return
		if turned:
			xf = xf * Transform3D(Basis(Vector3(-1, 0, 0), Vector3.UP, Vector3(0, 0, -1)), Vector3.ZERO)
		pos.append_array(xf * (a[0] as PackedVector3Array))
		# Stretched faces lean the other way (the vertex format evens the length out).
		nrm.append_array(Transform3D(xf.basis.inverse().transposed(), Vector3.ZERO) * (a[1] as PackedVector3Array))
		uv.append_array(a[2])
		uv2.append_array(a[3])
		col.append_array(a[4])

	## A plain face in one swatch, facing `toward`.
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, toward: Vector3, key: String, tone: int, shade := 1.0) -> void:
		var pts := [a, b, c, a, c, d]
		var n := (c - a).cross(b - a).normalized()
		if n.dot(toward) < 0.0:
			pts = [a, c, b, a, d, c]
			n = -n
		var at := Vector2((PaletteMesher.KEYS.find(key) + 0.5) / 32.0, (tone + 0.5) / 4.0)
		for p in pts:
			pos.append(p)
			nrm.append(n)
			uv.append(at)
			uv2.append(Vector2.ZERO)
			col.append(Color(shade, shade, shade))

	## The pieces as one mesh. Stonework casts no shadow itself: `add_shadow`
	## boxes do it for a tenth of the triangles in every shadow pass.
	func node(name: String) -> MeshInstance3D:
		if pos.is_empty():
			return null
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pos
		arrays[Mesh.ARRAY_NORMAL] = nrm
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
		arrays[Mesh.ARRAY_COLOR] = col
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		m.set_meta(HoleBuilder.ARRAYS_META, [arrays])
		var mi := MeshInstance3D.new()
		mi.name = name
		mi.mesh = m
		mi.material_override = TileKit.material()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return mi


## The shadow of a stone run: a plain box just inside it, seen only by lights.
static func shadow_box(size: Vector3, xf: Transform3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "StoneShadow"
	var bm := BoxMesh.new()
	bm.size = size - Vector3.ONE * 0.02
	mi.mesh = bm
	mi.transform = xf
	mi.material_override = material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	return mi


static var _flat := {}
static var _flat_lock := Mutex.new()

## A model as [points, normals, uv, uv2, colours], three to a triangle.
static func _unrolled(model: String) -> Array:
	_flat_lock.lock()
	var hit: Array = _flat.get(model, [])
	_flat_lock.unlock()
	if not hit.is_empty():
		return hit
	var bag := Bag.new()
	bag.add(model, func(p: Vector3) -> Vector3: return p)
	if bag.pos.is_empty():
		return []
	hit = [bag.pos, bag.nrm, bag.uv, bag.uv2, bag.col]
	_flat_lock.lock()
	_flat[model] = hit
	_flat_lock.unlock()
	return hit


static func _seed(p: Vector3, i := 0) -> int:
	return absi(hash(Vector4i(roundi(p.x * 20), roundi(p.y * 20), roundi(p.z * 20), i)))


## A straight rail: `frame` is its middle at floor height (x along, y up, z
## across), as long and thick as its collision box. `lift` raises the top
## (rails beside a shaped floor stand from its lowest to its highest point).
static func rail(frame: Transform3D, length: float, thickness: float, lift := 0.0) -> MeshInstance3D:
	var bag := Bag.new()
	var short := length < RAIL_LENGTH * 0.7
	var piece := SHORT_LENGTH if short else RAIL_LENGTH
	var names: Array = SHORTS if short else RAILS
	var n := maxi(1, roundi(length / piece))
	var sx := length / n / piece
	var sz := thickness / HoleBuilder.WALL_THICKNESS
	var last := -1
	for i in n:
		var s := _seed(frame.origin, i)
		var pick := s % names.size()
		if pick == last:
			pick = (pick + 1) % names.size()   # never the same stone twice running
		last = pick
		var cx := -length / 2 + length * (i + 0.5) / n
		var turned := (s / 7) % 2 == 1
		if lift < 0.001:
			bag.add_at(names[pick], frame * Transform3D(Basis.from_scale(Vector3(sx, 1, sz)), Vector3(cx, 0, 0)), turned)
		else:
			bag.add(names[pick], func(p: Vector3) -> Vector3:
				return frame * Vector3(cx + p.x * sx, p.y + (lift if p.y > 0.05 else 0.0), p.z * sz), turned)
	# The bed: dark, a little inside the stones on every side.
	var hx := length / 2 - MORTAR_INSET
	var hz := thickness / 2 - MORTAR_INSET
	var y1 := 0.1 + lift
	for side in [-1.0, 1.0]:
		bag.quad(frame * Vector3(-hx, -0.05, side * hz), frame * Vector3(hx, -0.05, side * hz), frame * Vector3(hx, y1, side * hz), frame * Vector3(-hx, y1, side * hz),
				frame.basis.z * side, "stone", 3, 0.5)
	bag.quad(frame * Vector3(-hx, y1, -hz), frame * Vector3(hx, y1, -hz), frame * Vector3(hx, y1, hz), frame * Vector3(-hx, y1, hz), frame.basis.y, "stone", 3, 0.5)
	return bag.node("RailStones")


## A rail bent round `centre` (hole metres) from angle a0 to a1, its middle
## at `radius`, on a level floor.
static func arc_rail(centre: Vector2, radius: float, a0: float, a1: float, floor_y: float) -> MeshInstance3D:
	var bag := Bag.new()
	var n := maxi(2, roundi(absf(a1 - a0) * radius / ARC_LENGTH))
	var step := (a1 - a0) / n
	# Points between a stone's ends lie on its chord; half the bulge out, so
	# the face is as far before the true arc as behind it.
	var bulge := radius * (1.0 - cos(step / 2.0)) / 2.0
	var dir := signf(a1 - a0)
	for i in n:
		var mid := a0 + step * (i + 0.5)
		var s := _seed(Vector3(centre.x, floor_y, centre.y), i)
		bag.add(SHORTS[i % 2], func(p: Vector3) -> Vector3:
			var a := mid + step * p.x / SHORT_LENGTH
			var r := radius + bulge - p.z * dir
			return Vector3(centre.x + cos(a) * r, floor_y + p.y, centre.y + sin(a) * r), s % 2 == 1)
	var h := HoleBuilder.WALL_THICKNESS / 2 - MORTAR_INSET
	for i in n:
		var p := Vector3(cos(a0 + step * i), 0, sin(a0 + step * i))
		var q := Vector3(cos(a0 + step * (i + 1)), 0, sin(a0 + step * (i + 1)))
		var c := Vector3(centre.x, floor_y, centre.y)
		var up := Vector3.UP * 0.1
		var dn := Vector3.DOWN * 0.05
		for side in [-1.0, 1.0]:
			var r: float = radius + bulge + side * h
			bag.quad(c + p * r + dn, c + q * r + dn, c + q * r + up, c + p * r + up, (p + q) * side, "stone", 3, 0.5)
		bag.quad(c + p * (radius - h) + up, c + q * (radius - h) + up, c + q * (radius + h) + up, c + p * (radius + h) + up, Vector3.UP, "stone", 3, 0.5)
	return bag.node("RailStones")


static func post(at: Vector3) -> MeshInstance3D:
	var bag := Bag.new()
	var s := _seed(at)
	var turn := Transform3D(Basis(Vector3.UP, (s % 4) * PI / 2), at)
	bag.add_at(POSTS[(s / 5) % POSTS.size()], turn)
	return bag.node("PostStone")


## Foundation stones on the outside of a floor edge from a to b (floor
## points), down to `bottom`: courses about 30 cm high whose lines run from
## level at the foot to the floor's own slope at the top.
static func base(a: Vector3, b: Vector3, outward: Vector3, bottom: float) -> MeshInstance3D:
	var bag := Bag.new()
	_base_run(bag, a, b, outward, bottom, RAIL_LENGTH)
	return bag.node("BaseStones")


static func arc_base(centre: Vector2, radius: float, a0: float, a1: float, floor_y: float, bottom: float) -> MeshInstance3D:
	var bag := Bag.new()
	var n := maxi(3, roundi(absf(a1 - a0) * radius / 0.45))
	for i in n:
		var u := a0 + (a1 - a0) * i / n
		var v := a0 + (a1 - a0) * (i + 1) / n
		var p := Vector3(centre.x + cos(u) * radius, floor_y, centre.y + sin(u) * radius)
		var q := Vector3(centre.x + cos(v) * radius, floor_y, centre.y + sin(v) * radius)
		_base_run(bag, p, q, Vector3(cos((u + v) / 2), 0, sin((u + v) / 2)), bottom, 0.45)
	return bag.node("BaseStones")


static func _base_run(bag: Bag, a: Vector3, b: Vector3, outward: Vector3, bottom: float, piece: float) -> void:
	# Stones run left to right as seen from outside, so they face out.
	if (b - a).cross(Vector3.UP).dot(outward) < 0.0:
		var t := a
		a = b
		b = t
	var flat := Vector3(b.x - a.x, 0, b.z - a.z)
	var n := maxi(1, roundi(flat.length() / piece))
	var ta := a.y
	var tb := b.y
	var courses := maxi(1, roundi((maxf(ta, tb) - bottom) / BASE_HEIGHT))
	for c in courses:
		# Every other course starts half a stone in, so the joints don't line up.
		var shift := 0.5 * (c % 2)
		for i in n + c % 2:
			var s := _seed(a, c * 100 + i)
			var model: String = BASES[(s + c) % BASES.size()]
			if absf(ta - tb) < 0.001 and (shift == 0.0 or (i > 0 and i < n)):
				var high := (ta - bottom) / courses
				bag.add_at(model, Transform3D(Basis(flat / (n * RAIL_LENGTH), Vector3.UP * high / BASE_HEIGHT, outward),
						Vector3(a.x, bottom + high * c, a.z) + flat * (i + 0.5 - shift) / n))
				continue
			bag.add(model, func(p: Vector3) -> Vector3:
				var u := clampf((i + 0.5 - shift + p.x / RAIL_LENGTH) / n, 0.0, 1.0)
				var v := (c + p.y / BASE_HEIGHT) / courses
				return Vector3(a.x, 0, a.z) + flat * u + outward * p.z + Vector3.UP * lerpf(bottom, lerpf(ta, tb, u), v))


## A spike pit: red curb stones flush with the felt (as the old rim) and a
## bed of sharpened stakes. `at` turns pit-local points into the hole's.
static func pit(rect: Rect2, at: Callable) -> MeshInstance3D:
	var bag := Bag.new()
	var up: Vector3 = at.call(Vector3.UP) - at.call(Vector3.ZERO)
	# The curb: mitred slabs, 4 cm wide and 4 mm high, each run in three.
	var c := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	var mid := rect.get_center()
	for i in 4:
		var p: Vector2 = c[i]
		var q: Vector2 = c[(i + 1) % 4]
		var po := p + (p - mid).sign() * 0.045
		var qo := q + (q - mid).sign() * 0.045
		for k in 3:
			var u := k / 3.0 + (0.006 if k > 0 else 0.0)
			var v := (k + 1) / 3.0 - (0.006 if k < 2 else 0.0)
			var pts: Array[Vector3] = []
			var pi_ := p - (p - mid).sign() * 0.025   # its lip hangs over the pit's lining
			var qi := q - (q - mid).sign() * 0.025
			for w: Vector2 in [pi_.lerp(qi, u), pi_.lerp(qi, v), po.lerp(qo, v), po.lerp(qo, u)]:
				pts.append(at.call(Vector3(w.x, 0.004, w.y)))
			bag.quad(pts[0], pts[1], pts[2], pts[3], up, "paint_red", 0 if (i + k) % 2 else 1)
			bag.quad(pts[0], pts[1], pts[1] - up * 0.035, pts[0] - up * 0.035, (at.call(Vector3(mid.x, 0, mid.y)) as Vector3) - pts[0], "paint_red", 2)
		var pa: Vector3 = at.call(Vector3(p.x, 0, p.y))
		var pb: Vector3 = at.call(Vector3(q.x, 0, q.y))
		var inward: Vector3 = (at.call(Vector3(mid.x, 0, mid.y)) as Vector3) - (pa + pb) / 2
		_base_run(bag, pa, pb, inward.normalized(), pa.y - 0.5, RAIL_LENGTH)
	# The bed and its stakes.
	var bed := func(x: float, z: float) -> Vector3: return at.call(Vector3(x, -0.5, z))
	bag.quad(bed.call(rect.position.x, rect.position.y), bed.call(rect.end.x, rect.position.y), bed.call(rect.end.x, rect.end.y), bed.call(rect.position.x, rect.end.y), up, "earth", 3, 0.7)
	var nx := maxi(1, roundi(rect.size.x / 0.2))
	var nz := maxi(1, roundi(rect.size.y / 0.2))
	for ix in nx:
		for iz in nz:
			var jitter := Vector3(((ix * 7 + iz * 3) % 5 - 2) * 0.012, 0, ((ix * 3 + iz * 5) % 5 - 2) * 0.012)
			var o := Vector3(rect.position.x + (ix + 0.5) * rect.size.x / nx, -0.5, rect.position.y + (iz + 0.5) * rect.size.y / nz) + jitter
			var spin := Basis(Vector3.UP, float((ix * 5 + iz * 11) % 7))
			var tall := 0.85 + 0.1 * ((ix * 3 + iz) % 4)
			bag.add(STAKES[(ix + iz) % 2], func(p: Vector3) -> Vector3: return at.call(o + spin * Vector3(p.x, p.y * tall, p.z)))
	return bag.node("PitStakes")


static func tee(at: Vector3) -> MeshInstance3D:
	var bag := Bag.new()
	bag.add_at("tile_tee", Transform3D(Basis.IDENTITY, at))
	return bag.node("TeePlate")
