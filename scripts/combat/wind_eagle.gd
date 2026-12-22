class_name WindEagle
extends Node3D
## Hræsvelgr, the Wind-Eagle (Chapter 2 boss, design doc build step 4): a
## huge, vain, ruffled bird on the lintel of the harbour gate, a cardboard
## cutout painted in code like the Mound-King (Cutout._paint). Not a horror.
##
## One figure board whose picture is swapped by pose:
##   TUCKED   wings folded (the calm)
##   OUT_L / OUT_R   one wing held out to the picture's left or right: the
##            way the wind blows this round (pose_for)
##   SPREAD   both wings out: the storm blows from him, at the golfers
##   RAISED   wings up: his attack is marked (the golfers' turn)
##   FORWARD  wings swept down and forward, beak open: it fires
## He is dark while the corruption holds him and gold-brown once freed.
## Phases 1 and 2 he sits on the lintel (PERCH up); in phase 3 he stands in
## the gateway on the threshold (`grounded`); freed, he lifts back up. A
## tail board under him shows his three tail feathers, one lost with each
## hit; a hit jolts him and a feather drifts down.
##
## The gate (two posts, a lintel, a threshold kerb) is his own unless
## `with_gate` is false (a hole whose scenery has the gate). The kerb and
## posts are the only collision: the ball bounces off them and never touches
## him. Fixed facing: the picture faces local +Z like every cutout.
##
## Draw calls: gate, figure, tail (3), and for a moment a falling feather
## or the dark coming off him.

const TUCKED := "tucked"
const OUT_L := "out_l"
const OUT_R := "out_r"
const SPREAD := "spread"
const RAISED := "raised"
const FORWARD := "forward"
const POSES := [TUCKED, OUT_L, OUT_R, SPREAD, RAISED, FORWARD]
## Painted at this many pixels per grid unit.
const SCALE := 2.0
const GRID := Vector2i(320, 256)
const TAIL_GRID := Vector2i(128, 96)
## Board widths (m); heights follow the grids' aspect.
const WIDTH := 6.4
const TAIL_W := 2.4
const FEATHERS := 3
## The lintel's top (m), the gateway's width and the threshold kerb.
const PERCH := 6.0
const GATEWAY := 4.4
const POST := 0.9
const KERB := Vector3(4.4, 0.25, 0.8)

var pose := TUCKED
var grounded := false
var feathers := FEATHERS
var freed := false
var with_gate := true

var _figure: MeshInstance3D
var _tail: MeshInstance3D
var _rocker: Node3D
var _figure_mat: StandardMaterial3D
var _tail_mat: StandardMaterial3D
var _tween: Tween
var _task := -1

## "dark_<pose>", "gold_<pose>", "tail_<n>" -> ImageTexture.
static var _textures := {}
static var _images := {}
static var _images_lock := Mutex.new()
## Painted ahead on a worker (the rest are painted when first shown).
const KEYS := ["dark_out_l", "dark_out_r", "tail_3", "dark_raised", "dark_forward", "dark_spread", "tail_2", "tail_1",
		"gold_spread", "gold_tucked"]


static func make(gate := true) -> WindEagle:
	var e := WindEagle.new()
	e.name = "WindEagle"
	e.with_gate = gate
	return e


