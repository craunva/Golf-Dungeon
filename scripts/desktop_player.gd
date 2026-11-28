extends Node3D
## Desktop controls: orbit camera behind the ball, pull-back putting.
##   Left mouse: press, drag toward you to fill the power meter, release to putt
##   Right mouse drag or A/D: aim (rotates the camera around the ball)
##   Mouse wheel: zoom.  R: reset.  Esc while charging: cancel.
##   L: toggle the aim line (off by default; read the aim from the putter face).

var game: Node   # set by main.gd before _ready

const MIN_DIST := 0.4
const MAX_DIST := 4.0
const DRAG_PIXELS_FOR_FULL := 300.0
const AIM_KEY_SPEED := 1.6      # rad/s
const SETTINGS_PATH := "user://settings.cfg"

var yaw := 0.0                   # 0 = looking down -Z, toward the cup
var pitch := deg_to_rad(-28.0)
var distance := 1.4
var charging := false
var power := 0.0                 # 0..1
var _drag_start := Vector2.ZERO
var _rotating := false

var camera: Camera3D
var _aim: MeshInstance3D
var _aim_mat: StandardMaterial3D
var _putter: Node3D
var _backswing := 0.0            # metres the putter head is drawn back
var _swinging := false
var _meter: ProgressBar
## Off by default for a bit more challenge; L toggles it and the choice is saved.
var show_aim_line := false


func _ready() -> void:
	# Start looking down the fairway from the tee.
	var d: Vector3 = game.hole.tee_direction()
	yaw = atan2(-d.x, -d.z)
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		show_aim_line = cfg.get_value("desktop", "show_aim_line", false)
	camera = Camera3D.new()
	camera.fov = 65
	camera.near = 0.02
	add_child(camera)
	camera.make_current()

	# Aim line from the ball; length shows power.
	_aim = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.012, 0.004, 1.0)
	_aim.mesh = bm
	_aim_mat = StandardMaterial3D.new()
	_aim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_aim_mat.albedo_color = Color(1, 1, 1, 0.8)
	_aim_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_aim.material_override = _aim_mat
	add_child(_aim)
	_aim.top_level = true

	# The club is the player's only visible body.
	_putter = PutterModel.build()
	_putter.top_level = true
	add_child(_putter)

	# Drag power meter, bottom centre, shown while charging.
	var layer := CanvasLayer.new()
	add_child(layer)
	_meter = ProgressBar.new()
	_meter.min_value = 0.0
	_meter.max_value = 1.0
	_meter.show_percentage = false
	_meter.custom_minimum_size = Vector2(320, 22)
	_meter.anchor_left = 0.5
	_meter.anchor_right = 0.5
	_meter.anchor_top = 1.0
	_meter.anchor_bottom = 1.0
	_meter.offset_left = -160
	_meter.offset_right = 160
	_meter.offset_top = -56
	_meter.offset_bottom = -34
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.95, 0.75, 0.2)
	_meter.add_theme_stylebox_override("fill", fill)
	_meter.visible = false
	layer.add_child(_meter)


func aim_direction() -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed and game.can_putt() and not _swinging:
					charging = true
					power = 0.0
					_drag_start = mb.position
				elif not mb.pressed and charging:
					charging = false
					if power > 0.02:
						_swing(power)
					power = 0.0
			MOUSE_BUTTON_RIGHT:
				_rotating = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				distance = clampf(distance * 0.9, MIN_DIST, MAX_DIST)
			MOUSE_BUTTON_WHEEL_DOWN:
				distance = clampf(distance * 1.1, MIN_DIST, MAX_DIST)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if charging:
			power = clampf((mm.position.y - _drag_start.y) / DRAG_PIXELS_FOR_FULL, 0.0, 1.0)
		elif _rotating:
			yaw -= mm.relative.x * 0.006
			pitch = clampf(pitch - mm.relative.y * 0.004, deg_to_rad(-80), deg_to_rad(-5))
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_R:
				charging = false
				game.reset_hole()
			KEY_ESCAPE:
				charging = false
				power = 0.0
			KEY_L:
				show_aim_line = not show_aim_line
				var cfg := ConfigFile.new()
				cfg.load(SETTINGS_PATH)   # keep any other saved settings
				cfg.set_value("desktop", "show_aim_line", show_aim_line)
				cfg.save(SETTINGS_PATH)


## Forward swing: the putter head travels to the ball, then the ball is hit.
func _swing(p: float) -> void:
	_swinging = true
	var dir := aim_direction()
	var tw := create_tween()
	tw.tween_property(self, "_backswing", 0.0, 0.06 + 0.06 * p).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		game.take_putt(dir, p * GolfBall.MAX_PUTT_SPEED)
		_swinging = false)


func _process(delta: float) -> void:
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		yaw += AIM_KEY_SPEED * delta
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		yaw -= AIM_KEY_SPEED * delta

	var target: Vector3 = game.ball.global_position
	var offset := Basis.from_euler(Vector3(pitch, yaw, 0)) * Vector3(0, 0, distance)
	var desired := target + offset
	camera.global_position = camera.global_position.lerp(desired, minf(1.0, 10.0 * delta)) if game.ball.linear_velocity.length() > 0.01 else desired
	camera.look_at(target, Vector3.UP)

	_meter.visible = charging
	_meter.value = power
	if charging:
		_backswing = power * 0.3
	_update_putter(target)

	_aim.visible = show_aim_line and game.can_putt()
	if _aim.visible:
		var length := 0.25 + power * 1.25
		var dir := aim_direction()
		# scaled_local stretches the line along its own length. Plain scaled()
		# stretches along world Z, which skewed the line off the real aim
		# (more so the further the aim turned from Z and the more power).
		_aim.global_basis = Basis.looking_at(dir, Vector3.UP).scaled_local(Vector3(1, 1, length))
		_aim.global_position = target + Vector3(0, -GolfBall.RADIUS + 0.003, 0) + dir * (length / 2 + GolfBall.RADIUS)
		_aim_mat.albedo_color = Color(1, 1, 1, 0.8).lerp(Color(1, 0.2, 0.1, 0.9), power)


## Stand the putter behind the ball, held by an unseen right-handed golfer.
func _update_putter(ball_pos: Vector3) -> void:
	_putter.visible = game.can_putt() or _swinging
	if not _putter.visible:
		return
	var dir := aim_direction()
	var head_pos := ball_pos - dir * (GolfBall.RADIUS + PutterModel.HEAD_SIZE.y / 2 + 0.01 + _backswing)
	head_pos.y = ball_pos.y - GolfBall.RADIUS + PutterModel.HEAD_SIZE.z / 2 + 0.002
	var golfer_side := -dir.cross(Vector3.UP)
	# No forward/back shaft lean: with the shaft square to the aim the face
	# points exactly along it, so the face can be read as the aim.
	var grip_dir := (Vector3.UP * 0.9 + golfer_side * 0.35).normalized()
	var grip_pos := head_pos + grip_dir * PutterModel.LENGTH
	# -Z down the shaft to the head, +Y (head front-back axis) along the aim.
	var z := (grip_pos - head_pos).normalized()
	var x := dir.cross(z).normalized()
	var y := z.cross(x)
	_putter.global_transform = Transform3D(Basis(x, y, z), grip_pos)
