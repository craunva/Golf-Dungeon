class_name ForgeCourse
extends FleetCourse
## The great forge hall (chapter 5's handcrafted half, 2026-12-24): what
## `Course.build` makes for a course in the "forge" style. There is no land:
## each hole stands on its own floor of flagstones on a masonry pier in the
## molten lake, in a hall whose roof nobody sees.
##
## A floor is shaped by the green placed on its terrace marker (`pads`, with
## what rim_of adds): the green's own outline and an apron APRON wide along
## every railed stretch of its rim. Along an OPEN stretch there is no apron:
## the pier ends flush under the green, so a ball that leaves it falls in the
## melt and not through paving. A floor follows its green up and down slopes.
## A terrace with no green yet is a plain rectangle.
## Iron bridges join each floor to the next hole's, from where the apron is.
## Marker dressing: "arrival" the way in behind hole 10's tee, "master" the
## Forge-Master's floor (great anvil, statues, the big furnace behind it).
## Plain data like `Course.build`: any thread.

const APRON := 1.75
## Nothing of a pier is nearer an open rim than this, outward (m).
const RIM_CLEAR := 2.6
## Masonry courses down from a floor's edge: [depth, how far it juts].
const COURSES := [[0.32, 0.08], [0.62, 0.0], [0.66, 0.03], [1.1, -0.02], [1.3, 0.02], [1.6, -0.03], [1.8, 0.0]]
const HALL_WALL := 14.0        # the hall's walls stand this far outside the course's area
const HALL_TALL := 46.0
const LITTER := ["forge_anvil", "forge_rack", "forge_ingots", "forge_coal", "forge_quench", "forge_mould", "forge_tongs", "forge_cart", "barrow_barrel_a"]
## Half the length of what is too long to stand just anywhere on an apron.
const LONG := {"forge_cart": 1.05}
const NEEDS := ["forge_pillar", "forge_furnace", "forge_statue", "forge_bridge", "forge_gear", "forge_ladle", "forge_chain", "forge_stamps", "forge_crane"]
## A crane stands in the lake in place of every so many pillars, this big, and
## its jib reaches this far (m).
const CRANE_EVERY := 6
const CRANE_SIZE := 1.35
const CRANE_REACH := 6.4
const WARM := Color(1.0, 0.56, 0.36)
const COOL := Color(0.72, 0.67, 0.64)
const FLAG := Color(0.8, 0.74, 0.7)
## The hall's upper walls: soot, going into the dark.
const SOOT := Color(0.40, 0.35, 0.35)
## Firelight on the stone round a hearth, and how far it reaches (m, for a
## hearth of size 1).
const FIRE := Color(1.0, 0.56, 0.27)
const FIRE_REACH := 9.0
const FURNACE := 1.9
const MASTER_FURNACE := 2.3
## This many ladles at most are pouring.
const POURS := 5

var lake_y := 0.0
var _floors: Array = []       # one a terrace (see _floor_of), in hole order
var _bridges: Array = []      # [[from, to]]
var _fires: Array = []        # [hearth mouth: Vector3, reach]
var _pours: Array = []        # see MoltenPour.make


static func build(p: Dictionary, o: Dictionary) -> Dictionary:
	var b := ForgeCourse.new(int(p.get("seed", 7)))
	b.plan = p
	b.opts = o
	b.run()
	var out := b.commit()
	out.floor_faces = b.floor_faces
	out.walls = b.walls
	out.labels = b.labels
	out.water = []
	out.planks = b._bridges
	var a: Rect2 = p.area
	out.pours = b._pours
	out.lake = {"area": a.grow(HALL_WALL + 1.0), "y": b.lake_y}
	var nx := int(a.size.x / 2.0) + 1
	var nz := int(a.size.y / 2.0) + 1
	var heights := PackedFloat32Array()
	heights.resize(nx * nz)
	for iz in nz:
		for ix in nx:
			var q := Vector2(a.position.x + ix * 2.0, a.position.y + iz * 2.0)
			var y := b.lake_y
			for f in b._floors:
				if (f.box as Rect2).has_point(q) and (f.pieces as Array).any(func(piece): return Geometry2D.is_point_in_polygon(q, piece)):
					y = maxf(y, b._height(f, q) - SINK)
			heights[iz * nx + ix] = y
	out.heights = heights
	out.grid = {"x0": a.position.x, "z0": a.position.y, "nx": nx, "nz": nz}
	return out


