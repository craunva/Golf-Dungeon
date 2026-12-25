class_name UIBox
extends StyleBox
## The drawn boxes of the menus and cards: carved oak, cut from one rendered
## picture (assets/ui/oak.png, tools/blender/ui_oak.py) so they keep their
## detail at any size, and no two boards show the same grain.
##   PANEL  oak boards inside a knotwork frame with iron corners
##   PLANK  a button: a planed board (see `look`)
##   PAPER  a scorecard, vellum
##   GROOVE a text field or a slider's track, cut into the wood

enum Kind { PANEL, PLANK, PAPER, GROOVE }

const INK := Color("#1c130d")
const PAPER := Color("#efe4c8")

var kind := Kind.PLANK
## "normal", "hover", "pressed", "disabled", "red" or "red_hover".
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
	_fill(rect, rng)
	_flush(to_canvas_item)


# Every shape of a box goes into one list of triangles and is drawn in one
# call: drawn one by one, a VR board of buttons took over 300 calls.
static var _pts := PackedVector2Array()
static var _cols := PackedColorArray()
static var _tris := PackedInt32Array()
static var _uvs := PackedVector2Array()
const SHEET := Vector2(2048, 1024)
const WHITE := Vector2(2000, 20) / SHEET   # a plain spot of oak.png, for untextured shapes
const SOFT := 0.6   # width of the faded edge that stands in for antialiasing


static func _begin() -> void:
	_pts.clear()
	_cols.clear()
	_tris.clear()
	_uvs.clear()


static func _flush(ci: RID) -> void:
	if _tris.is_empty():
		return
	while _uvs.size() < _pts.size():
		_uvs.append(WHITE)
	RenderingServer.canvas_item_add_triangle_array(ci, _tris, _pts, _cols, _uvs, PackedInt32Array(), PackedFloat32Array(), UIStyle.oak_sheet().get_rid())


## A piece of the oak sheet, `src` in its pixels. `c2` tints the right side.
static func _piece(dst: Rect2, src: Rect2, c := Color.WHITE, c2 := c) -> void:
	if dst.size.x <= 0.0 or dst.size.y <= 0.0:
		return
	while _uvs.size() < _pts.size():
		_uvs.append(WHITE)
	_rect(dst, c)
	var n := _cols.size()
	_cols[n - 3] = c2
	_cols[n - 2] = c2
	var a := src.position / SHEET
	var b := src.end / SHEET
	_uvs.append_array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])


## `src` cut in nine: its rim `m` pixels wide keeps its size, the rest stretches.
static func _nine(dst: Rect2, src: Rect2, m: Vector2, c := Color.WHITE) -> void:
	var dm := Vector2(minf(m.x * 0.5, dst.size.x * 0.5), minf(m.y * 0.5, dst.size.y * 0.5))
	var dx := [dst.position.x, dst.position.x + dm.x, dst.end.x - dm.x, dst.end.x]
	var dy := [dst.position.y, dst.position.y + dm.y, dst.end.y - dm.y, dst.end.y]
	var sx := [src.position.x, src.position.x + m.x, src.end.x - m.x, src.end.x]
	var sy := [src.position.y, src.position.y + m.y, src.end.y - m.y, src.end.y]
	for j in 3:
		for i in 3:
			_piece(Rect2(dx[i], dy[j], dx[i + 1] - dx[i], dy[j + 1] - dy[j]), Rect2(sx[i], sy[j], sx[i + 1] - sx[i], sy[j + 1] - sy[j]), c)


## A shade over `r`, `a` dark at one side fading to nothing at the other.
static func _shade(r: Rect2, from_left: float, from_top: float, a: float) -> void:
	_rect(r, Color(0, 0, 0, a))
	var n := _cols.size()
	var clear := Color(0, 0, 0, 0)
	# Corners in order: top left, top right, bottom right, bottom left.
	for k in ([1, 2] if from_left > 0.0 else ([0, 3] if from_left < 0.0 else ([2, 3] if from_top > 0.0 else [0, 1]))):
		_cols[n - 4 + k] = clear


const ROWS := {"normal": 0, "hover": 1, "pressed": 2, "red": 3, "red_hover": 4, "disabled": 0}


