class_name ForestBuilder
extends MoundBuilder
## Builds one ForestPlan entry (The Longest Night's front nine): level snow
## round the green, a ridge of snow with pines on it, the trodden path on to
## the next tee with a lit lantern post every other cell, something the
## villagers left by the green and a cardboard animal or two on the slope.
## Made by MoundBuilder.build (kind "forest"), so it is one palette mesh and
## one glow mesh like any other scenery entry, plus the animal boards and a
## lid of snow over the next hole's spot.
##
## Budget (Quest 2; up to four entries show at once): TRI_BUDGET triangles an
## entry. Only MODEL_PINES of the pines are the Blender models (680 to 1,950
## triangles each), nearest the green where they are looked at; the rest of
## the ridge is three-cone pines of about 90. No real lights: lamps and the
## campfire glow and lay a pool of light on the snow.

## How high the ridge stands at its crest (m), give or take the noise.
const RIDGE := 1.3
const MODEL_PINES := 5
const TRI_BUDGET := 16000
const WARM := Color(1.0, 0.72, 0.36)
## What the villagers leave beside a green.
const LEFT := ["snowmen", "woodpile", "campfire", "decorated", "sled"]
const ANIMALS := ["reindeer_standing", "reindeer_grazing", "fox", "owl"]
## Holly Haven (plan.village >= 0, the back nine): what stands beside a green
## there, and the house of each entry in the order the holes come (the
## gingerbread house is the seventh: hole 16, Down the Chimney). Each
## [model, width, depth] with its front to the model's -Z.
const VILLAGE_LEFT := ["well", "stall", "stockings", "snowmen", "decorated", "bench"]
const HOUSES := [["yule_cottage_a", 7.6, 6.7], ["yule_cottage_b", 8.0, 7.1], ["yule_toy_workshop", 9.5, 5.2],
		["yule_cottage_b", 8.0, 7.1], ["yule_village_hall", 11.8, 6.0], ["yule_cottage_a", 7.6, 6.7],
		["yule_cottage_gingerbread", 6.8, 6.1], ["yule_cottage_b", 8.0, 7.1], ["yule_cottage_a", 7.6, 6.7]]
## Fewer pines round the houses.
const VILLAGE_PINES := 0.45

var owned := {}
var amount := {}
## [{kind, xf}]: the cardboard animals (MoundBuilder.make_node stands them up).
var boards: Array = []
## Mesh arrays of the snow over the next hole's cells ({} when there is none).
var lid := {}
var lid_own := {}
var _mid := Vector3.ZERO
var _village := -1


func grow() -> void:
	ground_y = float(plan.ground_y)
	floor_y = ground_y
	for c in ForestPlan.cells_of(plan):
		owned[c] = true
	amount = ForestPlan.raised_of(plan)
	_mid = plan.mid
	_mid.y = ground_y
	_village = int(plan.get("village", -1))
	var play := {}
	for c in plan.hole_cells:
		play[c as Vector2i] = true
		_hole3[c as Vector2i] = true
	for c in plan.next_cells:
		play[c as Vector2i] = true
	for c in plan.walk_in:
		play[c as Vector2i] = true
	for w in plan.walks:
		for c in w.cells:
			play[c as Vector2i] = true
	_flat_dist = _distance_out(play, plan.lo, plan.hi)
	tint = _snow_tint
	_snow()
	_paths()
	tint = Callable()
	_house()
	_left_behind()
	_pines()
	_animals()
	_lid()


## Height of the ground at a corner of the cell grid: corner `k` is the one
## cells k - (1, 1) .. k share. Level wherever any of the four is level, so
## every slope starts inside the ridge and entries meet without a step.
func _corner_y(k: Vector2i) -> float:
	var m := 1.0
	for o in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i.ZERO]:
		m = minf(m, float(amount.get(k + o, 0.0)))
	if m <= 0.0:
		return ground_y
	var w := Vector2(k.x - 0.5, k.y - 0.5) * 2.0
	return ground_y + m * RIDGE * (0.8 + 0.9 * (noise.get_noise_2d(w.x * 0.3, w.y * 0.3) * 0.5 + 0.5))


