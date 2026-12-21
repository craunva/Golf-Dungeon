class_name HoleLayout
extends RefCounted
## Works out how the tiles of a HoleData fit together: which cells each tile
## covers, every socket in world space, which open sockets join a neighbour,
## and which edges get a rail. Shared by HoleBuilder and HoleValidator.

## Socket records: {tile, cell: Vector3i(x, y, z), d, type, h (abs steps), key, connected, wall}
var sockets: Array[Dictionary] = []
## Vector3i(x, y, z) of each covered cell -> tile index. y is the tile's base level.
var cells: Dictionary = {}
## Vector2i(x, z) -> tile index (cells without the height, for quick lookups).
var cells2: Dictionary = {}
## Pairs of tile indices joined through matching open sockets.
var links: Array[Vector2i] = []
var overlaps: Array[Vector3i] = []
var hole: HoleData
## The small floor layers, made once: like the tiles above, a layout is the
## hole as it was when made. Making them on every floor_at took 8 ms a call
## on Serpent's Back (2026-12-20: 2 s of each course rebuild in the builder).
var _sculpts: Array[Sculpt] = []
var _sculpts_made := false


func _init(h: HoleData) -> void:
	hole = h
	var by_key := {}
	for i in h.tiles.size():
		var tile: Dictionary = h.tiles[i]
		var def := TileCatalog.get_def(tile.t)
		if def.is_empty():
			continue
		for c in def.cells:
			var wc := world_cell(tile, c)
			if cells.has(wc):
				overlaps.append(wc)
			cells[wc] = i
			cells2[Vector2i(wc.x, wc.z)] = i
		for s in def.sockets:
			var wc := world_cell(tile, s.cell)
			var d := TileCatalog.rotate_dir(s.d, tile.r)
			var dv: Vector2i = TileCatalog.DIR_VEC[d]
			var abs_h: float = tile.y + s.h
			var key := Vector3i(wc.x * 2 + dv.x, roundi(abs_h * 2), wc.z * 2 + dv.y)
			var rec := {"tile": i, "cell": wc, "d": d, "type": s.type, "h": abs_h, "key": key,
					"connected": false, "wall": false}
			sockets.append(rec)
			if s.type == "open":
				if not by_key.has(key):
					by_key[key] = []
				by_key[key].append(sockets.size() - 1)
	for key in by_key:
		var list: Array = by_key[key]
		for a in list:
			for b in list:
				var sa: Dictionary = sockets[a]
				var sb: Dictionary = sockets[b]
				# A rail asked for on either side splits the join (both sides get one).
				if a < b and sa.tile != sb.tile and TileCatalog.OPPOSITE[sa.d] == sb.d 						and not _railed(sa) and not _railed(sb):
					sa.connected = true
					sb.connected = true
					links.append(Vector2i(sa.tile, sb.tile))
	# A tile's open side joins small sculpted floor squares beyond it. Where
	# they cover only part of the side, the rail stays on the rest (`gaps`,
	# runs of fine squares along the edge), so a narrow lane can leave a tile
	# without toggling anything.
	if not h.sculpt.is_empty():
		var layers := sculpt_layers()
		for s in sockets:
			var opened := h.is_edge_open(s.cell.x, s.cell.y, s.cell.z, s.d)
			if (s.type != "open" and not opened) or s.connected or _railed(s):
				continue
			# Squares on any layer (a bridge can land on a tile's side).
			var cover: Array[bool] = []
			for sc in layers:
				var cv := sc.edge_cover(Vector2i(s.cell.x, s.cell.z), s.d, s.h * TileCatalog.STEP)
				if cover.is_empty():
					cover = cv
				else:
					for i in cover.size():
						cover[i] = cover[i] or cv[i]
			if opened:
				# Opened by hand: no rail, but small floor along all of it means
				# the ball cannot fall there (Casey, 2026-12-02).
				s.covered = not cover.is_empty() and not cover.has(false)
				continue
			if cover.has(true):
				s.connected = true
				s.sculpt = true
				s.gaps = Sculpt.gaps(cover)
	for s in sockets:
		var opened := h.is_edge_open(s.cell.x, s.cell.y, s.cell.z, s.d)
		s.wall = _railed(s) or (not opened and (s.type == "wall" or not s.connected))


## Sculpt.all(hole), made the first time it is asked for.
func sculpt_layers() -> Array[Sculpt]:
	if not _sculpts_made:
		_sculpts = Sculpt.all(hole)
		_sculpts_made = true
	return _sculpts


func _railed(s: Dictionary) -> bool:
	return hole.is_edge_railed(s.cell.x, s.cell.y, s.cell.z, s.d)


static func world_cell(tile: Dictionary, local: Vector2i) -> Vector3i:
	var c := TileCatalog.rotate_cell(local, tile.r)
	return Vector3i(tile.x + c.x, tile.y, tile.z + c.y)


## World floor height (metres) of a tile at a world XZ point.
static func floor_height(tile: Dictionary, world_xz: Vector2) -> float:
	var def := TileCatalog.get_def(tile.t)
	var origin := Vector2(tile.x, tile.z) * TileCatalog.CELL
	var local := TileCatalog.unrotate_point(world_xz - origin, tile.r)
	return tile.y * TileCatalog.STEP + TileCatalog.local_floor_height(def, local)


## The tile index covering the cell under a point, or -1.
func tile_at_point(p: Vector2) -> int:
	return cells2.get(Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL)), -1)


## Floor height at a point: the higher of the tile floor and small floor
## there, or NAN where there is no floor.
func floor_at(p: Vector2) -> float:
	var h := NAN
	var t := tile_at_point(p)
	if t >= 0:
		h = floor_height(hole.tiles[t], p)
	if not hole.sculpt.is_empty():
		for sc in sculpt_layers():
			var s := sc.height_at(p)
			if not is_nan(s) and (is_nan(h) or s > h):
				h = s
	return h


