extends Node3D
## Desktop controls: orbit camera behind the ball and a putter you swing with
## the mouse (design doc "Desktop putting feel", milestone 1).
##   Mouse swing (default): hold the left button, pull the mouse toward you to
##     draw the putter back, push it forward through the ball. The head follows
##     the mouse; the ball's speed comes from how fast the head is moving when
##     it reaches the ball, through the same curve as the VR putter. Letting go
##     before the head reaches the ball cancels the stroke.
##   Drag meter (option): hold the left button, drag toward you to fill the
##     power meter, release to putt.
##   Right mouse drag or A/D: aim (rotates the camera around the ball)
##   C or middle mouse (hold): crouch to read the green from ball height
##   Mouse wheel: zoom.  R: reset.  Esc: cancel a stroke.  O: options.
##   L: toggle the aim line (off by default; read the aim from the putter face).
##   Tab: walk around (see start_walk), Tab again: back to the ball.
## After a putt the follow cam trails the ball (or stays, or goes overhead:
## an option for players who get motion sick).

var game: Node   # set by main.gd before _ready

enum Stroke { SWING, METER }
## Casey, 2026-12-18: no option brings you back to the ball by itself. FOLLOW
## (the default), STAY and OVERHEAD watch the roll, then you walk as your
## ghost from where you stood to putt (it waited there), looking at the ball;
## WALK hands you the walk right after the hit, from where the camera stood.
## Tab, Enter, Space, Esc or a click: back to the ball.
enum CamMode { FOLLOW, STAY, OVERHEAD, WALK }
const STROKE_NAMES := ["Mouse swing", "Drag meter"]
const CAM_NAMES := ["Follow the ball", "Stay at the ball", "Overhead", "Walk after it"]

const MIN_DIST := 0.4
const MAX_DIST := 4.0
## Drag meter: pixels of drag for a full meter, and the speed it gives. Casey
## (2026-12-01) raised the meter to the VR cap; speed grows with the square of
## the meter so soft putts keep the fine control they had at 4.5 m/s (a 2 m/s
## putt is about 160 px of drag, it was 133).
const DRAG_PIXELS_FOR_FULL := 400.0
const METER_MAX_SPEED := BallPhysics.MAX_VR_PUTT_SPEED
const AIM_KEY_SPEED := 1.6      # rad/s
## Tests point this somewhere else so they never touch Casey's settings.
static var settings_path := "user://settings.cfg"

# --- Mouse swing ---------------------------------------------------------------
## Mouse pixels per metre of putter travel at sensitivity 1. The options slider
## divides it (sensitivity 2 = half the mouse travel). GUESS: tune by feel.
const SWING_PIXELS_PER_METRE := 1000.0
const MIN_SENSITIVITY := 0.25
const MAX_SENSITIVITY := 4.0
## Longest backswing (m), and how far the head may follow through after a hit.
const MAX_BACKSWING := 0.6
const FOLLOW_THROUGH := 0.25
## A backswing shorter than this is not a stroke yet (m).
const MIN_ARM := 0.01
## The backswing caps the push: head speed is at most this x the backswing
## (m/s per m), like a pendulum. 21 lets the longest backswing just reach the
## VR slam (12.6 m/s head = 12 m/s ball); a 5 cm backswing tops out at about
## 1 m/s head (a ~0.75 m putt), so tiny taps stay tiny. GUESS.
const BACKSWING_SPEED_RATIO := 21.0
## Head speed is measured over about this long before contact (s): two frames
## at 60 fps, more at higher frame rates, which smooths out frames that bring
## no mouse motion. A pause at the top of the backswing is never counted.
const SPEED_WINDOW := 0.03
## Slower than this at the ball and the head just stops against it.
const MIN_HIT_HEAD_SPEED := 0.08
## Tempo wobble (Casey, 2026-12-01: try it): a push whose speed changes sharply
## just before contact turns the face a little, like a wobbly wrist in VR.
## Speeding up into the ball closes the face (ball starts left), slowing down
## opens it (right). Measured as the change in head speed between the last two
## WOBBLE_WINDOW stretches, over the faster of them. Changes under
## WOBBLE_DEADZONE count as smooth; the turn grows to WOBBLE_MAX_DEG at a
## change of 100%. Strokes shorter than two windows (tiny taps) never wobble.
## The drag meter has none. GUESSes.
const WOBBLE_WINDOW := 0.05
const WOBBLE_DEADZONE := 0.25
const WOBBLE_MAX_DEG := 3.0
const WOBBLE_MIN_SPEED := 0.3

# --- Crouch to read ------------------------------------------------------------
const CROUCH_BACK := 0.45       # camera distance behind the ball (m)
const CROUCH_EYE := 0.035       # camera height above the ball's centre (m)
const CROUCH_RATE := 9.0        # how fast the camera drops and rises (1/s)

# --- Follow cam ----------------------------------------------------------------
const FOLLOW_TURN_RATE := 2.5    # how fast the camera swings behind the travel direction (1/s)
const FOLLOW_TURN_MIN_SPEED := 0.25
const FOLLOW_TURN_FULL_SPEED := 1.0  # full turn rate from this ball speed (m/s)
const FOLLOW_PITCH := deg_to_rad(-20.0)
const FOLLOW_MIN_DIST := 1.2
const JUMP_EXTRA_DIST := 1.2     # pull back this much while the ball flies
const JUMP_PITCH := deg_to_rad(-38.0)
const CUP_CLOSE_RANGE := 1.2     # a slow ball this close to a cup gets the close-up
const CUP_CLOSE_SPEED := 1.2
const CUP_CLOSE_DIST := 0.7
const CUP_CLOSE_PITCH := deg_to_rad(-30.0)
const FALL_DROP := 0.3           # below the last floor by this much = falling: stop following
const OVERHEAD_PITCH := deg_to_rad(-75.0)
const OVERHEAD_DIST := 3.0
const CAMERA_RAY_LIFT := 0.08   # wall check starts this far above the ball (m)
const CAMERA_WALL_GAP := 0.08    # and keeps the camera this far in front of a wall
const SETTLE_TIME := 0.5         # camera eases back to the aim view over this long
## Near-miss slow-down (Casey: weak, single player only for now). Presentation
## only: the physics step stays 1/90 s, there are just fewer steps per second.
const SLOWMO_SCALE := 0.8
const SLOWMO_TIME := 0.5         # real seconds
const NEAR_MISS := 0.07          # ball centre within this of the rim counts
## Camera kick on hard hits (milestone 2; off switch in the options): a small
## damped nod, from nothing at KICK_FROM m/s to KICK_MAX_DEG at the 12 m/s cap.
const KICK_FROM := 3.0
const KICK_MAX_DEG := 1.2
const KICK_DECAY := 9.0          # 1/s
const KICK_FREQ := 38.0          # rad/s of the nod
# Free walking (Tab; a connected run's next hole starts with it).
const WALK_SPEED := 3.5          # m/s (GUESS)
const WALK_FAST := 7.0           # with Shift (GUESS)
const WALK_EYE := 0.9            # eye height over the floor (m); Casey 2026-12-03: 1.5 was too high
# The club while walking (Casey 2026-12-03: keep it visible, held upright):
# the grip low on the right of the view, the head up, leaning a little
# forward and in so it stays on screen. Camera space.
const WALK_CLUB_GRIP := Vector3(0.26, -0.4, -0.62)
const WALK_CLUB_UP := Vector3(-0.12, 1.0, -0.3)
const WALK_PITCH := deg_to_rad(-12.0)   # looking a little down when a walk starts
const WALK_STEP_UP := 0.6        # steps up to this (ramps, ledges, rails are ignored)
const WALK_MAX_DROP := 2.5       # never walks off a drop deeper than this
const WALK_BRIDGE := 0.25        # steps over holes in the floor up to this wide (cups)
const WALK_LOOK_SPEED := 0.005   # rad per pixel of right-drag
const WALK_MOUSE_LOOK_SPEED := 0.003   # rad per pixel with the mouse locked (GUESS)
const WALK_HINT_TIME := 4.0      # seconds the one-line hint shows when a walk starts

