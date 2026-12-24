class_name FleetCourse
extends PaletteMesher
## The fleet above the cloud (chapter 2 "The Ascent", step 5, 2026-12-21):
## what `Course.build` makes for a course in the "fleet" style. There is no
## land. Every terrace marker is something that stays still in the sky:
##   dressing "ship"      a great longship, its deck at the terrace's height,
##                        bow the way play runs (the marker's forward);
##            "ship_aft"  the same with its bow behind the tee, so a fleet in
##                        formation can be played both ways;
##            "pier"      a stone pier of the sky-harbour;
##            "field"     the round Eagle's Field, with the harbour gate, the
##                        bridge up and Golfhalla far beyond it.
## A deck is planked (or flagged) all over, under placed greens too (a run
## builds two holes at a time, so the other decks must be whole), open only
## round a cup; all of it is walk floor. Gangplanks join
## each hole's deck to the next hole's (by hole number), and the bulwark is
## left open where one lands. Far ships of the fleet and cloud tops stand
## round about. Nothing moves (Casey's plan: nothing moves under the player).
##
## Ships lie along the grid (their marker's heading is snapped to quarter
## turns) so deck planks and greens line up. Plain data like `Course.build`:
## any thread.

## A deck lies this far under the felt of a green placed on it (m).
const SINK := 0.03
## Hull past the terrace's ends (m). (7 and 5 until 2026-12-22: Casey asked
## for the ship a touch smaller when it was modelled.)
const BOW := 6.0
const STERN := 4.0
## Deck between the terrace's long sides and the bulwark (m; was 2.0).
const SIDE := 1.5
const BULWARK := 0.55
const PLANK_WIDTH := 1.8
## How far inboard of the bulwark a gangplank lands (m).
const PLANK_INSET := 1.3
const MAST := 13.0
## The hull draws in to its ends from this far inside the terrace's ends (m).
const FLAT := 2.0
## The Blender longship (tools/blender/fleet_props.py): its hull sections
## are modelled this wide each side and scaled across to the ship; the
## dragon's head sits here in the bow section's frame. The sections' lengths
## are FLAT + BOW and FLAT + STERN: keep the script in step.
const MODEL_HALF_BEAM := 5.5
const MODEL_PROW := Vector3(0.0, 4.55, 8.3)
const CARGO_PARTS := ["fleet_cargo_a", "fleet_cargo_b", "fleet_cargo_c"]
const HARBOUR_PARTS := ["harbour_gate", "harbour_tower", "harbour_shaft", "harbour_apron", "harbour_span"]
const MODEL_PARTS := ["fleet_hull_mid_a", "fleet_hull_mid_b", "fleet_hull_bow", "fleet_hull_stern", "fleet_prow", "fleet_mast",
		"fleet_shield_a", "fleet_shield_b", "fleet_shield_c", "fleet_shield_d"]
## Half the opening pressed into the bulwark where a gangplank lands (m),
## and how far past it the bulwark climbs back to its height.
const GANGWAY := 1.35
const GANGWAY_EASE := 0.5
## The rock under a stone deck, in ledges from the masonry down: how far in
## each ring is drawn and how deep it lies (as ReefBuilder's).
const RING_IN := [0.99, 0.96, 0.84, 0.9, 0.6, 0.66, 0.36, 0.15]
const RING_DEEP := [0.0, 0.05, 0.11, 0.32, 0.43, 0.64, 0.75, 1.0]
## The dressed stone round a stone deck (m).
const MASONRY := 1.4
const HANG_PARTS := ["reef_hang_a", "reef_hang_b"]
const FAR_PARTS := ["fleet_far_a", "fleet_far_b", "fleet_far_c"]
const CLOUD_FOOT := Color(0.52, 0.54, 0.68)
const CLOUD_CROWN := Color(0.86, 0.78, 0.74)
const GOLFHALLA := "fleet_golfhalla"
## Deck planks (wide, shortest, longest, m) and the harbour's flagstones.
const PLANKS := [0.4, 2.4, 5.2]
const FLAGS := [0.92, 0.7, 1.7]
const SHIELDS := [["paint_red", "paint_cream"], ["paint_blue", "paint_cream"], ["paint_cream", "paint_red"],
		["paint_black", "paint_cream"], ["paint_cream", "paint_blue"]]

var plan: Dictionary
var opts: Dictionary
var floor_faces := PackedVector3Array()
var walls: Array = []
var labels: Array = []
var _pad := {}           # cell -> the lowest floor of the green on it
var _cuts: Array = []    # cup and pipe mouths (Vector3) the deck stays open round
var _decks: Array = []   # [{kind, s, y, outline, inner, xf, hx, half, bow, ...}] in hole order
var _far: PaletteMesher = null   # Golfhalla and the bridge's upper half: a mesh of their own (`haze_material`)
var _planks: Array = []  # [[from: Vector3, to: Vector3]]


static func build(p: Dictionary, o: Dictionary) -> Dictionary:
	var b := FleetCourse.new(int(p.get("seed", 7)))
	b.plan = p
	b.opts = o
	b.run()
	var out := b.commit()
	out.floor_faces = b.floor_faces
	out.walls = b.walls
	out.labels = b.labels
	out.water = []
	out.planks = b._planks
	if b._far != null:
		out.far = b._far.commit()
		out.tris = int(out.tris) + int(out.far.tris)
	# Course.ground_at's grid: a deck's height where one is, else far below.
	var a: Rect2 = p.area
	var nx := int(a.size.x / 2.0) + 1
	var nz := int(a.size.y / 2.0) + 1
	var low := INF
	for d in b._decks:
		low = minf(low, float(d.y))
	low = (low if is_finite(low) else 0.0) - 40.0
	var heights := PackedFloat32Array()
	heights.resize(nx * nz)
	for iz in nz:
		for ix in nx:
			var q := Vector2(a.position.x + ix * 2.0, a.position.y + iz * 2.0)
			var y := low
			for d in b._decks:
				if Geometry2D.is_point_in_polygon(q, d.outline):
					y = maxf(y, float(d.y))
			heights[iz * nx + ix] = y
	out.heights = heights
	out.grid = {"x0": a.position.x, "z0": a.position.y, "nx": nx, "nz": nz}
	return out


static var _haze: StandardMaterial3D

## Golfhalla's: the palette, washed into the dark bank of cloud it stands
## before. (The dawn's own fog is the horizon's pale gold: at 500 m it made
## the mountain a cream cut-out against that dark.) Main thread.
static func haze_material() -> StandardMaterial3D:
	if _haze == null:
		_haze = (load(PaletteMesher.MAT_PATH) as StandardMaterial3D).duplicate()
		_haze.disable_fog = true
		_haze.albedo_color = Color(0.46, 0.42, 0.4)
		_haze.emission_texture = null
		_haze.emission = Color("#8E8088")
		_haze.emission_energy_multiplier = 0.7
	return _haze


