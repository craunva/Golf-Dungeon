class_name CurveWall
extends RefCounted
## Freely drawn curved walls (Casey, 2026-12-08: "curved walls I can make
## freely ... that the ball can ride"). A hole object of type "curve_wall":
##   params.points  control points [[dx, dz], ...]: metres from the object's
##                  centre (cell centre + offset), NOT turned by r (like a
##                  freestanding rail's a/b), so turning a clip turns them
##   params.closed  true = a loop (last point joins the first)
##   params.height  how high the wall stands above the floor (m)
##   params.thickness  (m)
##   params.base    the floor height it was drawn on: along its length the wall
##                  sits on the floor nearest that height (so on a bridge it
##                  stays on the deck, under one it stays in the lane)
## The wall runs through every control point along a smooth curve
## (centripetal Catmull-Rom) and follows the floor up and down hills. It is
## one smooth trimesh on the rails' body (rail material: 65% bounce, no
## grip), built like the curve tile's quarter-circle rail, so the ball grinds
## round it without snagging on joints.

const TYPE := "curve_wall"
## Round floor edge (2026-12-08): the same kind of handle loop, but instead
## of a wall it cuts the small floor squares it crosses down to the part
## inside it (Sculpt), so small floor gets truly round edges. Always a loop;
## params.layer picks the small floor layer it cuts (0 ground, 1-3 decks).
const EDGE_TYPE := "floor_edge"
const DEFAULT_HEIGHT := 0.15        # same as the rails (HoleBuilder.WALL_HEIGHT)
const DEFAULT_THICKNESS := 0.08
const MIN_HEIGHT := 0.05
const MAX_HEIGHT := 0.6
const MIN_THICKNESS := 0.04
const MAX_THICKNESS := 0.3
## Spacing of the built curve's facets (m). Small enough that the facets
## read as one smooth curve to the ball.
const STEP := 0.04
## Drawing: stroke points within this distance of the simplified line are
## dropped (m), and control points closer than MIN_GAP are merged.
const SIMPLIFY := 0.035
const MIN_GAP := 0.12
## A stroke that ends this close to where it started becomes a loop.
const CLOSE_GAP := 0.3
const MIN_LENGTH := 0.3
const STRAIGHT_SPAN := 0.25         # keep_straight: longest span between handles (m)
const MAX_POINTS := 96
const SINK := 0.05                  # reaches below the floor so no gap shows on slopes
## Points further than this from the wall's middle are pulled in (m), and a
## span between two points is cut into at most MAX_SPAN_STEPS facets.
const MAX_REACH := 40.0
const MAX_SPAN_STEPS := 600
## Banked curve (Casey, 2026-12-08: "yes like a bobsled turn"): a wall with
## params.bank = 1 or -1 grows a curved felt bank on one side (1 = left of the
## drawing direction, the curve's normal) that rises from the floor, flat at
## its foot, up to vertical against the wall. params.bank_height and
## params.bank_width size it; the wall then stands BANK_LIP above the bank's
## top. Open ends taper over BANK_TAPER so the ball rolls on and off it.
const BANK_HEIGHT := 0.25
const BANK_WIDTH := 0.45
const MIN_BANK_HEIGHT := 0.1
const MAX_BANK_HEIGHT := 0.5
const MIN_BANK_WIDTH := 0.2
const MAX_BANK_WIDTH := 1.0
const BANK_LIP := 0.05
const BANK_TAPER := 0.5
## The bank's foot sits this far under the floor, so the ball meets the
## floor, not an edge, where the bank begins.
const BANK_SINK := 0.003
const BANK_STEPS := 10                 # facets across the bank


static func is_wall(o: Dictionary) -> bool:
	return o.get("type", "") == TYPE


static func is_edge(o: Dictionary) -> bool:
	return o.get("type", "") == EDGE_TYPE


## A wall or a round edge: both are handle curves edited the same way.
static func is_curve(o: Dictionary) -> bool:
	return is_wall(o) or is_edge(o)


