class_name SnowField
extends RefCounted
## Fresh snow on a hole: the gimmick of the bonus chapter "The Longest Night"
## (Casey, 2026-12-20). Snow lies on parts of the green (HoleData.snow). A ball
## rolling through fresh snow is slowed BallPhysics.SNOW_DRAG times as hard as
## on felt and ploughs a track of packed snow; packed snow rolls like felt.
## Tracks stay for the rest of the hole and every golfer shares them.
##
## Snow only ever adds drag. It never steers the ball and a track has no
## walls: felt speed, bounces, the cup and the swing are untouched, and a hole
## with no snow never makes a SnowField at all.
##
## This is plain data (no nodes): a mask over the snow's bounding box, two
## bytes a texel: how much snow lies there (128 and up counts as snow) and how
## packed it is (128 and up counts as a track). GolfBall asks it for drag and
## ploughs it; SnowLayer draws it; HolePlanner only uses the rectangles
## (rects_of), as if every flake were fresh.

## One texel of the mask (m): an eighth of a small-floor square.
const TEXEL := Sculpt.Q / 8.0
## Empty mask kept round the snow (m), so tracks and edges never touch the border.
const MARGIN := 0.25
## The snow's edge wanders up to this far (m) outside its rectangle, never
## inside it, so a rectangle is always fully covered and drifts don't look ruled.
const EDGE_WOBBLE := 0.07
const WOBBLE_SCALE := 0.21   # metres per wobble
## A bad file cannot ask for a mask bigger than this many texels.
const MAX_TEXELS := 1 << 22

## Hole metres (x, z) of the mask's first texel corner.
var origin := Vector2.ZERO
## Mask size in texels.
var size := Vector2i.ZERO
## size.x * size.y * 2 bytes: [snow, packed] per texel, row by row along z.
var data := PackedByteArray()
## Goes up whenever the mask changes (SnowLayer redraws when it differs).
var rev := 0
## The snow as laid, for reset().
var _laid := PackedByteArray()
## Circles kept clear whatever lands on them (the cup, pipe mouths): [x, z, radius].
var _cuts: Array[Vector3] = []


## The hole's snow, or null when it has none. `whole` makes the mask cover
## `area` (hole metres) even where no snow lies yet, for holes where snow can
## be laid during play (cover()).
static func from_hole(h: HoleData, whole := false, area := Rect2()) -> SnowField:
	var rects := rects_of(h)
	if rects.is_empty() and not whole:
		return null
	var box := area
	for r in rects:
		box = r if box.size == Vector2.ZERO else box.merge(r)
	if box.size.x <= 0.0 or box.size.y <= 0.0:
		return null
	box = box.grow(MARGIN + EDGE_WOBBLE)
	var f := SnowField.new()
	f.origin = (box.position / TEXEL).floor() * TEXEL
	f.size = Vector2i(ceili((box.end.x - f.origin.x) / TEXEL), ceili((box.end.y - f.origin.y) / TEXEL))
	if f.size.x * f.size.y > MAX_TEXELS:
		push_warning("Snow covers too much of this hole; left out")
		return null
	f.data.resize(f.size.x * f.size.y * 2)
	# Which small-floor squares have snow, with a ring of empty ones round them.
	var c0 := Vector2i((box.position / Sculpt.Q).floor()) - Vector2i.ONE
	var cn := Vector2i((box.end / Sculpt.Q).ceil()) + Vector2i.ONE - c0
	var occ := PackedByteArray()
	occ.resize(cn.x * cn.y)
	for r in rects:
		var a := Vector2i((r.position / Sculpt.Q).round()) - c0
		var b := Vector2i((r.end / Sculpt.Q).round()) - c0
		for z in range(a.y, b.y):
			for x in range(a.x, b.x):
				occ[z * cn.x + x] = 1
	for r in rects:
		f._lay_rect(r, occ, c0, cn.x)
	f._laid = f.data.duplicate()
	return f


## HoleData.snow as rectangles in hole metres.
static func rects_of(h: HoleData) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for e in h.snow:
		out.append(Rect2(float(e.x) * Sculpt.Q, float(e.z) * Sculpt.Q, float(e.w) * Sculpt.Q, float(e.d) * Sculpt.Q))
	return out