func run() -> void:
	for pad in opts.get("pads", []):
		for c: Vector2i in pad.cells:
			_pad[c] = minf(float(_pad.get(c, INF)), float(pad.get("low", {}).get(c, pad.y)))
		_cuts.append_array(pad.get("cuts", []))
	var terraces: Array = (plan.shapes as Array).filter(func(s): return s.kind == "terrace")
	terraces.sort_custom(func(a, b): return int(a.hole) < int(b.hole))
	for s in terraces:
		_decks.append(_deck_of(s))
	for i in _decks.size() - 1:
		if int(_decks[i].s.hole) > 0 and int(_decks[i + 1].s.hole) == int(_decks[i].s.hole) + 1 and not _touch(_decks[i], _decks[i + 1]):
			_planks.append(_plank_between(_decks[i], _decks[i + 1]))
	var number := 0
	for d in _decks:
		match String(d.kind):
			"ship":
				_ship(d, number)
			"pier":
				_surface(d, "flag")
				_rock_under(d, 9.0)
			"field":
				_surface(d, "flag")
				_rock_under(d, 16.0)
				_harbour(d)
		number += 1
		if opts.get("spots", false) and int(d.s.hole) > 0:
			var lab := "Hole %d" % int(d.s.hole)
			if String(d.s.note) != "":
				lab += ": " + String(d.s.note)
			labels.append([lab, (d.xf as Transform3D) * Vector3(-(d.half as Vector2).x, 1.2, (d.half as Vector2).y)])
	for pl in _planks:
		_gangplank(pl[0], pl[1])
	_far_fleet()
	_cloud_tops()


# ------------------------------------------------------------------ decks

## Where a terrace's deck lies: its outline (course x, z), the same drawn in
## by PLANK_INSET (where gangplanks land), and the frames to build in.
func _deck_of(s: Dictionary) -> Dictionary:
	var dressing := String(s.dressing)
	var kind := "pier" if dressing.contains("pier") else ("field" if dressing.contains("field") else "ship")
	var p: Vector3 = s.pos
	var half: Vector2 = (s.size as Vector2) / 2.0
	var yaw := float(s.yaw)
	if kind != "field":
		yaw = roundf(yaw / (PI / 2.0)) * PI / 2.0
		p = Vector3(roundf(p.x / 2.0) * 2.0, p.y, roundf(p.z / 2.0) * 2.0)
	var xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, p.y - SINK, p.z))
	var d := {"kind": kind, "s": s, "y": p.y - SINK, "xf": xf, "half": half}
	match kind:
		"ship":
			var bow := -1.0 if dressing.contains("ship_aft") else 1.0
			# Hull space: x across, y up, +z towards the bow.
			var hx := xf * Transform3D(Basis(Vector3.UP, PI if bow > 0.0 else 0.0), Vector3.ZERO)
			d.bow = bow
			d.hx = hx
			d.beam = half.x + SIDE
			d.outline = _hull_outline(hx, half.y, half.x + SIDE, 0.0)
			d.inner = _hull_outline(hx, half.y, half.x + SIDE, PLANK_INSET)
		"pier":
			d.outline = _rect_outline(xf, half + Vector2(1.5, 2.0))
			d.inner = _rect_outline(xf, half + Vector2(1.5, 2.0) - Vector2(PLANK_INSET, PLANK_INSET))
		"field":
			# The stone ends at the green's rim (hole 18's round green is
			# 11.25 m in radius on a 24 m terrace): a ball that leaves
			# the green must fall into the sky, not sink through paving.
			var r := maxf(half.x, half.y) - FIELD_TRIM
			d.radius = r
			d.outline = _ring_outline(p, r, 24)
			# The stone landing under hole 18's tee, where the pier comes in.
			d.landing = _rect_outline(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, r - 0.8 + LANDING.y / 2.0)), LANDING / 2.0)
			d.inner = _ring_outline(p, r - PLANK_INSET, 24)
	return d


## Half the hull's beam at `w` along it (0 amidships, + to the bow).
static func beam_at(w: float, half_long: float, beam: float) -> float:
	var flat := half_long - FLAT
	if absf(w) <= flat:
		return beam
	var end := half_long + (BOW if w > 0.0 else STERN)
	var t := clampf((absf(w) - flat) / (end - flat), 0.0, 1.0)
	# A longship's fine ends (as `plan` in tools/blender/fleet_props.py).
	return maxf(beam * pow(1.0 - t * t, 0.8), 0.1)


## True when the Blender longship is there to build with (else `_ship` draws
## its own plain hull). `opts.hull` = "plain" asks for the plain one.
func _modelled() -> bool:
	return _have(MODEL_PARTS)


## True when every one of these Blender models is there, and the plain
## grey-box build was not asked for (`opts.hull` = "plain").
func _have(parts: Array) -> bool:
	if String(opts.get("hull", "")) == "plain":
		return false
	for part: String in parts:
		if not ResourceLoader.exists(PaletteModels.DIR + part + ".glb"):
			return false
	return true


func _hull_outline(hx: Transform3D, half_long: float, beam: float, inset: float) -> PackedVector2Array:
	var from := -(half_long + STERN) + inset
	var to := half_long + BOW - inset * 2.0
	var n := int(ceil((to - from) / 1.0))
	var side: Array = []
	for i in n + 1:
		var w := lerpf(from, to, float(i) / n)
		side.append(Vector2(maxf(beam_at(w, half_long, beam) - inset, 0.06), w))
	var out := PackedVector2Array()
	for q: Vector2 in side:
		var v := hx * Vector3(q.x, 0, q.y)
		out.append(Vector2(v.x, v.z))
	for i in range(side.size() - 1, -1, -1):
		var v := hx * Vector3(-(side[i] as Vector2).x, 0, (side[i] as Vector2).y)
		out.append(Vector2(v.x, v.z))
	return out


func _rect_outline(xf: Transform3D, half: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q: Vector2 in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y), Vector2(-half.x, half.y)]:
		var v := xf * Vector3(q.x, 0, q.y)
		out.append(Vector2(v.x, v.z))
	return out