func _ready() -> void:
	var body := StaticBody3D.new()
	body.name = "Gate"
	body.collision_layer = 1
	body.collision_mask = 0
	body.physics_material_override = BallPhysics.wall_material()
	# Without a gate of his own (hole 18: the course's harbour gate, with the
	# hole's portcullis in its doorway) he brings no stone at all.
	var boxes := []
	if with_gate:
		boxes.append([KERB, Vector3(0, KERB.y / 2, 0)])
		var reach := GATEWAY / 2 + POST / 2
		boxes.append([Vector3(POST, PERCH - 0.8, POST), Vector3(-reach, (PERCH - 0.8) / 2, 0)])
		boxes.append([Vector3(POST, PERCH - 0.8, POST), Vector3(reach, (PERCH - 0.8) / 2, 0)])
		boxes.append([Vector3(GATEWAY + POST * 2 + 0.6, 0.8, POST + 0.2), Vector3(0, PERCH - 0.4, 0)])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in boxes.size():
		var size: Vector3 = boxes[i][0]
		var at: Vector3 = boxes[i][1]
		var bm := BoxMesh.new()
		bm.size = size
		st.append_from(bm, 0, Transform3D(Basis.IDENTITY, at))
		if i < 3:   # the lintel is out of the ball's reach
			var cs := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = size
			cs.shape = shape
			cs.position = at
			body.add_child(cs)
	if not boxes.is_empty():
		var stone := MeshInstance3D.new()
		stone.name = "Stone"
		stone.mesh = st.commit()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.5, 0.48, 0.46)
		mat.roughness = 0.95
		stone.material_override = mat
		body.add_child(stone)
		add_child(body)
	else:
		body.free()
	_rocker = Node3D.new()
	_rocker.name = "Rocker"
	add_child(_rocker)
	_figure = _board("Figure", texture(_figure_key()), WIDTH, GRID)
	_figure_mat = _figure.material_override
	_rocker.add_child(_figure)
	_tail = _board("Tail", texture("tail_%d" % feathers), TAIL_W, TAIL_GRID)
	_tail_mat = _tail.material_override
	_tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_tail)
	_rocker.position = _stand()
	_apply()
	_task = WorkerThreadPool.add_task(prepare, false, "WindEagle boards")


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
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	q.material_override = mat
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	return q


func _figure_key() -> String:
	return "%s_%s" % ["gold" if freed else "dark", pose]


## Where his feet are: on the lintel, or on the threshold in the gateway.
func _stand() -> Vector3:
	if grounded:
		return Vector3(0, KERB.y if with_gate else 0.0, KERB.z / 2 + 0.25)
	return Vector3(0, PERCH, POST / 2 + 0.15)


## The pose that shows a wind blowing along `dir` (the hole's x and z): the
## wing on that side held out, both wings spread for a wind at or away from
## the field, folded in a calm.
func pose_for(dir: Vector2) -> String:
	if dir.length() < 0.01:
		return TUCKED
	var right := Vector2(transform.basis.x.x, transform.basis.x.z).normalized()
	var across := dir.normalized().dot(right)
	if across > 0.5:
		return OUT_R
	if across < -0.5:
		return OUT_L
	return SPREAD