var yaw := 0.0                   # aim; 0 = looking down -Z
var pitch := deg_to_rad(-28.0)
var distance := 1.4
var stroke_mode := Stroke.SWING
var cam_mode := CamMode.FOLLOW
## WALK mode: start walking once the stroke is over (the swing's follow-through
## ends when the button is let go).
var _walk_after_putt := false
## How far behind the ball (along the aim) a walk starts when the usual spot
## is off the hole.
const BALL_STAND_BACK := 0.35
## FOLLOW / STAY / OVERHEAD: walk from the putting stance once the ball stops.
var _walk_when_stopped := false
var _putt_stand := {}
## The camera's glide from the follow view into the walk (seconds).
const WALK_BLEND := 0.6
var _blend_from := Transform3D.IDENTITY
var _blend_t := WALK_BLEND
var sensitivity := 1.0
## Tempo wobble on/off (options), on by default.
var wobble := true
## Camera kick on hard hits on/off (options), on by default.
var camera_kick := true
var _kick_amp := 0.0             # radians at the start of the current kick
var _kick_t := 0.0
## Multiplayer will turn this off (Casey: slow-down is single player for now).
var slowmo_allowed := true
## Off by default for a bit more challenge; L toggles it and the choice is saved.
var show_aim_line := false

# Drag meter
var charging := false
var power := 0.0                 # 0..1
var _drag_start := Vector2.ZERO
var _swinging := false           # the meter's automatic forward swing

# Mouse swing
var swing_active := false        # button held, head follows the mouse
var _swing_target := 0.0         # where the mouse puts the head (m behind address)
var _head := 0.0                 # head position this physics step
var _head_history: Array[Vector2] = []   # (head, frame time) per frame
var _max_back := 0.0
var _swing_hit := false
var _face_turn := 0.0            # radians the face turned at contact (+ = closed, left)
var _putt_spot := Vector3.ZERO   # where the ball was hit from (the follow-through stays there)
## Last stroke for the options readout: {head, ball} in m/s.
var last_swing := {}

# Camera
var camera: Camera3D
var crouch := 0.0                # 0 standing .. 1 crouched
var _crouch_key := false
var _crouch_mouse := false
var _rotating := false
var _following := false
var _follow_yaw := 0.0
var _follow_pitch := 0.0
var _follow_dist := 0.0
var _yaw_at_putt := 0.0
var _fell := false
var _ground_y := 0.0
var _freeze_cam := false
## The followed ball went into a hidden pipe: hold the camera, then cut to
## the exit when it comes out (no glide that gives the trick away).
var _piped := false
var _snap_cam := false
## Makes what stands between the aim camera and the ball see-through.
var sight := preload("res://scripts/player/sight_cut.gd").new()
var _settle_t := INF
var _min_cup_dist := INF
var _slowmo_used := false
var _slowmo_left := 0.0
var _slowmo_restore := {}
## Walking around (not at the ball): see start_walk.
var walking := false
var _walker := Vector3.ZERO       # floor point under the walker
var _walk_eye_y := 0.0
var _walk_yaw := 0.0
var _walk_pitch := 0.0
var _walk_look := false           # right button held: looking around
var _walk_hint: Label
## A banner near the top for things you must not miss (your turn timer).
var _alert: Label
var _alert_t := 0.0
var _walk_hint_t := 0.0
## Eye height while walking. The hub raises it to standing height (a room is
## read from head height; a green from low down).
var walk_eye := WALK_EYE
## A left click while walking goes back to the ball. The hub turns this off:
## there a click picks a station to walk to.
var walk_click_returns := true
## Lock the mouse while walking (the hub too: its signs are used with E).
var capture_walk_mouse := true
var _walk_captured := false
var _window_focused := true

var _aim: MeshInstance3D
var _aim_mat: StandardMaterial3D
var _putter: Node3D
var _backswing := 0.0            # metres the putter head is drawn back (negative: past address)
var _meter: ProgressBar
var options: PanelContainer
var _opt_stroke: Button
var _opt_sens: HSlider
var _opt_sens_label: Label
var _opt_cam: Button
var _opt_wobble: Button
var _opt_aim: Button
var _opt_kick: Button
var _opt_ball: Button
var _opt_look := {}   # part of GhostLook -> Button
## Volume sliders by bus (GameSound): label shown beside each.
const VOLUME_BUSES := {"Master": "Volume", "SFX": "Effects", "Music": "Music"}
var _opt_volumes := {}
var _opt_trail: Button
var _opt_last: Label


func _ready() -> void:
	# Start looking down the fairway from the tee.
	var d: Vector3 = game.hole.tee_direction()
	yaw = atan2(-d.x, -d.z)
	_load_settings()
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
	_putter = PutterModel.build(GhostLook.current().club)
	add_to_group(GhostLook.GROUP)   # set_look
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
	_meter.theme = UIStyle.theme()
	_meter.visible = false
	layer.add_child(_meter)
	# One quiet line when a walk starts (Casey likes minimal text; the full
	# controls are in the H help).
	_walk_hint = UIStyle.label("Tab or click: back to your ball", 18, UIStyle.MUTED)
	_walk_hint.anchor_left = 0.5
	_walk_hint.anchor_right = 0.5
	_walk_hint.anchor_top = 1.0
	_walk_hint.anchor_bottom = 1.0
	_walk_hint.offset_left = -200
	_walk_hint.offset_right = 200
	_walk_hint.offset_top = -48
	_walk_hint.offset_bottom = -20
	_walk_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_walk_hint.visible = false
	_walk_hint.add_to_group(CaptureKit.GROUP_DEV)   # clean capture mode fades it out
	layer.add_child(_walk_hint)
	_alert = UIStyle.title("", 30, Color(1.0, 0.85, 0.35))
	_alert.anchor_left = 0.5
	_alert.anchor_right = 0.5
	_alert.offset_left = -420
	_alert.offset_right = 420
	_alert.offset_top = 70
	_alert.offset_bottom = 110
	_alert.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert.add_theme_color_override("font_outline_color", Color(0.08, 0.05, 0.03))
	_alert.add_theme_constant_override("outline_size", 8)
	_alert.visible = false
	layer.add_child(_alert)
	_build_options(layer)

	game.stroke_taken.connect(_on_putt)
	game.ball.came_to_rest.connect(_on_rest)
	game.ball.fell_out.connect(func(): _fell = true)
	game.ball.got_stuck.connect(func(): _fell = true)   # back where it was hit: same aim
	game.ball.lipped_out.connect(func():
		if _following:
			start_slowmo())
	# The hub: start on foot at its spawn, not at the ball.
	var spawn: Vector3 = game.get("spawn_point") if game.get("spawn_point") != null else Vector3.INF
	if spawn != Vector3.INF:
		var dir: Vector3 = game.get("spawn_dir")
		walk_place(spawn, atan2(-dir.x, -dir.z), 0.0, true)
		_walk_hint_t = 0.0
	_place_camera(0.0)


