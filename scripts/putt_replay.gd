class_name PuttReplay
extends Node3D
## Replay of the last putt from another angle (Casey, 2026-12-18: "press a
## button to replay your last putt and watch it from a different angle").
## Ball only: the ball's transform is recorded every physics step from the
## hit until it stops (or a moment after it drops), and played back on a
## stand-in ball. Nothing is simulated again; moving parts and enemies carry
## on as they are (Casey chose ball-only for now).
##
## Desktop: V replays (V again: next view), Space from the start, Up / Down
## speed, Esc or Backspace back. Single player pauses the game meanwhile; in a
## match the game runs on and you just can't putt until it ends.
## VR: "Replay last putt" in the pause menu. The replay plays on a floating
## screen in front of you (your own view is never moved); A: next view,
## B: back.
##
## main.gd makes one per hole scene (`main.replay`).

signal started
signal stopped

enum View { SIDE, CUP, CHASE, OVERHEAD }
const VIEW_NAMES := ["side view", "from the cup", "chase", "overhead"]
## Recording ends this long after the ball drops into the cup.
const HOLED_TAIL := 1.2
## And never runs longer than this (a ball rolling about a bowl).
const MAX_SECONDS := 30.0
## Held on the last frame before the replay ends by itself.
const END_HOLD := 1.0
const SPEEDS := [1.0, 0.5, 0.25]
const FOV := 55.0
## The fixed side and cup cameras zoom to keep about this much (metres) round
## the ball in frame, like a broadcast camera.
const ZOOM_FRAME := 2.6
const ZOOM_MIN_FOV := 14.0
## How fast the cameras turn to follow the ball (1/s).
const LOOK_RATE := 6.0
const CHASE_RATE := 4.0
const CHASE_BACK := 1.3
const CHASE_UP := 0.55
const CUP_BACK := 1.6
const CUP_UP := 0.4
## Everything except the ball (layer 2): what the cameras keep in front of them.
const VIEW_MASK := 0xFFFFFFFF & ~2
## VR screen: metres wide, distance and drop below the eyes, render size.
const SCREEN_WIDTH := 1.28
const SCREEN_DISTANCE := 1.7
const SCREEN_DROP := 0.25
const SCREEN_PIXELS := Vector2i(960, 540)

var game: Node          # main.gd
var ball: GolfBall
## Recorded steps (one per physics tick).
var positions := PackedVector3Array()
var rotations: Array[Quaternion] = []
var shown := PackedByteArray()
var step_time := 1.0 / 90.0
var recording := false
var playing := false
var view := View.SIDE
var speed_index := 0
## Seconds into the recording being shown.
var time := 0.0
## Tests: act as VR without a headset.
var force_vr := false

var camera: Camera3D
var stand_in: Node3D
var screen: MeshInstance3D
var _screen_view: SubViewport
var _label: Label
var _label_layer: CanvasLayer
var _screen_label: Label3D
var _rec_time := 0.0
var _holed_at := -1.0
var _end_hold := 0.0
var _look := Vector3.ZERO
var _chase_dir := Vector3.FORWARD
var _restore := {}
var _paused_by_us := false


func _init() -> void:
	name = "Replay"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	step_time = 1.0 / float(Engine.physics_ticks_per_second)
	if game:
		game.stroke_taken.connect(func(_s): start_recording())
		game.holed.connect(func(_s): _holed_at = _rec_time)
	if ball:
		ball.came_to_rest.connect(stop_recording)


func _exit_tree() -> void:
	if _paused_by_us and get_tree():
		get_tree().paused = false
		_paused_by_us = false


# --- Recording -------------------------------------------------------------------

func start_recording() -> void:
	if playing:
		stop()
	positions.clear()
	rotations.clear()
	shown.clear()
	_rec_time = 0.0
	_holed_at = -1.0
	recording = true
	_sample()


func stop_recording() -> void:
	recording = false


## Forget the last putt (a new hole in a connected run).
func clear() -> void:
	stop()
	recording = false
	positions.clear()
	rotations.clear()
	shown.clear()


func _sample() -> void:
	positions.append(ball.global_position)
	rotations.append(ball.global_basis.get_rotation_quaternion())
	shown.append(1 if ball.visible else 0)


func _physics_process(_delta: float) -> void:
	if not recording or get_tree().paused:
		return
	if ball == null or ball.puppet:
		recording = false
		return
	_rec_time += step_time
	_sample()
	if (_holed_at >= 0.0 and _rec_time - _holed_at >= HOLED_TAIL) or _rec_time >= MAX_SECONDS:
		recording = false


func duration() -> float:
	return maxf(0.0, (positions.size() - 1) * step_time)