static func centre(o: Dictionary) -> Vector2:
	var params: Dictionary = o.get("params", {})
	var off: Array = params.get("offset", [0, 0])
	var local := Vector2(float(off[0]), float(off[1])) if off.size() >= 2 else Vector2.ZERO
	return Vector2(o.x, o.z) * TileCatalog.CELL + TileCatalog.rotate_point(local, o.get("r", 0))


## Control points in hole metres.
static func control_points(o: Dictionary) -> PackedVector2Array:
	var c := centre(o)
	var out := PackedVector2Array()
	var raw: Variant = (o.get("params", {}) as Dictionary).get("points", [])
	if not (raw is Array):
		return out
	# Hole files are untrusted: at most MAX_POINTS, within MAX_REACH.
	for p in (raw as Array).slice(0, MAX_POINTS):
		if p is Array and (p as Array).size() >= 2 and (p[0] is float or p[0] is int) and (p[1] is float or p[1] is int):
			out.append(c + Vector2(clampf(float(p[0]), -MAX_REACH, MAX_REACH), clampf(float(p[1]), -MAX_REACH, MAX_REACH)))
	return out


static func is_closed(o: Dictionary) -> bool:
	return is_edge(o) or bool((o.get("params", {}) as Dictionary).get("closed", false))


## A round edge's outline as a polygon (no repeated end point).
static func outline(o: Dictionary, step := 0.05) -> PackedVector2Array:
	var s := samples(o, step)
	if s.size() > 2 and s[0].distance_to(s[s.size() - 1]) < 1e-4:
		s.remove_at(s.size() - 1)
	return s


## How high the wall stands above the floor (on a banked wall, at least
## BANK_LIP above the bank's top).
static func height_of(o: Dictionary) -> float:
	var h := clampf(float((o.get("params", {}) as Dictionary).get("height", DEFAULT_HEIGHT)), MIN_HEIGHT, MAX_HEIGHT)
	if bank_side(o) != 0:
		h = maxf(h, bank_height_of(o) + BANK_LIP)
	return h


## Which side the bank is on: 1 left of the drawing direction, -1 right, 0 none.
static func bank_side(o: Dictionary) -> int:
	if not is_wall(o):
		return 0
	var b: Variant = (o.get("params", {}) as Dictionary).get("bank", 0)
	if not (b is int or b is float):
		return 0
	return signi(int(b))


static func bank_height_of(o: Dictionary) -> float:
	return clampf(float((o.get("params", {}) as Dictionary).get("bank_height", BANK_HEIGHT)), MIN_BANK_HEIGHT, MAX_BANK_HEIGHT)


static func bank_width_of(o: Dictionary) -> float:
	return clampf(float((o.get("params", {}) as Dictionary).get("bank_width", BANK_WIDTH)), MIN_BANK_WIDTH, MAX_BANK_WIDTH)


## The side a bobsled turn banks on: towards the middle of the turn (the wall
## on the outside, the bank between it and the track). A loop banks inwards.
static func auto_bank_side(o: Dictionary) -> int:
	var s := samples(o, 0.1)
	var turn := 0.0
	for i in range(1, s.size() - 1):
		var a := s[i] - s[i - 1]
		var b := s[i + 1] - s[i]
		if a.length() > 1e-5 and b.length() > 1e-5:
			turn += a.angle_to(b)
	if is_closed(o) and s.size() > 3:
		var a := s[s.size() - 1] - s[s.size() - 2]
		var b := s[1] - s[0]
		if a.length() > 1e-5 and b.length() > 1e-5:
			turn += a.angle_to(b)
	return -1 if turn < 0.0 else 1


static func thickness_of(o: Dictionary) -> float:
	return clampf(float((o.get("params", {}) as Dictionary).get("thickness", DEFAULT_THICKNESS)), MIN_THICKNESS, MAX_THICKNESS)


## The wall's centre line in hole metres, sampled about every `step` metres.
static func samples(o: Dictionary, step := STEP) -> PackedVector2Array:
	return spline(control_points(o), is_closed(o), step)