## HoleData.snow turned by quarter turns about the hole's origin, the way
## HoleEdit.rotate_clip turns small floor: a point (x, z) goes to (z, -x).
static func turned(snow: Array[Dictionary], quarter_turns: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in snow:
		var r := {"x": int(e.x), "z": int(e.z), "w": int(e.w), "d": int(e.d)}
		for k in posmod(quarter_turns, 4):
			r = {"x": r.z, "z": -(r.x + r.w), "w": r.d, "d": r.w}
		out.append(r)
	return out


## Is p inside any of the rectangles? (The planner's view of the snow.)
static func in_rects(rects: Array[Rect2], p: Vector2) -> bool:
	for r in rects:
		if r.has_point(p):
			return true
	return false


## Lays one rectangle of snow. Its edge is drawn from `occ` (which small-floor
## squares have snow; `c0` is the first one, `stride` squares a row), blended
## between square centres, so a straight side stays where it is while a
## stepped side (a round drift saved as rows of squares) comes out as one
## smooth line, with corners rounded by a few centimetres.
func _lay_rect(r: Rect2, occ: PackedByteArray, c0: Vector2i, stride: int) -> void:
	var reach := EDGE_WOBBLE + TEXEL
	var x0 := maxi(0, floori((r.position.x - reach - origin.x) / TEXEL))
	var x1 := mini(size.x - 1, ceili((r.end.x + reach - origin.x) / TEXEL))
	var z0 := maxi(0, floori((r.position.y - reach - origin.y) / TEXEL))
	var z1 := mini(size.y - 1, ceili((r.end.y + reach - origin.y) / TEXEL))
	for tz in range(z0, z1 + 1):
		var pz := origin.y + (tz + 0.5) * TEXEL
		var gz := pz / Sculpt.Q - 0.5 - c0.y
		var iz := floori(gz)
		var fz := gz - iz
		var row := tz * size.x * 2
		var o0 := iz * stride
		var o1 := o0 + stride
		for tx in range(x0, x1 + 1):
			var i := row + tx * 2
			if data[i] == 255:
				continue
			var px := origin.x + (tx + 0.5) * TEXEL
			var gx := px / Sculpt.Q - 0.5 - c0.x
			var ix := floori(gx)
			var fx := gx - ix
			var n := occ[o0 + ix] + occ[o0 + ix + 1] + occ[o1 + ix] + occ[o1 + ix + 1]
			if n == 0:
				continue
			var v := 255
			if n < 4:
				var s := lerpf(lerpf(occ[o0 + ix], occ[o0 + ix + 1], fx), lerpf(occ[o1 + ix], occ[o1 + ix + 1], fx), fz)
				var d := (s - 0.5) * Sculpt.Q   # about how far inside the edge (m)
				if d < TEXEL:
					# Near or past the edge: the drift's wobbly fringe, soft over a texel.
					var w := d + EDGE_WOBBLE * _wobble(Vector2(px, pz))
					v = clampi(roundi((0.5 + w / (2.0 * TEXEL)) * 255.0), 0, 255)
			if v > data[i]:
				data[i] = v


## Smooth noise 0..1 from a point (value noise on a WOBBLE_SCALE grid).
static func _wobble(p: Vector2) -> float:
	var q := p / WOBBLE_SCALE
	var c := q.floor()
	var f := q - c
	f = f * f * (Vector2(3, 3) - 2.0 * f)
	var a := _hash(c)
	var b := _hash(c + Vector2(1, 0))
	var cc := _hash(c + Vector2(0, 1))
	var d := _hash(c + Vector2(1, 1))
	return lerpf(lerpf(a, b, f.x), lerpf(cc, d, f.x), f.y)


static func _hash(c: Vector2) -> float:
	var n := int(c.x) * 374761393 + int(c.y) * 668265263
	n = (n ^ (n >> 13)) * 1274126177
	return float((n ^ (n >> 16)) & 0xFFFF) / 65535.0


func _index(p: Vector2) -> int:
	var tx := floori((p.x - origin.x) / TEXEL)
	var tz := floori((p.y - origin.y) / TEXEL)
	if tx < 0 or tz < 0 or tx >= size.x or tz >= size.y:
		return -1
	return (tz * size.x + tx) * 2


## The mask's area in hole metres.
func bounds() -> Rect2:
	return Rect2(origin, Vector2(size) * TEXEL)


## Does snow (fresh or packed) lie at p (hole metres, x and z)?
func has_snow(p: Vector2) -> bool:
	var i := _index(p)
	return i >= 0 and data[i] >= 128


## Is the snow at p fresh, so that it drags on a ball?
func is_fresh(p: Vector2) -> bool:
	var i := _index(p)
	return i >= 0 and data[i] >= 128 and data[i + 1] < 128


## How much fresh snow a ball at p rolling along dir is pushing into, 0..1:
## three points across its front, just past its own track. 1 in untouched
## snow, 0 on felt or along a track, in between along a track's edge.
func fresh_ahead(p: Vector2, dir: Vector2) -> float:
	if dir.length_squared() < 1e-8:
		return 0.0
	var lead := p + dir * (BallPhysics.SNOW_TRACK_RADIUS + TEXEL * 1.5)
	var side := Vector2(-dir.y, dir.x) * (BallPhysics.SNOW_TRACK_RADIUS * 0.6)
	var n := 0
	for q in [lead, lead + side, lead - side]:
		if is_fresh(q):
			n += 1
	return n / 3.0


## Pack the snow round p (a ball ploughing through). True if anything changed.
func pack(p: Vector2, radius := BallPhysics.SNOW_TRACK_RADIUS) -> bool:
	var b := bounds()
	if p.x < b.position.x - radius or p.y < b.position.y - radius or p.x > b.end.x + radius or p.y > b.end.y + radius:
		return false
	var changed := false
	var x0 := maxi(0, floori((p.x - radius - origin.x) / TEXEL))
	var x1 := mini(size.x - 1, floori((p.x + radius - origin.x) / TEXEL))
	var z0 := maxi(0, floori((p.y - radius - origin.y) / TEXEL))
	var z1 := mini(size.y - 1, floori((p.y + radius - origin.y) / TEXEL))
	for tz in range(z0, z1 + 1):
		for tx in range(x0, x1 + 1):
			var i := (tz * size.x + tx) * 2
			if data[i] == 0:
				continue
			var c := origin + (Vector2(tx, tz) + Vector2(0.5, 0.5)) * TEXEL
			# Solid in the middle, soft over the last texel of the radius.
			var v := clampi(roundi((radius - c.distance_to(p)) / TEXEL * 255.0 + 128.0), 0, 255)
			if v > data[i + 1]:
				data[i + 1] = v
				changed = true
	if changed:
		rev += 1
	return changed


## Pack a straight run from a to b (another golfer's ball between two of the
## positions it sent).
func pack_line(a: Vector2, b: Vector2, radius := BallPhysics.SNOW_TRACK_RADIUS) -> bool:
	var n := maxi(1, ceili(a.distance_to(b) / TEXEL))
	var changed := false
	for k in n + 1:
		changed = pack(a.lerp(b, float(k) / n), radius) or changed
	return changed


## Lay fresh snow in a circle (a snowball landing): it covers felt and tracks
## alike. Only inside the mask (see from_hole's `whole`).
func cover(p: Vector2, radius: float) -> void:
	var x0 := maxi(0, floori((p.x - radius - origin.x) / TEXEL))
	var x1 := mini(size.x - 1, floori((p.x + radius - origin.x) / TEXEL))
	var z0 := maxi(0, floori((p.y - radius - origin.y) / TEXEL))
	var z1 := mini(size.y - 1, floori((p.y + radius - origin.y) / TEXEL))
	for tz in range(z0, z1 + 1):
		for tx in range(x0, x1 + 1):
			var c := origin + (Vector2(tx, tz) + Vector2(0.5, 0.5)) * TEXEL
			var w := radius - c.distance_to(p) + EDGE_WOBBLE * (_wobble(c) - 0.5)
			var v := clampi(roundi((0.5 + w / (2.0 * TEXEL)) * 255.0), 0, 255)
			var i := (tz * size.x + tx) * 2
			if v > data[i]:
				data[i] = v
			if v >= 128:
				data[i + 1] = 0
	for c in _cuts:
		if Vector2(c.x, c.y).distance_to(p) <= radius + c.z + EDGE_WOBBLE + TEXEL:
			_cut(Vector2(c.x, c.y), c.z)
	rev += 1


## Take the snow away in a circle (the cup and pipe mouths stay clear).
func clear_disc(p: Vector2, radius: float) -> void:
	_cuts.append(Vector3(p.x, p.y, radius))
	_cut(p, radius)
	rev += 1
	_laid = data.duplicate()


func _cut(p: Vector2, radius: float) -> void:
	var x0 := maxi(0, floori((p.x - radius - origin.x) / TEXEL))
	var x1 := mini(size.x - 1, floori((p.x + radius - origin.x) / TEXEL))
	var z0 := maxi(0, floori((p.y - radius - origin.y) / TEXEL))
	var z1 := mini(size.y - 1, floori((p.y + radius - origin.y) / TEXEL))
	for tz in range(z0, z1 + 1):
		for tx in range(x0, x1 + 1):
			var c := origin + (Vector2(tx, tz) + Vector2(0.5, 0.5)) * TEXEL
			var v := clampi(roundi((0.5 + (c.distance_to(p) - radius) / (2.0 * TEXEL)) * 255.0), 0, 255)
			var i := (tz * size.x + tx) * 2
			if v < data[i]:
				data[i] = v


## Every track gone: the snow as it was laid (a hole started over).
func reset() -> void:
	data = _laid.duplicate()
	rev += 1


## How many texels of snow are packed (tests, and telling two masks apart).
func packed_texels() -> int:
	var n := 0
	for i in range(0, data.size(), 2):
		if data[i] >= 128 and data[i + 1] >= 128:
			n += 1
	return n


## The mask as an RG8 image for the snow shader (R snow, G packed).
func image() -> Image:
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RG8, data)