## Hidden pipes (`pipe` objects): {mouth, exit: floor points (Vector3), dir:
## the way the ball rolls out (Vector3, level), index: the object's}. The
## object stands at the mouth; params.to = [dx, dz] metres to the exit; its
## r turns the exit (0 = out towards -Z, like a kicker). The exit stands on
## the highest floor there no higher than the mouth (so under a bridge it
## finds the lane).
func pipes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in hole.objects.size():
		var o: Dictionary = hole.objects[i]
		if o.get("type", "") != "pipe":
			continue
		var params: Dictionary = o.get("params", {})
		var off: Array = params.get("offset", [0, 0])
		var local := Vector2(float(off[0]), float(off[1])) if off.size() >= 2 else Vector2.ZERO
		var xz := Vector2(o.x, o.z) * TileCatalog.CELL + TileCatalog.rotate_point(local, o.r)
		var my := floor_at(xz)
		if is_nan(my):
			my = o.y * TileCatalog.STEP
		var to: Array = params.get("to", [0.0, -2.0])
		var exz := xz + Vector2(float(to[0]), float(to[1]))
		var ey := floor_below(exz, my + 0.01)
		var d := TileCatalog.rotate_point(Vector2(0, -1), o.r)
		out.append({"mouth": Vector3(xz.x, my, xz.y), "exit": Vector3(exz.x, my if is_nan(ey) else ey, exz.y),
				"dir": Vector3(d.x, 0, d.y), "index": i, "ok": not is_nan(ey),
				"speed": float(params.get("speed", 1.0)), "spread": float(params.get("spread", 0.0))})
	return out


## The highest floor at p no higher than y (tile or any small floor layer).
func floor_below(p: Vector2, y: float) -> float:
	var h := NAN
	var t := tile_at_point(p)
	if t >= 0:
		var th := floor_height(hole.tiles[t], p)
		if not is_nan(th) and th <= y:
			h = th
	if not hole.sculpt.is_empty():
		for sc in sculpt_layers():
			var s := sc.height_at(p)
			if not is_nan(s) and s <= y and (is_nan(h) or s > h):
				h = s
	return h


## Where the cup objects stand (top of the floor), in order.
func cup_objects() -> Array[Vector3]:
	return objects_of("cup")


## Where tee spots ("tee_spot" objects) stand (top of the floor). A hole has at most one
## (2026-12-09, Casey: a tee placed freely like the cup, without the tile).
func tee_objects() -> Array[Vector3]:
	return objects_of("tee_spot")


## Where objects of a type stand on the floor (or at their saved base).
func objects_of(type: String) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for o in hole.objects:
		if o.get("type", "") == type:
			var params: Dictionary = o.get("params", {})
			var off: Array = params.get("offset", [0, 0])
			var local := Vector2(float(off[0]), float(off[1])) if off.size() >= 2 else Vector2.ZERO
			var xz := Vector2(o.x, o.z) * TileCatalog.CELL + TileCatalog.rotate_point(local, o.r)
			var y := floor_at(xz)
			if params.has("base"):
				y = float(params.base)
			out.append(Vector3(xz.x, o.y * TileCatalog.STEP if is_nan(y) else y, xz.y))
	return out


## The rails a socket's tile side carries, as centre lines [a, b] (metres,
## inset half a rail thickness into the tile): the whole side when it is a
## wall, or just the gaps beside small floor that covers part of it. One
## place for this geometry: the builder, planner and cup check all use it.
static func side_rails(s: Dictionary) -> Array:
	var out := []
	var t := HoleBuilder.WALL_THICKNESS
	var centre := Vector2(s.cell.x, s.cell.z) * TileCatalog.CELL
	var n := Vector2(TileCatalog.DIR_VEC[s.d])
	var axis := Vector2(1, 0) if s.d == "n" or s.d == "s" else Vector2(0, 1)
	var mid := centre + n * (TileCatalog.CELL / 2 - t / 2)
	if s.wall:
		out.append([mid - axis * TileCatalog.CELL / 2, mid + axis * TileCatalog.CELL / 2])
		return out
	for g in s.get("gaps", []):
		out.append([mid + axis * (-TileCatalog.CELL / 2 + g.x * Sculpt.Q), mid + axis * (-TileCatalog.CELL / 2 + g.y * Sculpt.Q)])
	return out


## Open sockets that lead nowhere and have no rail: places the ball can fall off.
func open_drop_edges() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in sockets:
		if not s.wall and not s.connected and not s.get("covered", false):
			out.append(s)
	return out


## Tile indices reachable from `start` through joined sockets (and through
## sculpted floor squares that join tiles).
func reachable_from(start: int) -> Dictionary:
	var adj := {}
	var all := links.duplicate()
	if not hole.sculpt.is_empty():
		all.append_array(Sculpt.all_tile_links(hole, self))
	# A pipe joins the tile at its mouth to the tile at its exit.
	for pp in pipes():
		var a := tile_at_point(Vector2(pp.mouth.x, pp.mouth.z))
		var b := tile_at_point(Vector2(pp.exit.x, pp.exit.z))
		if a >= 0 and b >= 0 and pp.ok:
			all.append(Vector2i(a, b))
	for l in all:
		adj.get_or_add(l.x, []).append(l.y)
		adj.get_or_add(l.y, []).append(l.x)
	var seen := {start: true}
	var queue := [start]
	while not queue.is_empty():
		var t: int = queue.pop_front()
		for n in adj.get(t, []):
			if not seen.has(n):
				seen[n] = true
				queue.append(n)
	return seen