func has_replay() -> bool:
	return positions.size() >= 2


## A replay can start once the ball has stopped (or dropped).
func can_play() -> bool:
	if not has_replay() or recording or ball == null or ball.puppet:
		return false
	return ball.at_rest or (game != null and game.get("is_holed"))


## Where the ball was `t` seconds into the putt: [position, rotation, shown].
func pose_at(t: float) -> Array:
	var n := positions.size()
	if n == 0:
		return [Vector3.ZERO, Quaternion.IDENTITY, false]
	var f := clampf(t / step_time, 0.0, n - 1.0)
	var i := int(f)
	var j := mini(i + 1, n - 1)
	var w := f - i
	var p := positions[i].lerp(positions[j], w)
	var q := rotations[i].slerp(rotations[j], w)
	return [p, q, shown[i] != 0]


# --- Playback --------------------------------------------------------------------

func is_vr() -> bool:
	return force_vr or (game != null and game.get("is_vr"))


func play() -> bool:
	if playing:
		next_view()
		return true
	if not can_play():
		return false
	playing = true
	time = 0.0
	_end_hold = 0.0
	_make_stand_in()
	_make_camera()
	_restore = {"ball_visible": ball.visible}
	ball.visible = false
	if is_vr():
		_make_screen()
	else:
		_restore.camera = get_viewport().get_camera_3d()
		_restore.players = {}
		var p: Node = game.get("player") if game else null
		if p:
			_restore.players[p] = p.process_mode
			p.process_mode = Node.PROCESS_MODE_DISABLED
			if p is Node3D:
				_restore.player_visible = p.visible
				p.visible = false   # the club stands by the ball, which is somewhere else now
		camera.make_current()
		_make_label()
		# Single player: time stops while you watch. Not in a match (the
		# others play on) and not in VR (a paused head would be sick-making).
		var combat: Node = game.get("combat") if game else null
		var in_match: bool = combat != null and combat.get("session") != null
		if not in_match and not get_tree().paused:
			get_tree().paused = true
			_paused_by_us = true
	_place_camera(true)
	_refresh_label()
	started.emit()
	return true


func stop() -> void:
	if not playing:
		return
	playing = false
	if _paused_by_us:
		get_tree().paused = false
		_paused_by_us = false
	if is_instance_valid(ball):
		ball.visible = _restore.get("ball_visible", true)
	for p: Node in _restore.get("players", {}):
		if is_instance_valid(p):
			p.process_mode = _restore.players[p]
			if p is Node3D and _restore.has("player_visible"):
				p.visible = _restore.player_visible
	var prev: Camera3D = _restore.get("camera")
	if is_instance_valid(prev) and prev.is_inside_tree():
		prev.make_current()
	_restore.clear()
	for n in [stand_in, camera, screen, _screen_view, _label_layer, _screen_label]:
		if is_instance_valid(n):
			n.queue_free()
	stand_in = null
	camera = null
	screen = null
	_screen_view = null
	_label_layer = null
	_label = null
	_screen_label = null
	stopped.emit()


func next_view() -> void:
	view = ((view + 1) % View.size()) as View
	if playing:
		_place_camera(true)
		_refresh_label()


func restart() -> void:
	time = 0.0
	_end_hold = 0.0
	_place_camera(true)


func change_speed(slower: bool) -> void:
	speed_index = clampi(speed_index + (1 if slower else -1), 0, SPEEDS.size() - 1)
	_refresh_label()


func _process(delta: float) -> void:
	if not playing:
		return
	if not is_instance_valid(ball) or ball.puppet or (not ball.at_rest and not game.get("is_holed")):
		stop()   # the game took the ball (a new putt, a match handing it over)
		return
	advance(delta)


## Moves the replay on by `delta` seconds of real time.
func advance(delta: float) -> void:
	if time >= duration():
		_end_hold += delta
		if _end_hold >= END_HOLD:
			stop()
			return
	time = minf(duration(), time + delta * SPEEDS[speed_index])
	_show_pose()
	_place_camera(false, delta)


func _show_pose() -> void:
	var pose := pose_at(time)
	stand_in.global_transform = Transform3D(Basis(pose[1] as Quaternion), pose[0] as Vector3)
	stand_in.visible = pose[2]


func _make_stand_in() -> void:
	stand_in = Node3D.new()
	stand_in.name = "ReplayBall"
	add_child(stand_in)
	var mi := MeshInstance3D.new()
	mi.mesh = BallLook.mesh(GolfBall.RADIUS)
	mi.material_override = BallLook.material()
	stand_in.add_child(mi)
	var extra := BallLook.extra(GolfBall.RADIUS)
	if extra:
		mi.add_child(extra)
	var ground := BallLook.ground(GolfBall.RADIUS)
	if ground:
		mi.add_child(ground)
	if BallTrail.enabled:
		stand_in.add_child(BallTrail.new())
	_show_pose()


