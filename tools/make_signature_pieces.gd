extends SceneTree
## Writes each chapter's signature set pieces: free-drawn greens, sweeps and
## bridges that only that chapter's random holes use (Casey, 2026-12-24), as
## res://setpieces/signature/*.json. A hole plan asks for one by name (step
## "piece" in scripts/hole_plans.gd); the ordinary random pool leaves them out.
##   godot --headless --path . -s res://tools/make_signature_pieces.gd
##
## Every piece starts with a lane tile at cell (0, 0), entered from the south;
## one that is passed through ends with another lane tile. The free floor
## between them meets the tiles at a straight seam as wide as the lane.
##
##   Barrow         Twin Mounds, Barrow Crown (cup)
##   Ascent         Spiral Stair, Sky Bridge
##   Drowned Hall   The Swell, Scallop Shell (cup)
##   Longest Night  Toboggan Chute, Yule Star (cup)
##   Club Forge     Cog Wheel, Crucible (cup)

const LN := preload("res://tools/make_longest_night.gd")
const STEP := TileCatalog.STEP
## Half as wide as a lane, a little inside its edge: right on the line of the
## fine grid the round edge wavers across it and the stonework below breaks.
const HALF := 0.97


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(HolePlans.PIECE_DIR))
	var bad := 0
	for made in [twin_mounds(), barrow_crown(), spiral_stair(), sky_bridge(), the_swell(), scallop_shell(), toboggan_chute(), yule_star(), cog_wheel(), crucible()]:
		var sp: SetPiece = made
		var err := sp.save("%s/%s.json" % [HolePlans.PIECE_DIR, SetPiece._slug(sp.name)])
		var why := _plays(sp)
		print("%-16s %3d cells, %4d squares: %s, %s" % [sp.name, sp.cell_count(), sp.hole.sculpt.size(), error_string(err), "usable" if why == "" else why])
		bad += 0 if err == OK and why == "" else 1
	quit(1 if bad else 0)


## "" when a hole can be laid through the piece from its first lane and the
## planner gets round it, both ways round (as drawn and mirrored).
static func _plays(sp: SetPiece) -> String:
	var ends: bool = sp.hole.objects.any(func(o): return o.type == "cup")
	var step := ["piece", {"names": [sp.name]}]
	var lead := ["lead", {"n": 1}]
	var plan := {"name": sp.name, "start": int(sp.hole.tiles[0].y), "steps": [lead] if ends else [lead, step], "cup": step if ends else "lane"}
	for s in [1, 2, 3, 4]:
		var g := HoleGenerator._Walk.new(3, s, [])
		if not HolePlans.run(g, plan):
			return "It cannot be laid."
		var h := g.to_hole()
		if not HoleValidator.check(h).ok or HolePlanner.new(h).tee_shots() < 1:
			return "There is no way through it."
	return ""


# --- Helpers --------------------------------------------------------------------

static func _new(title: String) -> HoleEdit:
	var h := HoleData.new()
	h.id = "signature-" + SetPiece._slug(title)
	h.hole_name = title
	h.author = "Claude for Casey"
	return HoleEdit.new(h)


## A lane tile the walk comes in or goes out by.
static func _lane(ed: HoleEdit, cell: Vector2i, level: int, r := 0) -> void:
	ed.place_tile("straight", cell.x, level, cell.y, r)


## Lane-wide floor from a point inside a lane tile out to where the shape takes over.
static func _neck(a: Vector2, b: Vector2) -> PackedVector2Array:
	return LN._ribbon(PackedVector2Array([a, a.lerp(b, 0.5), b]), HALF)


## Fill the outline, then take the free floor off the lane tiles again, so the
## two meet at the tiles' open sides. Returns the built edge.
static func _floor(ed: HoleEdit, outline: PackedVector2Array) -> PackedVector2Array:
	var edge := LN._fill(ed, outline)
	var tiles := ed.get_layout().cells2
	for i in range(ed.hole.sculpt.size() - 1, -1, -1):
		var q: Dictionary = ed.hole.sculpt[i]
		if tiles.has(Sculpt.cell_of_fine(Vector2i(q.x, q.z))):
			ed.hole.sculpt.remove_at(i)
	ed._invalidate()
	return edge


## Rails round the edge, but none across the lane tiles. `kind` gives
## LN.WALL, LN.BANK or LN.OPEN for a point of the edge.
static func _rails(ed: HoleEdit, edge: PackedVector2Array, kind := Callable(), hint := 0.0) -> void:
	var tiles := ed.get_layout().cells2
	LN._rim(ed, edge, func(p: Vector2) -> int:
		if tiles.has(Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.y / TileCatalog.CELL))):
			return LN.OPEN
		return int(kind.call(p)) if kind.is_valid() else LN.WALL, hint)


