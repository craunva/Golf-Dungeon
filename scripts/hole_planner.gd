class_name HolePlanner
extends RefCounted
## Works out how a hole can be played, shot by shot, without running physics.
## The generator uses it to set par and to throw away holes with impossible
## shots; HoleBot uses it to choose each real putt.
##
## Model: waypoints on the floor (5 per flat cell: the centre and four points
## WAYPOINT_OFFSET towards each edge). A shot is a straight putt from one
## waypoint to another. It is allowed when a ball-sized corridor along it stays
## clear of rails, open drops, bank blocks, curved rails and objects, and a
## desktop putt (at most MAX_SPEED) can stop the ball there. The ball's roll is
## simulated in 1D along the shot with the same felt drag, slope pull and
## climb assist as ball.gd, so ramps are judged properly.
##
## Works on any hole built from the tile kit, hand-made or generated, and on
## holes with small floor (the workshop's sculpt layer): squares add floor
## (the highest floor counts, so a bridge is planned as its deck), their
## placed rails are walls, their open edges are drops (kept OPEN_MARGIN
## clear), and extra stopping points are spread over them.

## Clearance a putt keeps from rails and objects (ball radius plus aim slack).
const MARGIN := HoleBuilder.BALL_RADIUS + 0.05
## Clearance from an edge with no rail: falling off costs a stroke.
const OPEN_MARGIN := 0.3
## Planning keeps this much clearance (MARGIN plus slack for where the ball
## really stops), so planned shots still work from a few cm off a waypoint.
const PLAN_MARGIN := MARGIN + 0.025
## Relaxed clearance for the first few cm of a shot, so a ball resting
## against a rail can still be hit away from it.
const START_MARGIN := HoleBuilder.BALL_RADIUS + 0.005
const START_RELAX := 0.15
const SAMPLE := 0.1
## Hardest putt the planner asks for: a desktop putt with a little in hand.
const MAX_SPEED := BallPhysics.MAX_PUTT_SPEED * 0.9
const WAYPOINT_OFFSET := 0.55
const EDGE_OFFSET := 0.85
## Cup shots aim to stop this far past the cup centre (it drops in on the way).
const CUP_OVERSHOOT := 0.25
## A shot may stop at most this far past its target (downhill overshoot).
const STOP_SLACK := 0.6
const CUP_KEEP_OUT := 0.12
## Extra speed on putts over a ramp (see speed_for).
const SLOPE_SPARE := 1.08
## How far past its target a putt down a ramp may run (m).
const DOWNHILL_SLACK := 2.0
const SIM_DT := 1.0 / 90.0
## Round shapes in a tile's floor: kind -> [height, radius, about the middle
## of a 2 x 2 tile].
const BUMPS := {
	"mound": [TileCatalog.MOUND_HEIGHT, TileCatalog.MOUND_RADIUS, false], "dip": [-TileCatalog.DIP_DEPTH, TileCatalog.DIP_RADIUS, false],
	"bowl": [-TileCatalog.BOWL_DEPTH, TileCatalog.BOWL_RADIUS, false],
	"knoll": [TileCatalog.KNOLL_HEIGHT, TileCatalog.KNOLL_RADIUS, true], "basin": [-TileCatalog.BASIN_DEPTH, TileCatalog.KNOLL_RADIUS, true],
}
const FLAT_SLOPE := 0.035   # tan(2 degrees): flatter than this counts as flat

var hole: HoleData
var layout: HoleLayout
var cup := Vector3.ZERO
## Vector2i cell -> tile index (the tile kit never stacks tiles).
var cell_tile := {}
## Vector3i(x, z, dir index) -> "wall" | "drop" | "joined"
var sides := {}
## {kind: "circle", c: Vector2, r} or {kind: "rect", c: Vector2, half: Vector2, rot: float}
var obstacles: Array[Dictionary] = []
## Things a putt can go up or over instead of round: full-width jump kickers
## and low walls. {kind: "kicker" | "wall", c, half, rot, base (floor y),
## height, axis (kicker: world XZ direction it climbs towards)}
var jumpers: Array[Dictionary] = []
## Kickers at least this wide fill the lane: the planner jumps them. Narrower
## ones (the Physics Lab's) stay obstacles to go round.
const JUMP_KICKER_WIDTH := 1.4
## Measured on the Tile Showroom (2026-11-28): a ball loses far more on a
## kicker than on a ramp. It slides (the kicker has no friction, so its spin
## is kept), taking about 15% off at the foot and feeling the full pull of
## gravity going up. Lip speed from 3.0 / 3.6 / 4.0 m/s two metres out was
## 1.47 / 2.24 / 2.71 m/s; these numbers give a little less.
const KICKER_FOOT_KEEP := 0.85
const KICKER_PULL := 1.0
## A putt must meet a jump kicker within this angle of straight on.
const KICKER_MAX_ANGLE := 25.0
## Set by _stop_distance: did the last simulated putt leave the ground?
var _sim_flew := false
## Takeoffs in the last simulated putt. A planned putt makes at most one:
## coming off a jump the ball is still running, and a second kicker met at
## that speed is too far from the model (the bot fell in over and over,
## 2026-12-15).
var _sim_flights := 0
var _min_floor := 0.0
## Fresh snow (HoleData.snow) as rectangles. The roll model treats all of it
## as fresh: the bot plans for the slow roll and never counts on a track.
var _snow: Array[Rect2] = []
## Wind lanes (WindField), or null. A putt whose line crosses a lane is
## planned with wind_shot(): the ball's bent path is rolled out and the aim
## and speed corrected until it stops at the target. Nothing in a lane is a
## stopping point (a ball does not stop there).
var _wind: WindField = null
var _wind_cache := {}
## Roll-out on flat felt for speeds 0, ROLL_TABLE_STEP, ... (m), for turning
## a distance error into a speed change.
var _roll_table := PackedFloat32Array()
const ROLL_TABLE_STEP := 0.05
## How close (m) a planned putt through wind must stop to its target, and
## how near the cup's middle its path must pass.
const WIND_TOLERANCE := 0.06
const WIND_CUP_TOLERANCE := 0.025
const WIND_DT := 1.0 / 45.0
## Floor points (x, floor height, z). Index 0 is the cup.
var waypoints: Array[Vector3] = []
var is_centre: Array[bool] = []
## Fewest shots from each waypoint to hole out (-1 = cannot).
var shots_to_cup := PackedInt32Array()
var flat_reach := 0.0
## Precomputed per cell (Vector2i -> GRID x GRID PackedFloat32Array):
## clearance() and floor height. Exact checks took seconds per hole.
const GRID := 32
const GRID_ERROR := 0.05
var _clear_grid := {}
var _height_grid := {}
var _ramp_cell := {}
var _los_cache := {}
## Vector2i cell -> [Vector2 post centres] (see _collect_posts).
var _posts := {}
const POST_HALF := (HoleBuilder.WALL_THICKNESS + 0.03) / 2
var _touched_jumper := false
var _cup2 := Vector2.ZERO
## Hidden pipes (HoleLayout.pipes, usable ones): their mouths are holes like
## the cup (putts keep clear unless aiming in); a mouth is a graph node whose
## shots left are those from where the pipe lets the ball out.
var pipes: Array[Dictionary] = []
var _mouths2: Array[Vector2] = []
var _pipe_landing := {}   # mouth waypoint index -> landing waypoint index
var _EMPTY := PackedFloat32Array()
## Vector2i cell -> floor height for plain flat cells (absent for shaped ones).
var _flat_height := {}
## Vector2i cell -> plane (h0, dh/dx, dh/dz) for ramp cells.
var _plane := {}
## Vector2i cell -> [base height, middle, height, radius] of the round mound
## or hollow a cell belongs to (the same sums as TileCatalog._bump).
var _bump := {}
## Squares (Sculpt.Q) under fresh snow: snow is laid on that grid, and a set
## is much quicker to ask than twenty rectangles.
var _snow_squares := {}
## Small floor: one Sculpt per layer (empty when the hole has none), the
## cells it touches, and its edges per cell: Vector2i -> [{a, b, kind}]
## where kind is "rail" (a placed rail on the side `inward` points to) or
## "drop" (no floor beyond).
var _sculpt: Array[Sculpt] = []
var _sculpt_cells := {}
var _sculpt_edges := {}
## Stopping points spread over small floor are at least this far apart.
const SQUARE_POINT_GAP := 0.45


