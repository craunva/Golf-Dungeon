extends XROrigin3D
## VR controls (OpenXR). The putter is held in one hand and hits the ball by
## swinging it; the hit speed comes from how fast the putter head moves.
## Everything can be done with the putter hand alone (right by default):
##   Putter-hand stick forward/back: walk the way that controller points
##   Putter-hand stick left/right: snap turn
##   A (or X): jump to the ball, standing side-on to the line to the cup;
##   once the hole is over, move on instead (next hole of a run, back to the
##   mead hall: whatever Enter does on desktop, CombatPlay.continue_action)
##   B (or Y): reset the hole
##   Putter-hand stick click: open/close the menu (laser pointer on the putter
##   hand, trigger picks; the putter is put away while it is open)
## Extras for the other hand:
##   Other stick: walk in any direction (strafe too)
##   Other stick click: comfort vignette on/off (also in the menu)
##   Left trigger: jump to the ball
##   Left menu button: open/close the menu
##   Left grip + right grip together: swap putter hand (also in the menu)
##   Near the ball, hold one grip and push that hand's stick left/right: circle
##   around the ball to aim (keeps the same distance, the ball stays in front)
##
## Everything marked GUESS was set without a headset on and is meant to be
## tuned by playing. They are all near the top of this file.

var game: Node   # set by main.gd before _ready

# --- Putter grip -------------------------------------------------------------
## Tilt of the shaft relative to the controller's grip pose: THE one number to
## tune how the club sits in the hand. 0 means the shaft points straight out of
## the front of the fist; more negative tips the head back toward you (down
## when the controller points forward). The head, its hit box and the floor
## stretch all hang off the shaft, so they follow this automatically.
## History: -15 felt angled too far forward in the headset (Casey, Quest 3 via
## Virtual Desktop, 2026-12-02), so tilted back 12 degrees to -27. If it now
## feels too far back, go toward -20; still too far forward, toward -30.
const SHAFT_PITCH_DEG := -27.0
## Roll of the putter around its shaft, so the face points out of the palm
## (the way a right-handed golfer's right palm faces the target). The same for
## both hands: the blade hits off either side, and this keeps its toe pointing
## away from the player (the shaft joins the head near the heel).
const FACE_ROLL_DEG := 90.0
## Keep the putter head's sole flat on the floor however the controller is
## tilted, so only the face direction follows the hand. Set false to have the
## head follow the controller rigidly.
## Casey (2026-12-14): the putter is one rigid object on the controller that
## can only lengthen; the head sits at a fixed angle to the grip always. So
## both this and LOCK_TWIST are off. true brings the levelling back.
const KEEP_HEAD_LEVEL := false
## Ignore the controller's twist around its own long axis, so rolling the wrist
## does not swing the head or turn the face (Casey, 2026-12-09: the head yawed
## left and right with every twist). The face then follows only where the
## controller points (turn the hand left or right to aim). false = the club
## follows the full controller rotation, twist included.
const LOCK_TWIST := false
## Fixed turn of the head about the shaft, counterclockwise seen from the
## grip end for the right hand (mirrored for the left). Casey (2026-12-13): the
## head felt twisted a few degrees clockwise, making straight putts hard. Turns
## the drawn head, its hit box and the face aim together. 4 was still a bit
## clockwise (Casey, 2026-12-14), so 6.
const FACE_YAW_DEG := 6.0
## Controller pitch (sine of the angle below horizontal) past which the aim
## heading starts coming from the controller's top instead of its pointing
## direction, since pointing straight down has no heading. 0.87 = 60 degrees.
const TWIST_STEEP_START := 0.87
## Steadies the putter against tracking jitter, which the long shaft magnifies.
## 0 = rigidly follows the controller, 1 = heavy smoothing. The smoothing backs
## off as the head speeds up, so a real swing stays quick and keeps its speed.
## GUESS: 0.8 (0.6 was better than nothing but still shook, Casey 2026-11-28).
var putter_stability := 0.8
## Stretch or shrink the shaft every frame so the head's sole rests on the
## floor under it, however high the hand is held. false = fixed length.
const AUTO_LENGTH := true
const MIN_LENGTH := 0.35
const MAX_LENGTH := 1.6
## Below this downward tilt of the shaft (sine of the angle under horizontal,
## 0.35 = about 20 degrees) the floor is too far along the shaft to reach, so the
## club eases back to its normal length instead.
const AUTO_LENGTH_MIN_DROP := 0.35
## Head speed (m/s) at and above which there is no smoothing at all.
const STABILITY_FULL_SPEED := 0.6
## Head speed (m/s) treated as jitter, not movement: below it the smoothing
## stays fully on. GUESS.
const STABILITY_JITTER_SPEED := 0.12
const SPEED_FILTER_RATE := 18.0    # how quickly the smoothing notices a swing (1/s)

# --- Hitting -----------------------------------------------------------------
## How far down the shaft from the grip the hearts sit (m). GUESS.
const SHAFT_HEARTS_DOWN := 0.3
const HEAD_SIZE := PutterModel.HEAD_SIZE
## Swing power curve: ball speed = HIT_GAIN * head_speed ^ HIT_CURVE (m/s).
## Roll-out grows with the square of ball speed, so a straight multiplier makes
## distance jump with every bit of extra swing; the curve evens that out.
## History: a straight 1.25x was too touchy; then 1.53 x h^0.58 with a slam
## slope of 1.0 made tiny taps too strong and the 9 m/s cap too easy to reach
## (Casey, 2026-11-28). Now everything is lower: roughly 0.2 m/s head ->
## 0.35 m/s ball (a few cm of roll), 0.5 -> 0.7 m/s (about 0.3 m), 1 -> 1.15 m/s
## (about 0.75 m), 2 -> 1.9 m/s (about 2 m). GUESS: tune in headset.
## HIT_GAIN is the ball speed from a 1 m/s swing.
## The curve now lives in BallPhysics so the desktop mouse swing shares it.
const HIT_GAIN := BallPhysics.HIT_GAIN
## 1 = straight multiplier, lower = more even (soft taps boosted). GUESS: 0.72.
const HIT_CURVE := BallPhysics.HIT_CURVE
## Above this head speed (m/s) every extra 1 m/s of swing adds HIT_SLAM_GAIN
## m/s of ball speed, so only a real slam reaches the VR cap (12 m/s ball),
## at about 12.6 m/s head speed. A hard 6 m/s swing gives about 5.7 m/s.
const HIT_CURVE_END := BallPhysics.HIT_CURVE_END
const HIT_SLAM_GAIN := BallPhysics.HIT_SLAM_GAIN
const MIN_HIT_SPEED := 0.08
const HIT_COOLDOWN := 0.6
## How much the putter face, rather than the path of the swing, decides where
## the ball goes. Real putts start about 80 to 90% along the face. GUESS: 0.85.
## 0 = ball follows the swing path only (the old behaviour), 1 = face only.
const FACE_AIM_WEIGHT := 0.85
## The face can turn the ball at most this far off the swing path (degrees),
## so a wild wrist flick cannot send it sideways.
const FACE_AIM_MAX_DEG := 30.0