func _ring_outline(p: Vector3, r: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		out.append(Vector2(p.x + cos(a) * r, p.z + sin(a) * r))
	return out


## Do two decks meet (the pier runs into the field)? Then no plank is needed.
func _touch(a: Dictionary, b: Dictionary) -> bool:
	if b.has("landing") and not Geometry2D.intersect_polygons(a.outline, b.landing).is_empty():
		return true
	return not Geometry2D.intersect_polygons(a.outline, b.outline).is_empty()


## The deck's top: walk floor everywhere (in 2 m cells, on a green its own
## lowest floor), and what is seen (`_lay`), left open round a cup.
func _surface(d: Dictionary, key: String) -> void:
	var outline: PackedVector2Array = d.outline
	if Geometry2D.is_polygon_clockwise(outline):
		outline.reverse()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for q in outline:
		lo = lo.min(q)
		hi = hi.max(q)
	var y := float(d.y)
	var along_x := absf(((d.xf as Transform3D).basis.z).x) > 0.5   # the deck's long axis runs along x
	for cx in range(floori((lo.x + 1.0) / 2.0), floori((hi.x + 1.0) / 2.0) + 1):
		for cz in range(floori((lo.y + 1.0) / 2.0), floori((hi.y + 1.0) / 2.0) + 1):
			var c := Vector2i(cx, cz)
			var x0 := cx * 2.0 - 1.0
			var z0 := cz * 2.0 - 1.0
			var cell := PackedVector2Array([Vector2(x0, z0), Vector2(x0, z0 + 2.0), Vector2(x0 + 2.0, z0 + 2.0), Vector2(x0 + 2.0, z0)])
			if Geometry2D.is_polygon_clockwise(cell):
				cell.reverse()
			var inside := Geometry2D.intersect_polygons(cell, outline)
			if inside.is_empty():
				continue
			var green := _pad.has(c)
			var fy := float(_pad[c]) - SINK if green else y
			for poly: PackedVector2Array in inside:
				for i in range(1, poly.size() - 1):
					floor_faces.append_array(PackedVector3Array([Vector3(poly[0].x, fy, poly[0].y), Vector3(poly[i + 1].x, fy, poly[i + 1].y),
							Vector3(poly[i].x, fy, poly[i].y)]))
	_lay([outline], y, along_x, key)


## What is seen of a deck: planks the length of the ship (or courses of
## flagstones), each its own length and shade, butted end to end. They run on
## under a green (only two holes of a run are built at a time: the other
## ships must not show holes in their decks), left open round a cup that
## sinks into them.
func _lay(outlines: Array, y: float, along_x: bool, key: String) -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for o: PackedVector2Array in outlines:
		for q in o:
			lo = lo.min(q)
			hi = hi.max(q)
	var cut: Array = PLANKS if key == "wood" else FLAGS
	var wide := float(cut[0])
	var across := Vector2(lo.y, hi.y) if along_x else Vector2(lo.x, hi.x)
	var along := Vector2(lo.x, hi.x) if along_x else Vector2(lo.y, hi.y)
	var dice := RandomNumberGenerator.new()
	var last := -1
	for row in range(floori(across.x / wide), ceili(across.y / wide)):
		dice.seed = hash(Vector3i(row, roundi(lo.x * 4.0), roundi(lo.y * 4.0)))
		var at := along.x - dice.randf_range(0.0, float(cut[1]))
		while at < along.y:
			var to := at + dice.randf_range(float(cut[1]), float(cut[2]))
			var r := Rect2(at, row * wide, to - at, wide) if along_x else Rect2(row * wide, at, wide, to - at)
			at = to
			var tone := 1 if dice.randf() < (0.35 if key == "wood" else 0.66) else 2
			dim = dice.randf_range(0.86, 1.0) if tone != last else dice.randf_range(0.8, 0.9)
			last = tone
			for o: PackedVector2Array in outlines:
				for poly: PackedVector2Array in Geometry2D.intersect_polygons(_rect_points(r), o):
					var box_ := Rect2(poly[0], Vector2.ZERO)
					for q in poly:
						box_ = box_.expand(q)
					if poly.size() == 4 and is_equal_approx(box_.get_area(), r.get_area()):
						var quad := [Vector3(r.position.x, y, r.position.y), Vector3(r.end.x, y, r.position.y), Vector3(r.end.x, y, r.end.y), Vector3(r.position.x, y, r.end.y)]
						for q: Array in cut_quad(quad, _cuts):
							face(q, Vector3.UP, key, tone)
						continue
					var idx := Geometry2D.triangulate_polygon(poly)
					for i in range(0, idx.size(), 3):
						face([Vector3(poly[idx[i]].x, y, poly[idx[i]].y), Vector3(poly[idx[i + 1]].x, y, poly[idx[i + 1]].y), Vector3(poly[idx[i + 2]].x, y, poly[idx[i + 2]].y)],
								Vector3.UP, key, tone)
	dim = 1.0


## A rectangle's corners, turned the way Geometry2D takes for an outline.
static func _rect_points(r: Rect2) -> PackedVector2Array:
	var out := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	if Geometry2D.is_polygon_clockwise(out):
		out.reverse()
	return out


# ------------------------------------------------------------------ ships

func _ship(d: Dictionary, number: int) -> void:
	_surface(d, "wood")
	if _modelled():
		_ship_model(d, number)
		_mast(d, number, true)
		return
	var hx: Transform3D = d.hx
	var half_long := (d.half as Vector2).y
	var beam := float(d.beam)
	var deep := clampf(beam / 5.0, 0.9, 1.5)
	var from := -(half_long + STERN)
	var to := half_long + BOW
	var n := int(ceil((to - from) / 2.0))
	var rings: Array = []
	var gaps: Array = []
	for pl in _planks:
		for e: Vector3 in [pl[0], pl[1]]:
			gaps.append(Vector2(e.x, e.z))
	for i in n + 1:
		var w := lerpf(from, to, float(i) / n)
		var b := beam_at(w, half_long, beam)
		var end := to if w > 0.0 else -from
		var sheer := (1.3 if w > 0.0 else 0.9) * pow(absf(w) / end, 3.0)
		var top := BULWARK + sheer
		# No bulwark where a gangplank comes aboard.
		for sx: float in [1.0, -1.0]:
			var g := hx * Vector3(sx * b, 0, w)
			for q: Vector2 in gaps:
				if q.distance_to(Vector2(g.x, g.z)) < PLANK_WIDTH / 2.0 + PLANK_INSET + 0.5:
					top = -0.02
		var keel := deep * (0.3 + 0.7 * pow(b / beam, 0.7))
		rings.append({"w": w, "b": b, "top": top,
				"pts": [Vector3(b, top, w), Vector3(b * 0.96, -0.9 * keel, w), Vector3(b * 0.7, -2.1 * keel, w), Vector3(0, -2.9 * keel, w)]})
	for i in n:
		var r0: Dictionary = rings[i]
		var r1: Dictionary = rings[i + 1]
		for sx: float in [1.0, -1.0]:
			var m := Vector3(sx, 1, 1)
			for k in 3:
				var quad := [hx * ((r0.pts[k] as Vector3) * m), hx * ((r1.pts[k] as Vector3) * m), hx * ((r1.pts[k + 1] as Vector3) * m), hx * ((r0.pts[k + 1] as Vector3) * m)]
				var nn := ((quad[2] as Vector3) - (quad[0] as Vector3)).cross((quad[1] as Vector3) - (quad[0] as Vector3)).normalized()
				var away := hx.basis * Vector3(sx, -0.4 - k * 0.3, 0)
				if nn.dot(away) < 0.0:
					nn = -nn
				face(quad, nn, "wood" if k == 0 else "wood_dark", [2, 1, 2][k] + (i % 2 if k == 0 else 0))
			# The bulwark's inner face and its cap.
			var t0 := float(r0.top)
			var t1 := float(r1.top)
			if t0 > 0.0 or t1 > 0.0:
				var in0 := Vector3(sx * maxf(float(r0.b) - 0.16, 0.0), 0, float(r0.w))
				var in1 := Vector3(sx * maxf(float(r1.b) - 0.16, 0.0), 0, float(r1.w))
				var up0 := Vector3(0, maxf(t0, 0.0), 0)
				var up1 := Vector3(0, maxf(t1, 0.0), 0)
				face([hx * in0, hx * in1, hx * (in1 + up1), hx * (in0 + up0)], (hx.basis * Vector3(-sx, 0, 0)).normalized(), "wood", 2)
				face([hx * (in0 + up0), hx * (in1 + up1), hx * ((r1.pts[0] as Vector3) * m), hx * ((r0.pts[0] as Vector3) * m)], Vector3.UP, "wood", 1)
			# Shields on the body's gunwale, every other station.
			if i % 2 == 0 and absf(float(r0.w) + 1.0) < half_long - 2.0 and t0 > 0.3 and t1 > 0.3:
				var ks: Array = SHIELDS[(i / 2 + number) % SHIELDS.size()]
				lathe(hx * Transform3D(Basis(Vector3.BACK, -sx * PI / 2.0), Vector3(sx * (float(r0.b) + 0.05), t0 - 0.42, float(r0.w) + 1.0)),
						[Vector2(0.0, 0.0), Vector2(0.52, 0.0), Vector2(0.52, 0.05), Vector2(0.0, 0.1)], ks[0], 8, ["", ks[1], ""])
	# Stem and stern posts: up in a curve to a curled head.
	for e: float in [1.0, -1.0]:
		var foot: Vector3 = (rings[n] if e > 0.0 else rings[0]).pts[3]
		var h := 7.5 if e > 0.0 else 5.0
		var pts := [foot, foot + Vector3(0, h * 0.42, e * 1.5), foot + Vector3(0, h * 0.78, e * 2.1), foot + Vector3(0, h, e * 1.5), foot + Vector3(0, h * 1.04, e * 0.5)]
		for i in pts.size() - 1:
			_timber(hx, pts[i], pts[i + 1], 0.55 - i * 0.08, "wood_dark", 2)
	_mast(d, number)


## The Blender longship on deck `d`: the straight middle in 2 m sections, the
## bow and stern sections at its ends (all scaled across to this ship's
## beam), the dragon's head, shields along the gunwale. Where a gangplank
## comes aboard the bulwark is pressed down to the deck and no shield hangs.
func _ship_model(d: Dictionary, number: int) -> void:
	var hx: Transform3D = d.hx
	var inv := hx.affine_inverse()
	var half_long := (d.half as Vector2).y
	var beam := float(d.beam)
	var k := beam / MODEL_HALF_BEAM
	var wide := Basis.from_scale(Vector3(k, 1.0, 1.0))
	# Where each gangplank of this deck crosses the hull's side (hull space).
	var gaps: Array = []
	for pl in _planks:
		for e in 2:
			var here: Vector3 = pl[e]
			var there: Vector3 = pl[1 - e]
			if absf(here.y - float(d.y)) > 0.01 or not Geometry2D.is_point_in_polygon(Vector2(here.x, here.z), d.outline):
				continue
			var out := Vector2(there.x - here.x, there.z - here.z).normalized()
			var q := Vector2(here.x, here.z)
			for i in 60:
				if not Geometry2D.is_point_in_polygon(q + out * 0.1, d.outline):
					break
				q += out * 0.1
			var g := inv * Vector3(q.x, float(d.y), q.y)
			gaps.append(Vector2(g.x, g.z))
	d.gaps = gaps
	var press := func(p: Vector3) -> Vector3:
		var q := inv * p
		# (The stem and stern posts stand on the centreline: never pressed.)
		if q.y <= 0.0 or absf(q.x) < 0.5:
			return p
		var near := INF
		for g: Vector2 in gaps:
			near = minf(near, g.distance_to(Vector2(q.x, q.z)))
		if near >= GANGWAY + GANGWAY_EASE:
			return p
		var keep := smoothstep(GANGWAY, GANGWAY + GANGWAY_EASE, near)
		q.y = lerpf(-0.02, q.y, keep)
		return hx * q
	var flat := half_long - FLAT
	var n := maxi(1, roundi(flat))
	var step := 2.0 * flat / n
	for i in n:
		var at := -flat + step * (i + 0.5)
		model(hx * Transform3D(wide * Basis.from_scale(Vector3(1.0, 1.0, step / 2.0)), Vector3(0, 0, at)),
				"fleet_hull_mid_b" if (i + number) % 4 == 2 else "fleet_hull_mid_a", press)
	model(hx * Transform3D(wide, Vector3(0, 0, flat)), "fleet_hull_bow", press)
	model(hx * Transform3D(wide, Vector3(0, 0, -flat)), "fleet_hull_stern", press)
	model(hx * Transform3D(Basis.from_scale(Vector3.ONE * minf(k, 1.2)), Vector3(0, MODEL_PROW.y, flat + MODEL_PROW.z)), "fleet_prow")
	# Shields along the straight middle, each ship's in its own order.
	var count := int(floor(flat))
	for i in count:
		var at := -flat + 1.0 + 2.0 * i * (flat - 1.0) / maxf(count - 1, 1.0)
		for sx: float in [1.0, -1.0]:
			var clear := true
			for g: Vector2 in gaps:
				if g.distance_to(Vector2(sx * beam, at)) < GANGWAY + GANGWAY_EASE + 0.5:
					clear = false
			if not clear:
				continue
			var letter: String = ["a", "b", "c", "a", "d", "b", "c"][posmod(i * 3 + number * 2 + (0 if sx > 0.0 else 4), 7)]
			model(hx * Transform3D(Basis(Vector3.UP, 0.0 if sx > 0.0 else PI), Vector3(sx * (beam + 0.085), BULWARK - 0.26, at)), "fleet_shield_" + letter)
	_cargo(d, number)


## Cargo stowed in the bow and stern, beyond the ends of the hole
## (tools/blender/ascent_props.py): two of the four corners, each ship its
## own, never where a gangplank comes aboard or on a green. Looks only.
func _cargo(d: Dictionary, number: int) -> void:
	if not _have(CARGO_PARTS):
		return
	var hx: Transform3D = d.hx
	var half_long := (d.half as Vector2).y
	var beam := float(d.beam)
	var spots := [Vector2(1.0, half_long + 1.2), Vector2(-1.0, -(half_long + 1.0)), Vector2(-1.0, half_long + 1.2), Vector2(1.0, -(half_long + 1.0))]
	var placed := 0
	for i in spots.size():
		var s: Vector2 = spots[(i + number) % spots.size()]
		var w := s.y
		var at := Vector2(s.x * (beam_at(w, half_long, beam) - 1.5), w)
		var clear := placed < 2
		for g: Vector2 in d.get("gaps", []):
			if g.distance_to(Vector2(s.x * beam_at(w, half_long, beam), w)) < GANGWAY + 2.6:
				clear = false
		var p := hx * Vector3(at.x, 0, at.y)
		if _pad.has(Vector2i(roundi(p.x / 2.0), roundi(p.z / 2.0))):
			clear = false
		if not clear:
			continue
		placed += 1
		var turn := Basis(Vector3.UP, (PI / 2.0 if s.x > 0.0 else -PI / 2.0) + 0.25 * sin(number * 1.7 + i))
		model(hx * Transform3D(turn, Vector3(at.x, 0, at.y)), CARGO_PARTS[(i + number * 2) % CARGO_PARTS.size()])


## The mast stands amidships, or on the nearest clear spot of the
## centreline when a green lies there, with its yard, a furled sail and a
## pennant. A wall for walkers, nothing for the ball (no green reaches it).
## `modelled`: the Blender mast, with only the stays and pennant drawn here.
func _mast(d: Dictionary, number: int, modelled := false) -> void:
	var hx: Transform3D = d.hx
	var half_long := (d.half as Vector2).y
	var at := NAN
	for step in int(half_long) + 1:
		for sgn: float in [1.0, -1.0]:
			var w := sgn * step * 2.0
			if absf(w) > half_long + 2.5 or not is_nan(at):
				continue
			var p := hx * Vector3(0, 0, w)
			var clear := true
			for o: Vector2 in [Vector2.ZERO, Vector2(0.5, 0.5), Vector2(-0.5, 0.5), Vector2(0.5, -0.5), Vector2(-0.5, -0.5)]:
				if _pad.has(Vector2i(roundi((p.x + o.x) / 2.0), roundi((p.z + o.y) / 2.0))):
					clear = false
			if clear:
				at = w
	if is_nan(at):
		return
	var foot := Vector3(0, 0, at)
	walls.append([hx * (foot + Vector3(0, 1.5, 0)), Vector3(0.6, 3.0, 0.6), 0.0])
	var beam := float(d.beam)
	# The modelled mast grows a little with the ship's beam (its yard spans it).
	var tall := MAST * (clampf(beam / MODEL_HALF_BEAM, 1.0, 1.2) if modelled else 1.0)
	if modelled:
		model(hx * Transform3D(Basis.from_scale(Vector3.ONE * tall / MAST), foot), "fleet_mast")
	else:
		_timber(hx, foot, foot + Vector3(0, tall, 0), 0.5, "wood", 2)
		var yard := foot + Vector3(0, tall - 3.0, 0)
		_timber(hx, yard + Vector3(-beam - 1.0, 0, 0), yard + Vector3(beam + 1.0, 0, 0), 0.26, "wood", 1)
		_timber(hx, yard + Vector3(-beam - 0.4, -0.42, 0), yard + Vector3(beam + 0.4, -0.42, 0), 0.62, "paint_cream", 1)
		for x: float in [-0.6, -0.2, 0.2, 0.6]:
			_timber(hx, yard + Vector3(x * beam - 0.2, -0.42, 0), yard + Vector3(x * beam + 0.2, -0.42, 0), 0.68, "wood_dark", 2)
	# Stays down to the gunwale (not where a gangplank comes aboard).
	for sx: float in [1.0, -1.0]:
		for dz: float in [-3.0, 3.0]:
			var clear := true
			for g: Vector2 in d.get("gaps", []):
				if g.distance_to(Vector2(sx * beam, at + dz)) < GANGWAY + GANGWAY_EASE:
					clear = false
			if clear:
				_timber(hx, foot + Vector3(0, tall - 0.6, 0), Vector3(sx * (beam - 0.06), BULWARK, at + dz), 0.035, "sack", 3)
	# A pennant at the masthead, streaming aft.
	var top := foot + Vector3(0, tall - 0.2, 0)
	var flag := [hx * top, hx * (top + Vector3(0, -0.9, 0)), hx * (top + Vector3(0.3, -0.45, -3.2))]
	var fn := (hx.basis * Vector3.RIGHT).normalized()
	var key: String = SHIELDS[number % SHIELDS.size()][0]
	face(flag, fn, key, 1)
	face(flag, -fn, key, 2)


## A square timber from a to b in `xf`'s space, `thick` on a side.
func _timber(xf: Transform3D, a: Vector3, b: Vector3, thick: float, key: String, tone: int) -> void:
	var d := b - a
	var long := d.length()
	if long < 0.01:
		return
	var y := d / long
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.BACK).normalized()
	var z := x.cross(y)
	box(xf * Transform3D(Basis(x, y, z), (a + b) / 2.0), Vector3(thick, long, thick), key, tone)