func _init(h: HoleData) -> void:
	hole = h
	layout = HoleLayout.new(h)
	cup = h.cup
	_cup2 = Vector2(cup.x, cup.z)
	for pp in layout.pipes():
		if pp.ok:
			pipes.append(pp)
			_mouths2.append(Vector2(pp.mouth.x, pp.mouth.z))
	if not h.sculpt.is_empty():
		_sculpt = Sculpt.all(h)
		_collect_sculpt()
	for c in layout.cells:
		cell_tile[Vector2i(c.x, c.z)] = layout.cells[c]
		var tile: Dictionary = h.tiles[layout.cells[c]]
		var kind: String = TileCatalog.get_def(tile.t).get("floor", "flat")
		var cc := Vector2i(c.x, c.z)
		if _sculpt_cells.has(cc):
			continue   # small floor in this cell: no fast path, ask floor_y()
		if kind == "flat" and not TileCatalog.get_def(tile.t).has("holes"):
			_flat_height[cc] = tile.y * TileCatalog.STEP
		elif kind == "ramp":
			# Each ramp cell is one plane (the slope or the flat landing).
			var o := Vector2(cc) * TileCatalog.CELL
			var h0 := HoleLayout.floor_height(tile, o)
			var gx := (HoleLayout.floor_height(tile, o + Vector2(0.5, 0)) - HoleLayout.floor_height(tile, o - Vector2(0.5, 0)))
			var gz := (HoleLayout.floor_height(tile, o + Vector2(0, 0.5)) - HoleLayout.floor_height(tile, o - Vector2(0, 0.5)))
			_plane[cc] = Vector3(h0 - gx * o.x - gz * o.y, gx, gz)
		elif BUMPS.has(kind):
			var mid := Vector2(tile.x, tile.z) * TileCatalog.CELL
			if BUMPS[kind][2]:
				mid += TileCatalog.rotate_point(Vector2(TileCatalog.CELL, -TileCatalog.CELL) / 2, tile.r)
			_bump[cc] = [tile.y * TileCatalog.STEP, mid, float(BUMPS[kind][0]), float(BUMPS[kind][1])]
	for s in layout.sockets:
		var key := Vector3i(s.cell.x, s.cell.z, TileCatalog.DIRS.find(s.d))
		if s.wall:
			sides[key] = "wall"
		elif not s.connected:
			sides[key] = "drop"
		else:
			sides[key] = "joined"
	_collect_obstacles()
	_collect_posts()
	_min_floor = h.min_floor_y()
	_snow = SnowField.rects_of(h)
	for q in _snow:
		var q0 := (q.position / Sculpt.Q).round()
		var q1 := (q.end / Sculpt.Q).round()
		for x in range(int(q0.x), int(q1.x)):
			for z in range(int(q0.y), int(q1.y)):
				_snow_squares[Vector2i(x, z)] = true
	_wind = WindField.from_hole(h)
	_build_grids()
	# A little short of the real roll-out, so planned putts never need the
	# very last of the power.
	flat_reach = _stop_distance(Vector2.ZERO, Vector2(0, -1), MAX_SPEED, true) * 0.97
	_build_waypoints()
	_build_graph()


# --- Floor and clearance ------------------------------------------------------

func tile_at(p: Vector2) -> int:
	return cell_tile.get(Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL)), -1)


func floor_y(p: Vector2) -> float:
	var c := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
	var flat_h: float = _flat_height.get(c, NAN)
	if not is_nan(flat_h):
		return flat_h   # most cells: no rotation maths needed
	var plane: Vector3 = _plane.get(c, Vector3.INF)
	if plane != Vector3.INF:
		return plane.x + plane.y * p.x + plane.z * p.y
	if _bump.has(c):
		var u: Array = _bump[c]
		var d := p.distance_to(u[1])
		if d >= u[3]:
			return u[0]
		var k := cos(PI * 0.5 * d / u[3])
		return u[0] + u[2] * k * k
	var t: int = cell_tile.get(c, -1)
	var h := NAN if t < 0 else HoleLayout.floor_height(hole.tiles[t], p)
	if _sculpt_cells.has(c):
		for sc in _sculpt:
			var s := sc.height_at(p)
			if not is_nan(s) and (is_nan(h) or s > h):
				h = s
	return h


## Cells the planner covers: every tile cell and every cell with small floor.
func _plan_cells() -> Array:
	var out := cell_tile.keys()
	for c in _sculpt_cells:
		if not cell_tile.has(c):
			out.append(c)
	return out


## Small floor edges that matter to a putt, listed per cell they reach into:
## placed rails, edges with no floor beyond (drops, including steps down and
## a half square's diagonal), and the rails a tile keeps beside squares that
## cover only part of its side.
func _collect_sculpt() -> void:
	for sc in _sculpt:
		for c in sc.index:
			_sculpt_cells[Sculpt.cell_of_fine(c)] = true
	var add := func(e: Dictionary) -> void:
		var lo := Vector2(minf(e.a.x, e.b.x), minf(e.a.y, e.b.y)) - Vector2.ONE * 0.6
		var hi := Vector2(maxf(e.a.x, e.b.x), maxf(e.a.y, e.b.y)) + Vector2.ONE * 0.6
		for cx in range(roundi(lo.x / TileCatalog.CELL), roundi(hi.x / TileCatalog.CELL) + 1):
			for cz in range(roundi(lo.y / TileCatalog.CELL), roundi(hi.y / TileCatalog.CELL) + 1):
				(_sculpt_edges.get_or_add(Vector2i(cx, cz), []) as Array).append(e)
	for sc in _sculpt:
		for r in sc.rails(layout):
			var ra := Vector2(r.a.x, r.a.z)
			var rb := Vector2(r.b.x, r.b.z)
			add.call({"a": ra, "b": rb, "kind": "rail", "inward": r.inward,
					"probe": (ra + rb) / 2 + (r.inward as Vector2) * 0.02, "h": (r.a.y + r.b.y) / 2})
		for c in sc.index:
			var cs := Sculpt.corners(c)
			for d in ["n", "e", "s", "w", "x"]:
				var kind := sc.edge_kind(c, d, layout)
				if kind != "open":
					continue
				var a: Vector2
				var b: Vector2
				if d == "x":
					var dg := sc.diagonal(c)
					a = cs[dg[0]]
					b = cs[dg[1]]
				else:
					var ec: Array = Sculpt.EDGE_CORNERS[d]
					a = cs[ec[0]]
					b = cs[ec[1]]
				# A tile beyond at the same height is no drop.
				var mid := (a + b) / 2
				var out_dir := Vector2(TileCatalog.DIR_VEC[d]) if d != "x" else (mid - Sculpt.centre(c)).normalized()
				var beyond := mid + out_dir * 0.02
				var t := layout.tile_at_point(beyond)
				var here := sc.height_at(mid - out_dir * 0.02)
				if t >= 0 and not is_nan(here) and absf(HoleLayout.floor_height(hole.tiles[t], beyond) - here) < Sculpt.JOIN_TOLERANCE:
					continue
				var eh := (sc.height_at(a.lerp(b, 0.25) - out_dir * 0.02) + sc.height_at(a.lerp(b, 0.75) - out_dir * 0.02)) / 2
				add.call({"a": a, "b": b, "kind": "drop", "probe": mid - out_dir * 0.02, "h": eh})
			# A round floor edge (CurveWall.EDGE_TYPE) is a drop along the curve.
			for e in sc.clip_edges(c):
				var ca: Vector2 = e[0]
				var cb: Vector2 = e[1]
				var cout: Vector2 = e[2]
				var cmid := (ca + cb) / 2
				var cbeyond := cmid + cout * 0.02
				var ct := layout.tile_at_point(cbeyond)
				var chere := sc.height_at(cmid - cout * 0.02)
				if ct >= 0 and not is_nan(chere) and absf(HoleLayout.floor_height(hole.tiles[ct], cbeyond) - chere) < Sculpt.JOIN_TOLERANCE:
					continue
				add.call({"a": ca, "b": cb, "kind": "drop", "probe": cmid - cout * 0.02, "h": sc.bilinear(c, cmid)})
	# Tile sides partly met by squares keep rails across the gaps.
	for s in layout.sockets:
		if not s.wall:
			for seg in HoleLayout.side_rails(s):
				obstacles.append({"kind": "segment", "a": seg[0], "b": seg[1]})


## Floor height from the grid (NAN off the hole).
func floor_fast(p: Vector2) -> float:
	var c := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
	var g: PackedFloat32Array = _height_grid.get(c, PackedFloat32Array())
	if g.is_empty():
		return NAN
	return g[_grid_index(p, c)]


func is_ramp_at(p: Vector2) -> bool:
	return _ramp_cell.get(Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL)), false)


func _build_grids() -> void:
	var step := TileCatalog.CELL / GRID
	for c in _plan_cells():
		var t: int = cell_tile.get(c, -1)
		_ramp_cell[c] = t >= 0 and TileCatalog.get_def(hole.tiles[t].t).get("floor", "flat") == "ramp"
		if _sculpt_cells.has(c):
			_ramp_cell[c] = true   # small floor may slope anywhere
		var cg := PackedFloat32Array()
		var hg := PackedFloat32Array()
		cg.resize(GRID * GRID)
		hg.resize(GRID * GRID)
		for iz in GRID:
			for ix in GRID:
				var p := Vector2(c) * TileCatalog.CELL + Vector2(-1 + (ix + 0.5) * step, -1 + (iz + 0.5) * step)
				cg[iz * GRID + ix] = clearance(p)
				hg[iz * GRID + ix] = floor_y(p)
		_clear_grid[c] = cg
		_height_grid[c] = hg