func _exit_tree() -> void:
	sight.clear()
	_end_slowmo()
	if swing_active or _walk_captured:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_walk_captured = false


## Free walk locks the mouse into the game (Casey, 2026-12-18): plain mouse
## movement turns the view, no right button. Let go whenever a panel needs the
## cursor (options, help, the run scoreboard), the game is paused (replay) or
## the window loses focus; taken again on the way back into the walk.
func wants_walk_capture() -> bool:
	if not walking or not capture_walk_mouse or not _window_focused or options.visible or get_tree().paused:
		return false
	if game and game.has_method("wants_cursor") and game.wants_cursor():
		return false   # the hub's station panels
	for panel in ["help_panel", "run_panel"]:
		var c: Variant = game.get(panel) if game else null
		if c is Control and is_instance_valid(c) and (c as Control).is_visible_in_tree():
			return false
	return true


func _update_mouse_capture() -> void:
	if wants_walk_capture():
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_walk_captured = true
	elif _walk_captured:
		_walk_captured = false
		if not swing_active and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_window_focused = false
		_update_mouse_capture()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_focused = true


func aim_direction() -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))


## The club model (the player's avatar), for multiplayer to show to others.
func club_node() -> Node3D:
	return _putter


## How far the ghost body (GhostAvatar) stands to the side of the ball line at
## address: clear of the club's lie lean (about 0.33 m) plus the widest hem.
const GHOST_STANCE := 0.85

## Where this player's ghost body stands for others (and for the follow cam):
## walking, at the walker (first person, so our own is hidden); at the ball,
## beside the ball line on the golfer's side, facing the ball.
## Shows `text` in the banner for `seconds`; `urgent` makes it red.
func show_alert(text: String, seconds: float, urgent := false) -> void:
	_alert.text = text
	_alert.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35) if urgent else Color(1.0, 0.85, 0.35))
	_alert_t = maxf(_alert_t, seconds) if _alert.visible else seconds
	_alert.visible = true


## The banner's text while it is up, else "" (tests).
func alert_text() -> String:
	return _alert.text if _alert and _alert.visible else ""


func avatar_pose() -> Dictionary:
	if is_walking():
		return {"pos": _walker, "yaw": _walk_yaw, "first_person": true}
	var spot := _putt_spot
	if spot == Vector3.ZERO and game and game.ball:
		spot = game.ball.global_position
	var dir := aim_direction()
	var golfer_side := -dir.cross(Vector3.UP)
	var feet := spot + golfer_side * GHOST_STANCE
	feet.y = spot.y - GolfBall.RADIUS
	var face := -golfer_side
	# From the hit through the ball cam (Casey, 2026-12-18) we don't see
	# ourselves hovering back where we putted; the others still do.
	var hide_self := _following or _walk_when_stopped or _walk_after_putt
	return {"pos": feet, "yaw": atan2(-face.x, -face.z), "first_person": hide_self}


func help_text() -> String:
	var stroke := "Left mouse  hold, pull back and push through the ball (let go early to cancel)" \
			if stroke_mode == Stroke.SWING else "Left mouse  drag back to fill the power meter, release to putt"
	return "\n".join([stroke,
			"Right-drag or A/D  aim",
			"C or middle mouse  hold to crouch and read the green",
			"Wheel  zoom",
			"L  aim line on/off",
			"When the ball stops you walk as your ghost from where you putted: WASD or arrows, Shift to hurry, the mouse looks",
			"Tab, Space or a click  back to your ball to putt; Tab at the ball: walk around",
			"O  putting options",
			"R  reset the ball",
			"V  replay your last putt from another angle (V again: next view, Esc: back)",
			"M  hole menu",
			"H  show/hide this help"])


## Tab is taken here, before the GUI could use it to move focus.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
		toggle_walk()
		get_viewport().set_input_as_handled()


## Tab: walk around, or back to the ball.
func toggle_walk() -> void:
	if walking:
		end_walk()
	elif not swing_active and not _swinging and not charging and not options.visible:
		start_walk()


func _unhandled_input(event: InputEvent) -> void:
	if walking:
		_walk_input(event)
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if options.visible:
					return
				if mb.pressed and game.can_putt() and not _swinging and not swing_active and not is_walking():
					if stroke_mode == Stroke.SWING:
						start_swing()
					else:
						charging = true
						power = 0.0
						_drag_start = mb.position
				elif not mb.pressed:
					if swing_active:
						end_swing()
					elif charging:
						charging = false
						if power > 0.02:
							_swing(power)
						power = 0.0
			MOUSE_BUTTON_RIGHT:
				_rotating = mb.pressed
			MOUSE_BUTTON_MIDDLE:
				_crouch_mouse = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				distance = clampf(distance * 0.9, MIN_DIST, MAX_DIST)
			MOUSE_BUTTON_WHEEL_DOWN:
				distance = clampf(distance * 1.1, MIN_DIST, MAX_DIST)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if swing_active:
			swing_move(mm.relative.y)
		elif charging:
			power = clampf((mm.position.y - _drag_start.y) / DRAG_PIXELS_FOR_FULL, 0.0, 1.0)
		elif _rotating:
			yaw -= mm.relative.x * 0.006
			if crouch < 0.5:
				pitch = clampf(pitch - mm.relative.y * 0.004, deg_to_rad(-80), deg_to_rad(-5))
	elif event is InputEventKey and not event.echo:
		var key := event as InputEventKey
		if key.keycode == KEY_C:
			_crouch_key = key.pressed
		if not key.pressed:
			return
		match key.keycode:
			KEY_R:
				cancel_stroke()
				game.reset_hole()
				_following = false
				_freeze_cam = false
			KEY_ESCAPE:
				if options.visible:
					show_options(false)
				else:
					cancel_stroke()
			KEY_O:
				show_options(not options.visible)
			KEY_L:
				set_aim_line(not show_aim_line)


## Input while walking: right-drag looks, Enter / Space / a left click go
## back to the ball, R and Esc too (R also resets as usual).
func _walk_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_walk_look = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not options.visible and walk_click_returns:
			end_walk()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and (_walk_look or _walk_captured):
		var mm := event as InputEventMouseMotion
		var speed := WALK_MOUSE_LOOK_SPEED if _walk_captured and not _walk_look else WALK_LOOK_SPEED
		_walk_yaw -= mm.relative.x * speed
		_walk_pitch = clampf(_walk_pitch - mm.relative.y * speed, deg_to_rad(-85), deg_to_rad(85))
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE:
				end_walk()
				get_viewport().set_input_as_handled()
			KEY_R:
				end_walk()
				game.reset_hole()
			KEY_O:
				show_options(not options.visible)


func cancel_stroke() -> void:
	_walk_after_putt = false
	charging = false
	power = 0.0
	if swing_active:
		end_swing()


# --- Mouse swing ---------------------------------------------------------------