## A smooth curve through every point (centripetal Catmull-Rom: no loops or
## overshoot at sharp turns). Open ends are extended by reflection. A closed
## curve repeats its first point at the end.
static func spline(pts: PackedVector2Array, closed: bool, step := STEP) -> PackedVector2Array:
	var n := pts.size()
	if n < 2:
		return pts.duplicate()
	if closed and n < 3:
		closed = false
	var get_p := func(i: int) -> Vector2:
		if closed:
			return pts[posmod(i, n)]
		if i < 0:
			return pts[0] * 2.0 - pts[1]
		if i >= n:
			return pts[n - 1] * 2.0 - pts[n - 2]
		return pts[i]
	var out := PackedVector2Array()
	var segs := n if closed else n - 1
	for i in segs:
		var p0: Vector2 = get_p.call(i - 1)
		var p1: Vector2 = get_p.call(i)
		var p2: Vector2 = get_p.call(i + 1)
		var p3: Vector2 = get_p.call(i + 2)
		var count := clampi(ceili(p1.distance_to(p2) / step), 1, MAX_SPAN_STEPS)
		for k in count:
			out.append(_catmull(p0, p1, p2, p3, float(k) / count))
	out.append(pts[0] if closed else pts[n - 1])
	return out


static func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	# Centripetal parameterisation (alpha 0.5), Barry-Goldman evaluation.
	var t0 := 0.0
	var t1 := t0 + maxf(sqrt(p0.distance_to(p1)), 1e-4)
	var t2 := t1 + maxf(sqrt(p1.distance_to(p2)), 1e-4)
	var t3 := t2 + maxf(sqrt(p2.distance_to(p3)), 1e-4)
	var u := lerpf(t1, t2, t)
	var a1 := p0 * ((t1 - u) / (t1 - t0)) + p1 * ((u - t0) / (t1 - t0))
	var a2 := p1 * ((t2 - u) / (t2 - t1)) + p2 * ((u - t1) / (t2 - t1))
	var a3 := p2 * ((t3 - u) / (t3 - t2)) + p3 * ((u - t2) / (t3 - t2))
	var b1 := a1 * ((t2 - u) / (t2 - t0)) + a2 * ((u - t0) / (t2 - t0))
	var b2 := a2 * ((t3 - u) / (t3 - t1)) + a3 * ((u - t1) / (t3 - t1))
	return b1 * ((t2 - u) / (t2 - t1)) + b2 * ((u - t1) / (t2 - t1))


## Straight pieces along the wall (for the planner): [[a, b], ...].
static func segments(o: Dictionary, step := 0.1) -> Array:
	var s := samples(o, step)
	var out := []
	for i in s.size() - 1:
		out.append([s[i], s[i + 1]])
	return out


## Distance from a point to the wall's centre line (m).
static func distance_to(o: Dictionary, p: Vector2) -> float:
	var s := samples(o, 0.1)
	if s.size() == 1:
		return s[0].distance_to(p)
	var best := INF
	for i in s.size() - 1:
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, s[i], s[i + 1]).distance_to(p))
	return best


static func length_of(o: Dictionary) -> float:
	var s := samples(o, 0.1)
	var d := 0.0
	for i in s.size() - 1:
		d += s[i].distance_to(s[i + 1])
	return d


# --- Turning a drawn stroke into control points -------------------------------