## Show the fight: his pose, whether he stands in the gateway, the tail
## feathers left and whether he is freed.
func show_state(new_pose: String, on_ground: bool, feathers_left: int, is_freed := false) -> void:
	var hit := feathers_left < feathers
	var moved := on_ground != grounded
	var release := is_freed and not freed
	pose = new_pose if new_pose in POSES else TUCKED
	grounded = on_ground
	feathers = clampi(feathers_left, 0, FEATHERS)
	freed = is_freed
	if not is_inside_tree() or _figure == null:
		return
	_apply()
	if release:
		_shed()
	if moved or release:
		# He drops into the gateway, or lifts back up to the lintel.
		if _tween:
			_tween.kill()
		_rocker.rotation = Vector3.ZERO
		_tween = create_tween()
		_tween.tween_property(_rocker, "position", _stand(), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	elif hit:
		jolt()
	if hit and not release:
		_drop_feather()


func _apply() -> void:
	_figure_mat.albedo_texture = texture(_figure_key())
	_tail.visible = feathers > 0 and not grounded
	if feathers > 0:
		_tail_mat.albedo_texture = texture("tail_%d" % feathers)
	# The tail hangs from under him, down the lintel's face.
	var tall := TAIL_W * TAIL_GRID.y / TAIL_GRID.x
	_tail.position = Vector3(0, PERCH + 0.12 - tall, POST / 2 + 0.13)


## A hit: he rocks back, ruffled.
func jolt() -> void:
	if _tween:
		_tween.kill()
	_rocker.position = _stand()
	_tween = create_tween()
	_tween.tween_property(_rocker, "rotation:x", deg_to_rad(-10.0), 0.12).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_rocker, "rotation:x", 0.0, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## The fight from the start: on the lintel, dark, with all his feathers.
func reset() -> void:
	if _tween:
		_tween.kill()
	pose = TUCKED
	grounded = false
	feathers = FEATHERS
	freed = false
	if _figure:
		_rocker.rotation = Vector3.ZERO
		_rocker.position = _stand()
		_apply()


## A tail feather drifts down to the field and fades.
func _drop_feather() -> void:
	var f := MeshInstance3D.new()
	f.name = "Feather"
	var q := QuadMesh.new()
	q.size = Vector2(TAIL_W, TAIL_W * TAIL_GRID.y / TAIL_GRID.x) * 0.8
	f.mesh = q
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = texture("tail_1")   # one feather
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	f.material_override = mat
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.position = Vector3(0.3, PERCH - 0.6, POST / 2 + 0.5)
	add_child(f)
	var tw := f.create_tween()
	tw.set_parallel(true)
	tw.tween_property(f, "position:y", 0.3, 3.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(f, "position:x", 1.6, 3.2).set_trans(Tween.TRANS_SINE)
	tw.tween_property(f, "position:z", POST / 2 + 2.2, 3.2)
	tw.tween_property(f, "rotation:z", deg_to_rad(210.0), 3.2)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.8).set_delay(2.8)
	tw.chain().tween_callback(f.queue_free)


## Freed: the dark falls off him as black feathers.
func _shed() -> void:
	var p := CPUParticles3D.new()
	p.name = "Dark"
	p.one_shot = true
	p.explosiveness = 0.85
	p.amount = 50
	p.lifetime = 1.8
	var m := BoxMesh.new()
	m.size = Vector3(0.1, 0.01, 0.32)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.12, 0.18)
	m.material = mat
	p.mesh = m
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(1.6, 1.4, 0.2)
	p.direction = Vector3(0, 0.4, 1)
	p.spread = 70.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.0
	p.gravity = Vector3(0, -3.5, 0)
	p.angular_velocity_min = -260
	p.angular_velocity_max = 260
	p.position = _rocker.position + Vector3(0, 1.8, 0.3)
	add_child(p)
	p.emitting = true
	get_tree().create_timer(2.4).timeout.connect(p.queue_free)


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


## Paints the pictures a fight is sure to need (any thread): _ready starts
## this on a worker so a pose change mid-fight doesn't stall a frame.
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