## What a floor needs to know of a placed green (added to Course.pads_from):
## {floor: [outlines], open: [runs of rim points with no wall], spots:
## [Vector3 on the green, a point every half metre], tee, cup}. {} for a hole
## with no round floor edge.
static func rim_of(h: HoleData, lay: HoleLayout) -> Dictionary:
	var outlines: Array = []
	var walls_: Array = []
	for o in h.objects:
		if CurveWall.is_edge(o):
			outlines.append(_ccw(CurveWall.outline(o, 0.1)))
		elif String(o.type) == "curve_wall":
			walls_.append(CurveWall.spline(CurveWall.control_points(o), false, 0.1))
	if outlines.is_empty():
		return {}
	var outer: Array = [outlines[0]]
	var pools: Array = []
	for k in range(1, outlines.size()):
		var merged := Geometry2D.merge_polygons(outer[0], outlines[k])
		outer = []
		for m in merged:
			if Geometry2D.is_polygon_clockwise(m):
				pools.append(m)
			else:
				outer.append(m)
		outer.sort_custom(func(x, y): return x.size() > y.size())
	var open: Array = []
	for ring: PackedVector2Array in [outer[0]] + pools:
		var pts := _even(ring, 0.3)
		var free: Array = []
		for p in pts:
			free.append(not walls_.any(func(w: PackedVector2Array) -> bool:
				for i in w.size() - 1:
					if Geometry2D.get_closest_point_to_segment(p, w[i], w[i + 1]).distance_to(p) < 0.24:
						return true
				return false))
		var n := pts.size()
		if not free.has(false):
			var all := PackedVector2Array(pts)
			all.append(pts[0])
			open.append(all)
			continue
		var start := free.find(false)
		var run := PackedVector2Array()
		for i in range(1, n + 1):
			var k := (start + i) % n
			if free[k]:
				run.append(pts[k])
			else:
				if run.size() >= 3:
					open.append(run)
				run = PackedVector2Array()
	var spots := PackedVector3Array()
	var box := Rect2(outer[0][0], Vector2.ZERO)
	for q in outer[0]:
		box = box.expand(q)
	for x in range(floori(box.position.x * 2.0), ceili(box.end.x * 2.0) + 1):
		for z in range(floori(box.position.y * 2.0), ceili(box.end.y * 2.0) + 1):
			var y := lay.floor_at(Vector2(x, z) / 2.0)
			if not is_nan(y):
				spots.append(Vector3(x / 2.0, y, z / 2.0))
	var out := {"floor": outer[0], "pools": pools, "open": open, "spots": spots, "tee": h.tee, "cup": h.cup}
	for o in h.objects:
		if String(o.type) == "boss":
			out["boss"] = HoleBuilder.object_point(o)
	return out


static func _even(ring: PackedVector2Array, step: float) -> PackedVector2Array:
	var long := 0.0
	for i in ring.size():
		long += ring[i].distance_to(ring[(i + 1) % ring.size()])
	var n := maxi(3, roundi(long / step))
	step = long / n
	var out := PackedVector2Array()
	var carry := 0.0
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		var d := a.distance_to(b)
		while carry < d - 1e-6 and out.size() < n:
			out.append(a.lerp(b, carry / d))
			carry += step
		carry -= d
	return out


func run() -> void:
	for pad in opts.get("pads", []):
		_cuts.append_array(pad.get("cuts", []))
	var terraces: Array = (plan.shapes as Array).filter(func(s): return s.kind == "terrace")
	terraces.sort_custom(func(a, b): return int(a.hole) < int(b.hole))
	for s in terraces:
		_floors.append(_floor_of(s))
	var low := INF
	for f in _floors:
		low = minf(low, float(f.low))
	# As the caverns: a ball off the lowest floor is lost just as it touches.
	lake_y = (low if is_finite(low) else 0.0) - MoltenLake.BELOW
	for i in _floors.size() - 1:
		if int(_floors[i].s.hole) > 0 and int(_floors[i + 1].s.hole) == int(_floors[i].s.hole) + 1:
			_bridges.append(_bridge_between(_floors[i], _floors[i + 1]))
	for f in _floors:
		_pave(f)
		_pier(f)
		if opts.get("spots", false) and int(f.s.hole) > 0:
			var lab := "Hole %d" % int(f.s.hole)
			if String(f.s.note) != "":
				lab += ": " + String(f.s.note)
			labels.append([lab, Vector3((f.box as Rect2).position.x, float(f.low) + 1.2, (f.box as Rect2).end.y)])
	for br in _bridges:
		_bridge(br[0], br[1])
	if _have(NEEDS):
		_light_fires()
		for f in _floors:
			_litter(f)
			if String(f.s.dressing).contains("arrival"):
				_way_in(f)
			if String(f.s.dressing).contains("master"):
				_masters_end(f)
		_hall()


# ----------------------------------------------------------------- floors