# ------------------------------------------------------------- gangplanks

## From the deck of one hole to the deck of the next: the two nearest points
## of their inner outlines, each at its own deck's height.
func _plank_between(a: Dictionary, b: Dictionary) -> Array:
	var xa: Transform3D = a.xf
	var xb: Transform3D = b.xf
	var leave := xa * Vector3(0, 0, -(a.half as Vector2).y)   # the far end of hole a
	var arrive := xb * Vector3(0, 0, (b.half as Vector2).y)   # behind hole b's tee
	var pa := _nearest(a.inner, Vector2(arrive.x, arrive.z))
	var pb := _nearest(b.inner, Vector2(leave.x, leave.z))
	for i in 3:
		pa = _nearest(a.inner, pb)
		pb = _nearest(b.inner, pa)
	return [Vector3(pa.x, float(a.y), pa.y), Vector3(pb.x, float(b.y), pb.y)]


static func _nearest(poly: PackedVector2Array, to: Vector2) -> Vector2:
	var best := poly[0]
	var best_d := INF
	for i in poly.size():
		var q := Geometry2D.get_closest_point_to_segment(to, poly[i], poly[(i + 1) % poly.size()])
		var dd := q.distance_squared_to(to)
		if dd < best_d:
			best_d = dd
			best = q
	return best


