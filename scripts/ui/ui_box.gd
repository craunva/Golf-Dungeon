class_name UIBox
extends StyleBox
## The drawn boxes of the menus and cards (Casey, 2026-12-24: more stylized,
## lightly viking, medium mini-golf). Drawn as shapes, not pictures, so they
## stay sharp at any size and on the VR boards, and every one is cut a little
## differently.
##   FELT   a panel: a mown green inside four timber rails with crossed ends
##   PLANK  a button: a painted or bare board (see `look`)
##   PAPER  a scorecard
##   GROOVE a text field or a slider's track, cut into the green

enum Kind { FELT, PLANK, PAPER, GROOVE }

const FELT_DARK := Color("#173528")
const FELT_LINE := Color("#1f4433")
const RAIL := Color("#7a5034")
const RAIL_END := Color("#a3754c")
const INK := Color("#1c130d")
const PAPER := Color("#efe4c8")
## A plank's face by look.
const WOOD := {
	"normal": Color("#76503a"), "hover": Color("#9a6c48"), "pressed": Color("#e9b440"),
	"disabled": Color("#3e3d33"), "red": Color("#b5402f"), "red_hover": Color("#d5563f"),
}
const RAIL_W := 9.0
const OVERHANG := 4.0

var kind := Kind.PLANK
var look := "normal"
## Bright edge: the pointer or the keyboard is on it, or it is picked.
var lit := false
var alpha := 1.0
var seed_text := ""


static func make(k: Kind, margin: Vector2, seed_with := "", l := "normal", is_lit := false) -> UIBox:
	var b := UIBox.new()
	b.kind = k
	b.look = l
	b.lit = is_lit
	b.seed_text = seed_with
	b.content_margin_left = margin.x
	b.content_margin_right = margin.x
	b.content_margin_top = margin.y
	b.content_margin_bottom = margin.y
	return b


func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	if rect.size.x < 4.0 or rect.size.y < 4.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed_text) + int(rect.size.y)
	_begin()
	match kind:
		Kind.FELT: _felt(rect, rng)
		Kind.PLANK: _plank(rect, rng)
		Kind.PAPER: _paper(rect, rng)
		Kind.GROOVE: _groove(rect)
	_flush(to_canvas_item)


# Every shape of a box goes into one list of triangles and is drawn in one
# call: drawn one by one, a VR board of buttons took over 300 calls.
static var _pts := PackedVector2Array()
static var _cols := PackedColorArray()
static var _tris := PackedInt32Array()
const SOFT := 0.6   # width of the faded edge that stands in for antialiasing


static func _begin() -> void:
	_pts.clear()
	_cols.clear()
	_tris.clear()


static func _flush(ci: RID) -> void:
	if not _tris.is_empty():
		RenderingServer.canvas_item_add_triangle_array(ci, _tris, _pts, _cols)


static func _poly(pts: PackedVector2Array, c: Color) -> void:
	var tris := Geometry2D.triangulate_polygon(pts)
	var at := _pts.size()
	_pts.append_array(pts)
	for i in pts.size():
		_cols.append(c)
	for i in tris:
		_tris.append(at + i)


static func _rect(r: Rect2, c: Color) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var at := _pts.size()
	_pts.append_array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	_cols.append_array([c, c, c, c])
	_tris.append_array([at, at + 1, at + 2, at, at + 2, at + 3])


static func _line(a: Vector2, b: Vector2, c: Color, w: float) -> void:
	if a.is_equal_approx(b):
		return
	var n := (b - a).normalized().orthogonal()
	var half := maxf(w * 0.5 - SOFT * 0.5, 0.05)
	var clear := Color(c, 0.0)
	var at := _pts.size()
	for k in [[half + SOFT, clear], [half, c], [-half, c], [-half - SOFT, clear]]:
		_pts.append_array([a + n * k[0], b + n * k[0]])
		_cols.append_array([k[1], k[1]])
	for k in 3:
		var i := at + k * 2
		_tris.append_array([i, i + 1, i + 3, i, i + 3, i + 2])


static func _dot(at: Vector2, r: float, c: Color) -> void:
	var pts := PackedVector2Array()
	for i in 12:
		pts.append(at + Vector2.from_angle(TAU * i / 12.0) * r)
	_poly(pts, c)


static func _edge(pts: PackedVector2Array, c: Color, w: float) -> void:
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var over := (b - a).normalized() * w * 0.25   # closes the corners
		_line(a - over, b + over, c, w)