## A terrace's floor: {s, low, flat, spots, floor (the green's outline, or
## empty), pieces: simple polygons (course x, z) it is paved in, rings: its
## edges (outer first), box}.
func _floor_of(s: Dictionary) -> Dictionary:
	var p: Vector3 = s.pos
	var half: Vector2 = (s.size as Vector2) / 2.0
	var rect := _rect_outline(Transform3D(Basis(Vector3.UP, roundf(float(s.yaw) / (PI / 2.0)) * PI / 2.0), p), half)
	if Geometry2D.is_polygon_clockwise(rect):
		rect.reverse()
	var f := {"s": s, "low": p.y, "flat": true, "spots": PackedVector3Array(), "floor": PackedVector2Array(), "rings": [rect], "pieces": [rect]}
	var pad := {}
	for q in opts.get("pads", []):
		if q.has("floor") and Geometry2D.is_point_in_polygon(Vector2(q.tee.x, q.tee.z), Geometry2D.offset_polygon(rect, 1.5)[0]):
			pad = q
	if not pad.is_empty():
		f.pad = pad
		f.floor = pad.floor
		f.spots = pad.spots
		var lo := INF
		var hi := -INF
		for q: Vector3 in pad.spots:
			lo = minf(lo, q.y)
			hi = maxf(hi, q.y)
		f.low = lo
		f.flat = hi - lo < 0.06
		var deck: PackedVector2Array = _biggest(Geometry2D.offset_polygon(pad.floor, APRON, Geometry2D.JOIN_ROUND))
		if String(s.dressing).contains("arrival"):
			var back: Vector3 = pad.tee
			var fwd := Basis(Vector3.UP, roundf(float(s.yaw) / (PI / 2.0)) * PI / 2.0) * Vector3.FORWARD
			var porch := _rect_outline(Transform3D(Basis.IDENTITY, back - fwd * 4.2), Vector2(3.4, 3.4))
			if Geometry2D.is_polygon_clockwise(porch):
				porch.reverse()
			deck = _biggest(Geometry2D.merge_polygons(deck, porch))
		for run_: PackedVector2Array in pad.open:
			if _in_pool(pad, run_[0]):
				continue
			for cut in _open_side(run_, pad.floor):
				deck = _biggest(Geometry2D.clip_polygons(deck, cut))
		if pad.has("boss"):
			# The master stands behind his floor's rim, on ground of his own.
			var stand := _rect_outline(Transform3D(Basis(Vector3.UP, float(s.yaw)), pad.boss), Vector2(5.4, 3.2))
			if Geometry2D.is_polygon_clockwise(stand):
				stand.reverse()
			deck = _biggest(Geometry2D.merge_polygons(deck, stand))
		# (The cuts start a little inside the rim: the green overhangs its pier.)
		deck = _even(deck, 0.55)
		f.rings = [deck]
		f.pieces = [deck]
		for pool: PackedVector2Array in pad.pools:
			var hole_ := _even(_biggest(Geometry2D.offset_polygon(_ccw(pool), 0.06, Geometry2D.JOIN_ROUND)), 0.55)
			f.rings.append(hole_)
			# Two halves either side of the pool, or the paving would cross it.
			var mid := Vector2.ZERO
			for q in hole_:
				mid += q / hole_.size()
			var cut_: Array = []
			for piece: PackedVector2Array in f.pieces:
				for side in 2:
					var half_ := PackedVector2Array([Vector2(mid.x - 200.0 * side, mid.y - 200), Vector2(mid.x + 200.0 * (1 - side), mid.y - 200),
							Vector2(mid.x + 200.0 * (1 - side), mid.y + 200), Vector2(mid.x - 200.0 * side, mid.y + 200)])
					for bit in Geometry2D.intersect_polygons(piece, half_):
						for rest in Geometry2D.clip_polygons(bit, hole_):
							if not Geometry2D.is_polygon_clockwise(rest):
								cut_.append(rest)
			f.pieces = cut_
	var box := Rect2(f.rings[0][0], Vector2.ZERO)
	for q in f.rings[0]:
		box = box.expand(q)
	f.box = box
	return f


static func _in_pool(pad: Dictionary, p: Vector2) -> bool:
	for pool: PackedVector2Array in pad.pools:
		for q in pool:
			if q.distance_to(p) < 0.35:
				return true
	return false


static func _ccw(poly: PackedVector2Array) -> PackedVector2Array:
	var out := poly.duplicate()
	if Geometry2D.is_polygon_clockwise(out):
		out.reverse()
	return out


static func _biggest(polys: Array) -> PackedVector2Array:
	var best := PackedVector2Array()
	var most := -1.0
	for p: PackedVector2Array in polys:
		if Geometry2D.is_polygon_clockwise(p):
			continue
		var a := 0.0
		for i in p.size():
			a += p[i].cross(p[(i + 1) % p.size()])
		if absf(a) > most:
			most = absf(a)
			best = p
	return best


## What is left out beside an open stretch of rim: everything from just
## under the green's edge outward, as short overlapping quads.
func _open_side(rim: PackedVector2Array, green: PackedVector2Array) -> Array:
	var out: Array = []
	var n := rim.size()
	for i in n - 1:
		var a := rim[i]
		var b := rim[i + 1]
		var t := (b - a).normalized()
		var side := Vector2(t.y, -t.x)
		if Geometry2D.is_point_in_polygon((a + b) / 2.0 + side * 0.08, green):
			side = -side
		var quad := PackedVector2Array([a - t * 0.03 - side * 0.05, b + t * 0.03 - side * 0.05, b + t * 0.25 + side * RIM_CLEAR, a - t * 0.25 + side * RIM_CLEAR])
		out.append(_ccw(quad))
	# One shape where they join up: far fewer clips.
	var acc: PackedVector2Array = out[0]
	var done: Array = []
	for k in range(1, out.size()):
		var m := _biggest(Geometry2D.merge_polygons(acc, out[k]))
		if m.is_empty():
			done.append(acc)
			acc = out[k]
		else:
			acc = m
	done.append(acc)
	# (Never the green itself, where a rim curls round on another part of it.)
	var clean: Array = []
	var inner := Geometry2D.offset_polygon(green, -0.05)
	for d: PackedVector2Array in done:
		var parts: Array = [d]
		for g in inner:
			var next: Array = []
			for q: PackedVector2Array in parts:
				for r in Geometry2D.clip_polygons(q, g):
					if not Geometry2D.is_polygon_clockwise(r):
						next.append(r)
			parts = next
		clean.append_array(parts)
	return clean