func _gangplank(a: Vector3, b: Vector3) -> void:
	var d := b - a
	var flat := Vector3(d.x, 0, d.z)
	if flat.length() < 0.5:
		return
	var f := flat.normalized()
	var side := Vector3(-f.z, 0, f.x) * PLANK_WIDTH / 2.0
	# It runs 0.8 m onto each deck, so there is no step at either end.
	var p0 := a - f * 0.8
	var p1 := b + f * 0.8
	var up := Vector3(0, 0.05, 0)
	var n := (p1 - p0).cross(side).normalized()
	if n.y < 0.0:
		n = -n
	var quad := [p0 - side + up, p0 + side + up, p1 + side + up, p1 - side + up]
	face(quad, n, "wood", 1)
	face([quad[0] - up * 3.0, quad[1] - up * 3.0, quad[2] - up * 3.0, quad[3] - up * 3.0], -n, "wood_dark", 2)
	floor_faces.append_array(PackedVector3Array([quad[0], quad[2], quad[1], quad[0], quad[3], quad[2]]))
	var long := (p1 - p0).length()
	var along := (p1 - p0) / long
	# Cleats to climb by, stringers at the sides, posts and a rope each side.
	for i in range(1, int(long)):
		_timber(Transform3D.IDENTITY, p0 + along * i - side * 0.9 + up * 1.6, p0 + along * i + side * 0.9 + up * 1.6, 0.07, "wood_dark", 2)
	for sx: float in [1.0, -1.0]:
		_timber(Transform3D.IDENTITY, p0 + side * sx, p1 + side * sx, 0.16, "wood_dark", 1)
		var posts := maxi(2, int(long / 3.0) + 1)
		var last := Vector3.INF
		for i in posts:
			var q := p0.lerp(p1, float(i) / (posts - 1)) + side * sx
			_timber(Transform3D.IDENTITY, q, q + Vector3(0, 1.0, 0), 0.1, "wood_dark", 2)
			if last != Vector3.INF:
				_timber(Transform3D.IDENTITY, last + Vector3(0, 0.95, 0), q + Vector3(0, 0.95, 0), 0.045, "bone", 2)
			last = q