# --- Warp to ball --------------------------------------------------------------
## How far to the side of the ball the headset lands (metres). GUESS.
const WARP_SIDE_OFFSET := 0.35
## true: stand side-on like a golfer, cup to your left (right-handed).
## false: stand beside the ball looking straight at the cup.
const WARP_SIDE_ON := true
const TRIGGER_PRESS := 0.6         # analog trigger value that counts as a press
const TRIGGER_RELEASE := 0.3

# --- Movement ------------------------------------------------------------------
## Walking speed with the left stick, m/s. GUESS: slow, for comfort.
const MOVE_SPEED := 1.4
## true: the stick walks the way the controller holding it points.
## false: the way the headset is looking.
const MOVE_WITH_CONTROLLER := true
const STICK_DEADZONE := 0.2
const SNAP_TURN_DEG := 30.0
## Grip + stick circles the player around the ball (Casey, 2026-12-09) when the
## headset is within ORBIT_RANGE (m, flat) of it. Full stick turns
## ORBIT_SPEED_DEG a second. GUESSes.
const ORBIT_RANGE := 1.5
const ORBIT_SPEED_DEG := 60.0
const GRIP_PRESS := 0.6            # analog grip value that counts as held
## Highest step the floor-follow will climb onto (hole floors step by 0.5 m).
const MAX_STEP_UP := 0.6
## How fast the player's height eases to the floor below the headset (1/s).
const FLOOR_FOLLOW_RATE := 12.0

# --- Comfort vignette ------------------------------------------------------------
## Darkens the edge of view while moving with the stick or snap turning.
var vignette_enabled := true
## How far the clear circle closes while moving. 1.0 = edge of view, smaller =
## tighter tunnel. GUESS.
const VIGNETTE_MOVING_RADIUS := 0.65
const VIGNETTE_FADE := 0.25        # softness of the edge
const VIGNETTE_SPEED := 6.0        # how quickly it opens and closes (1/s)
const VIGNETTE_OPEN := 1.6         # radius at which it is fully off screen

var camera: XRCamera3D
var left: XRController3D
var right: XRController3D
var putter_hand: XRController3D
var putter: Node3D
var head: Node3D

var _last_head_local := Vector3.ZERO   # head position in origin space last step
var _head_velocity := Vector3.ZERO
var _cooldown := 0.0
var _turn_ready := true
var _warp_ready := true
var _moving := false
var _prev_head_target := Vector3.ZERO
var _head_target_vel := Vector3.ZERO
var _length := PutterModel.LENGTH
var _floor_under_head := 0.0
var _untwist := Basis.IDENTITY          # twist-free hand rotation, carried frame to frame
var _untwist_set := false
var _putter_offset := Transform3D.IDENTITY   # grip-pose -> putter, from the constants above
var _vignette: MeshInstance3D
var _vignette_radius := VIGNETTE_OPEN
var _comfort_pulse := 0.0             # keeps the vignette closed briefly after a snap turn
var _toast: Label3D
var _toast_time := 0.0

# --- In-hole menu ------------------------------------------------------------------
## Where the menu opens, relative to the headset (metres). GUESS.
const MENU_DISTANCE := 0.75
const MENU_DROP := 0.2
var menu_open := false
var menu_panel: VRPanel
var pointer: VRPointer
var _menu_score: Label
var _menu_vignette: Button
var _menu_trail: Button
var _menu_look := {}   # part of GhostLook -> Button
var _menu_ball: Button
var _menu_volume: Button
var _menu_effects: Button
var _menu_music: Button
var _menu_continue: Button
var _menu_reset: Button
var _menu_leave: Button
var _menu_replay: Button


func _ready() -> void:
	camera = XRCamera3D.new()
	camera.near = 0.02
	add_child(camera)
	left = _make_controller("left_hand", "LeftHand")
	right = _make_controller("right_hand", "RightHand")
	left.button_pressed.connect(_on_button.bind(left))
	right.button_pressed.connect(_on_button.bind(right))
	putter = PutterModel.build(GhostLook.current().club)
	add_to_group(GhostLook.GROUP)   # set_look
	head = putter.get_node("Head")
	_build_shaft_hearts()
	pointer = VRPointer.new()
	pointer.name = "Pointer"
	pointer.tracker = "right_hand"
	pointer.enabled = false
	add_child(pointer)
	_attach_putter(right)
	_build_vignette()
	_build_toast()
	wrist = WristCard.new()
	add_child(wrist)
	_build_menu()
	# Start beside the tee, facing the cup (the hub: on foot at its spawn).
	await get_tree().process_frame
	var spawn: Vector3 = game.get("spawn_point") if game and game.get("spawn_point") != null else Vector3.INF
	if spawn != Vector3.INF:
		stand_at(spawn, game.get("spawn_dir"))
	else:
		move_to_ball()


## The hole card on the off-hand wrist, shown while you look at it.
var wrist: WristCard
## The end-of-run scoreboard floating in front of you (VR has no screen HUD).
var run_board: VRPanel


## main.gd: what the hole card shows (HoleCard info).
func show_hud_info(info: Dictionary) -> void:
	if wrist:
		wrist.show_info(info)


## main.gd: the run is over: put the scoreboard up in front of the player,
## once, where they look (replaces the old text over the cup).
func show_run_over(run: RunState, footer: String) -> void:
	if run_board and is_instance_valid(run_board):
		return
	run_board = VRPanel.create(Vector2(560, 760), 0.9)
	run_board.name = "RunBoard"
	run_board.body.collision_layer = 0
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	run_board.set_ui(center)
	center.add_child(RunScoreboard.build(run, footer.split("  ", false, 1)[-1]))
	get_parent().add_child(run_board)
	var eyes := camera.global_transform
	var fwd := -eyes.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var at := eyes.origin + fwd * 1.3
	run_board.global_position = Vector3(at.x, eyes.origin.y - 0.1, at.z)
	run_board.look_at(run_board.global_position - fwd, Vector3.UP)