## Height of the snow at a point (between the corners of its cell).
func _snow_y(x: float, z: float) -> float:
	var c := Vector2i(roundi(x / 2.0), roundi(z / 2.0))
	var fx := clampf(x / 2.0 - (c.x - 0.5), 0.0, 1.0)
	var fz := clampf(z / 2.0 - (c.y - 0.5), 0.0, 1.0)
	return lerpf(lerpf(_corner_y(c), _corner_y(c + Vector2i(1, 0)), fx),
			lerpf(_corner_y(c + Vector2i(0, 1)), _corner_y(c + Vector2i(1, 1)), fx), fz)


func _snow_tint(p: Vector3, n: Vector3) -> Color:
	var k := 0.93 + noise.get_noise_2d(p.x * 0.4 + 50.0, p.z * 0.4) * 0.09
	var c := Color.WHITE.lerp(Color(0.78, 0.85, 1.0), clampf((1.0 - n.y) * 3.0, 0.0, 1.0))
	return Color(c.r * k, c.g * k, c.b * k)


func _snow() -> void:
	var flat: Array = []
	for c: Vector2i in MoundPlan._sorted(owned.keys()):
		var pts: Array = []
		for o in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
			var k: Vector2i = c + o
			pts.append(Vector3((k.x - 0.5) * 2.0, _corner_y(k), (k.y - 0.5) * 2.0))
		for tri in [[pts[0], pts[1], pts[2]], [pts[0], pts[2], pts[3]]]:
			var nn: Vector3 = ((tri[2] as Vector3) - (tri[0] as Vector3)).cross((tri[1] as Vector3) - (tri[0] as Vector3)).normalized()
			if nn.y < 0:
				nn = -nn
			face(tri, nn, "snow", 1)
		if not amount.has(c):
			flat.append(c)
	for c in plan.get("fill", []):
		var q: Vector2i = c
		var a := Vector3(q.x * 2.0, ground_y, q.y * 2.0)
		for part: Array in cut_quad([a + Vector3(-1, 0, -1), a + Vector3(1, 0, -1), a + Vector3(1, 0, 1), a + Vector3(-1, 0, 1)], plan.get("cuts", [])):
			face(part, Vector3.UP, "snow", 1)
		flat.append(q)   # and floor to step off the green onto
	_row_boxes(flat, ground_y)


## The path on to the next tee: trodden snow, a bank of snow under any part
## that stands above the ground (a cup on a raised green), lantern posts.
func _paths() -> void:
	for w in plan.walks:
		var cells: Array = w.cells
		for i in cells.size():
			var c: Vector2i = cells[i]
			var bank := _bank_of(w, i)
			var top := ground_y
			if maxf(bank.from, bank.to) > ground_y + 0.1:
				top = (float(bank.from) + float(bank.to)) / 2.0
				_bank(bank)
			var mid := Vector3(c.x * 2.0, top + 0.02, c.y * 2.0)
			if top == ground_y:
				_patch(mid, Vector3(0.55, 0, 0), Vector3(0, 0, 0.55))
			for j in ([i - 1, i + 1] if top == ground_y else []):
				if j < 0 or j >= cells.size():
					continue
				var d: Vector2i = (cells[j] as Vector2i) - c
				var f := Vector3(d.x, 0, d.y)
				_patch(mid + f * 0.775, f * 0.225 if d.x != 0 else Vector3(0.55, 0, 0), f * 0.225 if d.y != 0 else Vector3(0, 0, 0.55))
			if i % 2 == 0 and cells.size() >= 2:
				var d: Vector2i = ((cells[i + 1] as Vector2i) - c) if i + 1 < cells.size() else (c - (cells[i - 1] as Vector2i))
				var side := 1.0 if (i / 2) % 2 == 0 else -1.0
				var perp := Vector3(-d.y, 0, d.x) * side
				var p := Vector3(c.x * 2.0, top, c.y * 2.0) + perp * 0.85
				if top > ground_y:
					p.y = _bank_y(bank, Vector2(perp.x, perp.z) * 0.85) - 0.05
				# The lamp hangs on the path's side of the post.
				model(Transform3D(Basis(Vector3.UP, atan2(-perp.x, -perp.z)), p), "yule_lantern_post_lit")
				# Small: the path runs right past it, and a big glow filled the view.
				halo(p + Vector3(0, 2.0, 0) - perp * 0.3, 0.6, Color(WARM, 0.4))
				pool(Vector3(c.x * 2.0, top, c.y * 2.0) + perp * 0.3, 3.2, Color(WARM, 0.22))
				boxes.append(["wall", p + Vector3(0, 1.0, 0), Vector3(0.3, 2.0, 0.3)])


