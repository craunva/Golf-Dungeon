class_name CaptureKit
extends Node
## Capture kit for trailer footage and store stills (Casey, 2026-12-17: "an
## in-game capture kit"). Registered as the autoload `CaptureKitRuntime`; it
## does nothing until one of its keys is pressed and never changes physics or
## the rules. Off on Quest (Android) and headless. How to use it: CAPTURE.md.
##   F9          clean mode: off, clean (no help button, prompts or cursor),
##               bare (no 2D HUD and no text over the cup either)
##   Shift+F9    brightness boost: off, x1.4, x2 (VR: the spectator view only)
##   F10         photo camera (fly), F10 or Esc again: back to the game as it was
##   F11         VR spectator window: smoothed first person, over the shoulder, off
##   F12         still at 2160 px high (3D only), Shift+F12: the window as shown
## In the photo camera: WASD move, Q/E down/up, Shift fast, Ctrl slow, mouse
## look, wheel zoom (FOV), Ctrl+wheel focus distance, Alt+wheel blur, F focus
## on what is in the middle, P pause the game.
## `-- --capture-fly[=seconds]` flies a scripted pass over the hole and quits:
## with Godot's `--write-movie` that is a clip (tools/capture_flythrough.ps1).

enum Clean { OFF, CLEAN, BARE }
enum Spectator { OFF, FIRST_PERSON, SHOULDER }
const CLEAN_NAMES := ["off", "clean", "bare"]
const SPECTATOR_NAMES := ["off", "smoothed first person", "over the shoulder"]

## Help buttons, prompts and hints: faded out in clean mode (modulate, so the
## game's own visible toggles are left alone).
const GROUP_DEV := "capture_dev"
## 3D HUD text (the line over the cup): hidden in bare mode.
const GROUP_HUD3D := "capture_hud3d"
## Visual layer 20: things only the headset should see (comfort vignette, the
## toast in front of the eyes). The spectator camera leaves it out.
const HEADSET_LAYER := 1 << 19
const BOOSTS := [1.0, 1.4, 2.0]
const STILL_HEIGHT := 2160
const DIR := "user://captures"

# Photo camera
const FLY_SPEED := 4.0          # m/s
const FLY_FAST := 4.0           # x with Shift
const FLY_SLOW := 0.25          # x with Ctrl
const LOOK_SPEED := 0.0025      # rad per pixel
const FOV_MIN := 12.0
const FOV_MAX := 100.0

# Spectator (GUESSes until Casey has watched it in the headset)
const FP_POS_RATE := 8.0        # 1/s: how fast the view catches the head
const FP_TURN_RATE := 4.0       # 1/s: turning is calmer than moving
const FP_FOV := 80.0
const SHOULDER_BACK := 1.8      # m behind the head
const SHOULDER_UP := 0.6
const SHOULDER_SIDE := 0.45     # m to the right
const SHOULDER_RATE := 3.0
const SHOULDER_FOV := 70.0
const SHOULDER_BALL_RANGE := 7.0   # a ball nearer than this pulls the look toward it
const SPECTATOR_SIZE := Vector2i(1280, 720)

## What main.gd's HUD reads (no instance needed in tests).
static var clean_level := Clean.OFF
static var instance: CaptureKit

## False on Quest and headless: no keys, no windows. Tests call the methods.
var enabled := false
var boost_index := 0
var flying := false
var spectator_mode := Spectator.OFF
## Tests: the scene to act on instead of the current scene, and the head the
## spectator follows instead of the XR camera.
var scene_override: Node = null
var head_override: Node3D = null
## Tests: act as VR without a headset.
var force_vr := false

var photo_cam: Camera3D
var spectator_cam: Camera3D
var fov := 60.0
var dof_focus := 4.0
var dof_blur := 0.0
var last_still := ""

