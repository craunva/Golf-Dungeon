class_name ForgeBuilder
extends ReefBuilder
## The Old Workings (chapter 5's random half): one ReefPlan entry with style
## "forge", a block of dark basalt standing out of the molten lake round its
## hole. The reef's shell of rock (shoulder, second ring, flank in ledges)
## with straighter sides, no taper, basalt columns along the rim and the
## smiths' things left on the shoulder instead of wrecks. One palette mesh,
## no collision; its foot goes on down through the lake (ForgeFar).

## How far down the rock goes (m): past the lake however a run drifts.
const DEEP := 9.0
const IN := [1.0, 0.985, 0.93, 0.955, 0.9, 0.92, 0.87, 0.86]
const DOWN := [0.0, 0.05, 0.12, 0.22, 0.3, 0.45, 0.6, 1.0]
const COLUMNS := ["forge_basalt_a", "forge_basalt_b", "forge_basalt_c"]
const LEFT := ["forge_anvil", "forge_ingots", "forge_coal", "forge_quench", "forge_rack", "forge_mould", "forge_tongs", "barrow_barrel_a", "forge_coal"]
const RUBBLE := ["forge_rubble_a", "forge_rubble_b", "forge_rubble_c"]
## Cracks in the ground a hole, and heaps of rubble one for this many cells.
const CRACKS := 7
const RUBBLE_EVERY := 5
const STONE := Color(0.56, 0.54, 0.57)
const SOOT := Color(0.4, 0.42, 0.5)
## The rock near the lake takes its colour (looks only, baked in the mesh).
const LIT := Color(0.86, 0.46, 0.31)
const LIT_FROM := 0.6     # metres under the shoulder where it starts
const LIT_FULL := 3.0


func grow() -> void:
	_top = float(plan.top)
	for c in plan.hole_cells:
		_mine[c as Vector2i] = true
	for c in plan.shoulder:
		_shoulder[c as Vector2i] = 1
	for c in plan.get("shoulder2", []):
		_shoulder[c as Vector2i] = 2
	var mid: Vector3 = plan.mid
	_axis = Vector2(mid.x, mid.z)
	_depth = DEEP
	_rock()
	_columns()
	_left()
	_rubble()
	_cracks()


func _ring(k: Vector2i, j: int) -> Vector3:
	var c := _corner(k)
	if j == 0:
		return c
	var wob := noise.get_noise_3d(k.x * 2.3, j * 4.7, k.y * 2.3)
	var wob2 := noise.get_noise_3d(k.x * 2.3 + 40.0, j * 4.7, k.y * 2.3)
	# Set in by metres, not by a share: a long hole's rock would draw in far
	# too much at its ends.
	var out := Vector2(c.x, c.z) - _axis
	var far := maxf(out.length(), 0.1)
	var s := 1.0 - minf((1.0 - float(IN[j])) * 7.0 * (1.0 + wob * 0.8), far * 0.5) / far
	var xz := _axis + out * minf(s, 0.995)
	return Vector3(xz.x, _top - _depth * float(DOWN[j]) * (1.0 + wob2 * 0.14), xz.y)


func _rock_tint(p: Vector3, _n: Vector3) -> Color:
	var k := 0.88 + noise.get_noise_3d(p.x * 0.2, p.y * 0.25, p.z * 0.2) * 0.2
	return STONE.lerp(LIT, 0.75 * smoothstep(LIT_FROM, LIT_FULL, _top - p.y)) * k


## What the reef has in moss is trodden cinders here.
func _moss_tint(p: Vector3, _n: Vector3) -> Color:
	var k := 0.86 + noise.get_noise_2d(p.x * 0.5 + 20.0, p.z * 0.5) * 0.2
	return SOOT * k


func face(pts: Array, n: Vector3, key: String, tone := 1, vary := 0.0) -> void:
	if key == "moss":
		# Every facet its own shade: broken rock, not a smooth slope.
		var m: Vector3 = pts[0] + pts[1] + pts[2]
		var h := hash(Vector3i((m * 40.0).round()))
		dim = 0.7 + (h % 100) / 100.0 * 0.3
		super(pts, n, "earth", 2 if tone == 1 else 3, vary)
		dim = 1.0
		return
	super(pts, n, key, tone, vary)


## The ground exactly at (u, v), 0 to 1 across shoulder cell c: on the facet
## itself, where `_lie` is only near it.
func _on(c: Vector2i, u: float, v: float) -> Vector3:
	var o := Vector2i(int(u >= 0.5), int(v >= 0.5))
	var fu := u * 2.0 - o.x
	var fv := v * 2.0 - o.y
	var g := [_half(c * 2 + o), _half(c * 2 + o + Vector2i(1, 0)), _half(c * 2 + o + Vector2i(1, 1)), _half(c * 2 + o + Vector2i(0, 1))]
	if (o.x + o.y) % 2 == 0:
		return g[0] + (g[1] - g[0]) * fu + (g[2] - g[1]) * fv if fu >= fv else g[0] + (g[2] - g[3]) * fu + (g[3] - g[0]) * fv
	return g[0] + (g[1] - g[0]) * fu + (g[3] - g[0]) * fv if fu + fv <= 1.0 else g[2] + (g[3] - g[2]) * (1.0 - fu) + (g[1] - g[2]) * (1.0 - fv)