# ----------------------------------------------------------------- harbour

## Under a stone deck: courses of dressed stone round its edge, then rock in
## ledges, drawing in to points far below.
func _rock_under(d: Dictionary, depth: float) -> void:
	var y := float(d.y)
	var others: Array = []
	for o in _decks:
		if o != d and absf(float(o.y) - y) < 0.1:
			others.append(o.outline)
	_masonry(d.outline, y, others)
	# The outline again in even steps, so the rock is not cut in slabs.
	var outline: PackedVector2Array = d.outline
	var pts := PackedVector2Array()
	var mid := Vector2.ZERO
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var parts := maxi(1, roundi(a.distance_to(b) / 1.7))
		for k in parts:
			pts.append(a.lerp(b, float(k) / parts))
			mid += pts[-1]
	mid /= pts.size()
	var n := pts.size()
	var top := y - MASONRY
	var ring := func(i: int, j: int) -> Vector3:
		var q: Vector2 = pts[i % n]
		if j == 0:
			var e := mid + (q - mid) * float(RING_IN[0])
			return Vector3(e.x, top + 0.02, e.y)
		var wob := noise.get_noise_3d(q.x * 1.6, j * 4.0, q.y * 1.6)
		var r := mid + (q - mid) * minf(0.97, float(RING_IN[j]) * (1.0 + wob * 0.3))
		return Vector3(r.x, top - depth * float(RING_DEEP[j]) * (1.0 + noise.get_noise_3d(q.x * 1.3 + 30.0, j * 4.0, q.y * 1.3) * 0.3), r.y)
	var tip := Vector3(mid.x, top - depth * 1.15, mid.y)
	var turn := 1.0 if Geometry2D.is_polygon_clockwise(outline) else -1.0
	var rings := RING_IN.size()
	for i in n:
		for j in rings:
			var quad: Array = [ring.call(i, j), ring.call(i + 1, j), tip] if j == rings - 1 else \
					[ring.call(i, j), ring.call(i + 1, j), ring.call(i + 1, j + 1), ring.call(i, j + 1)]
			for t: Array in ([[0, 1, 2]] if quad.size() == 3 else [[0, 1, 2], [0, 2, 3]] if (i + j) % 2 else [[0, 1, 3], [1, 2, 3]]):
				var a: Vector3 = quad[t[0]]
				var b: Vector3 = quad[t[1]]
				var c: Vector3 = quad[t[2]]
				var nn := (c - a).cross(b - a)
				if nn.length_squared() < 1e-8:
					continue
				var m := (a + b + c) / 3.0
				face([a, b, c], nn.normalized() * turn, "stone", clampi(1 + j / 3 + (1 if noise.get_noise_3d(m.x, m.y, m.z) > 0.12 else 0), 1, 3), 0.12)
		if i % 6 == 3 and _have(HANG_PARTS):
			var at: Vector3 = ring.call(i, 4)
			at = at.lerp(Vector3(mid.x, at.y, mid.y), 0.08)
			model(Transform3D(Basis(Vector3.UP, i * 1.7).scaled(Vector3.ONE * (0.8 + 0.5 * absf(noise.get_noise_2d(i * 9.0, 4.0)) + depth * 0.03)), at), HANG_PARTS[(i / 6) % 2])


## Three courses of dressed stone down from a deck's edge, the top one a
## coping that stands out a little; none where another deck joins on.
func _masonry(outline: PackedVector2Array, y: float, others: Array) -> void:
	var mid := Vector2.ZERO
	for q in outline:
		mid += q
	mid /= outline.size()
	var dice := RandomNumberGenerator.new()
	dice.seed = hash(Vector2i((mid * 4.0).round()))
	var down := [0.0, 0.3, 0.86, MASONRY]
	var corner := tan(PI / outline.size())
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var long := a.distance_to(b)
		if long < 0.05:
			continue
		var out := Vector2(b.y - a.y, a.x - b.x) / long
		if out.dot((a + b) / 2.0 - mid) < 0.0:
			out = -out
		var on := Vector3(out.x, 0, out.y)
		for k in 3:
			var stones := maxi(1, roundi(long / (1.3 if k == 0 else 1.0)))
			var from := 0.0
			for m in stones:
				var to := 1.0 if m == stones - 1 else (m + 1.0 + dice.randf_range(-0.22, 0.22) + (0.3 if k == 1 else 0.0)) / (stones + (0.3 if k == 1 else 0.0))
				var p := a.lerp(b, from)
				var q := a.lerp(b, to)
				from = to
				if others.any(func(o): return Geometry2D.is_point_in_polygon((p + q) / 2.0, o)):
					continue
				var jut: float = [0.07, 0.0, 0.035][k]
				# (The end stones reach round the corner, to meet the next side's.)
				var past := (b - a) / long * jut * corner
				var p3 := Vector3(p.x, y, p.y) - (Vector3(past.x, 0, past.y) if m == 0 else Vector3.ZERO)
				var q3 := Vector3(q.x, y, q.y) + (Vector3(past.x, 0, past.y) if m == stones - 1 else Vector3.ZERO)
				var hi := Vector3.DOWN * float(down[k])
				var lo := Vector3.DOWN * float(down[k + 1])
				dim = dice.randf_range(0.82, 1.0)
				var tone := 1 if k == 0 else dice.randi_range(1, 2)
				face([p3 + hi + on * jut, q3 + hi + on * jut, q3 + lo + on * jut, p3 + lo + on * jut], on, "flag" if k == 0 else "stone", tone)
				face([p3 + hi, q3 + hi, q3 + hi + on * jut, p3 + hi + on * jut], Vector3.UP, "flag", tone)
				if k == 0:
					face([p3 + lo, q3 + lo, q3 + lo + on * jut, p3 + lo + on * jut], Vector3.DOWN, "stone", 3)
	dim = 1.0


## The Eagle's Field is this much smaller in radius than half its terrace,
## and the harbour gate's middle stands this far outside its north rim (hole
## 18's boss object and portcullis sit in its doorway: see
## tools/make_eagles_field.gd, which has the same numbers).
const FIELD_TRIM := 0.6
const GATE_OUT := 0.6
const LANDING := Vector2(6.0, 3.4)      # the landing under the tee: wide, long (from 0.8 m inside the rim)
const GATE_DOOR := Vector2(2.4, 3.0)    # the doorway: wide, high