## A box with hand-cut sides: each side wanders by up to `wob`, corners are
## clipped by up to `chip`.
static func _cut(r: Rect2, rng: RandomNumberGenerator, wob: float, chip: float, step := 70.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var c := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		var a: Vector2 = c[i]
		var b: Vector2 = c[(i + 1) % 4]
		var d := (b - a).normalized()
		var inward := Vector2(-d.y, d.x)
		var run := a.distance_to(b)
		var from := rng.randf_range(0.3, 1.0) * chip
		var to := run - rng.randf_range(0.3, 1.0) * chip
		pts.append(a + d * from + inward * rng.randf() * wob * 0.5)
		for k in range(1, maxi(1, int(run / step))):
			pts.append(a + d * (step * k + rng.randf_range(-12, 12)) + inward * rng.randf() * wob)
		pts.append(a + d * to + inward * rng.randf() * wob * 0.5)
	return pts


static func _moved(pts: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	return Transform2D(0.0, by) * pts


## Long broken lines along a board.
static func _grain(r: Rect2, rng: RandomNumberGenerator, c: Color, upright := false) -> void:
	var along := r.size.y if upright else r.size.x
	var across := r.size.x if upright else r.size.y
	for i in maxi(1, int(across / 9.0)):
		var y := (i + rng.randf_range(0.25, 0.8)) * 9.0
		if y > across - 2.0:
			continue
		var x := rng.randf_range(2.0, along * 0.3)
		while x < along - 10.0:
			var n := rng.randf_range(24.0, 90.0)
			var a := Vector2(x, y)
			var b := Vector2(minf(x + n, along - 4.0), y + rng.randf_range(-1.2, 1.2))
			if upright:
				a = Vector2(a.y, a.x)
				b = Vector2(b.y, b.x)
			_line(r.position + a, r.position + b, c, 1.0)
			x += n + rng.randf_range(12.0, 60.0)


func _plank(rect: Rect2, rng: RandomNumberGenerator) -> void:
	var face: Color = WOOD.get(look, WOOD.normal)
	var down := look == "pressed"
	var lip := 0.0 if down or look == "disabled" else 3.0
	var r := Rect2(rect.position + Vector2(1, 1 + (2.0 if down else 0.0)), rect.size - Vector2(2, 2 + 3.0))
	var pts := _cut(r, rng, 1.6, 4.0)
	if lip > 0.0:
		_poly(_moved(pts, Vector2(0, lip)), face.darkened(0.55))
		_edge(_moved(pts, Vector2(0, lip)), INK, 1.5)
	_poly(pts, face)
	_grain(r.grow(-3), rng, Color(face.darkened(0.45), 0.4))
	_line(r.position + Vector2(6, 2.5), Vector2(r.end.x - 6, r.position.y + 2.5), Color(face.lightened(0.35), 0.55), 1.5)
	_edge(pts, Color("#ffe9a8") if lit else INK, 2.0 if lit else 1.5)


func _felt(rect: Rect2, rng: RandomNumberGenerator) -> void:
	var w := RAIL_W
	var o := OVERHANG
	var inner := rect.grow(-(o + w * 0.5))
	_rect(inner, Color(FELT_DARK, alpha))
	# Mown in stripes, like a green.
	var band := 46.0
	var x := inner.position.x + band
	while x < inner.end.x:
		_rect(Rect2(x, inner.position.y, minf(band, inner.end.x - x), inner.size.y), Color(FELT_LINE, alpha * 0.75))
		x += band * 2.0
	# The rails' shade on the green.
	for i in 3:
		var s := inner.grow(-(w * 0.5 + 1.5 + i * 2.0))
		_rect(Rect2(s.position, Vector2(s.size.x, 2.0)), Color(0, 0, 0, 0.28 - i * 0.08))
	# Uprights first, then the top and bottom rail over them, ends crossing.
	for left in [true, false]:
		var bx := rect.position.x + o if left else rect.end.x - o - w
		_beam(Rect2(bx, rect.position.y, w, rect.size.y), rng, true)
	for top in [true, false]:
		var by := rect.position.y + o if top else rect.end.y - o - w
		_beam(Rect2(rect.position.x, by, rect.size.x, w), rng, false)
		for left in [true, false]:   # the pegs that hold the corners
			var at := Vector2(rect.position.x + o + w * 0.5 if left else rect.end.x - o - w * 0.5, by + w * 0.5)
			_dot(at, 2.6, INK)
			_dot(at + Vector2(-0.6, -0.6), 1.3, Color("#c9a77a"))
	if rect.size.x > 240.0:
		_carving(Vector2(rect.get_center().x, rect.position.y + o + w * 0.5))


func _beam(r: Rect2, rng: RandomNumberGenerator, upright: bool) -> void:
	var c := RAIL.lerp(RAIL_END, rng.randf_range(0.0, 0.25))
	var pts := _cut(r, rng, 1.4, 1.8, 90.0)
	_poly(pts, c)
	_grain(r.grow(-1), rng, Color(c.darkened(0.5), 0.45), upright)
	var hi := Color(c.lightened(0.3), 0.6)
	if upright:
		_line(r.position + Vector2(2, 4), Vector2(r.position.x + 2, r.end.y - 4), hi, 1.2)
	else:
		_line(r.position + Vector2(4, 2), Vector2(r.end.x - 4, r.position.y + 2), hi, 1.2)
	_edge(pts, INK, 1.4)


## A short run of knife cuts in the middle of the top rail.
func _carving(at: Vector2) -> void:
	for i in range(-4, 5):
		var x := at.x + i * 8.0
		var up := 2.6 if i % 2 == 0 else -2.6
		_line(Vector2(x - 4.0, at.y + up), Vector2(x + 4.0, at.y - up), Color("#e7c98f"), 1.6)


func _paper(rect: Rect2, rng: RandomNumberGenerator) -> void:
	var r := Rect2(rect.position + Vector2(1, 1), rect.size - Vector2(4, 5))
	var pts := _cut(r, rng, 2.2, 5.0, 34.0)
	_poly(_moved(pts, Vector2(2.5, 3.5)), Color(0, 0, 0, 0.35 * alpha))
	_poly(pts, Color(PAPER, alpha))
	# A little darker toward the bottom, where it has been held.
	for i in 3:
		var h := 7.0 - i * 2.0
		_rect(Rect2(r.position.x + 4, r.end.y - h - 2, r.size.x - 8, h), Color(0.45, 0.32, 0.15, 0.05))
	_edge(pts, Color("#8d7a55"), 1.3)


func _groove(rect: Rect2) -> void:
	_rect(rect, Color("#0e2219"))
	_rect(Rect2(rect.position, Vector2(rect.size.x, 2.0)), Color(0, 0, 0, 0.5))
	var pts := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
	_edge(pts, Color("#ffd978") if lit else Color("#4c6b52"), 1.6 if lit else 1.2)