var _yaw := 0.0
var _pitch := 0.0
var _fly_cam: Camera3D           # the camera being flown (photo cam, or the spectator in VR)
var _restore := {}
var _paused_by_kit := false
var _faded := {}                 # node -> modulate before clean mode
var _hidden: Array[Node] = []    # nodes bare mode hid
var _clean_t := 0.0
var _scene_seen: Node = null
var _env_seen: Environment = null
var _spectator_view: Viewport    # the spectator window (a SubViewport when headless)
var _spec_pos := Vector3.ZERO
var _spec_fwd := Vector3.FORWARD
var _spec_look := Vector3.ZERO
var _spec_ready := false
var _overlay: Label
var _overlay_t := 0.0
var _script_fly := {}            # the --capture-fly pass


func _init() -> void:
	instance = self
	name = "CaptureKit"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	enabled = DisplayServer.get_name() != "headless" and OS.get_name() != "Android"
	set_process_input(enabled)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--capture-fly"):
			var secs := a.get_slice("=", 1).to_float() if "=" in a else 10.0
			_script_fly = {"secs": maxf(2.0, secs), "t": -1.0, "wait": 1.0}


func _exit_tree() -> void:
	if instance == self:
		instance = null
		clean_level = Clean.OFF


# --- Keys ----------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	_on_input(event)


## Root window and spectator window input both come here.
func _on_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		var used := true
		match k.keycode:
			KEY_F9:
				if k.shift_pressed:
					set_boost((boost_index + 1) % BOOSTS.size())
				else:
					set_clean((clean_level + 1) % 3)
			KEY_F10:
				set_flying(not flying)
			KEY_F11:
				set_spectator((spectator_mode + 1) % 3)
			KEY_F12:
				if k.shift_pressed:
					save_window_shot()
				else:
					take_still()
			KEY_ESCAPE:
				used = flying
				if flying:
					set_flying(false)
			KEY_P:
				used = flying
				if flying:
					set_paused(not _paused_by_kit)
			KEY_F:
				used = flying
				if flying:
					autofocus()
			_:
				used = false
		if used:
			get_viewport().set_input_as_handled()
		return
	if not flying or not _script_fly.is_empty():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel := (event as InputEventMouseMotion).relative
		_yaw -= rel.x * LOOK_SPEED
		_pitch = clampf(_pitch - rel.y * LOOK_SPEED, -1.5, 1.5)
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		var step := 0
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			step = -1
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			step = 1
		if step == 0:
			return
		if mb.ctrl_pressed:
			dof_focus = clampf(dof_focus * pow(1.12, -step), 0.2, 200.0)
			_toast("Focus %.1f m" % dof_focus)
		elif mb.alt_pressed:
			dof_blur = clampf(dof_blur - step * 0.02, 0.0, 0.5)
			_toast("Blur %.2f%s" % [dof_blur, " (off)" if dof_blur == 0.0 else ""])
		else:
			fov = clampf(fov + step * 2.0, FOV_MIN, FOV_MAX)
			_toast("FOV %d" % roundi(fov))
		_apply_fly_settings()


# --- Clean mode ----------------------------------------------------------------

func set_clean(level: int) -> void:
	clean_level = level as Clean
	_apply_clean()
	_refresh_scene_hud()
	_toast("Clean mode: " + CLEAN_NAMES[level])


func _apply_clean() -> void:
	# Undo, then do again: picks up nodes made since (a new hole's HUD).
	for n: Node in _faded:
		if is_instance_valid(n):
			(n as CanvasItem).modulate = _faded[n]
	_faded.clear()
	for n in _hidden:
		if is_instance_valid(n):
			n.set("visible", true)
	_hidden.clear()
	if clean_level == Clean.OFF:
		_set_cursor_hidden(false)
		return
	_set_cursor_hidden(not flying)
	for n in get_tree().get_nodes_in_group(GROUP_DEV):
		if n is CanvasItem and _in_scene(n):
			_faded[n] = (n as CanvasItem).modulate
			(n as CanvasItem).modulate = Color(1, 1, 1, 0)
	if clean_level == Clean.BARE:
		var scene := _scene()
		var hide: Array[Node] = []
		if scene:
			hide.append_array(scene.find_children("*", "CanvasLayer", true, false))
		hide.append_array(get_tree().get_nodes_in_group(GROUP_HUD3D))
		for n in hide:
			if _in_scene(n) and n.get("visible") == true:
				n.set("visible", false)
				_hidden.append(n)