## Control points for a freehand stroke: Ramer-Douglas-Peucker within
## SIMPLIFY, then points closer than MIN_GAP merged. {points, closed}, or {}
## when the stroke is too short.
static func from_stroke(stroke: PackedVector2Array) -> Dictionary:
	if stroke.size() < 2:
		return {}
	var total := 0.0
	for i in stroke.size() - 1:
		total += stroke[i].distance_to(stroke[i + 1])
	if total < MIN_LENGTH:
		return {}
	var closed := stroke.size() > 4 and stroke[0].distance_to(stroke[stroke.size() - 1]) <= CLOSE_GAP and total > CLOSE_GAP * 4
	var pts := simplify(stroke, SIMPLIFY)
	var kept := PackedVector2Array([pts[0]])
	for i in range(1, pts.size()):
		var last := i == pts.size() - 1
		if pts[i].distance_to(kept[kept.size() - 1]) >= MIN_GAP:
			kept.append(pts[i])
		elif last and not closed:
			kept[kept.size() - 1] = pts[i] if kept.size() > 1 else kept[0]
			if kept.size() == 1:
				kept.append(pts[i])
	if closed:
		# The loop joins itself: drop an end point sitting on the start.
		while kept.size() > 3 and kept[kept.size() - 1].distance_to(kept[0]) < MIN_GAP * 1.5:
			kept.remove_at(kept.size() - 1)
		if kept.size() < 3:
			closed = false
	if kept.size() < 2:
		return {}
	if kept.size() > MAX_POINTS:
		var thin := PackedVector2Array()
		for i in MAX_POINTS:
			thin.append(kept[int(float(i) / (MAX_POINTS - 1) * (kept.size() - 1))])
		kept = thin
	return {"points": kept, "closed": closed}


## Extra handles along long spans (at most `span` apart), taken from the
## drawn line `source` itself (where it is given) or the straight span, so the
## smooth curve keeps a drawn straight line straight instead of bowing it out
## between two far apart handles (a half shape's flat side, 2026-12-09), and a
## gentle curve stays on the drawn line. `pts` are points of `source` (as
## simplify keeps them) or any points when there is no source.
static func keep_straight(pts: PackedVector2Array, closed: bool, span := STRAIGHT_SPAN, source := PackedVector2Array()) -> PackedVector2Array:
	var n := pts.size()
	var out := PackedVector2Array()
	var segs := n if closed and n >= 3 else n - 1
	var at := 0      # where in source the last kept point was found
	for i in n:
		out.append(pts[i])
		if i >= segs:
			continue
		var a := pts[i]
		var b := pts[(i + 1) % n]
		# The drawn path from a to b, when it is there.
		var path := PackedVector2Array()
		if source.size() > 2:
			var ia := -1
			for k in range(at, source.size()):
				if source[k].is_equal_approx(a):
					ia = k
					break
			if ia >= 0:
				at = ia
				path.append(a)
				var k2 := ia + 1
				while k2 < source.size() + (1 if closed else 0):
					var q := source[k2 % source.size()]
					path.append(q)
					if q.is_equal_approx(b):
						break
					k2 += 1
				if not path[path.size() - 1].is_equal_approx(b):
					path = PackedVector2Array()
		if path.size() < 2:
			path = PackedVector2Array([a, b])
		var total := 0.0
		for k in path.size() - 1:
			total += path[k].distance_to(path[k + 1])
		var count := ceili(total / span)
		if count < 2:
			continue
		var step := total / count
		var walked := 0.0
		var next := step
		for k in path.size() - 1:
			var d := path[k].distance_to(path[k + 1])
			while next < walked + d - 1e-6 and next < total - step * 0.5:
				out.append(path[k].lerp(path[k + 1], (next - walked) / d))
				next += step
			walked += d
	return out


static func simplify(pts: PackedVector2Array, tol: float) -> PackedVector2Array:
	if pts.size() < 3:
		return pts.duplicate()
	var keep := PackedByteArray()
	keep.resize(pts.size())
	keep[0] = 1
	keep[pts.size() - 1] = 1
	var stack := [[0, pts.size() - 1]]
	while not stack.is_empty():
		var span: Array = stack.pop_back()
		var a: int = span[0]
		var b: int = span[1]
		var far := -1.0
		var at := -1
		for i in range(a + 1, b):
			var d := Geometry2D.get_closest_point_to_segment(pts[i], pts[a], pts[b]).distance_to(pts[i])
			if d > far:
				far = d
				at = i
		if at >= 0 and far > tol:
			keep[at] = 1
			stack.append([a, at])
			stack.append([at, b])
	var out := PackedVector2Array()
	for i in pts.size():
		if keep[i] == 1:
			out.append(pts[i])
	return out


