class_name MoundKing
extends Node3D
## Jarl Haugbui, the Mound-King (Chapter 1 boss, design doc step 3): a giant
## cardboard cutout on a burial-ship prow throne, painted in code like the
## other cutouts (Cutout._paint). Grumpy and theatrical, not horror.
##
## Boards (Casey, 2026-12-18): seated (about 3 m, phases 1-2) and standing
## (about 4 m, phase 3), each idle, staff RAISED (while his attack is marked
## in the players' turn) and staff POINTED FORWARD (when it fires in the
## enemy phase); a crown board that cracks in three steps, one per hit. He
## jolts back on each hit and at defeat topples forward and crumbles. The
## throne and figure stand on a stone plinth: the only collision, a low
## wall the ball bounces off (he never touches a ball). Fixed facing: the
## picture faces local +Z like every cutout.
##
## Draw calls: plinth, throne, figure, crown (4). One figure quad: a pose
## change swaps its texture, not the mesh.

const IDLE := "idle"
const RAISED := "raised"
const FORWARD := "forward"
const POSES := [IDLE, RAISED, FORWARD]
## Painted at this many pixels per grid unit (boards are 256 units wide).
const SCALE := 2.0
## Board widths (m); heights follow the grid's aspect.
const SEATED_W := 2.8
const STANDING_W := 2.6
const THRONE_W := 3.4
const CROWN_W := 0.9
const SEATED_GRID := Vector2i(256, 300)
const STANDING_GRID := Vector2i(256, 400)
const THRONE_GRID := Vector2i(256, 320)
const CROWN_GRID := Vector2i(128, 64)
## Head top on the grid (both postures), where the crown sits.
const HEAD_TOP := 28.0
const PLINTH := Vector3(3.6, 0.25, 1.3)

var pose := IDLE
var standing := false
var cracks := 0
var fallen := false

var _figure: MeshInstance3D
var _crown: MeshInstance3D
var _throne: MeshInstance3D
var _tipper: Node3D
var _figure_mat: StandardMaterial3D
var _crown_mat: StandardMaterial3D
var _tween: Tween

## "seated_idle" etc. and "crown_0".."crown_3" and "throne" -> ImageTexture.
static var _textures := {}


static func make() -> MoundKing:
	var k := MoundKing.new()
	k.name = "MoundKing"
	return k


func _ready() -> void:
	var body := StaticBody3D.new()
	body.name = "Plinth"
	body.collision_layer = 1
	body.collision_mask = 0
	body.physics_material_override = BallPhysics.wall_material()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = PLINTH
	cs.shape = box
	cs.position = Vector3(0, PLINTH.y / 2, 0)
	body.add_child(cs)
	var pm := MeshInstance3D.new()
	pm.name = "Stone"
	var bm := BoxMesh.new()
	bm.size = PLINTH
	pm.mesh = bm
	pm.position = cs.position
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.36, 0.35, 0.37)
	stone.roughness = 0.95
	pm.material_override = stone
	body.add_child(pm)
	add_child(body)
	_throne = _board("Throne", texture("throne"), THRONE_W, THRONE_GRID)
	_throne.position = Vector3(0, PLINTH.y, -PLINTH.z / 2 + 0.1)
	add_child(_throne)
	_tipper = Node3D.new()
	_tipper.name = "Tipper"
	_tipper.position = Vector3(0, PLINTH.y, -0.15)
	add_child(_tipper)
	_figure = _board("Figure", texture(_figure_key()), SEATED_W, SEATED_GRID)
	_figure_mat = _figure.material_override
	_tipper.add_child(_figure)
	_crown = _board("Crown", texture("crown_0"), CROWN_W, CROWN_GRID)
	_crown_mat = _crown.material_override
	_crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tipper.add_child(_crown)
	_apply()
	_task = WorkerThreadPool.add_task(prepare, false, "MoundKing boards")


var _task := -1


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## A picture quad standing on its bottom edge.
func _board(n: String, tex: Texture2D, width: float, grid: Vector2i) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	q.name = n
	var mesh := QuadMesh.new()
	var size := Vector2(width, width * grid.y / grid.x)
	mesh.size = size
	mesh.center_offset = Vector3(0, size.y / 2, 0)
	q.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.roughness = 0.9
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # one draw; his back faces the wall
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	q.material_override = mat
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	return q


func _figure_key() -> String:
	return "%s_%s" % ["standing" if standing else "seated", pose]