func _make_camera() -> void:
	camera = Camera3D.new()
	camera.name = "ReplayCamera"
	camera.fov = FOV
	camera.near = 0.03
	camera.cull_mask = 0xFFFFF & ~CaptureKit.HEADSET_LAYER
	if is_vr():
		_screen_view = SubViewport.new()
		_screen_view.name = "ReplayView"
		_screen_view.size = SCREEN_PIXELS
		_screen_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		_screen_view.msaa_3d = Viewport.MSAA_2X
		add_child(_screen_view)
		_screen_view.add_child(camera)
		camera.current = true
	else:
		add_child(camera)


## The floating screen in VR: world-fixed where you were looking when it began.
func _make_screen() -> void:
	screen = MeshInstance3D.new()
	screen.name = "ReplayScreen"
	var quad := QuadMesh.new()
	quad.size = Vector2(SCREEN_WIDTH, SCREEN_WIDTH * SCREEN_PIXELS.y / SCREEN_PIXELS.x)
	screen.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = _screen_view.get_texture()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	screen.material_override = mat
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen.layers = CaptureKit.HEADSET_LAYER   # the replay camera never sees its own screen
	add_child(screen)
	var head := _head()
	var eye := head.global_position if head else ball.global_position + Vector3(0, 1.6, 0)
	var fwd := -head.global_basis.z if head else Vector3.FORWARD
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var at := eye + fwd * SCREEN_DISTANCE + Vector3.DOWN * SCREEN_DROP
	screen.global_position = at
	screen.look_at(at + fwd, Vector3.UP)   # a quad faces +Z: turned so its front faces the eye
	_screen_label = Label3D.new()
	_screen_label.font_size = 28
	_screen_label.pixel_size = 0.0012
	_screen_label.modulate = UIStyle.GOLD
	_screen_label.layers = CaptureKit.HEADSET_LAYER
	_screen_label.no_depth_test = true
	add_child(_screen_label)
	_screen_label.global_transform = screen.global_transform.translated_local(Vector3(0, -quad.size.y * 0.5 - 0.06, 0))


func _head() -> Node3D:
	var p: Node = game.get("player") if game else null
	var cam: Node3D = p.get("camera") if p else null
	return cam if is_instance_valid(cam) else null


func _make_label() -> void:
	_label_layer = CanvasLayer.new()
	_label_layer.layer = 50
	add_child(_label_layer)
	_label = Label.new()
	# Bottom middle, clear of the HUD in the top left.
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 18)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	_label.add_to_group(CaptureKit.GROUP_DEV)   # clean capture mode fades it
	_label_layer.add_child(_label)


func label_text() -> String:
	var speed := "" if speed_index == 0 else "  %sx" % str(SPEEDS[speed_index])
	if is_vr():
		return "Replay: %s%s\nA: next view   B: back" % [VIEW_NAMES[view], speed]
	return "Replay: %s%s\nV next view   Space again   Up/Down speed   Esc back" % [VIEW_NAMES[view], speed]


func _refresh_label() -> void:
	if _label:
		_label.text = label_text()
	if _screen_label:
		_screen_label.text = label_text()


# --- Cameras ---------------------------------------------------------------------

## The putt's main line (flat), its middle and how far it spreads.
func path_frame() -> Dictionary:
	var a := AABB(positions[0], Vector3.ZERO)
	for p in positions:
		a = a.expand(p)
	var s := positions[0]
	var e := positions[positions.size() - 1]
	var d := Vector3(e.x - s.x, 0, e.z - s.z)
	if d.length() < 0.3:
		# Back where it started (a fall, a bounce back): use the farthest point.
		var far := s
		for p in positions:
			if Vector2(p.x - s.x, p.z - s.z).length() > Vector2(far.x - s.x, far.z - s.z).length():
				far = p
		d = Vector3(far.x - s.x, 0, far.z - s.z)
	d = d.normalized() if d.length() > 0.01 else Vector3.FORWARD
	var reach := 0.0
	for p in positions:
		reach = maxf(reach, Vector2(p.x - a.get_center().x, p.z - a.get_center().z).length())
	return {"centre": a.get_center(), "dir": d, "reach": maxf(reach, 0.5), "start": s, "end": e}


