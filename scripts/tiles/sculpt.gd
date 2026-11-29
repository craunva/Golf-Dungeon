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
## Squares are solid stone down to the hole's base for now (decks/bridges are
## a later step).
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

var hole: HoleData
## Vector2i(x, z) -> index into hole.sculpt
var index := {}


func _init(h: HoleData) -> void:
	hole = h
	for i in h.sculpt.size():
		var s: Dictionary = h.sculpt[i]
		index[Vector2i(s.x, s.z)] = i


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


func edge_heights(c: Vector2i, d: String) -> Array:
	var h := heights(c)
	var ec: Array = EDGE_CORNERS[d]
	return [float(h[ec[0]]), float(h[ec[1]])]


## Floor height of the tile under a point, or NAN (no tile, or a gap there).
func tile_floor(p: Vector2, layout: HoleLayout) -> float:
	var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
	for k in layout.cells:
		if k.x == cell.x and k.z == cell.y:
			return HoleLayout.floor_height(hole.tiles[layout.cells[k]], p)
	return NAN


## A rail placed on this edge, from this square or the one across it.
func railed(c: Vector2i, d: String) -> bool:
	var n: Vector2i = c + TileCatalog.DIR_VEC[d]
	return hole.is_sculpt_railed(c.x, c.y, d) or (has(n) and hole.is_sculpt_railed(n.x, n.y, TileCatalog.OPPOSITE[d]))


## How an edge of a square meets what is beyond it: "rail" (a rail is
## placed there, built on this side only if placed from this side), "square"
## (joins the neighbour square), "tile" (joins tile floor) or "open" (no rail:
## a drop, or a step up or down to a square at another height).
func edge_kind(c: Vector2i, d: String, layout: HoleLayout) -> String:
	if railed(c, d):
		return "rail"
	var dv: Vector2i = TileCatalog.DIR_VEC[d]
	var n := c + dv
	var mine := edge_heights(c, d)
	if has(n):
		var theirs := edge_heights(n, TileCatalog.OPPOSITE[d])
		if absf(mine[0] - theirs[0]) <= JOIN_TOLERANCE and absf(mine[1] - theirs[1]) <= JOIN_TOLERANCE:
			return "square"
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
		var ok := has(c)
		if ok:
			for v in edge_heights(c, TileCatalog.OPPOSITE[d]):
				ok = ok and absf(v - h_m) <= JOIN_TOLERANCE
		out.append(ok)
	return out


## Does a tile's open socket at height h_m lead onto squares that fill its
## whole edge at that height?
func fills_edge(cell: Vector2i, d: String, h_m: float) -> bool:
	return not edge_cover(cell, d, h_m).has(false)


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


func min_height() -> float:
	var lo := INF
	for s in hole.sculpt:
		for v in s.h:
			lo = minf(lo, float(v))
	return lo


# --- Connectivity (for the validator) ----------------------------------------------

## Tile indices joined to each other through sculpted floor. Returns pairs
## (tile a, tile b) to add to the tile graph.
func tile_links(layout: HoleLayout) -> Array[Vector2i]:
	# Union-find over squares, then note which tiles each group touches.
	var parent := {}
	for c in index:
		parent[c] = c
	var find := func(c: Vector2i) -> Vector2i:
		var r: Vector2i = c
		while parent[r] != r:
			r = parent[r]
		return r
	var touch := {}   # square -> [tile indices]
	for c in index:
		for d in ["e", "s", "n", "w"]:
			var kind := edge_kind(c, d, layout)
			if kind == "square":
				var a: Vector2i = find.call(c)
				var b: Vector2i = find.call(c + TileCatalog.DIR_VEC[d])
				if a != b:
					parent[a] = b
			elif kind == "tile":
				var t := _tile_beyond(c, d, layout)
				if t >= 0 and _tile_open_toward(t, c, d, layout):
					touch.get_or_add(c, []).append(t)
		# A square painted on top of a tile, at its floor height, is that tile's floor.
		var p := centre(c)
		var tf := tile_floor(p, layout)
		var h := heights(c)
		var avg := (float(h[0]) + float(h[1]) + float(h[2]) + float(h[3])) / 4.0
		if not is_nan(tf) and absf(tf - avg) <= JOIN_TOLERANCE:
			touch.get_or_add(c, []).append(_tile_at(p, layout))
	var groups := {}
	for c in touch:
		var r: Vector2i = find.call(c)
		for t in touch[c]:
			if not groups.get_or_add(r, []).has(t):
				groups[r].append(t)
	var out: Array[Vector2i] = []
	for r in groups:
		var ts: Array = groups[r]
		for i in range(1, ts.size()):
			out.append(Vector2i(ts[0], ts[i]))
	return out