func start_swing() -> void:
	swing_active = true
	_swing_target = 0.0
	_head = 0.0
	_max_back = 0.0
	_swing_hit = false
	_face_turn = 0.0
	_head_history.clear()
	# Captured, so the mouse never runs out of screen mid-swing.
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Mouse moved by dy pixels while swinging (positive = toward the player = back).
func swing_move(dy: float) -> void:
	# Once there is a backswing the mouse may carry the head past the ball (the
	# hit frame measures the full push); before that it stops at the ball.
	var lo := -FOLLOW_THROUGH if _swing_hit or maxf(_max_back, _swing_target) >= MIN_ARM else 0.0
	_swing_target = clampf(_swing_target + dy / (SWING_PIXELS_PER_METRE / sensitivity), lo, MAX_BACKSWING)


## Button released. Before contact this cancels the stroke.
func end_swing() -> void:
	swing_active = false
	_head = 0.0
	_backswing = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## The head moves to where the mouse put it, once per frame (mouse input
## arrives per frame); the frame where it passes the ball is the hit.
func _step_swing(delta: float) -> void:
	var prev := _head
	_head = _swing_target
	_head_history.append(Vector2(_head, delta))
	if _head_history.size() > 64:
		_head_history.pop_front()
	_max_back = maxf(_max_back, _head)
	if _swing_hit or prev <= 0.0 or _head > 0.0:
		return
	if _max_back < MIN_ARM:
		_head = 0.0
		_swing_target = 0.0
		return
	var head_speed := minf(contact_speed(_head_history), BACKSWING_SPEED_RATIO * _max_back)
	if head_speed < MIN_HIT_HEAD_SPEED or not game.can_putt():
		# Too gentle to count: the head stops against the ball.
		_head = 0.0
		_swing_target = 0.0
		return
	var ball_speed := BallPhysics.swing_ball_speed(head_speed)
	var turn := face_turn_for(tempo_change(_head_history)) if wobble else 0.0
	if game.take_putt(aim_direction().rotated(Vector3.UP, turn), ball_speed, BallPhysics.MAX_VR_PUTT_SPEED):
		_swing_hit = true
		_face_turn = turn
		last_swing = {"head": head_speed, "ball": minf(ball_speed, BallPhysics.MAX_VR_PUTT_SPEED), "turn": rad_to_deg(turn)}
		_refresh_options()


## How sharply the head's speed changed just before contact: (speed over the
## last WOBBLE_WINDOW - speed over the window before it) / the faster of the two
## (at least WOBBLE_MIN_SPEED). +1 = all of the speed came in the last moment,
## -1 = the head slowed almost to a stop. 0 when the forward stroke (after any
## pause at the top) is shorter than two windows.
static func tempo_change(history: Array[Vector2]) -> float:
	var n := history.size()
	if n < 3:
		return 0.0
	var first := n - 1
	while first > 0 and history[first - 1].x >= history[first].x:
		first -= 1
	while first < n - 1 and is_equal_approx(history[first].x, history[first + 1].x):
		first += 1
	var i := n - 1
	var t := 0.0
	var marks: Array[Vector2] = []   # (index, time back from contact)
	for target in [WOBBLE_WINDOW, 2.0 * WOBBLE_WINDOW]:
		while i > first and t < target - 1e-6:
			t += history[i].y
			i -= 1
		if t < target - 1e-6:
			return 0.0
		marks.append(Vector2(i, t))
	var a := int(marks[0].x)
	var b := int(marks[1].x)
	var v_last := (history[a].x - history[n - 1].x) / marks[0].y
	var v_prev := (history[b].x - history[a].x) / (marks[1].y - marks[0].y)
	return clampf((v_last - v_prev) / maxf(maxf(v_last, v_prev), WOBBLE_MIN_SPEED), -1.0, 1.0)


## Face turn (radians, + = closed / left) for a tempo change.
static func face_turn_for(change: float) -> float:
	var amount := clampf((absf(change) - WOBBLE_DEADZONE) / (1.0 - WOBBLE_DEADZONE), 0.0, 1.0)
	return signf(change) * deg_to_rad(WOBBLE_MAX_DEG) * amount


## Forward head speed at the last sample of `history` ((head, frame time) per
## frame, head in metres behind the ball): the distance covered over the last
## SPEED_WINDOW seconds of forward motion. Still frames at the start (a pause at
## the top) and anything before the head last moved back are left out.
static func contact_speed(history: Array[Vector2]) -> float:
	var n := history.size()
	if n < 2:
		return 0.0
	var first := n - 1
	var time := 0.0
	while first > 0 and time < SPEED_WINDOW - 1e-6 and history[first - 1].x >= history[first].x:
		time += history[first].y
		first -= 1
	# Trim leading still frames (the pause at the top of the backswing).
	while first < n - 1 and is_equal_approx(history[first].x, history[first + 1].x):
		time -= history[first + 1].y
		first += 1
	if time <= 0.0:
		return 0.0
	return (history[first].x - history[n - 1].x) / time


## Ball speed (m/s) for a meter fill of p (0..1).
static func meter_speed(p: float) -> float:
	return METER_MAX_SPEED * clampf(p, 0.0, 1.0) * clampf(p, 0.0, 1.0)


## Drag meter: the putter head travels to the ball, then the ball is hit.
func _swing(p: float) -> void:
	_swinging = true
	var dir := aim_direction()
	var tw := create_tween()
	tw.tween_property(self, "_backswing", 0.0, 0.06 + 0.06 * p).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		game.take_putt(dir, meter_speed(p), METER_MAX_SPEED)
		last_swing = {"ball": meter_speed(p)}
		_refresh_options()
		_swinging = false)


# --- Every frame ---------------------------------------------------------------

func _process(delta: float) -> void:
	var ball: GolfBall = game.ball
	if swing_active:
		_step_swing(delta)
	if _walk_after_putt and not swing_active and not _swinging and not charging:
		_walk_after_putt = false
		if not walking and not game.can_putt():
			start_walk()   # from where the camera stands, facing the aim: watch it roll
	if walking:
		var move := Vector2.ZERO
		if not options.visible:
			if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
				move.y += 1.0
			if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
				move.y -= 1.0
			if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
				move.x += 1.0
			if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
				move.x -= 1.0
		step_walk(move, Input.is_key_pressed(KEY_SHIFT), delta)
		_walk_hint_t -= delta
	_walk_hint.visible = walking and _walk_hint_t > 0.0
	_alert_t -= delta
	_alert.visible = _alert_t > 0.0
	_update_mouse_capture()
	if not swing_active and not options.visible and not walking:
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			yaw += AIM_KEY_SPEED * delta
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			yaw -= AIM_KEY_SPEED * delta

	var want_crouch: bool = (_crouch_key or _crouch_mouse) and game.can_putt() and not walking
	var want := 1.0 if want_crouch else 0.0
	crouch = lerpf(crouch, want, 1.0 - exp(-CROUCH_RATE * delta))
	if absf(crouch - want) < 0.01:
		crouch = want

	if _slowmo_left > 0.0:
		# Count real time, not slowed game time.
		_slowmo_left -= delta / maxf(Engine.time_scale, 0.01)
		if _slowmo_left <= 0.0:
			_end_slowmo()
	_settle_t += delta
	if _following:
		_update_follow(delta, ball)
	_place_camera(delta)

	_meter.visible = charging
	_meter.value = power
	if charging:
		_backswing = power * 0.3
	elif swing_active:
		_backswing = _head
	var target := ball.global_position
	_update_putter(target)

	_aim.visible = show_aim_line and game.can_putt() and not walking
	if _aim.visible:
		var length := 0.25 + power * 1.25
		var dir := aim_direction()
		# scaled_local stretches the line along its own length. Plain scaled()
		# stretches along world Z, which skewed the line off the real aim
		# (more so the further the aim turned from Z and the more power).
		_aim.global_basis = Basis.looking_at(dir, Vector3.UP).scaled_local(Vector3(1, 1, length))
		_aim.global_position = target + Vector3(0, -GolfBall.RADIUS + 0.003, 0) + dir * (length / 2 + GolfBall.RADIUS)
		_aim_mat.albedo_color = Color(1, 1, 1, 0.8).lerp(Color(1, 0.2, 0.1, 0.9), power)