func _grid_index(p: Vector2, c: Vector2i) -> int:
	var lx := p.x / TileCatalog.CELL - c.x + 0.5
	var lz := p.y / TileCatalog.CELL - c.y + 0.5
	return clampi(int(lz * GRID), 0, GRID - 1) * GRID + clampi(int(lx * GRID), 0, GRID - 1)


## clear() from the precomputed grid. The grid is up to GRID_ERROR off, so
## values that close to the line are worked out exactly.
func clear_fast(p: Vector2, margin := MARGIN, allow_cup := false) -> bool:
	var c := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
	var g: PackedFloat32Array = _clear_grid.get(c, PackedFloat32Array())
	if g.is_empty():
		return false
	var room := g[_grid_index(p, c)]
	if absf(room - margin) < GRID_ERROR:
		room = clearance(p)
	if room < margin:
		return false
	return allow_cup or not _near_hole(p, CUP_KEEP_OUT)


## Is p within r of the cup or a pipe mouth?
func _near_hole(p: Vector2, r: float) -> bool:
	if p.distance_squared_to(_cup2) < r * r:
		return true
	for m in _mouths2:
		if p.distance_squared_to(m) < r * r:
			return true
	return false


## Can the ball's centre line pass through p with `margin` to spare?
func clear(p: Vector2, margin := MARGIN, allow_cup := false) -> bool:
	if clearance(p) < margin:
		return false
	return allow_cup or not _near_hole(p, CUP_KEEP_OUT)


## Is p on a conveyor belt, or within `grow` of one? (Nothing stands on one.)
func on_belt(p: Vector2, grow := 0.0) -> bool:
	return _wind != null and _wind.belts.any(func(b): return WindField.inside(b, p, grow))


## How much room the ball's centre line has at p: the largest margin that
## clear() would accept there (negative inside a rail or object, -INF off the hole).
## An edge with no rail counts as OPEN_MARGIN - MARGIN nearer than it is.
func clearance(p: Vector2) -> float:
	var c := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
	var t: int = cell_tile.get(c, -1)
	var room := INF
	if _sculpt_cells.has(c) or _sculpt_edges.has(c):
		if is_nan(floor_y(p)):
			return -INF
		for e in _sculpt_edges.get(c, []):
			# Only edges of the floor that is on top there: a lane's rails under a
			# bridge do not touch a putt across the bridge.
			if not e.has("top"):
				e.top = absf(floor_y(e.probe) - float(e.h)) < 0.05
			if not e.top:
				continue
			var q := Geometry2D.get_closest_point_to_segment(p, e.a, e.b)
			var dist := q.distance_to(p)
			if e.kind == "drop":
				# Past the end of an open edge (round a corner where the floor
				# turns) only part of the margin applies; the next edge along
				# carries the rest if the floor really ends there.
				var ab: Vector2 = e.b - e.a
				var ea: Vector2 = e.a
				var tt: float = (p - ea).dot(ab) / maxf(ab.length_squared(), 1e-9)
				var m := OPEN_MARGIN - MARGIN
				room = minf(room, dist - (m if tt >= -1e-4 and tt <= 1.0001 else m * 0.4))
			else:
				var inward: Vector2 = e.inward
				# Inside the rail (on its side of the edge): rail thickness.
				room = minf(room, dist - Sculpt.RAIL_THICKNESS if (p - q).dot(inward) >= 0.0 else dist)
		if t < 0 or not _on_tile_floor(p, t):
			# On small floor outside any tile (or raised above it): only
			# objects and posts still apply.
			return minf(room, _object_room(p, c))
	elif t < 0:
		return -INF
	var local := p - Vector2(c) * TileCatalog.CELL
	var half := TileCatalog.CELL / 2
	for i in 4:
		var dv: Vector2 = Vector2(TileCatalog.DIR_VEC[TileCatalog.DIRS[i]])
		var dist := half - local.dot(dv)
		match sides.get(Vector3i(c.x, c.y, i), "joined"):
			"wall":
				room = minf(room, dist - HoleBuilder.WALL_THICKNESS)
			"drop":
				room = minf(room, dist - (OPEN_MARGIN - MARGIN))
	var tile: Dictionary = hole.tiles[t]
	var def := TileCatalog.get_def(tile.t)
	var origin := Vector2(tile.x, tile.z) * TileCatalog.CELL
	var curve: String = def.get("curve", "")
	if curve != "":
		# Curved rail across the outer corner: stay inside the quarter circle
		# round the inner corner.
		var arc := TileCatalog.curve_arc(def)
		var inner := origin + TileCatalog.rotate_point(arc.centre, tile.r)
		room = minf(room, float(arc.radius) - HoleBuilder.WALL_THICKNESS - p.distance_to(inner))
	var bank: String = def.get("bank", "")
	if bank != "":
		# Bank block: a rail straight across the outer corner (as HoleBuilder
		# places it). Stay on the inner side of it.
		var sx := -1.0 if bank.contains("w") else 1.0
		var sz := -1.0 if bank.contains("n") else 1.0
		var wt := HoleBuilder.WALL_THICKNESS
		var la := origin + TileCatalog.rotate_point(Vector2(sx * (half - HoleBuilder.BANK_LEG - wt / 2), sz * (half - wt)), tile.r)
		var lb := origin + TileCatalog.rotate_point(Vector2(sx * (half - wt), sz * (half - HoleBuilder.BANK_LEG - wt / 2)), tile.r)
		var n := (lb - la).orthogonal().normalized()
		if n.dot(origin - la) < 0.0:
			n = -n
		room = minf(room, n.dot(p - la) - wt / 2)
	if def.has("holes"):
		# Keep well clear of a hole's edge (spike pits too), like an open drop.
		var lq := TileCatalog.unrotate_point(p - origin, tile.r)
		for r in def.holes:
			var rc: Rect2 = r
			var q := (lq - rc.get_center()).abs() - rc.size / 2
			var out := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0)
			room = minf(room, out - (OPEN_MARGIN - MARGIN))
	return minf(room, _object_room(p, c))


## Is the floor at p the tile's own (not small floor raised above it)?
func _on_tile_floor(p: Vector2, t: int) -> bool:
	return absf(HoleLayout.floor_height(hole.tiles[t], p) - floor_y(p)) < 0.01


## Room left by rail posts and objects at p.
func _object_room(p: Vector2, c: Vector2i) -> float:
	var room := INF
	for q in _posts.get(c, []):
		room = minf(room, maxf(absf(p.x - q.x), absf(p.y - q.y)) - POST_HALF)
	for o in obstacles:
		if o.kind == "segment":
			room = minf(room, Geometry2D.get_closest_point_to_segment(p, o.a, o.b).distance_to(p) - float(o.get("half", HoleBuilder.WALL_THICKNESS / 2)))
		elif o.kind == "circle":
			room = minf(room, p.distance_to(o.c) - o.r)
		elif o.kind == "polyline":
			var bx: Rect2 = o.box
			var dx := maxf(maxf(bx.position.x - p.x, p.x - bx.end.x), 0.0)
			var dz := maxf(maxf(bx.position.y - p.y, p.y - bx.end.y), 0.0)
			if Vector2(dx, dz).length() - float(o.half) >= room:
				continue
			var pts: PackedVector2Array = o.pts
			for i in pts.size() - 1:
				room = minf(room, Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p) - float(o.half))
		else:
			var q: Vector2 = (p - o.c).rotated(-o.rot)
			room = minf(room, maxf(absf(q.x) - o.half.x, absf(q.y) - o.half.y))
	return room


## The jumper (kicker or low wall) at p, or {}.
func jumper_at(p: Vector2) -> Dictionary:
	for j in jumpers:
		var q: Vector2 = (p - j.c).rotated(-j.rot)
		if absf(q.x) < j.half.x and absf(q.y) < j.half.y:
			return j
	return {}


## What the ball rolls on at p: the floor, a kicker's slope, or a low wall's
## top. NAN where there is nothing (a trench, off the hole).
func surface_y(p: Vector2) -> float:
	if jumpers.is_empty():
		return floor_y(p)   # most holes: skip the lookup (it makes a new {} each call)
	var j := jumper_at(p)
	if j.is_empty():
		return floor_y(p)
	if j.kind == "wall":
		return j.base + j.height
	var q: Vector2 = (p - j.c).rotated(-j.rot)
	var t := clampf((j.half.y - q.y) / (2.0 * j.half.y), 0.0, 1.0)   # 0 at the front, 1 at the lip
	var f := floor_y(p)
	return maxf(j.base + j.height * t, f if not is_nan(f) else -INF)


## Is a putt along a -> b clear? Returns {ok, slope: bool (crosses a ramp)}.
func segment_clear(a: Vector2, b: Vector2, to_cup := false, relax := 0) -> Dictionary:
	# Clear is the same both ways (unless a kicker is involved), and the graph
	# asks for every pair twice.
	var key := Vector4(a.x, a.y, b.x, b.y) if a < b else Vector4(b.x, b.y, a.x, a.y)
	var cacheable := relax == 0 and not to_cup
	if cacheable and _los_cache.has(key):
		return _los_cache[key]
	_touched_jumper = false
	var res := _segment_clear(a, b, to_cup, relax)
	if cacheable and not _touched_jumper:
		_los_cache[key] = res
	return res


