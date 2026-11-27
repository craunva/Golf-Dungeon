extends XROrigin3D
## VR controls (OpenXR). The putter is held in the right hand and hits the ball
## by swinging it; the hit speed comes from how fast the putter head moves.
##   Left trigger: jump to the ball, standing side-on and facing across the line to the cup
##   Right thumbstick left/right: snap turn
##   Right B / Y button: reset the hole
##   Left grip + right grip together: swap putter hand

var game: Node   # set by main.gd before _ready

## Tilt of the shaft relative to the controller's grip pose. A guess that needs
## tuning on a headset: 0 means the shaft points straight out of the fist.
const SHAFT_PITCH_DEG := -15.0
const HEAD_SIZE := PutterModel.HEAD_SIZE
const HIT_GAIN := 1.25             # ball speed / head speed (a putter is ~1.3-1.7)
const MIN_HIT_SPEED := 0.08
const HIT_COOLDOWN := 0.6
const SNAP_TURN_DEG := 30.0

var camera: XRCamera3D
var left: XRController3D
var right: XRController3D
var putter_hand: XRController3D
var putter: Node3D
var head: Node3D

var _last_head_pos := Vector3.ZERO
var _head_velocity := Vector3.ZERO
var _cooldown := 0.0
var _turn_ready := true


func _ready() -> void:
	camera = XRCamera3D.new()
	camera.near = 0.02
	add_child(camera)
	left = _make_controller("left_hand", "LeftHand")
	right = _make_controller("right_hand", "RightHand")
	left.button_pressed.connect(_on_button.bind(left))
	right.button_pressed.connect(_on_button.bind(right))
	putter = _build_putter()
	_attach_putter(right)
	# Start beside the tee, facing the cup.
	await get_tree().process_frame
	move_to_ball()


func _make_controller(tracker: String, node_name: String) -> XRController3D:
	var c := XRController3D.new()
	c.name = node_name
	c.tracker = tracker
	c.pose = "grip"
	add_child(c)
	return c


func _build_putter() -> Node3D:
	var p := PutterModel.build()
	p.rotation_degrees = Vector3(SHAFT_PITCH_DEG, 0, 0)
	head = p.get_node("Head")
	return p


func _attach_putter(hand: XRController3D) -> void:
	if putter.get_parent():
		putter.get_parent().remove_child(putter)
	hand.add_child(putter)
	putter_hand = hand
	_last_head_pos = head.global_position


## Put the player 35 cm to the side of the ball, facing the cup (right-handed stance).
func move_to_ball() -> void:
	var ball_pos: Vector3 = game.ball.global_position
	var to_cup: Vector3 = game.hole.cup - ball_pos
	to_cup.y = 0
	if to_cup.length() < 0.01:
		to_cup = Vector3.FORWARD
	to_cup = to_cup.normalized()
	# Player stands side-on: the cup is to their left for a right-handed putter.
	var facing := to_cup.cross(Vector3.UP) if putter_hand == right else -to_cup.cross(Vector3.UP)
	var stand := ball_pos - facing * 0.35
	stand.y = 0
	# Rotate the origin so the headset looks along `facing`, then shift it so the
	# headset is over `stand`.
	var head_yaw := camera.transform.basis.get_euler().y
	var want_yaw := atan2(-facing.x, -facing.z)
	rotation.y = want_yaw - head_yaw
	var cam_offset := global_basis * Vector3(camera.position.x, 0, camera.position.z)
	global_position = Vector3(stand.x - cam_offset.x, 0, stand.z - cam_offset.z)
	_last_head_pos = head.global_position


func _on_button(button: String, hand: XRController3D) -> void:
	match button:
		"trigger_click":
			if hand == left:
				move_to_ball()
		"by_button":
			game.reset_hole()
			move_to_ball()
		"grip_click":
			var other := right if hand == left else left
			if other.is_button_pressed("grip_click"):
				_attach_putter(left if putter_hand == right else right)


func _physics_process(delta: float) -> void:
	# Snap turn on the right thumbstick.
	var stick := right.get_vector2("primary")
	if absf(stick.x) > 0.7 and _turn_ready:
		_turn_ready = false
		_snap_turn(-signf(stick.x) * deg_to_rad(SNAP_TURN_DEG))
	elif absf(stick.x) < 0.3:
		_turn_ready = true

	var pos := head.global_position
	_head_velocity = (pos - _last_head_pos) / delta
	_cooldown = maxf(0.0, _cooldown - delta)
	if _cooldown == 0.0 and game.can_putt():
		_check_hit(_last_head_pos, pos)
	_last_head_pos = pos


func _snap_turn(angle: float) -> void:
	# Turn around the headset, not the origin, so the player does not slide.
	var pivot := camera.global_position
	global_transform = Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -pivot) * global_transform
	global_position += pivot
	global_position.y = 0
	_last_head_pos = head.global_position


## Swept test: did the putter head pass through the ball this physics step?
func _check_hit(from: Vector3, to: Vector3) -> void:
	var ball_pos: Vector3 = game.ball.global_position
	var flat_speed := Vector2(_head_velocity.x, _head_velocity.z).length()
	if flat_speed < MIN_HIT_SPEED:
		return
	var reach := GolfBall.RADIUS + HEAD_SIZE.x * 0.5
	var closest := Geometry3D.get_closest_point_to_segment(ball_pos, from, to)
	var d := closest - ball_pos
	if Vector2(d.x, d.z).length() > reach or absf(d.y) > GolfBall.RADIUS + HEAD_SIZE.z:
		return
	var dir := Vector3(_head_velocity.x, 0, _head_velocity.z)
	if game.take_putt(dir, flat_speed * HIT_GAIN):
		_cooldown = HIT_COOLDOWN
		putter_hand.trigger_haptic_pulse("haptic", 0.0, clampf(flat_speed, 0.2, 1.0), 0.08, 0.0)