## Where the camera wants to be when standing: the aim view at rest, or
## whatever the follow mode says while the ball rolls.
func _standing_view() -> Array:
	var y := yaw
	var p := pitch
	var dist := distance
	if _following:
		y = _follow_yaw
		p = _follow_pitch
		dist = _follow_dist
	return [y, p, dist]


## Pulls the follow camera in front of any wall, rail or floor between it and
## the ball, so following a ball into a corner never leaves the view behind stone.
func _clear_of_walls(ball_pos: Vector3, want: Vector3) -> Vector3:
	var from := ball_pos + Vector3.UP * CAMERA_RAY_LIFT
	var q := PhysicsRayQueryParameters3D.create(from, want, GolfBall.SOLID_MASK)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return want
	var p: Vector3 = hit.position
	var back := from.distance_to(p) - CAMERA_WALL_GAP
	return from + (want - from).normalized() * maxf(back, 0.05)


## Free walking (2026-12-03, coordinator for Casey: walk between holes and
## around a hole to look at it before playing). Tab leaves the ball and walks
## from where the camera is: WASD or arrows move along the view, Shift
## hurries, right-drag looks around. The walker keeps to floors (hole floors
## and walkways; it steps over rails and ramps, never walks off an edge) and
## cannot putt. Tab (or Enter, Space, a left click) goes back to the ball.
## In a connected run the next hole starts this way, from the cup just
## played, facing the next tee (or, walking already since the putt, from
## wherever they walked to).
func walk_to_hole(points: Array) -> void:
	_following = false
	_freeze_cam = false
	var d: Vector3 = game.hole.tee_direction()
	yaw = atan2(-d.x, -d.z)
	if not walking:
		start_walk()   # already walking after the putt: stay where they walked to
	if points.size() >= 2:
		var to_tee: Vector3 = points[-1] - camera.global_position
		if Vector2(to_tee.x, to_tee.z).length() > 0.01:
			_walk_yaw = atan2(-to_tee.x, -to_tee.z)
		_walk_pitch = WALK_PITCH


## Leave the ball and walk from where the camera is.
func start_walk() -> void:
	cancel_stroke()
	_crouch_key = false
	_crouch_mouse = false
	# The aim camera may stand behind a wall: walk from the ball's side of it.
	var from := camera.global_position
	if game and game.ball and is_inside_tree():
		from = _clear_of_walls(_putt_spot if _following else game.ball.global_position, from)
	var fwd := -camera.global_basis.z
	_walk_yaw = atan2(-fwd.x, -fwd.z)
	_walk_pitch = WALK_PITCH
	_walker = walk_start_point(from)
	_walk_eye_y = from.y
	walking = true
	_walk_hint_t = WALK_HINT_TIME


## Where a walk from above `from` starts: on the hole's floor under it, else
## (Casey, 2026-12-19: the aim camera can hang past the green's edge over the
## scenery) on the green at the ball, a little behind it along the aim, so we
## never drop off the hole. Only the hole's own floor counts (not walkways or
## scenery ground), so this holds wherever the walkways go.
## `stand_y`: the floor height expected under `from` (default the ball's).
func walk_start_point(from: Vector3, stand_y := NAN) -> Vector3:
	var ball: Vector3 = game.ball.global_position if game and game.ball else from
	var near_y := ball.y - GolfBall.RADIUS
	var y := _green_floor(from.x, from.z, near_y if is_nan(stand_y) else stand_y)
	if not is_nan(y):
		return Vector3(from.x, y, from.z)
	var aim := aim_direction()
	aim.y = 0.0
	var behind := ball - aim.normalized() * BALL_STAND_BACK if aim.length() > 0.01 else ball
	for p in [behind, ball]:
		y = _green_floor(p.x, p.z, near_y)
		if not is_nan(y):
			return Vector3(p.x, y, p.z)
	return Vector3(ball.x, near_y, ball.z)


## The hole floor's height under (x, z) near `near_y`, or NAN off the hole.
func _green_floor(x: float, z: float, near_y: float) -> float:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return NAN
	return HoleBuilder.floor_below(space, x, z, near_y + 1.5, near_y, HoleBuilder.FLOOR_LAYER)


## Put the walker on floor point `at`, looking along `to_yaw` (starts a walk
## when not walking). The hub uses it for its spawn and to glide to a station.
## `snap` also puts the eye there at once instead of easing up or down to it.
func walk_place(at: Vector3, to_yaw: float, to_pitch := WALK_PITCH, snap := false) -> void:
	if not walking:
		start_walk()
	_walker = at
	_walk_yaw = to_yaw
	_walk_pitch = to_pitch
	if snap:
		_walk_eye_y = at.y + walk_eye


func is_walking() -> bool:
	return walking


## Back to the ball: the camera eases into the aim view from where the walk got to.
func end_walk() -> void:
	if not walking:
		return
	walking = false
	_walk_look = false
	_settle_t = 0.0
	_walk_hint_t = 0.0
	_update_mouse_capture()


## Floor height under `p` (hole floors and walkways), NAN where there is none.
func _floor_at(p: Vector3, near_y: float) -> float:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return NAN
	return HoleBuilder.floor_below(space, p.x, p.z, near_y + WALK_STEP_UP, near_y,
			HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER)


## One step of walking: `move` is (right, forward) in -1..1, `fast` hurries.
## Keeps to floors: a step with no floor under it (an open edge, the gap
## between holes) or a drop deeper than WALK_MAX_DROP is tried along each
## axis alone (sliding along the edge), else not taken.
func step_walk(move: Vector2, fast: bool, delta: float) -> void:
	if move.length() > 1.0:
		move = move.normalized()
	if move.length() > 0.0:
		var fwd := Vector3(-sin(_walk_yaw), 0, -cos(_walk_yaw))
		var right := Vector3(cos(_walk_yaw), 0, -sin(_walk_yaw))
		var step := (fwd * move.y + right * move.x) * (WALK_FAST if fast else WALK_SPEED) * delta
		for s in [step, Vector3(step.x, 0, 0), Vector3(0, 0, step.z)]:
			if s.length() < 1e-5:
				continue
			var to: Vector3 = _walker + s
			var y := _floor_at(to, _walker.y)
			if is_nan(y):
				# A cup is a hole in the floor: step over anything this small.
				var past := _floor_at(to + s.normalized() * WALK_BRIDGE, _walker.y)
				if not is_nan(past) and absf(past - _walker.y) < 0.1:
					y = _walker.y
			if not is_nan(y) and y > _walker.y - WALK_MAX_DROP 					and not Scenery.blocked(get_world_3d().direct_space_state, _walker, Vector3(to.x, y, to.z)):
				_walker = Vector3(to.x, y, to.z)
				break
	else:
		var y := _floor_at(_walker, _walker.y)
		if not is_nan(y):
			_walker.y = y