func _segment_clear(a: Vector2, b: Vector2, to_cup: bool, relax: int) -> Dictionary:
	var len := a.distance_to(b)
	var n := maxi(1, ceili(len / SAMPLE))
	var slope := false
	var h0 := floor_fast(a)
	var dir := (b - a) / maxf(len, 1e-6)
	for i in n + 1:
		var s := len * i / n
		var p := a.lerp(b, float(i) / n)
		var near_cup := to_cup and s > len - CUP_KEEP_OUT - 0.01
		if relax == 2 and s < START_RELAX:
			continue   # getting unstuck: the ball may be touching a rail
		if relax == 2 or (relax == 1 and s < START_RELAX):
			if not clear(p, START_MARGIN, near_cup):
				return {"ok": false, "slope": slope}
		else:
			# clear_fast() and floor_fast() inlined: this loop is most of the
			# planner's time.
			var c := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
			var cg: PackedFloat32Array = _clear_grid.get(c, _EMPTY)
			if cg.is_empty():
				return {"ok": false, "slope": slope}
			var gi := _grid_index(p, c)
			var room := cg[gi]
			var m := PLAN_MARGIN if relax == 0 else MARGIN
			if room < m + GRID_ERROR and (room < m - GRID_ERROR or clearance(p) < m):
				return {"ok": false, "slope": slope}
			if not near_cup and p.distance_squared_to(_cup2) < CUP_KEEP_OUT * CUP_KEEP_OUT:
				return {"ok": false, "slope": slope}
			for mo in _mouths2:
				if p.distance_squared_to(mo) < CUP_KEEP_OUT * CUP_KEEP_OUT and not (near_cup and mo.distance_squared_to(b) < 1e-4):
					return {"ok": false, "slope": slope}
			var fh0: float = (_height_grid[c] as PackedFloat32Array)[gi]
			slope = slope or is_nan(fh0) or absf(fh0 - h0) > 0.002
			if jumpers.is_empty():
				continue
		var fh := floor_fast(p)
		slope = slope or is_nan(fh) or absf(fh - h0) > 0.002
		if not jumpers.is_empty():
			var j := jumper_at(p)
			if not j.is_empty():
				slope = true
				_touched_jumper = true
				if j.kind == "kicker" and dir.dot(j.axis) < cos(deg_to_rad(KICKER_MAX_ANGLE)):
					return {"ok": false, "slope": slope}
	return {"ok": true, "slope": slope}


# --- Roll model ------------------------------------------------------------------

## How far (horizontally) a putt at v0 from a towards dir rolls before it
## stops. -1 if it stalls on a slope (it would roll back), runs into a step
## or a low wall, or falls (into a trench, off an open edge). Follows the
## floor, kickers and wall tops; where the surface drops away (a kicker's
## lip, a ledge, a trench) the ball flies until it comes down again.
## Sets _sim_flew.
## With `until`, stops early once the ball has rolled that far (returns s).
func _stop_distance(a: Vector2, dir: Vector2, v0: float, flat := false, until := INF) -> float:
	_sim_flew = false
	_sim_flights = 0
	var s := 0.0
	var v := v0
	if flat:
		for i in 4000:
			var decel := GolfBall.slow_decel(BallPhysics.felt_decel(v), v)
			v = maxf(0.0, v - decel * SIM_DT)
			if v <= 0.0:
				return s
			s += v * SIM_DT
			if s >= until:
				return s
		return s
	var flying := false
	var on_kicker := false
	var y := 0.0
	var vx := 0.0
	var vy := 0.0
	for i in 4000:
		if s >= until and not flying:
			return s
		var p := a + dir * s
		if flying:
			s += vx * SIM_DT
			y += vy * SIM_DT
			vy -= BallPhysics.GRAVITY * SIM_DT
			p = a + dir * s
			var hs := surface_y(p)
			if not is_nan(hs) and y <= hs:
				if not jumper_at(p).is_empty() and jumper_at(p).kind == "wall":
					return -1.0   # flew into the wall
				if is_nan(surface_y(p - dir * HoleBuilder.BALL_RADIUS)):
					return -1.0   # caught the far edge of the trench
				flying = false
				v = vx   # landing keeps the forward speed
			elif y < _min_floor - 0.3:
				return -1.0
			continue
		var h := surface_y(p)
		if is_nan(h):
			return -1.0
		var step := maxf(v * SIM_DT, 0.01)
		var ahead := surface_y(p + dir * step)
		if is_nan(ahead) or ahead < h - 0.02:
			# The surface drops away: take off along the slope it leaves.
			var back := surface_y(p - dir * 0.02)
			var g0 := 0.0 if is_nan(back) else (h - back) / 0.02
			var c0 := 1.0 / sqrt(1.0 + g0 * g0)
			vx = v * c0
			vy = v * g0 * c0
			y = h
			flying = true
			_sim_flew = true
			_sim_flights += 1
			continue
		if ahead > h + 0.02:
			return -1.0   # a step up or a wall face
		var h0 := surface_y(p - dir * 0.01)
		var h1 := surface_y(p + dir * 0.01)
		var g := 0.0
		if not is_nan(h0) and not is_nan(h1) and absf(h1 - h0) < 0.01:
			g = (h1 - h0) / 0.02
		var sin_t := g / sqrt(1.0 + g * g)
		var pull := BallPhysics.SLOPE_GRAVITY * 5.0 / 7.0 * sin_t   # positive = uphill
		if pull > 0.0:
			pull *= BallPhysics.RAMP_CLIMB_GRAVITY
		if not jumpers.is_empty():
			var jk := jumper_at(p)
			var now_kicker: bool = not jk.is_empty() and jk.kind == "kicker"
			if now_kicker and not on_kicker:
				v *= KICKER_FOOT_KEEP
			if now_kicker:
				pull = BallPhysics.SLOPE_GRAVITY * sin_t * KICKER_PULL
			on_kicker = now_kicker
		v -= pull * SIM_DT
		var decel := BallPhysics.felt_decel(v)
		if not _snow.is_empty() and _snow_squares.has(Vector2i(floori(p.x / Sculpt.Q), floori(p.y / Sculpt.Q))):
			decel *= BallPhysics.SNOW_DRAG
		if absf(g) < FLAT_SLOPE:
			decel = GolfBall.slow_decel(decel, absf(v))
		v = maxf(0.0, v - decel * SIM_DT)
		if v <= 0.0:
			if absf(g) < FLAT_SLOPE:
				return s
			return _settle_back(a, dir, s)
		s += v * SIM_DT / sqrt(1.0 + g * g)
	return s


## A ball that stalls on a slope rolls back down. If the slope behind it
## leads into a hollow (a dip, the foot of a hump) within 2 m, it settles at
## the bottom: return that distance along the putt. Otherwise -1 (it would
## roll away). Since the Walkabout felt (2026-12-06) balls coast further
## onto far slopes, and treating every stall as a fail left the bot with no
## way through a dip.
func _settle_back(a: Vector2, dir: Vector2, s: float) -> float:
	var prev := surface_y(a + dir * s)
	var t := s
	for i in 40:
		t -= 0.05
		if t <= 0.0:
			return -1.0
		var h := surface_y(a + dir * t)
		if is_nan(h):
			return -1.0
		if h >= prev - 0.0005:
			# Stopped descending: the bottom. Only a flat bottom counts.
			var g := (surface_y(a + dir * (t + 0.05)) - surface_y(a + dir * (t - 0.05))) / 0.1
			return t if absf(g) < FLAT_SLOPE * 2.0 else -1.0
		prev = h
	return -1.0


## Does the straight line from a to b pass over snow? Such a putt needs the
## full roll model: the flat one knows nothing of where the snow lies.
func crosses_snow(a: Vector2, b: Vector2) -> bool:
	if _snow.is_empty():
		return false
	var n := maxi(1, ceili(a.distance_to(b) / 0.1))
	for k in n + 1:
		var p := a.lerp(b, float(k) / n)
		if _snow_squares.has(Vector2i(floori(p.x / Sculpt.Q), floori(p.y / Sculpt.Q))):
			return true
	return false