## Cell `i` of a walk as a stretch of path: {cell, into (the way it comes in),
## out (the way it goes on), from, to (its heights at those two edges)}.
static func _bank_of(w: Dictionary, i: int) -> Dictionary:
	var cells: Array = w.cells
	var c: Vector2i = cells[i]
	var last := i == cells.size() - 1
	var into: Vector2i = c - ((cells[i - 1] as Vector2i) if i > 0 else (w.enter as Vector2i))
	var on: Vector2i = ((cells[i + 1] as Vector2i) if not last else (w.exit as Vector2i)) - c
	return {"cell": c, "into": into, "on": on,
			"from": (float(w.ys[i - 1]) + float(w.ys[i])) / 2.0 if i > 0 else float(w.y0),
			"to": (float(w.ys[i]) + float(w.ys[i + 1])) / 2.0 if not last else float(w.y1)}


## Height of a bank at `o` metres from its cell's middle: an even slope from
## edge to edge, winding round the inner corner where the path turns.
func _bank_y(b: Dictionary, o: Vector2) -> float:
	var into := Vector2(b.into)
	var on := Vector2(b.on)
	var t := clampf(o.dot(into) / 2.0 + 0.5, 0.0, 1.0)
	if absf(into.dot(on)) < 0.5:
		var arm := o - (on - into)   # from the corner between the two edges
		t = clampf(atan2(maxf(arm.dot(into), 0.0), maxf(-arm.dot(on), 0.001)) / (PI / 2.0), 0.0, 1.0)
	return maxf(ground_y, lerpf(float(b.from), float(b.to), t))


