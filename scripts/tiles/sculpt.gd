class_name Sculpt
extends RefCounted
## The sculpt layer (builder phase 2b): small floor squares on a fine grid laid
## over the 2 m tile grid, for intricate creator-made holes. The generator
## never makes them.
##
## Fine grid: squares of Q = 0.25 m (8 along a tile edge). Square (x, z) covers
## x*Q .. (x+1)*Q and z*Q .. (z+1)*Q in hole metres, so tile cell k spans fine
## squares 8k-4 .. 8k+3. Each square stores its own four corner heights in
## metres (nw, ne, se, sw), so slopes can be pulled point by point later.
## Layer 0 squares are solid stone down to the hole's base. Squares on layer
## 1-3 are bridge decks: slabs DECK_THICKNESS thick, so floor can pass under
## them. One square per (x, z) per layer; each Sculpt instance reads one layer
## (`Sculpt.new(hole, layer)`), and squares on different layers join where
## their edges meet at the same height (edge kind "cross"), so a bridge can
## land on raised floor.
##
## Joins and rails: two squares side by side join when their shared edge has
## the same heights (within JOIN_TOLERANCE); an edge facing tile floor at the
## same height joins it. Squares get NO rails by default (Casey, 2026-11-29):
## an edge has a thin rail only where one is placed by hand (`sculpt_rails`,
## on either side of the edge), so other outside edges are drops. A rail on a
## shared edge splits the join. A tile's open side joins the squares beyond
## it; where they cover only part of it the tile keeps its rail on the rest.

const Q := 0.25
const PER_CELL := 8
const JOIN_TOLERANCE := 0.02
const RAIL_THICKNESS := 0.06
## Corner order and the corners on each edge, as [low end, high end] along the
## edge's axis (x for n/s, z for e/w), so facing edges compare directly.
const NW := 0
const NE := 1
const SE := 2
const SW := 3
const EDGE_CORNERS := {"n": [NW, NE], "s": [SW, SE], "w": [NW, SW], "e": [NE, SE]}
## Half squares: the corner named by `cut` is cut off along the diagonal
## between its two neighbouring corners, so freehand fills get 45 degree
## edges instead of 25 cm stair steps. The diagonal is edge "x" (it can carry
## a rail like any edge; nothing joins across it).
const CUTS := ["nw", "ne", "se", "sw"]
## Bridge decks: slab thickness, and the clear space needed under a deck
## (from the floor below to the deck's underside) so a ball and putter fit.
const DECK_THICKNESS := 0.15
const HEADROOM := 0.25

var hole: HoleData
var layer := 0
## Vector2i(x, z) -> index into hole.sculpt (this layer only)
var index := {}
var _others: Array = []
var _reg_cache := {}
## For building the workshop model in pieces: squares and (unmerged) rails
## per tile cell, worked out once per Sculpt.
var _by_cell := {}
var _rails_by_cell := {}
var _rails_done := false


## Squares of this layer in the given tile cells.
func squares_in(only: Dictionary) -> Array[Vector2i]:
	if _by_cell.is_empty():
		for c in index:
			(_by_cell.get_or_add(cell_of_fine(c), []) as Array).append(c)
	var out: Array[Vector2i] = []
	for cell in only:
		out.append_array(_by_cell.get(cell, []))
	return out


## Placed rails (one per square edge) for squares in the given tile cells.
func rails_in(layout: HoleLayout, only: Dictionary) -> Array[Dictionary]:
	if not _rails_done:
		_rails_done = true
		for r in rails(layout, false):
			(_rails_by_cell.get_or_add(cell_of_fine(r.sq), []) as Array).append(r)
	var out: Array[Dictionary] = []
	for cell in only:
		for r in _rails_by_cell.get(cell, []):
			out.append(r)
	return out


## Placed rails on this layer: Vector3i(x, z, dir) -> true (dir 0-3 = n e s w, 4 = x).
var _rail_set := {}
## Round floor edges on this layer (CurveWall.EDGE_TYPE objects): each cuts
## every square it crosses down to the part inside it. Squares wholly inside
## or wholly outside an edge are left alone. `_clip` = {square: [polygons
## in hole metres]} for the squares an edge cuts (worked out on first use).
var _edges: Array[PackedVector2Array] = []
var _clip := {}
var _clip_done := false


func _init(h: HoleData, layer_ := 0) -> void:
	hole = h
	layer = layer_
	for i in h.sculpt.size():
		var s: Dictionary = h.sculpt[i]
		if int(s.get("layer", 0)) == layer:
			index[Vector2i(s.x, s.z)] = i
	for e in h.sculpt_rails:
		if int(e.get("layer", 0)) == layer:
			_rail_set[Vector3i(e.x, e.z, _dir_index(e.d))] = true
	for o in h.objects:
		if CurveWall.is_edge(o) and int((o.get("params", {}) as Dictionary).get("layer", 0)) == layer:
			var poly := CurveWall.outline(o)
			if poly.size() >= 3:
				_edges.append(poly)


## The floor polygon of a square before any round edge (a half square's triangle).
func base_polygon(c: Vector2i) -> PackedVector2Array:
	var cs := corners(c)
	var out := PackedVector2Array()
	for k in floor_corners(c):
		out.append(cs[k])
	return out


## The polygons a round edge cuts a square down to, or [] when no edge cuts it.
func clip_of(c: Vector2i) -> Array:
	if not _clip_done:
		_compute_clips()
	return _clip.get(c, [])


func is_clipped(c: Vector2i) -> bool:
	return not clip_of(c).is_empty()


func _compute_clips() -> void:
	_clip_done = true
	# Per square, what each edge leaves of it. A square inside any edge stays
	# whole; one that edges only cross keeps what lies inside any of them
	# (the union), so two round shapes meeting along a line (a mirrored
	# half pasted against the other, 2026-12-09) do not cut each other's
	# squares down to slivers.
	var parts := {}      # cell -> Array of pieces, or true when wholly inside an edge
	for poly in _edges:
		var box := Rect2(poly[0], Vector2.ZERO)
		for q in poly:
			box = box.expand(q)
		# Only squares the edge's line runs through (or touches) need cutting;
		# any other is wholly in or out, as its middle is. (Cutting them all
		# held a chapter's start up for seconds.)
		var near := {}
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			for z in range(floori((minf(a.y, b.y) - 0.001) / Q), floori((maxf(a.y, b.y) + 0.001) / Q) + 1):
				for x in range(floori((minf(a.x, b.x) - 0.001) / Q), floori((maxf(a.x, b.x) + 0.001) / Q) + 1):
					near[Vector2i(x, z)] = true
		for z in range(floori(box.position.y / Q) - 1, ceili(box.end.y / Q) + 1):
			for x in range(floori(box.position.x / Q) - 1, ceili(box.end.x / Q) + 1):
				var c := Vector2i(x, z)
				if not has(c) or parts.get(c, null) is bool:
					continue
				if not near.has(c):
					if Geometry2D.is_point_in_polygon((Vector2(c) + Vector2(0.5, 0.5)) * Q, poly):
						parts[c] = true
					continue
				var sh := base_polygon(c)
				var area0 := _area(sh)
				var cut: Array = []
				var area1 := 0.0
				for piece in Geometry2D.intersect_polygons(sh, poly):
					if _area(piece) > 1e-6:
						cut.append(piece)
						area1 += _area(piece)
				if cut.is_empty():
					continue   # wholly outside this edge
				if area1 >= area0 - 1e-6:
					parts[c] = true   # wholly inside: not cut
					continue
				(parts.get_or_add(c, []) as Array).append(cut)
	for c in parts:
		if parts[c] is bool:
			continue
		var sets: Array = parts[c]
		var out: Array = sets[0]
		for k in range(1, sets.size()):
			out = _union(out, sets[k])
		if _area_of(out) >= _area(base_polygon(c)) - 1e-6:
			continue
		_clip[c] = out