## Where the camera for `which` stands for the whole replay (fixed views).
func fixed_spot(which: View) -> Vector3:
	var fr := path_frame()
	var c: Vector3 = fr.centre
	var d: Vector3 = fr.dir
	var reach: float = fr.reach
	var fit := clampf(reach * 1.25 / tan(deg_to_rad(FOV * 0.5)), 1.8, 16.0)
	match which:
		View.SIDE:
			var side := d.cross(Vector3.UP).normalized()
			# The side the player isn't on, unless that side is walled in.
			var head := _head()
			if head and side.dot(head.global_position - c) > 0.0:
				side = -side
			var a := _clear_spot(c, c + side * fit + Vector3.UP * (fit * 0.4 + 0.4))
			var b := _clear_spot(c, c - side * fit + Vector3.UP * (fit * 0.4 + 0.4))
			return a if a.distance_to(c) >= b.distance_to(c) * 0.7 else b
		View.CUP:
			var e: Vector3 = fr.end
			var back := _approach_dir()
			return _clear_spot(e + Vector3.UP * 0.1, e + back * CUP_BACK + Vector3.UP * CUP_UP)
		View.OVERHEAD:
			var h := maxf(3.0, fit * 1.1)
			return _clear_spot(c, c + Vector3.UP * h - d * h * 0.3)
	return c


## Which way the ball was going as it finished (flat), for the cup view.
func _approach_dir() -> Vector3:
	var n := positions.size()
	var e := positions[n - 1]
	var back := int(0.6 / step_time)
	for k in range(n - 1, -1, -1):
		var p := positions[k]
		if Vector2(p.x - e.x, p.z - e.z).length() > 0.5 or k <= n - 1 - back * 4:
			var v := Vector3(e.x - p.x, 0, e.z - p.z)
			if v.length() > 0.05:
				return v.normalized()
			break
	return path_frame().dir


## `want`, pulled in toward `from` if a wall or the room is in between.
func _clear_spot(from: Vector3, want: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return want
	var q := PhysicsRayQueryParameters3D.create(from, want, VIEW_MASK)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return want
	var p: Vector3 = hit.position
	return p + (from - p).normalized() * minf(0.2, from.distance_to(p) * 0.5)


func _place_camera(snap: bool, delta := 0.0) -> void:
	if camera == null or not has_replay():
		return
	var pose := pose_at(time)
	var b: Vector3 = pose[0]
	var target := b
	var spot := camera.global_position
	match view:
		View.CHASE:
			var ahead: Vector3 = pose_at(time + 0.15)[0]
			var v := Vector3(ahead.x - b.x, 0, ahead.z - b.z)
			if v.length() > 0.02:
				_chase_dir = v.normalized() if snap else _chase_dir.slerp(v.normalized(), 1.0 - exp(-CHASE_RATE * delta))
			elif snap:
				_chase_dir = path_frame().dir
			var want := _clear_spot(b + Vector3.UP * 0.1, b - _chase_dir * CHASE_BACK + Vector3.UP * CHASE_UP)
			spot = want if snap else spot.lerp(want, 1.0 - exp(-CHASE_RATE * 2.0 * delta))
			target = b + _chase_dir * 0.6
		View.SIDE, View.OVERHEAD:
			spot = fixed_spot(view) if snap else spot
			var fr := path_frame()
			# Side zooms in on the ball; overhead keeps the whole putt in view.
			target = b if view == View.SIDE else (fr.centre as Vector3).lerp(b, 0.35)
		View.CUP:
			spot = fixed_spot(view) if snap else spot
	_look = target if snap else _look.lerp(target, 1.0 - exp(-LOOK_RATE * delta))
	camera.global_position = spot
	camera.fov = FOV
	if view == View.SIDE or view == View.CUP:
		var dist := spot.distance_to(b)
		camera.fov = clampf(rad_to_deg(2.0 * atan(ZOOM_FRAME * 0.5 / maxf(dist, 0.01))), ZOOM_MIN_FOV, FOV)
	if spot.distance_to(_look) > 0.01:
		var up := Vector3.UP if absf((_look - spot).normalized().y) < 0.99 else Vector3.FORWARD
		camera.look_at(_look, up)


# --- Keys (desktop) ---------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if is_vr() or not (event is InputEventKey and event.pressed and not event.echo):
		return
	var k := (event as InputEventKey).keycode
	if not playing:
		if k == KEY_V and not get_tree().paused and not _kit_flying():
			if play():
				get_viewport().set_input_as_handled()
		return
	match k:
		KEY_V, KEY_RIGHT:
			next_view()
		KEY_SPACE:
			restart()
		KEY_DOWN:
			change_speed(true)
		KEY_UP:
			change_speed(false)
		KEY_ESCAPE, KEY_BACKSPACE:
			stop()
		_:
			return
	get_viewport().set_input_as_handled()


func _kit_flying() -> bool:
	return CaptureKit.instance != null and CaptureKit.instance.flying