## Control points (hole metres) -> the params' points list relative to `c`.
static func relative(points: PackedVector2Array, c: Vector2) -> Array:
	var out := []
	for p in points:
		out.append([snappedf(p.x - c.x, 0.001), snappedf(p.y - c.y, 0.001)])
	return out


## Where to put the object: the middle of the points' bounding box.
static func middle(points: PackedVector2Array) -> Vector2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in points:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	return (lo + hi) / 2.0


## Tile cells the wall passes through (for the workshop's piece rebuilds).
static func cells(o: Dictionary) -> Array[Vector2i]:
	var seen := {}
	for p in samples(o, 0.25):
		seen[Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))] = true
	var out: Array[Vector2i] = []
	out.assign(seen.keys())
	return out


# --- Building -------------------------------------------------------------------

## The floor at p nearest the wall's own height: the highest floor no more
## than 0.3 m above `ref`, else the lowest one. NAN where there is none.
static func floor_near(layout: HoleLayout, layers: Array, p: Vector2, ref: float) -> float:
	var cands: Array[float] = []
	var t := layout.tile_at_point(p)
	if t >= 0:
		var fh := HoleLayout.floor_height(layout.hole.tiles[t], p)
		if not is_nan(fh):
			cands.append(fh)
	for sc in layers:
		var s: float = (sc as Sculpt).height_at(p)
		if not is_nan(s):
			cands.append(s)
	if cands.is_empty():
		return NAN
	var best := NAN
	for h in cands:
		if h <= ref + 0.3 and (is_nan(best) or h > best):
			best = h
	if is_nan(best):
		best = cands.min()
	return best


## Floor heights under the samples (gaps filled from the neighbours, or the
## wall's base where there is no floor at all).
static func floor_heights(o: Dictionary, s: PackedVector2Array, layout: HoleLayout, layers: Array) -> PackedFloat32Array:
	var ref := HoleBuilder.object_base(o)
	var ys := PackedFloat32Array()
	ys.resize(s.size())
	var last := NAN
	var missing: Array[int] = []
	for i in s.size():
		var y := floor_near(layout, layers, s[i], ref)
		if is_nan(y):
			missing.append(i)
			ys[i] = NAN
		else:
			ys[i] = y
			last = y
	if not missing.is_empty():
		for i in missing:
			# Nearest sample with floor, else the base.
			var fill := ref
			for d in range(1, s.size()):
				if i - d >= 0 and not is_nan(ys[i - d]):
					fill = ys[i - d]
					break
				if i + d < s.size() and not is_nan(ys[i + d]):
					fill = ys[i + d]
					break
			ys[i] = fill
	return ys