static func _done(ed: HoleEdit) -> SetPiece:
	ed.hole.refresh()
	var sp := SetPiece.new()
	sp.name = ed.hole.hole_name
	sp.random_ok = false
	sp.theme = "neutral"
	sp.hole = ed.hole
	return sp


## A smooth dome: 1 in the middle, 0 from r on.
static func _dome(p: Vector2, c: Vector2, r: float) -> float:
	return LN._smooth(clampf(1.0 - p.distance_to(c) / r, 0.0, 1.0))


# --- The Barrow -----------------------------------------------------------------

## Two grassy grave mounds in an egg-shaped field, set so that the straight
## line crosses the shoulder of both: thread the hollow between them, or go
## over a crown.
static func twin_mounds() -> SetPiece:
	var ed := _new("Twin Mounds")
	_lane(ed, Vector2i(0, 0), 0)
	_lane(ed, Vector2i(1, -5), 0)
	var field := LN._blob([Vector2(-1.2, -1.8), Vector2(-2.5, -3.6), Vector2(-2.6, -5.6), Vector2(-1.4, -7.4), Vector2(1.0, -8.4), Vector2(3.2, -8.2),
			Vector2(4.5, -6.4), Vector2(4.5, -4.4), Vector2(3.2, -2.6), Vector2(1.2, -1.7)])
	var edge := _floor(ed, LN._union([field, _neck(Vector2(0, -0.4), Vector2(0, -3.0)), _neck(Vector2(2, -9.6), Vector2(2, -7.0))]))
	LN._heights(ed, func(p: Vector2) -> float:
		return 0.34 * _dome(p, Vector2(-0.6, -4.3), 1.6) + 0.34 * _dome(p, Vector2(2.6, -5.8), 1.6))
	_rails(ed, edge)
	return _done(ed)


## The cup on the crown of a round barrow, with a ditch-side path all the way
## round: enough pace to climb, not so much that it runs off the back.
static func barrow_crown() -> SetPiece:
	var ed := _new("Barrow Crown")
	_lane(ed, Vector2i(0, 0), 0)
	var mid := Vector2(0, -4.6)
	var edge := _floor(ed, LN._union([LN._circle(mid, 3.2), _neck(Vector2(0, -0.4), Vector2(0, -3.0))]))
	LN._heights(ed, func(p: Vector2) -> float:
		return 0.24 * LN._smooth(clampf((2.2 - p.distance_to(mid)) / 1.4, 0.0, 1.0)))
	_rails(ed, edge)
	LN._cup(ed, mid, 0.24)
	# Kerb stones round the foot of the mound, open towards the way in.
	for a in [-150.0, -98.0, -40.0, 20.0, 160.0]:
		LN._obj(ed, "pillar", mid + Vector2.from_angle(deg_to_rad(a)) * 2.55, a, {"radius": 0.13, "height": 0.55 + 0.1 * absf(sin(a))}, 0.0)
	return _done(ed)


# --- The Ascent -------------------------------------------------------------------

## Half a turn round a rock, up two height steps: a level
## landing, a slope, a landing, a slope, so a ball can rest on the way.
static func spiral_stair() -> SetPiece:
	var ed := _new("Spiral Stair")
	var mid := Vector2(4.0, -3.0)       # the rock; the path runs round its west, north and east
	_lane(ed, Vector2i(0, 0), 0)
	_lane(ed, Vector2i(4, 0), 2)
	var line := PackedVector2Array([Vector2(0, -0.4), Vector2(0, -1.7)])
	for i in 25:
		var a := lerpf(PI, TAU, i / 24.0)
		line.append(mid + Vector2(cos(a), sin(a)) * 4.0)
	line.append(Vector2(8, -1.7))
	line.append(Vector2(8, -0.4))
	var edge := _floor(ed, LN._ribbon(line, HALF))
	LN._heights(ed, func(p: Vector2) -> float:
		if p.y > -3.0:
			return 0.0 if p.x < 4.0 else 2.0 * STEP
		var t := atan2(minf(p.y - mid.y, -0.0001), p.x - mid.x)     # -PI (west) to 0 (east)
		var s := clampf((t + PI) / PI, 0.0, 1.0)
		return STEP * (LN._smooth(clampf((s - 0.08) / 0.3, 0.0, 1.0)) + LN._smooth(clampf((s - 0.62) / 0.3, 0.0, 1.0))))
	_rails(ed, edge, Callable(), NAN)
	return _done(ed)