## The floor's felt height at p: its green's, carried out over the apron.
func _height(f: Dictionary, p: Vector2) -> float:
	if f.flat:
		return float(f.low)
	var sum := 0.0
	var weight := 0.0
	for q: Vector3 in f.spots:
		var d := Vector2(q.x, q.z).distance_squared_to(p)
		if d < 9.0:
			var w := 1.0 / (0.02 + d * d)
			sum += q.y * w
			weight += w
	return sum / weight if weight > 0.0 else float(f.low)


## Flagstones, each its own size and shade, and the walk floor under them.
func _pave(f: Dictionary) -> void:
	tint = func(p: Vector3, _n: Vector3) -> Color: return FLAG * (0.93 + noise.get_noise_2d(p.x * 0.8, p.z * 0.8) * 0.16)
	var box_: Rect2 = f.box
	var dice := RandomNumberGenerator.new()
	var last := -1
	for row in range(floori(box_.position.y / 0.95), ceili(box_.end.y / 0.95)):
		dice.seed = hash(Vector2i(row, roundi(box_.position.x * 4.0)))
		var at := box_.position.x - dice.randf_range(0.0, 0.8)
		while at < box_.end.x:
			var to := at + dice.randf_range(0.75, 1.8)
			var stone := Rect2(at, row * 0.95, to - at, 0.95)
			at = to
			var tone := 1 if dice.randf() < 0.6 else 2
			dim = dice.randf_range(0.84, 1.0) if tone != last else dice.randf_range(0.76, 0.88)
			last = tone
			for piece: PackedVector2Array in f.pieces:
				for poly: PackedVector2Array in Geometry2D.intersect_polygons(_rect_points(stone), piece):
					var pts: Array = []
					for q in poly:
						pts.append(Vector3(q.x, _height(f, q) - SINK, q.y))
					if poly.size() == 4:
						var plain := true
						for cut: Vector3 in _cuts:
							plain = plain and not stone.grow(0.3).has_point(Vector2(cut.x, cut.z))
						if not plain and f.flat:
							for q: Array in cut_quad([pts[0], pts[1], pts[2], pts[3]], _cuts):
								face(q, Vector3.UP, "flag", tone)
							for t: Array in [[0, 1, 2], [0, 2, 3]]:
								_walk(pts[t[0]], pts[t[1]], pts[t[2]])
							continue
					var idx := Geometry2D.triangulate_polygon(poly)
					for i in range(0, idx.size(), 3):
						var a: Vector3 = pts[idx[i]]
						var b: Vector3 = pts[idx[i + 1]]
						var c: Vector3 = pts[idx[i + 2]]
						var n := (c - a).cross(b - a).normalized()
						face([a, b, c], n if n.y > 0.0 else -n, "flag", tone)
						_walk(a, b, c)
	dim = 1.0
	tint = Callable()


func _walk(a: Vector3, b: Vector3, c: Vector3) -> void:
	floor_faces.append_array(PackedVector3Array([a, b, c] if (b - a).cross(c - a).y < 0.0 else [a, c, b]))


## The masonry under a floor's edge, down into the lake, warm at its foot.
func _pier(f: Dictionary) -> void:
	tint = func(p: Vector3, _n: Vector3) -> Color:
		return COOL.lerp(WARM, 0.8 * (1.0 - smoothstep(0.2, 3.4, p.y - lake_y))) * (0.94 + noise.get_noise_3d(p.x * 0.6, p.y * 0.8, p.z * 0.6) * 0.18)
	var dice := RandomNumberGenerator.new()
	dice.seed = hash(Vector2i(((f.box as Rect2).position * 4.0).round()))
	for r in (f.rings as Array).size():
		var ring: PackedVector2Array = f.rings[r]
		var turn := 1.0 if r == 0 else -1.0      # a pool's edge faces the pool
		var n := ring.size()
		var outs := PackedVector2Array()
		for i in n:
			var t := (ring[(i + 1) % n] - ring[posmod(i - 1, n)]).normalized()
			outs.append(Vector2(t.y, -t.x) * turn)
		# Which way each edge itself faces, and its two ends' way out: the
		# corner's own, but not round a sharp corner, where that would pull the
		# stone in behind the dark.
		var ways: Array = []
		for i in n:
			var j := (i + 1) % n
			var t := (ring[j] - ring[i]).normalized()
			var e := Vector2(t.y, -t.x) * turn
			ways.append([outs[i] if outs[i].dot(e) > 0.8 else e, outs[j] if outs[j].dot(e) > 0.8 else e, Vector3(e.x, 0, e.y)])
		var tops := PackedFloat32Array()
		for i in n:
			tops.append(_height(f, ring[i]) - SINK)
		# Dark behind the joints, or the melt shows through them.
		dim = 0.5
		for i in n:
			var j := (i + 1) % n
			var qa: Vector2 = ring[i] - ways[i][0] * 0.07
			var qb: Vector2 = ring[j] - ways[i][1] * 0.07
			face([Vector3(qa.x, tops[i] - 0.02, qa.y), Vector3(qb.x, tops[j] - 0.02, qb.y), Vector3(qb.x, lake_y - 0.3, qb.y), Vector3(qa.x, lake_y - 0.3, qa.y)],
					ways[i][2], "stone", 3)
		var depth := 0.0
		for k in COURSES.size():
			var high := depth
			depth += float(COURSES[k][0])
			var last_row := k == COURSES.size() - 1
			var jut := float(COURSES[k][1])
			var i := dice.randi_range(0, 1)
			var ends := i + n
			while i < ends:
				var step := mini(dice.randi_range(1, 3) if k > 0 else 2, ends - i)
				dim = dice.randf_range(0.8, 1.0)
				var tone := 1 if k == 0 else dice.randi_range(1, 2)
				var proud := jut + dice.randf_range(-0.02, 0.02)
				for m in step:
					var a := (i + m) % n
					var b := (i + m + 1) % n
					var pa: Vector2 = ring[a] + ways[a][0] * proud
					var pb: Vector2 = ring[b] + ways[a][1] * proud
					var foot_a := maxf(lake_y - 0.3, tops[a] - depth) if not last_row else lake_y - 0.3
					var foot_b := maxf(lake_y - 0.3, tops[b] - depth) if not last_row else lake_y - 0.3
					if tops[a] - high <= foot_a and tops[b] - high <= foot_b:
						continue
					var on: Vector3 = ways[a][2]
					var quad := [Vector3(pa.x, tops[a] - high, pa.y), Vector3(pb.x, tops[b] - high, pb.y), Vector3(pb.x, foot_b, pb.y), Vector3(pa.x, foot_a, pa.y)]
					face(quad, on, "flag" if k == 0 else "stone", tone)
					if k == 0:
						face([Vector3(ring[a].x, tops[a], ring[a].y), Vector3(ring[b].x, tops[b], ring[b].y), quad[1], quad[0]], Vector3.UP, "flag", tone)
				i += step
	dim = 1.0
	tint = Callable()


