class_name VRPointer
extends XRController3D
## Laser pointer for VR menus. Follows a controller's "aim" pose, casts a ray
## at VRPanel targets (physics layer VRPanel.UI_LAYER only), and turns the
## trigger into a left click and the stick's up/down into the scroll wheel.
##
## Set `tracker` to "right_hand" or "left_hand" before adding it to the tree.
## `enabled = false` hides it and stops it pointing. An inactive pointer (see
## `active`) draws no ray; pulling its trigger only emits `activated`, so the
## owner can switch to the hand the player is using.

signal activated(pointer: VRPointer)
signal clicked(panel: VRPanel)

const LENGTH := 4.0
const TRIGGER_PRESS := 0.6          # analog values, as in vr_player.gd (Virtual Desktop)
const TRIGGER_RELEASE := 0.3
const SCROLL_DEADZONE := 0.5
const SCROLL_REPEAT := 0.12         # seconds between wheel notches while the stick is held
const RAY_COLOR := Color("#D4AF37")

var enabled := true:
	set(v):
		enabled = v
		visible = v
		if not v:
			_leave()
			_held = false
var active := true
## false: the ray only shows while it is on a panel (the workshop, where the
## hand is also a tool and a 4 m beam over the table would be in the way).
var show_idle_ray := true
var hovered: VRPanel
var hit_point := Vector3.ZERO

var _held := false
var _scroll_wait := 0.0
var _ray: MeshInstance3D
var _dot: MeshInstance3D


func _ready() -> void:
	pose = "aim"
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = RAY_COLOR
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color.a = 0.7
	mat.render_priority = VRPanel.PANEL_PRIORITY + 1   # ray and dot show over the panel
	var box := BoxMesh.new()
	box.size = Vector3(0.003, 0.003, 1.0)
	_ray = MeshInstance3D.new()
	_ray.name = "Ray"
	_ray.mesh = box
	_ray.material_override = mat
	_ray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ray)
	var dot_mat := mat.duplicate() as StandardMaterial3D
	dot_mat.albedo_color = Color(1, 0.95, 0.7)
	dot_mat.no_depth_test = true
	var sphere := SphereMesh.new()
	sphere.radius = 0.006
	sphere.height = 0.012
	_dot = MeshInstance3D.new()
	_dot.name = "Dot"
	_dot.mesh = sphere
	_dot.material_override = dot_mat
	_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dot)
	_draw(LENGTH, false)


func _physics_process(delta: float) -> void:
	if enabled:
		step(get_float("trigger"), get_vector2("primary"), delta)


## One update with the given inputs. Tests call this directly.
func step(trigger: float, stick: Vector2, delta: float) -> void:
	var press := trigger > TRIGGER_PRESS and not _held
	var release := trigger < TRIGGER_RELEASE and _held
	if press:
		_held = true
	elif release:
		_held = false
	if not active:
		_ray.visible = false
		_dot.visible = false
		_leave()
		if press:
			activated.emit(self)
		return
	_ray.visible = true

	var panel := _cast()
	if panel != hovered:
		_leave()
		hovered = panel
	if hovered == null:
		_draw(LENGTH, false)
		_ray.visible = show_idle_ray
		return
	_draw(global_position.distance_to(hit_point), true)
	if press:
		hovered.pointer_button(hit_point, true)
	elif release:
		var panel_hit := hovered
		hovered.pointer_button(hit_point, false)
		clicked.emit(panel_hit)
		trigger_haptic_pulse("haptic", 0.0, 0.25, 0.03, 0.0)
	else:
		hovered.pointer_move(hit_point)

	_scroll_wait = maxf(0.0, _scroll_wait - delta)
	if absf(stick.y) > SCROLL_DEADZONE and _scroll_wait == 0.0:
		hovered.pointer_scroll(hit_point, stick.y > 0.0)
		_scroll_wait = SCROLL_REPEAT
	elif absf(stick.y) <= SCROLL_DEADZONE:
		_scroll_wait = 0.0


## The panel the ray hits, or null. Sets hit_point.
func _cast() -> VRPanel:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return null
	var from := global_position
	var to := from - global_basis.z.normalized() * LENGTH
	var q := PhysicsRayQueryParameters3D.create(from, to, VRPanel.UI_LAYER)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return null
	var node: Node = hit.collider
	while node != null and not node is VRPanel:
		node = node.get_parent()
	if node == null:
		return null
	hit_point = hit.position
	return node as VRPanel


func _leave() -> void:
	if hovered and is_instance_valid(hovered):
		hovered.pointer_exit()
	hovered = null


func _draw(length: float, on_target: bool) -> void:
	if _ray == null:
		return
	_ray.scale = Vector3(1, 1, length)
	_ray.position = Vector3(0, 0, -length * 0.5)
	_dot.visible = on_target
	_dot.position = Vector3(0, 0, -length)


## A controller's grip, trigger, stick and A/X, B/Y as one dictionary; tests
## stand in for a headset with `fake[hand.name]` (the workshop and the
## chapter map read their hands this way).
static func read_hand(hand: XRController3D, fake: Dictionary) -> Dictionary:
	if fake.has(hand.name):
		var f: Dictionary = fake[hand.name]
		return {"grip": f.get("grip", 0.0), "trigger": f.get("trigger", 0.0), "stick": f.get("stick", Vector2.ZERO),
				"ax": f.get("ax", false), "by": f.get("by", false)}
	return {"grip": hand.get_float("grip"), "trigger": hand.get_float("trigger"),
			"stick": hand.get_vector2("primary"), "ax": hand.is_button_pressed("ax_button"),
			"by": hand.is_button_pressed("by_button")}