## A bank of snow the path climbs (it was a stair of 1 m blocks nobody could
## walk up, to the 13th tee; 2026-12-24), trodden down the middle.
func _bank(b: Dictionary) -> void:
	const N := 8
	var mid := Vector3((b.cell as Vector2i).x * 2.0, 0, (b.cell as Vector2i).y * 2.0)
	var into := Vector2(b.into)
	var on := Vector2(b.on)
	var at := func(x: int, z: int) -> Vector3:
		var o := Vector2(x, z) * 2.0 / N - Vector2.ONE
		return mid + Vector3(o.x, _bank_y(b, o), o.y)
	for x in N:
		for z in N:
			var q: Array = [at.call(x, z), at.call(x + 1, z), at.call(x + 1, z + 1), at.call(x, z + 1)]
			var o := Vector2(x + 0.5, z + 0.5) * 2.0 / N - Vector2.ONE
			var trodden := (absf(o.dot(into.orthogonal())) < 0.5 and o.dot(into) < 0.5) or (absf(o.dot(on.orthogonal())) < 0.5 and o.dot(on) > -0.5)
			for tri: Array in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
				var nn := ((tri[2] as Vector3) - (tri[0] as Vector3)).cross((tri[1] as Vector3) - (tri[0] as Vector3)).normalized()
				face(tri, nn if nn.y > 0.0 else -nn, "snow", 2 if trodden else 1)
				floor_tris.append_array(PackedVector3Array(tri))
	# Its sides: drifts sloping out to the ground, uneven, straight down where
	# a green lies beside it.
	for d: Vector2i in ChapterLayout.DIRS4:
		if d == -(b.into as Vector2i) or d == (b.on as Vector2i):
			continue
		var side := Vector2(d)
		var along := side.orthogonal()
		var beside: Vector2i = (b.cell as Vector2i) + d
		var out := 0.0 if _hole3.has(beside) or (plan.get("next_cells", []) as Array).has(beside) else 1.0
		# Where the path turns towards this side or ends, the drift narrows
		# to nothing: it may not lie on the path or the tee.
		var goes_on := [_drift_on(b, -along, d), _drift_on(b, along, d)]
		var rows: Array = []   # top, waist and foot of the drift
		for k in N + 1:
			var o := side + along * (k * 2.0 / N - 1.0)
			var y := _bank_y(b, o)
			var p := mid + Vector3(o.x, 0, o.y)
			var up := y - ground_y
			var wide := up * (0.75 + 0.5 * noise.get_noise_2d(p.x * 1.5, p.z * 1.5)) * out
			if not goes_on[0]:
				wide *= smoothstep(0.0, 1.0, float(k) / N)
			if not goes_on[1]:
				wide *= smoothstep(0.0, 1.0, 1.0 - float(k) / N)
			var waist := 0.4 + 0.2 * noise.get_noise_2d(p.x * 1.5 + 90.0, p.z * 1.5)
			rows.append([p + Vector3(0, y, 0), p + Vector3(d.x * wide * 0.4, ground_y + up * waist, d.y * wide * 0.4), p + Vector3(d.x * wide, ground_y, d.y * wide)])
		for k in N:
			if maxf(rows[k][0].y, rows[k + 1][0].y) < ground_y + 0.02:
				continue
			for r in 2:
				for tri: Array in [[rows[k][r], rows[k + 1][r], rows[k + 1][r + 1]], [rows[k][r], rows[k + 1][r + 1], rows[k][r + 1]]]:
					_drift(tri, Vector3(d.x, 0.3, d.y))


## Whether the drift on side `d` of bank `b` carries on along the path's next
## or last cell, the one towards `along`.
func _drift_on(b: Dictionary, along: Vector2, d: Vector2i) -> bool:
	var n := (b.cell as Vector2i) + Vector2i(along)
	for w in plan.walks:
		var i: int = (w.cells as Array).find(n)
		if i >= 0:
			var o := _bank_of(w, i)
			return d != -(o.into as Vector2i) and d != (o.on as Vector2i)
	return false


## One face of a drift, its normal on the side of `towards`.
func _drift(tri: Array, towards: Vector3) -> void:
	var nn := ((tri[2] as Vector3) - (tri[0] as Vector3)).cross((tri[1] as Vector3) - (tri[0] as Vector3))
	if nn.length() < 1e-5:
		return
	nn = nn.normalized()
	face(tri, nn if nn.dot(towards) > 0.0 else -nn, "snow", 1)


## A level patch of trodden snow (a shade darker than the fresh).
func _patch(mid: Vector3, u: Vector3, v: Vector3) -> void:
	face([mid - u - v, mid + u - v, mid + u + v, mid - u + v], Vector3.UP, "snow", 2)


## Holly Haven: the entry's house on the foot of the ridge, lit windows to
## the green, a length of fence each side of it and a warm pool of light on
## the snow before its door.
func _house() -> void:
	if _village < 0:
		return
	var house: Dictionary = plan.get("house", {})
	if not house.is_empty():
		_house_at(house, HOUSES[_village % HOUSES.size()])
	# The boss's square has the hall, the workshop and two cottages round it.
	for hs: Dictionary in plan.get("houses", []):
		_house_at(hs, ForestPlan.SQUARE_HOUSES[int(hs.kind) % ForestPlan.SQUARE_HOUSES.size()])