# ---------------------------------------------------------------- bridges

## Where the bridge from floor a to the next, b, runs: between two points of
## their aprons (never an open rim), near the one's cup and the other's tee,
## over nobody's green.
func _bridge_between(a: Dictionary, b: Dictionary) -> Array:
	var leave := _bridge_spots(a)
	var land := _bridge_spots(b)
	var cup: Vector3 = a.pad.cup if a.has("pad") else a.s.pos
	var tee: Vector3 = b.pad.tee if b.has("pad") else b.s.pos
	var best := [leave[0], land[0]]
	var pairs: Array = []
	for p: Vector2 in leave:
		for q: Vector2 in land:
			pairs.append([p.distance_to(q) * 1.6 + p.distance_to(Vector2(cup.x, cup.z)) * 0.6 + q.distance_to(Vector2(tee.x, tee.z)), p, q])
	pairs.sort_custom(func(x, y): return x[0] < y[0])
	for pair in pairs:
		var p: Vector2 = pair[1]
		var q: Vector2 = pair[2]
		# (Off its own floor at once, not along it.)
		var way := (q - p).normalized()
		if Geometry2D.is_point_in_polygon(p + way * 0.7, a.rings[0]) or Geometry2D.is_point_in_polygon(q - way * 0.7, b.rings[0]):
			continue
		if _over_a_green(p, q):
			continue
		best = [p, q]
		break
	return [Vector3(best[0].x, _height(a, best[0]) - SINK, best[0].y), Vector3(best[1].x, _height(b, best[1]) - SINK, best[1].y)]


func _over_a_green(p: Vector2, q: Vector2) -> bool:
	var line := PackedVector2Array([p, q])
	var span := Rect2(p, Vector2.ZERO).expand(q).grow(0.1)
	for f in _floors:
		if not (f.floor as PackedVector2Array).is_empty() and (f.box as Rect2).intersects(span) \
				and not Geometry2D.intersect_polyline_with_polygon(line, f.floor).is_empty():
			return true
	return false


func _bridge_spots(f: Dictionary) -> Array:
	var out: Array = []
	var green: PackedVector2Array = f.floor
	for q: Vector2 in f.rings[0]:
		if green.is_empty() or _gap(green, q) > APRON * 0.8:
			out.append(q)
	return out if not out.is_empty() else Array(f.rings[0])


static func _gap(poly: PackedVector2Array, p: Vector2) -> float:
	var d := INF
	for i in poly.size():
		d = minf(d, Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()]).distance_to(p))
	return d


## Iron and timber sections end to end, their deck a walk floor.
func _bridge(a: Vector3, b: Vector3) -> void:
	var flat := Vector3(b.x - a.x, 0, b.z - a.z)
	if flat.length() < 0.6:
		return
	var f := flat.normalized()
	var p0 := a - f * 0.45
	var p1 := b + f * 0.45
	var long := (p1 - p0).length()
	var along := (p1 - p0) / long
	var side := along.cross(Vector3.UP).normalized()
	var up := side.cross(along)
	var n := maxi(1, roundi(long / 2.0))
	var lift := Vector3(0, 0.03, 0)
	tint = func(p: Vector3, _n: Vector3) -> Color: return (COOL * 0.86).lerp(WARM, 0.35 * (1.0 - smoothstep(0.5, 5.0, p.y - lake_y)))
	for i in n:
		model(Transform3D(Basis(side, up, -along * (long / n / 2.0)), p0.lerp(p1, (i + 0.5) / n) + lift), "forge_bridge", Callable(), true)
	tint = Callable()
	var w := side * 1.05
	_walk(p0 - w + lift, p0 + w + lift, p1 + w + lift)
	_walk(p0 - w + lift, p1 + w + lift, p1 - w + lift)