## Where the walker's eye is now.
func walker_position() -> Vector3:
	return _walker


func _place_walk(delta: float) -> void:
	# Steps and ramps lift the eye smoothly instead of in jumps.
	var want := _walker.y + walk_eye
	_walk_eye_y = lerpf(_walk_eye_y, want, 1.0 - exp(-10.0 * delta)) if delta > 0.0 else want
	var eye := Vector3(_walker.x, _walk_eye_y, _walker.z)
	var xf := Transform3D(Basis.from_euler(Vector3(_walk_pitch, _walk_yaw, 0)), eye)
	if _blend_t < WALK_BLEND:
		_blend_t += delta
		xf = _blend_from.interpolate_with(xf, smoothstep(0.0, 1.0, _blend_t / WALK_BLEND))
	camera.global_transform = xf


func _place_camera(delta: float) -> void:
	if is_walking():
		sight.clear()
		_place_walk(delta)
		return
	var ball_pos: Vector3 = game.ball.global_position
	var view := _standing_view()
	var offset := Basis.from_euler(Vector3(view[1], view[0], 0)) * Vector3(0, 0, view[2])
	# Aiming, the camera stays where the player puts it and `sight` opens a
	# window through any wall in the way (Casey, 2026-12-26). Following a
	# rolling ball it still keeps in front of walls.
	var stand_pos := _clear_of_walls(ball_pos, ball_pos + offset) if _following else ball_pos + offset
	var pos := stand_pos
	if _snap_cam:
		_snap_cam = false   # out of a pipe: cut straight to the exit
	elif _freeze_cam:
		pos = camera.global_position   # watch the fall from the edge
	elif _following or _settle_t < SETTLE_TIME:
		var rate := 6.0 if _following else 10.0
		pos = camera.global_position.lerp(stand_pos, 1.0 - exp(-rate * delta)) if delta > 0.0 else stand_pos
	var look := Basis.looking_at(ball_pos - pos, Vector3.UP) if pos.distance_to(ball_pos) > 1e-3 else camera.global_basis
	var t := smoothstep(0.0, 1.0, crouch)
	if t > 0.0:
		var aim := aim_direction()
		var crouch_pos := ball_pos - aim * CROUCH_BACK + Vector3.UP * CROUCH_EYE
		var crouch_look := Basis.looking_at(aim, Vector3.UP)
		pos = pos.lerp(crouch_pos, t)
		look = Basis(look.get_rotation_quaternion().slerp(crouch_look.get_rotation_quaternion(), t))
	if _kick_amp > 0.0:
		_kick_t += delta
		var nod := _kick_amp * exp(-KICK_DECAY * _kick_t) * sin(KICK_FREQ * _kick_t)
		if _kick_t > 1.0:
			_kick_amp = 0.0
		look = look * Basis(Vector3.RIGHT, nod)
	camera.global_transform = Transform3D(look, pos)
	sight.update(camera, ball_pos, not _freeze_cam, not _following, delta)


# --- Follow cam ----------------------------------------------------------------

## Kick size (radians) for a putt of this speed (0 when kick is off or soft).
func kick_for(speed: float) -> float:
	if not camera_kick:
		return 0.0
	return deg_to_rad(KICK_MAX_DEG) * clampf((speed - KICK_FROM) / (BallPhysics.MAX_VR_PUTT_SPEED - KICK_FROM), 0.0, 1.0)


func _on_putt(_strokes: int) -> void:
	_kick_amp = kick_for(game.ball.travel_velocity().length())
	_kick_t = 0.0
	_following = true
	_fell = false
	_freeze_cam = false
	_slowmo_used = false
	_min_cup_dist = INF
	_yaw_at_putt = yaw
	_follow_yaw = yaw
	_follow_pitch = pitch
	_follow_dist = distance
	_ground_y = game.ball.global_position.y
	_walk_after_putt = cam_mode == CamMode.WALK and not walking
	_walk_when_stopped = cam_mode != CamMode.WALK and not walking
	if _walk_when_stopped:
		_putt_stand = avatar_pose()   # the ghost waits here while the camera follows


func _on_rest() -> void:
	if not _following:
		return
	_following = false
	_freeze_cam = false
	_settle_t = 0.0
	if _fell:
		yaw = _yaw_at_putt          # back where it was hit from: same aim as before
	elif cam_mode == CamMode.FOLLOW or cam_mode == CamMode.WALK:
		yaw = _follow_yaw           # carry on facing the way the ball went
	_fell = false
	if _walk_when_stopped:
		_walk_when_stopped = false
		if not walking:
			walk_from_stand()


## The roll is over: walk on from where we stood to putt (where our ghost
## waited), looking at the ball; the camera glides there from the follow view.
func walk_from_stand() -> void:
	var from_xf := camera.global_transform
	var at: Vector3 = _putt_stand.get("pos", camera.global_position)
	start_walk()
	# Our stance off the hole (a ball by an open edge): on the green at the ball.
	_walker = walk_start_point(at, at.y)
	var to_ball: Vector3 = game.ball.global_position - _walker
	if Vector2(to_ball.x, to_ball.z).length() > 0.05:
		_walk_yaw = atan2(-to_ball.x, -to_ball.z)
	_walk_pitch = WALK_PITCH
	_walk_eye_y = _walker.y + walk_eye
	_blend_from = from_xf
	_blend_t = 0.0


func _update_follow(delta: float, ball: GolfBall) -> void:
	var in_pipe := ball.in_pipe() or (ball.puppet and not ball.visible)
	if in_pipe:
		_piped = true
		_freeze_cam = true
		return
	if _piped:
		_piped = false
		_freeze_cam = false
		_snap_cam = true
		var fv := ball.travel_velocity()
		if Vector2(fv.x, fv.z).length() > 0.05:
			_follow_yaw = atan2(-fv.x, -fv.z)
	var p := ball.global_position
	var v := ball.travel_velocity()
	var flat := Vector3(v.x, 0, v.z)
	var airborne := ball.is_airborne()
	if not airborne:
		_ground_y = p.y
	elif p.y < _ground_y - FALL_DROP and v.y < 0.0:
		_freeze_cam = true
	var k := 1.0 - exp(-3.0 * delta)
	match cam_mode:
		CamMode.FOLLOW, CamMode.WALK:   # WALK: the view if they go back mid-roll
			if flat.length() > FOLLOW_TURN_MIN_SPEED:
				var travel := atan2(-flat.x, -flat.z)
				# Slower balls turn the camera less, so the wobble of a ball
				# coming to rest does not swing the view around.
				var rate := FOLLOW_TURN_RATE * clampf(flat.length() / FOLLOW_TURN_FULL_SPEED, 0.0, 1.0)
				_follow_yaw = lerp_angle(_follow_yaw, travel, 1.0 - exp(-rate * delta))
			var want_dist := maxf(distance, FOLLOW_MIN_DIST)
			var want_pitch := FOLLOW_PITCH
			var cup_d := _nearest_cup_distance(p)
			if airborne:
				want_dist += JUMP_EXTRA_DIST
				want_pitch = JUMP_PITCH
			elif cup_d < CUP_CLOSE_RANGE and flat.length() < CUP_CLOSE_SPEED:
				want_dist = CUP_CLOSE_DIST
				want_pitch = CUP_CLOSE_PITCH
			_follow_dist = lerpf(_follow_dist, want_dist, k)
			_follow_pitch = lerpf(_follow_pitch, want_pitch, k)
		CamMode.STAY:
			_follow_yaw = yaw
			_follow_dist = distance
			_follow_pitch = pitch
		CamMode.OVERHEAD:
			_follow_yaw = yaw
			_follow_dist = lerpf(_follow_dist, OVERHEAD_DIST, k)
			_follow_pitch = lerpf(_follow_pitch, OVERHEAD_PITCH, k)
	_check_near_miss(p, flat)