## At the back of the Eagle's Field: the harbour gate (two towers and a wall
## between them with a doorway, the Wind-Eagle's perch along its top), the
## pale bridge climbing away behind it, and Golfhalla's wall and hall far up
## ahead.
func _harbour(d: Dictionary) -> void:
	var s: Dictionary = d.s
	var yaw := float(s.yaw)
	var c: Vector3 = s.pos
	var r := float(d.radius)
	var xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(c.x, float(d.y), c.z))   # -Z is on towards Golfhalla
	var gz := -(r + GATE_OUT)
	# The Blender harbour (tools/blender/harbour_props.py) when it is there,
	# else the grey-box boxes. The walls and floors are the same either way.
	var modelled := _have(HARBOUR_PARTS)
	# The towers rise from far below the field (they stand beside its rim).
	for sx: float in [1.0, -1.0]:
		if modelled:
			var turn := Basis(Vector3.UP, 0.0 if sx > 0.0 else PI / 2.0)
			model(xf * Transform3D(turn, Vector3(sx * 7.0, 0, gz)), "harbour_tower")
			for k in 5:
				model(xf * Transform3D(turn * Basis.from_scale(Vector3(1.0, 1.05, 1.0)), Vector3(sx * 7.0, -8.0 - 8.4 * k, gz)), "harbour_shaft")
		else:
			box(xf * Transform3D(Basis.IDENTITY, Vector3(sx * 7.0, -18.25, gz)), Vector3(4.5, 63.5, 4.5), "stone", 1)
			box(xf * Transform3D(Basis.IDENTITY, Vector3(sx * 7.0, 14.0, gz)), Vector3(5.4, 1.2, 5.4), "stone", 2)
		walls.append([xf * Vector3(sx * 7.0, 2.0, gz), Vector3(4.5, 4.0, 4.5), yaw])
	# The wall between them: as thick and as high as the Eagle's own gate
	# (WindEagle), so he perches on its top and stands at its doorway.
	var top := WindEagle.PERCH
	var thick := WindEagle.POST + 0.2
	var side := (4.75 - GATE_DOOR.x / 2.0)
	for sx: float in [1.0, -1.0]:
		var mid := sx * (GATE_DOOR.x / 2.0 + side / 2.0)
		if not modelled:
			box(xf * Transform3D(Basis.IDENTITY, Vector3(mid, top / 2.0, gz)), Vector3(side, top, thick), "stone", 2)
		walls.append([xf * Vector3(mid, 2.0, gz), Vector3(side, 4.0, thick), yaw])
	if modelled:
		model(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, gz)), "harbour_gate")
		# Shields of the fleet hung over the arch, if the longship's are there.
		if _have(MODEL_PARTS):
			var k := 0
			for x: float in [-4.1, -3.15, -2.2, 2.2, 3.15, 4.1]:
				model(xf * Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(x, 4.5, gz + thick / 2.0 + 0.02)), "fleet_shield_" + ["c", "a", "b", "d", "a", "c"][k])
				k += 1
	else:
		box(xf * Transform3D(Basis.IDENTITY, Vector3(0, (top + GATE_DOOR.y) / 2.0, gz)), Vector3(GATE_DOOR.x, top - GATE_DOOR.y, thick), "stone", 2)
		box(xf * Transform3D(Basis.IDENTITY, Vector3(0, top - 0.2, gz)), Vector3(9.9, 0.4, thick + 0.3), "stone", 0)
	# The apron behind the gate (under hole 18's last lane), a landing
	# under its tee where the pier comes in, then the bridge in spans.
	_slab(xf, Vector3(0, -0.6, gz - 3.9), Vector3(19.0, 1.2, 10.2), not modelled)
	if modelled:
		model(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, gz - 3.9)), "harbour_apron")
	_slab(xf, Vector3(0, -0.6, r - 0.8 + LANDING.y / 2.0), Vector3(LANDING.x, 1.2, LANDING.y), not modelled)
	if modelled:   # flagged like the decks it lies between
		var bare: Array = [d.landing]
		var joins: Array = []
		for o in _decks:
			if absf(float(o.y) - float(d.y)) < 0.1:
				joins.append(o.outline)
				var left: Array = []
				for q: PackedVector2Array in bare:
					left.append_array(Geometry2D.clip_polygons(q, o.outline))
				bare = left
		_lay(bare, float(d.y), false, "flag")
		_masonry(d.landing, float(d.y), joins)
	var from := Vector3(0, 0, gz - 8.0)
	var spans := 9
	var last := from
	if _have([GOLFHALLA]):
		_far = PaletteMesher.new(1)
	for i in range(1, spans + 1):
		var t := float(i) / spans
		var q := from + Vector3(sin(t * 1.3) * 60.0, 80.0 * t + sin(t * PI) * 10.0, -300.0 * t)
		var mid := (last + q) / 2.0
		var dir := (q - last).normalized()
		var bx := Vector3.UP.cross(dir).normalized()
		var by := dir.cross(bx)
		var long := (q - last).length()
		if modelled:
			# 6 m sections near the foot, stretched to 12 m further up (far off).
			var n := maxi(1, roundi(long / (6.0 if i <= 3 else 12.0)))
			for m in n:
				# (Its upper half stands in the same haze as the mountain.)
				var into: PaletteMesher = _far if _far != null and i > 4 else self
				into.model(xf * Transform3D(Basis(bx, by, dir * (long / n / 6.0)), last + dir * (long * (m + 0.5) / n) + by * 0.45), "harbour_span")
		else:
			box(xf * Transform3D(Basis(bx, by, dir), mid), Vector3(7.0, 0.9, long + 0.3), "flag", 0)
		if i % 2 == 0 and i < spans:
			if modelled:
				model(xf * Transform3D(Basis.from_scale(Vector3(3.4 / 4.5, 3.5, 3.4 / 4.5)), q + Vector3(0, -0.5, 0)), "harbour_shaft")
			else:
				box(xf * Transform3D(Basis.IDENTITY, q + Vector3(0, -14.0, 0)), Vector3(3.4, 28.0, 3.4), "stone", 2)
		last = q
	# Golfhalla on its floating mountain (tools/blender/fleet_far.py), else
	# the wall, its gate and towers, the hall's long roof of shields in boxes.
	if _have([GOLFHALLA]):
		_far.model(xf * Transform3D(Basis.IDENTITY, last), GOLFHALLA)
		return
	var g := last + Vector3(0, 0, -30.0)
	box(xf * Transform3D(Basis.IDENTITY, g + Vector3(0, 2.0, 0)), Vector3(300.0, 56.0, 14.0), "stone", 3)
	box(xf * Transform3D(Basis.IDENTITY, g + Vector3(0, -8.0, 7.5)), Vector3(16.0, 30.0, 2.0), "dark", 2)
	for sx: float in [1.0, -1.0]:
		box(xf * Transform3D(Basis.IDENTITY, g + Vector3(sx * 18.0, 12.0, 2.0)), Vector3(14.0, 76.0, 16.0), "stone", 1)
		box(xf * Transform3D(Basis.IDENTITY, g + Vector3(sx * 150.0, 8.0, 0.0)), Vector3(20.0, 68.0, 20.0), "stone", 1)
	var hall := g + Vector3(0, 30.0, -70.0)
	box(xf * Transform3D(Basis.IDENTITY, hall), Vector3(190.0, 44.0, 70.0), "wood_dark", 1)
	for sx: float in [1.0, -1.0]:
		box(xf * Transform3D(Basis(Vector3.BACK, -sx * 0.5), hall + Vector3(sx * 50.0, 46.0, 0)), Vector3(118.0, 5.0, 78.0), "gold", 3)