# ---------------------------------------------------------------- dressing

## The smiths' things standing about on the aprons, clear of the green, the
## tee and the bridges.
func _litter(f: Dictionary) -> void:
	if not f.has("pad") or not _have(LITTER):
		return
	var busy: Array = [Vector2(f.pad.tee.x, f.pad.tee.z)]
	for br in _bridges:
		for e: Vector3 in br:
			busy.append(Vector2(e.x, e.z))
	var ring: PackedVector2Array = f.rings[0]
	var green: PackedVector2Array = f.floor
	var made := 0
	var spots := range(ring.size())
	var dice := RandomNumberGenerator.new()
	dice.seed = hash([int(f.s.hole), "litter"])
	for i in spots.size():
		var j := dice.randi_range(i, spots.size() - 1)
		var was: int = spots[i]
		spots[i] = spots[j]
		spots[j] = was
	for i: int in spots:
		if made >= 6:
			return
		var t := (ring[(i + 1) % ring.size()] - ring[i - 1]).normalized()
		var inward := Vector2(-t.y, t.x)
		var p := ring[i] + inward * 0.55
		if _gap(green, p) < 0.75 or Geometry2D.is_point_in_polygon(p, green) or _gap(ring, p) < 0.5 or not Geometry2D.is_point_in_polygon(p, ring):
			continue
		if busy.any(func(q: Vector2) -> bool: return q.distance_to(p) < 2.6):
			continue
		var y := _height(f, p) - SINK
		if absf(_height(f, p + t * 0.6) - _height(f, p - t * 0.6)) > 0.12:
			continue    # not on a slope
		var what: String = LITTER[(made * 4 + int(f.s.hole)) % LITTER.size()]
		var skew := dice.randf_range(-0.4, 0.4)
		if LONG.has(what):
			# Along the rim, both its ends on the paving and off the green.
			skew *= 0.2
			var ends := [p + t * float(LONG[what]), p - t * float(LONG[what])]
			if ends.any(func(q: Vector2) -> bool: return _gap(ring, q) < 0.4 or not Geometry2D.is_point_in_polygon(q, ring) or _gap(green, q) < 0.6 or Geometry2D.is_point_in_polygon(q, green)):
				continue
		busy.append(p)
		model(Transform3D(Basis(Vector3.UP, atan2(-inward.x, -inward.y) + skew), Vector3(p.x, y, p.y)), what)
		made += 1


## Behind hole 10's tee: the way in, a doorway between two pillars.
func _way_in(f: Dictionary) -> void:
	if not f.has("pad"):
		return
	var turn := Basis(Vector3.UP, roundf(float(f.s.yaw) / (PI / 2.0)) * PI / 2.0)
	var at := Transform3D(turn, Vector3(f.pad.tee.x, float(f.low) - SINK, f.pad.tee.z) - turn * Vector3.FORWARD * 7.4)
	tint = func(_p: Vector3, _n: Vector3) -> Color: return COOL
	for sx: float in [1.0, -1.0]:
		box(at * Transform3D(Basis.IDENTITY, Vector3(sx * 2.3, 0.0, 0.9)), Vector3(1.5, 14.0, 2.2), "stone", 2)
		box(at * Transform3D(Basis.IDENTITY, Vector3(sx * 2.3, 0.3, 0.8)), Vector3(1.8, 0.6, 2.4), "flag", 1)
		walls.append([at * Vector3(sx * 2.3, 1.5, 0.9), Vector3(1.5, 3.0, 2.2), turn.get_euler().y])
	box(at * Transform3D(Basis.IDENTITY, Vector3(0, 4.4, 0.9)), Vector3(3.4, 1.5, 2.1), "stone", 1)
	box(at * Transform3D(Basis.IDENTITY, Vector3(0, 1.4, 1.4)), Vector3(3.2, 5.0, 0.2), "dark", 3)
	walls.append([at * Vector3(0, 1.5, 1.2), Vector3(3.2, 3.0, 0.3), turn.get_euler().y])
	tint = Callable()


## The far end of the Forge-Master's floor: two dwarf kings in stone, the
## furnace he works at and its channels. (The great anvil is his board's:
## ForgeMaster.)
func _masters_end(f: Dictionary) -> void:
	var s: Dictionary = f.s
	if not f.has("pad") or not (f.pad as Dictionary).has("boss"):
		return
	var xf := _masters_place(f)
	var back := MASTER_BACK
	tint = _hall_tint
	for sx: float in [1.0, -1.0]:
		var foot := lake_y - 0.4 - float(f.low)
		box(xf * Transform3D(Basis.IDENTITY, Vector3(sx * 11.0, foot / 2.0, back - 2.5)), Vector3(6.0, -foot, 6.0), "stone", 2)
		model(xf * Transform3D(Basis(Vector3.UP, PI - sx * 0.35).scaled(Vector3.ONE * 1.7), Vector3(sx * 11.0, 0, back - 2.5)), "forge_statue", Callable(), true)
	model(xf * Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * MASTER_FURNACE), Vector3(0, lake_y + 0.6 - float(f.low), back - 14.0)), "forge_furnace", Callable(), true)
	for sx: float in [1.0, -1.0]:
		model(xf * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 2.2), Vector3(sx * 11.5, 12.0, back - 16.0)), "forge_gear", Callable(), true)
	tint = Callable()