func _house_at(house: Dictionary, kind: Array) -> void:
	var cell: Vector2i = house.cell
	var w := float(kind[1])
	var d := float(kind[2])
	var turn := int(house.turn)
	var front := Basis(Vector3.UP, turn * PI / 2.0)   # its +Z looks at the green
	var p := Vector3(cell.x * 2.0, 0, cell.y * 2.0)
	# On the lowest snow under it (the ridge behind drifts up its back wall).
	var lo := INF
	for o: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2.ZERO]:
		var q := p + front * Vector3(o.x * w * 0.5, 0, o.y * d * 0.5)
		lo = minf(lo, _snow_y(q.x, q.z))
	p.y = lo - 0.05
	model(Transform3D(front.rotated(Vector3.UP, PI), p), String(kind[0]))
	pool(p + front * Vector3(0, 0, d * 0.5 + 1.6), 5.0, Color(WARM, 0.2))
	var size := Vector3(w, 6.0, d) if turn % 2 == 0 else Vector3(d, 6.0, w)
	boxes.append(["wall", p + Vector3(0, 3.0, 0), size])
	for s in [-1.0, 1.0]:
		var fp: Vector3 = p + front * Vector3(s * (w * 0.5 + 1.75), 0, d * 0.5 - 0.6)
		fp.y = _snow_y(fp.x, fp.z) - 0.05
		model(Transform3D(front, fp), "yule_fence")
		boxes.append(["wall", fp + Vector3(0, 0.5, 0), Vector3(3.3, 1.0, 0.5) if turn % 2 == 0 else Vector3(0.5, 1.0, 3.3)])
	set_pieces += 1


## One or two things the villagers left on the plan's spots.
func _left_behind() -> void:
	var kinds: Array = (VILLAGE_LEFT if _village >= 0 else LEFT).duplicate()
	for c in plan.spots:
		var cell: Vector2i = c
		var kind: String = kinds.pop_at(rng.randi_range(0, kinds.size() - 1))
		var p := Vector3(cell.x * 2.0, ground_y, cell.y * 2.0)
		# It looks at the nearest green (this hole's or the next's).
		var to_green := _mid - p
		for g in (plan.hole_cells as Array) + (plan.next_cells as Array):
			var q := Vector3(g.x * 2.0, ground_y, g.y * 2.0) - p
			if q.length() < to_green.length():
				to_green = q
		var face_green := Basis(Vector3.UP, atan2(to_green.x, to_green.z))
		match kind:
			"snowmen":
				model(Transform3D(face_green, p), "yule_snowmen")
			"woodpile":
				model(Transform3D(Basis(Vector3.UP, rng.randi_range(0, 3) * PI / 2.0), p), "yule_woodpile")
			"well":
				model(Transform3D(face_green, p), "yule_well")
			"stall":
				# The market stall, its counter to the green, a lit lantern over it.
				model(Transform3D(face_green.rotated(Vector3.UP, PI), p), "yule_market_stall")
				halo(p + Vector3(0, 1.9, 0) + face_green * Vector3(0, 0, 0.9), 0.7, Color(WARM, 0.45))
				pool(p + face_green * Vector3(0, 0, 1.6), 3.6, Color(WARM, 0.22))
			"stockings":
				model(Transform3D(face_green.rotated(Vector3.UP, PI), p), "yule_stocking_line")
			"bench":
				model(Transform3D(face_green.rotated(Vector3.UP, PI), p), "yule_bench")
				var lp := p + face_green * Vector3(1.3, 0, 0.1)
				model(Transform3D(face_green, lp), "yule_lantern_post_lit")
				halo(lp + Vector3(0, 2.0, 0), 0.6, Color(WARM, 0.4))
				pool(p + face_green * Vector3(0.6, 0, 0.9), 3.0, Color(WARM, 0.22))
			"decorated":
				model(Transform3D(face_green, p), "yule_pine_decorated")
				pool(p, 3.0, Color(WARM, 0.14))
			"sled":
				model(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p + Vector3(0.4, 0, 0.3)), "yule_pine_small")
				model(Transform3D(face_green.rotated(Vector3.UP, 0.5), p + face_green * Vector3(-0.2, 0, 0.75)), "yule_sled")
			"campfire":
				model(Transform3D(face_green, p), "yule_campfire")
				for s in [-1.0, 1.0]:
					var b := face_green.rotated(Vector3.UP, s * 0.9)
					model(Transform3D(b.rotated(Vector3.UP, PI), p + b * Vector3(0, 0, 1.15)), "yule_bench")
				halo(p + Vector3(0, 0.45, 0), 1.3, Color(1.0, 0.55, 0.2, 0.5))
				pool(p, 4.2, Color(1.0, 0.6, 0.25, 0.3))
		boxes.append(["wall", p + Vector3(0, 0.6, 0), Vector3(1.5, 1.2, 1.5)])
		set_pieces += 1


