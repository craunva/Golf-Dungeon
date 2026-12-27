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
## Ship's timber: long plain beams, a strap, a lashing or a joint here and there.
const SHIP_RAILS := ["tile_rail_a", "tile_rail_a", "tile_rail_b", "tile_rail_a", "tile_rail_c", "tile_rail_a", "tile_rail_a", "tile_rail_d", "tile_rail_a"]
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


static var _theme_material: Material = null
## The theme's own set of pieces ("ship_": tools/blender/ship_kit.py; "soot_":
## the forge's two sooty stones, tile_kit.py), "" for the stonework.
static var _set := ""
static var _swaps := {}
static var _molten := false
## Foundation stones stand this far back under the floor (m), where scenery
## of the same stone stands round it (the great forge hall).
static var _base_in := 0.0


## The material the next pieces are made in: the theme's (HoleBuilder.build
## and MovingPart.create call it first).
static func use(theme: HoleTheme) -> void:
	_theme_material = theme.kit_material()
	_set = theme.kit_set
	_molten = theme.palette.has("molten")
	_base_in = float(theme.palette.get("base_in", 0.0))


## The piece laid for `model`: the theme's own set's when it has one.
static func piece(model: String) -> String:
	if _set == "" or not model.begins_with("tile_"):
		return model
	var key := _set + model.trim_prefix("tile_")
	if not _swaps.has(key):
		_swaps[key] = key if PaletteModels.has(key) else model
	return _swaps[key]


static func material() -> Material:
	return _theme_material if _theme_material else load(PaletteMesher.MAT_PATH)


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
		var a := PaletteModels.arrays(TileKit.piece(model))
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
		var a := TileKit._unrolled(TileKit.piece(model))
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
	## boxes do it for a tenth of the triangles in every shadow pass. Small
	## round things and moving parts cast their own (`shadow` on).
	func node(name: String, shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF) -> MeshInstance3D:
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
		mi.set_meta("piece", name)   # (Godot renames the second of a name)
		mi.mesh = m
		mi.material_override = TileKit.material()
		mi.cast_shadow = shadow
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
	var timber := _set == "ship_"
	var names: Array = SHORTS if short else SHIP_RAILS if timber else RAILS
	var n := maxi(1, roundi(length / piece))
	var sx := length / n / piece
	var sz := thickness / HoleBuilder.WALL_THICKNESS
	var last := -1
	for i in n:
		var s := _seed(frame.origin, i)
		var pick := s % names.size()
		if pick == last and not timber:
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


static func post(at: Vector3, along := Basis.IDENTITY) -> MeshInstance3D:
	var bag := Bag.new()
	var s := _seed(at)
	var turn := Transform3D(along * Basis(Vector3.UP, (s % 4) * PI / 2), at)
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
	a -= outward * _base_in
	b -= outward * _base_in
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
	if _molten:
		# The forge's pits: a dull bed of molten metal instead of stakes.
		var hot := func(x: float, z: float) -> Vector3: return at.call(Vector3(x, -0.34, z))
		bag.quad(hot.call(rect.position.x, rect.position.y), hot.call(rect.end.x, rect.position.y), hot.call(rect.end.x, rect.end.y), hot.call(rect.position.x, rect.end.y), up, "ember", 3)
		return bag.node("PitStakes")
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


# --- Free-hand walls and floor edges --------------------------------------------