const MASTER_BACK := -2.5


func _masters_place(f: Dictionary) -> Transform3D:
	var at: Vector3 = f.pad.boss
	return Transform3D(Basis(Vector3.UP, float(f.s.yaw)), Vector3(at.x, float(f.low) - SINK, at.z))


## The lake's light at the foot, soot towards the roof, and firelight on what
## is near a hearth.
func _hall_tint(p: Vector3, _n: Vector3) -> Color:
	var up := p.y - lake_y
	var c := COOL.lerp(SOOT, smoothstep(9.0, 34.0, up)).lerp(WARM, 0.85 * (1.0 - smoothstep(0.0, 7.0, up)))
	c *= 0.92 + noise.get_noise_3d(p.x * 0.2, p.y * 0.2, p.z * 0.2) * 0.2
	var glow := _firelight(p)
	return c.lerp(FIRE, glow) if glow > 0.0 else c


func _firelight(p: Vector3) -> float:
	var most := 0.0
	for f: Array in _fires:
		var d := (f[0] as Vector3).distance_squared_to(p)
		var reach := float(f[1])
		if d < reach * reach:
			most = maxf(most, 1.0 - smoothstep(0.3, 1.0, sqrt(d) / reach))
	return most


## The hall's bays, [[from, to, inward, number], ...] round the four walls.
func _bays() -> Array:
	var out: Array = []
	var a: Rect2 = (plan.area as Rect2).grow(HALL_WALL)
	var c := [a.position, Vector2(a.end.x, a.position.y), a.end, Vector2(a.position.x, a.end.y)]
	for k in 4:
		var from: Vector2 = c[k]
		var to: Vector2 = c[(k + 1) % 4]
		var t := (to - from).normalized()
		var bays := maxi(1, roundi(from.distance_to(to) / 17.0))
		for i in bays:
			out.append([from.lerp(to, float(i) / bays), from.lerp(to, float(i + 1) / bays), Vector3(-t.y, 0, t.x), out.size() + 1, i])
	return out


## Where every hearth burns, before anything is drawn: the stone near one is
## coloured by it.
func _light_fires() -> void:
	for bay: Array in _bays():
		if int(bay[3]) % 3 == 1:
			var mid: Vector2 = ((bay[0] as Vector2) + (bay[1] as Vector2)) / 2.0
			_fires.append([Vector3(mid.x, lake_y + 0.1 + 1.1 * FURNACE, mid.y) + (bay[2] as Vector3) * (3.4 + 1.7 * FURNACE), FIRE_REACH * FURNACE])
	for f in _floors:
		if String(f.s.dressing).contains("master") and f.has("pad") and (f.pad as Dictionary).has("boss"):
			var mouth := _masters_place(f) * Vector3(0, lake_y + 0.6 - float(f.low) + 1.1 * MASTER_FURNACE, MASTER_BACK - 14.0 + 1.7 * MASTER_FURNACE)
			_fires.append([mouth, FIRE_REACH * MASTER_FURNACE])


## A wall block, cut finer where firelight falls across it.
func _wall_block(a: Vector3, b: Vector3, high: float, on: Vector3, tone: int) -> void:
	var up := Vector3(0, high, 0)
	var lit := _firelight((a + b + up) / 2.0)
	if lit > 0.25:
		tone = 1
	var n := 3 if lit > 0.0 or _firelight(a) > 0.0 or _firelight(b) > 0.0 else 1
	for i in n:
		for k in n:
			var u := a.lerp(b, float(i) / n)
			var v := a.lerp(b, float(i + 1) / n)
			var lo := up * (float(k) / n)
			var hi := up * (float(k + 1) / n)
			face([u + hi, v + hi, v + lo, u + lo], on, "stone", tone)


