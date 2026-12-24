class_name ForgeMaster
extends Node3D
## The Forge-Master (chapter 5's boss, ForgeFight): a great dwarf smith behind
## the great anvil, a cardboard cutout painted in code like the Mound-King
## and the Wind-Eagle (Cutout._paint). Stern, not a horror.
##
## One figure board whose picture is swapped by pose:
##   REST    his hammer laid on the anvil
##   RAISED  the hammer over his head: his attack is marked (golfers' turn)
##   STRUCK  the hammer down on the anvil: it fires
## The corruption is a dark iron mask of three plates, a small board of its
## own over his face: a hit breaks one away (`plates` left), and freed his
## own face looks out and his apron is warm brown again. In phase 3 he steps
## up on the block behind the anvil (`up`).
##
## The anvil (forge_great_anvil) and his block are props with collision the
## ball bounces off; he has none. Fixed facing: local +Z like every cutout.
## Draw calls: anvil and block, figure, mask (3), and for a moment a falling
## plate.

const REST := "rest"
const RAISED := "raised"
const STRUCK := "struck"
const POSES := [REST, RAISED, STRUCK]
const PLATES := 3
const SCALE := 2.0
const GRID := Vector2i(256, 288)
const MASK_GRID := Vector2i(96, 96)
## Board width (m); height follows the grid's aspect.
const WIDTH := 5.4
## The middle of his face on the figure's grid (the mask's middle).
const FACE := Vector2(128, 104)
## The anvil's place before him and the block he stands on.
const ANVIL := Vector3(0, 0, 0.9)
const BLOCK := Vector3(5.2, 0.7, 1.5)
const STAND := Vector3(0, 0.7, -0.75)
const STAND_UP := Vector3(0, 1.5, -0.75)

var pose := REST
var plates := PLATES
var up := false
var freed := false

var _figure: MeshInstance3D
var _mask: MeshInstance3D
var _rocker: Node3D
var _tween: Tween
var _task := -1

static var _textures := {}
static var _images := {}
static var _images_lock := Mutex.new()
const KEYS := ["dark_rest", "mask_3", "dark_raised", "dark_struck", "mask_2", "mask_1", "warm_rest"]


static func make() -> ForgeMaster:
	var m := ForgeMaster.new()
	m.name = "ForgeMaster"
	return m


func _ready() -> void:
	TileKit.use(HoleTheme.get_theme("forge_hall"))
	var bag := TileKit.Bag.new()
	bag.add_at("forge_great_anvil", Transform3D(Basis.IDENTITY, ANVIL))
	add_child(TileKit.block(BLOCK, Transform3D(Basis.IDENTITY, Vector3(0, 0, STAND.z - 0.1))))
	add_child(bag.node("Anvil", GeometryInstance3D.SHADOW_CASTING_SETTING_ON))
	var body := StaticBody3D.new()
	body.name = "Solid"
	body.collision_layer = 1
	body.collision_mask = 0
	body.physics_material_override = BallPhysics.wall_material()
	for b: Array in [[Vector3(3.4, 2.4, 1.8), ANVIL + Vector3(0, 1.2, 0)], [BLOCK, Vector3(0, BLOCK.y / 2, STAND.z - 0.1)]]:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = b[0]
		cs.shape = shape
		cs.position = b[1]
		body.add_child(cs)
	add_child(body)
	_rocker = Node3D.new()
	_rocker.name = "Rocker"
	add_child(_rocker)
	_figure = _board("Figure", texture(_figure_key()), WIDTH, GRID)
	_rocker.add_child(_figure)
	_mask = _board("Mask", texture("mask_%d" % maxi(1, plates)), WIDTH * MASK_GRID.x / GRID.x, MASK_GRID)
	_mask.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rocker.add_child(_mask)
	var px := WIDTH / GRID.x
	_mask.position = Vector3((FACE.x - GRID.x / 2.0) * px, (GRID.y - FACE.y - MASK_GRID.y / 2.0) * px, 0.05)
	_rocker.position = _stand()
	_apply()
	_task = WorkerThreadPool.add_task(prepare, false, "ForgeMaster boards")


func _exit_tree() -> void:
	if _task >= 0:
		ThreadJoin.wait_task(_task)
		_task = -1


func _board(n: String, tex: Texture2D, width: float, grid: Vector2i) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	q.name = n
	var mesh := QuadMesh.new()
	mesh.size = Vector2(width, width * grid.y / grid.x)
	mesh.center_offset = Vector3(0, mesh.size.y / 2, 0)
	q.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.roughness = 0.9
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	q.material_override = mat
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	return q


