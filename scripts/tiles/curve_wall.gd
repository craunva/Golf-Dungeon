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
const MAX_POINTS := 96
const SINK := 0.05                  # reaches below the floor so no gap shows on slopes
## Points further than this from the wall's middle are pulled in (m), and a
## span between two points is cut into at most MAX_SPAN_STEPS facets.
const MAX_REACH := 40.0
const MAX_SPAN_STEPS := 600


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


static func height_of(o: Dictionary) -> float:
	return clampf(float((o.get("params", {}) as Dictionary).get("height", DEFAULT_HEIGHT)), MIN_HEIGHT, MAX_HEIGHT)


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
	var cs := CollisionShape3D.new()
	cs.name = "CurveWallShape"
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.name = "CurveWall"
	mi.mesh = HoleBuilder.kept_mesh(st)
	mi.material_override = theme.material("stone_light", 1)
	body.add_child(mi)