## Build the wall: collision (one trimesh, both sides) on `body` and a stone
## mesh. `layers` = Sculpt.all(hole) (or [] for no small floor).
static func build(body: StaticBody3D, o: Dictionary, layout: HoleLayout, layers: Array, theme: HoleTheme) -> void:
	var s := samples(o)
	if s.size() < 2:
		return
	var closed := is_closed(o)
	if closed and s.size() > 2 and s[0].distance_to(s[s.size() - 1]) < 1e-4:
		s.remove_at(s.size() - 1)   # the loop wraps instead
	var n := s.size()
	var ys := floor_heights(o, s, layout, layers)
	var half := thickness_of(o) / 2.0
	var h := height_of(o)
	# Left and right outlines (offset along the curve's normal).
	var left: Array[Vector3] = []
	var right: Array[Vector3] = []
	var tops: Array[float] = []
	var bots: Array[float] = []
	for i in n:
		var prev: Vector2 = s[posmod(i - 1, n)] if closed else s[maxi(i - 1, 0)]
		var next: Vector2 = s[posmod(i + 1, n)] if closed else s[mini(i + 1, n - 1)]
		var t := (next - prev).normalized()
		if t == Vector2.ZERO:
			t = Vector2.RIGHT
		var nrm := Vector2(-t.y, t.x)
		var l := s[i] + nrm * half
		var r := s[i] - nrm * half
		left.append(Vector3(l.x, 0, l.y))
		right.append(Vector3(r.x, 0, r.y))
		bots.append(ys[i] - SINK)
		tops.append(ys[i] + h)
	var faces := PackedVector3Array()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, inside: Vector3) -> void:
		HoleBuilder._quad(st, a, b, c, d, inside)
		faces.append_array(PackedVector3Array([a, b, c, a, c, d]))
	var segs := n if closed else n - 1
	for i in segs:
		var j := (i + 1) % n
		var mid := (Vector3(s[i].x, 0, s[i].y) + Vector3(s[j].x, 0, s[j].y)) / 2.0
		mid.y = (bots[i] + tops[i] + bots[j] + tops[j]) / 4.0
		var lb0 := left[i] + Vector3.UP * bots[i]
		var lt0 := left[i] + Vector3.UP * tops[i]
		var lb1 := left[j] + Vector3.UP * bots[j]
		var lt1 := left[j] + Vector3.UP * tops[j]
		var rb0 := right[i] + Vector3.UP * bots[i]
		var rt0 := right[i] + Vector3.UP * tops[i]
		var rb1 := right[j] + Vector3.UP * bots[j]
		var rt1 := right[j] + Vector3.UP * tops[j]
		quad.call(lb0, lb1, lt1, lt0, mid)    # left face
		quad.call(rb0, rb1, rt1, rt0, mid)    # right face
		quad.call(lt0, lt1, rt1, rt0, mid - Vector3.UP * h)   # top
	if not closed:
		for e in [[0, 1], [n - 1, n - 2]]:
			var i: int = e[0]
			var inside := (Vector3(s[e[1]].x, 0, s[e[1]].y) + Vector3(s[i].x, 0, s[i].y)) / 2.0
			inside.y = (bots[i] + tops[i]) / 2.0
			quad.call(left[i] + Vector3.UP * bots[i], right[i] + Vector3.UP * bots[i],
					right[i] + Vector3.UP * tops[i], left[i] + Vector3.UP * tops[i], inside)
	faces.append_array(_lip_faces(left, right, s, ys, closed, layout, layers))
	if bank_side(o) != 0:
		_build_bank(body, o, s, ys, closed, layout, layers, theme)
	var cs := CollisionShape3D.new()
	cs.name = "CurveWallShape"
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	cs.shape = shape
	body.add_child(cs)
	if theme.tile_kit:
		for stones in TileKit.path_rail(TileKit.Line.new(s, ys, closed), half * 2.0, h):
			body.add_child(stones)
		return
	var mi := MeshInstance3D.new()
	mi.name = "CurveWall"
	mi.set_meta("piece", "CurveWall")
	mi.mesh = HoleBuilder.kept_mesh(st)
	mi.material_override = theme.rail_material(1)
	body.add_child(mi)


## Where the floor ends just behind a wall, the lip left there could hold a
## ball that came over the wall or round its open end, and no putt ever got it
## out again (Casey, 2026-12-26, The Club Forge's hole 12). An unseen steep
## slope covers a lip narrower than LIP_MAX: a ball drops off it and goes back
## to where it was hit from, and at an open end it closes the way round.
const LIP_MAX := 0.12
const LIP_RISE := 0.07
const LIP_EVERY := 3                # samples between two looks at the floor