## A long arched footbridge between two rocks, railed at its ends and bare
## over the crown.
static func sky_bridge() -> SetPiece:
	var ed := _new("Sky Bridge")
	const RISE := 0.32
	_lane(ed, Vector2i(0, 0), 0)
	_lane(ed, Vector2i(0, -6), 0)
	for z in range(-44, -4):
		for x in range(-3, 3):
			ed.hole.add_square(x, z, [0.0, 0.0, 0.0, 0.0], "", 1)
	ed._invalidate()
	LN._heights(ed, func(p: Vector2) -> float:
		return RISE * 0.5 * (1.0 - cos(TAU * clampf((-1.0 - p.y) / 10.0, 0.0, 1.0))))
	for x in [-0.72, 0.72]:
		for span in [[-1.05, -3.6], [-8.4, -10.95]]:
			ed.add_curve_wall(PackedVector2Array([Vector2(x, span[0]), Vector2(x, (span[0] + span[1]) / 2.0), Vector2(x, span[1])]), false, NAN)
	LN._obj(ed, "bridge", Vector2(0, -6), 0.0, {"length": 10.0, "width": 1.5, "arch": RISE, "base": 0.0}, 0.0)
	return _done(ed)


# --- The Drowned Hall ---------------------------------------------------------------

## The sea floor drawn up into three long swells that run across the way at a
## slant, so each one pushes the ball a little to the side as it goes over.
static func the_swell() -> SetPiece:
	var ed := _new("The Swell")
	_lane(ed, Vector2i(0, 0), 0)
	_lane(ed, Vector2i(0, -6), 0)
	var field := LN._blob([Vector2(-1.3, -1.9), Vector2(-2.5, -3.3), Vector2(-2.4, -5.0), Vector2(-1.9, -6.6), Vector2(-2.2, -8.2), Vector2(-1.4, -9.8),
			Vector2(0.0, -10.2), Vector2(1.4, -9.8), Vector2(2.5, -8.6), Vector2(2.4, -7.0), Vector2(1.9, -5.4), Vector2(2.2, -3.8), Vector2(1.4, -2.2), Vector2(0.0, -1.7)])
	var edge := _floor(ed, LN._union([field, _neck(Vector2(0, -0.4), Vector2(0, -3.0)), _neck(Vector2(0, -11.6), Vector2(0, -9.0))]))
	LN._heights(ed, func(p: Vector2) -> float:
		var along := -p.y + p.x * 0.35
		var fade := LN._smooth(clampf((-p.y - 1.4) / 1.2, 0.0, 1.0)) * LN._smooth(clampf((p.y + 10.6) / 1.2, 0.0, 1.0))
		# Level in the troughs, wide enough for a ball to lie in.
		var wave := pow(sin(PI * clampf((along - 2.0) / 8.0, 0.0, 1.0) * 3.0), 2)
		return 0.2 * fade * LN._smooth(clampf((wave - 0.3) / 0.7, 0.0, 1.0)))
	_rails(ed, edge)
	return _done(ed)


## A scallop shell, entered at its hinge: ribs fan out over the floor, and a
## ball that starts down a groove stays in it. The cup lies up one groove.
static func scallop_shell() -> SetPiece:
	var ed := _new("Scallop Shell")
	_lane(ed, Vector2i(0, 0), 0)
	var hinge := Vector2(0, -0.6)
	var pts := []
	for i in 41:
		var a := lerpf(-1.0, 1.0, i / 40.0)
		var r := 6.6 + 0.28 * absf(cos(a * PI * 2.5)) - 0.9 * a * a
		pts.append(hinge + Vector2(sin(a * 0.86), -cos(a * 0.86)) * r)
	var fan := PackedVector2Array([Vector2(1.0, -1.6), Vector2(-1.0, -1.6)])
	for q in pts:
		fan.append(q)
	var edge := _floor(ed, LN._union([fan, _neck(Vector2(0, -0.4), Vector2(0, -2.6))]))
	LN._heights(ed, func(p: Vector2) -> float:
		var v := p - hinge
		var a := atan2(v.x, -v.y) / 0.86
		var out := LN._smooth(clampf((v.length() - 1.8) / 1.6, 0.0, 1.0)) * LN._smooth(clampf((6.4 - v.length()) / 0.9, 0.0, 1.0))
		return 0.11 * out * (1.0 - pow(cos(a * PI * 2.5), 2)))
	_rails(ed, edge)
	LN._cup(ed, hinge + Vector2(sin(0.344), -cos(0.344)) * 5.3, 0.0)
	return _done(ed)


# --- The Longest Night ----------------------------------------------------------------