func _nearest_cup_distance(p: Vector3) -> float:
	var best := INF
	for c in game.ball.cups:
		best = minf(best, Vector2(p.x - c.x, p.z - c.z).length())
	return best


## A ball that passes just outside the rim and is moving away again.
func _check_near_miss(p: Vector3, flat: Vector3) -> void:
	for c: Vector3 in game.ball.cups:
		var rel := Vector3(p.x - c.x, 0, p.z - c.z)
		var d := rel.length()
		if absf(p.y - GolfBall.RADIUS - c.y) > GolfBall.RADIUS * 2.0:
			continue
		_min_cup_dist = minf(_min_cup_dist, d)
		if d < HoleBuilder.CUP_RADIUS + NEAR_MISS and _min_cup_dist >= HoleBuilder.CUP_RADIUS \
				and flat.dot(rel) > 0.0 and flat.length() > 0.1:
			start_slowmo()


func start_slowmo() -> void:
	if _slowmo_used or not slowmo_allowed or _slowmo_left > 0.0:
		return
	_slowmo_used = true
	_slowmo_restore = {"ticks": Engine.physics_ticks_per_second, "scale": Engine.time_scale}
	Engine.time_scale = _slowmo_restore.scale * SLOWMO_SCALE
	# Fewer ticks per second keeps each physics step 1/90 s, so the ball does
	# exactly what it would at full speed.
	Engine.physics_ticks_per_second = roundi(_slowmo_restore.ticks * SLOWMO_SCALE)
	_slowmo_left = SLOWMO_TIME


func _end_slowmo() -> void:
	if _slowmo_restore.is_empty():
		return
	Engine.time_scale = _slowmo_restore.scale
	Engine.physics_ticks_per_second = _slowmo_restore.ticks
	_slowmo_restore = {}
	_slowmo_left = 0.0


func is_slowmo() -> bool:
	return not _slowmo_restore.is_empty()


# --- Putter --------------------------------------------------------------------

## Stand the putter behind the ball, held by an unseen right-handed golfer.
func _update_putter(ball_pos: Vector3) -> void:
	var hit_follow := _swing_hit and swing_active
	# Solid only while we may putt; see-through while the round holds us back
	# (Casey, 2026-12-20). The follow-through stays solid.
	var solid: bool = game.can_putt() or _swinging or hit_follow
	PutterModel.fade_toward(_putter, 0.0 if solid else PutterModel.WAIT_TRANSPARENCY, get_process_delta_time())
	if walking:
		_putter.visible = true
		_putter.global_transform = walk_club_transform()
		return
	_putter.visible = (solid or game.waiting_to_putt()) and crouch < 0.5
	if not _putter.visible:
		return
	if hit_follow:
		ball_pos = _putt_spot
	else:
		_putt_spot = ball_pos
	var dir := aim_direction()
	var head_pos := ball_pos - dir * (GolfBall.RADIUS + PutterModel.HEAD_SIZE.y / 2 + 0.01 + _backswing)
	head_pos.y = ball_pos.y - GolfBall.RADIUS + PutterModel.HEAD_SIZE.z / 2 + 0.002
	var golfer_side := -dir.cross(Vector3.UP)
	# No forward/back shaft lean: with the shaft square to the aim the face
	# points exactly along it, so the face can be read as the aim. It leans
	# toward the golfer by the head's lie angle, so the sole is flat.
	var lie := deg_to_rad(PutterModel.LIE_DEG)
	# -Z down the shaft to the head, +Y (head front-back axis) along the aim.
	var z := Vector3.UP * cos(lie) + golfer_side * sin(lie)
	var x := dir.cross(z).normalized()
	var y := z.cross(x)
	var club := Basis(x, y, z)
	var xf := Transform3D(club, head_pos - club * PutterModel.head_position())
	if hit_follow and _face_turn != 0.0:
		# A wobbly push leaves the face turned through the follow-through, so
		# the player sees why the ball started off line: the club twists about
		# the head, the way a rolled wrist turns it.
		var twist := Transform3D(Basis(Vector3.UP, _face_turn), Vector3.ZERO)
		xf = Transform3D.IDENTITY.translated(head_pos) * twist * Transform3D.IDENTITY.translated(-head_pos) * xf
	_putter.global_transform = xf


## Where the club is held while walking: upright in front of the camera, the
## grip low on the right, the head up (the model runs from the grip down its
## -Z to the head, so -Z points up here).
func walk_club_transform() -> Transform3D:
	var cb := camera.global_basis
	var up := (cb * WALK_CLUB_UP).normalized()
	var z := -up
	var x := (cb * Vector3.FORWARD).cross(z).normalized()
	if x.length() < 0.5:
		x = cb.x
	var y := z.cross(x).normalized()
	return Transform3D(Basis(x, y, z), camera.global_position + cb * WALK_CLUB_GRIP)


# --- Options -------------------------------------------------------------------

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) != OK:
		return
	show_aim_line = cfg.get_value("desktop", "show_aim_line", false)
	stroke_mode = clampi(cfg.get_value("desktop", "stroke", Stroke.SWING), 0, 1) as Stroke
	# "camera_after_putt" since 2026-12-18 (follow, then walk); the older
	# "camera" and "after_putt" keys are ignored, so everyone starts on the
	# follow cam default once more.
	cam_mode = clampi(cfg.get_value("desktop", "camera_after_putt", CamMode.FOLLOW), 0, CamMode.size() - 1) as CamMode
	sensitivity = clampf(cfg.get_value("desktop", "swing_sensitivity", 1.0), MIN_SENSITIVITY, MAX_SENSITIVITY)
	wobble = cfg.get_value("desktop", "tempo_wobble", true)
	camera_kick = cfg.get_value("desktop", "camera_kick", true)


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(settings_path)   # keep any other saved settings
	cfg.set_value("desktop", "show_aim_line", show_aim_line)
	cfg.set_value("desktop", "stroke", stroke_mode)
	cfg.set_value("desktop", "camera_after_putt", cam_mode)
	cfg.set_value("desktop", "swing_sensitivity", sensitivity)
	cfg.set_value("desktop", "tempo_wobble", wobble)
	cfg.set_value("desktop", "camera_kick", camera_kick)
	cfg.save(settings_path)


func set_aim_line(on: bool) -> void:
	show_aim_line = on
	_save_settings()
	_refresh_options()


func set_stroke_mode(m: Stroke) -> void:
	cancel_stroke()
	stroke_mode = m
	_save_settings()
	_refresh_options()
	game._refresh_hud()