## A short line in front of the eyes (CombatPlay: the last golfer's timer).
func toast(text: String, seconds := 2.0) -> void:
	_show_toast(text)
	_toast_time = seconds


## Hearts on the club shaft (combat design doc: you see them while lining
## up). A small label part way down the shaft, turned to face the headset.
## CombatPlay sets the text through set_hearts_text().
var shaft_hearts: Label3D


func _build_shaft_hearts() -> void:
	shaft_hearts = Label3D.new()
	shaft_hearts.name = "ShaftHearts"
	shaft_hearts.font_size = 40
	shaft_hearts.pixel_size = 0.0008
	shaft_hearts.outline_size = 8
	shaft_hearts.modulate = Color(1.0, 0.4, 0.38)
	shaft_hearts.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	shaft_hearts.no_depth_test = true
	shaft_hearts.position = Vector3(0.02, 0, -SHAFT_HEARTS_DOWN)
	putter.add_child(shaft_hearts)


func set_hearts_text(t: String) -> void:
	if shaft_hearts:
		shaft_hearts.text = t


func _make_controller(tracker: String, node_name: String) -> XRController3D:
	var c := XRController3D.new()
	c.name = node_name
	c.tracker = tracker
	c.pose = "grip"
	add_child(c)
	return c


func _attach_putter(hand: XRController3D) -> void:
	# The putter lives under the origin (so walking and turning carry it
	# rigidly) and chases the hand in _process, smoothed.
	if putter.get_parent() != self:
		if putter.get_parent():
			putter.get_parent().remove_child(putter)
		add_child(putter)
	putter_hand = hand
	if pointer:
		pointer.tracker = hand.tracker
	# Euler order YXZ: roll around the shaft first, then tilt.
	_putter_offset = Transform3D(Basis.from_euler(Vector3(deg_to_rad(SHAFT_PITCH_DEG), 0, deg_to_rad(FACE_ROLL_DEG))), Vector3.ZERO)
	head.transform = Transform3D(fixed_head_basis(hand != left), head.position)
	snap_putter()
	_last_head_local = to_local(head.global_position)


## Where the putter would be if it were held rigidly, in origin space.
## With LOCK_TWIST the twist-free hand rotation is carried from frame to frame
## (`carry_untwisted`), so the club can point anywhere, straight up included.
func _putter_target(delta := 0.0) -> Transform3D:
	var hand := putter_hand.transform
	if LOCK_TWIST:
		if not _untwist_set:
			_untwist = untwisted(hand.basis)
			_untwist_set = true
		_untwist = carry_untwisted(_untwist, hand.basis, delta)
		hand.basis = _untwist
	return hand * _putter_offset


## How fast the carried twist-free frame eases back to level (1/s). GUESS.
const UNTWIST_LEVEL_RATE := 10.0


## Follow the controller's pointing direction from the last twist-free frame
## `prev` by the shortest turn (so twist never enters and no direction is
## special), then ease the frame's right side back to level, the frame
## `untwisted` gives. Pointing up there is no level heading to trust, so near
## straight up the frame is only carried, and while the controller points
## above the horizon a frame that came over the top is left the way it came
## (Casey, 2026-12-14: the club freaked out and could not be pointed up).
static func carry_untwisted(prev: Basis, hand: Basis, delta: float) -> Basis:
	var b := hand.orthonormalized()
	var f := -b.z
	var from := -prev.z
	var carried := prev
	if from.dot(f) < 0.999999:
		carried = Basis(Quaternion(from, f)) * prev
	var z := -f
	var x := carried.x - z * carried.x.dot(z)
	if x.length_squared() < 1e-8:
		return untwisted(b)
	x = x.normalized()
	var off := x.signed_angle_to(untwisted(b).x, f)
	var trust := 1.0
	if f.y > 0.0:
		trust = smoothstep(0.3, 0.7, Vector2(f.x, f.z).length())
		if absf(off) > PI / 2:
			off -= signf(off) * PI
	x = x.rotated(f, off * trust * (1.0 - exp(-UNTWIST_LEVEL_RATE * delta)))
	return Basis(x, z.cross(x), z)


## The controller rotation with its twist around its own long axis (-Z) taken
## out: same pointing direction, its right side kept level. The heading comes
## from where the controller points; when it points steeply down that gets
## unstable, so its top (which then faces away) takes over.
static func untwisted(b: Basis) -> Basis:
	b = b.orthonormalized()
	var f := -b.z
	var heading := Vector3(f.x, 0, f.z)
	var steep := smoothstep(TWIST_STEEP_START, 1.0, -f.y)
	if steep > 0.0:
		var top := Vector3(b.y.x, 0, b.y.z)
		heading = heading * (1.0 - steep) + top * steep
	if heading.length_squared() < 1e-6:
		return b
	var x := heading.normalized().cross(Vector3.UP)
	var z := -f
	x = (x - z * x.dot(z)).normalized()
	return Basis(x, z.cross(x), z)


## Put the putter exactly in the hand, with no smoothing.
func snap_putter() -> void:
	_untwist_set = false
	putter.transform = _putter_target()
	_prev_head_target = putter.transform * head.position
	_head_target_vel = Vector3.ZERO
	_level_head()