func _in_scene(n: Node) -> bool:
	var scene := _scene()
	return scene != null and (n == scene or scene.is_ancestor_of(n))


func _refresh_scene_hud() -> void:
	var scene := _scene()
	if scene and scene.has_method("_refresh_hud"):
		scene.call("_refresh_hud")


## The cursor is drawn see-through rather than hidden: the game's own mouse
## modes (the captured swing) keep working.
func _set_cursor_hidden(on: bool) -> void:
	if not enabled:
		return
	var img: Image = null
	if on:
		img = Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
	for shape in [Input.CURSOR_ARROW, Input.CURSOR_POINTING_HAND, Input.CURSOR_IBEAM, Input.CURSOR_DRAG, Input.CURSOR_MOVE]:
		Input.set_custom_mouse_cursor(img, shape)


# --- Brightness boost -------------------------------------------------------------

func set_boost(i: int) -> void:
	boost_index = i
	_apply_boost()
	_toast("Brightness boost: " + ("off" if i == 0 else "x%.1f" % BOOSTS[i]))


func boost() -> float:
	return BOOSTS[boost_index]


## Desktop: the world's exposure (everything on screen and in stills). VR:
## only the spectator and photo cameras, never the headset.
func _apply_boost() -> void:
	var env := world_environment()
	_env_seen = env
	var vr := is_vr()
	if env:
		if not env.has_meta("capture_base_exposure"):
			env.set_meta("capture_base_exposure", env.tonemap_exposure)
		var base: float = env.get_meta("capture_base_exposure")
		env.tonemap_exposure = base * (1.0 if vr else boost())
		if boost_index == 0:
			env.remove_meta("capture_base_exposure")
	for cam in [photo_cam, spectator_cam]:
		if cam and cam.attributes:
			(cam.attributes as CameraAttributesPractical).exposure_multiplier = boost() if vr else 1.0


func world_environment() -> Environment:
	var scene := _scene()
	if scene and scene is Node3D and (scene as Node3D).get_world_3d():
		return (scene as Node3D).get_world_3d().environment
	var w := get_viewport().find_world_3d() if is_inside_tree() else null
	return w.environment if w else null


# --- Photo camera ---------------------------------------------------------------

func set_flying(on: bool) -> void:
	if on == flying:
		return
	if on:
		var src := view_camera()
		if is_vr():
			if spectator_mode == Spectator.OFF:
				set_spectator(Spectator.FIRST_PERSON)
			_fly_cam = spectator_cam
		else:
			if photo_cam == null:
				photo_cam = _make_camera("PhotoCamera")
				add_child(photo_cam)
			_restore.camera = get_viewport().get_camera_3d()
			_fly_cam = photo_cam
		_restore.mouse = Input.mouse_mode
		_restore.players = {}
		for p in _players():
			_restore.players[p] = p.process_mode
			p.process_mode = Node.PROCESS_MODE_DISABLED
		if src and src != _fly_cam:
			_fly_cam.global_transform = src.global_transform
			fov = 75.0 if src is XRCamera3D else src.fov
		var e := _fly_cam.global_basis.get_euler(EULER_ORDER_YXZ)
		_pitch = e.x
		_yaw = e.y
		flying = true
		if _fly_cam == photo_cam:
			photo_cam.make_current()
		if _script_fly.is_empty() and enabled:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_apply_fly_settings()
		_apply_boost()
		_set_cursor_hidden(false)
		_toast("Photo camera: WASD Q/E fly, mouse look, wheel FOV, Ctrl+wheel focus, Alt+wheel blur, F focus, P pause, F12 still, F10 back")
	else:
		flying = false
		if _paused_by_kit:
			set_paused(false)
		for p: Node in _restore.get("players", {}):
			if is_instance_valid(p):
				p.process_mode = _restore.players[p]
		var prev: Camera3D = _restore.get("camera")
		if _fly_cam == photo_cam and photo_cam:
			if is_instance_valid(prev) and prev.is_inside_tree():
				prev.make_current()
			else:
				photo_cam.clear_current(true)
		if enabled and _restore.has("mouse"):
			Input.mouse_mode = _restore.mouse
		_restore.clear()
		_fly_cam = null
		_spec_ready = false   # the spectator eases back to the head
		_apply_clean()
		_toast("Photo camera off")