func _tile_at(p: Vector2, layout: HoleLayout) -> int:
	var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
	for k in layout.cells:
		if k.x == cell.x and k.z == cell.y:
			return layout.cells[k]
	return -1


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
func rails(layout: HoleLayout) -> Array[Dictionary]:
	var runs := {}   # line key -> list of {t0, t1, h0, h1}
	for c in index:
		for d in ["n", "e", "s", "w"]:
			# Built on the side it was placed from (both if placed from both).
			if not hole.is_sculpt_railed(c.x, c.y, d):
				continue
			var eh := edge_heights(c, d)
			var horizontal: bool = d == "n" or d == "s"
			var line: int = (c.y + (1 if d == "s" else 0)) if horizontal else (c.x + (1 if d == "e" else 0))
			var t0: int = c.x if horizontal else c.y
			runs.get_or_add([d, line], []).append({"t0": t0, "h0": eh[0], "h1": eh[1]})
	var out: Array[Dictionary] = []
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
func floor_meshes(bottom_y: float, top_mat: Material, side_mat: Material) -> Array[ArrayMesh]:
	var reg := _regions()
	var out: Array[ArrayMesh] = []
	for r in reg.list.size():
		out.append(_region_mesh(reg.list[r], reg.of, r, bottom_y, top_mat, side_mat))
	return out


## Visual only: a smooth, height-tinted copy of the felt 2 mm above every
## region that is not flat (lighter moss on rises), like the tiles' shaped
## floors, because flat-shaded felt hides gentle slopes. null if all flat.
func felt_overlay(felt: Color) -> MeshInstance3D:
	var reg := _regions()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	var any := false
	for list in reg.list:
		var lo := INF
		var hi := -INF
		for c in list:
			for v in heights(c):
				lo = minf(lo, float(v))
				hi = maxf(hi, float(v))
		if hi - lo < 1e-4:
			continue
		any = true
		for c in list:
			var cs := corners(c)
			var h := heights(c)
			for k in [0, 1, 2, 0, 2, 3]:
				var lift: float = (float(h[k]) - lo) * HoleBuilder.FELT_TINT_PER_M
				st.set_color(felt.lerp(HoleBuilder.FELT_HIGH, minf(1.0, lift * 2.5)))
				st.add_vertex(Vector3(cs[k].x, float(h[k]) + 0.002, cs[k].y))
	if not any:
		return null
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "SculptFeltShape"
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.95
	mi.material_override = m
	return mi


## Regions of squares whose shared edges match exactly: {list: [[cells]], of: {cell: region}}.
func _regions() -> Dictionary:
	var region := {}
	var regions: Array = []
	for c in index:
		if region.has(c):
			continue
		var list: Array[Vector2i] = [c]
		region[c] = regions.size()
		var k := 0
		while k < list.size():
			var cur: Vector2i = list[k]
			k += 1
			for d in ["n", "e", "s", "w"]:
				var n: Vector2i = cur + TileCatalog.DIR_VEC[d]
				if has(n) and not region.has(n) and _exact(cur, n, d):
					region[n] = regions.size()
					list.append(n)
		regions.append(list)
	return {"list": regions, "of": region}


func _exact(c: Vector2i, n: Vector2i, d: String) -> bool:
	var a := edge_heights(c, d)
	var b := edge_heights(n, TileCatalog.OPPOSITE[d])
	return absf(a[0] - b[0]) < 1e-5 and absf(a[1] - b[1]) < 1e-5


func _region_mesh(list: Array, region: Dictionary, r: int, bottom_y: float, top_mat: Material, side_mat: Material) -> ArrayMesh:
	var top := SurfaceTool.new()
	top.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := SurfaceTool.new()
	sides.begin(Mesh.PRIMITIVE_TRIANGLES)
	var down := func(v: Vector3) -> Vector3: return Vector3(v.x, bottom_y, v.z)
	for c in list:
		var cs := corners(c)
		var h := heights(c)
		var p: Array[Vector3] = []
		for i in 4:
			p.append(Vector3(cs[i].x, float(h[i]), cs[i].y))
		var mid := (p[0] + p[1] + p[2] + p[3]) / 4.0
		HoleBuilder._quad(top, p[0], p[1], p[2], p[3], Vector3(mid.x, bottom_y - 1.0, mid.z))
		HoleBuilder._quad(sides, down.call(p[0]), down.call(p[1]), down.call(p[2]), down.call(p[3]), mid + Vector3.UP)
		var inside := Vector3(mid.x, (mid.y + bottom_y) / 2, mid.z)
		for d in ["n", "e", "s", "w"]:
			var n: Vector2i = c + TileCatalog.DIR_VEC[d]
			if region.get(n, -1) == r and _exact(c, n, d):
				continue
			var ec: Array = EDGE_CORNERS[d]
			var a: Vector3 = p[ec[0]]
			var b: Vector3 = p[ec[1]]
			HoleBuilder._quad(sides, a, b, down.call(b), down.call(a), inside)
	var mesh := ArrayMesh.new()
	top.set_material(top_mat)
	top.commit(mesh)
	sides.set_material(side_mat)
	sides.commit(mesh)
	return mesh