## The union of two lists of pieces (outer outlines only).
static func _union(a: Array, b: Array) -> Array:
	var out: Array = a.duplicate()
	for piece in b:
		var merged := false
		for i in out.size():
			var m := Geometry2D.merge_polygons(out[i], piece)
			if m.size() == 1:
				out[i] = m[0]
				merged = true
				break
			if m.size() > 1:
				# Touching or overlapping with a hole: keep the outer outline
				# (the biggest), drop holes (they wind the other way).
				var big := 0
				for j in m.size():
					if _area(m[j]) > _area(m[big]):
						big = j
				var cw := Geometry2D.is_polygon_clockwise(m[big])
				var keep: Array = []
				for j in m.size():
					if Geometry2D.is_polygon_clockwise(m[j]) == cw:
						keep.append(m[j])
				if keep.size() == 1:
					out[i] = keep[0]
					merged = true
					break
		if not merged:
			out.append(piece)
	return out


static func _area_of(pieces: Array) -> float:
	var a := 0.0
	for p in pieces:
		a += _area(p)
	return a


static func _area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i + 1) % poly.size()]
		a += p.x * q.y - q.x * p.y
	return absf(a) / 2.0


static func _dir_index(d: String) -> int:
	return 4 if d == "x" else TileCatalog.DIRS.find(d)


## Is a rail placed on this side of this square (from this square)?
func rail_here(c: Vector2i, d: String) -> bool:
	return _rail_set.has(Vector3i(c.x, c.y, _dir_index(d)))


## Layers that have squares (0 first).
static func layers_in(h: HoleData) -> Array[int]:
	var out: Array[int] = []
	for s in h.sculpt:
		var l := int(s.get("layer", 0))
		if not l in out:
			out.append(l)
	out.sort()
	return out


## One Sculpt per layer with squares.
static func all(h: HoleData) -> Array[Sculpt]:
	var out: Array[Sculpt] = []
	for l in layers_in(h):
		out.append(Sculpt.new(h, l))
	return out


func _other_layers() -> Array:
	if _others.is_empty():
		for l in layers_in(hole):
			if l != layer:
				_others.append(Sculpt.new(hole, l))
	return _others


## A square on another layer whose edge meets this one at the same height:
## its layer, or -1.
func cross_join(c: Vector2i, d: String) -> int:
	var n: Vector2i = c + TileCatalog.DIR_VEC[d]
	var back: String = TileCatalog.OPPOSITE[d]
	var mine := edge_heights(c, d)
	for o in _other_layers():
		var other: Sculpt = o
		if other.has(n) and other.has_edge(n, back):
			var theirs := other.edge_heights(n, back)
			if absf(mine[0] - theirs[0]) <= JOIN_TOLERANCE and absf(mine[1] - theirs[1]) <= JOIN_TOLERANCE:
				return other.layer
	return -1


static func fine_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / Q), floori(p.y / Q))


## Centre of a fine square (hole metres).
static func centre(c: Vector2i) -> Vector2:
	return (Vector2(c) + Vector2(0.5, 0.5)) * Q


## Corner points (nw, ne, se, sw) of a fine square, hole metres.
static func corners(c: Vector2i) -> Array[Vector2]:
	var o := Vector2(c) * Q
	return [o, o + Vector2(Q, 0), o + Vector2(Q, Q), o + Vector2(0, Q)]


## The tile cell a fine square lies in.
static func cell_of_fine(c: Vector2i) -> Vector2i:
	return Vector2i(floori((c.x + PER_CELL / 2) / float(PER_CELL)), floori((c.y + PER_CELL / 2) / float(PER_CELL)))


func has(c: Vector2i) -> bool:
	return index.has(c)


func heights(c: Vector2i) -> Array:
	return hole.sculpt[index[c]].h


## The corner cut off a half square (NW..SW), or -1 for a whole square.
func cut_corner(c: Vector2i) -> int:
	return CUTS.find(str(hole.sculpt[index[c]].get("cut", "")))


## Does the square have edge d? A half square lacks the two edges that touch
## its cut corner and has the diagonal "x" instead.
func has_edge(c: Vector2i, d: String) -> bool:
	var k := cut_corner(c)
	if d == "x":
		return k >= 0
	return k < 0 or not k in EDGE_CORNERS[d]


## The corners a square's floor is made of (all four, or three for a half square).
func floor_corners(c: Vector2i) -> Array[int]:
	var k := cut_corner(c)
	var out: Array[int] = []
	for i in 4:
		if i != k:
			out.append(i)
	return out


## Floor height of small floor at a point (bilinear over the square's
## corners), or NAN where there is none (including the cut-off half).
func height_at(p: Vector2) -> float:
	var c := fine_of(p)
	if not has(c):
		return NAN
	var o := Vector2(c) * Q
	var u := clampf((p.x - o.x) / Q, 0.0, 1.0)
	var v := clampf((p.y - o.y) / Q, 0.0, 1.0)
	var k := cut_corner(c)
	if k >= 0:
		# Inside the kept triangle? Distance from the cut corner along the diagonal.
		var cu := 1.0 if k == NE or k == SE else 0.0
		var cv := 1.0 if k == SE or k == SW else 0.0
		if absf(u - cu) + absf(v - cv) < 1.0:
			return NAN
	var clip := clip_of(c)
	if not clip.is_empty():
		var inside := false
		for poly in clip:
			inside = inside or Geometry2D.is_point_in_polygon(p, poly)
		if not inside:
			return NAN
	return bilinear(c, p)