func set_paused(on: bool) -> void:
	if on and not get_tree().paused:
		get_tree().paused = true
		_paused_by_kit = true
	elif not on and _paused_by_kit:
		get_tree().paused = false
		_paused_by_kit = false
	_toast("Game paused" if _paused_by_kit else "Game running")


## Desktop players in the scene (they read keys and the mouse every frame,
## so they are switched off while the photo camera flies).
func _players() -> Array[Node]:
	var out: Array[Node] = []
	var scene := _scene()
	if scene == null:
		return out
	for n in scene.find_children("*", "Node3D", true, false):
		var s: Script = n.get_script()
		if s and s.resource_path.ends_with("desktop_player.gd"):
			out.append(n)
	return out


func _make_camera(cam_name: String) -> Camera3D:
	var cam := Camera3D.new()
	cam.name = cam_name
	cam.near = 0.02
	cam.far = 4000.0
	cam.attributes = CameraAttributesPractical.new()
	return cam


func _apply_fly_settings() -> void:
	if _fly_cam == null:
		return
	_fly_cam.fov = fov
	var a := _fly_cam.attributes as CameraAttributesPractical
	if a == null:
		return
	var on := dof_blur > 0.0
	a.dof_blur_far_enabled = on
	a.dof_blur_near_enabled = on
	a.dof_blur_amount = dof_blur
	a.dof_blur_far_distance = dof_focus * 1.15
	a.dof_blur_far_transition = maxf(0.5, dof_focus)
	a.dof_blur_near_distance = dof_focus * 0.7
	a.dof_blur_near_transition = dof_focus * 0.5


## Focus on whatever is in the middle of the view.
func autofocus() -> void:
	if _fly_cam == null:
		return
	var from := _fly_cam.global_position
	var to := from - _fly_cam.global_basis.z * 300.0
	var hit := _fly_cam.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
	if hit:
		dof_focus = maxf(0.2, from.distance_to(hit.position))
		if dof_blur == 0.0:
			dof_blur = 0.08
		_apply_fly_settings()
		_toast("Focus %.1f m" % dof_focus)


func _step_fly(delta: float) -> void:
	var move := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		move.z -= 1
	if Input.is_key_pressed(KEY_S):
		move.z += 1
	if Input.is_key_pressed(KEY_A):
		move.x -= 1
	if Input.is_key_pressed(KEY_D):
		move.x += 1
	var up := 0.0
	if Input.is_key_pressed(KEY_E):
		up += 1
	if Input.is_key_pressed(KEY_Q):
		up -= 1
	var speed := FLY_SPEED
	if Input.is_key_pressed(KEY_SHIFT):
		speed *= FLY_FAST
	if Input.is_key_pressed(KEY_CTRL):
		speed *= FLY_SLOW
	fly_step(move, up, speed, delta)


## Moves the flown camera: `move` in view space (x right, z back), `up` along
## the world's up. Tests call it straight.
func fly_step(move: Vector3, up: float, speed: float, delta: float) -> void:
	if _fly_cam == null:
		return
	var b := Basis.from_euler(Vector3(_pitch, _yaw, 0.0), EULER_ORDER_YXZ)
	var v := b * move.limit_length(1.0) + Vector3.UP * up
	_fly_cam.global_transform = Transform3D(b, _fly_cam.global_position + v * speed * delta)


# --- Spectator (VR) --------------------------------------------------------------

func set_spectator(mode: int) -> void:
	if mode != Spectator.OFF and not is_vr():
		_toast("The spectator view is for VR (play with the headset on)")
		spectator_mode = Spectator.OFF
		return
	if mode == Spectator.OFF and flying and _fly_cam == spectator_cam:
		set_flying(false)
	spectator_mode = mode as Spectator
	if mode == Spectator.OFF:
		if _spectator_view:
			_spectator_view.queue_free()
		_spectator_view = null
		spectator_cam = null
		_toast("Spectator view off")
		return
	if _spectator_view == null:
		_open_spectator()
	_spec_ready = false
	spectator_cam.fov = FP_FOV if mode == Spectator.FIRST_PERSON else SHOULDER_FOV
	_apply_boost()
	_toast("Spectator view: " + SPECTATOR_NAMES[mode])