## Putt speed (m/s) from a that stops about at b (plus `extra`), or -1 if
## no putt up to MAX_SPEED gets there, or every one that does runs far past.
## Real putts stop a few cm short of the model, so flat putts get 2% more and
## putts over a ramp SLOPE_SPARE more: right at the speed that only just
## crests a ramp the ball stalls on the top or rolls back.
func speed_for(a: Vector2, b: Vector2, extra := 0.0, flat := false) -> float:
	var dir := (b - a).normalized()
	var d := a.distance_to(b) + extra
	# The hardest putt that gets there. Not always MAX_SPEED: since the
	# Walkabout felt (2026-12-06) the top speed is high enough that a full
	# putt over a jump can fly into the low wall beyond it.
	var hi := -1.0
	for i in 8:
		var s := MAX_SPEED * (1.0 - i * 0.1)
		if _stop_distance(a, dir, s, flat, d) >= d:
			hi = s
			break
	if hi < 0.0:
		return -1.0
	var lo := 0.0
	for i in 11:
		var mid := (lo + hi) / 2
		if _stop_distance(a, dir, mid, flat, d) >= d:
			hi = mid
		else:
			lo = mid
	var rest := _stop_distance(a, dir, hi, flat)
	if rest < 0.0 or rest > d + (DOWNHILL_SLACK if _sim_flew else STOP_SLACK):
		return _scan_speed(a, dir, d, flat)
	_stop_distance(a, dir, hi, flat)
	var flew := _sim_flew
	var drop := 0.0 if flat else floor_fast(a) - floor_fast(b)
	if absf(drop) < 0.01 and not flew:
		var flat_spare := minf(hi * 1.02, BallPhysics.MAX_PUTT_SPEED)
		return flat_spare if _stop_distance(a, dir, flat_spare, flat) >= 0.0 else hi
	# Downhill or over a jump, anything that makes it runs on well past, so a
	# longer run-on into the next rail is accepted.
	var slack := DOWNHILL_SLACK if drop > 0.0 or flew else STOP_SLACK * 1.5
	for k in [SLOPE_SPARE, 1.04]:
		var spare := minf(hi * k, BallPhysics.MAX_PUTT_SPEED)
		var r := _stop_distance(a, dir, spare, flat)
		if r >= 0.0 and r <= d + slack:
			return spare
	return hi


## Fallback for speed_for when roll-out is not monotonic in speed (over hills,
## dips and jumps a slightly harder putt can stall on a slope or fly into a
## wall): the softest speed, in 0.1 m/s steps, that stops near d.
func _scan_speed(a: Vector2, dir: Vector2, d: float, flat: bool) -> float:
	var s := 0.5
	while s <= MAX_SPEED:
		var r := _stop_distance(a, dir, s, flat)
		if r >= d - STOP_SLACK and r <= d + (DOWNHILL_SLACK if _sim_flew else STOP_SLACK):
			return s
		s += 0.1
	return -1.0


## Can a putt from a stop at b? (LOS plus speed.)
func shot_ok(a: Vector2, b: Vector2, to_cup: bool, relax := 0) -> bool:
	if a.distance_to(b) > flat_reach + 3.0:
		return false
	var los := segment_clear(a, b, to_cup, relax)
	if not los.ok:
		return false
	if _wind and _wind.crosses(a, b):
		# The wind sums are for bare, level felt: no snow, slopes or jumps.
		return not crosses_snow(a, b) and not wind_shot(a, b, to_cup, relax).is_empty()
	var extra := CUP_OVERSHOOT if to_cup else 0.0
	var d := a.distance_to(b) + extra
	if not los.slope and not crosses_snow(a, b):
		return d <= flat_reach
	# Over a ramp: the hardest putt must get there, and (downhill) the
	# softest must not run far past. In between, some speed stops close to it.
	var dir := (b - a).normalized()
	if _stop_distance(a, dir, MAX_SPEED / SLOPE_SPARE, false, d) < d:
		return false
	if floor_fast(b) < floor_fast(a) - 0.01:
		var soft := _stop_distance(a, dir, 0.3)
		return soft >= 0.0 and soft <= d + DOWNHILL_SLACK
	return true


# --- Wind ------------------------------------------------------------------------

## Roll-out on flat felt at `speed` and the speed that rolls `d`, from a table.
func _table_roll(speed: float) -> float:
	if _roll_table.is_empty():
		var n := ceili(BallPhysics.MAX_PUTT_SPEED / ROLL_TABLE_STEP) + 1
		_roll_table.resize(n)
		for i in n:
			_roll_table[i] = _stop_distance(Vector2.ZERO, Vector2(0, -1), i * ROLL_TABLE_STEP, true)
	var x := clampf(speed / ROLL_TABLE_STEP, 0.0, _roll_table.size() - 1.0)
	var i0 := mini(int(x), _roll_table.size() - 2)
	return lerpf(_roll_table[i0], _roll_table[i0 + 1], x - i0)


func _table_speed(d: float) -> float:
	_table_roll(0.0)
	var lo := 0
	var hi := _roll_table.size() - 1
	if d >= _roll_table[hi]:
		return hi * ROLL_TABLE_STEP
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if _roll_table[mid] < d:
			lo = mid
		else:
			hi = mid
	var span := _roll_table[hi] - _roll_table[lo]
	return (lo + (0.0 if span <= 0.0 else (d - _roll_table[lo]) / span)) * ROLL_TABLE_STEP


## A ball putted from a along dir at v0 on level felt, pushed by the wind
## lanes it passes through (the same sums as GolfBall, in two dimensions).
## Returns {ok, p: where it stops, speed}. With `cup` set, it ends as the
## ball passes the cup: p is then the nearest it came and speed how fast.
## With `check` >= 0 the path must be clear (relax as in segment_clear) and
## on level floor: ok is false where it touches something, falls or meets a
## slope. Without, only the sums (for finding the aim).
func _wind_roll(a: Vector2, dir: Vector2, v0: float, cup_at := Vector2.INF, check := -1) -> Dictionary:
	var p := a
	var vel := dir * v0
	var slow := 0.0
	var s := 0.0
	var h0 := floor_fast(a) if check >= 0 else 0.0
	var to_cup := cup_at != Vector2.INF
	var best := INF
	for i in 1200:
		var belt := _wind.belt_at(p)
		if not belt.is_empty():
			# Carried by a conveyor belt (the same sums as GolfBall).
			var on := WindField.carried(Vector3(vel.x, 0, vel.y), Vector3((belt.dir as Vector2).x, 0, (belt.dir as Vector2).y), belt.speed, WIND_DT)
			vel = Vector2(on.x, on.z)
		var push := _wind.accel2(p)
		vel += push * WIND_DT
		var speed := vel.length()
		if speed > 0.0 and belt.is_empty():
			var decel := BallPhysics.felt_decel(speed)
			if push.length() <= BallPhysics.SLOW_DECEL:
				decel = GolfBall.slow_decel(decel, speed)
			var left := maxf(0.0, speed - decel * WIND_DT)
			vel *= left / speed
			speed = left
		var step := vel * WIND_DT
		if to_cup:
			# Nearest approach within this step.
			var rel := cup_at - p
			var t := 0.0 if step.length_squared() < 1e-12 else clampf(rel.dot(step) / step.length_squared(), 0.0, 1.0)
			var near := p + step * t
			if near.distance_to(cup_at) < best:
				best = near.distance_to(cup_at)
			if t < 1.0 and rel.dot(vel) <= 0.0 and i > 0:
				return {"ok": true, "p": near, "speed": speed, "passed": true}
		p += step
		s += step.length()
		if check >= 0:
			if check == 2 and s < START_RELAX:
				pass
			else:
				var near_cup := to_cup and p.distance_to(cup_at) < CUP_KEEP_OUT + 0.01
				var m := START_MARGIN if check == 2 or (check == 1 and s < START_RELAX) else (PLAN_MARGIN if check == 0 else MARGIN)
				if not clear_fast(p, m, near_cup):
					return {"ok": false, "p": p, "speed": speed}
				var fh := floor_fast(p)
				if not belt.is_empty() and not is_nan(fh):
					h0 = fh   # a belt may carry it up or down a ramp
				if is_nan(fh) or absf(fh - h0) > 0.002:
					return {"ok": false, "p": p, "speed": speed}
				# A jump needs its own speed, which the wind sums know nothing of.
				if not jumpers.is_empty() and not jumper_at(p).is_empty():
					return {"ok": false, "p": p, "speed": speed}
		if speed < GolfBall.REST_SPEED:
			slow += WIND_DT
			if slow >= GolfBall.REST_TIME:
				return {"ok": true, "p": p, "speed": 0.0, "passed": false}
		else:
			slow = 0.0
	return {"ok": false, "p": p, "speed": vel.length()}


## The putt from a that ends at b through the wind: {dir: Vector2, speed},
## or {} if there is none (too far, something in the bent path, a slope on
## the way: the wind sums are for level felt only).
func wind_shot(a: Vector2, b: Vector2, to_cup: bool, relax := 0) -> Dictionary:
	var key := [a, b, to_cup, relax]
	if _wind_cache.has(key):
		return _wind_cache[key]
	var res := _wind_shot(a, b, to_cup, relax)
	_wind_cache[key] = res
	return res


