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
## Works on any hole built from the tile kit, hand-made or generated.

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
## Floor points (x, floor height, z). Index 0 is the cup.
var waypoints: Array[Vector3] = []
var is_centre: Array[bool] = []
## Directed shot edges: waypoint index -> [target indices].
var edges := {}
## Fewest shots from each waypoint to hole out (-1 = cannot).
var shots_to_cup := PackedInt32Array()
var flat_reach := 0.0
## Precomputed per cell (Vector2i -> GRID x GRID PackedFloat32Array):
## clearance() and floor height. Exact checks took seconds per hole.
const GRID := 40
const GRID_ERROR := 0.04
var _clear_grid := {}
var _height_grid := {}
var _ramp_cell := {}


func _init(h: HoleData) -> void:
	hole = h
	layout = HoleLayout.new(h)
	cup = h.cup
	for c in layout.cells:
		cell_tile[Vector2i(c.x, c.z)] = layout.cells[c]
	for s in layout.sockets:
		var key := Vector3i(s.cell.x, s.cell.z, TileCatalog.DIRS.find(s.d))
		if s.wall:
			sides[key] = "wall"
		elif not s.connected:
			sides[key] = "drop"
		else:
			sides[key] = "joined"
	_collect_obstacles()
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
	var t: int = cell_tile.get(c, -1)
	if t < 0:
		return NAN
	return HoleLayout.floor_height(hole.tiles[t], p)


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
	for c in cell_tile:
		var t: int = cell_tile[c]
		_ramp_cell[c] = TileCatalog.get_def(hole.tiles[t].t).get("floor", "flat") == "ramp"
		var cg := PackedFloat32Array()
		var hg := PackedFloat32Array()
		cg.resize(GRID * GRID)
		hg.resize(GRID * GRID)
		for iz in GRID:
			for ix in GRID:
				var p := Vector2(c) * TileCatalog.CELL + Vector2(-1 + (ix + 0.5) * step, -1 + (iz + 0.5) * step)
				cg[iz * GRID + ix] = clearance(p)
				hg[iz * GRID + ix] = HoleLayout.floor_height(hole.tiles[t], p)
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
	return allow_cup or p.distance_squared_to(Vector2(cup.x, cup.z)) >= CUP_KEEP_OUT * CUP_KEEP_OUT


## Can the ball's centre line pass through p with `margin` to spare?
func clear(p: Vector2, margin := MARGIN, allow_cup := false) -> bool:
	if clearance(p) < margin:
		return false
	return allow_cup or p.distance_to(Vector2(cup.x, cup.z)) >= CUP_KEEP_OUT


## How much room the ball's centre line has at p: the largest margin that
## clear() would accept there (negative inside a rail or object, -INF off the hole).
## An edge with no rail counts as OPEN_MARGIN - MARGIN nearer than it is.
func clearance(p: Vector2) -> float:
	var c := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))
	var t: int = cell_tile.get(c, -1)
	if t < 0:
		return -INF
	var room := INF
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
		var sx := -1.0 if curve.contains("w") else 1.0
		var sz := -1.0 if curve.contains("n") else 1.0
		var inner := origin + TileCatalog.rotate_point(Vector2(-sx, -sz) * half, tile.r)
		room = minf(room, TileCatalog.CELL - HoleBuilder.WALL_THICKNESS - p.distance_to(inner))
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
	for o in obstacles:
		if o.kind == "circle":
			room = minf(room, p.distance_to(o.c) - o.r)
		else:
			var q: Vector2 = (p - o.c).rotated(-o.rot)
			room = minf(room, maxf(absf(q.x) - o.half.x, absf(q.y) - o.half.y))
	return room


## Is a putt along a -> b clear? Returns {ok, slope: bool (crosses a ramp)}.
func segment_clear(a: Vector2, b: Vector2, to_cup := false, relax := 0) -> Dictionary:
	var len := a.distance_to(b)
	var n := maxi(1, ceili(len / SAMPLE))
	var slope := false
	var h0 := floor_fast(a)
	for i in n + 1:
		var s := len * i / n
		var p := a.lerp(b, float(i) / n)
		var near_cup := to_cup and s > len - CUP_KEEP_OUT - 0.01
		if relax == 2 or (relax == 1 and s < START_RELAX):
			if not clear(p, START_MARGIN, near_cup):
				return {"ok": false, "slope": slope}
		elif not clear_fast(p, PLAN_MARGIN if relax == 0 else MARGIN, near_cup):
			return {"ok": false, "slope": slope}
		slope = slope or absf(floor_fast(p) - h0) > 0.002
	return {"ok": true, "slope": slope}