## The hall round about: walls in bays with buttresses and furnaces, great
## pillars standing in the lake wherever there is room, chains and ladles.
func _hall() -> void:
	tint = _hall_tint
	var bottom := lake_y - 0.5
	for bay: Array in _bays():
		var p: Vector2 = bay[0]
		var q: Vector2 = bay[1]
		var on: Vector3 = bay[2]
		var number: int = bay[3]
		# Big rough courses, each block its own shade and set.
		var y := bottom
		var row := 0
		while y < bottom + HALL_TALL:
			var high := rng.randf_range(2.6, 4.6)
			var blocks := 3 + (row + int(bay[4])) % 2
			for k in blocks:
				var u := p.lerp(q, float(k) / blocks)
				var v := p.lerp(q, float(k + 1) / blocks)
				var o := on * rng.randf_range(0.0, 0.5)
				dim = rng.randf_range(0.78, 1.0)
				_wall_block(Vector3(u.x, y, u.y) + o, Vector3(v.x, y, v.y) + o, high, on, 2 if rng.randf() < 0.7 else 1)
			y += high
			row += 1
		dim = 1.0
		var t := (q - p).normalized()
		var bx := Basis(Vector3(t.x, 0, t.y), Vector3.UP, on)
		# (In lengths: colour is held at corners only.)
		var at_y := 0.0
		for long: float in [4.0, 4.0, 6.0, 10.0, HALL_TALL - 24.0]:
			box(Transform3D(bx, Vector3(p.x, bottom + at_y + long / 2.0, p.y) + on * 1.4), Vector3(3.0, long, 3.4), "stone", 2, ["+y", "-y", "-z"])
			at_y += long
		box(Transform3D(bx, Vector3(p.x, bottom + 2.0, p.y) + on * 1.9), Vector3(4.2, 4.0, 4.4), "stone", 1, ["-y", "-z"])
		var mid := (p + q) / 2.0
		if number % 3 == 1:
			model(Transform3D(Basis(Vector3.UP, atan2(-on.x, -on.z)).scaled(Vector3.ONE * FURNACE), Vector3(mid.x, bottom + 0.6, mid.y) + on * 3.4), "forge_furnace", Callable(), true)
		elif number % 6 == 2:
			model(Transform3D(Basis(Vector3.UP, atan2(-on.x, -on.z)).scaled(Vector3.ONE * 1.75), Vector3(mid.x, bottom + 0.5, mid.y) + on * 3.2), "forge_stamps", Callable(), true)
		elif number % 3 == 0:
			model(Transform3D(Basis(Vector3.UP, atan2(on.x, on.z)).scaled(Vector3.ONE * 2.0), Vector3(mid.x, bottom + 15.0, mid.y) + on * 1.5), "forge_gear", Callable(), true)
	# Pillars on a loose grid, wherever no floor or bridge is near.
	var inner: Rect2 = plan.area
	var stood := 0
	for gx in range(floori(inner.position.x / 19.0), ceili(inner.end.x / 19.0) + 1):
		for gz in range(floori(inner.position.y / 21.0), ceili(inner.end.y / 21.0) + 1):
			for tries in 6:
				var at := Vector2(gx * 19.0, gz * 21.0) + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * (1.0 + tries * 1.6)
				if not inner.grow(4.0).has_point(at) or not _room_for(at, 5.0) or _in_first_view(at):
					continue
				stood += 1
				if stood % CRANE_EVERY == 2 and _crane(at, bottom):
					break
				var s := rng.randf_range(1.45, 1.75)
				model(Transform3D(Basis(Vector3.UP, rng.randi_range(0, 3) * PI / 2.0 + rng.randf_range(-0.05, 0.05)).scaled(Vector3(s, 3.0, s)), Vector3(at.x, bottom, at.y)), "forge_pillar", Callable(), true)
				break
	# Overhead: well above anyone's head and any ball.
	var high_ := -INF
	for f in _floors:
		high_ = maxf(high_, float(f.low))
	for i in 16:
		var at := Vector2(rng.randf_range(inner.position.x, inner.end.x), rng.randf_range(inner.position.y, inner.end.y))
		if not _room_for(at, 1.0):
			continue    # hanging over a green it would only be a worry
		var s := rng.randf_range(1.3, 2.0)
		var hung := Vector3(at.x, high_ + 5.0 + 7.0 * s + rng.randf_range(0.0, 6.0), at.y)
		model(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * s), hung), "forge_ladle" if i % 3 != 2 else "forge_chain", Callable(), true)
		# Tapped at the bottom, well clear of any floor.
		if i % 3 != 2 and _pours.size() < POURS and _room_for(at, 3.0):
			_pours.append([hung - Vector3(0, 6.95 * s, 0), lake_y, 0.115 * s])
	tint = Callable()


## A crane standing in the lake at `at`, its jib turned to where nothing is
## under it; false when there is no such way.
func _crane(at: Vector2, bottom: float) -> bool:
	var first := rng.randf_range(0.0, TAU)
	for k in 8:
		var turn := first + TAU * k / 8.0
		var out := Vector2(-sin(turn), -cos(turn))
		if [0.5, 1.0].all(func(u: float) -> bool: return _room_for(at + out * CRANE_REACH * u, 1.6)):
			model(Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * CRANE_SIZE), Vector3(at.x, bottom + 2.6 * CRANE_SIZE, at.y)), "forge_crane", Callable(), true)
			return true
	return false


## Is `at` right in the middle of what a golfer sees on walking in?
func _in_first_view(at: Vector2) -> bool:
	for f in _floors:
		if f.has("pad") and String(f.s.dressing).contains("arrival"):
			var q := Transform3D(Basis(Vector3.UP, float(f.s.yaw)), f.pad.tee).affine_inverse() * Vector3(at.x, 0, at.y)
			if q.z < 0.0 and absf(q.x + 1.5) < 5.5 - q.z * 0.03:
				return true
	return false


## Is there `gap` metres of empty lake round `at`?
func _room_for(at: Vector2, gap: float) -> bool:
	for f in _floors:
		if not (f.box as Rect2).grow(gap).has_point(at):
			continue
		if Geometry2D.is_point_in_polygon(at, f.rings[0]) or _gap(f.rings[0], at) < gap:
			return false
	for br in _bridges:
		if Geometry2D.get_closest_point_to_segment(at, Vector2(br[0].x, br[0].z), Vector2(br[1].x, br[1].z)).distance_to(at) < gap:
			return false
	return true
