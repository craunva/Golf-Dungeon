extends SceneTree
## Writes the handcrafted holes of the bonus chapter "The Longest Night"
## (holes 10-17, down through the village of Holly Haven, and 18, the boss
## on the village square) into res://holes/yule, and checks them.
##   godot --headless --fixed-fps 90 --path . -s res://tools/make_longest_night.gd
##   ... -- --only=10,14    only these holes      ... -- --bot   the physics bot plays each
## Running it again overwrites hand edits to these holes.
##
## Casey's brief for these (2026-12-21): few straight walls and floors, rounded
## ones as drawn free-hand in the builder; open sides are welcome; make good
## use of snow ("a very fun mechanic"). So every green here is free floor
## (`HoleEdit.fill_shape` with a round edge) inside curved walls, with stretches
## of the rim left open, and snow is what each hole turns on: it is the safe
## slow way beside an open rim, the brake after a jump or a slide, the thing
## the snowmen keep laying, or the track you plough once and reuse.
##
## The arc: 10 First Snow, plough the drift or run the bare open rim (par 2);
## 11 Lantern Lane, an S through deep snow lit by three lanterns (3); 12
## Snowman Row, three snowmen in hedged nooks burying a long bend (3, clear
## either); 13 The Toboggan Run, banked bends downhill into a snow bowl (3);
## 14 Nutcracker March, four nutcrackers in a round yard to be struck from
## behind off the curved rail (4, sealed); 15 The Gift Heap, a round plaza
## with an open rim, four presents and a Lad in one (3, sealed); 16 Down the
## Chimney, a roof terrace, a held door and the chimney that comes out
## behind him (3, sealed); 17 Over the Rooftops, a leap onto a snow landing
## and a last bend past a nutcracker (4, clear either).

const DIR := "res://holes/yule"
const C1 := preload("res://tools/make_chapter1.gd")
## How far inside the floor's edge a wall's middle line runs.
const WALL_IN := 0.07
const OPEN := 0
const WALL := 1
const BANK := 2
const HEDGE := 3


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: PackedStringArray = []
	var flags := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",", false)
		elif a.begins_with("--"):
			flags[a.trim_prefix("--")] = true
	var holes := make_all(only)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	for n in holes:
		var h: HoleData = holes[n]
		var rep := HoleValidator.check(h, false)
		var strict := HoleValidator.check(h, true)
		var err := h.save_json(path_of(h))
		print("%d %s: par %d, %d squares, %d objects, %d snow rows, saved %s, valid %s %s, strict notes %s %s" % [n, h.hole_name, h.par,
				h.sculpt.size(), h.objects.size(), h.snow.size(), error_string(err), rep.ok, rep.errors, strict.errors, strict.warnings])
	for n in holes:
		var h: HoleData = holes[n]
		if flags.has("bot"):
			var old := HoleBot.speed_up(8)
			var bot := HoleBot.new()
			root.add_child(bot)
			var res: Dictionary = await bot.play(h, h.par + 3)
			bot.queue_free()
			HoleBot.restore(old)
			var line := ""
			for s in res.shots:
				line += " (%.1f,%.1f)@%.1f%s" % [s.rest.x, s.rest.z, s.speed, " FELL" if s.fell else ""]
			print("  bot %d: %s in %d, par %d %s |%s" % [n, "holed" if res.ok else "FAILED", res.strokes, h.par, res.reason, line])
	quit(0)


static func path_of(h: HoleData) -> String:
	return "%s/%s.json" % [DIR, h.id.replace("-", "_")]


static func make_all(only: PackedStringArray = []) -> Dictionary:
	var makers := {10: first_snow, 11: lantern_lane, 12: snowman_row, 13: toboggan_run,
			14: nutcracker_march, 15: gift_heap, 16: down_the_chimney, 17: over_the_rooftops, 18: village_square}
	var out := {}
	for n in makers:
		if only.is_empty() or str(n) in only:
			out[n] = (makers[n] as Callable).call()
	return out


# --- Helpers ---------------------------------------------------------------------

static func _new(id: String, title: String, par: int) -> HoleEdit:
	var ed: HoleEdit = C1._new(id, title, par)
	ed.hole.theme = "yule"
	ed.hole.enclosure = "open_sky"
	ed.hole.scenery = ""
	ed.hole.author = "Claude for Casey (The Longest Night)"
	return ed


static func _obj(ed: HoleEdit, type: String, xz: Vector2, r := 0.0, params := {}, hint := NAN) -> int:
	var i := ed.place_object(type, xz, r, false, hint)
	if i < 0:
		push_error("could not place %s at %s" % [type, xz])
		return i
	for k in params:
		ed.hole.objects[i].params[k] = params[k]
	return i


## A smooth line through the given points (hole metres), a point every 10 cm.
static func _line(ctrl: Array) -> PackedVector2Array:
	return CurveWall.spline(PackedVector2Array(ctrl), false, 0.1)


## A closed smooth outline through the given points.
static func _blob(ctrl: Array) -> PackedVector2Array:
	var out := CurveWall.spline(PackedVector2Array(ctrl), true, 0.1)
	if out.size() > 2 and out[0].distance_to(out[out.size() - 1]) < 1e-4:
		out.remove_at(out.size() - 1)
	return out


## How far along a line (m) its point nearest to p lies.
static func _along(line: PackedVector2Array, p: Vector2) -> float:
	return _beside(line, p).x * (line.size() - 1) * 0.1


static func _circle(c: Vector2, r: float, n := 56, squash := Vector2.ONE) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		out.append(c + Vector2(cos(a), sin(a)) * r * squash)
	return out


## A band of floor along a line. `half` is its half width: a number, or a
## Callable taking how far along the line (0..1).
static func _ribbon(line: PackedVector2Array, half: Variant) -> PackedVector2Array:
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var n := line.size()
	for i in n:
		var t := (line[mini(i + 1, n - 1)] - line[maxi(i - 1, 0)]).normalized()
		var nrm := Vector2(-t.y, t.x)
		var w: float = float(half.call(float(i) / (n - 1))) if half is Callable else float(half)
		left.append(line[i] + nrm * w)
		right.append(line[i] - nrm * w)
	right.reverse()
	left.append_array(right)
	return left