## Low-pass the putter toward the hand. The follow rate rises with how fast the
## head is moving, so small jitter is filtered but a swing is not damped.
func _smooth_putter(delta: float) -> void:
	var target := _putter_target(delta)
	if putter_stability <= 0.0 or delta <= 0.0:
		putter.transform = target
		return
	# Speed of the hand's head point, itself low-passed: jitter averages out to
	# almost nothing, a swing does not (the "one euro filter" idea).
	var head_target := target * head.position
	var raw_vel := (head_target - _prev_head_target) / delta
	_prev_head_target = head_target
	_head_target_vel = _head_target_vel.lerp(raw_vel, 1.0 - exp(-SPEED_FILTER_RATE * delta))
	var fast := clampf((_head_target_vel.length() - STABILITY_JITTER_SPEED) / (STABILITY_FULL_SPEED - STABILITY_JITTER_SPEED), 0.0, 1.0)
	# Follow rate per second: slow when still (heavier with more stability),
	# effectively instant at swing speed. Rotation gets the heavier filter:
	# a tiny wrist tremble swings the head a long way at the end of the shaft,
	# while the grip position itself barely shakes.
	var s := clampf(putter_stability, 0.0, 1.0)
	var pos_rate := lerpf(lerpf(60.0, 10.0, s), 400.0, fast * fast)
	var rot_rate := lerpf(lerpf(60.0, 5.0, s), 400.0, fast * fast)
	var a_pos := 1.0 - exp(-pos_rate * delta)
	var a_rot := 1.0 - exp(-rot_rate * delta)
	var b := putter.transform.basis.get_rotation_quaternion().slerp(target.basis.get_rotation_quaternion(), a_rot)
	putter.transform = Transform3D(Basis(b), putter.transform.origin.lerp(target.origin, a_pos))


## The head's fixed rotation on the shaft: PutterModel's lie angle, then turned
## FACE_YAW_DEG about the head's own upright.
static func fixed_head_basis(right_handed: bool) -> Basis:
	return PutterModel.head_basis() * Basis(Vector3.BACK, deg_to_rad(FACE_YAW_DEG) * (1.0 if right_handed else -1.0))


## The way the putter face points (the swing direction it is set up for).
## PutterModel's head has its face along +Y.
func face_direction() -> Vector3:
	return putter.global_basis.y.normalized()


## Turn the head so its sole is flat and its face looks along the flattened
## face direction. Only the look of the club changes; the hit test uses the
## head's position and velocity.
func _level_head() -> void:
	if not KEEP_HEAD_LEVEL:
		return
	var face := face_direction()
	face.y = 0
	if face.length() < 0.2:
		return   # face pointing at the floor or sky: leave it as it is
	var yaw := deg_to_rad(FACE_YAW_DEG) * (1.0 if putter_hand != left else -1.0)
	face = face.normalized().rotated(Vector3.UP, yaw)
	head.global_basis = Basis(face.cross(Vector3.UP), face, Vector3.UP)


## Floor height under the ball (the ball's centre sits one radius above it).
func _ball_floor() -> Vector3:
	var b: Vector3 = game.ball.global_position
	return Vector3(b.x, b.y - GolfBall.RADIUS, b.z)


## Put the player beside the ball where it lies now, on the floor it lies on,
## facing for a putt at the cup.
func move_to_ball() -> void:
	var ball_pos := _ball_floor()
	var to_cup: Vector3 = game.hole.cup - ball_pos
	to_cup.y = 0
	if to_cup.length() < 0.01:
		to_cup = Vector3.FORWARD
	to_cup = to_cup.normalized()
	var facing := to_cup
	var stand := ball_pos
	if WARP_SIDE_ON:
		# Side-on: the cup is to the left for a right-handed putter, and the
		# ball sits in front of the player's feet.
		facing = to_cup.cross(Vector3.UP) if putter_hand == right else -to_cup.cross(Vector3.UP)
		stand = ball_pos - facing * WARP_SIDE_OFFSET
	else:
		# Beside the ball on the putter side, looking down the line.
		var side := to_cup.cross(Vector3.UP)   # player's right when facing the cup
		stand = ball_pos + (side if putter_hand == right else -side) * WARP_SIDE_OFFSET
	stand_at(Vector3(stand.x, ball_pos.y, stand.z), facing)


## Put the player on floor point `stand`, the headset looking along `facing`:
## the origin turns so the headset faces that way, then shifts so the headset
## is over the point.
func stand_at(stand: Vector3, facing: Vector3) -> void:
	var head_yaw := camera.transform.basis.get_euler().y
	var want_yaw := atan2(-facing.x, -facing.z)
	rotation = Vector3(0, want_yaw - head_yaw, 0)
	var cam_offset := global_basis * Vector3(camera.position.x, 0, camera.position.z)
	global_position = Vector3(stand.x - cam_offset.x, stand.y, stand.z - cam_offset.z)
	_last_head_local = to_local(head.global_position)


## Connected run: the next hole is on and its ball waits on the tee. The
## player walks there (stick, or for real) or jumps with A as on any hole.
func walk_to_hole(_points: Array) -> void:
	# No hole names in the game (Casey, 2026-12-20).
	var n: String = game.hud_info().hole if game.has_method("hud_info") else ""
	_show_toast(("Hole %s: walk to the tee  (A: jump there)" % n) if n != "" else "Walk to the tee  (A: jump there)")
	_toast_time = 4.0


func _on_button(button: String, hand: XRController3D) -> void:
	if button == "menu_button" or (button == "primary_click" and hand == putter_hand):
		toggle_menu()
		return
	if menu_open:
		return   # A/B/grips do nothing while pointing at the menu
	var replay: PuttReplay = game.get("replay") if game else null
	if replay and replay.playing:
		# The replay screen is up: A next view, B back.
		if button == "ax_button":
			replay.next_view()
		elif button == "by_button":
			replay.stop()
		return
	match button:
		"ax_button":
			if not _continue():
				move_to_ball()
		"by_button":
			# Deferred: controller signals can arrive in the middle of the
			# frame's XR/physics work, and the ball reset must not race it.
			_reset_hole.call_deferred()
		"primary_click":
			toggle_vignette()
		"grip_click":
			var other := right if hand == left else left
			if other.is_button_pressed("grip_click"):
				swap_putter_hand()


## The pause menu's "Replay last putt": the replay plays on a screen that
## floats in front of the headset (PuttReplay).
func _start_replay() -> void:
	var replay: PuttReplay = game.get("replay") if game else null
	if replay == null or not replay.play():
		_show_toast("No putt to replay yet")


func toggle_ball_trail() -> void:
	BallTrail.set_enabled(not BallTrail.enabled)
	_refresh_menu()


## Cycles the ball's look (BallLook.STYLES); the ball repaints at once.
func next_ball_style() -> void:
	BallLook.next_style()
	_refresh_menu()


## Cycles one part of this player's look (GhostLook: body, cloth, hat, club);
## the others see it, and we see the club.
func next_look(part: String) -> void:
	GhostLook.next(part)


## A new look was picked, here or at the cosmetics station (GhostLook.GROUP).
func set_look(look: Dictionary) -> void:
	PutterModel.set_style(putter, look.club)
	_refresh_menu()