## A line with a height at every point, read by distance along it.
class Line:
	var pts: PackedVector2Array
	var ys: PackedFloat32Array
	var at := PackedFloat32Array([0.0])
	var total := 0.0
	var _k := 0

	func _init(p: PackedVector2Array, y: PackedFloat32Array, closed := false) -> void:
		pts = p.duplicate()
		ys = y.duplicate()
		if closed:
			pts.append(pts[0])
			ys.append(ys[0])
		for i in range(1, pts.size()):
			total += pts[i].distance_to(pts[i - 1])
			at.append(total)

	func _seek(d: float) -> float:
		while _k > 0 and at[_k] > d:
			_k -= 1
		while _k < pts.size() - 2 and at[_k + 1] < d:
			_k += 1
		return clampf((d - at[_k]) / maxf(at[_k + 1] - at[_k], 1e-6), 0.0, 1.0)

	func point(d: float) -> Vector3:
		var f := _seek(d)
		var p := pts[_k].lerp(pts[_k + 1], f)
		return Vector3(p.x, lerpf(ys[_k], ys[_k + 1], f), p.y)

	## Across the line, to the left of its run (x along, y up, this is z).
	func across(d: float) -> Vector3:
		_seek(d)
		var i := _k
		var t := (pts[i + 1] - pts[i]).normalized()
		# Eased between this span and the next, as the collision outline is.
		var f := clampf((d - at[i]) / maxf(at[i + 1] - at[i], 1e-6), 0.0, 1.0)
		if f > 0.5 and i + 2 < pts.size():
			t = t.lerp((pts[i + 2] - pts[i + 1]).normalized(), f - 0.5)
		elif f < 0.5 and i > 0:
			t = t.lerp((pts[i] - pts[i - 1]).normalized(), 0.5 - f)
		t = t.normalized()
		return Vector3(-t.y, 0, t.x)


## How far the middle of a stone from d0 to d1 may stand off the line.
const PATH_BULGE := 0.004
const PATH_LENGTHS := [0.32, 0.26, 0.2, 0.15, 0.11, 0.08]


## Rail stones along a drawn wall: [the stones, their shadow]. Shorter stones
## where it turns tighter, so their faces keep to the collision outline.
static func path_rail(line: Line, thickness: float, height: float) -> Array[MeshInstance3D]:
	var bag := Bag.new()
	var shade := Bag.new()
	var sz := thickness / HoleBuilder.WALL_THICKNESS
	var lift := height - HoleBuilder.WALL_HEIGHT
	var d := 0.0
	var i := 0
	while d < line.total - 1e-4:
		var left := line.total - d
		var piece := left
		for want: float in PATH_LENGTHS:
			if want > left:
				continue
			piece = want
			var a := line.point(d)
			var b := line.point(d + want)
			var m := line.point(d + want / 2.0)
			var off := Geometry2D.get_closest_point_to_segment(Vector2(m.x, m.z), Vector2(a.x, a.z), Vector2(b.x, b.z)).distance_to(Vector2(m.x, m.z))
			if off < PATH_BULGE:
				break
		if left - piece < 0.06:
			piece = left   # no sliver at the end
		var from := d
		var s := _seed(line.point(d), i)
		bag.add(SHORTS[i % 2], func(p: Vector3) -> Vector3:
			var u := from + piece * (p.x / SHORT_LENGTH + 0.5)
			var y := p.y
			if lift < -0.05:
				y = p.y * height / HoleBuilder.WALL_HEIGHT if p.y > 0.0 else p.y
			elif p.y > 0.05:
				y += lift
			return line.point(u) + line.across(u) * p.z * sz + Vector3.UP * y, s % 2 == 1)
		# The bed between the stones, and the shadow, one flat box a stone.
		var a := line.point(d)
		var b := line.point(d + piece)
		var na := line.across(d + 0.001)
		var nb := line.across(d + piece - 0.001)
		var hz := maxf(thickness / 2 - MORTAR_INSET, thickness * 0.3)
		for what in [[bag, hz, height * 0.66], [shade, thickness / 2 - 0.006, height - 0.01]]:
			var up := Vector3.UP * float(what[2])
			var dn := Vector3.DOWN * 0.05
			for side in [-1.0, 1.0]:
				var w: float = float(what[1]) * side
				(what[0] as Bag).quad(a + na * w + dn, b + nb * w + dn, b + nb * w + up, a + na * w + up, (na + nb) * side, "stone", 3, 0.5)
			var hw: float = what[1]
			(what[0] as Bag).quad(a - na * hw + up, b - nb * hw + up, b + nb * hw + up, a + na * hw + up, Vector3.UP, "stone", 3, 0.5)
		d += piece
		i += 1
	return [bag.node("CurveWall"), shade.node("StoneShadow", GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)]