## Show the boss state: pose (IDLE / RAISED / FORWARD), posture and crown cracks.
func show_state(new_pose: String, is_standing: bool, crown_cracks: int) -> void:
	var hit := crown_cracks > cracks
	pose = new_pose if new_pose in POSES else IDLE
	standing = is_standing
	cracks = clampi(crown_cracks, 0, 3)
	if is_inside_tree():
		_apply()
		if hit and not fallen:
			jolt()


func _apply() -> void:
	if _figure == null:
		return
	_figure_mat.albedo_texture = texture(_figure_key())
	var w := STANDING_W if standing else SEATED_W
	var grid := STANDING_GRID if standing else SEATED_GRID
	var size := Vector2(w, w * grid.y / grid.x)
	var qm := _figure.mesh as QuadMesh
	qm.size = size
	qm.center_offset = Vector3(0, size.y / 2, 0)
	_crown_mat.albedo_texture = texture("crown_%d" % cracks)
	# The crown sits on the helm's top.
	_crown.position = Vector3(0, size.y * (1.0 - HEAD_TOP / grid.y) - 0.08, 0.02)


func figure_height() -> float:
	return (_figure.mesh as QuadMesh).size.y if _figure else 0.0


## A hit: he rocks back and the crown hops.
func jolt() -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_tipper, "rotation:x", deg_to_rad(-9.0), 0.12).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_tipper, "rotation:x", 0.0, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var ct := create_tween()
	var y := _crown.position.y
	ct.tween_property(_crown, "position:y", y + 0.25, 0.12)
	ct.tween_property(_crown, "position:y", y, 0.3).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


## Defeat: he topples forward off the throne, face down toward the field
## (Casey 2026-12-18), and crumbles to scraps.
func topple() -> void:
	if fallen:
		return
	fallen = true
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_tipper, "rotation:x", PI / 2, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_callback(_scraps)
	_tween.tween_property(_tipper, "scale", Vector3(0.01, 0.01, 0.01), 0.5)
	_tween.tween_callback(func(): _tipper.visible = false)
	CombatSound.play(self, global_position + Vector3(0, 1.5, 0), "crumble", 0.0)


## Back on the throne (the fight started over).
func stand_up() -> void:
	if _tween:
		_tween.kill()
	fallen = false
	_tipper.rotation = Vector3.ZERO
	_tipper.scale = Vector3.ONE
	_tipper.visible = true


func _scraps() -> void:
	var p := CPUParticles3D.new()
	p.name = "Scraps"
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = 60
	p.lifetime = 1.4
	var m := BoxMesh.new()
	m.size = Vector3(0.14, 0.01, 0.1)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.56, 0.36)
	m.material = mat
	p.mesh = m
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(1.2, 0.2, 1.2)
	p.direction = Vector3.UP
	p.spread = 60.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 3.5
	p.gravity = Vector3(0, -7, 0)
	p.angular_velocity_min = -300
	p.angular_velocity_max = 300
	p.position = Vector3(0, PLINTH.y + 0.3, 1.6)   # where he lands, face down
	add_child(p)
	p.emitting = true
	get_tree().create_timer(2.0).timeout.connect(p.queue_free)


# ---------------------------------------------------------------- pictures

const KEYS := ["seated_idle", "throne", "crown_0", "seated_raised", "seated_forward", "standing_idle",
		"standing_raised", "standing_forward", "crown_1", "crown_2", "crown_3"]
static var _images := {}
static var _images_lock := Mutex.new()


static func texture(key: String) -> ImageTexture:
	if not _textures.has(key):
		_images_lock.lock()
		var img: Image = _images.get(key)
		_images_lock.unlock()
		if img == null:
			img = paint(key)
		_textures[key] = ImageTexture.create_from_image(img)
	return _textures[key]


## Paints every picture not painted yet (any thread): _ready starts this on
## a worker so a pose change mid-fight doesn't stall a frame.
static func prepare() -> void:
	for key in KEYS:
		_images_lock.lock()
		var have := _images.has(key)
		_images_lock.unlock()
		if have:
			continue
		var img := paint(key)
		_images_lock.lock()
		_images[key] = img
		_images_lock.unlock()