## A sledge track that drops one step through an S, its sides swept up like a
## gutter: the snow bank steers a ball that is left to run.
static func toboggan_chute() -> SetPiece:
	var ed := _new("Toboggan Chute")
	_lane(ed, Vector2i(0, 0), 1)
	_lane(ed, Vector2i(2, -7), 0)
	var line := LN._line([Vector2(0, -0.4), Vector2(0, -1.6), Vector2(-0.6, -3.4), Vector2(-0.2, -5.2), Vector2(1.8, -6.6), Vector2(4.0, -8.0), Vector2(4.6, -9.8),
			Vector2(4.0, -11.6), Vector2(4.0, -12.4), Vector2(4.0, -13.6)])
	var edge := _floor(ed, LN._ribbon(line, func(t: float) -> float: return HALF + 0.35 * sin(PI * clampf((t - 0.1) / 0.8, 0.0, 1.0))))
	LN._heights(ed, func(p: Vector2) -> float:
		var best := INF
		var at := 0.0
		for i in line.size():
			var d := p.distance_to(line[i])
			if d < best:
				best = d
				at = float(i) / (line.size() - 1)
		var run := clampf((at - 0.14) / 0.66, 0.0, 1.0)
		var gutter := 0.16 * pow(clampf(best / 1.35, 0.0, 1.0), 2.0) * sin(PI * clampf((at - 0.1) / 0.8, 0.0, 1.0))
		return STEP * (1.0 - LN._smooth(run)) + gutter)
	_rails(ed, edge, Callable(), NAN)
	return _done(ed)


## A soft five-pointed star, the cup in its far point: straight through the
## middle, over a low rise.
static func yule_star() -> SetPiece:
	var ed := _new("Yule Star")
	_lane(ed, Vector2i(0, 0), 0)
	var mid := Vector2(0, -5.0)
	var pts := []
	for i in 10:
		var a := PI / 2.0 + PI + TAU * i / 10.0
		pts.append(mid + Vector2(cos(a), sin(a)) * (4.0 if i % 2 == 0 else 2.25))
	var edge := _floor(ed, LN._union([LN._blob(pts), _neck(Vector2(0, -0.4), Vector2(0, -3.8))]))
	LN._heights(ed, func(p: Vector2) -> float: return 0.16 * _dome(p, mid, 1.9))
	_rails(ed, edge)
	LN._cup(ed, Vector2(0, -8.1), 0.0)
	return _done(ed)


# --- The Club Forge -------------------------------------------------------------------

## A great cog lying flat, its blunt teeth all round the floor and its axle
## standing in the middle. Four belts run round the axle: one way round
## carries the ball on, the other holds it back.
static func cog_wheel() -> SetPiece:
	var ed := _new("Cog Wheel")
	_lane(ed, Vector2i(0, 0), 0)
	_lane(ed, Vector2i(0, -5), 0)
	var mid := Vector2(0, -5.0)
	var pts := []
	for i in 32:   # eight teeth, two points each on the tips and in the gaps
		var a := TAU * (i + 0.5) / 32.0
		pts.append(mid + Vector2.from_angle(a) * (3.95 if i % 4 < 2 else 3.05))
	var edge := _floor(ed, LN._union([LN._blob(pts), _neck(Vector2(0, -0.4), Vector2(0, -2.6)), _neck(Vector2(0, -9.6), Vector2(0, -7.4))]))
	_rails(ed, edge)
	LN._obj(ed, "pillar", mid, 0.0, {"radius": 0.7, "height": 0.8}, 0.0)
	for k in 4:
		LN._obj(ed, "belt", mid + Vector2.from_angle(TAU * k / 4.0) * 1.75, -90.0 * k, {"size": [0.9, 2.1], "speed": 0.7}, 0.0)
	return _done(ed)


## The crucible: a round pot sunk in the floor, a lip all round it and the cup
## at the bottom, with the pouring spout to one side. Over the lip gently and
## the pot does the rest; too hard, and the ball climbs out again.
static func crucible() -> SetPiece:
	var ed := _new("Crucible")
	_lane(ed, Vector2i(0, 0), 1)
	var mid := Vector2(0, -4.9)
	var spout := LN._blob([Vector2(1.6, -7.0), Vector2(2.9, -6.6), Vector2(4.3, -7.3), Vector2(4.5, -8.3), Vector2(3.4, -8.7), Vector2(1.9, -8.2)])
	var edge := _floor(ed, LN._union([LN._circle(mid, 3.4), spout, _neck(Vector2(0, -0.4), Vector2(0, -3.0))]))
	LN._heights(ed, func(p: Vector2) -> float:
		return STEP - 0.26 * LN._smooth(clampf((2.5 - p.distance_to(mid)) / 1.6, 0.0, 1.0)))
	_rails(ed, edge)
	LN._cup(ed, mid, STEP - 0.26)
	LN._obj(ed, "anvil", Vector2(3.5, -7.8), 200.0, {}, STEP)
	return _done(ed)