## A stone slab to walk on: a box (if `drawn`: not when a model stands
## for it), its top a walk floor.
func _slab(xf: Transform3D, mid: Vector3, size: Vector3, drawn := true) -> void:
	if drawn:
		box(xf * Transform3D(Basis.IDENTITY, mid), size, "flag", 1)
	var top := mid.y + size.y / 2.0
	var quad := [xf * Vector3(mid.x - size.x / 2.0, top, mid.z + size.z / 2.0), xf * Vector3(mid.x + size.x / 2.0, top, mid.z + size.z / 2.0),
			xf * Vector3(mid.x + size.x / 2.0, top, mid.z - size.z / 2.0), xf * Vector3(mid.x - size.x / 2.0, top, mid.z - size.z / 2.0)]
	floor_faces.append_array(PackedVector3Array([quad[0], quad[2], quad[1], quad[0], quad[3], quad[2]]))


# ------------------------------------------------------------- round about

## The rest of the fleet, far off: behind and below, ahead and above.
func _far_fleet() -> void:
	if _decks.is_empty():
		return
	var a: Rect2 = plan.area
	var lo := INF
	var hi := -INF
	for d in _decks:
		lo = minf(lo, float(d.y))
		hi = maxf(hi, float(d.y))
	var made := 0
	var tries := 0
	while made < 14 and tries < 200:
		tries += 1
		var t := rng.randf()
		var z := lerpf(a.end.y + 140.0, a.position.y - 60.0, t)
		var x := a.get_center().x + rng.randf_range(50.0, 190.0) * (1.0 if rng.randf() < 0.5 else -1.0)
		var y := lerpf(lo - 16.0, hi + 14.0, t) + rng.randf_range(-6.0, 6.0)
		var clear := true
		for d in _decks:
			var p: Vector3 = d.s.pos
			if Vector2(p.x - x, p.z - z).length() < 46.0:
				clear = false
		if not clear:
			continue
		_far_ship(Transform3D(Basis(Vector3.UP, rng.randf_range(-0.25, 0.25)), Vector3(x, y, z)), rng.randf_range(2.2, 3.2), made)
		made += 1


## A longship far off (tools/blender/fleet_far.py), or a few boxes, its sail set (nobody stands on these). Bow to -Z.
func _far_ship(xf: Transform3D, s: float, number: int) -> void:
	var k := xf * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s), Vector3.ZERO)
	if _have(FAR_PARTS):
		model(k, FAR_PARTS[number % FAR_PARTS.size()])
		return
	box(k * Transform3D(Basis.IDENTITY, Vector3(0, 0.0, 0)), Vector3(2.6, 1.1, 9.0), "wood_dark", 1)
	box(k * Transform3D(Basis.IDENTITY, Vector3(0, -0.5, 0)), Vector3(1.5, 0.7, 11.0), "wood_dark", 2)
	box(k * Transform3D(Basis.IDENTITY, Vector3(0, 0.1, -5.4)), Vector3(1.5, 0.9, 2.2), "wood_dark", 1)
	box(k * Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 5.2)), Vector3(1.5, 0.9, 1.8), "wood_dark", 1)
	box(k * Transform3D(Basis(Vector3.RIGHT, -0.45), Vector3(0, 1.5, -6.6)), Vector3(0.34, 2.8, 0.34), "wood_dark", 2)
	box(k * Transform3D(Basis(Vector3.RIGHT, 0.45), Vector3(0, 1.2, 6.2)), Vector3(0.3, 2.0, 0.3), "wood_dark", 2)
	box(k * Transform3D(Basis.IDENTITY, Vector3(0, 3.4, -0.4)), Vector3(0.2, 6.0, 0.2), "wood", 1)
	var ks: Array = SHIELDS[number % SHIELDS.size()]
	box(k * Transform3D(Basis.IDENTITY, Vector3(0, 4.3, -0.55)), Vector3(4.4, 3.2, 0.08), ks[1], 0)
	for x: float in [-1.4, 0.0, 1.4]:
		box(k * Transform3D(Basis.IDENTITY, Vector3(x, 4.3, -0.6)), Vector3(0.55, 3.2, 0.06), ks[0], 1)


## Heaps of cloud standing up out of the sea of cloud below the fleet.
func _cloud_tops() -> void:
	if _decks.is_empty():
		return
	var a: Rect2 = plan.area
	var lo := INF
	for d in _decks:
		lo = minf(lo, float(d.y))
	# Far off only: close by the sky's own sea of cloud is softer than any mesh.
	var mid := a.get_center()
	for i in 18:
		var turn := TAU * (i + rng.randf_range(-0.35, 0.35)) / 18.0
		var out := maxf(a.size.x, a.size.y) / 2.0 + rng.randf_range(120.0, 260.0)
		var r := rng.randf_range(16.0, 34.0)
		var at := Vector3(mid.x + cos(turn) * out, lo - rng.randf_range(22.0, 40.0), mid.y + sin(turn) * out)
		for part in 5:
			var o := Vector3(rng.randf_range(-r, r) * 1.4, rng.randf_range(-0.2, 0.1) * r, rng.randf_range(-r, r) * 1.4) if part > 0 else Vector3.ZERO
			_puff(at + o, r * (1.0 if part == 0 else rng.randf_range(0.45, 0.8)))


## The upper half of a heap of cloud: smooth, its crown in the light, fading
## to the colour of the sea of cloud it stands in.
func _puff(at: Vector3, r: float) -> void:
	const SIDES := 12
	const ROWS := 4
	var uv := Vector2((KEYS.find("snow") + 0.5) / 32.0, 0.125)
	var point := func(i: int, j: int) -> Array:
		var up := PI / 2.0 * j / ROWS
		var a := TAU * (i % SIDES) / SIDES
		var n := Vector3(cos(a) * cos(up), sin(up), sin(a) * cos(up))
		var lump := 1.0 + 0.5 * noise.get_noise_3d(n.x * 3.0 + at.x, n.y * 3.0, n.z * 3.0 + at.z)
		return [at + Vector3(n.x, n.y * 0.55, n.z) * r * lump, Vector3(n.x * 0.6, n.y + 0.45, n.z * 0.6).normalized(),
				CLOUD_FOOT.lerp(CLOUD_CROWN, smoothstep(0.0, 0.9, n.y))]
	for i in SIDES:
		for j in ROWS:
			var q := [point.call(i, j), point.call(i + 1, j), point.call(i + 1, j + 1), point.call(i, j + 1)]
			for k: int in ([0, 1, 2] if j == ROWS - 1 else [0, 1, 2, 0, 2, 3]):
				main_st.set_color(q[k][2])
				main_st.set_normal(q[k][1])
				main_st.set_uv(uv)
				main_st.set_uv2(Vector2.ZERO)
				main_st.add_vertex(q[k][0])
			tris += 1 if j == ROWS - 1 else 2