## Pines on the ridge: the Blender models where they are looked at (the
## lowest of the slope, facing the green), cheap cones behind them, thicker
## toward the crest, until the triangle budget is spent.
func _pines() -> void:
	var cells: Array = MoundPlan._sorted(amount.keys())
	var inner: Array = cells.filter(func(c): return float(amount[c]) >= 0.2 and float(amount[c]) <= 0.8)
	inner.sort_custom(func(a, b): return _from_green(a) < _from_green(b))
	var picked: Array = []
	for c: Vector2i in inner:
		if picked.size() >= MODEL_PINES:
			break
		if picked.all(func(q): return maxi(absi(q.x - c.x), absi(q.y - c.y)) >= 3):
			picked.append(c)
	var thin := VILLAGE_PINES if _village >= 0 else 1.0
	var keep_off: Array = []   # no pine through the house
	if not (plan.get("house", {}) as Dictionary).is_empty():
		keep_off.append(plan.house.cell)
	for hs: Dictionary in plan.get("houses", []):
		keep_off.append(hs.cell)
	if _village >= 0:
		picked = picked.filter(func(c): return keep_off.all(func(q): return maxi(absi(q.x - c.x), absi(q.y - c.y)) > 3)).slice(0, 2)
	var names := ["yule_pine_small", "yule_pine_small", "yule_pine_mid", "yule_pine_mid", "yule_pine_tall"]
	for i in picked.size():
		var p := _on_snow(picked[i], 0.5)
		model(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * rng.randf_range(0.9, 1.15)), p), names[i % names.size()])
	# Fisher-Yates, so the budget (if it runs out) thins the whole ring evenly.
	for i in range(cells.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: Vector2i = cells[i]
		cells[i] = cells[j]
		cells[j] = t
	for c: Vector2i in cells:
		if tris > TRI_BUDGET:
			break
		var a := float(amount[c])
		if picked.has(c) or rng.randf() > (0.1 + 0.3 * a) * thin:
			continue
		if keep_off.any(func(q): return maxi(absi(q.x - c.x), absi(q.y - c.y)) <= 3):
			continue
		_pine(_on_snow(c, 0.7), rng.randf_range(0.9, 1.3) + a * 0.5)


## How far a ridge cell is from this entry's own green (m, to its middle).
func _from_green(c: Vector2i) -> float:
	return Vector2(c.x * 2.0 - _mid.x, c.y * 2.0 - _mid.z).length() + float(_flat_dist.get(c, 30)) * 4.0


## A point on the snow somewhere in cell `c`, sunk a little so nothing floats.
func _on_snow(c: Vector2i, spread: float) -> Vector3:
	var p := Vector3(c.x * 2.0 + rng.randf_range(-spread, spread), 0, c.y * 2.0 + rng.randf_range(-spread, spread))
	p.y = _snow_y(p.x, p.z) - 0.08
	return p


## A cheap pine: a trunk and three snow-topped cones.
func _pine(p: Vector3, s: float) -> void:
	lathe(Transform3D(Basis.IDENTITY, p), [Vector2(0.14 * s, 0.0), Vector2(0.1 * s, 1.0 * s)], "wood_dark", 5, [], false)
	var yaw := rng.randf_range(0, TAU)
	for k in 3:
		var r := (1.25 - k * 0.33) * s
		var hgt := 1.5 * s
		lathe(Transform3D(Basis(Vector3.UP, yaw + k * 0.5), p + Vector3(0, (0.7 + k * 0.95) * s, 0)),
				[Vector2(r, 0.0), Vector2(r * 0.5, hgt * 0.5), Vector2(0.0, hgt)], "pine", 6, ["pine", "snow"], k == 0)


## A cardboard animal or two on the foot of the ridge, looking at the green.
func _animals() -> void:
	var cands: Array = MoundPlan._sorted(amount.keys()).filter(func(c): return float(amount[c]) <= 0.5 and int(_flat_dist.get(c, 30)) <= 5)
	if cands.is_empty():
		return
	var kinds: Array = ANIMALS.duplicate()
	var want := 1 + (1 if rng.randf() < 0.4 else 0) - (1 if rng.randf() < 0.2 else 0)
	var stood: Array = []
	for n in want:
		var c: Vector2i = cands[rng.randi_range(0, cands.size() - 1)]
		if stood.any(func(q): return maxi(absi(q.x - c.x), absi(q.y - c.y)) < 4):
			continue
		stood.append(c)
		var kind: String = kinds.pop_at(rng.randi_range(0, kinds.size() - 1))
		var p := _on_snow(c, 0.5)
		p.y += 0.06
		if kind == "owl":
			# An owl sits on a snow-capped stump.
			lathe(Transform3D(Basis.IDENTITY, p), [Vector2(0.24, 0.0), Vector2(0.2, 0.5), Vector2(0.0, 0.58)], "wood_dark", 6, ["wood_dark", "snow"], false)
			p.y += 0.52
		var to_green := _mid - p
		boards.append({"kind": kind, "xf": Transform3D(Basis(Vector3.UP, atan2(to_green.x, to_green.z) + rng.randf_range(-0.5, 0.5)), p)})


## Snow over the next hole's cells, shown until that hole is built, and over
## this hole's own, shown once it has been played and taken away (looking
## back from the next tee there was a dark pit the shape of the last hole).
func _lid() -> void:
	lid = _snow_over(plan.next_cells, [])
	lid_own = _snow_over(plan.hole_cells, plan.get("fill", []))


func _snow_over(cells: Array, but: Array) -> Dictionary:
	var m := PaletteMesher.new(int(plan.seed))
	m.noise = noise
	m.tint = _snow_tint
	var n := 0
	for c in cells:
		var q: Vector2i = c
		if but.has(q):
			continue
		var a := Vector3(q.x * 2.0, ground_y, q.y * 2.0)
		m.face([a + Vector3(-1, 0, -1), a + Vector3(1, 0, -1), a + Vector3(1, 0, 1), a + Vector3(-1, 0, 1)], Vector3.UP, "snow", 1)
		n += 1
	return m.commit() if n > 0 else {}


## The entry from far off: flat snow over its ground and its own hole's spot,
## one quad a run of cells, no ridge, pines or props (about 100 triangles).
## ChapterStage lays it once the entry itself is taken away, so the ground
## behind the golfers never shows as a dark pit. A centimetre under the real
## snow, so a lid lying over the same spot wins.
static func far_snow(p: Dictionary) -> Dictionary:
	var b := ForestBuilder.new(int(p.seed))
	b.tint = b._snow_tint
	var y := float(p.ground_y) - 0.01
	var cells := {}
	for c in ForestPlan.cells_of(p):
		cells[c] = true
	for c in p.hole_cells:
		cells[c as Vector2i] = true
	var keys: Array = cells.keys()
	keys.sort_custom(func(a: Vector2i, c: Vector2i): return a.y < c.y or (a.y == c.y and a.x < c.x))
	var i := 0
	while i < keys.size():
		var from: Vector2i = keys[i]
		var to := from
		while i + 1 < keys.size() and (keys[i + 1] as Vector2i) == to + Vector2i(1, 0) and to.x - from.x < 5:
			i += 1
			to = keys[i]
		var x0 := from.x * 2.0 - 1.0
		var x1 := to.x * 2.0 + 1.0
		var z := from.y * 2.0
		b.face([Vector3(x0, y, z - 1), Vector3(x1, y, z - 1), Vector3(x1, y, z + 1), Vector3(x0, y, z + 1)], Vector3.UP, "snow", 1)
		i += 1
	return b.commit()


## Holly Haven seen from the forest path (holes 6 to 9: "the village's lit
## windows and the top of the great tree show through the trees"): dark
## cottages with glowing windows under snowy roofs and the great tree with its
## lights and star. Its own +Z looks at the viewer; ChapterStage puts it far
## off to the north and brings it nearer hole by hole. About 700 triangles.
## `tree` false leaves the great tree out (the boss's square has the real one).
static func village_glimpse(tree := true) -> Node3D:
	var m := PaletteMesher.new(2026)
	m.dim = 0.55
	var window := Color(1.0, 0.74, 0.34, 0.95)
	for i in 7:
		var x := (i - 3) * 7.5 + m.rng.randf_range(-1.5, 1.5)
		if absf(x) < 5.0:
			x += 6.0 * signf(x + 0.01)   # the great tree stands in the middle
		var z := m.rng.randf_range(-6.0, 4.0)
		var w := m.rng.randf_range(4.5, 6.5)
		var d := 5.0
		var hgt := m.rng.randf_range(2.6, 3.4)
		m.box(Transform3D(Basis.IDENTITY, Vector3(x, hgt / 2.0, z)), Vector3(w, hgt, d), "wood_dark", 2, ["-y", "+y"])
		for s in [-1.0, 1.0]:
			var roll := Basis(Vector3.BACK, -s * 0.7)
			m.box(Transform3D(roll, Vector3(x + s * w * 0.27, hgt + w * 0.2, z)), Vector3(w * 0.74, 0.3, d + 0.7), "snow", 1, ["-y"])
		for k in 2:
			var c := Vector3(x + (k - 0.5) * w * 0.5, hgt * 0.5, z + d / 2.0 + 0.05)
			m.glow_quad([c + Vector3(-0.7, -0.75, 0), c + Vector3(0.7, -0.75, 0), c + Vector3(0.7, 0.75, 0), c + Vector3(-0.7, 0.75, 0)], window)
	# The great tree: four tiers, lights strung round them, a star on top.
	var base := Vector3(0, 0, -1.0)
	if tree:
		m.lathe(Transform3D(Basis.IDENTITY, base), [Vector2(0.5, 0.0), Vector2(0.4, 3.0)], "wood_dark", 6, [], false)
	for k in 4 if tree else 0:
		var r := 4.6 - k * 1.0
		var y := 2.2 + k * 2.8
		m.lathe(Transform3D(Basis(Vector3.UP, k * 0.6), base + Vector3(0, y, 0)), [Vector2(r, 0.0), Vector2(r * 0.5, 2.1), Vector2(0.0, 4.2)],
				"pine", 8, ["pine", "snow"], true)
		for j in 7:
			var a := TAU * j / 7.0 + k
			var col: Color = [Color(1.0, 0.3, 0.25, 0.9), Color(1.0, 0.8, 0.35, 0.9), Color(0.4, 0.75, 1.0, 0.9)][(j + k) % 3]
			var c := base + Vector3(cos(a) * r * 0.86, y + 0.55, sin(a) * r * 0.86)
			m.halo(c, 0.9, col, 1)
	if tree:
		m.halo(base + Vector3(0, 15.4, 0), 3.4, Color(1.0, 0.86, 0.45, 0.95))
	var root := Node3D.new()
	root.name = "VillageGlimpse"
	var mi := MeshInstance3D.new()
	mi.mesh = PaletteMesher.make_mesh(m.commit())
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return root
