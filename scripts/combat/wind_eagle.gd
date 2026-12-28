class_name WindEagle
extends Node3D
## Hræsvelgr, the Wind-Eagle (Chapter 2 boss, design doc build step 4): a
## huge, vain, ruffled bird on the lintel of the harbour gate, a carved and
## painted board like the Mound-King (CarvedArt; carved by
## tools/enemy_art/bosses.py on the grids below). Not a horror.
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

## Read ahead on a worker (the rest are read when first shown).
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
	_figure = _board("Figure", "wind_eagle_" + _figure_key(), WIDTH, GRID)
	_figure_mat = _figure.material_override
	_rocker.add_child(_figure)
	_tail = _board("Tail", "wind_eagle_tail_%d" % feathers, TAIL_W, TAIL_GRID)
	_tail_mat = _tail.material_override
	_tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_tail)
	_rocker.position = _stand()
	_apply()
	_task = WorkerThreadPool.add_task(prepare, false, "WindEagle boards")


func _exit_tree() -> void:
	if _task >= 0:
		ThreadJoin.wait_task(_task)
		_task = -1


## A picture quad standing on its bottom edge.
func _board(n: String, key: String, width: float, grid: Vector2i) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	q.name = n
	var mesh := QuadMesh.new()
	var size := Vector2(width, width * grid.y / grid.x)
	mesh.size = size
	mesh.center_offset = Vector3(0, size.y / 2, 0)
	q.mesh = mesh
	q.material_override = CarvedArt.material(key)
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
	CarvedArt.wear(_figure_mat, "wind_eagle_" + _figure_key())
	_tail.visible = feathers > 0 and not grounded
	if feathers > 0:
		CarvedArt.wear(_tail_mat, "wind_eagle_tail_%d" % feathers)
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

## A board's picture: "dark_<pose>", "gold_<pose>" or "tail_<n>".
static func texture(key: String) -> Texture2D:
	return CarvedArt.picture("wind_eagle_" + key)


static func prepare() -> void:
	CarvedArt.prepare(KEYS.map(func(k): return "wind_eagle_" + k))