## Height of square c's surface at p (bilinear over its corners, no cut test).
func bilinear(c: Vector2i, p: Vector2) -> float:
	var o := Vector2(c) * Q
	var u := clampf((p.x - o.x) / Q, 0.0, 1.0)
	var v := clampf((p.y - o.y) / Q, 0.0, 1.0)
	var h := heights(c)
	var top := lerpf(float(h[NW]), float(h[NE]), u)
	var bottom := lerpf(float(h[SW]), float(h[SE]), u)
	return lerpf(top, bottom, v)


## For every square on every layer, the tiles its joined group of squares
## touches: {Vector3i(x, z, layer): [tile indices]}. Groups join through
## same-layer joins and cross-layer joins (bridge ends).
static func all_groups(h: HoleData, layout: HoleLayout) -> Dictionary:
	var parent := {}
	var layers := all(h)
	for sc in layers:
		for c in sc.index:
			var k := Vector3i(c.x, c.y, sc.layer)
			parent[k] = k
	# Union-find with path halving (without it, long chains made this
	# quadratic: 0.1 s an edit on a big sculpted hole).
	var find := func(k: Vector3i) -> Vector3i:
		var r: Vector3i = k
		while parent[r] != r:
			parent[r] = parent[parent[r]]
			r = parent[r]
		return r
	var union := func(a: Vector3i, b: Vector3i) -> void:
		var ra: Vector3i = find.call(a)
		var rb: Vector3i = find.call(b)
		if ra != rb:
			parent[ra] = rb
	var touch := {}
	var multi := layers.size() > 1
	for sc in layers:
		for c in sc.index:
			var k := Vector3i(c.x, c.y, sc.layer)
			for d in ["e", "s", "n", "w"]:
				var n: Vector2i = c + TileCatalog.DIR_VEC[d]
				# Quick skips (this runs for every square on every edit): a
				# same-layer neighbour pair is checked once (from e/s); with no
				# neighbour, only a tile beyond or another layer can join.
				if sc.has(n) and (d == "n" or d == "w"):
					continue
				if not sc.has(n) and not multi and not layout.cells2.has(cell_of_fine(n)):
					continue
				var kind := sc.edge_kind(c, d, layout)
				if kind == "square":
					union.call(k, Vector3i(n.x, n.y, sc.layer))
				elif kind == "cross":
					var ol := sc.cross_join(c, d)
					union.call(k, Vector3i(n.x, n.y, ol))
				elif kind == "tile":
					var t := sc._tile_beyond(c, d, layout)
					if t >= 0 and sc._tile_open_toward(t, c, d, layout):
						touch.get_or_add(k, []).append(t)
			# A square painted on top of a tile, at its floor height, is that tile's floor.
			var p := centre(c)
			var tf := sc.tile_floor(p, layout)
			var hs := sc.heights(c)
			var avg := (float(hs[0]) + float(hs[1]) + float(hs[2]) + float(hs[3])) / 4.0
			if not is_nan(tf) and absf(tf - avg) <= JOIN_TOLERANCE:
				touch.get_or_add(k, []).append(sc._tile_at(p, layout))
	var groups := {}
	for k in touch:
		var r: Vector3i = find.call(k)
		for t in touch[k]:
			if not groups.get_or_add(r, []).has(t):
				groups[r].append(t)
	var out := {}
	for k in parent:
		out[k] = groups.get(find.call(k), [])
	return out


## Tile pairs joined through small floor (any layer), for the tile graph.
static func all_tile_links(h: HoleData, layout: HoleLayout) -> Array[Vector2i]:
	var seen := {}
	var out: Array[Vector2i] = []
	var groups := all_groups(h, layout)
	for k in groups:
		var ts: Array = groups[k]
		for i in range(1, ts.size()):
			var pair := Vector2i(ts[0], ts[i])
			if not seen.has(pair):
				seen[pair] = true
				out.append(pair)
	return out


## The diagonal edge of a half square: its two corner indices.
func diagonal(c: Vector2i) -> Array[int]:
	var k := cut_corner(c)
	return [(k + 1) % 4, (k + 3) % 4]


func edge_heights(c: Vector2i, d: String) -> Array:
	var h := heights(c)
	var ec: Array = EDGE_CORNERS[d]
	return [float(h[ec[0]]), float(h[ec[1]])]


## Floor height of the tile under a point, or NAN (no tile, or a gap there).
func tile_floor(p: Vector2, layout: HoleLayout) -> float:
	var t := layout.tile_at_point(p)
	return NAN if t < 0 else HoleLayout.floor_height(hole.tiles[t], p)


## A rail placed on this edge, from this square or the one across it.
func railed(c: Vector2i, d: String) -> bool:
	if d == "x":
		return rail_here(c, d)
	var n: Vector2i = c + TileCatalog.DIR_VEC[d]
	return rail_here(c, d) or (has(n) and rail_here(n, TileCatalog.OPPOSITE[d]))


## How an edge of a square meets what is beyond it: "rail" (a rail is
## placed there, built on this side only if placed from this side), "square"
## (joins the neighbour square), "cross" (joins a square on another layer,
## like a bridge landing on raised floor), "tile" (joins tile floor), "none"
## (a half square's missing side) or "open" (no rail: a drop, or a step up or
## down to a square at another height).
func edge_kind(c: Vector2i, d: String, layout: HoleLayout) -> String:
	if not has_edge(c, d):
		return "none"   # a half square has no floor along that side
	if railed(c, d):
		return "rail"
	if d == "x":
		return "open"
	var dv: Vector2i = TileCatalog.DIR_VEC[d]
	var n := c + dv
	var mine := edge_heights(c, d)
	if has(n):
		if not has_edge(n, TileCatalog.OPPOSITE[d]):
			return "open"
		var theirs := edge_heights(n, TileCatalog.OPPOSITE[d])
		if absf(mine[0] - theirs[0]) <= JOIN_TOLERANCE and absf(mine[1] - theirs[1]) <= JOIN_TOLERANCE:
			return "square"
	if cross_join(c, d) >= 0:
		return "cross"
	if has(n):
		return "open"
	# Tile floor just beyond the edge, sampled near both ends.
	var cs := corners(c)
	var ends: Array[Vector2] = []
	match d:
		"n": ends = [cs[NW], cs[NE]]
		"s": ends = [cs[SW], cs[SE]]
		"w": ends = [cs[NW], cs[SW]]
		"e": ends = [cs[NE], cs[SE]]
	var off := Vector2(dv) * 0.01
	var along := (ends[1] - ends[0]).normalized() * 0.01
	var t0 := tile_floor(ends[0] + off + along, layout)
	var t1 := tile_floor(ends[1] + off - along, layout)
	if not is_nan(t0) and not is_nan(t1) and absf(t0 - mine[0]) <= JOIN_TOLERANCE and absf(t1 - mine[1]) <= JOIN_TOLERANCE:
		return "tile"
	return "open"