## Paints one picture: "seated_<pose>", "standing_<pose>", "throne", "crown_<n>".
static func paint(key: String) -> Image:
	var grid := SEATED_GRID
	var shapes: Array = []
	if key == "throne":
		grid = THRONE_GRID
		shapes = _throne_shapes()
	elif key.begins_with("crown_"):
		grid = CROWN_GRID
		shapes = _crown_shapes(int(key.trim_prefix("crown_")))
	else:
		var up := key.begins_with("standing")
		grid = STANDING_GRID if up else SEATED_GRID
		shapes = _king_shapes(key.get_slice("_", 1), up)
	var img := Image.create(int(grid.x * SCALE), int(grid.y * SCALE), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for s in shapes:
		if s.get("body", false):
			Cutout._paint(img, s, 3.0, Cutout.CARD, SCALE)
	for s in shapes:
		if s.get("body", false):
			Cutout._paint(img, s, 1.5, Color(0.1, 0.08, 0.1), SCALE)
	for s in shapes:
		Cutout._paint(img, s, 0.0, s.col, SCALE)
	img.generate_mipmaps()
	return img


static func _king_shapes(p: String, up: bool) -> Array:
	var skin := Color(0.6, 0.66, 0.6)        # draugr grey-green
	var cloak := Color(0.46, 0.2, 0.16)
	var mail := Color(0.5, 0.52, 0.56)
	var iron := Color(0.42, 0.43, 0.47)
	var beard := Color(0.84, 0.83, 0.78)
	var dark := Color(0.08, 0.06, 0.08)
	var wood := Color(0.42, 0.28, 0.16)
	var gold := Color(0.82, 0.64, 0.28)
	var eye := Color(1.0, 0.72, 0.3)
	var orb := Color(0.56, 0.44, 0.66) if p == IDLE else Color(0.74, 0.5, 0.92)
	var out: Array = []
	var foot := 400.0 if up else 300.0
	# Cloak behind everything.
	out.append({"t": "trap", "y0": 100.0, "y1": (330.0 if up else 250.0), "cx": 128.0, "w0": 62.0, "w1": 100.0, "col": cloak, "body": true})
	# Legs.
	if up:
		out.append({"t": "rect", "a": Vector2(92, 240), "b": Vector2(122, 375), "col": Color(0.34, 0.29, 0.24), "body": true})
		out.append({"t": "rect", "a": Vector2(134, 240), "b": Vector2(164, 375), "col": Color(0.34, 0.29, 0.24), "body": true})
		out.append({"t": "rect", "a": Vector2(84, 370), "b": Vector2(124, foot), "col": Color(0.26, 0.18, 0.12), "body": true})
		out.append({"t": "rect", "a": Vector2(132, 370), "b": Vector2(172, foot), "col": Color(0.26, 0.18, 0.12), "body": true})
		out.append({"t": "rect", "a": Vector2(92, 300), "b": Vector2(122, 306), "col": Color(0.55, 0.45, 0.3)})
		out.append({"t": "rect", "a": Vector2(134, 300), "b": Vector2(164, 306), "col": Color(0.55, 0.45, 0.3)})
	else:
		out.append({"t": "rect", "a": Vector2(70, 205), "b": Vector2(186, 238), "col": Color(0.34, 0.29, 0.24), "body": true})
		out.append({"t": "rect", "a": Vector2(80, 236), "b": Vector2(118, 282), "col": Color(0.34, 0.29, 0.24), "body": true})
		out.append({"t": "rect", "a": Vector2(138, 236), "b": Vector2(176, 282), "col": Color(0.34, 0.29, 0.24), "body": true})
		out.append({"t": "rect", "a": Vector2(72, 278), "b": Vector2(124, foot), "col": Color(0.26, 0.18, 0.12), "body": true})
		out.append({"t": "rect", "a": Vector2(132, 278), "b": Vector2(184, foot), "col": Color(0.26, 0.18, 0.12), "body": true})
	# Mail shirt, belt.
	out.append({"t": "trap", "y0": 108.0, "y1": 204.0, "cx": 128.0, "w0": 46.0, "w1": 54.0, "col": mail, "body": true})
	for y in [124, 140, 156, 172, 188]:
		out.append({"t": "rect", "a": Vector2(80, y), "b": Vector2(176, y + 2), "col": mail.darkened(0.18)})
	out.append({"t": "rect", "a": Vector2(74, 196), "b": Vector2(182, 210), "col": Color(0.36, 0.22, 0.12), "body": true})
	out.append({"t": "rect", "a": Vector2(120, 194), "b": Vector2(136, 212), "col": gold})
	# Cloak clasps on the shoulders.
	out.append({"t": "ellipse", "c": Vector2(84, 110), "r": Vector2(8, 8), "col": gold})
	out.append({"t": "ellipse", "c": Vector2(172, 110), "r": Vector2(8, 8), "col": gold})
	# His left arm (picture left) resting on a knee or hip, hand a fist.
	out.append({"t": "line", "a": Vector2(70, 116), "b": Vector2(58, 206), "w": 24.0, "col": cloak, "body": true})
	out.append({"t": "ellipse", "c": Vector2(60, 214), "r": Vector2(14, 12), "col": skin, "body": true})
	# Staff arm (picture right).
	var hand: Vector2
	var staff_a: Vector2
	var staff_b: Vector2
	var tip: Vector2
	match p:
		RAISED:
			hand = Vector2(212, 34)
			staff_a = Vector2(212, 8)
			staff_b = Vector2(212, 150)
			tip = Vector2(212, 10)
		FORWARD:
			hand = Vector2(222, 150)
			staff_a = Vector2(196, 104)
			staff_b = Vector2(244, 226)
			tip = Vector2(244, 228)
		_:
			hand = Vector2(204, 196)
			staff_a = Vector2(204, 30)
			staff_b = Vector2(204, foot - 4)
			tip = Vector2(204, 28)
	out.append({"t": "line", "a": staff_a, "b": staff_b, "w": 8.0, "col": wood, "body": true})
	out.append({"t": "line", "a": Vector2(186, 116), "b": hand, "w": 24.0, "col": cloak, "body": true})
	out.append({"t": "ellipse", "c": hand, "r": Vector2(14, 12), "col": skin, "body": true})
	# The staff's rune orb in an iron claw.
	out.append({"t": "ellipse", "c": tip, "r": Vector2(15, 15), "col": iron, "body": true})
	out.append({"t": "ellipse", "c": tip, "r": Vector2(11, 11), "col": orb})
	out.append({"t": "ellipse", "c": tip + Vector2(-4, -4), "r": Vector2(4, 3), "col": orb.lightened(0.35)})
	# Head: helm, face, eyes, brows, nose.
	out.append({"t": "ellipse", "c": Vector2(128, 84), "r": Vector2(31, 32), "col": skin, "body": true})
	out.append({"t": "ellipse", "c": Vector2(128, 54), "r": Vector2(35, 25), "col": iron, "body": true})
	out.append({"t": "rect", "a": Vector2(93, 58), "b": Vector2(163, 66), "col": iron.darkened(0.15), "body": true})
	out.append({"t": "rect", "a": Vector2(125, 58), "b": Vector2(131, 90), "col": iron.darkened(0.1)})
	out.append({"t": "ellipse", "c": Vector2(114, 82), "r": Vector2(6, 4), "col": eye})
	out.append({"t": "ellipse", "c": Vector2(142, 82), "r": Vector2(6, 4), "col": eye})
	out.append({"t": "line", "a": Vector2(104, 74), "b": Vector2(122, 79), "w": 4.0, "col": dark})
	out.append({"t": "line", "a": Vector2(152, 74), "b": Vector2(134, 79), "w": 4.0, "col": dark})
	out.append({"t": "ellipse", "c": Vector2(128, 96), "r": Vector2(7, 8), "col": skin.darkened(0.12)})
	# A big braided beard, and a grumpy frown poking out of it.
	out.append({"t": "trap", "y0": 98.0, "y1": 186.0, "cx": 128.0, "w0": 32.0, "w1": 16.0, "col": beard, "body": true})
	out.append({"t": "ellipse", "c": Vector2(128, 102), "r": Vector2(26, 10), "col": beard, "body": true})
	out.append({"t": "rect", "a": Vector2(116, 106), "b": Vector2(140, 110), "col": dark})
	out.append({"t": "rect", "a": Vector2(112, 108), "b": Vector2(116, 114), "col": dark})
	out.append({"t": "rect", "a": Vector2(140, 108), "b": Vector2(144, 114), "col": dark})
	for x in [114, 136]:
		out.append({"t": "rect", "a": Vector2(x, 180), "b": Vector2(x + 7, 212), "col": beard.darkened(0.08), "body": true})
		out.append({"t": "ellipse", "c": Vector2(x + 3.5, 214), "r": Vector2(5, 4), "col": gold})
	for y in [130, 150, 170]:
		out.append({"t": "rect", "a": Vector2(122, y), "b": Vector2(134, y + 2), "col": beard.darkened(0.12)})
	return out


static func _throne_shapes() -> Array:
	var wood := Color(0.4, 0.27, 0.16)
	var dark := Color(0.08, 0.06, 0.08)
	var moss := Color(0.36, 0.42, 0.26)
	var out: Array = []
	# The burial ship's prow: planked hull back with two curling stem posts.
	out.append({"t": "trap", "y0": 70.0, "y1": 320.0, "cx": 128.0, "w0": 66.0, "w1": 104.0, "col": wood, "body": true})
	for x in [76, 102, 128, 154, 180]:
		out.append({"t": "rect", "a": Vector2(x - 1, 80), "b": Vector2(x + 1, 318), "col": wood.darkened(0.3)})
	for side in [-1.0, 1.0]:
		var x: float = 128.0 + side * 96.0
		out.append({"t": "line", "a": Vector2(x, 320), "b": Vector2(x, 70), "w": 22.0, "col": wood.darkened(0.08), "body": true})
		out.append({"t": "line", "a": Vector2(x, 72), "b": Vector2(x - side * 18, 30), "w": 18.0, "col": wood.darkened(0.08), "body": true})
		# A carved dragon head at the top, glaring out.
		var head := Vector2(x - side * 24, 26)
		out.append({"t": "ellipse", "c": head, "r": Vector2(22, 16), "col": wood.lightened(0.05), "body": true})
		out.append({"t": "ellipse", "c": head + Vector2(-side * 14, 4), "r": Vector2(12, 8), "col": wood.lightened(0.05), "body": true})
		out.append({"t": "ellipse", "c": head + Vector2(-side * 2, -4), "r": Vector2(4, 4), "col": Color(0.8, 0.62, 0.3)})
		out.append({"t": "rect", "a": head + Vector2(-side * 22 - 6, 8), "b": head + Vector2(-side * 22 + 6, 10), "col": dark})
		# Round shields along the gunwale, faded.
		out.append({"t": "ellipse", "c": Vector2(x - side * 4, 220), "r": Vector2(26, 26), "col": Color(0.5, 0.36, 0.28) if side < 0 else Color(0.34, 0.4, 0.48), "body": true})
		out.append({"t": "ellipse", "c": Vector2(x - side * 4, 220), "r": Vector2(7, 7), "col": Color(0.62, 0.62, 0.6)})
	# Seat and the moss of long years.
	out.append({"t": "rect", "a": Vector2(56, 232), "b": Vector2(200, 252), "col": wood.darkened(0.2), "body": true})
	out.append({"t": "ellipse", "c": Vector2(90, 300), "r": Vector2(26, 12), "col": moss})
	out.append({"t": "ellipse", "c": Vector2(176, 120), "r": Vector2(14, 8), "col": moss})
	out.append({"t": "ellipse", "c": Vector2(70, 160), "r": Vector2(10, 14), "col": moss.darkened(0.1)})
	return out


static func _crown_shapes(n: int) -> Array:
	var gold := Color(0.78, 0.62, 0.3)
	var dark := Color(0.2, 0.13, 0.08)
	var out: Array = []
	out.append({"t": "rect", "a": Vector2(14, 36), "b": Vector2(114, 62), "col": gold, "body": true})
	for i in 5:
		var x := 22.0 + i * 21.0
		if n >= 3 and i == 3:
			continue   # a point broken clean off
		out.append({"t": "trap", "y0": 8.0, "y1": 38.0, "cx": x, "w0": 2.0, "w1": 9.0, "col": gold, "body": true})
		out.append({"t": "ellipse", "c": Vector2(x, 8), "r": Vector2(4, 4), "col": gold.lightened(0.1), "body": true})
	for i in 3:
		out.append({"t": "ellipse", "c": Vector2(36 + i * 28, 49), "r": Vector2(6, 6), "col": [Color(0.55, 0.2, 0.18), Color(0.25, 0.4, 0.3), Color(0.3, 0.3, 0.55)][i]})
	# One crack per hit, zigzag down the band.
	var crack_x := [30.0, 84.0, 58.0]
	for c in mini(n, 3):
		var x: float = crack_x[c]
		out.append({"t": "line", "a": Vector2(x, 14 + c * 4), "b": Vector2(x + 6, 34), "w": 5.0, "col": dark})
		out.append({"t": "line", "a": Vector2(x + 6, 34), "b": Vector2(x - 3, 48), "w": 5.0, "col": dark})
		out.append({"t": "line", "a": Vector2(x - 3, 48), "b": Vector2(x + 4, 62), "w": 5.0, "col": dark})
	return out