# --- Roll model ------------------------------------------------------------------

## How far (horizontally) a putt at v0 from a towards dir rolls before it
## stops. -1 if it stalls on a slope (it would roll back).
func _stop_distance(a: Vector2, dir: Vector2, v0: float, flat := false) -> float:
	var s := 0.0
	var v := v0
	var last_h := 0.0 if flat else floor_y(a)
	for i in 4000:
		var g := 0.0
		if not flat:
			var p := a + dir * s
			var h0 := floor_y(p - dir * 0.01)
			var h1 := floor_y(p + dir * 0.01)
			if is_nan(h0):
				h0 = last_h
			if is_nan(h1):
				h1 = h0
			last_h = h0
			g = (h1 - h0) / 0.02
		var sin_t := g / sqrt(1.0 + g * g)
		var pull := 9.81 * 5.0 / 7.0 * sin_t   # positive = uphill
		if pull > 0.0:
			pull *= BallPhysics.RAMP_CLIMB_GRAVITY
		v -= pull * SIM_DT
		var decel := BallPhysics.ROLL_DECEL + BallPhysics.ROLL_DRAG * absf(v)
		if absf(g) < FLAT_SLOPE:
			decel = GolfBall.slow_decel(decel, absf(v))
		v = maxf(0.0, v - decel * SIM_DT)
		if v <= 0.0:
			return s if absf(g) < FLAT_SLOPE else -1.0
		s += v * SIM_DT / sqrt(1.0 + g * g)
	return s


## Putt speed (m/s) from a that stops about at b (plus `extra`), or -1 if
## no putt up to MAX_SPEED gets there, or every one that does runs far past.
## Real putts stop a few cm short of the model, so flat putts get 2% more and
## putts over a ramp SLOPE_SPARE more: right at the speed that only just
## crests a ramp the ball stalls on the top or rolls back.
func speed_for(a: Vector2, b: Vector2, extra := 0.0, flat := false) -> float:
	var dir := (b - a).normalized()
	var d := a.distance_to(b) + extra
	if _stop_distance(a, dir, MAX_SPEED, flat) < d:
		return -1.0
	var lo := 0.0
	var hi := MAX_SPEED
	for i in 11:
		var mid := (lo + hi) / 2
		if _stop_distance(a, dir, mid, flat) >= d:
			hi = mid
		else:
			lo = mid
	if _stop_distance(a, dir, hi, flat) > d + STOP_SLACK:
		return -1.0
	var drop := 0.0 if flat else floor_fast(a) - floor_fast(b)
	if absf(drop) < 0.01:
		return minf(hi * 1.02, BallPhysics.MAX_PUTT_SPEED)
	# Downhill, anything that crests runs on well past the foot of the ramp,
	# so a longer run-on into the next rail is accepted.
	var slack := DOWNHILL_SLACK if drop > 0.0 else STOP_SLACK * 1.5
	for k in [SLOPE_SPARE, 1.04]:
		var spare := minf(hi * k, BallPhysics.MAX_PUTT_SPEED)
		if _stop_distance(a, dir, spare, flat) <= d + slack:
			return spare
	return hi


## Can a putt from a stop at b? (LOS plus speed.)
func shot_ok(a: Vector2, b: Vector2, to_cup: bool, relax := 0) -> bool:
	if a.distance_to(b) > flat_reach + 3.0:
		return false
	var los := segment_clear(a, b, to_cup, relax)
	if not los.ok:
		return false
	var extra := CUP_OVERSHOOT if to_cup else 0.0
	var d := a.distance_to(b) + extra
	if not los.slope:
		return d <= flat_reach
	# Over a ramp: the hardest putt must get there, and (downhill) the
	# softest must not run far past. In between, some speed stops close to it.
	var dir := (b - a).normalized()
	if _stop_distance(a, dir, MAX_SPEED / SLOPE_SPARE) < d:
		return false
	if floor_fast(b) < floor_fast(a) - 0.01:
		return _stop_distance(a, dir, 0.3) <= d + STOP_SLACK
	return true