## A second, native window (capture it in OBS) with its own camera in the
## same world; the headset's view is not touched. Headless: a SubViewport
## that never draws, so tests can step the camera.
func _open_spectator() -> void:
	spectator_cam = _make_camera("SpectatorCamera")
	spectator_cam.cull_mask = 0xFFFFF & ~HEADSET_LAYER
	if enabled:
		var w := Window.new()
		w.title = "Golf Dungeon spectator (F11 view, F10 fly, F12 still)"
		w.size = SPECTATOR_SIZE
		w.force_native = true
		w.initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_PRIMARY_SCREEN
		w.close_requested.connect(func(): set_spectator(Spectator.OFF))
		w.window_input.connect(_on_input)
		_spectator_view = w
	else:
		var sv := SubViewport.new()
		sv.size = Vector2i(64, 36)
		sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_spectator_view = sv
	_spectator_view.name = "Spectator"
	_spectator_view.add_child(spectator_cam)
	add_child(_spectator_view)
	spectator_cam.make_current()
	if _spectator_view is Window:
		var label := _make_overlay_label()
		_spectator_view.add_child(label)


func spectator_window() -> Window:
	return _spectator_view as Window


func _head() -> Node3D:
	if head_override:
		return head_override
	var cam := get_tree().root.get_camera_3d()
	return cam if cam is XRCamera3D else null


func _ball_position() -> Vector3:
	var scene := _scene()
	var ball: Node3D = scene.get("ball") as Node3D if scene else null
	return ball.global_position if ball and ball.is_inside_tree() else Vector3.INF


func step_spectator(delta: float) -> void:
	if spectator_cam == null or flying:
		return
	var head := _head()
	if head == null or not head.is_inside_tree():
		return
	var hx := head.global_transform
	if spectator_mode == Spectator.FIRST_PERSON:
		if not _spec_ready:
			_spec_pos = hx.origin
			_spec_fwd = -hx.basis.z.normalized()
		var r := smooth_first_person(_spec_pos, _spec_fwd, hx, delta)
		_spec_pos = r[0]
		_spec_fwd = r[1]
		spectator_cam.global_transform = Transform3D(level_basis(_spec_fwd), _spec_pos)
	else:
		var t := shoulder_target(hx, _ball_position())
		var k := 1.0 - exp(-SHOULDER_RATE * delta)
		if not _spec_ready:
			k = 1.0
		_spec_pos = _spec_pos.lerp(t[0], k)
		_spec_look = _spec_look.lerp(t[1], k)
		spectator_cam.global_transform = Transform3D(level_basis(_spec_look - _spec_pos), _spec_pos)
	_spec_ready = true


## One step of the smoothed first-person view: position and look direction
## eased toward the head's. Returns [position, forward].
static func smooth_first_person(pos: Vector3, fwd: Vector3, head: Transform3D, delta: float) -> Array:
	var p := pos.lerp(head.origin, 1.0 - exp(-FP_POS_RATE * delta))
	var hf := (-head.basis.z).normalized()
	var f := fwd.normalized().slerp(hf, 1.0 - exp(-FP_TURN_RATE * delta))
	return [p, f.normalized()]


## Where the over-the-shoulder camera wants to be and look: behind and right
## of the head, looking ahead of the player or toward a ball close by.
## Returns [position, look point].
static func shoulder_target(head: Transform3D, ball: Vector3) -> Array:
	var flat := -head.basis.z
	flat.y = 0.0
	flat = flat.normalized() if flat.length() > 0.01 else Vector3.FORWARD
	var right := flat.cross(Vector3.UP)
	var pos := head.origin - flat * SHOULDER_BACK + Vector3.UP * SHOULDER_UP + right * SHOULDER_SIDE
	var look := head.origin + flat * 2.5 + Vector3.DOWN * 0.8
	if ball != Vector3.INF and ball.distance_to(head.origin) < SHOULDER_BALL_RANGE:
		look = head.origin.lerp(ball, 0.7)
	return [pos, look]