## One outline round all the given shapes (they must touch).
static func _union(shapes: Array) -> PackedVector2Array:
	var acc: PackedVector2Array = shapes[0]
	for k in range(1, shapes.size()):
		var best := PackedVector2Array()
		for p in Geometry2D.merge_polygons(acc, shapes[k]):
			if not Geometry2D.is_polygon_clockwise(p) and p.size() > best.size():
				best = p
		acc = best
	return acc


## Free floor inside the outline, with a round edge, at height h. Returns the
## edge as it is built (a smooth line through handles taken from the
## outline), which is what rims and tests should go by. `HoleEdit.fill_shape`
## is not used: it thins a long outline's handles, and squares the thinned
## edge no longer reaches would be left whole outside it.
static func _fill(ed: HoleEdit, outline: PackedVector2Array, h := 0.0, layer := 0) -> PackedVector2Array:
	var around := 0.0
	for i in outline.size():
		around += outline[i].distance_to(outline[(i + 1) % outline.size()])
	var handles := _resample(outline, maxf(0.4, around / (CurveWall.MAX_POINTS - 6)))
	var o := {"type": CurveWall.EDGE_TYPE, "x": 0, "y": 0, "z": 0, "r": 0, "params": {"layer": layer}}
	ed._set_object_xz(o, CurveWall.middle(handles), 0)
	o.y = roundi(h / TileCatalog.STEP) if layer > 0 else 0
	o.params.points = CurveWall.relative(handles, CurveWall.centre(o))
	var edge := CurveWall.outline(o)
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in edge:
		lo = lo.min(p)
		hi = hi.max(p)
	var n := 0
	for z in range(floori(lo.y / Sculpt.Q) - 1, ceili(hi.y / Sculpt.Q) + 1):
		for x in range(floori(lo.x / Sculpt.Q) - 1, ceili(hi.x / Sculpt.Q) + 1):
			var c := Vector2i(x, z)
			if ed.square_index(c, layer) >= 0:
				continue
			var touched := false
			for piece in Geometry2D.intersect_polygons(PackedVector2Array(Sculpt.corners(c)), edge):
				touched = touched or absf(HoleEdit._area(piece)) > 4e-4
			if touched:
				ed.hole.add_square(x, z, [h, h, h, h], "", layer)
				n += 1
	ed.hole.objects.append(o)
	ed._invalidate()
	if n == 0:
		push_error("%s: nothing filled" % ed.hole.hole_name)
	return edge


## Every corner of the small floor takes the height fn(point) (metres).
static func _heights(ed: HoleEdit, fn: Callable) -> void:
	for q in ed.hole.sculpt:
		var cs := Sculpt.corners(Vector2i(q.x, q.z))
		var hh := []
		for k in 4:
			hh.append(snappedf(float(fn.call(cs[k])), 0.001))
		q.h = hh
	ed._invalidate()


