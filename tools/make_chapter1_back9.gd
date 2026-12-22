extends "res://tools/make_chapter1.gd"
## Writes Chapter 1's back nine, holes 10 to 17 of "The Barrow" (hole 18, the
## boss, is tools/make_golfhalla.gd), into res://holes/dungeon, puts each on
## the barrow valley course (chapters/chapter_1.json arrangement), and checks
## them.
##   godot --headless --fixed-fps 90 --path . -s res://tools/make_chapter1_back9.gd
##   ... -- --only=12,14    only these holes      ... -- --bot   the physics bot plays each
##   ... -- --solve   plays each hole's intended line (SOLVES)
##   ... -- --probe=12 --from=x,z [--aim=x,z] ...   fans putts out from a spot
##       (make_chapter1.gd; here --from and --aim are course points)
## Running it again overwrites hand edits to these holes and their places.
##
## Built round the course scenery (2026-12-21; Casey: build the holes around
## the scenery, the crypt carried on outdoors among the burial mounds at dusk,
## bridges over the stream, the hollow mound one hole goes into and back out
## of, outdoor props, free-hand round floors where they suit). Each hole is
## drawn in COURSE metres (scenery/courses/barrow_valley.tscn: x east, z south,
## the stream, mounds and dressing where that scene has them) round its own
## origin and turn, so a bridge lands on the stream and a lane goes through
## the mound's doorway; `_o` / `_r` turn course points into hole points.
##
## The walk down the valley: 10 The Stone Ship, a hull of felt inside the ship
## setting of standing stones (mast, rowing benches); 11 Down the Terrace,
## three shelves stepping down the valley side, joined by ramps at alternate
## ends; 12 The Beck Bridge, an arched footbridge over the stream with a gap in
## its rail; 13 The Farmstead Gate, through the palisade's gate into the yard;
## 14 Troll Bridge, back over the stream past a troll; 15 The Hollow Mound, in
## through the doorway, round the cist inside and back out; 16 Valkyrie Leap,
## off a kicker over the stream at the falls; 17 The Last Cairn, the draugr
## guarding the cursed cairn the cup sits on.

const LN := preload("res://tools/make_longest_night.gd")
const CHAPTER := "res://chapters/chapter_1.json"
const OPEN := LN.OPEN
const WALL := LN.WALL
const BANK := LN.BANK
const HEDGE := LN.HEDGE

## The hole being made: its origin on the course (metres; x and z even, y on a
## half metre) and its quarter turns (ChapterLayout.placed: 0 the hole's -Z is
## north, 1 west, 2 south, 3 east).
static var _o := Vector3.ZERO
static var _r := 0

## Intended lines, as in make_chapter1.gd's _solves(), but "aim" is a course
## point and "deg" a course heading (0 north, 90 east).
const SOLVES := {
	10: [{"aim": Vector2(-8.4, -46.7)}, {"cup": true}, {"cup": true}],
	11: [{"aim": Vector2(4.95, -35.0), "v": 3.75}, {"cup": true, "v": 2.5}, {"cup": true}],
	12: [{"aim": Vector2(23.0, -18.0)}, {"aim": Vector2(31.5, -18.0), "past": 1.5}, {"cup": true}, {"cup": true}],
	13: [{"aim": Vector2(42.0, -16.0)}, {"sync": [4.0, 0.0], "aim": Vector2(42.4, -8.5)}, {"cup": true}, {"cup": true}],
	14: [{"aim": Vector2(25.0, 4.0)}, {"cup": true}, {"cup": true}],
	15: [{"aim": Vector2(-20.0, 3.3), "v": 7.5}, {"aim": Vector2(-24.17, -0.22), "v": 7.0}, {"aim": Vector2(-13.5, 4.65)}, {"cup": true}, {"cup": true}],
	16: [{"deg": 90.0, "v": 7.5}, {"cup": true}, {"cup": true}],
	17: [{"aim": Vector2(14.0, 28.0)}, {"cup": true, "v": 4.2}, {"cup": true}],
}

## Each hole's place: origin and turn.
const PLACES := {
	10: [Vector3(-16, 13, -46), 3],
	11: [Vector3(2, 11.5, -42), 2],
	12: [Vector3(16, 10, -18), 3],
	13: [Vector3(42, 9, -22), 2],
	14: [Vector3(34, 7.5, 4), 1],
	15: [Vector3(-8, 6, 4), 1],
	16: [Vector3(-10, 4.5, 22), 3],
	17: [Vector3(14, 3, 24), 2],
}


