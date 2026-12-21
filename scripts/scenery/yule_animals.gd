class_name YuleAnimals
extends RefCounted
## The forest animals of the Christmas bonus chapter "The Longest Night", as
## painted cardboard cutouts (Casey, 2026-12-20: "these can be cardboard
## cutouts I think and simply placed in the forest"). Scenery only: nothing
## here collides, fights or moves. The pictures are described and painted the
## same way as the enemy cutouts (Cutout: shapes on a 128-wide grid, a
## cardboard margin, a dark outline, flat paint).
##
## ForestBuilder stands one or two on the foot of the ridge round a green
## (`board`); tools/make_yule_animals.gd draws the contact sheet.

## kind -> [grid height, width in metres].
const KINDS := {
	"reindeer_standing": [152, 1.45],
	"reindeer_grazing": [136, 1.45],
	"fox": [116, 0.8],
	"owl": [212, 0.62],
}

const BROWN := Color(0.56, 0.39, 0.25)
const BROWN_DARK := Color(0.36, 0.25, 0.17)
const CREAM := Color(0.92, 0.87, 0.76)
const ANTLER := Color(0.8, 0.7, 0.52)
const RED := Color(0.78, 0.16, 0.14)
const GOLD := Color(0.93, 0.76, 0.3)
const BLACK := Color(0.1, 0.09, 0.1)
const FOX := Color(0.87, 0.46, 0.17)
const FOX_DARK := Color(0.25, 0.17, 0.14)
const WHITE := Color(0.96, 0.95, 0.92)
const OWL := Color(0.52, 0.42, 0.33)
const OWL_DARK := Color(0.37, 0.29, 0.23)
const YELLOW := Color(0.98, 0.82, 0.25)
const ORANGE := Color(0.92, 0.55, 0.16)
const SNOW := Color(0.93, 0.95, 0.98)


static var _materials := {}