## Where this player's ghost body stands for the others: on the floor under
## the headset, facing where it looks. Always first person (our own is never
## shown in the headset).
func avatar_pose() -> Dictionary:
	var c := camera.global_position
	var b := camera.global_basis
	var f := -b.z + b.y   # still a heading when looking straight down
	f.y = 0.0
	if f.length() < 0.01:
		f = -global_basis.z
	return {"pos": Vector3(c.x, global_position.y, c.z), "yaw": atan2(-f.x, -f.z), "first_person": true}


func toggle_vignette() -> void:
	vignette_enabled = not vignette_enabled
	_show_toast("Comfort vignette %s" % ("on" if vignette_enabled else "off"))
	_refresh_menu()


func swap_putter_hand() -> void:
	_attach_putter(left if putter_hand == right else right)
	_refresh_menu()


func _reset_hole() -> void:
	game.reset_hole()
	await get_tree().physics_frame
	move_to_ball()


func _process(delta: float) -> void:
	_smooth_putter(delta)
	# See-through while the round keeps us from putting (Casey, 2026-12-20).
	var wait: bool = game != null and game.has_method("can_putt") \
			and not game.can_putt() and _cooldown == 0.0
	PutterModel.fade_toward(putter, PutterModel.WAIT_TRANSPARENCY if wait else 0.0, delta)
	_fit_length(delta)
	_level_head()
	_update_vignette(delta)
	var off_hand := left if putter_hand == right else right
	# The card by the raised off hand, or by the putter's grip when the
	# club is held up (Casey, 2026-12-21).
	wrist.follow_hands([off_hand.global_transform, putter_hand.global_transform], camera.global_transform, delta, menu_open)
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast.visible = _toast_time > 0.0


func _physics_process(delta: float) -> void:
	if menu_open:
		# The putter is away and the sticks and trigger belong to the pointer.
		_moving = false
		_follow_floor(delta)
		return
	# Left trigger warps to the ball. Read the analog value with our own
	# threshold rather than the trigger_click button, which some runtimes
	# (Virtual Desktop) may not report as a press.
	var trig := left.get_float("trigger")
	if trig > TRIGGER_PRESS and _warp_ready:
		_warp_ready = false
		move_to_ball()
	elif trig < TRIGGER_RELEASE:
		_warp_ready = true

	# Putter-hand stick: left/right snap turns, forward/back walks. Whichever
	# axis is pushed further wins, so walking never turns by accident.
	var off_hand := left if putter_hand == right else right
	var orbit := orbit_stick()
	if orbit != 0.0:
		# Grip held near the ball: the stick circles the ball instead of
		# walking or snap turning.
		_turn_ready = false
		_moving = true
		orbit_ball(orbit * deg_to_rad(ORBIT_SPEED_DEG) * delta)
		_follow_floor(delta)
		_measure_floor_under_head()
		_track_head(delta)
		return
	var stick := putter_hand.get_vector2("primary")
	var turning := is_turn(stick)
	if turning and absf(stick.x) > 0.7 and _turn_ready:
		_turn_ready = false
		_snap_turn(-signf(stick.x) * deg_to_rad(SNAP_TURN_DEG))
	elif absf(stick.x) < 0.3:
		_turn_ready = true
	var off_stick := off_hand.get_vector2("primary")
	var walk := walk_input(stick, off_stick)
	var walk_hand := off_hand if walk == off_stick and walk != Vector2.ZERO else putter_hand
	_moving = walk.length() >= STICK_DEADZONE
	_move(walk, delta, walk_hand)
	_follow_floor(delta)
	_measure_floor_under_head()
	_track_head(delta)


func _track_head(delta: float) -> void:
	# Track the head in origin space so walking or turning does not count as a
	# swing; only the hand moving does.
	var pos := head.global_position
	var local := to_local(pos)
	_head_velocity = global_basis * (local - _last_head_local) / delta
	var from := to_global(_last_head_local)
	_cooldown = maxf(0.0, _cooldown - delta)
	if _cooldown == 0.0 and game.can_putt():
		_check_hit(from, pos)
	_last_head_local = local


## Is this controller's grip held? Reads the analog value with our own
## threshold too, like the trigger, in case a runtime does not report the click.
static func grip_held(hand: XRController3D) -> bool:
	return hand.get_float("grip") > GRIP_PRESS or hand.is_button_pressed("grip_click")


## Is the headset close enough to the ball to circle it?
func near_ball() -> bool:
	if game == null or game.ball == null:
		return false
	var d: Vector3 = game.ball.global_position - camera.global_position
	return Vector2(d.x, d.z).length() <= ORBIT_RANGE


## Sideways stick (-1..1, deadzone taken out) of the one hand whose grip is
## held, when near the ball; 0 otherwise. Both grips at once swap hands instead.
func orbit_stick() -> float:
	var r := grip_held(right)
	var l := grip_held(left)
	if r == l or not near_ball():
		return 0.0
	var x := (right if r else left).get_vector2("primary").x
	if absf(x) < STICK_DEADZONE:
		return 0.0
	return signf(x) * (absf(x) - STICK_DEADZONE) / (1.0 - STICK_DEADZONE)


## Circle the player around the ball by `angle` (radians; positive = stick
## right, moving to your right with the ball kept in front). The distance to
## the ball and the height stay the same.
func orbit_ball(angle: float) -> void:
	var pivot: Vector3 = game.ball.global_position
	pivot.y = global_position.y
	global_transform = Transform3D(Basis(Vector3.UP, angle), pivot) * Transform3D(Basis.IDENTITY, -pivot) * global_transform


## True when the putter-hand stick is pushed more sideways than forward/back.
static func is_turn(putter_stick: Vector2) -> bool:
	return absf(putter_stick.x) > absf(putter_stick.y)


## Walk input from both sticks: the putter-hand stick walks forward/back only
## (its sideways push is for turning); the other stick walks any way.
static func walk_input(putter_stick: Vector2, off_stick: Vector2) -> Vector2:
	var walk := Vector2.ZERO if is_turn(putter_stick) else Vector2(0, putter_stick.y)
	return off_stick if off_stick.length() > walk.length() else walk