static func _lip_faces(left: Array[Vector3], right: Array[Vector3], s: PackedVector2Array, ys: PackedFloat32Array, closed: bool, layout: HoleLayout, layers: Array) -> PackedVector3Array:
	var n := s.size()
	var marks: Array[int] = []
	for i in range(0, n, LIP_EVERY):
		marks.append(i)
	if marks[-1] != n - 1:
		marks.append(n - 1)
	if closed:
		marks.append(0)
	# The lip's width at each mark, on either side; -1 = open floor or none.
	var wide: Array = [[], []]
	for i in marks:
		var w: Array[float] = []
		for face in [left[i], right[i]]:
			var from := Vector2(face.x, face.z)
			w.append(_lip_width(from, (from - s[i]).normalized(), ys[i], layout, layers))
		# Only the back of a wall: its other side is floor to play on.
		wide[0].append(w[0] if w[1] == INF else -1.0)
		wide[1].append(w[1] if w[0] == INF else -1.0)
	var out := PackedVector3Array()
	for sd in 2:
		var face: Array[Vector3] = left if sd == 0 else right
		var foot := func(k: int) -> Vector3:
			var i: int = marks[k]
			var away := Vector2(face[i].x, face[i].z) - s[i]
			var p := Vector2(face[i].x, face[i].z) + away.normalized() * (float(wide[sd][k]) + 0.01)
			return Vector3(p.x, ys[i] - 0.005, p.y)
		var is_lip := func(k: int) -> bool:
			return k >= 0 and k < marks.size() and wide[sd][k] >= 0.0 and wide[sd][k] != INF
		for k in marks.size():
			if not is_lip.call(k):
				continue
			var top := face[marks[k]] + Vector3.UP * (ys[marks[k]] + LIP_RISE)
			var low: Vector3 = foot.call(k)
			if is_lip.call(k + 1):
				var top2 := face[marks[k + 1]] + Vector3.UP * (ys[marks[k + 1]] + LIP_RISE)
				var low2: Vector3 = foot.call(k + 1)
				out.append_array(PackedVector3Array([top, top2, low2, top, low2, low]))
			if is_lip.call(k - 1) != is_lip.call(k + 1):
				out.append_array(PackedVector3Array([top, low, face[marks[k]] + Vector3.UP * (ys[marks[k]] - 0.005)]))
	return out


## How far the floor goes on from a wall's face: INF past LIP_MAX.
static func _lip_width(from: Vector2, away: Vector2, y: float, layout: HoleLayout, layers: Array) -> float:
	var there := func(d: float) -> bool:
		var f := floor_near(layout, layers, from + away * d, y)
		return not is_nan(f) and f > y - 0.03
	if there.call(LIP_MAX):
		return INF
	var lo := 0.0
	var hi := LIP_MAX
	for i in 5:
		var mid := (lo + hi) / 2.0
		if there.call(mid):
			lo = mid
		else:
			hi = mid
	return hi


## Bank widths along the samples, narrowed where the bank lies on the inside
## of a turn tighter than it is wide (it would fold over itself there).
static func _bank_widths(s: PackedVector2Array, closed: bool, side: int, width: float, half: float) -> PackedFloat32Array:
	var n := s.size()
	var cap := PackedFloat32Array()
	cap.resize(n)
	for i in n:
		cap[i] = width
		if not closed and (i == 0 or i == n - 1):
			continue
		var a := s[i] - s[posmod(i - 1, n)]
		var b := s[posmod(i + 1, n)] - s[i]
		var ds := (a.length() + b.length()) / 2.0
		if ds < 1e-5 or a.length() < 1e-5 or b.length() < 1e-5:
			continue
		var k := a.angle_to(b) / ds     # > 0: turning left, towards the normal
		if k * side > 1e-4:
			cap[i] = clampf(0.85 / absf(k) - half, 0.08, width)
	# Spread each narrowing to its neighbours, then smooth it.
	var reach := 6
	var w := PackedFloat32Array()
	w.resize(n)
	for i in n:
		var m := cap[i]
		for d in range(-reach, reach + 1):
			var j := i + d
			if closed:
				j = posmod(j, n)
			elif j < 0 or j >= n:
				continue
			m = minf(m, cap[j])
		w[i] = m
	for pass_i in 3:
		var nw := w.duplicate()
		for i in n:
			var lo := posmod(i - 1, n) if closed else maxi(i - 1, 0)
			var hi := posmod(i + 1, n) if closed else mini(i + 1, n - 1)
			nw[i] = minf(w[i], (w[lo] + w[i] * 2.0 + w[hi]) / 4.0)
		w = nw
	return w