func set_cam_mode(m: CamMode) -> void:
	cam_mode = m
	_save_settings()
	_refresh_options()


func set_camera_kick(on: bool) -> void:
	camera_kick = on
	_save_settings()
	_refresh_options()


func set_ball_trail(on: bool) -> void:
	BallTrail.set_enabled(on)
	_refresh_options()


## Cycles one part of this player's look (GhostLook: body, cloth, hat, club);
## saved, synced, repainted.
func next_look(part: String) -> void:
	GhostLook.next(part)


## A new look was picked, here or at the cosmetics station (GhostLook.GROUP).
func set_look(look: Dictionary) -> void:
	PutterModel.set_style(_putter, look.club)
	_refresh_options()


func set_ball_style(i: int) -> void:
	BallLook.set_style(i)
	_refresh_options()


func set_wobble(on: bool) -> void:
	wobble = on
	_save_settings()
	_refresh_options()


func set_sensitivity(s: float) -> void:
	sensitivity = clampf(s, MIN_SENSITIVITY, MAX_SENSITIVITY)
	_save_settings()
	_refresh_options()


func show_options(on: bool) -> void:
	if on:
		cancel_stroke()
	options.visible = on
	_refresh_options()


func _build_options(layer: CanvasLayer) -> void:
	options = UIStyle.frame()
	options.anchor_left = 0.5
	options.anchor_right = 0.5
	options.anchor_top = 0.5
	options.anchor_bottom = 0.5
	options.offset_left = -230
	options.offset_right = 230
	# Clear of the HUD text in the top left, and fits a 648 px tall window.
	options.offset_top = -280
	options.offset_bottom = 320
	options.visible = false
	layer.add_child(options)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)   # 4, not 10: the volume row has to fit a 648 px window
	options.add_child(box)
	box.add_child(UIStyle.heading("Putting options", 26))
	_opt_stroke = UIStyle.button("")
	_opt_stroke.pressed.connect(func(): set_stroke_mode(((stroke_mode + 1) % 2) as Stroke))
	box.add_child(_opt_stroke)
	_opt_sens_label = UIStyle.label("", 18)
	box.add_child(_opt_sens_label)
	_opt_sens = HSlider.new()
	_opt_sens.min_value = MIN_SENSITIVITY
	_opt_sens.max_value = MAX_SENSITIVITY
	_opt_sens.step = 0.05
	_opt_sens.custom_minimum_size = Vector2(0, 28)
	_opt_sens.value_changed.connect(func(v: float):
		if not is_equal_approx(v, sensitivity):
			set_sensitivity(v))
	box.add_child(_opt_sens)
	_opt_wobble = UIStyle.button("")
	_opt_wobble.pressed.connect(func(): set_wobble(not wobble))
	box.add_child(_opt_wobble)
	_opt_cam = UIStyle.button("")
	_opt_cam.pressed.connect(func(): set_cam_mode(((cam_mode + 1) % CamMode.size()) as CamMode))
	box.add_child(_opt_cam)
	_opt_kick = UIStyle.button("", 15)
	_opt_kick.pressed.connect(func(): set_camera_kick(not camera_kick))
	_opt_aim = UIStyle.button("", 15)
	_opt_aim.pressed.connect(func(): set_aim_line(not show_aim_line))
	var line_row := HBoxContainer.new()
	line_row.add_theme_constant_override("separation", 4)
	box.add_child(line_row)
	_opt_kick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_row.add_child(_opt_kick)
	_opt_aim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_row.add_child(_opt_aim)
	_opt_trail = UIStyle.button("", 15)
	_opt_trail.pressed.connect(func(): set_ball_trail(not BallTrail.enabled))
	_opt_trail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_row.add_child(_opt_trail)
	var look_row := HBoxContainer.new()
	look_row.add_theme_constant_override("separation", 8)
	box.add_child(look_row)
	_opt_ball = UIStyle.button("", 15)
	_opt_ball.pressed.connect(func(): set_ball_style(BallLook.style + 1))
	_opt_ball.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	look_row.add_child(_opt_ball)
	for part in ["club", "body", "cloth", "hat"]:
		if part == "body":   # the ball and club, then what your ghost wears
			look_row = HBoxContainer.new()
			look_row.add_theme_constant_override("separation", 4)
			box.add_child(look_row)
		var b := UIStyle.button("", 15)
		b.pressed.connect(next_look.bind(part))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		look_row.add_child(b)
		_opt_look[part] = b
	# Sound: overall, effects and music volume on one row (saved in [audio]).
	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 8)
	box.add_child(vol_row)
	for bus in VOLUME_BUSES:
		vol_row.add_child(UIStyle.label(VOLUME_BUSES[bus], 18))
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.05
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.custom_minimum_size = Vector2(0, 28)
		sl.value_changed.connect(func(v: float): GameSound.set_volume(bus, v))
		vol_row.add_child(sl)
		_opt_volumes[bus] = sl
	_opt_last = UIStyle.label("", 16, UIStyle.MUTED, true)
	box.add_child(_opt_last)
	var close := UIStyle.button("Close (O)")
	close.pressed.connect(func(): show_options(false))
	box.add_child(close)
	_refresh_options()


func _refresh_options() -> void:
	if options == null:
		return
	_opt_stroke.text = "Stroke: " + STROKE_NAMES[stroke_mode]
	_opt_sens_label.text = "Swing sensitivity: %.2f  (%d px of mouse per 10 cm of putter)" % [sensitivity, roundi(SWING_PIXELS_PER_METRE / sensitivity * 0.1)]
	_opt_sens.set_value_no_signal(sensitivity)
	_opt_sens_label.visible = stroke_mode == Stroke.SWING
	_opt_sens.visible = stroke_mode == Stroke.SWING
	_opt_wobble.text = "Tempo wobble: " + ("on (a jerky push turns the face)" if wobble else "off")
	_opt_wobble.visible = stroke_mode == Stroke.SWING
	_opt_cam.text = "Camera after a putt: " + CAM_NAMES[cam_mode]
	_opt_aim.text = "Aim line: " + ("on" if show_aim_line else "off")
	_opt_kick.text = "Camera kick: " + ("on" if camera_kick else "off")
	_opt_trail.text = "Ball trail: " + ("on" if BallTrail.enabled else "off")
	_opt_ball.text = "Ball: %s" % BallLook.style_name()
	for part in _opt_look:
		(_opt_look[part] as Button).text = GhostLook.part_label(part)
	GameSound.ensure_buses()
	for bus in _opt_volumes:
		(_opt_volumes[bus] as HSlider).set_value_no_signal(GameSound.volume(bus))
	if last_swing.has("head"):
		var t: float = last_swing.get("turn", 0.0)
		var face := "face square" if absf(t) < 0.05 else "face %.1f° %s" % [absf(t), "closed (left)" if t > 0.0 else "open (right)"]
		_opt_last.text = "Last putt: head %.2f m/s, ball %.2f m/s, %s. A 1 m/s head rolls the ball about 0.75 m on the flat, 2 m/s about 2 m." % [last_swing.head, last_swing.ball, face]
	elif last_swing.has("ball"):
		_opt_last.text = "Last putt: ball %.2f m/s." % last_swing.ball
	else:
		_opt_last.text = "Take a putt to see its speed here, then set the sensitivity so a comfortable push gives the roll you expect."