## Fine squares just outside a tile cell's edge (the 8 along it).
static func squares_beyond(cell: Vector2i, d: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var lo := Vector2i(cell.x * PER_CELL - PER_CELL / 2, cell.y * PER_CELL - PER_CELL / 2)
	for i in PER_CELL:
		match d:
			"n": out.append(Vector2i(lo.x + i, lo.y - 1))
			"s": out.append(Vector2i(lo.x + i, lo.y + PER_CELL))
			"w": out.append(Vector2i(lo.x - 1, lo.y + i))
			"e": out.append(Vector2i(lo.x + PER_CELL, lo.y + i))
	return out


## Which of the 8 squares beyond a tile's edge are there and meet it at
## height h_m (metres), in order along the edge (x for n/s, z for e/w).
func edge_cover(cell: Vector2i, d: String, h_m: float) -> Array[bool]:
	var out: Array[bool] = []
	for c in squares_beyond(cell, d):
		var ok := has(c) and has_edge(c, TileCatalog.OPPOSITE[d])
		if ok:
			for v in edge_heights(c, TileCatalog.OPPOSITE[d]):
				ok = ok and absf(v - h_m) <= JOIN_TOLERANCE
		out.append(ok)
	return out


## Runs [from, to) of squares along the edge that are missing: where the tile
## still needs its rail when squares cover only part of its side.
static func gaps(cover: Array[bool]) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var start := -1
	for i in cover.size() + 1:
		var missing := i < cover.size() and not cover[i]
		if missing and start < 0:
			start = i
		elif not missing and start >= 0:
			out.append(Vector2i(start, i))
			start = -1
	return out


# --- Connectivity (for the validator) ----------------------------------------------

func _tile_at(p: Vector2, layout: HoleLayout) -> int:
	return layout.tile_at_point(p)


func _tile_beyond(c: Vector2i, d: String, layout: HoleLayout) -> int:
	return _tile_at(centre(c) + Vector2(TileCatalog.DIR_VEC[d]) * Q, layout)


## The square's edge d faces tile t: is there no rail on the tile's side?
## (Inside the same tile there never is; across a tile edge the socket must
## not be walled.)
func _tile_open_toward(t: int, c: Vector2i, d: String, layout: HoleLayout) -> bool:
	var from_cell := cell_of_fine(c)
	var to_cell := cell_of_fine(c + TileCatalog.DIR_VEC[d])
	if from_cell == to_cell:
		return true
	var back: String = TileCatalog.OPPOSITE[d]
	for s in layout.sockets:
		if s.tile == t and s.cell.x == to_cell.x and s.cell.z == to_cell.y and s.d == back:
			if s.wall:
				return false
			# Partly covered side: open only where this square meets it.
			var along: int = (c.x if d == "n" or d == "s" else c.y) - ((to_cell.x if d == "n" or d == "s" else to_cell.y) * PER_CELL - PER_CELL / 2)
			for g in s.get("gaps", []):
				if along >= g.x and along < g.y:
					return false
			return true
	return false


# --- Rails ---------------------------------------------------------------------------

## Rail runs along square edges, merged where they continue in a straight line
## at the same slope: [{a: Vector3, b: Vector3, inward: Vector2}] (a and b on
## the floor at the edge, metres).
## merge = false: one record per square edge, each with its square `sq`
## (the workshop's model is built in pieces and needs to know whose it is).
func rails(layout: HoleLayout, merge := true) -> Array[Dictionary]:
	var runs := {}   # line key -> list of {t0, t1, h0, h1}
	var out: Array[Dictionary] = []
	for c in index:
		# Diagonal rails on half squares (not merged).
		if has_edge(c, "x") and rail_here(c, "x"):
			var dg := diagonal(c)
			var cs := corners(c)
			var h := heights(c)
			var a := Vector3(cs[dg[0]].x, float(h[dg[0]]), cs[dg[0]].y)
			var b := Vector3(cs[dg[1]].x, float(h[dg[1]]), cs[dg[1]].y)
			var opposite := cs[(cut_corner(c) + 2) % 4]
			var mid := (cs[dg[0]] + cs[dg[1]]) / 2
			out.append({"a": a, "b": b, "inward": (opposite - mid).normalized(), "sq": c})
		for d in ["n", "e", "s", "w"]:
			if not has_edge(c, d):
				continue
			# Built on the side it was placed from (both if placed from both).
			if not rail_here(c, d):
				continue
			var eh := edge_heights(c, d)
			var horizontal: bool = d == "n" or d == "s"
			var line: int = (c.y + (1 if d == "s" else 0)) if horizontal else (c.x + (1 if d == "e" else 0))
			var t0: int = c.x if horizontal else c.y
			if not merge:
				var rec := _rail_record(d, line, {"t0": t0, "t1": t0 + 1, "h0": eh[0], "h1": eh[1]})
				rec.sq = c
				out.append(rec)
				continue
			runs.get_or_add([d, line], []).append({"t0": t0, "h0": eh[0], "h1": eh[1]})
	for key in runs:
		var d: String = key[0]
		var line: int = key[1]
		var list: Array = runs[key]
		list.sort_custom(func(a, b): return a.t0 < b.t0)
		var cur: Dictionary = {}
		for seg in list:
			if not cur.is_empty() and seg.t0 == cur.t1 and absf(seg.h0 - cur.h1) < 1e-4 \
					and absf((seg.h1 - seg.h0) - (cur.h1 - cur.h0) / (cur.t1 - cur.t0)) < 1e-4:
				cur.t1 = seg.t0 + 1
				cur.h1 = seg.h1
			else:
				if not cur.is_empty():
					out.append(_rail_record(d, line, cur))
				cur = {"t0": seg.t0, "t1": seg.t0 + 1, "h0": seg.h0, "h1": seg.h1}
		if not cur.is_empty():
			out.append(_rail_record(d, line, cur))
	return out


static func _rail_record(d: String, line: int, r: Dictionary) -> Dictionary:
	var horizontal: bool = d == "n" or d == "s"
	var a: Vector2
	var b: Vector2
	if horizontal:
		a = Vector2(r.t0 * Q, line * Q)
		b = Vector2(r.t1 * Q, line * Q)
	else:
		a = Vector2(line * Q, r.t0 * Q)
		b = Vector2(line * Q, r.t1 * Q)
	var inward := -Vector2(TileCatalog.DIR_VEC[d])
	return {"a": Vector3(a.x, r.h0, a.y), "b": Vector3(b.x, r.h1, b.y), "inward": inward}


# --- Floor mesh ------------------------------------------------------------------------

## Closed meshes for the squares, one per region of squares whose shared
## edges match exactly: felt tops, stone walls down to bottom_y on the
## region's outline, stone bottoms. Regions at different heights are separate
## meshes (a wall between them would leave T-junctions, which the CSG floor
## rejects), and the CSG union merges them with the tiles into one seamless
## floor, so the ball rolls from tiles onto squares with no seam.
##
## With a layout, a wall along an edge the floor carries on across (a joined
## square, a tile at the same height, a bridge end) goes in the felt surface:
## it can stand up to a few mm proud of the floor beyond, and in stone it
## showed as a light hairline along the square edges (Casey, 2026-12-12).
func floor_meshes(bottom_y: float, top_mat: Material, side_mat: Material, only_cells := {}, layout: HoleLayout = null) -> Array[ArrayMesh]:
	var reg := _regions()
	var out: Array[ArrayMesh] = []
	for r in reg.list.size():
		if not only_cells.is_empty():
			break
		var rm := _region_mesh(reg.list[r], reg.of, r, bottom_y, top_mat, side_mat, layout)
		if rm:
			out.append(rm)
	if not only_cells.is_empty():
		# Just the squares in these tile cells (the workshop's model pieces),
		# grouped by region.
		var by_region := {}
		for c in squares_in(only_cells):
			(by_region.get_or_add(reg.of[c], []) as Array).append(c)
		for r in by_region:
			var rm := _region_mesh(by_region[r], reg.of, r, bottom_y, top_mat, side_mat, layout)
			if rm:
				out.append(rm)
	return out


## Visual only: a smooth copy of the felt 2 mm above every region that is not
## flat, with the slope grain shader like the tiles' shaped floors, because
## flat-shaded felt hides gentle slopes. null if all flat.
func felt_overlay(felt: Color, cups: Array[Vector3] = [], only_cells := {}) -> MeshInstance3D:
	var reg := _regions()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var any := false
	if not reg.has("range"):
		var ranges := []
		for list in reg.list:
			var lo := INF
			var hi := -INF
			for c in list:
				for v in heights(c):
					lo = minf(lo, float(v))
					hi = maxf(hi, float(v))
			ranges.append(Vector2(lo, hi))
		reg.range = ranges
	var lists: Array = reg.list
	if not only_cells.is_empty():
		var by_region := {}
		for c in squares_in(only_cells):
			(by_region.get_or_add(reg.of[c], []) as Array).append(c)
		lists = []
		for r in by_region:
			lists.append(by_region[r])
	for list in lists:
		var rr: Vector2 = reg.range[reg.of[list[0]]]
		if rr.y - rr.x < 1e-4:
			continue
		any = true
		for c in list:
			# Leave the felt off round a cup, or it would cover the hole.
			var near_cup := false
			for cp in cups:
				near_cup = near_cup or centre(c).distance_to(Vector2(cp.x, cp.z)) < HoleBuilder.CUP_RADIUS + Q
			if near_cup:
				continue
			var clip := clip_of(c)
			if not clip.is_empty():
				for poly in clip:
					var ti := _triangulate(poly)
					for k0 in range(0, ti.size(), 3):
						var tri: Array[Vector3] = []
						for k in 3:
							var q2: Vector2 = poly[ti[k0 + k]]
							tri.append(Vector3(q2.x, bilinear(c, q2) + 0.002, q2.y))
						_overlay_tri(st, tri)
				continue
			var cs := corners(c)
			var h := heights(c)
			var fc := floor_corners(c)
			if fc.size() == 3:
				var tri3: Array[Vector3] = []
				for k in fc:
					tri3.append(Vector3(cs[k].x, float(h[k]) + 0.002, cs[k].y))
				_overlay_tri(st, tri3)
				continue
			# A smooth patch through the region's corner heights (Catmull-Rom).
			# The slab's flat triangles bend along each square's diagonal and
			# at its edges, so slope stripes drawn from them zigzagged square
			# by square (Casey, 2026-12-12). The stripes and their slope come
			# from the smooth surface (UV2 carries its height); the patch itself
			# never dips below the slab, which would hide it.
			var vals := _neighbourhood(_corner_grid(reg.of[c]), c)
			if _flat_around(vals):
				# The floor is one plane here: the slab's own two triangles.
				var tri_a: Array[Vector3] = []
				var tri_b: Array[Vector3] = []
				for k in [0, 1, 2]:
					tri_a.append(Vector3(cs[k].x, float(h[k]) + 0.002, cs[k].y))
				for k in [0, 2, 3]:
					tri_b.append(Vector3(cs[k].x, float(h[k]) + 0.002, cs[k].y))
				_overlay_tri(st, tri_a)
				_overlay_tri(st, tri_b)
				continue
			var o := Vector2(c) * Q
			var pts := []
			var nrm := []
			var hs := []
			var lo := minf(minf(vals[5], vals[6]), minf(vals[9], vals[10]))
			var hi := maxf(maxf(vals[5], vals[6]), maxf(vals[9], vals[10]))
			# A near-flat square is kept within its own corner heights: an
			# overshoot would put wobbles (and stray stripes) on a plateau.
			# Sloped squares are left free, as a clamp there bends the slope
			# and the stripe width jumps.
			var clamp_it := hi - lo < 0.015
			for j in OVERLAY_SUB + 1:
				var v := float(j) / OVERLAY_SUB
				for i in OVERLAY_SUB + 1:
					var u := float(i) / OVERLAY_SUB
					var rows: Array[float] = [0.0, 0.0, 0.0, 0.0]
					var ders: Array[float] = [0.0, 0.0, 0.0, 0.0]
					for r in 4:
						var row: Array[float] = [vals[r * 4], vals[r * 4 + 1], vals[r * 4 + 2], vals[r * 4 + 3]]
						rows[r] = _catmull(row, u)
						ders[r] = _catmull_d(row, u)
					var sh := _catmull(rows, v)
					var dx := _catmull(ders, v) / Q
					var dz := _catmull_d(rows, v) / Q
					if clamp_it:
						sh = clampf(sh, lo, hi)
					var p := o + Vector2(u, v) * Q
					pts.append(Vector3(p.x, maxf(sh, _planar(h, u, v)) + 0.002, p.y))
					nrm.append(Vector3(-dx, 1.0, -dz).normalized())
					hs.append(sh + 0.002)
			for j in OVERLAY_SUB:
				for i in OVERLAY_SUB:
					var a0: int = j * (OVERLAY_SUB + 1) + i
					var q: Array = [a0, a0 + 1, a0 + OVERLAY_SUB + 2, a0 + OVERLAY_SUB + 1]
					for k in [0, 1, 2, 0, 2, 3]:
						st.set_normal(nrm[q[k]])
						st.set_uv2(Vector2(1.0, hs[q[k]]))
						st.add_vertex(pts[q[k]])
	if not any:
		return null
	var mi := MeshInstance3D.new()
	mi.name = "SculptFeltShape"
	mi.mesh = HoleBuilder.kept_mesh(st)
	mi.material_override = HoleBuilder.grain_material(felt)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # the slab under it casts
	return mi


## Sub-squares a side of the smooth felt over a square (18 triangles a square).
const OVERLAY_SUB := 3


## One flat triangle of the felt overlay, facing up, stripes from its own height.
static func _overlay_tri(st: SurfaceTool, tri: Array[Vector3]) -> void:
	# Front faces wind clockwise seen from above (cross product pointing down).
	var n := (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized()
	if n.y > 0.0:
		tri = [tri[0], tri[2], tri[1]]
	else:
		n = -n
	for v in tri:
		st.set_normal(n)
		st.set_uv2(Vector2.ZERO)
		st.add_vertex(v)


## Corner heights of one region's squares: {fine corner: height}, cached.
func _corner_grid(r: int) -> Dictionary:
	var key := "grid%d" % r
	var reg := _regions()
	if reg.has(key):
		return reg[key]
	var grid := {}
	for c in reg.list[r]:
		if is_clipped(c) or cut_corner(c) >= 0:
			continue
		var h := heights(c)
		grid[c] = h[NW]
		grid[c + Vector2i(1, 0)] = h[NE]
		grid[c + Vector2i(1, 1)] = h[SE]
		grid[c + Vector2i(0, 1)] = h[SW]
	reg[key] = grid
	return grid


## The 4 x 4 corner heights round square c (row by row from its north-west
## neighbour); a corner beyond the region is extended in a straight line.
static func _neighbourhood(grid: Dictionary, c: Vector2i) -> Array[float]:
	var out: Array[float] = []
	for j in range(-1, 3):
		for i in range(-1, 3):
			var k := c + Vector2i(i, j)
			if grid.has(k):
				out.append(float(grid[k]))
				continue
			var ci := clampi(i, 0, 1)
			var cj := clampi(j, 0, 1)
			var h0 := float(grid.get(c + Vector2i(ci, cj), 0.0))
			out.append(2.0 * h0 - float(grid.get(c + Vector2i(ci - (i - ci), cj - (j - cj)), h0)))
	return out


## True when the 4 x 4 corner heights lie in one plane (no curve to smooth).
static func _flat_around(v: Array[float]) -> bool:
	for j in 4:
		for i in 4:
			var plane := v[0] + (v[1] - v[0]) * i + (v[4] - v[0]) * j
			if absf(v[j * 4 + i] - plane) > 2e-4:
				return false
	return true


static func _catmull(p: Array[float], t: float) -> float:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (2.0 * p[1] + (p[2] - p[0]) * t + (2.0 * p[0] - 5.0 * p[1] + 4.0 * p[2] - p[3]) * t2 + (3.0 * p[1] - p[0] - 3.0 * p[2] + p[3]) * t3)


## The slope of _catmull along t.
static func _catmull_d(p: Array[float], t: float) -> float:
	return 0.5 * ((p[2] - p[0]) + 2.0 * (2.0 * p[0] - 5.0 * p[1] + 4.0 * p[2] - p[3]) * t + 3.0 * (3.0 * p[1] - p[0] - 3.0 * p[2] + p[3]) * t * t)


## Height of the slab's own two triangles (NW-NE-SE and NW-SE-SW) at (u, v).
static func _planar(h: Array, u: float, v: float) -> float:
	if u >= v:
		return float(h[NW]) + u * (float(h[NE]) - float(h[NW])) + v * (float(h[SE]) - float(h[NE]))
	return float(h[NW]) + v * (float(h[SW]) - float(h[NW])) + u * (float(h[SE]) - float(h[SW]))


## Regions of squares whose shared edges match exactly: {list: [[cells]], of: {cell: region}}.
func _regions() -> Dictionary:
	if not _reg_cache.is_empty():
		return _reg_cache
	var region := {}
	var regions: Array = []
	for c in index:
		if region.has(c):
			continue
		var list: Array[Vector2i] = [c]
		region[c] = regions.size()
		var k := 0
		# A square a round edge cuts is a region of its own (a closed column),
		# so no wall has to match a neighbour's partial side.
		while k < list.size() and not is_clipped(c):
			var cur: Vector2i = list[k]
			k += 1
			for d in ["n", "e", "s", "w"]:
				var n: Vector2i = cur + TileCatalog.DIR_VEC[d]
				if has(n) and not region.has(n) and not is_clipped(n) and _exact(cur, n, d):
					region[n] = regions.size()
					list.append(n)
		regions.append(list)
	_reg_cache = {"list": regions, "of": region}
	return _reg_cache


func _exact(c: Vector2i, n: Vector2i, d: String) -> bool:
	if not has_edge(c, d) or not has_edge(n, TileCatalog.OPPOSITE[d]):
		return false
	var a := edge_heights(c, d)
	var b := edge_heights(n, TileCatalog.OPPOSITE[d])
	return absf(a[0] - b[0]) < 1e-5 and absf(a[1] - b[1]) < 1e-5


func _region_mesh(list: Array, region: Dictionary, r: int, bottom_y: float, top_mat: Material, side_mat: Material, layout: HoleLayout = null) -> ArrayMesh:
	var top := SurfaceTool.new()
	top.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := SurfaceTool.new()
	sides.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Solid ground goes down to the base; a bridge deck is a slab under its top.
	var deck := layer > 0
	var down := func(v: Vector3) -> Vector3: return Vector3(v.x, v.y - DECK_THICKNESS if deck else bottom_y, v.z)
	for c in list:
		var clip := clip_of(c)
		if not clip.is_empty():
			_clip_column(c, clip, top, sides, down, deck, bottom_y)
			continue
		var cs := corners(c)
		var h := heights(c)
		var p: Array[Vector3] = []
		for i in 4:
			p.append(Vector3(cs[i].x, float(h[i]), cs[i].y))
		var fc := floor_corners(c)
		if fc.size() == 3:
			# Half square: a triangle column with a wall along the diagonal.
			var a3: Vector3 = p[fc[0]]
			var b3: Vector3 = p[fc[1]]
			var c3: Vector3 = p[fc[2]]
			var m3 := (a3 + b3 + c3) / 3.0
			_tri(top, a3, b3, c3, Vector3(m3.x, m3.y - 1.0, m3.z))
			_tri(sides, down.call(a3), down.call(b3), down.call(c3), m3 + Vector3.UP)
			var in3 := Vector3(m3.x, m3.y - DECK_THICKNESS * 0.5 if deck else (m3.y + bottom_y) / 2, m3.z)
			var dg := diagonal(c)
			HoleBuilder._quad(sides, p[dg[0]], p[dg[1]], down.call(p[dg[1]]), down.call(p[dg[0]]), in3)
			for d in ["n", "e", "s", "w"]:
				if not has_edge(c, d):
					continue
				var n3: Vector2i = c + TileCatalog.DIR_VEC[d]
				if region.get(n3, -1) == r and _exact(c, n3, d):
					continue
				var e3: Array = EDGE_CORNERS[d]
				HoleBuilder._quad(sides, p[e3[0]], p[e3[1]], down.call(p[e3[1]]), down.call(p[e3[0]]), in3)
			continue
		var mid := (p[0] + p[1] + p[2] + p[3]) / 4.0
		HoleBuilder._quad(top, p[0], p[1], p[2], p[3], Vector3(mid.x, mid.y - 1.0, mid.z))
		HoleBuilder._quad(sides, down.call(p[0]), down.call(p[1]), down.call(p[2]), down.call(p[3]), mid + Vector3.UP)
		var inside := Vector3(mid.x, mid.y - DECK_THICKNESS * 0.5 if deck else (mid.y + bottom_y) / 2, mid.z)
		for d in ["n", "e", "s", "w"]:
			var n: Vector2i = c + TileCatalog.DIR_VEC[d]
			if region.get(n, -1) == r and _exact(c, n, d):
				continue
			var ec: Array = EDGE_CORNERS[d]
			var a: Vector3 = p[ec[0]]
			var b: Vector3 = p[ec[1]]
			var joined := layout != null and edge_kind(c, d, layout) in ["square", "tile", "cross"]
			HoleBuilder._quad(top if joined else sides, a, b, down.call(b), down.call(a), inside)
	var mesh := ArrayMesh.new()
	HoleBuilder.add_kept_surface(mesh, top, top_mat)
	if mesh.get_surface_count() == 0:
		return null   # nothing left of it (a sliver that would not triangulate)
	HoleBuilder.add_kept_surface(mesh, sides, side_mat)
	return mesh


## A square cut by a round edge: a closed column per kept polygon (top
## following the square's corner heights, a wall on every side).
func _clip_column(c: Vector2i, clip: Array, top: SurfaceTool, sides: SurfaceTool, down: Callable, deck: bool, bottom_y: float) -> void:
	for poly in clip:
		var tri := _triangulate(poly)
		if tri.is_empty():
			continue
		var p3: Array[Vector3] = []
		var mid := Vector3.ZERO
		for q in poly:
			var v := Vector3(q.x, bilinear(c, q), q.y)
			p3.append(v)
			mid += v / poly.size()
		for i in range(0, tri.size(), 3):
			var a: Vector3 = p3[tri[i]]
			var b: Vector3 = p3[tri[i + 1]]
			var d: Vector3 = p3[tri[i + 2]]
			_tri(top, a, b, d, Vector3((a.x + b.x + d.x) / 3, mid.y - 1.0, (a.z + b.z + d.z) / 3))
			_tri(sides, down.call(a), down.call(b), down.call(d), Vector3((a.x + b.x + d.x) / 3, mid.y + 1.0, (a.z + b.z + d.z) / 3))
		for i in p3.size():
			var a: Vector3 = p3[i]
			var b: Vector3 = p3[(i + 1) % p3.size()]
			if a.distance_to(b) < 1e-5:
				continue
			# Inside: just in from the edge's middle, towards the polygon.
			var m2 := (Vector2(a.x, a.z) + Vector2(b.x, b.z)) / 2
			var n2 := Vector2(b.z - a.z, -(b.x - a.x)).normalized() * 0.01
			if not Geometry2D.is_point_in_polygon(m2 + n2, poly):
				n2 = -n2
			var iy := (a.y + b.y) / 2 - DECK_THICKNESS * 0.5 if deck else ((a.y + b.y) / 2 + bottom_y) / 2
			HoleBuilder._quad(sides, a, b, down.call(b), down.call(a), Vector3(m2.x + n2.x, iy, m2.y + n2.y))


## Triangles for a clipped square's polygon. Geometry2D gives up on a sliver
## with a nearly straight corner (seen on Serpent's Back once a chapter run
## moved it 200 m from the origin, 2026-12-10), so retry without such corners,
## then fall back to a fan (the polygons are cut from one square: near convex).
static func _triangulate(poly: PackedVector2Array) -> PackedInt32Array:
	var tri := Geometry2D.triangulate_polygon(poly)
	if not tri.is_empty() or poly.size() < 3:
		return tri
	var keep: Array[int] = []
	for i in poly.size():
		var a := poly[(i + poly.size() - 1) % poly.size()]
		var b := poly[(i + 1) % poly.size()]
		if absf((b - a).cross(poly[i] - a)) > 1e-7:
			keep.append(i)
	if keep.size() >= 3 and keep.size() < poly.size():
		var slim := PackedVector2Array()
		for i in keep:
			slim.append(poly[i])
		var t2 := Geometry2D.triangulate_polygon(slim)
		if not t2.is_empty():
			for k in t2.size():
				tri.append(keep[t2[k]])
			return tri
	var cw := Geometry2D.is_polygon_clockwise(poly)
	for i in range(1, poly.size() - 1):
		tri.append_array([0, i + 1, i] if cw else [0, i, i + 1])
	return tri


## The cut (round) part of a clipped square's outline: polygon sides that do
## not lie on the square's own sides, as [[a, b, outward], ...] in hole metres.
func clip_edges(c: Vector2i) -> Array:
	var out := []
	var o := Vector2(c) * Q
	for poly in clip_of(c):
		for i in poly.size():
			var a: Vector2 = poly[i]
			var b: Vector2 = poly[(i + 1) % poly.size()]
			if a.distance_to(b) < 1e-5:
				continue
			var on_side := (absf(a.x - o.x) < 1e-4 and absf(b.x - o.x) < 1e-4) or (absf(a.x - o.x - Q) < 1e-4 and absf(b.x - o.x - Q) < 1e-4) \
					or (absf(a.y - o.y) < 1e-4 and absf(b.y - o.y) < 1e-4) or (absf(a.y - o.y - Q) < 1e-4 and absf(b.y - o.y - Q) < 1e-4)
			if on_side:
				continue
			var m := (a + b) / 2
			var n := Vector2(b.y - a.y, -(b.x - a.x)).normalized()
			if Geometry2D.is_point_in_polygon(m + n * 0.005, poly):
				n = -n
			out.append([a, b, n])
	return out


## A triangle wound to face away from `centre` (like HoleBuilder._quad).
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, centre: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.dot((a + b + c) / 3.0 - centre) > 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	st.set_normal(-n.normalized())
	for p in [a, b, c]:
		st.add_vertex(p)



# --- Dressing (visual only) ----------------------------------------------------------

## Stone cap trim along every open side of small floor: a small bevel and a
## band just under the felt edge, sticking out a little, so the edges read
## like finished stone (like the tiles' rails) instead of a bare cut. Not
## part of the floor's collision. null when there are no open sides.
const TRIM_OUT := 0.012
const TRIM_BEVEL := 0.012
const TRIM_DEPTH := 0.045
func trim_mesh(mat: Material, only_cells := {}, layout: HoleLayout = null) -> MeshInstance3D:
	var edges := open_edges(only_cells, layout)
	if edges.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for e in edges:
		var a: Vector3 = e[0]
		var b: Vector3 = e[1]
		var o3: Vector3 = e[2]
		var a1 := a + o3 * TRIM_OUT + Vector3.DOWN * TRIM_BEVEL
		var b1 := b + o3 * TRIM_OUT + Vector3.DOWN * TRIM_BEVEL
		var a2 := a + o3 * TRIM_OUT + Vector3.DOWN * TRIM_DEPTH
		var b2 := b + o3 * TRIM_OUT + Vector3.DOWN * TRIM_DEPTH
		var inside := (a + b) / 2 - o3 * 0.1 + Vector3.DOWN * 0.05
		HoleBuilder._quad(st, a + Vector3.UP * 0.001, b + Vector3.UP * 0.001, b1, a1, inside)
		HoleBuilder._quad(st, a1, b1, b2, a2, inside)
	var mi := MeshInstance3D.new()
	mi.name = "SculptTrim"
	mi.mesh = HoleBuilder.kept_mesh(st)
	mi.material_override = mat
	return mi


## The open sides of small floor as [[a, b, outward], ...]: floor points in
## hole metres, one entry a square side or a piece of a round edge.
func open_edges(only_cells := {}, layout: HoleLayout = null) -> Array:
	var out_list := []
	var list: Array[Vector2i] = []
	if only_cells.is_empty():
		list.assign(index.keys())
	else:
		list = squares_in(only_cells)
	for c in list:
		if is_clipped(c):
			# The round edge is open; the square's own sides are inside the
			# edge or joined to neighbours.
			for e in clip_edges(c):
				out_list.append([Vector3(e[0].x, bilinear(c, e[0]), e[0].y), Vector3(e[1].x, bilinear(c, e[1]), e[1].y), Vector3(e[2].x, 0, e[2].y)])
			continue
		var cs := corners(c)
		var h := heights(c)
		var mid2 := centre(c)
		for d in ["n", "e", "s", "w", "x"]:
			if not has_edge(c, d):
				continue
			var ia: int
			var ib: int
			var out: Vector2
			if d == "x":
				var dg := diagonal(c)
				ia = dg[0]
				ib = dg[1]
				out = ((cs[ia] + cs[ib]) / 2 - mid2).normalized()
			else:
				var n: Vector2i = c + TileCatalog.DIR_VEC[d]
				if has(n) and _exact(c, n, d):
					continue   # joined to the next square: no edge
				if layout != null and edge_kind(c, d, layout) in ["square", "tile", "cross"]:
					continue   # the floor carries on (a tile at the same height): a trim here stood proud as a light hairline
				var ec: Array = EDGE_CORNERS[d]
				ia = ec[0]
				ib = ec[1]
				out = Vector2(TileCatalog.DIR_VEC[d])
				if has(n) and has_edge(n, TileCatalog.OPPOSITE[d]):
					# A step to a neighbour square: only the higher side counts.
					var theirs := edge_heights(n, TileCatalog.OPPOSITE[d])
					if float(h[ia]) + float(h[ib]) <= float(theirs[0]) + float(theirs[1]):
						continue
			out_list.append([Vector3(cs[ia].x, float(h[ia]), cs[ia].y), Vector3(cs[ib].x, float(h[ib]), cs[ib].y), Vector3(out.x, 0, out.y)])
	return out_list


## Stone posts under a bridge deck where there is nothing below it (open
## space), every metre along its outline, down to the hole's base. Visual
## only. Where floor runs under the deck (a lane), no post is put in the way.
const SUPPORT_SIZE := 0.1
const SUPPORT_EVERY := 4
func support_mesh(layout: HoleLayout, bottom_y: float, mat: Material, only_cells := {}) -> MeshInstance3D:
	if layer == 0:
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	var list: Array[Vector2i] = []
	if only_cells.is_empty():
		list.assign(index.keys())
	else:
		list = squares_in(only_cells)
	# A "bridge" object (timber, legs and all) holds its deck up instead.
	var bridges: Array[Transform2D] = []
	for o in hole.objects:
		if o.type == "bridge":
			var bp: Dictionary = o.get("params", {})
			var half := Vector2(float(bp.get("width", 1.5)) / 2 + 0.4, float(bp.get("length", 10.0)) / 2 + 0.3)
			bridges.append(Transform2D(-deg_to_rad(float(o.r)), HoleEdit.object_xz(o)).affine_inverse().scaled(Vector2.ONE / half))
	for c in list:
		var on_bridge := false
		for b in bridges:
			var q := b * centre(c)
			on_bridge = on_bridge or (absf(q.x) < 1.0 and absf(q.y) < 1.0)
		if on_bridge:
			continue
		# Every metre along the deck's outline: on an east or west side every
		# fourth square in z, on a north or south side every fourth in x.
		var want := false
		for d in TileCatalog.DIRS:
			if not has(c + TileCatalog.DIR_VEC[d]):
				var along: int = c.y if d == "e" or d == "w" else c.x
				want = want or posmod(along, SUPPORT_EVERY) == 0
		if not want:
			continue
		var p := centre(c)
		# Anything under this spot (tile floor or lower small floor)?
		var below := layout.tile_at_point(p) >= 0
		for o in _other_layers():
			var other: Sculpt = o
			if other.layer < layer and not is_nan(other.height_at(p)):
				below = true
		if below:
			continue
		var hs := heights(c)
		var top := float((hs as Array).min()) - DECK_THICKNESS
		if top - bottom_y < 0.05:
			continue
		any = true
		var half := SUPPORT_SIZE / 2
		var lo := Vector3(p.x - half, bottom_y, p.y - half)
		var hi := Vector3(p.x + half, top, p.y + half)
		var ctr := (lo + hi) / 2
		var pts := [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z),
				Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)]
		for f in [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]:
			HoleBuilder._quad(st, pts[f[0]], pts[f[1]], pts[f[2]], pts[f[3]], ctr)
	if not any:
		return null
	var mi := MeshInstance3D.new()
	mi.name = "DeckSupports"
	mi.mesh = HoleBuilder.kept_mesh(st)
	mi.material_override = mat
	return mi