## The felt bank: one curved sheet from the floor up to the wall's face, on
## its own body (no bounce, no friction: the felt drag comes from ball.gd,
## like the kicker's slope).
static func _build_bank(walls: StaticBody3D, o: Dictionary, s: PackedVector2Array, ys: PackedFloat32Array, closed: bool, layout: HoleLayout, layers: Array, theme: HoleTheme) -> void:
	var n := s.size()
	if n < 2:
		return
	var side := bank_side(o)
	var half := thickness_of(o) / 2.0
	var hb := bank_height_of(o)
	var widths := _bank_widths(s, closed, side, bank_width_of(o), half)
	# Taper towards open ends.
	var along := PackedFloat32Array([0.0])
	for i in range(1, n):
		along.append(along[i - 1] + s[i].distance_to(s[i - 1]))
	var total := along[n - 1]
	var taper := minf(BANK_TAPER, total / 2.0)
	var ref := HoleBuilder.object_base(o)
	var grid: Array = []     # grid[i][k]: Vector3, k = 0 at the foot
	var dirs: Array[Vector2] = []
	for i in n:
		var prev: Vector2 = s[posmod(i - 1, n)] if closed else s[maxi(i - 1, 0)]
		var next: Vector2 = s[posmod(i + 1, n)] if closed else s[mini(i + 1, n - 1)]
		var t := (next - prev).normalized()
		if t == Vector2.ZERO:
			t = Vector2.RIGHT
		var d := Vector2(-t.y, t.x) * side      # from the wall towards the track
		dirs.append(d)
		var f := 1.0
		if not closed and taper > 1e-4:
			f = smoothstep(0.0, taper, minf(along[i], total - along[i]))
		var w := widths[i]
		var face := s[i] + d * (half - 0.01)    # a little inside the wall
		var y_out := ys[i]
		var y_in := floor_near(layout, layers, face + d * w, ref)
		if is_nan(y_in) or absf(y_in - y_out) > 0.3:
			y_in = y_out
		var row: Array[Vector3] = []
		for k in BANK_STEPS + 1:
			var th := float(k) / BANK_STEPS * PI / 2.0
			var dist := w * (1.0 - sin(th))
			var p := face + d * dist
			var y := lerpf(y_out, y_in, dist / w) + f * hb * (1.0 - cos(th)) - BANK_SINK
			row.append(Vector3(p.x, y, p.y))
		grid.append(row)
	var faces := PackedVector3Array()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := n if closed else n - 1
	for i in segs:
		var j := (i + 1) % n
		var a_row: Array = grid[i]
		var b_row: Array = grid[j]
		var back := -(dirs[i] + dirs[j]).normalized() * 0.05
		for k in BANK_STEPS:
			var a: Vector3 = a_row[k]
			var b: Vector3 = b_row[k]
			var c: Vector3 = b_row[k + 1]
			var e: Vector3 = a_row[k + 1]
			var inside := (a + b + c + e) / 4.0 + Vector3(back.x, -0.05, back.y)
			HoleBuilder._quad(st, a, b, c, e, inside)
			faces.append_array(PackedVector3Array([a, b, c, a, c, e]))
	var bank := StaticBody3D.new()
	bank.name = "Bank"
	var phys := PhysicsMaterial.new()
	phys.friction = 0.0
	phys.bounce = 0.0
	bank.physics_material_override = phys
	walls.add_child(bank)
	var cs := CollisionShape3D.new()
	cs.name = "BankShape"
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	cs.shape = shape
	bank.add_child(cs)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "BankFelt"
	mi.mesh = HoleBuilder.kept_mesh(st)
	mi.material_override = HoleBuilder.felt_material(theme)   # same felt as the floor (Casey, 2026-12-12)
	bank.add_child(mi)