static func _resample(closed_line: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := closed_line.size()
	var carry := 0.0
	for i in n:
		var a := closed_line[i]
		var b := closed_line[(i + 1) % n]
		var d := a.distance_to(b)
		var t := carry
		while t < d:
			out.append(a.lerp(b, t / d))
			t += step
		carry = t - d
	return out


## Curved walls just inside the outline wherever kind(point) says so: OPEN
## leaves the rim open, WALL a rail, BANK a banked rail, HEDGE a low one a
## snowball clears but a ball does not. One wall per unbroken stretch.
static func _rim(ed: HoleEdit, outline: PackedVector2Array, kind: Callable, hint := 0.0, bank_wall := CurveWall.DEFAULT_HEIGHT) -> void:
	var pts := _resample(outline, 0.3)
	var n := pts.size()
	var kinds: Array[int] = []
	var inner := PackedVector2Array()
	for i in n:
		var t := (pts[(i + 1) % n] - pts[posmod(i - 1, n)]).normalized()
		var nrm := Vector2(-t.y, t.x)
		if not Geometry2D.is_point_in_polygon(pts[i] + nrm * 0.15, outline):
			nrm = -nrm
		inner.append(pts[i] + nrm * WALL_IN)
		kinds.append(int(kind.call(pts[i])))
	# Start where the kind changes, so no stretch wraps round the end of the list.
	var start := 0
	for i in n:
		if kinds[i] != kinds[posmod(i - 1, n)]:
			start = i
			break
	var all_same := kinds.count(kinds[0]) == n
	var i := 0
	while i < n:
		var k0 := kinds[(start + i) % n]
		var run := PackedVector2Array()
		while i < n and kinds[(start + i) % n] == k0:
			run.append(inner[(start + i) % n])
			i += 1
		if k0 == OPEN or run.size() < 3:
			continue
		while run.size() > CurveWall.MAX_POINTS - 2:
			var thin := PackedVector2Array()
			for j in run.size():
				if j % 2 == 0 or j == run.size() - 1:
					thin.append(run[j])
			run = thin
		var w := ed.add_curve_wall(run, all_same, hint, 0.09 if k0 == HEDGE else (bank_wall if k0 == BANK else CurveWall.DEFAULT_HEIGHT))
		if k0 == BANK:
			var o: Dictionary = ed.hole.objects[w]
			o.params.bank = CurveWall.auto_bank_side(o)
			o.params.bank_height = minf(0.24, bank_wall * 0.55)
			o.params.bank_width = 0.45


## Fresh snow on every fine square of floor whose middle passes the test.
static func _snow(ed: HoleEdit, test: Callable) -> void:
	var cells: Array[Vector2i] = []
	for q in ed.hole.sculpt:
		var c := Vector2i(q.x, q.z)
		if bool(test.call(Sculpt.centre(c))):
			cells.append(c)
	if not cells.is_empty() and not ed.paint_snow(cells):
		push_error("%s: snow not laid" % ed.hole.hole_name)


static func _cup(ed: HoleEdit, xz: Vector2, hint := NAN) -> void:
	var c := Vector2i(roundi(xz.x / TileCatalog.CELL), roundi(xz.y / TileCatalog.CELL))
	var o := {"type": "cup", "x": c.x, "y": 0, "z": c.y, "r": 0, "params": {"offset": [snappedf(xz.x - c.x * TileCatalog.CELL, 0.001), snappedf(xz.y - c.y * TileCatalog.CELL, 0.001)]}}
	ed._seat_object(o, xz, hint)
	ed.hole.objects.append(o)


static func _finish(ed: HoleEdit) -> HoleData:
	var h := ed.hole
	h.refresh()
	# A chapter run walks you onto the tee from behind or from a side: one of those
	# cells has to be clear of the hole (ChapterLayout.tee_ways), so no green may
	# reach a metre behind its tee.
	var d := h.tee_direction()
	if ChapterLayout.tee_ways(ChapterLayout._cell_of(h.tee), Vector2i(roundi(d.x), roundi(d.z)), ChapterLayout.footprint(h)).is_empty():
		push_error("%s: no way onto the tee (floor behind it and on both sides)" % h.hole_name)
	return h


static func _near(p: Vector2, q: Vector2, r: float) -> bool:
	return p.distance_to(q) < r


## Where p lies beside a line: x = how far along (0..1), y = how far to the
## left of the way it runs (negative: to the right), in metres.
static func _beside(line: PackedVector2Array, p: Vector2) -> Vector2:
	var best := 0
	var bd := INF
	for i in line.size():
		var d := line[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	var n := line.size()
	var t := (line[mini(best + 1, n - 1)] - line[maxi(best - 1, 0)]).normalized()
	return Vector2(float(best) / (n - 1), (p - line[best]).dot(Vector2(t.y, -t.x)))


## Which way a line is turning at `t` (0..1): radians over the 2 m round it,
## positive for a turn to the left.
static func _turn(line: PackedVector2Array, t: float) -> float:
	var n := line.size()
	var i := clampi(roundi(t * (n - 1)), 0, n - 1)
	var a := line[clampi(i - 9, 0, n - 1)] - line[clampi(i - 11, 0, n - 1)]
	var b := line[clampi(i + 11, 0, n - 1)] - line[clampi(i + 9, 0, n - 1)]
	return -a.angle_to(b)


## The point `t` (0..1) along a line, `left` metres to the left of it.
static func _at(line: PackedVector2Array, t: float, left := 0.0) -> Vector2:
	var n := line.size()
	var i := clampi(roundi(t * (n - 1)), 0, n - 1)
	var d := (line[mini(i + 1, n - 1)] - line[maxi(i - 1, 0)]).normalized()
	return line[i] + Vector2(d.y, -d.x) * left


## Degrees to turn an object so its forward (-Z) points along dir.
static func _fwd(dir: Vector2) -> float:
	return rad_to_deg(atan2(-dir.x, -dir.y))


## Degrees to turn a cutout so it faces along dir (cutouts face +Z).
static func _face(dir: Vector2) -> float:
	return rad_to_deg(atan2(dir.x, dir.y))


## A lantern whose ring is at xz, its post `reach` metres off towards `to`.
static func _lantern(ed: HoleEdit, xz: Vector2, to: Vector2, reach := 0.95) -> void:
	var d := (to - xz).normalized()
	_obj(ed, "lantern", xz, rad_to_deg(atan2(-d.y, d.x)), {"post": snappedf(reach, 0.01)})


static func _smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


# --- 10. First Snow (par 2): the bare lane by the open rim, or the drift ----------
## A bean-shaped green. The straight way to the cup is a bare lane along the
## left rim, which has no rail, and the rim behind the cup is open too: the
## putt has to be the right weight. Everything to the right is a deep drift
## inside a rail: a putt into it cannot run off anything, but it stops in the
## snow and costs a stroke. The track it leaves is a fast lane for the next
## putt, and the next golfer.
static func first_snow() -> HoleData:
	var ed := _new("ln-10-first-snow", "First Snow", 2)
	var outline := _fill(ed, _blob([Vector2(-0.85, 0.6), Vector2(0.85, 0.6), Vector2(1.7, -1.4), Vector2(2.5, -3.6), Vector2(2.1, -5.8),
			Vector2(0.5, -7.7), Vector2(-1.3, -8.4), Vector2(-2.5, -7.4), Vector2(-2.3, -5.2), Vector2(-1.7, -2.8), Vector2(-1.15, -0.8)]))
	var tee := Vector2(0, 0)
	var cup := Vector2(-1.3, -6.9)
	var lane := PackedVector2Array([tee, cup])
	_rim(ed, outline, func(p: Vector2) -> int:
		# Open: the left rim beside the lane, and round behind the cup.
		if p.y < -1.7 and _beside(lane, p).y > 0.0:
			return OPEN
		return OPEN if p.y < -7.0 and p.x < 0.2 else WALL)
	_obj(ed, "tee_spot", tee)
	_cup(ed, cup)
	var drift := Vector2(1.1, -4.2)
	_snow(ed, func(p: Vector2) -> bool:
		return ((p - drift) / Vector2(2.1, 2.3)).length() < 1.0 and _beside(lane, p).y < -0.38)
	_obj(ed, "torch", Vector2(0.75, 0.5))
	_obj(ed, "torch", Vector2(1.9, -6.3))
	return _finish(ed)


# --- 11. Lantern Lane (par 4): an S through three drifts -------------------------
## A lane that swings left, right and left again between garden fences. On
## the outside of each bend lies a drift with a lantern in it: a ball played
## there stops in the snow by the lamp, lit and safe behind a fence. The
## inside of each bend is bare, quick, and has no fence. Two snowmen stand in
## nooks off the lane and lob at whoever dawdles.
static func lantern_lane() -> HoleData:
	var ed := _new("ln-11-lantern-lane", "Lantern Lane", 4)
	var line := _line([Vector2(0, 0.65), Vector2(0, -1.4), Vector2(-0.5, -3.1), Vector2(-2.0, -4.4), Vector2(-2.8, -6.2),
			Vector2(-2.1, -8.2), Vector2(-0.4, -9.4), Vector2(1.0, -10.8), Vector2(1.5, -12.8), Vector2(1.3, -14.2)])
	var bends := [[0.2, -1.0], [0.47, 1.0], [0.78, -1.0]]   # how far along, and which side is the outside (1 = left)
	var half := func(t: float) -> float:
		var w := 1.1
		for b in bends:
			w += 0.4 * exp(-pow((t - float(b[0])) / 0.07, 2.0))
		return w
	var nook_a := _at(line, 0.36, 2.0)
	var nook_b := _at(line, 0.66, -2.0)
	var cup := _at(line, 0.975)
	var outline := _fill(ed, _union([_ribbon(line, half), _circle(nook_a, 1.0), _circle(nook_b, 1.0), _circle(cup, 1.45)]))
	_rim(ed, outline, func(p: Vector2) -> int:
		if _near(p, nook_a, 1.3) or _near(p, nook_b, 1.3):
			return HEDGE
		var b := _beside(line, p)
		for bend in bends:
			# The inside of a bend: no fence.
			if absf(b.x - float(bend[0])) < 0.085 and b.y * float(bend[1]) < 0.0:
				return OPEN
		return WALL)
	_obj(ed, "tee_spot", Vector2(0, 0))
	_cup(ed, cup)
	var drifts: Array[Vector2] = []
	for b in bends:
		var c := _at(line, float(b[0]), 0.55 * float(b[1]))
		drifts.append(c)
		_lantern(ed, c, _at(line, float(b[0]), 3.0 * float(b[1])), 0.8)
	_snow(ed, func(p: Vector2) -> bool:
		for c in drifts:
			if _near(p, c, 1.15):
				return true
		return _near(p, cup + Vector2(0.1, -1.0), 0.8))
	_obj(ed, "snowman", nook_a, _face(_at(line, 0.3) - nook_a))
	_obj(ed, "snowman", nook_b, _face(_at(line, 0.6) - nook_b))
	_obj(ed, "torch", Vector2(-0.8, 0.5))
	_obj(ed, "torch", cup + Vector2(1.0, -0.7))
	return _finish(ed)


# --- 12. Snowman Row (par 3, clear either): three snowmen bury the fairway --------
## A long fairway bending right, bare at first. Three snowmen stand in
## hedged nooks along its outside and lob over the hedges, so the felt
## fills with fresh snow as the hole goes on. The inside of the bend has no
## rail. Hole out, or knock all three over: each nook opens to the fairway
## at its far end.
static func snowman_row() -> HoleData:
	var ed := _new("ln-12-snowman-row", "Snowman Row", 3)
	ed.hole.clear = "either"
	var line := _line([Vector2(0, 0.65), Vector2(0, -2.0), Vector2(0.5, -4.8), Vector2(1.9, -7.6), Vector2(4.0, -9.8),
			Vector2(6.6, -11.2), Vector2(9.0, -11.7)])
	var nooks: Array[Vector2] = []
	var shapes := [_ribbon(line, func(t: float) -> float: return 1.25 + 0.25 * sin(PI * t))]
	for t in [0.3, 0.55, 0.8]:
		var c := _at(line, t, 2.05)
		nooks.append(c)
		shapes.append(_circle(c, 0.95))
	var cup := Vector2(9.6, -11.8)
	shapes.append(_circle(cup, 1.6))
	var outline := _fill(ed, _union(shapes))
	_rim(ed, outline, func(p: Vector2) -> int:
		for c in nooks:
			if _near(p, c, 1.25):
				return HEDGE
		var b := _beside(line, p)
		return OPEN if b.y < 0.0 and b.x > 0.22 and b.x < 0.8 else WALL)
	# A hedge across each nook's mouth, open at the near end: a putt up the left side runs in.
	for k in nooks.size():
		var t: float = [0.3, 0.55, 0.8][k]
		ed.add_curve_wall(PackedVector2Array([_at(line, t - 0.012, 1.42), _at(line, t + 0.03, 1.38), _at(line, t + 0.075, 1.45)]), false, 0.0, 0.09)
		_obj(ed, "snowman", nooks[k] + (nooks[k] - _at(line, t)).normalized() * 0.25, _face(_at(line, t - 0.1) - nooks[k]))
	_obj(ed, "tee_spot", Vector2(0, 0))
	_cup(ed, cup)
	# A first dusting in front of each nook, and a catch behind the cup.
	_snow(ed, func(p: Vector2) -> bool:
		for k in nooks.size():
			if _near(p, _at(line, [0.3, 0.55, 0.8][k], 0.5), 0.7):
				return true
		return _near(p, cup + Vector2(1.0, 0.0), 0.8))
	_lantern(ed, _at(line, 0.43, 0.75), _at(line, 0.43, 3.0), 0.6)
	_obj(ed, "torch", Vector2(-0.9, 0.5))
	_obj(ed, "torch", cup + Vector2(0.9, -1.0))
	return _finish(ed)


# --- 13. The Toboggan Run (par 3): banked bends downhill into a snow bowl ----------
## From the top of the sledding hill the run drops through three banked
## bends: any putt off the tee slides to the bottom. The banks are on the
## outside of each bend and the inside is open, so the line through matters
## more than the speed. At the bottom a bowl of deep snow catches the ball
## beside the cup.
const RUN_GRADE := 0.22    # metres down per metre along: a ball left alone slides at about 2 m/s
static func toboggan_run() -> HoleData:
	var ed := _new("ln-13-toboggan-run", "The Toboggan Run", 3)
	var line := _line([Vector2(0, 0.7), Vector2(0, -1.3), Vector2(0.7, -3.2), Vector2(2.4, -4.3), Vector2(3.3, -6.2),
			Vector2(2.6, -8.2), Vector2(1.0, -9.4), Vector2(0.4, -10.9)])
	var bowl := Vector2(0.2, -13.0)
	var bowl_r := 2.3
	var rim_h := 0.28
	var flat := 1.6      # the run is level this far from its start (the tee)
	var run := (line.size() - 1) * 0.1
	var top := rim_h + RUN_GRADE * (run - flat)
	var outline := _fill(ed, _union([_ribbon(line, func(t: float) -> float: return 1.0 + 0.15 * sin(PI * t)), _circle(bowl, bowl_r)]))
	_heights(ed, func(p: Vector2) -> float:
		var d := p.distance_to(bowl)
		if d < bowl_r + 0.25:
			# The bowl: level in the middle, rising to its rim.
			return rim_h * _smooth((d - 1.15) / (bowl_r - 1.35))
		return clampf(top - RUN_GRADE * (_along(line, p) - flat), rim_h, top))
	_rim(ed, outline, func(p: Vector2) -> int:
		if _near(p, bowl, bowl_r + 0.3):
			return WALL
		var b := _beside(line, p)
		var turn := _turn(line, b.x)
		if absf(turn) > 0.22 and b.x > 0.12:
			# A bend: a tall banked wall round its outside, nothing on its inside.
			return BANK if b.y * turn < 0.0 else OPEN
		return WALL, top, 0.42)
	_obj(ed, "tee_spot", Vector2(0, 0), 0.0, {}, top)
	_cup(ed, bowl + Vector2(-0.35, -0.85), 0.0)
	_snow(ed, func(p: Vector2) -> bool: return _near(p, bowl, bowl_r - 0.05))
	_obj(ed, "torch", Vector2(-0.75, 0.45), 0.0, {}, top)
	_obj(ed, "torch", bowl + Vector2(1.5, -1.3))
	return _finish(ed)


# --- 14. Nutcracker March (par 6, sealed): strike four from behind ----------------
## An egg-shaped yard inside one unbroken curved rail. Four nutcrackers
## stand in a row facing the tee with the cup behind them, and only a ball
## from behind fells one. A ball sent along either side follows the rail
## round the back of the yard like a sled round a bank, and a patch of snow
## there stops it behind the row. The drift in front of them makes the
## straight way slow as well as useless.
static func nutcracker_march() -> HoleData:
	var ed := _new("ln-14-nutcracker-march", "Nutcracker March", 6)
	ed.hole.clear = "sealed"
	var mid := Vector2(0, -6.6)
	var neck := _ribbon(_line([Vector2(0, 0.65), Vector2(0, -1.0), Vector2(0, -2.6)]), 0.95)
	var outline := _fill(ed, _union([neck, _circle(mid, 1.0, 64, Vector2(3.7, 5.0))]))
	_rim(ed, outline, func(_p: Vector2) -> int: return WALL)
	_obj(ed, "tee_spot", Vector2(0, 0))
	var cup := Vector2(0, -9.9)
	_cup(ed, cup)
	for x in [-2.1, -0.7, 0.7, 2.1]:
		var at := Vector2(x, -7.5 + 0.22 * absf(x))
		_obj(ed, "nutcracker", at, _face(Vector2(-x * 0.12, 1.0)))
	# A tongue of snow in front of each (a ball that stops there is under his nose), with
	# bare lanes between them; and a pocket each side of the back, out of their sight.
	_snow(ed, func(p: Vector2) -> bool:
		for x in [-2.1, -0.7, 0.7, 2.1]:
			if ((p - Vector2(x, -6.0 + 0.22 * absf(x))) / Vector2(0.42, 1.25)).length() < 1.0:
				return true
		return ((Vector2(absf(p.x), p.y) - Vector2(2.2, -9.6)) / Vector2(1.0, 0.8)).length() < 1.0)
	_lantern(ed, Vector2(-2.6, -4.4), Vector2(-5.0, -4.4), 0.75)
	_obj(ed, "torch", Vector2(0.72, 0.5))
	_obj(ed, "torch", Vector2(0.0, -11.2))
	return _finish(ed)


# --- 15. The Gift Heap (par 3, sealed): find the Lad among the presents ------------
## A round plaza with the cup in the middle and four presents round it. A
## Lad hides in one (its lid is ajar and it wobbles). A ring of snow lies
## inside the rim, which has no rail to the east or the west: a miss rolls
## out into the snow and stops, or runs straight off the edge.
static func gift_heap() -> HoleData:
	var ed := _new("ln-15-gift-heap", "The Gift Heap", 3)
	ed.hole.clear = "sealed"
	var mid := Vector2(0.4, -7.2)
	var r := 3.5
	var line := _line([Vector2(0, 0.65), Vector2(0, -1.2), Vector2(-0.5, -2.8), Vector2(-0.2, -4.4)])
	var outline := _fill(ed, _union([_ribbon(line, 0.95), _circle(mid, r)]))
	_rim(ed, outline, func(p: Vector2) -> int:
		var v := p - mid
		return OPEN if v.length() > r - 0.4 and absf(v.y) < 1.9 else WALL)
	_obj(ed, "tee_spot", Vector2(0, 0))
	_cup(ed, mid)
	var spots := [Vector2(-1.35, 0.5), Vector2(-0.3, -1.45), Vector2(1.4, -0.45), Vector2(0.55, 1.35)]
	for k in spots.size():
		_obj(ed, "present_lad" if k == 0 else "present", mid + spots[k], [20, 70, -15, 40][k])
	var entry := (Vector2(-0.2, -4.4) - mid).normalized()
	_snow(ed, func(p: Vector2) -> bool:
		var d := p.distance_to(mid)
		return d > 2.35 and d < r + 0.2 and (p - mid).normalized().dot(entry) < 0.74)
	_lantern(ed, mid + Vector2(0.0, -2.75), mid + Vector2(0.0, -5.0), 0.6)
	_obj(ed, "torch", Vector2(0.72, 0.5))
	_obj(ed, "torch", mid + Vector2(-2.2, -2.4))
	return _finish(ed)


# --- 16. Down the Chimney (par 4, sealed): the door is held, the chimney is not ----
## The tee is on a snowy roof. A slide curls down off it to the cottage
## door, the obvious way in, and a Door-Slammer inside holds it shut. Putt
## into the chimney on the roof instead and the ball rolls out of the
## fireplace behind him. From the yard the cellar hatch (a second pipe)
## also gets in, at the far end of the room in the snow. The roof has no
## rail on the chimney's side.
static func down_the_chimney() -> HoleData:
	var ed := _new("ln-16-down-the-chimney", "Down the Chimney", 4)
	ed.hole.clear = "sealed"
	var roof_h := 1.5
	var roof := Vector2(0, -1.55)
	var slide := _line([Vector2(1.2, -1.6), Vector2(3.2, -2.4), Vector2(4.5, -4.6), Vector2(4.0, -7.2), Vector2(2.2, -8.6), Vector2(0.4, -8.9)])
	var yard := Vector2(0, -8.9)
	var room := Vector2(0, -13.2)
	var neck := _ribbon(PackedVector2Array([Vector2(0, -9.6), Vector2(0, -10.4), Vector2(0, -11.4)]), 1.0)
	var outline := _fill(ed, _union([_circle(roof, 1.0, 56, Vector2(2.3, 2.4)), _ribbon(slide, 0.85), _circle(yard, 1.7), neck,
			_circle(room, 1.0, 56, Vector2(2.7, 2.3))]))
	_heights(ed, func(p: Vector2) -> float:
		if ((p - roof) / Vector2(2.45, 2.55)).length() < 1.0:
			return roof_h
		if p.y < -8.0 and p.x < 2.0:
			return 0.0
		var b := _beside(slide, p)
		return roof_h * (1.0 - _smooth((b.x - 0.08) / 0.8)))
	_rim(ed, outline, func(p: Vector2) -> int:
		var v := (p - roof) / Vector2(2.3, 2.4)
		if v.length() < 1.15 and p.x < -0.3 and p.y < roof.y + 0.7:
			return OPEN    # the roof's edge by the chimney
		if _near(p, yard, 2.0) and p.x < -0.9:
			return HEDGE
		return WALL, roof_h)
	_obj(ed, "tee_spot", Vector2(0.3, 0.0), 0.0, {}, roof_h)
	# The wall across the neck with his door in it; the leaf and the Lad are inside.
	var door := Vector2(0, -10.5)
	var frame := Door.WIDTH / 2 + Door.JAMB
	for side in [-1.0, 1.0]:
		var w := 0.95 - frame
		_obj(ed, "block", door + Vector2(side * (frame + w / 2), 0), 0.0, {"size": [w, 0.5, 0.2]})
	_obj(ed, "door_slammer", door, 180.0)
	var chimney := _obj(ed, "pipe", roof + Vector2(-1.0, -1.2), 0.0, {}, roof_h)
	# He stands in the corner behind the open leaf, which shields him from the middle of the
	# room: the fireplace is straight behind him.
	var lad := door + Vector2(-Door.LAD_AT.x, -Door.LAD_AT.y)   # the door is turned half round
	var hearth := lad + Vector2(0.0, -1.9)
	var why := ed.set_pipe_exit(chimney, hearth, 180)
	if why != "":
		push_error("chimney exit: " + why)
	ed.hole.objects[chimney].params.speed = 1.2
	var hatch := _obj(ed, "pipe", yard + Vector2(-1.05, 0.1))
	why = ed.set_pipe_exit(hatch, room + Vector2(-1.7, -0.5), roundi(_fwd(Vector2(1.0, -0.15))))
	if why != "":
		push_error("hatch exit: " + why)
	_cup(ed, room + Vector2(-1.2, 0.6), 0.0)
	# Snow: the chimney's side of the roof (a putt at it slows to a crawl, and stops short of
	# the open edge), and the room's far end.
	_snow(ed, func(p: Vector2) -> bool:
		var on_roof := ((p - roof) / Vector2(2.3, 2.4)).length() < 1.0 and p.x < 0.35 * (p.y - roof.y) - 0.2 and p.y < roof.y + 0.4
		var in_room := ((p - room) / Vector2(2.7, 2.3)).length() < 1.0 and p.y < room.y - 0.9
		return on_roof or in_room)
	_lantern(ed, room + Vector2(1.5, -0.7), room + Vector2(3.5, -1.2), 0.9)
	_obj(ed, "torch", roof + Vector2(1.3, 1.6), 0.0, {}, roof_h)
	_obj(ed, "torch", yard + Vector2(1.2, 0.9))
	return _finish(ed)


# --- 17. Over the Rooftops (par 4, clear either): the leap and the snow landing ----
## From one roof a kicker throws a firm putt over the gap to the next roof,
## where deep snow stops it by a lantern. A narrow ridge with no rails goes
## round the gap for anyone who would sooner not jump. Off the second roof
## a ramp curls down past a nutcracker facing up it, and two snowmen cover
## the green below.
static func over_the_rooftops() -> HoleData:
	var ed := _new("ln-17-over-the-rooftops", "Over the Rooftops", 4)
	ed.hole.clear = "either"
	var a_h := 1.3
	var b_h := 1.0
	var roof_a := Vector2(0, -0.85)
	var roof_b := Vector2(0, -6.2)
	var ridge := _line([Vector2(1.3, -1.2), Vector2(2.8, -1.9), Vector2(3.5, -3.6), Vector2(3.0, -5.2), Vector2(1.8, -5.8)])
	var ramp := _line([Vector2(-1.4, -7.8), Vector2(-3.2, -9.4), Vector2(-3.7, -11.8), Vector2(-2.4, -14.0), Vector2(-0.2, -14.8), Vector2(1.4, -14.9)])
	var green := Vector2(2.0, -14.9)
	var outline := _fill(ed, _union([_circle(roof_a, 1.0, 56, Vector2(1.9, 1.6)), _ribbon(ridge, 0.5), _circle(roof_b, 1.0, 56, Vector2(2.7, 2.9)),
			_ribbon(ramp, 0.9), _circle(green, 1.9)]))
	_heights(ed, func(p: Vector2) -> float:
		if ((p - roof_a) / Vector2(2.05, 1.75)).length() < 1.0:
			return a_h
		if ((p - roof_b) / Vector2(2.85, 3.05)).length() < 1.0:
			return b_h
		if p.y > -6.0:
			# The ridge: level until its last stretch, which runs straight down onto the second roof.
			return lerpf(a_h, b_h, _smooth((_beside(ridge, p).x - 0.72) / 0.22))
		if _near(p, green, 2.1) and p.x > 0.6:
			return 0.0
		return b_h * (1.0 - _smooth((_beside(ramp, p).x - 0.1) / 0.75)))
	_rim(ed, outline, func(p: Vector2) -> int:
		if ((p - roof_a) / Vector2(1.9, 1.6)).length() < 1.2:
			# Roof A: open at the lip (the kicker), railed elsewhere.
			return OPEN if p.y < roof_a.y - 1.2 and absf(p.x) < 0.9 else WALL
		if p.y > -5.6 and p.x > 1.2:
			return OPEN     # the ridge
		if ((p - roof_b) / Vector2(2.7, 2.9)).length() < 1.15:
			# Roof B: open towards the gap, so a short jump is not walled out.
			return OPEN if p.y > roof_b.y + 2.3 and absf(p.x) < 1.3 else WALL
		return WALL, a_h)
	_obj(ed, "tee_spot", Vector2(0, -0.45), 0.0, {}, a_h)
	# The kicker's high edge hangs just past the roof's lip, so the ball leaves from its top.
	_obj(ed, "kicker", Vector2(0, roof_a.y - 1.45), 0.0, {"size": [1.4, 0.12, 0.4]}, a_h)
	_cup(ed, green + Vector2(0.5, 0.1), 0.0)
	# The landing: most of roof B. A dusting on the green behind the cup.
	_snow(ed, func(p: Vector2) -> bool:
		var landing := ((p - roof_b) / Vector2(2.5, 2.7)).length() < 1.0 and p.y > roof_b.y - 1.3
		return landing or _near(p, green + Vector2(1.3, 0.1), 0.7))
	_lantern(ed, roof_b + Vector2(0.9, 0.3), roof_b + Vector2(3.5, 0.3), 1.3)
	_obj(ed, "nutcracker", _at(ramp, 0.72), _face(_at(ramp, 0.5) - _at(ramp, 0.72)))
	_obj(ed, "snowman", roof_b + Vector2(-1.5, -1.9), _face(Vector2(0.3, 1.0)), {}, b_h)
	_obj(ed, "snowman", green + Vector2(0.9, -1.1), _face(Vector2(-1.0, 0.3)))
	_obj(ed, "torch", roof_a + Vector2(-1.3, 0.6), 0.0, {}, a_h)
	_obj(ed, "torch", green + Vector2(1.2, 1.0))
	return _finish(ed)


# --- 18. The Village Square (no par): the Pile of Prank Presents --------------------
## The boss (PrankFight). A wide round square with the great tree behind its far
## side and the Lads' heap of presents under it. Presents come down in three
## waves; a ball that touches one pops it and what it held is on the square: a
## snowman, a nutcracker, the Door-Slammer and his door, a pit in the floor, a
## burst of snow, a lit lantern, or nothing. The cup is under one of the last
## wave's. Every extra golfer adds an enemy present to each wave.
##
## The square is one free floor with a rail round most of it; the rim is open
## beside the two drifts, where the snow brakes a ball before the edge. Three
## low curved walls stand on it to bank off, the middle one with a gap in front
## of the cup: the second wave puts the Door-Slammer's door in that gap. The
## middle lane from the tee to the gap is bare; the drifts are either side.
static func village_square() -> HoleData:
	var ed := _new("ln-18-the-village-square", "The Village Square", 0)
	ed.hole.clear = "boss"
	var apron := _ribbon(_line([Vector2(0, 0.65), Vector2(0, -1.4), Vector2(0, -3.2)]), 1.0)
	var body := _blob([Vector2(0, -2.5), Vector2(4.4, -2.8), Vector2(8.0, -4.5), Vector2(9.8, -7.8), Vector2(10.1, -11.6),
			Vector2(8.0, -15.2), Vector2(3.6, -17.2), Vector2(0, -17.7), Vector2(-3.6, -17.2), Vector2(-7.4, -15.6),
			Vector2(-9.7, -12.4), Vector2(-10.5, -7.6), Vector2(-9.0, -4.1), Vector2(-4.6, -2.7)])
	var outline := _fill(ed, _union([apron, body]))
	var heap := Vector2(0, -15.6)
	var cup := Vector2(0, -11.4)
	var drift_a := func(p: Vector2) -> bool: return ((p - Vector2(-5.6, -6.6)) / Vector2(4.3, 3.0)).length() < 1.0
	var drift_b := func(p: Vector2) -> bool: return ((p - Vector2(6.1, -12.6)) / Vector2(3.7, 3.3)).length() < 1.0
	_rim(ed, outline, func(p: Vector2) -> int:
		# Open beside the drifts: the left side by the tee, the right side by the heap.
		if p.x < -7.6 and p.y < -4.8 and p.y > -9.4:
			return OPEN
		if p.x > 6.9 and p.y < -10.6 and p.y > -15.4:
			return OPEN
		return WALL)
	_obj(ed, "tee_spot", Vector2(0, 0))
	_cup(ed, cup)
	# The heap faces the tee; the tree stands behind it, off the green, and the strings of
	# lights run from its top down to poles round the square.
	# (Poles in the pile's own frame, which is turned half round: x and z from the heap, negated.)
	var poles: Array = []
	for q: Vector2 in [Vector2(-11.9, -3.6), Vector2(-12.4, -11.2), Vector2(-7.6, -19.0), Vector2(7.8, -19.0), Vector2(12.2, -10.4), Vector2(11.6, -3.4)]:
		poles.append([snappedf(heap.x - q.x, 0.01), snappedf(heap.y - q.y, 0.01)])
	_obj(ed, PrankFight.PILE, heap, 180.0, {"tree": 5.2, "strings": poles})

	# Low walls to bank off. The middle one bows towards the tee in front of the cup, with a
	# gap the width of a door in it.
	var bow := Vector2(0, -13.6)
	var door := Vector2(0, bow.y + 5.0)
	var jamb := Door.WIDTH / 2 + Door.JAMB + 0.02
	for side in [-1.0, 1.0]:
		var arc := PackedVector2Array()
		for k in 9:
			var x: float = side * lerpf(jamb, 3.3, k / 8.0)
			arc.append(Vector2(x, bow.y + sqrt(25.0 - x * x)))
		ed.add_curve_wall(arc, false, 0.0)
	ed.add_curve_wall(_line([Vector2(-7.1, -4.9), Vector2(-5.7, -5.8), Vector2(-4.9, -7.3), Vector2(-5.0, -8.9)]), false, 0.0)
	ed.add_curve_wall(_line([Vector2(4.3, -4.5), Vector2(5.9, -5.1), Vector2(7.0, -6.5), Vector2(7.1, -8.3)]), false, 0.0)
	_obj(ed, "crate", Vector2(-2.7, -4.3), 20.0)
	_obj(ed, "crate", Vector2(8.0, -11.3), -15.0)
	_obj(ed, "crate", Vector2(-7.9, -12.2), 40.0)

	var to_tee := func(p: Vector2) -> float: return _face(-p)
	var present := func(p: Vector2, wave: int, holds: String, need := 0) -> void:
		var params := {"wave": wave, "holds": holds}
		if need > 0:
			params["min_players"] = need
		_obj(ed, PrankFight.PRESENT_TYPE, p, 0.0, params)
		if holds == PrankFight.PIT:
			# The gap in the floor its box stands over.
			var c := Vector2i(roundi(p.x / Sculpt.Q), roundi(p.y / Sculpt.Q))
			var n := roundi(PrankFight.PIT_SIZE / Sculpt.Q / 2.0)
			var cells: Array[Vector2i] = []
			for dx in range(-n, n):
				for dz in range(-n, n):
					cells.append(c + Vector2i(dx, dz))
			if not ed.erase_squares(cells, 0):
				push_error("pit at %s: no floor to open" % p)
	var enemy := func(type: String, p: Vector2, wave: int, facing: float, need := 0) -> void:
		var params := {"wave": wave}
		if need > 0:
			params["min_players"] = need
		_obj(ed, type, p, facing, params)
	var lamp := func(p: Vector2, to: Vector2, wave: int) -> void:
		_lantern(ed, p, to, 0.55)
		ed.hole.objects[-1].params["wave"] = wave

	# Wave 1 (already down when the golfers arrive): two snowmen, a pit, a snow burst, a
	# lantern and an empty one.
	enemy.call("snowman", Vector2(-3.2, -6.2), 1, to_tee.call(Vector2(-3.2, -6.2)))
	enemy.call("snowman", Vector2(5.6, -10.8), 1, to_tee.call(Vector2(5.6, -10.8)))
	present.call(Vector2(1.5, -5.5), 1, PrankFight.PIT)
	present.call(Vector2(-0.75, -7.0), 1, PrankFight.SNOW)
	lamp.call(Vector2(-7.6, -11.0), Vector2(-12.0, -11.0), 1)
	present.call(Vector2(3.2, -3.8), 1, PrankFight.EMPTY)
	enemy.call("snowman", Vector2(-8.0, -6.6), 1, to_tee.call(Vector2(-8.0, -6.6)), 2)
	enemy.call("snowman", Vector2(8.4, -6.2), 1, to_tee.call(Vector2(8.4, -6.2)), 3)
	enemy.call("snowman", Vector2(0.0, -4.6), 1, 0.0, 4)
	# Wave 2: two nutcrackers, a snowman, the Door-Slammer in the gap, two pits, a lantern
	# and an empty one.
	enemy.call("nutcracker", Vector2(-2.5, -10.6), 2, _face(Vector2(0.2, 1.0)))
	enemy.call("nutcracker", Vector2(4.4, -7.2), 2, _face(Vector2(-1.0, 0.9)))
	enemy.call("snowman", Vector2(-7.4, -13.6), 2, to_tee.call(Vector2(-7.4, -13.6)))
	enemy.call("door_slammer", door, 2, 180.0)
	present.call(Vector2(-5.5, -10.0), 2, PrankFight.PIT)
	present.call(Vector2(2.75, -10.75), 2, PrankFight.PIT)
	lamp.call(Vector2(8.0, -9.4), Vector2(12.0, -9.4), 2)
	present.call(Vector2(-1.5, -4.25), 2, PrankFight.EMPTY)
	enemy.call("nutcracker", Vector2(6.6, -13.0), 2, _face(Vector2(-0.5, 1.0)), 2)
	enemy.call("snowman", Vector2(-9.0, -9.6), 2, to_tee.call(Vector2(-9.0, -9.6)), 3)
	enemy.call("nutcracker", Vector2(-5.6, -13.4), 2, _face(Vector2(0.4, 1.0)), 4)
	# Wave 3: the cup's own present (made for the cup), a pit either side of it, a
	# nutcracker behind it and a snowman by the heap.
	present.call(cup + Vector2(-1.5, -0.5), 3, PrankFight.PIT)
	present.call(cup + Vector2(1.5, -0.75), 3, PrankFight.PIT)
	enemy.call("nutcracker", cup + Vector2(0.0, -1.25), 3, _face(Vector2(0.0, 1.0)))
	enemy.call("snowman", Vector2(4.6, -14.3), 3, to_tee.call(Vector2(4.6, -14.3)))
	enemy.call("snowman", Vector2(-4.8, -14.8), 3, to_tee.call(Vector2(-4.8, -14.8)), 2)
	enemy.call("nutcracker", Vector2(3.9, -11.8), 3, _face(Vector2(-0.6, 1.0)), 3)
	enemy.call("snowman", Vector2(-9.0, -12.2), 3, to_tee.call(Vector2(-9.0, -12.2)), 4)

	_snow(ed, func(p: Vector2) -> bool: return bool(drift_a.call(p)) or bool(drift_b.call(p)))
	_obj(ed, "torch", Vector2(0.78, 0.5))
	_obj(ed, "torch", Vector2(-0.78, 0.5))
	return _finish(ed)