# --- Graph -----------------------------------------------------------------------

func _collect_obstacles() -> void:
	for o in hole.objects:
		var params: Dictionary = o.get("params", {})
		var off: Array = params.get("offset", [0, 0])
		var local := Vector2(float(off[0]), float(off[1])) if off.size() >= 2 else Vector2.ZERO
		var c := Vector2(o.x, o.z) * TileCatalog.CELL + TileCatalog.rotate_point(local, o.r)
		var rot := -deg_to_rad(o.r)   # Godot +Y rotation turns XZ the other way round
		match o.type:
			"pillar":
				obstacles.append({"kind": "circle", "c": c, "r": float(params.get("radius", 0.15))})
			"block":
				var sz: Array = params.get("size", [0.4, 0.12, 0.3])
				obstacles.append({"kind": "rect", "c": c, "half": Vector2(float(sz[0]), float(sz[2])) / 2, "rot": rot})
			"kicker":
				# Planned shots go round kickers (flying is not modelled).
				var ks: Array = params.get("size", [0.8, 0.15, 0.45])
				obstacles.append({"kind": "rect", "c": c, "half": Vector2(float(ks[0]) / 2, float(ks[2]) / 2 + 0.06), "rot": rot})


func _build_waypoints() -> void:
	waypoints.append(cup)
	is_centre.append(true)
	var offs := [Vector2.ZERO, Vector2(WAYPOINT_OFFSET, 0), Vector2(-WAYPOINT_OFFSET, 0), Vector2(0, WAYPOINT_OFFSET), Vector2(0, -WAYPOINT_OFFSET)]
	var cells := cell_tile.keys()
	cells.sort()
	for c in cells:
		for off in offs:
			var p: Vector2 = Vector2(c) * TileCatalog.CELL + off
			if is_ramp_at(p) and _on_slope(p):
				continue
			if p.distance_to(Vector2(cup.x, cup.z)) < 0.3 or not clear(p, PLAN_MARGIN):
				continue
			waypoints.append(Vector3(p.x, floor_y(p), p.y))
			is_centre.append(off == Vector2.ZERO)


func _on_slope(p: Vector2) -> bool:
	return absf(floor_y(p + Vector2(0.05, 0)) - floor_y(p - Vector2(0.05, 0))) > 0.001 \
		or absf(floor_y(p + Vector2(0, 0.05)) - floor_y(p - Vector2(0, 0.05))) > 0.001


func _build_graph() -> void:
	var n := waypoints.size()
	for i in range(1, n):
		var a := Vector2(waypoints[i].x, waypoints[i].z)
		var out := []
		for j in n:
			if j == i:
				continue
			if shot_ok(a, Vector2(waypoints[j].x, waypoints[j].z), j == 0):
				out.append(j)
		edges[i] = out
	# Fewest shots to the cup, by breadth-first search backwards.
	shots_to_cup.resize(n)
	shots_to_cup.fill(-1)
	shots_to_cup[0] = 0
	var frontier := [0]
	var depth := 0
	while not frontier.is_empty():
		depth += 1
		var next := []
		for i in range(1, n):
			if shots_to_cup[i] != -1:
				continue
			for j in edges[i]:
				if j in frontier:
					shots_to_cup[i] = depth
					next.append(i)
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
func _best_target(p: Vector3, relax: int, need_speed := false) -> Dictionary:
	var a := Vector2(p.x, p.z)
	for c in _candidates(p):
		var j: int = c[3]
		var b := Vector2(waypoints[j].x, waypoints[j].z)
		if not shot_ok(a, b, j == 0, relax):
			continue
		var speed := 0.0
		if need_speed:
			speed = speed_for(a, b, CUP_OVERSHOOT if j == 0 else 0.0)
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
	if best.is_empty():
		return {}
	var a := Vector2(p.x, p.z)
	var t: Vector3 = waypoints[best.j]
	var dir := (Vector2(t.x, t.z) - a).normalized()
	return {"dir": Vector3(dir.x, 0, dir.y), "speed": best.speed, "target": t, "shots_left": best.shots}