## Holes 10-17, written by this tool (make_chapter1.gd's _run saves them).
func _make() -> Dictionary:
	return make_back9()


func _saved(holes: Dictionary, only: PackedStringArray) -> void:
	var some := {}
	for n in holes:
		if only.is_empty() or str(n) in only:
			some[n] = holes[n]
	_write_chapter(some)


## SOLVES in hole points.
func _solves() -> Dictionary:
	var out := {}
	for n in SOLVES:
		_place(n)
		var shots := []
		for shot in SOLVES[n]:
			var s: Dictionary = (shot as Dictionary).duplicate()
			if s.has("aim"):
				s.aim = Pv(s.aim)
			if s.has("deg"):
				var d := Pd(Vector2(sin(deg_to_rad(s.deg)), -cos(deg_to_rad(s.deg))))
				s.deg = rad_to_deg(atan2(d.x, -d.y))
			shots.append(s)
		out[n] = shots
	return out


## --probe's --from and --aim are course points here.
func _probe(h: HoleData, args: Dictionary) -> void:
	_place(int(args.probe))
	var a := args.duplicate()
	for k in ["from", "aim"]:
		if a[k] != "":
			var q := Pv(_v2(a[k]))
			a[k] = "%f,%f" % [q.x, q.y]
	await super._probe(h, a)


static func make_back9() -> Dictionary:
	var makers := {10: stone_ship, 11: down_the_terrace, 12: beck_bridge, 13: farmstead_gate,
			14: troll_bridge, 15: hollow_mound, 16: valkyrie_leap, 17: last_cairn}
	var out := {}
	for n in makers:
		_place(n)
		out[n] = (makers[n] as Callable).call()
	return out