## The flat direction a controller is pointing. Uses the controller's nose
## (-Z of the grip pose); when it points nearly straight down, as it does while
## putting, the nose's flat direction is tiny and noisy, so it blends to where
## the top of the controller faces instead.
static func controller_forward(b: Basis) -> Vector3:
	var nose := -b.z
	nose.y = 0
	var top := b.y * signf(b.z.y if b.z.y != 0.0 else 1.0)
	top.y = 0
	var w := clampf(nose.length() / 0.5, 0.0, 1.0)
	var fwd := nose.normalized() * w + (top.normalized() if top.length() > 0.001 else Vector3.ZERO) * (1.0 - w)
	return fwd.normalized() if fwd.length() > 0.001 else Vector3.FORWARD


## The flat direction the club points, from the putter's own (smoothed, drawn)
## rotation: its shaft (-Z) flattened. The putter is the grip pose turned
## SHAFT_PITCH_DEG about X after FACE_ROLL_DEG about the shaft, so taking the
## roll back out gives the frame the wrist tips the shaft in; the heading of
## that tipping plane (`h`) stands in as the shaft nears vertical, as while
## putting, and a shaft leaning back past vertical (toward your feet) still
## walks you forward, so the walk never flips over in a putting stance.
static func club_forward(putter_basis: Basis) -> Vector3:
	var f := putter_basis.orthonormalized() * Basis(Vector3.BACK, deg_to_rad(FACE_ROLL_DEG)).inverse()
	var h := Vector3.UP.cross(f.x)
	h.y = 0
	if h.length() < 0.2:
		return controller_forward(f)   # hinge near vertical: wrist rolled flat
	h = h.normalized()
	var shaft := -f.z
	shaft.y = 0
	if shaft.dot(h) < 0.0:
		shaft = -shaft
	var w := clampf(shaft.length() / 0.5, 0.0, 1.0)
	var fwd := (shaft.normalized() if shaft.length() > 0.001 else h) * w + h * (1.0 - w)
	return fwd.normalized()


## Pick the club length that puts the head's sole on the floor below it.
func _fit_length(delta: float) -> void:
	if not AUTO_LENGTH:
		return
	var grip := putter.global_position
	var down := -(-putter.global_basis.z).y   # how steeply the shaft points down
	var want := PutterModel.LENGTH
	if down > AUTO_LENGTH_MIN_DROP:
		var target_y := _floor_under_head + HEAD_SIZE.z * 0.5
		# The middle of the blade sits off the end of the shaft: count its height.
		var off_y := (putter.global_basis * PutterModel.head_position(0.0)).y
		want = clampf((grip.y + off_y - target_y) / down, MIN_LENGTH, MAX_LENGTH)
		_length = want   # follow exactly, so the head never dips through the floor
	else:
		_length = move_toward(_length, want, 1.5 * delta)
	PutterModel.set_length(putter, _length)


## Floor height under the putter head, for _fit_length. Physics queries belong
## in the physics step, so it is measured here and used every frame.
func _measure_floor_under_head() -> void:
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var h := head.global_position
	var top := maxf(putter.global_position.y, h.y) + 0.1
	# Floor layer only: rails and blocks are ignored, so the club never
	# stretches down onto a rail top and stamps on a ball resting against it.
	var y := HoleBuilder.floor_below(space, h.x, h.z, top, h.y)
	_floor_under_head = global_position.y if is_nan(y) else y


## Smooth locomotion: push the stick and the player glides the way they look.
func _move(stick: Vector2, delta: float, hand: XRController3D = null) -> void:
	if stick.length() < STICK_DEADZONE:
		return
	var fwd := -camera.global_basis.z
	if MOVE_WITH_CONTROLLER and hand != null:
		# The putter hand walks the way the club you see points (Casey,
		# 2026-12-20): the shaft sits SHAFT_PITCH_DEG off the controller's nose,
		# so with the wrist rolled the nose and the club point different ways.
		if hand == putter_hand and putter.visible:
			fwd = club_forward(putter.global_basis)
		else:
			fwd = controller_forward(hand.global_basis)
	fwd.y = 0
	if fwd.length() < 0.01:
		fwd = -global_basis.z
	fwd = fwd.normalized()
	var right_dir := fwd.cross(Vector3.UP)
	# Rescale so motion starts at zero at the deadzone edge.
	var amount := clampf((stick.length() - STICK_DEADZONE) / (1.0 - STICK_DEADZONE), 0.0, 1.0)
	var dir := (fwd * stick.y + right_dir * stick.x).normalized()
	var step := dir * amount * MOVE_SPEED * delta
	# Backdrop walls (Scenery) stop the glide; walking for real is never stopped.
	var feet := Vector3(camera.global_position.x, global_position.y, camera.global_position.z)
	if Scenery.blocked(get_world_3d().direct_space_state, feet, feet + step):
		return
	global_position += step


## Keep the player's feet on the floor under the headset, so walking (with the
## stick or for real) up a step or ramp lifts them. Never drops into the void.
func _follow_floor(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var c := camera.global_position
	var y := HoleBuilder.floor_below(space, c.x, c.z, global_position.y + MAX_STEP_UP, global_position.y,
			HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER)   # walkways between a run's holes too
	if is_nan(y):
		return
	global_position.y = lerpf(global_position.y, y, clampf(FLOOR_FOLLOW_RATE * delta, 0.0, 1.0))


func _snap_turn(angle: float) -> void:
	# Turn around the headset, not the origin, so the player does not slide.
	var pivot := camera.global_position
	var y := global_position.y
	global_transform = Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -pivot) * global_transform
	global_position += pivot
	global_position.y = y
	_comfort_pulse = 0.25


## VR-only softening on top of the shared swing curve: every VR swing (tap,
## medium or slam) gives this share of the ball speed the same head speed gives
## the desktop mouse swing. Casey (2026-12-03): soften all VR swings a bit;
## 0.85 rolled about 25% shorter, but then the ball left slower than the head
## on any swing over ~0.9 m/s, so the club visibly slid through the ball on
## medium putts. Casey (2026-12-04) chose to undo it: 1.0 = same as desktop
## (ball slower than head only above ~1.65 m/s). The 12 m/s cap takes ~12.6 m/s.
## Casey (2026-12-14): since the Walkabout felt, VR putts felt very weak; the
## same swing in Walkabout sends the ball much further and harder. 1.5 now: the
## ball leaves at one and a half times the head's speed, about what a real
## putter gives a ball. GUESS (no head speeds could be measured from the
## Walkabout clips). Casey the same day: 1.5 is a big first step, try 1.2; then 1.1 (2026-12-15).
## The 12 m/s cap now takes a ~11.4 m/s swing. Desktop's mouse swing is
## unchanged.
const VR_POWER_SCALE := 1.1