## An animal as a board standing on its own origin, the picture on both
## sides. Main thread (it makes a texture, kept for the next board).
static func board(kind: String) -> MeshInstance3D:
	if not _materials.has(kind):
		var img := paint(kind)
		img.generate_mipmaps()
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = ImageTexture.create_from_image(img)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.5
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.roughness = 1.0
		_materials[kind] = mat
	var w := float(KINDS[kind][1])
	var h := w * float(KINDS[kind][0]) / 128.0
	var quad := QuadMesh.new()
	quad.size = Vector2(w, h)
	quad.center_offset = Vector3(0, h / 2.0, 0)
	quad.material = _materials[kind]
	var mi := MeshInstance3D.new()
	mi.name = "Animal_" + kind
	mi.mesh = quad
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## The front picture of an animal (RGBA, clear where the board is cut away).
static func paint(kind: String) -> Image:
	var k := float(Cutout.PAINT_SCALE)
	var img := Image.create(int(128 * k), int(int(KINDS[kind][0]) * k), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var shapes := _shapes(kind)
	for s in shapes:
		if s.get("body", false):
			Cutout._paint(img, s, 6.0, Cutout.CARD)
	for s in shapes:
		if s.get("body", false):
			Cutout._paint(img, s, 2.0, BLACK)
	for s in shapes:
		Cutout._paint(img, s, 0.0, s.col)
	return img


static func _e(c: Vector2, r: Vector2, col: Color, body := false) -> Dictionary:
	return {"t": "ellipse", "c": c, "r": r, "col": col, "body": body}


static func _l(a: Vector2, b: Vector2, w: float, col: Color, body := false) -> Dictionary:
	return {"t": "line", "a": a, "b": b, "w": w, "col": col, "body": body}


static func _t(y0: float, y1: float, cx: float, w0: float, w1: float, col: Color, body := false) -> Dictionary:
	return {"t": "trap", "y0": y0, "y1": y1, "cx": cx, "w0": w0, "w1": w1, "col": col, "body": body}


## Antlers from the crown `at`, leaning the way the head looks (`lean` -1
## forward and down for a grazing head, 0 upright).
static func _antlers(at: Vector2, lean: float) -> Array:
	var out := []
	var up := Vector2(0.18, -1.0).rotated(lean * 1.0)
	var across := Vector2(up.y, -up.x)
	for i in 2:
		var o := at + Vector2(6.0 * i, 1.5 * i)
		var col := ANTLER if i == 0 else ANTLER.darkened(0.18)
		var tip := o + up * 30.0
		out.append(_l(o, o + up * 16.0 - across * 2.0, 4.0, col, true))
		out.append(_l(o + up * 16.0 - across * 2.0, tip, 3.5, col, true))
		out.append(_l(o + up * 9.0, o + up * 15.0 + across * 10.0, 3.0, col, true))
		out.append(_l(o + up * 18.0, o + up * 27.0 - across * 9.0, 3.0, col, true))
		out.append(_l(tip, tip + up * 6.0 + across * 6.0, 2.6, col, true))
	return out


static func _reindeer(grazing: bool) -> Array:
	var gy := 14.0 if not grazing else -2.0   # the body sits lower on the shorter board
	var s := []
	# Far legs first (darker), then the body, then the near legs.
	for x in [52.0, 96.0]:
		s.append(_l(Vector2(x, 92 + gy), Vector2(x + 2.0, 132 + gy), 7.0, BROWN_DARK, true))
	s.append(_e(Vector2(70, 82 + gy), Vector2(35, 18), BROWN, true))
	s.append(_e(Vector2(104, 72 + gy), Vector2(6.5, 5.5), CREAM, true))               # scut
	s.append(_e(Vector2(70, 93 + gy), Vector2(24, 6), CREAM))                         # belly
	for x in [44.0, 88.0]:
		s.append(_l(Vector2(x, 92 + gy), Vector2(x - 1.0, 132 + gy), 7.5, BROWN, true))
		s.append(_l(Vector2(x - 1.0, 127 + gy), Vector2(x - 1.0, 132 + gy), 7.5, BLACK))
	for x in [52.0, 96.0]:
		s.append(_l(Vector2(x + 2.0, 128 + gy), Vector2(x + 2.0, 132 + gy), 7.0, BLACK))
	var head: Vector2
	var nose: Vector2
	if grazing:
		s.append(_l(Vector2(42, 78 + gy), Vector2(26, 104 + gy), 16.0, BROWN, true))
		head = Vector2(21, 113 + gy)
		nose = head + Vector2(-10, 9)
		s.append(_e(Vector2(40, 86 + gy), Vector2(8, 11), CREAM))
	else:
		s.append(_l(Vector2(42, 78 + gy), Vector2(31, 50 + gy), 16.0, BROWN, true))
		head = Vector2(25, 43 + gy)
		nose = head + Vector2(-13, 4)
		s.append(_e(Vector2(40, 80 + gy), Vector2(8, 13), CREAM))
	s += _antlers(head + Vector2(5, -7), -0.65 if grazing else 0.0)
	s.append(_l(head + Vector2(7, -5), head + Vector2(15, -9), 5.5, BROWN, true))     # ear
	s.append(_e(head, Vector2(12, 9.5), BROWN, true))
	s.append(_e(nose + Vector2(3, 1), Vector2(8, 6), CREAM, true))                    # muzzle
	s.append(_e(nose + Vector2(-3, -1), Vector2(4.2, 3.6), RED, true))                # the red nose
	s.append(_e(head + Vector2(-3, -2), Vector2(2.0, 2.2), BLACK))
	# A red collar with a gold bell.
	var n0 := Vector2(30, 60 + gy) if not grazing else Vector2(28, 90 + gy)
	var n1 := Vector2(43, 66 + gy) if not grazing else Vector2(42, 98 + gy)
	s.append(_l(n0, n1, 5.0, RED))
	s.append(_e(n0.lerp(n1, 0.4) + Vector2(-2, 6), Vector2(3.6, 3.6), GOLD))
	if grazing:   # room on the board for antlers that point forward
		for d in s:
			for key in ["c", "a", "b"]:
				if d.has(key):
					d[key] += Vector2(8, 0)
	return s


static func _fox() -> Array:
	var s := []
	s.append(_l(Vector2(88, 98), Vector2(108, 84), 20.0, FOX, true))                  # brush
	s.append(_e(Vector2(113, 80), Vector2(10, 9), WHITE, true))
	s.append(_e(Vector2(72, 78), Vector2(23, 30), FOX, true))                         # sitting body
	s.append(_e(Vector2(60, 82), Vector2(11, 20), WHITE))
	for x in [56.0, 66.0]:
		s.append(_l(Vector2(x, 88), Vector2(x - 1.0, 108), 7.0, FOX_DARK, true))
	s.append(_t(12.0, 34.0, 44.0, 0.5, 8.0, FOX, true))                               # ears
	s.append(_t(12.0, 34.0, 64.0, 0.5, 8.0, FOX, true))
	s.append(_t(12.0, 22.0, 44.0, 0.5, 4.0, FOX_DARK))
	s.append(_t(12.0, 22.0, 64.0, 0.5, 4.0, FOX_DARK))
	s.append(_e(Vector2(54, 42), Vector2(18, 14), FOX, true))                         # head
	s.append(_l(Vector2(46, 46), Vector2(30, 51), 10.0, FOX, true))                   # snout
	s.append(_l(Vector2(46, 50), Vector2(32, 54), 6.0, WHITE))
	s.append(_e(Vector2(58, 50), Vector2(10, 6), WHITE))
	s.append(_e(Vector2(27, 50), Vector2(3.4, 3.0), BLACK, true))
	s.append(_e(Vector2(48, 39), Vector2(2.2, 2.4), BLACK))
	# A green scarf, because it is that kind of village.
	s.append(_l(Vector2(46, 58), Vector2(68, 58), 6.0, Color(0.2, 0.42, 0.3)))
	s.append(_l(Vector2(50, 58), Vector2(47, 72), 5.0, Color(0.2, 0.42, 0.3)))
	return s


static func _owl() -> Array:
	var s := []
	s.append({"t": "rect", "a": Vector2(54, 104), "b": Vector2(74, 210), "col": BROWN_DARK, "body": true})   # the post
	for y in [124.0, 150.0, 178.0]:
		s.append(_l(Vector2(58, y), Vector2(62, y + 12.0), 2.0, BROWN))
	s.append(_e(Vector2(64, 104), Vector2(16, 5), SNOW, true))
	s.append(_t(22.0, 40.0, 44.0, 1.0, 9.0, OWL, true))                               # ear tufts
	s.append(_t(22.0, 40.0, 84.0, 1.0, 9.0, OWL, true))
	s.append(_e(Vector2(64, 66), Vector2(27, 36), OWL, true))
	s.append(_e(Vector2(39, 74), Vector2(8, 24), OWL_DARK, true))                     # wings
	s.append(_e(Vector2(89, 74), Vector2(8, 24), OWL_DARK, true))
	s.append(_e(Vector2(64, 76), Vector2(17, 24), CREAM))
	for row in 3:
		for i in 3 - (row % 2):
			var c := Vector2(54.0 + i * 10.0 + (row % 2) * 5.0, 68.0 + row * 9.0)
			s.append(_l(c + Vector2(-2.5, -2), c, 1.8, OWL))
			s.append(_l(c + Vector2(2.5, -2), c, 1.8, OWL))
	for x in [52.0, 76.0]:
		s.append(_e(Vector2(x, 48), Vector2(11.5, 11.5), CREAM))
		s.append(_e(Vector2(x, 48), Vector2(6.5, 6.5), YELLOW))
		s.append(_e(Vector2(x, 48), Vector2(3.2, 3.2), BLACK))
	s.append(_t(52.0, 63.0, 64.0, 4.5, 0.5, ORANGE))
	for x in [56.0, 72.0]:
		s.append(_e(Vector2(x, 100), Vector2(5, 3.2), ORANGE, true))
	s.append(_e(Vector2(64, 31), Vector2(13, 3.5), SNOW))                             # snow on its head
	return s


static func _shapes(kind: String) -> Array:
	match kind:
		"reindeer_standing":
			return _reindeer(false)
		"reindeer_grazing":
			return _reindeer(true)
		"fox":
			return _fox()
		_:
			return _owl()