func _wind_shot(a: Vector2, b: Vector2, to_cup: bool, relax: int) -> Dictionary:
	var line := b - a
	if line.length() < 0.05:
		return {}
	var cup_at := b if to_cup else Vector2.INF
	# Where the ball should stop: at b, or (for the cup) as if it rolled a
	# little past, so it arrives with some pace.
	var aim := b
	var roll := line.length() + (CUP_OVERSHOOT if to_cup else 0.0)
	var top := _table_roll(MAX_SPEED)
	for it in 7:
		if roll > top * 1.6:
			return {}
		var speed := _table_speed(roll)
		if speed >= MAX_SPEED and it > 0 and roll > top * 1.3:
			return {}
		speed = minf(speed, MAX_SPEED)
		var dir := (aim - a).normalized()
		var end := _wind_roll(a, dir, speed, cup_at)
		var across := 0.0
		var along := 0.0
		var side := Vector2(-dir.y, dir.x)
		if to_cup:
			if end.get("passed", false):
				across = ((end.p as Vector2) - b).dot(side)
				along = _table_roll(float(end.speed)) - CUP_OVERSHOOT
			else:
				# Stopped (or was carried off) before the cup.
				across = ((end.p as Vector2) - b).dot(side)
				along = ((end.p as Vector2) - b).dot(dir) - CUP_OVERSHOOT
		else:
			if not end.ok:
				along = -0.5   # still moving after the time limit: carried round; try harder
			else:
				across = ((end.p as Vector2) - b).dot(side)
				along = ((end.p as Vector2) - b).dot(dir)
		var good := absf(across) <= (WIND_CUP_TOLERANCE if to_cup else WIND_TOLERANCE) \
				and (absf(along) <= WIND_TOLERANCE * 2.0 if not to_cup else (along > -CUP_OVERSHOOT * 0.6 and along < 0.35))
		if good and (not to_cup or end.get("passed", false)):
			# The sums work: now the same putt with the path checked.
			var checked := _wind_roll(a, dir, speed, cup_at, relax)
			if not checked.ok:
				return {}
			return {"dir": dir, "speed": speed}
		aim -= side * across
		roll = maxf(0.2, roll - along)
	return {}


# --- Graph -----------------------------------------------------------------------

## Square stone posts where rails end (HoleBuilder puts them half a rail
## thickness past each rail end). Where a rail stops at an open edge the post
## sticks out into the lane, and putts between samples clipped it. Listed per
## cell they reach into.
func _collect_posts() -> void:
	var t := HoleBuilder.WALL_THICKNESS
	var half := TileCatalog.CELL / 2
	for s in layout.sockets:
		if not s.wall:
			continue
		var centre := Vector2(s.cell.x, s.cell.z) * TileCatalog.CELL
		var n := Vector2(TileCatalog.DIR_VEC[s.d])
		var tan := Vector2(-n.y, n.x)
		var mid := centre + n * (half - t / 2)
		for q in [mid + tan * (half + t / 2), mid - tan * (half + t / 2)]:
			for dx in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					var c := Vector2i(s.cell.x + dx, s.cell.z + dz)
					var cc := Vector2(c) * TileCatalog.CELL
					if absf(q.x - cc.x) < half + POST_HALF and absf(q.y - cc.y) < half + POST_HALF:
						var list: Array = _posts.get_or_add(c, [])
						if not q in list:
							list.append(q)


## Rough height of an object (m), to tell whether a putt passes under it.
static func _object_height(o: Dictionary) -> float:
	var params: Dictionary = o.get("params", {})
	match o.get("type", ""):
		"block":
			return float((params.get("size", [0.4, 0.12, 0.3]) as Array)[1])
		"low_wall":
			return float((params.get("size", [1.6, 0.08, 0.15]) as Array)[1])
		"kicker":
			return float((params.get("size", [0.8, 0.15, 0.45]) as Array)[1])
		"pillar":
			return float(params.get("height", HoleBuilder.WALL_HEIGHT + 0.05))
		"rock":
			return float(params.get("radius", 0.18))
		"sliding_wall", "piston":
			return float((params.get("size", [0.6, 0.15, 0.2]) as Array)[1])
		"hammer":
			return 1.0
		"gate":
			return MovingPart.GATE_HEIGHT + float(params.get("lift", 0.35))
		"slime", "caster", "patroller", "shield_wall", "troll_bowler", "rune_stone", "snowman", "nutcracker", "bellows_dwarf", "summoner":
			return Cutout.height_of(o.type)
		"door_slammer":
			return Door.HEIGHT
		"present", "present_lad":
			return Present.HEIGHT + Present.LID
		"curve_wall":
			return CurveWall.height_of(o)
	return 1.0


func _collect_obstacles() -> void:
	# Rails inside tiles (doorway, split lane, chicane, funnel, diagonal bank).
	for tile in hole.tiles:
		for w in TileCatalog.get_def(tile.t).get("walls", []):
			var origin := Vector2(tile.x, tile.z) * TileCatalog.CELL
			var wa: Vector2 = origin + TileCatalog.rotate_point(w[0], tile.r)
			var wb: Vector2 = origin + TileCatalog.rotate_point(w[1], tile.r)
			obstacles.append({"kind": "segment", "a": wa, "b": wb})
			for e in HoleBuilder.wall_posts(w):
				obstacles.append({"kind": "rect", "c": origin + TileCatalog.rotate_point(e, tile.r), "half": Vector2.ONE * POST_HALF, "rot": 0.0})
	for o in hole.objects:
		var params: Dictionary = o.get("params", {})
		if params.has("base") and not CurveWall.is_wall(o):
			# Placed at a free height: skip it when the ball rolls under it
			# (a ball is 4.3 cm tall) or it is sunk below the floor.
			var off0: Array = params.get("offset", [0, 0])
			var at := Vector2(o.x, o.z) * TileCatalog.CELL + TileCatalog.rotate_point(Vector2(float(off0[0]), float(off0[1])) if off0.size() >= 2 else Vector2.ZERO, o.r)
			var fl := floor_y(at)
			var base := float(params.base)
			if not is_nan(fl) and (base > fl + HoleBuilder.BALL_RADIUS * 2 + 0.01 or base + _object_height(o) < fl - 0.005):
				continue
		var off: Array = params.get("offset", [0, 0])
		var local := Vector2(float(off[0]), float(off[1])) if off.size() >= 2 else Vector2.ZERO
		var c := Vector2(o.x, o.z) * TileCatalog.CELL + TileCatalog.rotate_point(local, o.r)
		var rot := -deg_to_rad(o.r)   # Godot +Y rotation turns XZ the other way round
		match o.type:
			"pillar":
				obstacles.append({"kind": "circle", "c": c, "r": float(params.get("radius", 0.15))})
			"rail":
				var cc := c   # cell centre plus any offset
				var pa: Array = params.get("a", [-0.5, 0.0])
				var pb: Array = params.get("b", [0.5, 0.0])
				var thick := float(params.get("thickness", HoleBuilder.WALL_THICKNESS))
				obstacles.append({"kind": "segment", "a": cc + Vector2(float(pa[0]), float(pa[1])), "b": cc + Vector2(float(pb[0]), float(pb[1])), "half": thick / 2})
				# Its end posts are a little wider than the rail (thin rails have none).
				if thick >= HoleBuilder.WALL_THICKNESS:
					for e in [pa, pb]:
						obstacles.append({"kind": "rect", "c": cc + Vector2(float(e[0]), float(e[1])), "half": Vector2.ONE * POST_HALF, "rot": 0.0})
			"curve_wall":
				# One polyline (with its box, so far points skip it quickly).
				var cpts := CurveWall.samples(o, 0.1)
				if cpts.size() >= 2:
					var box := Rect2(cpts[0], Vector2.ZERO)
					for q in cpts:
						box = box.expand(q)
					# A banked wall: the bank is steep felt the planner cannot roll
					# on, so it counts as wall (both sides, to keep it simple).
					var half := CurveWall.thickness_of(o) / 2
					if CurveWall.bank_side(o) != 0:
						half += CurveWall.bank_width_of(o)
					obstacles.append({"kind": "polyline", "pts": cpts, "box": box, "half": half})
			"rock":
				obstacles.append({"kind": "circle", "c": c, "r": float(params.get("radius", 0.18)) * 1.15})
			"barrel", "urn":
				obstacles.append({"kind": "circle", "c": c, "r": float(params.get("radius", 0.15 if o.type == "barrel" else 0.1))})
			"crate", "coffin", "anvil":
				var bs: Array = params.get("size", {"crate": [0.3, 0.3, 0.3], "anvil": [0.42, 0.45, 0.36]}.get(o.type, [0.6, 0.14, 0.26]))
				obstacles.append({"kind": "rect", "c": c, "half": Vector2(float(bs[0]), float(bs[2])) / 2, "rot": rot})
			"crypt_niche":
				obstacles.append({"kind": "rect", "c": c, "half": Vector2(CryptProps.NICHE_SIZE.x, CryptProps.NICHE_SIZE.z) / 2, "rot": rot})
			"block":
				var sz: Array = params.get("size", [0.4, 0.12, 0.3])
				obstacles.append({"kind": "rect", "c": c, "half": Vector2(float(sz[0]), float(sz[2])) / 2, "rot": rot})
			"kicker":
				var ks: Array = params.get("size", [0.8, 0.15, 0.45])
				if float(ks[0]) >= JUMP_KICKER_WIDTH:
					jumpers.append({"kind": "kicker", "c": c, "half": Vector2(float(ks[0]), float(ks[2])) / 2, "rot": rot,
							"base": HoleBuilder.object_base(o), "height": float(ks[1]), "axis": TileCatalog.rotate_point(Vector2(0, -1), o.r)})
				else:
					# Narrow kickers: planned putts go round them.
					obstacles.append({"kind": "rect", "c": c, "half": Vector2(float(ks[0]) / 2, float(ks[2]) / 2 + 0.06), "rot": rot})
			"sliding_wall", "piston":
				if bool(params.get("timed", false)):
					continue   # laid to be timed (HolePlans.waves): the plan goes through, as through a gate
				# Moving parts: putts keep out of everywhere the part sweeps.
				var sz: Array = params.get("size", [0.6, 0.15, 0.2])
				var travel := float(params.get("travel", 0.6))
				var half := Vector2(float(sz[0]), float(sz[2])) / 2
				var shift := Vector2.ZERO
				if o.type == "sliding_wall":
					half.x += travel / 2
					shift = Vector2(travel / 2, 0)
				else:
					# The ram shoots out towards local -Z; its housing sits behind.
					var hz := MovingPart.piston_housing_size(params).z
					half = Vector2(half.x + 0.04, half.y + travel / 2 + hz / 2)
					shift = Vector2(0, (hz - travel) / 2)
				obstacles.append({"kind": "rect", "c": c + TileCatalog.rotate_point(shift, o.r), "half": half, "rot": rot})
			"hammer":
				# Up more than half the time: timed like a gate, only the
				# frame's posts are in the way.
				for q in ForgeProps.post_places(params):
					obstacles.append({"kind": "rect", "c": c + TileCatalog.rotate_point(q, o.r), "half": Vector2(ForgeProps.POST.x, ForgeProps.POST.z) / 2, "rot": rot})
			"gate":
				# A gate is open half the time: the plan goes through it (and
				# only its side posts block), timing is up to the player.
				var gw := float(params.get("width", 1.6))
				for sx in [-1.0, 1.0]:
					obstacles.append({"kind": "rect", "c": c + TileCatalog.rotate_point(Vector2(sx * (gw / 2 + 0.05), 0), o.r), "half": Vector2(0.05, 0.06), "rot": rot})
			"slime", "caster", "patroller", "shield_wall", "troll_bowler", "rune_stone", "snowman", "nutcracker", "bellows_dwarf", "summoner":
				# A cardboard cutout is a thin board until someone knocks it over
				# (a patroller is planned where it starts; it moves between shots).
				obstacles.append({"kind": "rect", "c": c, "half": Vector2(Cutout.body_width(o.type), Cutout.THICKNESS) / 2, "rot": rot})
			"door_slammer":
				# The frame's two jambs, the leaf standing open along local +Z,
				# and the Lad beside it. The plan may go through the doorway;
				# what the door does to the ball is up to the player.
				for sx in [-1.0, 1.0]:
					obstacles.append({"kind": "rect", "c": c + TileCatalog.rotate_point(Vector2(sx * (Door.WIDTH + Door.JAMB) / 2, 0), o.r),
							"half": Vector2.ONE * Door.JAMB / 2, "rot": rot})
				obstacles.append({"kind": "rect", "c": c + TileCatalog.rotate_point(Vector2(-Door.WIDTH / 2, Door.WIDTH / 2), o.r),
						"half": Vector2(Door.LEAF_THICK, Door.WIDTH) / 2, "rot": rot})
				obstacles.append({"kind": "rect", "c": c + TileCatalog.rotate_point(Door.LAD_AT, o.r),
						"half": Vector2(Cutout.body_width(o.type), Cutout.THICKNESS) / 2, "rot": rot})
			"present", "present_lad":
				obstacles.append({"kind": "rect", "c": c, "half": Vector2.ONE * Present.SIZE / 2, "rot": rot})
			"low_wall":
				var ws: Array = params.get("size", [1.6, 0.08, 0.15])
				jumpers.append({"kind": "wall", "c": c, "half": Vector2(float(ws[0]), float(ws[2])) / 2, "rot": rot,
						"base": HoleBuilder.object_base(o), "height": float(ws[1])})