func _figure_key() -> String:
	return "%s_%s" % ["warm" if freed else "dark", pose]


func _stand() -> Vector3:
	return STAND_UP if up else STAND


## Show the fight: his pose, whether he has stepped up, the mask's plates
## left and whether he is freed.
func show_state(new_pose: String, stepped_up: bool, plates_left: int, is_freed := false) -> void:
	var hit := plates_left < plates
	var moved := stepped_up != up
	pose = new_pose if new_pose in POSES else REST
	up = stepped_up
	plates = clampi(plates_left, 0, PLATES)
	freed = is_freed
	if not is_inside_tree() or _figure == null:
		return
	_apply()
	if moved:
		if _tween:
			_tween.kill()
		_rocker.rotation = Vector3.ZERO
		_tween = create_tween()
		_tween.tween_property(_rocker, "position", _stand(), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	elif hit:
		jolt()
	if hit:
		_drop_plate()


func _apply() -> void:
	(_figure.material_override as StandardMaterial3D).albedo_texture = texture(_figure_key())
	_mask.visible = plates > 0 and not freed
	if plates > 0:
		(_mask.material_override as StandardMaterial3D).albedo_texture = texture("mask_%d" % plates)


## A hit: he rocks back.
func jolt() -> void:
	if _tween:
		_tween.kill()
	_rocker.position = _stand()
	_tween = create_tween()
	_tween.tween_property(_rocker, "rotation:x", deg_to_rad(-9.0), 0.12).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_rocker, "rotation:x", 0.0, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## The fight from the start: masked, hammer at rest.
func reset() -> void:
	if _tween:
		_tween.kill()
	pose = REST
	plates = PLATES
	up = false
	freed = false
	if _figure:
		_rocker.rotation = Vector3.ZERO
		_rocker.position = _stand()
		_apply()


## A plate of the mask tumbles down in front of the anvil and is gone.
func _drop_plate() -> void:
	var f := MeshInstance3D.new()
	f.name = "Plate"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.6, 0.4, 0.06)
	f.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.17, 0.17, 0.2)
	mat.roughness = 0.6
	f.material_override = mat
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.position = _rocker.position + _mask.position + Vector3(0, 1.0, 0.2)
	add_child(f)
	var tw := f.create_tween()
	tw.set_parallel(true)
	tw.tween_property(f, "position:y", 0.1, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(f, "position:z", ANVIL.z + 1.7, 0.9)
	tw.tween_property(f, "rotation", Vector3(5.2, 0.8, 2.4), 0.9)
	tw.tween_property(f, "scale", Vector3.ONE * 0.01, 0.4).set_delay(1.8)
	tw.chain().tween_callback(f.queue_free)


## Visible meshes (the draw calls he costs at rest).
func draws() -> int:
	var n := 0
	for m in find_children("*", "MeshInstance3D", true, false):
		if (m as MeshInstance3D).is_visible_in_tree():
			n += 1
	return n


# ---------------------------------------------------------------- pictures

static func texture(key: String) -> ImageTexture:
	if not _textures.has(key):
		_images_lock.lock()
		var img: Image = _images.get(key)
		_images_lock.unlock()
		if img == null:
			img = paint(key)
		_textures[key] = ImageTexture.create_from_image(img)
	return _textures[key]


## Paints the pictures a fight needs (any thread), so a pose change mid-fight
## doesn't stall a frame.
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


## Paints one picture: "dark_<pose>", "warm_<pose>" or "mask_<plates>".
static func paint(key: String) -> Image:
	var mask := key.begins_with("mask_")
	var grid := MASK_GRID if mask else GRID
	var shapes := _mask_shapes(int(key.trim_prefix("mask_"))) if mask else _smith_shapes(key.substr(5), key.begins_with("warm"))
	var img := Image.create(int(grid.x * SCALE), int(grid.y * SCALE), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	if not mask:
		for s in shapes:
			if s.get("body", false):
				Cutout._paint(img, s, 3.0, Cutout.CARD, SCALE)
	for s in shapes:
		if s.get("body", false):
			Cutout._paint(img, s, 1.5, Color(0.08, 0.07, 0.08), SCALE)
	for s in shapes:
		Cutout._paint(img, s, 0.0, s.col, SCALE)
	img.generate_mipmaps()
	return img


static func _smith_shapes(p: String, warm: bool) -> Array:
	var skin := Color(0.78, 0.53, 0.4) if warm else Color(0.44, 0.38, 0.39)
	var shade := skin.darkened(0.22)
	var beard := Color(0.72, 0.38, 0.16) if warm else Color(0.27, 0.23, 0.24)
	var braid := beard.lightened(0.16)
	var apron := Color(0.5, 0.31, 0.17) if warm else Color(0.23, 0.19, 0.2)
	var stitch := apron.lightened(0.22)
	var shirt := Color(0.5, 0.2, 0.15) if warm else Color(0.26, 0.16, 0.17)
	var iron := Color(0.4, 0.41, 0.45)
	var dark := Color(0.09, 0.08, 0.09)
	var gold := Color(0.8, 0.62, 0.27)
	var wood := Color(0.42, 0.28, 0.16)
	var out: Array = []
	# Where each fist is, and the hammer's two ends, by pose.
	var fist_l := Vector2(62, 214)
	var fist_r := Vector2(188, 214)
	var head_at := Vector2(56, 232)
	var butt := Vector2(214, 202)
	match p:
		RAISED:
			fist_l = Vector2(96, 34)
			fist_r = Vector2(168, 44)
			head_at = Vector2(46, 26)
			butt = Vector2(206, 50)
		STRUCK:
			fist_l = Vector2(112, 212)
			fist_r = Vector2(150, 200)
			head_at = Vector2(78, 240)
			butt = Vector2(196, 172)
	# Legs, boots and body.
	for side: int in [-1, 1]:
		out.append({"t": "rect", "a": Vector2(128 + side * 34 - 20, 236), "b": Vector2(128 + side * 34 + 20, 276), "col": dark.lightened(0.1), "body": true})
		out.append({"t": "ellipse", "c": Vector2(128 + side * 38, 277), "r": Vector2(28, 10), "col": wood.darkened(0.3), "body": true})
	out.append({"t": "ellipse", "c": Vector2(128, 178), "r": Vector2(76, 64), "col": shirt, "body": true})
	out.append({"t": "trap", "y0": 150.0, "y1": 260.0, "cx": 128.0, "w0": 44.0, "w1": 62.0, "col": apron, "body": true})
	out.append({"t": "line", "a": Vector2(78, 252), "b": Vector2(178, 252), "w": 3.0, "col": stitch})
	out.append({"t": "rect", "a": Vector2(62, 212), "b": Vector2(194, 226), "col": wood.darkened(0.15)})
	out.append({"t": "rect", "a": Vector2(114, 208), "b": Vector2(142, 230), "col": gold})
	out.append({"t": "rect", "a": Vector2(120, 213), "b": Vector2(136, 225), "col": wood.darkened(0.35)})
	# Head: ears, face, cap of iron, beard in three braids.
	var c := FACE
	for side: int in [-1, 1]:
		out.append({"t": "ellipse", "c": c + Vector2(side * 38, 2), "r": Vector2(9, 12), "col": shade, "body": true})
	out.append({"t": "ellipse", "c": c, "r": Vector2(38, 38), "col": skin, "body": true})
	for k: Array in [[-24.0, 74.0, 20.0], [24.0, 74.0, 20.0], [0.0, 92.0, 26.0]]:
		out.append({"t": "line", "a": c + Vector2(float(k[0]) * 0.7, 24), "b": c + Vector2(float(k[0]), float(k[1])), "w": float(k[2]), "col": beard, "body": true})
	out.append({"t": "ellipse", "c": c + Vector2(0, 30), "r": Vector2(40, 20), "col": beard, "body": true})
	for k: Array in [[-24.0, 62.0, 22.0], [24.0, 62.0, 22.0], [0.0, 78.0, 27.0]]:
		out.append({"t": "line", "a": c + Vector2(float(k[0]) - float(k[2]) * 0.45, float(k[1])), "b": c + Vector2(float(k[0]) + float(k[2]) * 0.45, float(k[1]) + 1), "w": 6.0, "col": gold})
		out.append({"t": "line", "a": c + Vector2(float(k[0]) * 0.8, 36), "b": c + Vector2(float(k[0]) * 0.95, float(k[1]) - 6), "w": 3.0, "col": braid})
	out.append({"t": "ellipse", "c": c + Vector2(0, 21), "r": Vector2(11, 4), "col": dark})
	out.append({"t": "ellipse", "c": c + Vector2(-13, 14), "r": Vector2(16, 7), "col": braid})
	out.append({"t": "ellipse", "c": c + Vector2(13, 14), "r": Vector2(16, 7), "col": braid})
	out.append({"t": "ellipse", "c": c + Vector2(0, 5), "r": Vector2(9, 11), "col": shade})
	for side: int in [-1, 1]:
		out.append({"t": "ellipse", "c": c + Vector2(side * 17, -7), "r": Vector2(7, 5), "col": Color(0.95, 0.9, 0.8)})
		out.append({"t": "ellipse", "c": c + Vector2(side * 16, -7), "r": Vector2(3.2, 3.8), "col": dark})
		out.append({"t": "line", "a": c + Vector2(side * 28, -14), "b": c + Vector2(side * 9, -16), "w": 6.0, "col": beard})
	out.append({"t": "ellipse", "c": c + Vector2(0, -30), "r": Vector2(39, 16), "col": iron, "body": true})
	out.append({"t": "rect", "a": c + Vector2(-39, -30), "b": c + Vector2(39, -22), "col": iron.darkened(0.25), "body": true})
	out.append({"t": "ellipse", "c": c + Vector2(-12, -36), "r": Vector2(12, 4), "col": iron.lightened(0.2)})
	# The hammer, over his body, and the arms that hold it.
	out.append({"t": "line", "a": head_at, "b": butt, "w": 10.0, "col": wood, "body": true})
	var along := (butt - head_at).normalized()
	var across := Vector2(-along.y, along.x)
	out.append({"t": "line", "a": head_at - across * 24, "b": head_at + across * 24, "w": 36.0, "col": iron.darkened(0.15), "body": true})
	out.append({"t": "line", "a": head_at - across * 22 - along * 8, "b": head_at + across * 22 - along * 8, "w": 7.0, "col": iron.lightened(0.18)})
	out.append({"t": "line", "a": head_at - across * 13, "b": head_at + across * 13, "w": 4.0, "col": gold})
	for side: int in [-1, 1]:
		var shoulder := Vector2(128 + side * 64, 150)
		var fist := fist_l if side < 0 else fist_r
		var elbow := (shoulder + fist) / 2.0 + Vector2(side * 24.0, 6.0)
		out.append({"t": "ellipse", "c": shoulder, "r": Vector2(25, 23), "col": shirt.lightened(0.06), "body": true})
		out.append({"t": "line", "a": shoulder, "b": elbow, "w": 32.0, "col": skin, "body": true})
		out.append({"t": "line", "a": elbow, "b": fist, "w": 27.0, "col": skin, "body": true})
		out.append({"t": "line", "a": elbow.lerp(fist, 0.45), "b": elbow.lerp(fist, 0.75), "w": 30.0, "col": wood.darkened(0.1)})
		out.append({"t": "ellipse", "c": fist, "r": Vector2(17, 15), "col": skin.lightened(0.05), "body": true})
		for f in 3:
			out.append({"t": "line", "a": fist + Vector2(-8 + f * 8, -7), "b": fist + Vector2(-8 + f * 8, 5), "w": 2.0, "col": shade})
	return out


## The mask: `n` of its plates left (the jaw goes first, then one side).
static func _mask_shapes(n: int) -> Array:
	var plate := Color(0.17, 0.17, 0.2)
	var edge := Color(0.33, 0.33, 0.38)
	var eye := Color(0.95, 0.5, 0.2)
	var out: Array = []
	var c := Vector2(48, 48)
	if n >= 3:
		out.append({"t": "trap", "y0": 58.0, "y1": 88.0, "cx": 48.0, "w0": 36.0, "w1": 22.0, "col": plate.lightened(0.05), "body": true})
		for k in 4:
			out.append({"t": "rect", "a": Vector2(31 + k * 10, 66), "b": Vector2(34 + k * 10, 82), "col": Color(0.05, 0.05, 0.06)})
	for side: int in ([-1, 1] if n >= 2 else [1]):
		out.append({"t": "ellipse", "c": c + Vector2(side * 19, 0), "r": Vector2(21, 24), "col": plate, "body": true})
		out.append({"t": "line", "a": c + Vector2(side * 4, -16), "b": c + Vector2(side * 36, -24), "w": 7.0, "col": edge})
		out.append({"t": "ellipse", "c": c + Vector2(side * 17, -6), "r": Vector2(9, 4.5), "col": Color(0.05, 0.05, 0.06)})
		out.append({"t": "ellipse", "c": c + Vector2(side * 16, -6), "r": Vector2(4, 3), "col": eye})
		for r: Vector2 in [Vector2(33, 8), Vector2(24, 19), Vector2(8, 16)]:
			out.append({"t": "ellipse", "c": c + Vector2(side * r.x, r.y), "r": Vector2(2.2, 2.2), "col": edge})
	if n >= 2:
		out.append({"t": "line", "a": c + Vector2(0, -20), "b": c + Vector2(0, 16), "w": 10.0, "col": edge.darkened(0.2), "body": true})
	return out