## Foundation stones round small floor: `edges` are its open sides, [a, b,
## outward] floor points in any order (Sculpt.open_edges).
static func edge_base(edges: Array, bottom: float) -> MeshInstance3D:
	var key := func(p: Vector3) -> Vector3i: return Vector3i((p * 200.0).round())
	var runs := []        # edges turned to run left to right seen from outside
	var starts := {}
	for e in edges:
		var a: Vector3 = e[0]
		var b: Vector3 = e[1]
		var out: Vector3 = e[2]
		runs.append([b, a, out] if (b - a).cross(Vector3.UP).dot(out) < 0.0 else [a, b, out])
	for i in runs.size():
		starts[key.call(runs[i][0])] = i
	var next := {}
	var has_prev := {}
	for i in runs.size():
		var j: int = starts.get(key.call(runs[i][1]), -1)
		if j >= 0 and j != i and (runs[i][2] as Vector3).dot(runs[j][2]) > 0.8:
			next[i] = j
			has_prev[j] = true
	var done := {}
	var bag := Bag.new()
	for pass_i in 2:   # open runs from their first edge, then the closed loops
		for i in runs.size():
			if done.has(i) or (pass_i == 0 and has_prev.has(i)):
				continue
			var p := PackedVector2Array([Vector2(runs[i][0].x, runs[i][0].z)])
			var y := PackedFloat32Array([runs[i][0].y])
			var turn := 0.0
			var k := i
			while k >= 0 and not done.has(k):
				done[k] = true
				p.append(Vector2(runs[k][1].x, runs[k][1].z))
				y.append(runs[k][1].y)
				var n: int = next.get(k, -1)
				if n >= 0:
					turn += (runs[k][2] as Vector3).angle_to(runs[n][2])
				k = n
			_path_base(bag, Line.new(p, y), bottom, 0.3 if turn > 0.2 else RAIL_LENGTH)
	return bag.node("BaseStones")


static func _path_base(bag: Bag, line: Line, bottom: float, piece: float) -> void:
	if line.total < 0.02:
		return
	var n := maxi(1, roundi(line.total / piece))
	var top := -INF
	for y in line.ys:
		top = maxf(top, y)
	var courses := maxi(1, roundi((top - bottom) / BASE_HEIGHT))
	for c in courses:
		var shift := 0.5 * (c % 2)
		for i in n + c % 2:
			var s := _seed(line.point(0.0), c * 100 + i)
			# A short stone is one block, not two halves.
			bag.add("tile_base_b" if piece < 0.4 else BASES[(s + c) % BASES.size()], func(p: Vector3) -> Vector3:
				var d := clampf((i + 0.5 - shift + p.x / RAIL_LENGTH) / n, 0.0, 1.0) * line.total
				var at := line.point(d)
				at.y = lerpf(bottom, at.y, (c + p.y / BASE_HEIGHT) / courses)
				return at + line.across(d) * (p.z - _base_in))


# --- Obstacles and props ----------------------------------------------------------

## A box-shaped piece, modelled `made` big, at any size: its ends move apart
## and edges and trims keep theirs. `xf` is the middle of its foot.
static func fitted(model: String, made: Vector3, size: Vector3, xf: Transform3D, shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON) -> MeshInstance3D:
	var bag := Bag.new()
	fit(bag, model, made, size, xf)
	return bag.node(model.to_pascal_case(), shadow)


static func fit(bag: Bag, model: String, made: Vector3, size: Vector3, xf: Transform3D) -> void:
	var half := made / 2.0
	var more := (size - made) / 2.0
	bag.add(model, func(p: Vector3) -> Vector3:
		var q := p
		for k in [0, 2]:
			var f := clampf(absf(p[k]) / (half[k] * 0.55), 0.0, 1.0)
			q[k] += signf(p[k]) * more[k] * f
		q.y += more.y * 2.0 * clampf(p.y / (made.y * 0.55), 0.0, 1.0)
		return xf * q)


const BLOCK := Vector3(0.4, 0.12, 0.3)

static func block(size: Vector3, foot: Transform3D, light := false) -> MeshInstance3D:
	return fitted("tile_block_light" if light else "tile_block", BLOCK, size, foot)