## Stopping points over small floor: grid points 0.25 m apart that are
## flat and clear, kept greedily from the roomiest down so no two are closer
## than SQUARE_POINT_GAP (that puts them along lane centrelines).
func _square_waypoints() -> void:
	var cand := []
	var seen := {}
	for sc in _sculpt:
		for c in sc.index:
			for v in [c, c + Vector2i(1, 0), c + Vector2i(0, 1), c + Vector2i(1, 1)]:
				if seen.has(v):
					continue
				seen[v] = true
				var p := Vector2(v) * Sculpt.Q
				if tile_at(p) >= 0 and _on_tile_floor(p, tile_at(p)):
					continue   # tile floor has its own points
				if not _stop_spot(p):
					continue
				var room := clearance(p)
				if room < PLAN_MARGIN or _near_hole(p, 0.3):
					continue
				cand.append([-room, p.x, p.y])
	# Just inside a tile where small floor meets its side, in line with each
	# opening, so putts can thread from a narrow lane into the tile.
	for sk in layout.sockets:
		if not sk.get("sculpt", false):
			continue
		var centre := Vector2(sk.cell.x, sk.cell.z) * TileCatalog.CELL
		var n := Vector2(TileCatalog.DIR_VEC[sk.d])
		var axis := Vector2(1, 0) if sk.d == "n" or sk.d == "s" else Vector2(0, 1)
		var cover: Array[bool] = []
		cover.resize(Sculpt.PER_CELL)
		cover.fill(true)
		for g in sk.get("gaps", []):
			for i in range(g.x, g.y):
				cover[i] = false
		var start := -1
		for i in Sculpt.PER_CELL + 1:
			var on := i < Sculpt.PER_CELL and cover[i]
			if on and start < 0:
				start = i
			elif not on and start >= 0:
				var along := -TileCatalog.CELL / 2 + (start + i) * 0.5 * Sculpt.Q
				for inset in [0.3, 0.6]:
					var p: Vector2 = centre + n * (TileCatalog.CELL / 2 - float(inset)) + axis * along
					if _stop_spot(p) and clearance(p) >= PLAN_MARGIN and not _near_hole(p, 0.3):
						cand.append([-clearance(p) - 10.0, p.x, p.y])   # entrance points: kept first, closer spacing
				start = -1
	cand.sort()
	for item in cand:
		var p := Vector2(item[1], item[2])
		var gap := 0.2 if float(item[0]) < -9.0 else SQUARE_POINT_GAP
		var near := false
		for w in waypoints:
			if Vector2(w.x, w.z).distance_to(p) < gap:
				near = true
				break
		if near:
			continue
		waypoints.append(Vector3(p.x, floor_y(p), p.y))
		is_centre.append(true)


func _build_waypoints() -> void:
	waypoints.append(cup)
	is_centre.append(true)
	var offs := [Vector2.ZERO, Vector2(WAYPOINT_OFFSET, 0), Vector2(-WAYPOINT_OFFSET, 0), Vector2(0, WAYPOINT_OFFSET), Vector2(0, -WAYPOINT_OFFSET)]
	var cells := cell_tile.keys()
	cells.sort()
	# Cells whose middle is no place to stop (mound, dip, gap, kicker) get
	# stopping points near their edges instead.
	var edge_offs := [Vector2(0, EDGE_OFFSET), Vector2(0, -EDGE_OFFSET), Vector2(EDGE_OFFSET, 0), Vector2(-EDGE_OFFSET, 0)]
	for c in cells:
		var list: Array = offs
		if not _stop_spot(Vector2(c) * TileCatalog.CELL):
			list = offs + edge_offs
		for off in list:
			var p: Vector2 = Vector2(c) * TileCatalog.CELL + off
			if not _stop_spot(p):
				continue
			if _near_hole(p, 0.3) or not clear(p, PLAN_MARGIN):
				continue
			waypoints.append(Vector3(p.x, floor_y(p), p.y))
			is_centre.append(off == Vector2.ZERO)
	if not _sculpt.is_empty():
		_square_waypoints()
	_pipe_waypoints()


## Each usable pipe: its mouth as a target node and where a ball let out of
## it comes to rest (rolled out at a typical exit speed, stopped short of
## anything in the way) as an ordinary stopping point.
func _pipe_waypoints() -> void:
	for pp in pipes:
		var out3 := HoleBuilder.pipe_exit_point(pp)
		var start := Vector2(out3.x, out3.z)
		var dir := Vector2(pp.dir.x, pp.dir.z)
		var v := BallPhysics.pipe_exit_speed(1.0, float(pp.mouth.y) - float(pp.exit.y)) * float(pp.get("speed", 1.0))
		var d := _stop_distance(start, dir, v)
		if d < 0.0:
			continue   # it would fall or stall: no use to the plan
		var land := start
		var s := 0.0
		while s <= d:
			var q := start + dir * s
			if clearance(q) < MARGIN:
				break
			land = q
			s += 0.05
		if not clear(land, MARGIN):
			continue
		var mouth_i := waypoints.size()
		waypoints.append(pp.mouth)
		is_centre.append(false)
		waypoints.append(Vector3(land.x, floor_y(land), land.y))
		is_centre.append(false)
		_pipe_landing[mouth_i] = mouth_i + 1


## Putts that finish in a hole: the cup or a pipe mouth.
func _is_target_hole(j: int) -> bool:
	return j == 0 or _pipe_landing.has(j)