## Paints one picture: "dark_<pose>", "gold_<pose>" or "tail_<n>".
static func paint(key: String) -> Image:
	var grid := GRID
	var shapes: Array = []
	if key.begins_with("tail_"):
		grid = TAIL_GRID
		shapes = _tail_shapes(int(key.trim_prefix("tail_")))
	else:
		shapes = _eagle_shapes(key.substr(5), key.begins_with("gold"))
	var img := Image.create(int(grid.x * SCALE), int(grid.y * SCALE), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for s in shapes:
		if s.get("body", false):
			Cutout._paint(img, s, 3.0, Cutout.CARD, SCALE)
	for s in shapes:
		if s.get("body", false):
			Cutout._paint(img, s, 1.5, Color(0.08, 0.07, 0.1), SCALE)
	for s in shapes:
		Cutout._paint(img, s, 0.0, s.col, SCALE)
	img.generate_mipmaps()
	return img


## His colours: {plume, wing, sheen, ruff, head, eye, beak}.
static func _palette(gold: bool) -> Dictionary:
	if gold:
		return {"plume": Color(0.58, 0.39, 0.19), "wing": Color(0.47, 0.3, 0.15), "sheen": Color(0.78, 0.58, 0.3),
				"ruff": Color(0.9, 0.82, 0.62), "head": Color(0.93, 0.88, 0.74), "eye": Color(1.0, 0.74, 0.25),
				"beak": Color(0.95, 0.76, 0.26)}
	return {"plume": Color(0.16, 0.17, 0.26), "wing": Color(0.12, 0.13, 0.2), "sheen": Color(0.29, 0.32, 0.47),
			"ruff": Color(0.36, 0.36, 0.5), "head": Color(0.2, 0.21, 0.31), "eye": Color(0.78, 0.52, 0.95),
			"beak": Color(0.6, 0.57, 0.5)}


# Wing tips on the picture's left (mirrored for the right), fanned from the shoulder.
const TIPS_OUT := [Vector2(8, 98), Vector2(12, 130), Vector2(28, 158), Vector2(52, 180), Vector2(80, 194), Vector2(104, 200)]
const TIPS_RAISED := [Vector2(20, 88), Vector2(22, 54), Vector2(40, 26), Vector2(68, 10), Vector2(98, 8)]
const TIPS_FORWARD := [Vector2(12, 148), Vector2(18, 188), Vector2(38, 222), Vector2(66, 240), Vector2(96, 246)]


## One wing as a fan of feathers from the shoulder. `side`: -1 the picture's
## left, +1 its right.
static func _fan(side: int, tips: Array, c: Dictionary) -> Array:
	var out := []
	var shoulder := Vector2(160 + side * 38, 112)
	# The feathers, and one between each pair so the wing is whole with a
	# scalloped edge.
	var all: Array[Vector2] = []
	for i in tips.size():
		var t: Vector2 = tips[i]
		if side > 0:
			t.x = 320.0 - t.x
		if i > 0:
			var mid := (all[all.size() - 1] + t) / 2.0
			all.append(shoulder + (mid - shoulder) * 0.94)
		all.append(t)
	for i in all.size():
		out.append({"t": "line", "a": shoulder, "b": all[i], "w": 27.0 if i == 0 else 23.0, "col": c.wing, "body": true})
	for i in all.size():
		var t := all[i]
		out.append({"t": "line", "a": shoulder.lerp(t, 0.55), "b": shoulder.lerp(t, 0.97), "w": 3.0, "col": c.sheen})
	# The covert feathers over the wing's root.
	var first := all[0]
	var last := all[all.size() - 1]
	out.append({"t": "line", "a": shoulder, "b": shoulder.lerp((first + last) / 2.0, 0.42), "w": 34.0, "col": c.plume})
	return out


## A wing folded along his side.
static func _folded(side: int, c: Dictionary) -> Array:
	var cx := 160.0 + side * 50.0
	return [
		{"t": "ellipse", "c": Vector2(cx, 158), "r": Vector2(23, 62), "col": c.wing, "body": true},
		{"t": "line", "a": Vector2(cx, 196), "b": Vector2(cx + side * 5, 234), "w": 13.0, "col": c.wing, "body": true},
		{"t": "line", "a": Vector2(cx + side * 4, 118), "b": Vector2(cx + side * 7, 196), "w": 4.5, "col": c.sheen},
		{"t": "line", "a": Vector2(cx - side * 6, 132), "b": Vector2(cx - side * 2, 206), "w": 4.0, "col": c.sheen},
	]


static func _eagle_shapes(p: String, gold: bool) -> Array:
	var c := _palette(gold)
	var dark := Color(0.08, 0.07, 0.1)
	var out: Array = []
	# Wings, behind everything.
	for side: int in [-1, 1]:
		var tips: Array = []
		match p:
			OUT_L:
				tips = TIPS_OUT if side < 0 else []
			OUT_R:
				tips = TIPS_OUT if side > 0 else []
			SPREAD:
				tips = TIPS_OUT
			RAISED:
				tips = TIPS_RAISED
			FORWARD:
				tips = TIPS_FORWARD
		out.append_array(_folded(side, c) if tips.is_empty() else _fan(side, tips, c))
	# Feathered legs and talons.
	for side: int in [-1, 1]:
		var lx := 160.0 + side * 19.0
		out.append({"t": "ellipse", "c": Vector2(lx, 214), "r": Vector2(17, 24), "col": c.plume, "body": true})
		for toe: float in [-12.0, 0.0, 12.0]:
			out.append({"t": "line", "a": Vector2(lx, 236), "b": Vector2(lx + toe, 249), "w": 6.0, "col": c.beak, "body": true})
	# Body and the ruffled chest.
	out.append({"t": "ellipse", "c": Vector2(160, 152), "r": Vector2(47, 70), "col": c.plume, "body": true})
	out.append({"t": "ellipse", "c": Vector2(160, 146), "r": Vector2(33, 50), "col": c.ruff})
	for row in 4:
		var y := 112.0 + row * 20.0
		for k in range(-2 + row / 2, 3 - row / 2):
			var x := 160.0 + k * 13.0 + (6.5 if row % 2 == 1 else 0.0)
			if absf(x - 160.0) > 27.0:
				continue
			out.append({"t": "line", "a": Vector2(x - 5, y), "b": Vector2(x, y + 7), "w": 2.5, "col": (c.ruff as Color).darkened(0.25)})
			out.append({"t": "line", "a": Vector2(x + 5, y), "b": Vector2(x, y + 7), "w": 2.5, "col": (c.ruff as Color).darkened(0.25)})
	# Neck ruff: a collar of points, like a vain bird's.
	for k in range(-3, 4):
		out.append({"t": "line", "a": Vector2(160 + k * 9, 92), "b": Vector2(160 + k * 13, 112), "w": 9.0, "col": c.head, "body": true})
	# Head and crest.
	for tuft: Array in [[-12.0, -24.0], [0.0, -2.0], [12.0, 22.0]]:
		out.append({"t": "line", "a": Vector2(160 + float(tuft[0]), 46), "b": Vector2(160 + float(tuft[1]), 18), "w": 8.0, "col": c.head, "body": true})
	out.append({"t": "ellipse", "c": Vector2(160, 68), "r": Vector2(31, 29), "col": c.head, "body": true})
	out.append({"t": "ellipse", "c": Vector2(150, 54), "r": Vector2(9, 5), "col": (c.head as Color).lightened(0.14)})
	# Eyes under a heavy brow (level once he is freed).
	for side: int in [-1, 1]:
		out.append({"t": "ellipse", "c": Vector2(160 + side * 14, 66), "r": Vector2(7.5, 6.5), "col": c.eye})
		if gold:
			out.append({"t": "ellipse", "c": Vector2(160 + side * 14, 66), "r": Vector2(3, 3.5), "col": dark})
		else:
			var lift := 3.0 if p == RAISED or p == FORWARD else 0.0
			out.append({"t": "line", "a": Vector2(160 + side * 25, 54 - lift), "b": Vector2(160 + side * 6, 61), "w": 5.0, "col": dark})
	# The hooked beak, open when his attack fires.
	if p == FORWARD:
		out.append({"t": "ellipse", "c": Vector2(160, 94), "r": Vector2(8, 12), "col": Color(0.42, 0.14, 0.14), "body": true})
		out.append({"t": "line", "a": Vector2(160, 102), "b": Vector2(160, 110), "w": 8.0, "col": (c.beak as Color).darkened(0.2), "body": true})
	out.append({"t": "line", "a": Vector2(160, 72), "b": Vector2(160, 88), "w": 15.0, "col": c.beak, "body": true})
	out.append({"t": "ellipse", "c": Vector2(160, 93), "r": Vector2(5.5, 6.5), "col": (c.beak as Color).darkened(0.25), "body": true})
	out.append({"t": "line", "a": Vector2(156, 74), "b": Vector2(156, 84), "w": 2.5, "col": (c.beak as Color).lightened(0.3)})
	return out


## The tail board: `n` feathers hanging from its top edge. The outer ones go
## first.
static func _tail_shapes(n: int) -> Array:
	var c := _palette(false)
	var out: Array = []
	var root := Vector2(64, 8)
	var tips := [Vector2(64, 88), Vector2(28, 80), Vector2(100, 80)]
	for i in clampi(n, 0, tips.size()):
		var t: Vector2 = tips[i]
		out.append({"t": "line", "a": root, "b": t, "w": 18.0, "col": c.plume, "body": true})
	for i in clampi(n, 0, tips.size()):
		var t: Vector2 = tips[i]
		out.append({"t": "line", "a": root.lerp(t, 0.15), "b": root.lerp(t, 0.95), "w": 3.0, "col": c.sheen})
		out.append({"t": "ellipse", "c": t, "r": Vector2(8, 6), "col": c.ruff})
	return out