## A piece modelled round a radius of 1, scaled.
static func scaled(model: String, scale: Vector3, xf: Transform3D) -> MeshInstance3D:
	var bag := Bag.new()
	bag.add_at(model, xf * Transform3D(Basis.from_scale(scale), Vector3.ZERO))
	return bag.node(model.to_pascal_case(), GeometryInstance3D.SHADOW_CASTING_SETTING_ON)


## The stones of a boss fight's cover (tools/blender/boss_cover.py): `width`
## across, `height` up, turned by `turn` across the attack. The foot, lower than
## COVER_FOOT, is the round of radius `foot` a ball bounces off; above a
## ball's height the stone swells out to the width of the shelter it casts.
const COVER_FOOT := 0.07
const COVER_FOOT_R := 0.36   # as modelled

static func cover(low: bool, width: float, height: float, foot: float, turn: Basis, pos: Vector3) -> MeshInstance3D:
	var bag := Bag.new()
	var s := _seed(pos)
	var deep := maxf(foot * 2.2, width * (0.85 if low else 0.6))
	var k := foot / COVER_FOOT_R
	var xf := Transform3D(turn, pos)
	bag.add(("cover_boulder_" if low else "cover_slab_") + ("a" if s % 2 else "b"), func(p: Vector3) -> Vector3:
		if p.y < COVER_FOOT + 0.01:
			return xf * Vector3(p.x * k, p.y, p.z * k)
		return xf * Vector3(p.x * width, maxf(p.y * height, COVER_FOOT + 0.02), p.z * deep), s % 4 > 1)
	return bag.node("Cover", GeometryInstance3D.SHADOW_CASTING_SETTING_ON)


## The jump ramp: planks up the slope between stone cheeks. `pts` are its
## collision wedge's corners (HoleBuilder._add_kicker), which it fills.
static func kicker(pts: PackedVector3Array, xf: Transform3D) -> MeshInstance3D:
	var bag := Bag.new()
	var p: Array[Vector3] = []
	for v in pts:
		p.append(xf * v)
	var cheek := 0.035 / maxf(pts[0].distance_to(pts[1]), 0.1)
	var up := (p[4] - p[0]).cross(p[1] - p[0])
	up *= signf(up.dot(xf.basis.y))
	# Across the slope: cheek, planks, cheek.
	for side in [0.0, 1.0 - cheek]:
		bag.quad(p[0].lerp(p[1], side), p[0].lerp(p[1], side + cheek), p[4].lerp(p[5], side + cheek), p[4].lerp(p[5], side), up, "stone", 2)
	var n := maxi(3, roundi(pts[0].distance_to(pts[4]) / 0.09))
	var l0 := p[0].lerp(p[1], cheek)
	var r0 := p[0].lerp(p[1], 1.0 - cheek)
	var l1 := p[4].lerp(p[5], cheek)
	var r1 := p[4].lerp(p[5], 1.0 - cheek)
	for i in n:
		var u := float(i) / n
		var v := float(i + 1) / n
		var w := v - 0.004 / pts[0].distance_to(pts[4])
		bag.quad(l0.lerp(l1, u), r0.lerp(r1, u), r0.lerp(r1, w), l0.lerp(l1, w), up, "wood", 1 + (i * 5 % 3) % 2)
		bag.quad(l0.lerp(l1, w), r0.lerp(r1, w), r0.lerp(r1, v), l0.lerp(l1, v), up, "dark", 1)
	bag.quad(p[2], p[3], p[5], p[4], xf.basis * Vector3.FORWARD, "stone", 2)
	for side in [[0, 2, 4, Vector3.LEFT], [1, 3, 5, Vector3.RIGHT]]:
		bag.quad(p[side[0]], p[side[1]], p[side[2]], p[side[0]], xf.basis * (side[3] as Vector3), "stone", 3)
	return bag.node("KickerPlanks", GeometryInstance3D.SHADOW_CASTING_SETTING_ON)