## A view looking along `fwd` with no roll (horizon level), never straight
## up or down.
static func level_basis(fwd: Vector3) -> Basis:
	var f := fwd.normalized() if fwd.length() > 0.0001 else Vector3.FORWARD
	if absf(f.y) > 0.97:
		var flat := Vector3(f.x, 0, f.z)
		flat = flat.normalized() if flat.length() > 0.0001 else Vector3.FORWARD
		f = (flat * 0.243 + Vector3.UP * signf(f.y) * 0.97).normalized()
	return Basis.looking_at(f, Vector3.UP)


# --- Stills ----------------------------------------------------------------------

## The camera whose view a still shows: the flown camera, else the spectator,
## else what the window shows.
func view_camera() -> Camera3D:
	if flying and _fly_cam:
		return _fly_cam
	if spectator_cam:
		return spectator_cam
	return get_viewport().get_camera_3d() if is_inside_tree() else null


## Renders the current view again, 3D only (no HUD), at STILL_HEIGHT pixels
## high in the window's shape, and saves it under user://captures. Returns
## the saved file's path ("" when nothing could be drawn, as headless).
func take_still(height := STILL_HEIGHT) -> String:
	var src := view_camera()
	if src == null:
		_toast("No camera to take a still from")
		return ""
	var win := Vector2(get_tree().root.size)
	if _spectator_view is Window:
		win = Vector2((_spectator_view as Window).size)
	var aspect := win.x / win.y if win.y > 0 else 16.0 / 9.0
	var sv := SubViewport.new()
	sv.name = "StillViewport"
	sv.size = Vector2i(roundi(height * aspect), height)
	sv.msaa_3d = Viewport.MSAA_4X
	sv.render_target_update_mode = SubViewport.UPDATE_ONCE
	var cam := Camera3D.new()
	cam.fov = 90.0 if src is XRCamera3D else src.fov
	cam.near = src.near
	cam.far = src.far
	cam.cull_mask = src.cull_mask & ~HEADSET_LAYER
	cam.environment = src.environment
	cam.attributes = src.attributes
	sv.add_child(cam)
	add_child(sv)
	cam.global_transform = src.global_transform
	cam.make_current()
	if DisplayServer.get_name() == "headless":
		sv.queue_free()   # nothing is ever drawn (and frame_post_draw never comes)
		return ""
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := sv.get_texture().get_image() if sv.get_texture() else null
	sv.queue_free()
	if img == null or img.is_empty():
		_toast("Could not draw the still")
		return ""
	return _save(img, "still")


## The window exactly as shown, HUD and all (the spectator window when open).
func save_window_shot() -> String:
	var vp: Viewport = _spectator_view if _spectator_view is Window else get_viewport()
	var tex := vp.get_texture()
	var img := tex.get_image() if tex else null
	if img == null or img.is_empty():
		_toast("Could not read the window")
		return ""
	return _save(img, "shot")