## Points chapter_1.json at the holes made and sets their places.
static func _write_chapter(holes: Dictionary) -> void:
	var f := FileAccess.open(CHAPTER, FileAccess.READ)
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	var paths: Array = d.holes
	var arr: Array = d.get("arrangement", [])
	while arr.size() < paths.size():
		arr.append({"offset": [0, 0, 0], "rot": 0})
	for n in holes:
		var k: int = n - 10
		paths[k] = path_of(n, holes[n])
		var o: Vector3 = PLACES[n][0]
		arr[k] = {"offset": [roundi(o.x / TileCatalog.CELL), roundi(o.y / TileCatalog.STEP), roundi(o.z / TileCatalog.CELL)], "rot": int(PLACES[n][1])}
	# Written out by hand in the file's own compact layout (JSON.stringify
	# spreads every number over its own line and turns them into floats).
	var num := func(v: Variant) -> String:
		return str(int(v)) if float(v) == roundf(float(v)) else str(v)
	var text := "{\n"
	for key in d:
		if key == "holes" or key == "arrangement":
			continue
		var v: Variant = d[key]
		if v is Array:
			text += "\t\"%s\": [%s],\n" % [key, ", ".join((v as Array).map(num))]
		else:
			text += "\t\"%s\": %s,\n" % [key, JSON.stringify(v)]
	text += "\t\"holes\": [\n"
	for i in paths.size():
		text += "\t\t%s%s\n" % [JSON.stringify(paths[i]), "," if i < paths.size() - 1 else ""]
	text += "\t],\n\t\"arrangement\": [\n"
	for i in arr.size():
		var e: Dictionary = arr[i]
		text += "\t\t{\"offset\": [%s], \"rot\": %s}%s\n" % [", ".join((e.offset as Array).map(num)), num.call(e.rot), "," if i < arr.size() - 1 else ""]
	text += "\t]\n}\n"
	f = FileAccess.open(CHAPTER, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	print("wrote ", CHAPTER)


# --- Course space ---------------------------------------------------------------

static func _place(n: int) -> void:
	_o = PLACES[n][0]
	_r = int(PLACES[n][1])


## A course point (x, z) as a hole point.
static func P(x: float, z: float) -> Vector2:
	var v := Vector2(x - _o.x, z - _o.z)
	for i in _r:
		v = Vector2(-v.y, v.x)     # undo (x, z) -> (z, -x)
	return v


static func Pv(p: Vector2) -> Vector2:
	return P(p.x, p.y)


## A hole point as a course point.
static func C(p: Vector2) -> Vector2:
	var v := p
	for i in _r:
		v = Vector2(v.y, -v.x)
	return v + Vector2(_o.x, _o.z)


static func Pa(pts: Array) -> Array:
	var out := []
	for q in pts:
		out.append(Pv(q))
	return out


static func Pl(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q in pts:
		out.append(Pv(q))
	return out


## A course direction as a hole direction.
static func Pd(d: Vector2) -> Vector2:
	var v := d
	for i in _r:
		v = Vector2(-v.y, v.x)
	return v


## Degrees for a cutout facing the course direction d (cutouts face +Z).
static func face(d: Vector2) -> float:
	return LN._face(Pd(d))


## Degrees for an object whose forward (-Z) points along the course direction d.
static func fwd(d: Vector2) -> float:
	return LN._fwd(Pd(d))


static func _hole(id: String, title: String, par: int) -> HoleEdit:
	var ed := HoleEdit.new(HoleData.new())
	ed.hole.id = id
	ed.hole.hole_name = title
	ed.hole.author = "Claude for Casey"
	ed.hole.par = par
	ed.hole.theme = "dungeon"
	ed.hole.enclosure = "open_sky"
	ed.hole.scenery = ""
	ed.hole.tiles.clear()
	ed.hole.objects.clear()
	return ed


## Free floor inside a course outline at height h (metres over the origin).
static func fill(ed: HoleEdit, outline: PackedVector2Array, h := 0.0) -> PackedVector2Array:
	return LN._fill(ed, Pl(outline), h)


## Every corner takes fn(course point) metres.
static func heights(ed: HoleEdit, fn: Callable) -> void:
	LN._heights(ed, func(p: Vector2) -> float: return float(fn.call(C(p))))


## Every square's corners take fn(corner, square middle) (course points): a
## square can belong to a shelf by its middle while its neighbour belongs to
## the next, so a shelf edge is a clean step.
static func heights_sq(ed: HoleEdit, fn: Callable) -> void:
	for q in ed.hole.sculpt:
		var c := Vector2i(q.x, q.z)
		var cs := Sculpt.corners(c)
		var mid := C(Sculpt.centre(c))
		var hh := []
		for k in 4:
			hh.append(snappedf(float(fn.call(C(cs[k]), mid)), 0.001))
		q.h = hh
	ed._invalidate()


## Rails round the built edge (a hole outline) where kind(course point) says.
static func rim(ed: HoleEdit, edge: PackedVector2Array, kind: Callable, hint := 0.0, bank_wall := CurveWall.DEFAULT_HEIGHT) -> void:
	LN._rim(ed, edge, func(p: Vector2) -> int: return int(kind.call(C(p))), hint, bank_wall)


## A wall along course points.
static func wall(ed: HoleEdit, pts: Array, hint := NAN, height := CurveWall.DEFAULT_HEIGHT) -> int:
	return ed.add_curve_wall(PackedVector2Array(Pa(pts)), false, hint, height)


static func obj(ed: HoleEdit, type: String, at: Vector2, r := 0.0, params := {}, hint := NAN) -> int:
	return LN._obj(ed, type, Pv(at), r, params, hint)


static func cup(ed: HoleEdit, at: Vector2, hint := NAN) -> void:
	LN._cup(ed, Pv(at), hint)


static func tee(ed: HoleEdit, at: Vector2, hint := NAN) -> void:
	LN._obj(ed, "tee_spot", Pv(at), 0.0, {}, hint)


static func line(ctrl: Array) -> PackedVector2Array:
	return LN._line(ctrl)


static func blob(ctrl: Array) -> PackedVector2Array:
	return LN._blob(ctrl)


static func circle(c: Vector2, r: float, n := 56, squash := Vector2.ONE) -> PackedVector2Array:
	return LN._circle(c, r, n, squash)


static func ribbon(l: PackedVector2Array, half: Variant) -> PackedVector2Array:
	return LN._ribbon(l, half)


static func union(shapes: Array) -> PackedVector2Array:
	return LN._union(shapes)


static func near(p: Vector2, q: Vector2, r: float) -> bool:
	return p.distance_to(q) < r


static func smooth(t: float) -> float:
	return LN._smooth(t)


## A box of course metres from lo to hi as an outline.
static func rect(lo: Vector2, hi: Vector2) -> PackedVector2Array:
	return PackedVector2Array([lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)])


static func finish(ed: HoleEdit) -> HoleData:
	return LN._finish(ed)


# --- 10. The Stone Ship (par 3) ---------------------------------------------------
## Out of the chieftain's barrow, the first green lies inside the ship setting:
## standing stones in the shape of a longship. The green is the hull, stern to
## prow, its floor a shallow trough (the sides rise 10 cm), so every ball
## drifts back to the keel line, where the mast stands. Two rowing benches
## reach in from alternate sides: a slalom past bench, mast, bench.
static func stone_ship() -> HoleData:
	var ed := _hole("c1-10-stone-ship", "The Stone Ship", 3)
	var half := [[-16.9, 0.0], [-16.3, 1.05], [-14.5, 2.0], [-11.5, 2.55], [-8.5, 2.6], [-6.0, 2.15], [-4.0, 1.3], [-2.7, 0.0]]
	var pts := []
	for q in half:
		pts.append(Vector2(q[0], -46.0 - q[1]))
	for i in range(half.size() - 2, 0, -1):
		pts.append(Vector2(half[i][0], -46.0 + half[i][1]))
	var edge := fill(ed, blob(pts))
	heights(ed, func(p: Vector2) -> float: return 0.10 * pow(clampf(absf(p.y + 46.0) / 2.5, 0.0, 1.0), 2.0))
	rim(ed, edge, func(_p: Vector2) -> int: return WALL)
	tee(ed, Vector2(-16.2, -46.0))
	cup(ed, Vector2(-4.0, -46.0), 0.0)
	# The mast on the keel line, and the benches (low timber, as tall as a rail).
	obj(ed, "pillar", Vector2(-10.0, -46.0), 0.0, {"radius": 0.17, "height": 1.6})
	obj(ed, "low_wall", Vector2(-13.0, -44.55), fwd(Vector2(1, 0)), {"size": [2.4, 0.12, 0.16]})
	obj(ed, "low_wall", Vector2(-7.2, -47.45), fwd(Vector2(1, 0)), {"size": [2.4, 0.12, 0.16]})
	obj(ed, "torch", Vector2(-16.0, -44.6))
	obj(ed, "torch", Vector2(-3.4, -47.0))
	return finish(ed)


# --- 11. Down the Terrace (par 3) -------------------------------------------------
## The valley side in three shelves, each half a metre under the last, held up
## by dry-stone kerbs. The way down is a ramp at the east end of the first
## kerb and the west end of the second, so the hole zigzags; the second kerb
## has a broken stretch above the cup, where a brave putt drops off it.
## Drawn at full size, then shrunk round the tee by TERRACE_K (Casey,
## 2026-12-22: "a touch smaller"); the ramps keep their length.
const TERRACE_K := 0.85
const TERRACE_TEE := Vector2(0.0, -40.3)
const SHELF_1 := -37.2
const SHELF_2 := -32.6
const RAMP := 1.6
static func _k11(x: float, z: float) -> Vector2:
	return TERRACE_TEE + (Vector2(x, z) - TERRACE_TEE) * TERRACE_K


static func down_the_terrace() -> HoleData:
	var ed := _hole("c1-11-down-the-terrace", "Down the Terrace", 3)
	var outline := []
	for q in [[-1.9, -40.4], [-0.8, -40.95], [0.9, -40.95], [2.6, -41.6], [6.0, -41.9], [8.2, -40.6], [8.7, -37.4], [8.2, -33.6],
			[8.5, -30.4], [7.1, -28.3], [3.8, -27.7], [0.4, -28.1], [-1.7, -29.6], [-2.1, -33.4], [-1.7, -37.2]]:
		outline.append(_k11(q[0], q[1]))
	var edge := fill(ed, blob(outline))
	var sh1 := _k11(0.0, SHELF_1).y
	var sh2 := _k11(0.0, SHELF_2).y
	var ramp1 := Vector2(_k11(5.3, 0.0).x, _k11(7.3, 0.0).x)     # x span of each ramp
	var ramp2 := Vector2(_k11(-1.3, 0.0).x, _k11(0.7, 0.0).x)
	heights_sq(ed, func(p: Vector2, mid: Vector2) -> float:
		if mid.y < sh1:
			return 0.0
		if mid.y < sh2:
			if mid.x > ramp1.x and mid.x < ramp1.y and mid.y < sh1 + RAMP:
				return -0.5 * clampf((p.y - sh1) / RAMP, 0.0, 1.0)
			return -0.5
		if mid.x > ramp2.x and mid.x < ramp2.y and mid.y < sh2 + RAMP:
			return -0.5 - 0.5 * clampf((p.y - sh2) / RAMP, 0.0, 1.0)
		return -1.0)
	rim(ed, edge, func(_p: Vector2) -> int: return WALL, 0.0)
	# The kerbs: along the top of each step, but not over its ramp; the second
	# has its broken stretch above the cup.
	var kerb := func(z: float, h: float, xs: Array) -> void:
		for span in xs:
			wall(ed, [Vector2(span[0], z - 0.07), Vector2((span[0] + span[1]) / 2.0, z - 0.07), Vector2(span[1], z - 0.07)], h)
	var x := func(v: float) -> float: return _k11(v, 0.0).x
	kerb.call(sh1, 0.0, [[x.call(-1.9), ramp1.x], [ramp1.y, x.call(8.6)]])
	kerb.call(sh2, -0.5, [[ramp2.y, x.call(5.2)], [x.call(6.4), x.call(8.3)]])
	tee(ed, TERRACE_TEE)
	cup(ed, _k11(5.8, -30.0), -1.0)
	obj(ed, "torch", _k11(-1.4, -40.2))
	obj(ed, "torch", _k11(7.9, -29.0), 0.0, {}, -1.0)
	obj(ed, "rock", _k11(2.6, -35.0), 0.0, {"radius": 0.26}, -0.5)
	return finish(ed)


# --- 12. The Beck Bridge (par 3) --------------------------------------------------
## Over the stream on an arched footbridge: a putt has to climb the hump and
## not run away down the far side. The rail on its downstream side is broken
## in the middle (a ball off it drops into the beck), and past the bridge the
## path runs down onto the east bank to the cup.
const BECK_Z := -18.0
const BECK_DECK := Vector2(23.5, 32.5)   # where the bridge starts and ends (course x)
const BECK_RISE := 0.32
static func beck_bridge() -> HoleData:
	var ed := _hole("c1-12-beck-bridge", "The Beck Bridge", 3)
	var d := BECK_DECK
	var west := blob([Vector2(15.2, -18.0), Vector2(15.6, -16.9), Vector2(17.4, -16.0), Vector2(20.0, -16.3), Vector2(21.6, -17.0), Vector2(22.4, -17.25),
			Vector2(22.4, -18.75), Vector2(21.6, -19.0), Vector2(19.6, -20.0), Vector2(17.0, -19.8), Vector2(15.6, -19.1)])
	var east := blob([Vector2(33.6, -18.75), Vector2(34.4, -19.6), Vector2(35.8, -20.3), Vector2(37.6, -19.4), Vector2(37.9, -17.6),
			Vector2(36.9, -16.0), Vector2(34.8, -15.8), Vector2(34.0, -16.6), Vector2(33.6, -17.25)])
	var edges := [green_to_deck(ed, west, d.x, BECK_Z, 0.75, -1), green_to_deck(ed, east, d.y, BECK_Z, 0.75, 1)]
	deck(ed, Vector2(d.x, BECK_Z - 0.75), Vector2(d.y, BECK_Z + 0.75))
	heights(ed, func(p: Vector2) -> float:
		if p.x < d.x:
			return 0.0
		if p.x < d.y:
			return BECK_RISE * sin(PI * (p.x - d.x) / (d.y - d.x))
		return -1.0 * smooth((p.x - d.y - 0.4) / 2.4))
	for i in 2:
		var seam: float = d.x if i == 0 else d.y
		rim(ed, edges[i], func(p: Vector2) -> int: return OPEN if (p.x - seam) * (1 - 2 * i) > -0.1 else WALL, 0.0)
	# The deck's rails, the downstream one (south) broken mid-span.
	deck_rail(ed, d.x, d.y, BECK_Z - 0.75 + LN.WALL_IN)
	deck_rail(ed, d.x, 26.6, BECK_Z + 0.75 - LN.WALL_IN)
	deck_rail(ed, 29.4, d.y, BECK_Z + 0.75 - LN.WALL_IN)
	bridge(ed, d, BECK_Z, 1.5, BECK_RISE, Vector2(-1, 0))   # its broken railing (+x) to the south
	tee(ed, Vector2(16.0, -18.0))
	cup(ed, Vector2(36.3, -18.4), -1.0)
	obj(ed, "torch", Vector2(15.9, -16.6))
	obj(ed, "torch", Vector2(37.2, -16.4), 0.0, {}, -1.0)
	obj(ed, "rock", Vector2(19.6, -17.15), 0.0, {"radius": 0.3})
	return finish(ed)


## A green on the ground layer whose end meets a bridge deck at course x
## `seam` (side -1: the green is west of it): it reaches the seam as a neck
## `half` wide either side of z, so its edge there is straight.
static func green_to_deck(ed: HoleEdit, shape: PackedVector2Array, seam: float, z: float, half: float, side: int) -> PackedVector2Array:
	var a := seam + side * 1.4   # the neck runs from inside the green to just past the seam
	var b := seam - side * 0.3
	var first := ed.hole.sculpt.size()
	var edge := fill(ed, union([shape, rect(Vector2(minf(a, b), z - half), Vector2(maxf(a, b), z + half))]))
	# Off with this green's squares past the seam (the deck has them).
	for i in range(ed.hole.sculpt.size() - 1, first - 1, -1):
		var q: Dictionary = ed.hole.sculpt[i]
		if int(q.get("layer", 0)) == 0 and (C(Sculpt.centre(Vector2i(q.x, q.z))).x - seam) * side < 0.0:
			ed.hole.sculpt.remove_at(i)
	ed._invalidate()
	return edge


## A bridge deck: small floor on layer 1 over a course box (no free edge, so
## it is square; every square's centre inside).
static func deck(ed: HoleEdit, lo: Vector2, hi: Vector2) -> void:
	var a := P(lo.x, lo.y)
	var b := P(hi.x, hi.y)
	var l := a.min(b)
	var h := a.max(b)
	for z in range(roundi(l.y / Sculpt.Q), roundi(h.y / Sculpt.Q)):
		for x in range(roundi(l.x / Sculpt.Q), roundi(h.x / Sculpt.Q)):
			ed.hole.add_square(x, z, [0.0, 0.0, 0.0, 0.0], "", 1)
	ed._invalidate()


## A rail along a deck side, at course z, from x0 to x1.
static func deck_rail(ed: HoleEdit, x0: float, x1: float, z: float) -> void:
	var pts := []
	var n := maxi(2, ceili((x1 - x0) / 0.5))
	for i in n + 1:
		pts.append(Vector2(lerpf(x0, x1, float(i) / n), z))
	wall(ed, pts, 0.0)


## The timber under a deck from course x span.x to span.y at z (along -x or +x).
static func bridge(ed: HoleEdit, span: Vector2, z: float, width: float, rise: float, along: Vector2) -> void:
	var dd := Pd(along)
	obj(ed, "bridge", Vector2((span.x + span.y) / 2, z), rad_to_deg(atan2(dd.x, dd.y)),
			{"length": span.y - span.x, "width": width, "arch": rise, "base": 0.0}, 0.0)


# --- 13. The Farmstead Gate (par 3) -----------------------------------------------
## Down to the old farmstead's palisade, where the gate in it lifts and drops:
## time the putt through. Inside, the yard holds a midden to roll over and the
## farm's barrels and crates to bank off.
const GATE := Vector2(42.0, -13.0)
static func farmstead_gate() -> HoleData:
	var ed := _hole("c1-13-farmstead-gate", "The Farmstead Gate", 3)
	var approach := blob([Vector2(42.0, -22.0), Vector2(43.6, -21.4), Vector2(44.6, -19.2), Vector2(43.8, -16.4), Vector2(42.9, -15.0),
			Vector2(41.1, -15.0), Vector2(40.2, -16.4), Vector2(39.4, -19.2), Vector2(40.4, -21.4)])
	var lane := rect(Vector2(GATE.x - 0.9, -15.4), Vector2(GATE.x + 0.9, -10.8))
	var yard := circle(Vector2(42.3, -7.4), 1.0, 56, Vector2(4.2, 3.8))
	var edge := fill(ed, union([approach, lane, yard]))
	var midden := Vector2(40.4, -7.8)
	heights(ed, func(p: Vector2) -> float:
		var d := p.distance_to(midden)
		return 0.12 * smooth(1.0 - d / 1.2) - 0.25 * smooth((p.y + 12.0) / 6.0))
	rim(ed, edge, func(_p: Vector2) -> int: return WALL, 0.0)
	tee(ed, Vector2(42.0, -21.3))
	obj(ed, "gate", GATE, fwd(Vector2(0, 1)), {"width": 1.8, "lift": 0.35, "period": 4.0, "phase": 0.0})
	cup(ed, Vector2(43.6, -5.6), -0.25)
	obj(ed, "barrel", Vector2(44.9, -9.2), 0.0, {"radius": 0.2}, -0.25)
	obj(ed, "barrel", Vector2(45.4, -8.6), 0.0, {"radius": 0.2}, -0.25)
	obj(ed, "crate", Vector2(39.4, -5.0), 20.0, {"size": [0.4, 0.4, 0.4]}, -0.25)
	obj(ed, "torch", Vector2(43.5, -21.0))
	obj(ed, "torch", Vector2(38.6, -8.6), 0.0, {}, -0.25)
	return finish(ed)


# --- 14. Troll Bridge (par 3, clear either) ---------------------------------------
## Back over the stream on a broad timber bridge, with a troll at its far end
## bowling down it every other round. Knock him (and his slime) off, or hole
## out past them on the west bank.
const TROLL_Z := 4.0
const TROLL_DECK := Vector2(21.5, 30.5)
static func troll_bridge() -> HoleData:
	var ed := _hole("c1-14-troll-bridge", "Troll Bridge", 3)
	ed.hole.clear = "either"
	var d := TROLL_DECK
	var east := blob([Vector2(35.0, 4.0), Vector2(34.4, 5.6), Vector2(32.6, 6.4), Vector2(31.6, 5.0), Vector2(31.6, 3.0), Vector2(32.6, 1.6), Vector2(34.4, 2.4)])
	var west := blob([Vector2(20.4, 5.0), Vector2(19.8, 6.4), Vector2(18.0, 6.8), Vector2(15.8, 5.8), Vector2(15.4, 3.6), Vector2(16.6, 1.8),
			Vector2(19.0, 1.4), Vector2(20.0, 2.2), Vector2(20.4, 3.0)])
	var edges := [green_to_deck(ed, west, d.x, TROLL_Z, 1.0, -1), green_to_deck(ed, east, d.y, TROLL_Z, 1.0, 1)]
	deck(ed, Vector2(d.x, TROLL_Z - 1.0), Vector2(d.y, TROLL_Z + 1.0))
	for i in 2:
		var seam: float = d.x if i == 0 else d.y
		rim(ed, edges[i], func(p: Vector2) -> int: return OPEN if (p.x - seam) * (1 - 2 * i) > -0.1 else WALL, 0.0)
	deck_rail(ed, d.x, d.y, TROLL_Z - 1.0 + LN.WALL_IN)
	deck_rail(ed, d.x, d.y, TROLL_Z + 1.0 - LN.WALL_IN)
	bridge(ed, d, TROLL_Z, 2.0, 0.0, Vector2(1, 0))
	tee(ed, Vector2(34.2, 4.0))
	cup(ed, Vector2(17.0, 4.6), 0.0)
	obj(ed, "troll_bowler", Vector2(22.4, 4.0), face(Vector2(1, 0)))
	obj(ed, "slime", Vector2(18.4, 2.6), face(Vector2(1, 0.3)))
	obj(ed, "torch", Vector2(34.2, 5.8))
	obj(ed, "torch", Vector2(16.4, 6.0))
	return finish(ed)


# --- 15. The Hollow Mound (par 4) -------------------------------------------------
## The hollow barrow (course MoundLoop: one 2.6 m doorway on its east side, its
## door plane at x -16.1). A rail down the middle of the doorway splits it in
## two: the way in on the north, the way out on the south. Inside, the lane
## runs round the stone cist in the middle, along a banked wall a firm putt
## rides round, and back out to the cup in a pocket beside the tee (par 4).
const MOUND := Vector2(-20.0, 4.0)
static func hollow_mound() -> HoleData:
	var ed := _hole("c1-15-hollow-mound", "The Hollow Mound", 4)
	var cist := Vector2(-21.0, 4.0)
	var room := Vector2(-20.6, 4.0)
	var lane_in := rect(Vector2(-17.4, 2.75), Vector2(-10.35, 4.0))
	var lane_out := rect(Vector2(-17.4, 4.0), Vector2(-13.0, 5.25))
	var pocket := circle(Vector2(-12.4, 6.05), 1.3)
	var edge := fill(ed, union([circle(room, 4.2, 72), lane_in, lane_out, pocket]))
	rim(ed, edge, func(p: Vector2) -> int:
		return BANK if p.distance_to(room) > 3.6 and p.x < -16.6 else WALL, 0.0, 0.3)
	# The middle rail: from the cist out through the doorway to the pocket.
	wall(ed, [Vector2(cist.x + 1.12, 4.0), Vector2(-16.0, 4.0), Vector2(-13.0, 4.0)], 0.0)
	obj(ed, "pillar", cist, 0.0, {"radius": 1.1, "height": 0.55})
	tee(ed, Vector2(-10.95, 3.35))
	cup(ed, Vector2(-12.3, 6.4), 0.0)
	obj(ed, "torch", Vector2(-23.6, 1.5))
	obj(ed, "torch", Vector2(-23.6, 6.5))
	obj(ed, "torch", Vector2(-11.0, 2.3))
	obj(ed, "skull", Vector2(-24.3, 4.0), 90.0)
	obj(ed, "bones", Vector2(-18.6, 1.0))
	return finish(ed)


# --- 16. Valkyrie Leap (par 3) ----------------------------------------------------
## At the falls the path stops at the stream's edge. A kicker on the lip throws
## a firm putt over the water to the landing on the far bank, half a metre
## lower, which runs down to the cup. Short, and it's in the beck.
const LIP := -1.4
const LAND := 1.3
static func valkyrie_leap() -> HoleData:
	var ed := _hole("c1-16-valkyrie-leap", "Valkyrie Leap", 3)
	var run_up := blob([Vector2(-6.95, 22.0), Vector2(-6.6, 23.0), Vector2(-4.6, 23.2), Vector2(-2.8, 23.3), Vector2(LIP, 23.2),
			Vector2(LIP, 20.8), Vector2(-2.8, 20.7), Vector2(-4.6, 20.8), Vector2(-6.6, 21.0)])
	var landing := blob([Vector2(LAND, 23.8), Vector2(LAND, 20.2), Vector2(3.4, 19.4), Vector2(6.2, 19.6), Vector2(7.6, 21.2),
			Vector2(7.4, 23.4), Vector2(5.6, 24.8), Vector2(3.2, 24.8)])
	var edges: Array = []
	edges.append(fill(ed, run_up))
	edges.append(fill(ed, landing))
	heights(ed, func(p: Vector2) -> float:
		if p.x < 0.0:
			return -0.2 * smooth((p.x + 6.0) / 4.0)
		return -0.75 - 0.25 * smooth((p.x - LAND - 1.0) / 3.0))
	for e in edges:
		rim(ed, e, func(p: Vector2) -> int:
			return OPEN if absf(p.x - LIP) < 0.12 or absf(p.x - LAND) < 0.12 else WALL, 0.0)
	tee(ed, Vector2(-6.4, 22.0))
	# The kicker's high edge hangs just past the lip.
	obj(ed, "kicker", Vector2(LIP - 0.2, 22.0), fwd(Vector2(1, 0)), {"size": [1.6, 0.16, 0.45]}, -0.2)
	cup(ed, Vector2(5.7, 22.2), -1.0)
	obj(ed, "torch", Vector2(-6.2, 23.1))
	obj(ed, "torch", Vector2(6.8, 23.6), 0.0, {}, -1.0)
	return finish(ed)


# --- 17. The Last Cairn (par 4, sealed) -------------------------------------------
## The last cursed cairn before the shore, ringed by rune stones (course
## dressing cairn_ring). The cup sits in the hollow on top of the cairn, under
## a seal until its draugr guard is down: two shield walls at the way in, a
## caster behind the cairn and a patroller pacing beside it.
static func last_cairn() -> HoleData:
	var ed := _hole("c1-17-last-cairn", "The Last Cairn", 4)
	ed.hole.clear = "sealed"
	var mid := Vector2(14.0, 31.2)
	var top := Vector2(14.0, 32.0)
	var neck := ribbon(line([Vector2(14.0, 23.7), Vector2(14.0, 25.6), Vector2(14.0, 27.8)]), 1.0)
	var edge := fill(ed, union([neck, circle(mid, 4.3, 72)]))
	heights(ed, func(p: Vector2) -> float:
		var d := p.distance_to(top)
		if d < 0.45:
			return 0.18
		if d < 0.75:
			return lerpf(0.18, 0.25, smooth((d - 0.45) / 0.3))
		return 0.25 * smooth(1.0 - (d - 0.75) / 1.7))
	rim(ed, edge, func(_p: Vector2) -> int: return WALL, 0.0)
	tee(ed, Vector2(14.0, 24.3))
	cup(ed, top, 0.18)
	obj(ed, "shield_wall", Vector2(12.0, 29.1), face(Vector2(0.2, -1)))
	obj(ed, "shield_wall", Vector2(16.0, 29.1), face(Vector2(-0.2, -1)))
	obj(ed, "caster", Vector2(14.0, 34.6), face(Vector2(0, -1)))
	obj(ed, "patroller", Vector2(11.0, 32.6), face(Vector2(1, 0)), {"travel": 1.2})
	obj(ed, "heal_spot", Vector2(17.4, 33.6))
	obj(ed, "torch", Vector2(12.8, 24.4))
	obj(ed, "torch", Vector2(17.9, 31.0))
	return finish(ed)