## Somewhere a ball can come to rest: floor, flat, not on a kicker or wall.
## The bottom of a dip counts too: balls settle there.
func _stop_spot(p: Vector2) -> bool:
	var t := tile_at(p)
	if t >= 0 and TileCatalog.get_def(hole.tiles[t].t).get("floor", "") == "dip":
		var centre := Vector2(hole.tiles[t].x, hole.tiles[t].z) * TileCatalog.CELL
		if p.distance_to(centre) < 0.05:
			return true
	if _wind and _wind.in_lane(p, 0.1):
		return false   # the wind would carry it on
	return not is_nan(floor_y(p)) and not _on_slope(p) and jumper_at(p).is_empty()


## Steeper than the ball can rest on, here or within 20 cm (so not the top
## of a mound or the bottom of a dip), or next to a hole in the floor.
func _on_slope(p: Vector2) -> bool:
	# On small floor look closer (lanes can be 0.5 m wide; clearance already
	# keeps spots away from its edges).
	var r := 0.2
	var t := tile_at(p)
	if not _sculpt.is_empty() and (t < 0 or not _on_tile_floor(p, t)):
		r = 0.1
	for off in [Vector2.ZERO, Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		var q: Vector2 = p + off
		var dx := floor_y(q + Vector2(0.05, 0)) - floor_y(q - Vector2(0.05, 0))
		var dz := floor_y(q + Vector2(0, 0.05)) - floor_y(q - Vector2(0, 0.05))
		if is_nan(dx) or is_nan(dz) or Vector2(dx, dz).length() > FLAT_SLOPE * 0.1:
			return true
	return false


func _build_graph() -> void:
	var n := waypoints.size()
	shots_to_cup.resize(n)
	shots_to_cup.fill(-1)
	shots_to_cup[0] = 0
	# Fewest shots to the cup, by breadth-first search backwards. Only the
	# putts into the frontier are tried, and a point stops trying once one
	# works: the same depths as building every edge first, in a fraction of
	# the shot checks (the graph was most of the generator's time). A pipe's
	# mouth costs no shot of its own: it is worth what its landing is, so it
	# joins the frontier with its landing (and nothing is putted from it).
	var mouth_of := {}
	for m in _pipe_landing:
		mouth_of[_pipe_landing[m]] = m
	var frontier := [0]
	var depth := 0
	while not frontier.is_empty():
		depth += 1
		var next := []
		for i in range(1, n):
			if shots_to_cup[i] != -1 or _pipe_landing.has(i):
				continue
			var a := Vector2(waypoints[i].x, waypoints[i].z)
			for j in frontier:
				if shot_ok(a, Vector2(waypoints[j].x, waypoints[j].z), _is_target_hole(j)):
					shots_to_cup[i] = depth
					next.append(i)
					if mouth_of.has(i):
						shots_to_cup[mouth_of[i]] = depth
						next.append(mouth_of[i])
					break
		frontier = next


## Fewest shots to hole out from a floor point (-1 if it cannot be done).
## With `relaxed`, the ball may start right against a rail.
func shots_from(p: Vector3, relaxed := false) -> int:
	var best := _best_target(p, 1 if relaxed else 0)
	return -1 if best.is_empty() else best.shots


## Perfect-play shots from the tee: par is this plus one.
func tee_shots() -> int:
	return shots_from(hole.tee)


## Candidate targets from p, best first: fewest shots left, then cell
## centres (most forgiving), then shorter putts.
func _candidates(p: Vector3) -> Array:
	var a := Vector2(p.x, p.z)
	var out := []
	for j in waypoints.size():
		var left := shots_to_cup[j]
		if left < 0:
			continue
		var d := a.distance_to(Vector2(waypoints[j].x, waypoints[j].z))
		if d < 0.15 and j != 0:
			continue
		out.append([left + 1, 0 if is_centre[j] else 1, d, j])
	out.sort()
	return out


## relax: 0 = full clearance, 1 = relaxed for the first few cm (ball resting
## against a rail), 2 = ball-width clearance all the way (getting unstuck).
## The bot tells the planner about a putt that fell in (a jump it could not
## make, say), so it tries another way from that spot instead of the same
## putt until it runs out of strokes.
var _bans: Array[Dictionary] = []

func ban(from: Vector3, target: Vector3) -> void:
	for j in waypoints.size():
		if waypoints[j].distance_to(target) < 0.01:
			_bans.append({"at": Vector2(from.x, from.z), "j": j})


func _banned(a: Vector2, j: int) -> bool:
	for b in _bans:
		if b.j == j and (b.at as Vector2).distance_to(a) < 0.2:
			return true
	return false


func _best_target(p: Vector3, relax: int, need_speed := false) -> Dictionary:
	var a := Vector2(p.x, p.z)
	for c in _candidates(p):
		var j: int = c[3]
		if not _bans.is_empty() and _banned(a, j):
			continue
		var b := Vector2(waypoints[j].x, waypoints[j].z)
		if not shot_ok(a, b, _is_target_hole(j), relax):
			continue
		if _wind and _wind.crosses(a, b):
			# Through wind: the aim is off the straight line, and so is the speed.
			var ws := wind_shot(a, b, _is_target_hole(j), relax)
			return {"j": j, "shots": c[0], "speed": ws.speed, "dir": ws.dir}
		var speed := 0.0
		if need_speed:
			speed = speed_for(a, b, CUP_OVERSHOOT if _is_target_hole(j) else 0.0)
			if speed <= 0.0:
				continue
		return {"j": j, "shots": c[0], "speed": speed}
	return {}


## The next putt from a floor point: {dir: Vector3, speed, target: Vector3,
## shots_left}. Empty if no planned shot works from there.
func next_shot(p: Vector3) -> Dictionary:
	var best := _best_target(p, 1, true)
	if best.is_empty():
		best = _best_target(p, 2, true)
	var a := Vector2(p.x, p.z)
	if best.is_empty():
		# Stuck somewhere odd (wedged by a curved rail or a rock): nudge it
		# towards the nearest stopping point it has a clear line to.
		# Prefer a point the roll model says the ball can actually roll to:
		# the relaxed line check ignores low walls, and a ball stuck in the
		# channel behind a kicker was nudged into its low wall over and over.
		var near := -1
		var near_rolls := false
		for j in range(1, waypoints.size()):
			var b := Vector2(waypoints[j].x, waypoints[j].z)
			if shots_to_cup[j] < 0 or not segment_clear(a, b, false, 2).ok:
				continue
			var rolls := _stop_distance(a, (b - a).normalized(), _flat_speed(a.distance_to(b))) >= 0.0
			var closer := near < 0 or a.distance_to(b) < a.distance_to(Vector2(waypoints[near].x, waypoints[near].z))
			if near < 0 or (rolls and not near_rolls) or (rolls == near_rolls and closer):
				near = j
				near_rolls = rolls
		if not near_rolls:
			# Nothing it can roll straight to (boxed in, say, between a kicker
			# and its low wall): a short putt that frees it, to a spot with a
			# planned shot onwards.
			var escape := _escape_shot(p)
			if not escape.is_empty():
				return escape
		if near < 0:
			return {}
		var tb := Vector2(waypoints[near].x, waypoints[near].z)
		var nd := (tb - a).normalized()
		return {"dir": Vector3(nd.x, 0, nd.y), "speed": _flat_speed(a.distance_to(tb)), "target": waypoints[near], "shots_left": shots_to_cup[near] + 1}
	var t: Vector3 = waypoints[best.j]
	var dir: Vector2 = best.get("dir", (Vector2(t.x, t.z) - a).normalized())
	return {"dir": Vector3(dir.x, 0, dir.y), "speed": best.speed, "target": t, "shots_left": best.shots}


## Speed that rolls d metres on flat felt.
func _flat_speed(d: float) -> float:
	var lo := 0.0
	var hi := MAX_SPEED
	for i in 12:
		var mid := (lo + hi) / 2
		if _stop_distance(Vector2.ZERO, Vector2(0, -1), mid, true) >= d:
			hi = mid
		else:
			lo = mid
	return hi * 1.02


## A short putt out of a spot with no planned shot: tries 36 directions at two
## lengths (0.5 and 1 m), keeps the ones the roll model and the line check
## allow, and picks the one that ends where the fewest shots remain. Empty if
## none helps.
func _escape_shot(p: Vector3) -> Dictionary:
	var a := Vector2(p.x, p.z)
	var best := {}
	for k in 72:
		var d := Vector2.from_angle(TAU * (k % 36) / 36.0)
		var speed := _flat_speed(0.5 if k < 36 else 1.0)
		var s := _stop_distance(a, d, speed)
		if s < 0.25:
			continue
		var q := a + d * s
		if not segment_clear(a, q, false, 2).ok:
			continue
		var onward := _best_target(Vector3(q.x, p.y, q.y), 2, true)
		if onward.is_empty():
			continue
		if best.is_empty() or onward.shots < best.shots_left - 1:
			best = {"dir": Vector3(d.x, 0, d.y), "speed": speed, "target": Vector3(q.x, p.y, q.y), "shots_left": onward.shots + 1}
	return best