func _fill(rect: Rect2, rng: RandomNumberGenerator) -> void:
	match kind:
		Kind.PANEL:
			_panel(rect)
		Kind.PLANK:
			var w := clampf(rect.size.x * 2.0, 60.0, 600.0)
			var tint := Color(0.62, 0.6, 0.58, 0.75) if look == "disabled" else Color.WHITE.darkened(rng.randf() * 0.12)
			var y := int(ROWS.get(look, 0)) * 96.0
			# Its ends from the ends of the board, its middle from anywhere along it.
			var cut := 16.0
			var from := 1024.0 + cut + rng.randf() * (600.0 - w)
			_nine(Rect2(rect.position, Vector2(cut * 0.5, rect.size.y)), Rect2(1024, y, cut, 88), Vector2(0, 18), tint)
			_nine(Rect2(rect.position + Vector2(cut * 0.5, 0), Vector2(rect.size.x - cut, rect.size.y)), Rect2(from, y, w - cut * 2.0, 88), Vector2(0, 18), tint)
			_nine(Rect2(Vector2(rect.end.x - cut * 0.5, rect.position.y), Vector2(cut * 0.5, rect.size.y)), Rect2(1624 - cut, y, cut, 88), Vector2(0, 18), tint)
		Kind.PAPER:
			_nine(rect.grow_individual(3, 3, 3, 3), Rect2(1536, 544, 448, 448), Vector2(40, 40), Color(1, 1, 1, alpha))
		Kind.GROOVE:
			_rect(rect, Color(0.035, 0.022, 0.014, 0.85))
			_shade(Rect2(rect.position, Vector2(rect.size.x, minf(6.0, rect.size.y))), 0, 1, 0.6)
			var c := Color("#c79d57") if lit else Color("#6b5233", 0.8)
			var pts := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
			_edge(pts, c, 1.2)


const RIM := 22.0      # the carved frame's width
const CORNER := 56.0   # the iron straps, from the corner


func _panel(rect: Rect2) -> void:
	var inner := rect.grow(-RIM + 2.0)
	_rect(inner, Color(0.03, 0.02, 0.014, alpha))   # behind the gaps between the boards
	var y := inner.position.y
	while y < inner.end.y:
		var h := minf(400.0, inner.end.y - y)
		var x := inner.position.x
		while x < inner.end.x:
			var w := minf(400.0, inner.end.x - x)
			_piece(Rect2(x, y, w, h), Rect2(112, 113, w * 2.0, h * 2.0 - 2.0), Color(0.68, 0.65, 0.62, alpha))
			x += 400.0
		y += 400.0
	# The frame stands proud and the light comes from the top left.
	_shade(Rect2(inner.position, Vector2(inner.size.x, 16)), 0, 1, 0.6)
	_shade(Rect2(inner.position, Vector2(14, inner.size.y)), 1, 0, 0.55)
	_shade(Rect2(inner.end.x - 34, inner.position.y, 34, inner.size.y), -1, 0, 0.28)
	_shade(Rect2(inner.position.x, inner.end.y - 40, inner.size.x, 40), 0, -1, 0.3)
	var k := minf(CORNER, minf(rect.size.x, rect.size.y) * 0.5)
	# The plait is fitted in whole turns of 30 units, at most 12 a piece.
	for upright in [false, true]:
		var run := (rect.size.y if upright else rect.size.x) - k * 2.0
		if run <= 1.0:
			continue
		var turns := maxi(1, roundi(run / 30.0))
		var step := run / turns
		var done := 0
		while done < turns:
			var n := mini(12, turns - done)
			var at := k + done * step
			if upright:
				_piece(Rect2(rect.position.x, rect.position.y + at, 24, n * step), Rect2(0, 112, 48, n * 60))
				_piece(Rect2(rect.end.x - 24, rect.position.y + at, 24, n * step), Rect2(976, 112, 48, n * 60))
			else:
				_piece(Rect2(rect.position.x + at, rect.position.y, n * step, 24), Rect2(112, 0, n * 60, 48))
				_piece(Rect2(rect.position.x + at, rect.end.y - 24, n * step, 24), Rect2(112, 976, n * 60, 48))
			done += n
	for sx in 2:
		for sy in 2:
			_piece(Rect2(rect.end.x - k if sx else rect.position.x, rect.end.y - k if sy else rect.position.y, k, k),
					Rect2(1024 - k * 2 if sx else 0.0, 1024 - k * 2 if sy else 0.0, k * 2, k * 2))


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


static func _edge(pts: PackedVector2Array, c: Color, w: float) -> void:
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var over := (b - a).normalized() * w * 0.25   # closes the corners
		_line(a - over, b + over, c, w)


## A box with hand-cut sides: each side wanders by up to `wob`, corners are
## clipped by up to `chip`.
## Long broken lines along a board.
## A short run of knife cuts in the middle of the top rail.