## Saves under user://captures as golf_<kind>_<date>.png and says where.
func _save(img: Image, kind: String) -> String:
	var dir := ProjectSettings.globalize_path(DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var path := "%s/golf_%s_%s.png" % [dir, kind, stamp]
	var n := 2
	while FileAccess.file_exists(path):
		path = "%s/golf_%s_%s_%d.png" % [dir, kind, stamp, n]
		n += 1
	if img.save_png(path) != OK:
		_toast("Could not save " + path)
		return ""
	last_still = path
	print("Capture saved: ", path)
	_toast("Saved %dx%d: %s" % [img.get_width(), img.get_height(), path])
	return path


# --- Scripted flythrough (--capture-fly) --------------------------------------------

## The pass over a hole at t in [0, 1]: from low behind the tee, up and
## past the hole's middle (`mid`, INF = halfway from tee to cup), to high
## beyond the cup looking back down at it.
static func fly_pose(t: float, tee: Vector3, cup: Vector3, mid := Vector3.INF) -> Transform3D:
	var flat := cup - tee
	flat.y = 0.0
	var length := flat.length()
	var dir := flat / length if length > 0.1 else Vector3.FORWARD
	var side := dir.cross(Vector3.UP)
	if mid == Vector3.INF:
		mid = tee.lerp(cup, 0.5)
	var s := smoothstep(0.0, 1.0, t)
	var a := tee - dir * 3.0 + Vector3.UP * 2.0
	var b := mid + side * (1.5 + length * 0.3) + Vector3.UP * (2.5 + length * 0.2)
	var c := cup + dir * 1.5 - side * 1.0 + Vector3.UP * (2.5 + length * 0.3)
	var pos := a.lerp(b, s).lerp(b.lerp(c, s), s)
	var u := clampf(0.15 + s, 0.0, 1.0)
	var look := tee.lerp(mid, u).lerp(mid.lerp(cup, u), u)
	return Transform3D(level_basis(look - pos), pos)


## The middle of a hole's tiles (an L-shaped hole's corner, not the empty
## space between tee and cup); INF when it has none.
static func hole_middle(h: HoleData) -> Vector3:
	if h.tiles.is_empty():
		return Vector3.INF
	var sum := Vector3.ZERO
	for t in h.tiles:
		sum += HoleData.cell_center(int(t.x), int(t.y), int(t.z))
	return sum / h.tiles.size()


func _step_script_fly(delta: float) -> void:
	var scene := _scene()
	var hole = scene.get("hole") if scene else null
	if not (hole is HoleData) or scene.get("ball") == null:
		return
	if _script_fly.t < 0.0:
		_script_fly.wait -= delta
		if _script_fly.wait > 0.0:
			return
		set_clean(Clean.BARE)
		set_flying(true)
		_script_fly.t = 0.0
		_overlay_t = 0.0
	var h: HoleData = hole
	var xf := (scene as Node3D).global_transform
	_script_fly.t += delta / float(_script_fly.secs)
	var mid := hole_middle(h)
	var pose := fly_pose(minf(1.0, _script_fly.t), xf * h.tee, xf * h.cup, xf * mid if mid != Vector3.INF else mid)
	if _fly_cam:
		_fly_cam.global_transform = pose
	if _script_fly.t >= 1.15:
		print("Capture flythrough done")
		get_tree().quit()


# --- Every frame ---------------------------------------------------------------

func _process(delta: float) -> void:
	var scene := _scene()
	if scene != _scene_seen:
		_scene_seen = scene
		if flying and _fly_cam == photo_cam:
			set_flying(false)   # a new scene has its own camera
		if clean_level != Clean.OFF:
			_apply_clean()
	if boost_index != 0 and world_environment() != _env_seen:
		_apply_boost()
	if clean_level != Clean.OFF:
		_clean_t -= delta
		if _clean_t <= 0.0:
			_clean_t = 0.5
			_apply_clean()
	if not _script_fly.is_empty():
		_step_script_fly(delta)
	elif flying:
		_step_fly(delta)
	step_spectator(delta)
	if _overlay_t > 0.0:
		_overlay_t -= delta
		if _overlay_t <= 0.0:
			_show_overlay("")


func _scene() -> Node:
	if scene_override and is_instance_valid(scene_override):
		return scene_override
	return get_tree().current_scene if is_inside_tree() else null


func is_vr() -> bool:
	return force_vr or (is_inside_tree() and get_tree().root.use_xr)


# --- Messages --------------------------------------------------------------------

## A short line top left for 3 s (also printed). Never in F12 stills.
func _toast(text: String) -> void:
	print("Capture: ", text)
	if not enabled or not _script_fly.is_empty():
		return
	if _overlay == null:
		var layer := CanvasLayer.new()
		layer.layer = 120
		add_child(layer)
		_overlay = _make_overlay_label()
		layer.add_child(_overlay)
	_overlay_t = 3.0
	_show_overlay(text)


func _show_overlay(text: String) -> void:
	for l in _overlay_labels():
		l.text = text
		l.visible = text != ""


func _overlay_labels() -> Array[Label]:
	var out: Array[Label] = []
	if _overlay:
		out.append(_overlay)
	if _spectator_view is Window:
		var l := _spectator_view.get_node_or_null("CaptureOverlay") as Label
		if l:
			out.append(l)
	return out


func _make_overlay_label() -> Label:
	var l := Label.new()
	l.name = "CaptureOverlay"
	l.position = Vector2(16, 64)
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.visible = false
	return l
