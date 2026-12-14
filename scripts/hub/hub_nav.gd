extends RefCounted
## Walking distances in the hub (scripts/hub/hub.gd): a flat grid over the
## hall floor with every wall and prop box marked solid, and the shortest way
## round them between two floor points. It answers "how long does it take to
## reach this station", and gives the desktop glide its path.
##
## Plain data (no nodes): built from the hall's bounds and the upright boxes
## that stop walking, each grown by the walker's clearance.

const CELL := 0.2
## Only boxes that reach into this band over the floor stop a walker (beams
## overhead and floor trim do not).
const BODY_LOW := 0.25
const BODY_HIGH := 1.5

var bounds := Rect2()
var grid := AStarGrid2D.new()
var floor_y := 0.0
var size := Vector2i.ZERO


## `rect`: the walkable floor (x, z). `boxes`: [{xf: Transform3D, size: Vector3}],
## box centres and sizes in the same space. `clearance`: how far a walker's
## middle stays from a box.
static func from_boxes(rect: Rect2, boxes: Array, clearance: float, floor_height := 0.0) -> RefCounted:
	var nav: RefCounted = load("res://scripts/hub/hub_nav.gd").new()
	nav._build(rect, boxes, clearance, floor_height)
	return nav


func _build(rect: Rect2, boxes: Array, clearance: float, floor_height: float) -> void:
	bounds = rect
	floor_y = floor_height
	size = Vector2i(maxi(1, int(ceil(rect.size.x / CELL))), maxi(1, int(ceil(rect.size.y / CELL))))
	grid.region = Rect2i(Vector2i.ZERO, size)
	grid.cell_size = Vector2(CELL, CELL)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	for b in boxes:
		var xf: Transform3D = b.xf
		var half: Vector3 = (b.size as Vector3) / 2.0
		# Upright boxes only: the band check uses the box's own height.
		if xf.origin.y + half.y < floor_y + BODY_LOW or xf.origin.y - half.y > floor_y + BODY_HIGH:
			continue
		var inv := xf.affine_inverse()
		var reach := Vector2(half.x, half.z).length() + clearance
		var c0 := cell_of(Vector3(xf.origin.x - reach, 0, xf.origin.z - reach))
		var c1 := cell_of(Vector3(xf.origin.x + reach, 0, xf.origin.z + reach))
		for i in range(maxi(c0.x, 0), mini(c1.x, size.x - 1) + 1):
			for j in range(maxi(c0.y, 0), mini(c1.y, size.y - 1) + 1):
				var p := inv * point_of(Vector2i(i, j), xf.origin.y)
				var d := Vector2(maxf(absf(p.x) - half.x, 0.0), maxf(absf(p.z) - half.z, 0.0)).length()
				if d < clearance:
					grid.set_point_solid(Vector2i(i, j), true)


func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(int(floor((p.x - bounds.position.x) / CELL)), int(floor((p.z - bounds.position.y) / CELL)))


func point_of(c: Vector2i, y := NAN) -> Vector3:
	return Vector3(bounds.position.x + (c.x + 0.5) * CELL, floor_y if is_nan(y) else y, bounds.position.y + (c.y + 0.5) * CELL)


func in_grid(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < size.x and c.y < size.y


## Can a walker stand here?
func is_free(p: Vector3) -> bool:
	var c := cell_of(p)
	return in_grid(c) and not grid.is_point_solid(c)


## The free cell nearest to `c` (itself when free), looking out to `max_rings`
## cells; (-1, -1) when there is none.
func nearest_free(c: Vector2i, max_rings := 12) -> Vector2i:
	c = Vector2i(clampi(c.x, 0, size.x - 1), clampi(c.y, 0, size.y - 1))
	if not grid.is_point_solid(c):
		return c
	var best := Vector2i(-1, -1)
	var best_d := INF
	for r in range(1, max_rings + 1):
		for i in range(c.x - r, c.x + r + 1):
			for j in range(c.y - r, c.y + r + 1):
				if maxi(absi(i - c.x), absi(j - c.y)) != r:
					continue
				var q := Vector2i(i, j)
				if in_grid(q) and not grid.is_point_solid(q):
					var d := Vector2(q - c).length()
					if d < best_d:
						best_d = d
						best = q
		if best.x >= 0:
			return best
	return best


## Straight line clear of every solid cell?
func clear_line(a: Vector3, b: Vector3) -> bool:
	var d := Vector2(b.x - a.x, b.z - a.z)
	var steps := maxi(1, int(ceil(d.length() / (CELL * 0.5))))
	for k in steps + 1:
		var p := a.lerp(b, float(k) / steps)
		var c := cell_of(p)
		if not in_grid(c) or grid.is_point_solid(c):
			return false
	return true


## The shortest way from `from` to `to` on the floor, as corner points (the
## two ends included, pulled straight wherever the line is clear). Empty when
## there is no way. Ends inside a box move to the nearest free floor.
func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var a := nearest_free(cell_of(from))
	var b := nearest_free(cell_of(to))
	if a.x < 0 or b.x < 0:
		return out
	var start := Vector3(from.x, floor_y, from.z) if is_free(from) else point_of(a)
	var goal := Vector3(to.x, floor_y, to.z) if is_free(to) else point_of(b)
	if clear_line(start, goal):
		out.append(start)
		out.append(goal)
		return out
	var ids := grid.get_id_path(a, b)
	if ids.is_empty():
		return out
	var pts: Array[Vector3] = [start]
	for id in ids:
		pts.append(point_of(id))
	pts.append(goal)
	# Pull the string tight. One pull leaves the corners on grid cells, so the
	# pulled line is cut into short pieces and pulled again (forward and back)
	# until it stops getting shorter: corners slide to where the line just
	# clears the boxes.
	var best := _pull(pts)
	for pass_i in 6:
		var again := _pull(_cut(best))
		again.reverse()
		again = _pull(_cut(again))
		again.reverse()
		if _length(again) >= _length(best) - 0.01:
			break
		best = again
	return PackedVector3Array(best)


## From each kept point, jump to the furthest one in sight.
func _pull(pts: Array[Vector3]) -> Array[Vector3]:
	var kept: Array[Vector3] = [pts[0]]
	var i := 0
	while i < pts.size() - 1:
		var j := pts.size() - 1
		while j > i + 1 and not clear_line(pts[i], pts[j]):
			j -= 1
		kept.append(pts[j])
		i = j
	return kept


## The same line with a point every two cells or so.
func _cut(pts: Array[Vector3]) -> Array[Vector3]:
	var cut: Array[Vector3] = [pts[0]]
	for k in range(1, pts.size()):
		var n := maxi(1, int(ceil(pts[k - 1].distance_to(pts[k]) / (CELL * 2.0))))
		for m in range(1, n + 1):
			cut.append(pts[k - 1].lerp(pts[k], float(m) / n))
	return cut


func _length(pts: Array[Vector3]) -> float:
	var total := 0.0
	for k in range(1, pts.size()):
		total += Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).length()
	return total


static func length_of(pts: PackedVector3Array) -> float:
	var total := 0.0
	for k in range(1, pts.size()):
		total += Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).length()
	return total


## Walking distance between two floor points (m); INF when there is no way.
func distance(from: Vector3, to: Vector3) -> float:
	var pts := path(from, to)
	return INF if pts.size() < 2 else length_of(pts)