## Broken stone lying about, most of it out towards the rim.
func _rubble() -> void:
	if not have_models(RUBBLE):
		return
	tint = _rock_tint
	var cells: Array = MoundPlan._sorted(_shoulder.keys())
	for i in cells.size() / RUBBLE_EVERY:
		var c: Vector2i = cells[rng.randi_range(0, cells.size() - 1)]
		var p := _on(c, rng.randf_range(0.15, 0.85), rng.randf_range(0.15, 0.85))
		model(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * rng.randf_range(0.7, 1.5)), p - Vector3(0, 0.05, 0)), RUBBLE[rng.randi_range(0, 2)], Callable(), true)
	tint = Callable()


## Cracks wandering over the shoulder: thin dark wedges lying on the facets.
func _cracks() -> void:
	var cells: Array = MoundPlan._sorted(_shoulder.keys())
	if cells.is_empty():
		return
	for i in CRACKS:
		var at := Vector2(cells[rng.randi_range(0, cells.size() - 1)]) + Vector2(rng.randf(), rng.randf())
		var way := rng.randf_range(0.0, TAU)
		var pts := PackedVector3Array()
		for k in rng.randi_range(9, 20):
			var c := Vector2i(floori(at.x), floori(at.y))
			if not _shoulder.has(c):
				break
			pts.append(_on(c, at.x - c.x, at.y - c.y) + Vector3(0, 0.022, 0))
			if k % 3 == 2:
				way += rng.randf_range(-0.9, 0.9)
			at += Vector2.from_angle(way) * 0.11
		var n := pts.size()
		if n < 5:
			continue
		var wide := rng.randf_range(0.035, 0.07)
		for k in n - 1:
			var t := pts[k + 1] - pts[k]
			var side := t.cross(Vector3.UP).normalized()
			var wa := wide * sin(PI * float(k) / (n - 1)) + 0.004
			var wb := wide * sin(PI * float(k + 1) / (n - 1)) + 0.004
			face([pts[k] - side * wa, pts[k] + side * wa, pts[k + 1] + side * wb, pts[k + 1] - side * wb], Vector3.UP, "dark", 2)


## Knots of basalt columns on the outer ring and against the flank.
func _columns() -> void:
	if not have_models(COLUMNS):
		return
	tint = _rock_tint
	var outer: Array = MoundPlan._sorted(_shoulder.keys()).filter(func(c: Vector2i) -> bool: return int(_shoulder[c]) == 2 and _off_the_tee(c))
	for i in mini(5, outer.size()):
		var c: Vector2i = outer.pop_at(rng.randi_range(0, outer.size() - 1))
		var y := minf(minf(_corner_y(c), _corner_y(c + Vector2i(1, 0))), minf(_corner_y(c + Vector2i(0, 1)), _corner_y(c + Vector2i(1, 1))))
		model(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * rng.randf_range(0.7, 1.15)), Vector3(c.x * 2.0, y, c.y * 2.0)),
				COLUMNS[rng.randi_range(0, 2)], Callable(), true)
	# Down the flank: stacks standing in the lake against the rock, never as
	# high as the green and never under an open edge.
	var drop := {}
	for c in plan.get("drop", []):
		drop[c as Vector2i] = true
	var k := rng.randi_range(0, 3)
	for c: Vector2i in MoundPlan._sorted(_mine.keys() + _shoulder.keys()):
		for d: Vector2i in DIRS:
			if _in(c + d) or drop.has(c + d):
				continue
			k += 1
			if k % 5 != 0:
				continue
			var at := Vector3(c.x * 2.0 + d.x * 1.2, _top - rng.randf_range(4.4, 5.2), c.y * 2.0 + d.y * 1.2)
			model(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * rng.randf_range(0.9, 1.25)), at), COLUMNS[2 if rng.randf() < 0.6 else 0], Callable(), true)
	tint = Callable()


## Not where it would stand between a golfer on the tee and the hole.
func _off_the_tee(c: Vector2i) -> bool:
	var tee: Vector3 = plan.tee
	return (Vector2(c) * TileCatalog.CELL).distance_to(Vector2(tee.x, tee.z)) > 9.0


## An anvil, a rack of clubs, coal, moulds: three or four things a hole,
## standing upright on the shoulder.
func _left() -> void:
	var spots: Array = MoundPlan._sorted(_shoulder.keys()).filter(func(c: Vector2i) -> bool: return int(_shoulder[c]) == 1)
	if spots.is_empty() or not have_models(LEFT):
		return
	var first := rng.randi_range(0, LEFT.size() - 1)
	for i in mini(rng.randi_range(3, 5), spots.size()):
		var c: Vector2i = spots.pop_at(rng.randi_range(0, spots.size() - 1))
		var p := _lie(c, rng.randf_range(0.4, 0.6), rng.randf_range(0.4, 0.6))
		# Turned to the green, more or less.
		var to := _axis - Vector2(p.x, p.z)
		model(Transform3D(Basis(Vector3.UP, atan2(-to.x, -to.y) + rng.randf_range(-0.6, 0.6)), p - Vector3(0, 0.04, 0)), LEFT[(first + i * 2) % LEFT.size()])