## Ball speed from putter head speed (m/s), before the VR speed cap.
static func hit_speed(head_speed: float) -> float:
	return VR_POWER_SCALE * BallPhysics.swing_ball_speed(head_speed)


## Where a putt starts: mostly where the face points, partly along the swing
## path. Both are flattened. Mini golf blades hit off either side, so a face
## pointing back along the swing counts as the other side of the blade.
static func aim_direction(swing: Vector3, face: Vector3, weight := FACE_AIM_WEIGHT, max_deg := FACE_AIM_MAX_DEG) -> Vector3:
	var path := Vector3(swing.x, 0, swing.z)
	var f := Vector3(face.x, 0, face.z)
	if path.length_squared() < 1e-8:
		return path
	path = path.normalized()
	if f.length_squared() < 0.04:
		return path   # face pointing at the floor or sky: just follow the swing
	f = f.normalized()
	if f.dot(path) < 0.0:
		f = -f
	var off := clampf(path.signed_angle_to(f, Vector3.UP), -deg_to_rad(max_deg), deg_to_rad(max_deg))
	return path.rotated(Vector3.UP, off * weight)


## Swept test: did the putter head pass through the ball this physics step?
## Margin (m) added around the head's box for the hit test. Small, so the
## ball only goes when the blade visibly reaches it.
const HIT_MARGIN := 0.002


## Does the putter head's box, moved from `from` to `to` (its centre) with the
## given orientation, touch a ball centred at `ball_pos`? Head axes: X toe to
## heel, Y face normal, Z sole to top (PutterModel.HEAD_SIZE). Checked in small
## steps along the path so a fast swing cannot skip through the ball.
static func head_sweep_touches(from: Vector3, to: Vector3, basis: Basis, ball_pos: Vector3) -> bool:
	var inv := basis.orthonormalized().inverse()
	var half := HEAD_SIZE * 0.5
	var steps := clampi(ceili(from.distance_to(to) / 0.004), 1, 64)
	for i in steps + 1:
		var c := from.lerp(to, float(i) / steps)
		var local := inv * (ball_pos - c)
		var nearest := local.clamp(-half, half)
		if local.distance_to(nearest) <= GolfBall.RADIUS + HIT_MARGIN:
			return true
	return false


func _check_hit(from: Vector3, to: Vector3) -> void:
	var ball_pos: Vector3 = game.ball.global_position
	var flat_speed := Vector2(_head_velocity.x, _head_velocity.z).length()
	if flat_speed < MIN_HIT_SPEED:
		return
	if not head_sweep_touches(from, to, head.global_basis, ball_pos):
		return
	var dir := aim_direction(Vector3(_head_velocity.x, 0, _head_velocity.z), head.global_basis.y)
	if game.take_putt(dir, hit_speed(flat_speed), BallPhysics.MAX_VR_PUTT_SPEED):
		_cooldown = HIT_COOLDOWN
		putter_hand.trigger_haptic_pulse("haptic", 0.0, clampf(flat_speed, 0.2, 1.0), 0.08, 0.0)


# --- Comfort vignette ------------------------------------------------------------

const VIGNETTE_SHADER := """
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
uniform float radius = 1.6;
uniform float fade = 0.25;
void vertex() {
	// Full-screen quad drawn straight in clip space, once per eye.
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
}
void fragment() {
	float d = length(SCREEN_UV - vec2(0.5)) * 2.0;
	ALBEDO = vec3(0.0);
	ALPHA = smoothstep(radius, radius + fade, d);
}
"""


func _build_vignette() -> void:
	var shader := Shader.new()
	shader.code = VIGNETTE_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.render_priority = 100
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	_vignette = MeshInstance3D.new()
	_vignette.name = "ComfortVignette"
	_vignette.mesh = quad
	_vignette.material_override = mat
	_vignette.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vignette.extra_cull_margin = 16384.0   # never frustum-culled
	_vignette.visible = false
	_vignette.layers = CaptureKit.HEADSET_LAYER   # the spectator window leaves it out
	camera.add_child(_vignette)


func _update_vignette(delta: float) -> void:
	_comfort_pulse = maxf(0.0, _comfort_pulse - delta)
	var target := VIGNETTE_OPEN
	if vignette_enabled and (_moving or _comfort_pulse > 0.0):
		target = VIGNETTE_MOVING_RADIUS
	_vignette_radius = move_toward(_vignette_radius, target, VIGNETTE_SPEED * delta)
	_vignette.visible = _vignette_radius < VIGNETTE_OPEN - 0.01
	var mat := _vignette.material_override as ShaderMaterial
	mat.set_shader_parameter("radius", _vignette_radius)
	mat.set_shader_parameter("fade", VIGNETTE_FADE)


# --- Little message in front of the player ---------------------------------------

func _build_toast() -> void:
	_toast = Label3D.new()
	_toast.font = UIStyle.title_font()
	_toast.font_size = 32
	_toast.pixel_size = 0.001
	_toast.outline_size = 8
	_toast.no_depth_test = true
	_toast.position = Vector3(0, -0.15, -0.8)
	_toast.visible = false
	_toast.layers = CaptureKit.HEADSET_LAYER
	camera.add_child(_toast)


func _show_toast(text: String, seconds := 2.0) -> void:
	_toast.text = text
	_toast.visible = true
	_toast_time = seconds


# --- In-hole menu ------------------------------------------------------------------

