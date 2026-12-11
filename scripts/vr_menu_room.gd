class_name VRMenuRoom
extends Node3D
## A place to stand while using a VR menu that is a whole scene (the
## multiplayer lobby): a dungeon floor and fog, the XR origin and camera, a
## laser pointer on each hand (right first, the other hand's trigger takes it
## over), and one floating VRPanel placed in front of the headset once
## tracking reports a pose. A/X brings the panel back in front of you.
##
## The start menu (`hole_menu.gd`) builds its own origin and pointers because
## it also has the turning hole model; it shares `build_room`.

## Where the panel stands, relative to the headset when placed (metres). GUESS,
## matching the start menu.
const PANEL_DISTANCE := 0.9
const PANEL_DROP := 0.15

var origin: XROrigin3D
var camera: XRCamera3D
var pointers: Array[VRPointer] = []
var panel: VRPanel
var _placed := false
var _place_wait := 0.0


static func create(panel_size: Vector2, width_m: float) -> VRMenuRoom:
	var r := VRMenuRoom.new()
	r.name = "VRRoom"
	r._build(panel_size, width_m)
	return r


## Turn on XR rendering for the main viewport when a headset is running.
static func start_xr(vp: Viewport) -> bool:
	if "--desktop" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return false
	var xr := XRServer.find_interface("OpenXR")
	if xr == null or not xr.is_initialized():
		return false
	vp.use_xr = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	return true


func _build(panel_size: Vector2, width_m: float) -> void:
	build_room(self)
	origin = XROrigin3D.new()
	origin.name = "XROrigin"
	add_child(origin)
	camera = XRCamera3D.new()
	camera.near = 0.02
	origin.add_child(camera)
	for hand in ["right_hand", "left_hand"]:
		var p := VRPointer.new()
		p.name = "Pointer_" + hand
		p.tracker = hand
		p.active = hand == "right_hand"
		p.activated.connect(_use_pointer)
		p.button_pressed.connect(_on_button)
		origin.add_child(p)
		pointers.append(p)
	panel = VRPanel.create(panel_size, width_m)
	panel.name = "Panel"
	add_child(panel)


func _ready() -> void:
	start_xr(get_viewport())
	place()


## Floor, light and fog for a VR menu, so the player is standing somewhere
## rather than floating in a void.
static func build_room(parent: Node) -> void:
	var theme := HoleTheme.get_theme("dungeon")
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = theme.palette.shadow
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#6A6390")
	e.ambient_light_energy = 0.9
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_light_color = theme.palette.shadow
	e.fog_density = 0.08
	env.environment = e
	parent.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-55, 30, 0)
	key.light_color = Color("#F2D7A8")
	key.light_energy = 0.9
	key.shadow_enabled = true
	HoleTheme.apply_shadow_quality(key)
	key.directional_shadow_max_distance = 10.0
	parent.add_child(key)
	var ground := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 6.0
	gm.bottom_radius = 6.0
	gm.height = 0.1
	ground.mesh = gm
	ground.position.y = -0.05
	ground.material_override = theme.material("stone_light", 1)
	parent.add_child(ground)


## Stand the panel in front of where the headset looks now.
func place() -> void:
	var cam := camera.global_transform
	var eye := cam.origin
	if eye.y < 0.5:
		eye.y = 1.6   # not tracking yet: assume standing height
	var fwd := -cam.basis.z
	fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	panel.face(eye + fwd * PANEL_DISTANCE + Vector3.DOWN * PANEL_DROP, eye)


func _process(delta: float) -> void:
	if not _placed:
		# Wait for the headset to report a real pose before placing the panel.
		_place_wait += delta
		if camera.position.y > 0.5 or _place_wait > 1.0:
			_placed = true
			place()


## The player pulled the trigger on the hand that was not pointing: switch.
func _use_pointer(p: VRPointer) -> void:
	for other in pointers:
		other.active = other == p


func _on_button(button: String) -> void:
	if button == "ax_button":
		place()