## A plank: `pts` as its collision hull (top corners, then the wider foot).
static func plank(pts: PackedVector3Array, xf: Transform3D) -> MeshInstance3D:
	var bag := Bag.new()
	var up := xf.basis.y
	var at := func(u: float, v: float, lift := 0.0) -> Vector3:
		return xf * (pts[0].lerp(pts[1], u).lerp(pts[3].lerp(pts[2], u), v) + Vector3.UP * lift)
	# Two boards and the dark seam, each board's end sawn a tone lighter.
	for b in [[0.0, 0.485, 1], [0.485, 0.515, -1], [0.515, 1.0, 2]]:
		bag.quad(at.call(0.0, b[0]), at.call(1.0, b[0]), at.call(1.0, b[1]), at.call(0.0, b[1]), up, "dark" if b[2] < 0 else "wood", maxi(b[2], 1))
	var mid := xf.origin
	for f in [[3, 2, 6, 7], [1, 0, 4, 5]]:
		bag.quad(xf * pts[f[0]], xf * pts[f[1]], xf * pts[f[2]], xf * pts[f[3]], xf * pts[f[0]] - mid + xf * pts[f[1]] - mid, "wood_dark", 0)
	for f in [[0, 3, 7, 4], [2, 1, 5, 6]]:
		bag.quad(xf * pts[f[0]], xf * pts[f[1]], xf * pts[f[2]], xf * pts[f[3]], xf * pts[f[0]] - mid + xf * pts[f[1]] - mid, "wood", 0)
	var length := pts[0].distance_to(pts[1])
	for u in [0.06 / length, 1.0 - 0.06 / length]:
		for v in [0.24, 0.76]:
			var c: Vector3 = at.call(u, v, 0.0015)
			var x := xf.basis.x * 0.009
			var z := xf.basis.z * 0.009
			bag.quad(c - x - z, c + x - z, c + x + z, c - x + z, up, "iron", 1)
	return bag.node("PlankBoards", GeometryInstance3D.SHADOW_CASTING_SETTING_ON)


## The portcullis: flat iron bars ground to points at the foot, held by
## hewn beams. Fills the old gate's box (w x h x thick), its foot at y 0.
static func portcullis(w: float, h: float, thick: float) -> MeshInstance3D:
	var bag := Bag.new()
	var box := func(c: Vector3, s: Vector3, key: String, tone: int) -> void:
		var e := s / 2.0
		for n: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
			var u := Vector3(n.y, n.z, n.x)
			var v := n.cross(u)
			bag.quad(c + (n + u + v) * e, c + (n - u + v) * e, c + (n - u - v) * e, c + (n + u - v) * e, n, key, clampi(tone - int(n.y), 0, 3))
	var big := maxf(1.0, h / MovingPart.GATE_HEIGHT * 0.6)
	var n := maxi(3, roundi(w / 0.12))
	var bar := 0.024 * big
	for i in n + 1:
		var x := -w / 2 + bar / 2 + (w - bar) * i / n
		var foot := 0.045 * big
		box.call(Vector3(x, (h + foot) / 2, 0), Vector3(bar, h - foot, bar), "iron", 1)
		var e := bar / 2
		var c := [Vector3(x - e, foot, -e), Vector3(x + e, foot, -e), Vector3(x + e, foot, e), Vector3(x - e, foot, e)]
		for k in 4:
			var a: Vector3 = c[k]
			var b: Vector3 = c[(k + 1) % 4]
			bag.quad(a, b, Vector3(x, 0, 0), a, (a + b) / 2 - Vector3(x, foot, 0), "iron", 0)
	var beams := [h - 0.03, h * 0.45] if h <= MovingPart.GATE_HEIGHT else [h - 0.05, h * 0.68, h * 0.36, 0.12]
	for y: float in beams:
		box.call(Vector3(0, y, 0), Vector3(w, 0.042 * maxf(1.0, big * 0.8), thick), "wood_dark", 1)
		for i in n + 1:   # a stud over every bar
			var x := -w / 2 + bar / 2 + (w - bar) * i / n
			for side in [-1.0, 1.0]:
				var c := Vector3(x, y, side * (thick / 2 + 0.001))
				var r := 0.008 * big
				bag.quad(c + Vector3(-r, 0, 0), c + Vector3(0, r, 0), c + Vector3(r, 0, 0), c + Vector3(0, -r, 0), Vector3(0, 0, side), "iron", 0)
	return bag.node("Bars", GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