func _build_menu() -> void:
	menu_panel = VRPanel.create(Vector2(400, 730), 0.6)
	menu_panel.name = "Menu"
	menu_panel.visible = false
	# Parked out of reach of the pointer until opened.
	menu_panel.body.collision_layer = 0
	add_child(menu_panel)
	var frame := UIStyle.frame(0.94)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	frame.add_child(col)
	col.add_child(UIStyle.heading("Paused", 28))
	_menu_score = UIStyle.label("", 16, UIStyle.TEXT, true)
	col.add_child(_menu_score)
	var items := [
		["Resume", close_menu],
		["Continue", func(): close_menu(); _continue()],
		["Reset hole", func(): close_menu(); _reset_hole.call_deferred()],
		["Replay last putt", func(): close_menu(); _start_replay()],
		["Comfort vignette", toggle_vignette],
		["Ball trail", toggle_ball_trail],
		["Ball", next_ball_style],
		["Club", next_look.bind("club")],
		["Ghost", next_look.bind("body")],
		["Sheet", next_look.bind("cloth")],
		["Helmet", next_look.bind("hat")],
		["Volume", func(): GameSound.step_volume("Master"); _refresh_menu()],
		["Effects", func(): GameSound.step_volume("SFX"); _refresh_menu()],
		["Music", func(): GameSound.step_volume("Music"); _refresh_menu()],
		["Swap putter hand", swap_putter_hand],
		["Leave", func(): close_menu(); game.back_to_menu()],
	]
	# Two side by side where the panel has no room for a row each.
	var pairs := [["Ball trail", "Ball"], ["Club", "Ghost"], ["Sheet", "Helmet"], ["Effects", "Music"]]
	var row: HBoxContainer = null
	for item in items:
		var paired := pairs.any(func(p): return item[0] in p)
		var b := UIStyle.button(item[0], 15 if paired else 20)
		# Deferred: the press arrives while the pointer is still feeding the panel.
		b.pressed.connect(item[1], CONNECT_DEFERRED)
		if paired:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.clip_text = true   # both halves stay equal
			if pairs.any(func(p): return p[0] == item[0]):
				row = HBoxContainer.new()
				row.add_theme_constant_override("separation", 8)
				col.add_child(row)
			row.add_child(b)
		else:
			col.add_child(b)
		match item[0]:
			"Continue": _menu_continue = b
			"Reset hole": _menu_reset = b
			"Replay last putt": _menu_replay = b
			"Comfort vignette": _menu_vignette = b
			"Ball trail": _menu_trail = b
			"Ball": _menu_ball = b
			"Ghost": _menu_look.body = b
			"Sheet": _menu_look.cloth = b
			"Helmet": _menu_look.hat = b
			"Club": _menu_look.club = b
			"Volume": _menu_volume = b
			"Effects": _menu_effects = b
			"Music": _menu_music = b
			"Leave": _menu_leave = b
	col.add_child(UIStyle.label("Point and pull the trigger.  Stick click closes.", 13, UIStyle.MUTED, true))
	menu_panel.set_ui(frame)
	_refresh_menu()


func _refresh_menu() -> void:
	if _menu_vignette == null:
		return
	_menu_vignette.text = "Comfort vignette: %s" % ("on" if vignette_enabled else "off")
	_menu_trail.text = "Ball trail: %s" % ("on" if BallTrail.enabled else "off")
	_menu_ball.text = "Ball: %s" % BallLook.style_name()
	for part in _menu_look:
		(_menu_look[part] as Button).text = GhostLook.part_label(part)
	GameSound.ensure_buses()
	_menu_volume.text = "Volume: %d%%" % roundi(GameSound.volume("Master") * 100.0)
	_menu_effects.text = "Effects: %d%%" % roundi(GameSound.volume("SFX") * 100.0)
	_menu_music.text = "Music: %d%%" % roundi(GameSound.volume("Music") * 100.0)
	if game and game.get("hole"):
		_menu_score.text = game.score_text()
	# Labels depend on the match, which main.gd sets up after this player.
	var combat: Node = game.get("combat") if game else null
	var in_match: bool = game != null and (game.get("net") != null or (combat != null and combat.session != null))
	var in_run: bool = combat != null and combat.run_state() != null
	var go: String = combat.continue_label() if combat else ""
	_menu_continue.text = go
	_menu_continue.visible = go != ""
	_menu_reset.visible = not (in_match or in_run)   # no resets there (main.reset_hole)
	var replay: PuttReplay = game.get("replay") if game else null
	_menu_replay.visible = replay != null and replay.can_play()
	if game and game.get("return_scene"):
		_menu_leave.text = "Back to workshop"
	elif in_match:
		_menu_leave.text = "Leave the game"
	elif in_run:
		_menu_leave.text = "Leave the run"
	else:
		_menu_leave.text = "Choose another hole"
	if game and game.has_method("leave_label"):
		_menu_leave.text = game.leave_label()   # the hub


## A/X or the menu's Continue once the hole is over: what Enter does on desktop.
## In the hub, A uses the station you are at.
func _continue() -> bool:
	if game and game.has_method("use_station") and not menu_open:
		return game.use_station()
	var combat: Node = game.get("combat") if game else null
	return combat != null and combat.continue_action()


func toggle_menu() -> void:
	if menu_open:
		close_menu()
	else:
		open_menu()


## Float the menu in front of the headset, put the putter away and point.
func open_menu() -> void:
	if menu_open:
		return
	menu_open = true
	_refresh_menu()
	var eye := camera.position
	var fwd := -camera.transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	menu_panel.visible = true
	menu_panel.body.collision_layer = VRPanel.UI_LAYER
	menu_panel.face(to_global(eye + fwd * MENU_DISTANCE + Vector3.DOWN * MENU_DROP), to_global(eye))
	putter.visible = false
	pointer.enabled = true
	pointer.active = true


## A panel of the game's own (the hub's station panels): floated in front of
## the headset and pointed at like the menu; stick click or close_menu shuts
## it (and frees it).
var extra_panel: VRPanel


func open_extra_panel(p: VRPanel) -> void:
	close_menu()
	extra_panel = p
	add_child(p)
	menu_open = true
	var eye := camera.position
	var fwd := -camera.transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	p.body.collision_layer = VRPanel.UI_LAYER
	p.face(to_global(eye + fwd * (MENU_DISTANCE + 0.1) + Vector3.DOWN * MENU_DROP), to_global(eye))
	putter.visible = false
	pointer.enabled = true
	pointer.active = true


func close_menu() -> void:
	if extra_panel:
		if is_instance_valid(extra_panel):
			extra_panel.body.collision_layer = 0
			extra_panel.queue_free()
		extra_panel = null
	if not menu_open:
		return
	menu_open = false
	menu_panel.visible = false
	menu_panel.body.collision_layer = 0
	pointer.enabled = false
	putter.visible = true
	# Bring the putter back without the jump counting as a swing.
	snap_putter()
	_last_head_local = to_local(head.global_position)
	_cooldown = HIT_COOLDOWN
	_warp_ready = false   # the trigger that clicked may still be held

## The club model (the player's avatar), for multiplayer to show to others.
func club_node() -> Node3D:
	return putter
