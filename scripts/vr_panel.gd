class_name VRPanel
extends Node3D
## A flat 2D menu floating in the world, for VR. The UI is ordinary Godot
## Controls drawn into a SubViewport and shown on a quad; a VRPointer turns its
## ray hits into mouse events for that viewport, so buttons, hover and scroll
## containers work exactly as they do on desktop.
##
## The quad faces +Z (stand on the +Z side to read it). Its collision box is on
## UI_LAYER only, so the ball and floors never touch it and pointers ignore
## everything else.

const UI_LAYER := 1 << 19        # physics layer 20
## The UI is laid out at `logical_size` and drawn this many times larger, so
## text stays sharp in the headset while sizes match the desktop menu.
const UI_SCALE := 2.0
const PANEL_PRIORITY := 20

var viewport: SubViewport
## Put the menu's Controls in here; it is `logical_size` big.
var content: Control
var logical_size := Vector2(460, 600)
var width_m := 0.8
var mesh: MeshInstance3D
var body: StaticBody3D
var _mouse_down := false
var _last_px := Vector2(-100, -100)


static func create(size: Vector2, width_metres: float) -> VRPanel:
	var p := VRPanel.new()
	p.logical_size = size
	p.width_m = width_metres
	p._build()
	return p


func height_m() -> float:
	return width_m * logical_size.y / logical_size.x


func _build() -> void:
	viewport = SubViewport.new()
	viewport.name = "UI"
	viewport.size = Vector2i(logical_size * UI_SCALE)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.gui_embed_subwindows = true
	add_child(viewport)
	content = Control.new()
	content.name = "Content"
	content.size = logical_size
	content.scale = Vector2(UI_SCALE, UI_SCALE)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(content)

	var quad := QuadMesh.new()
	quad.size = Vector2(width_m, height_m())
	mesh = MeshInstance3D.new()
	mesh.name = "Screen"
	mesh.mesh = quad
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = viewport.get_texture()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	# Over guides that ignore depth (the builder's terrace edge, map labels),
	# which showed through the wrist panel (2026-12-15).
	mat.render_priority = PANEL_PRIORITY
	mesh.material_override = mat
	add_child(mesh)

	body = StaticBody3D.new()
	body.name = "PointerTarget"
	body.collision_layer = UI_LAYER
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width_m, height_m(), 0.01)
	shape.shape = box
	body.add_child(shape)
	add_child(body)


## Fill the panel with `control`, stretched to the whole panel.
func set_ui(control: Control) -> void:
	for c in content.get_children():
		c.queue_free()
	content.add_child(control)
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Viewport pixel for a world point on the panel (outside the panel gives a
## pixel outside the viewport).
func world_to_pixel(world: Vector3) -> Vector2:
	var local := to_local(world)
	var uv := Vector2(local.x / width_m + 0.5, 0.5 - local.y / height_m())
	return uv * Vector2(viewport.size)


func pointer_move(world: Vector3) -> void:
	var px := world_to_pixel(world)
	var ev := InputEventMouseMotion.new()
	ev.position = px
	ev.global_position = px
	ev.relative = px - _last_px
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if _mouse_down else 0
	_last_px = px
	viewport.push_input(ev, true)


func pointer_button(world: Vector3, pressed: bool) -> void:
	pointer_move(world)
	_mouse_down = pressed
	_send_button(MOUSE_BUTTON_LEFT, pressed)


## One wheel notch at the pointer: up = true scrolls the list up.
func pointer_scroll(world: Vector3, up: bool) -> void:
	pointer_move(world)
	var b := MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	_send_button(b, true)
	_send_button(b, false)


## The pointer left the panel: end any hover, and drop a held click.
func pointer_exit() -> void:
	if _mouse_down:
		_mouse_down = false
		_send_button(MOUSE_BUTTON_LEFT, false)
	var ev := InputEventMouseMotion.new()
	ev.position = Vector2(-100, -100)
	ev.global_position = ev.position
	_last_px = ev.position
	viewport.push_input(ev, true)


func _send_button(index: MouseButton, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = index
	ev.pressed = pressed
	ev.position = _last_px
	ev.global_position = _last_px
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if _mouse_down else 0
	viewport.push_input(ev, true)


## Stand the panel at `pos` facing `toward` (the panel's front, +Z, looks at it).
func face(pos: Vector3, toward: Vector3) -> void:
	var look := pos - toward
	look.y = 0
	if look.length() < 0.001:
		look = Vector3.FORWARD
	# -Z points away from the viewer, so the +Z front faces them.
	global_transform = Transform3D(Basis.looking_at(look.normalized()), pos)
