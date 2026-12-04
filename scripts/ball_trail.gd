class_name BallTrail
extends MeshInstance3D
## A short fading ribbon behind a moving ball, so jumps, bounces and lines read
## at a glance. Add it as a child of the ball (or any Node3D that moves); it
## samples the parent's position every frame and draws one camera-facing strip
## in world space. The strip is turned toward the camera in the shader, per
## eye in VR. Cost: one unshaded, shadowless draw call while the ball moves,
## nothing at rest (the mesh is emptied and hidden).
##
## On by default; the player's choice is `enabled`, saved in
## user://settings.cfg [display] ball_trail (desktop options and VR pause menu).

## Looks (colour, length, width, fade) live in `TrailStyle` so they can become
## cosmetics later; these are the mechanics.
const MIN_STEP := 0.006       # metres between kept points
const MAX_POINTS := 128       # at most one point a frame: 0.75 s at 144 fps fits
## A frame that jumps further than this (metres per second of frame time) is a
## teleport (reset, next tee, pipe exit, a stream catching up), not travel.
const TELEPORT_SPEED := 25.0
const TELEPORT_MIN := 0.5

const SETTINGS_SECTION := "display"
const SETTINGS_KEY := "ball_trail"

static var enabled := true
## Tests point this at a scratch file.
static var settings_path := "user://settings.cfg"
static var _loaded := false

## How it looks. Other players' balls get `TrailStyle.default_style().tinted(...)`.
var style: TrailStyle = TrailStyle.default_style()
var _points: Array[Vector3] = []
var _ages: Array[float] = []
var _last_pos := Vector3.ZERO
var _last_pos_set := false
var _imesh: ImmediateMesh
var _mat: ShaderMaterial

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;

// VERTEX: the point on the path (world space, the mesh sits at the origin).
// NORMAL: the path's direction there. UV.x: -1 or +1 for the two edges.
// UV.y: half width in metres. COLOR.a: fade.
void vertex() {
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 t = mat3(MODELVIEW_MATRIX) * NORMAL;
	vec3 side = cross(t, p);
	float l = length(side);
	side = l > 1e-6 ? side / l : vec3(1.0, 0.0, 0.0);
	VERTEX = p + side * UV.x * UV.y;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float edge = 1.0 - UV.x * UV.x;   // soft across the width
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * edge;
}
"""

static var _shader: Shader


func _init() -> void:
	name = "Trail"
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 0.1
	_imesh = ImmediateMesh.new()
	mesh = _imesh
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	material_override = _mat
	visible = false
	load_setting()


func _ready() -> void:
	global_transform = Transform3D.IDENTITY


## Read the saved on/off once per run.
static func load_setting() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) == OK:
		enabled = cfg.get_value(SETTINGS_SECTION, SETTINGS_KEY, true)


static func set_enabled(on: bool) -> void:
	enabled = on
	_loaded = true
	var cfg := ConfigFile.new()
	cfg.load(settings_path)   # keep any other saved settings
	cfg.set_value(SETTINGS_SECTION, SETTINGS_KEY, on)
	cfg.save(settings_path)


## Forget the path (after a teleport the caller knows about).
func clear() -> void:
	_points.clear()
	_ages.clear()
	_imesh.clear_surfaces()
	visible = false


func point_count() -> int:
	return _points.size()


func _process(delta: float) -> void:
	var target := get_parent() as Node3D
	if target == null or not enabled or not target.is_visible_in_tree():
		if not _points.is_empty() or visible:
			clear()
		return
	for i in _ages.size():
		_ages[i] += delta
	while not _ages.is_empty() and _ages[0] >= style.lifetime:
		_ages.pop_front()
		_points.pop_front()
	var pos := target.global_position
	if not _points.is_empty():
		var jump := pos.distance_to(_points[-1])
		if jump > maxf(TELEPORT_MIN, TELEPORT_SPEED * delta):
			clear()
		elif jump >= MIN_STEP:
			_add(pos)
	elif _last_pos_set:
		# Starting off from rest: the anchor stays put until the ball has
		# moved a step from it, so a slow roll still starts a trail.
		var step := pos.distance_to(_last_pos)
		if step > TELEPORT_MIN:
			_last_pos = pos          # placed somewhere new
		elif step >= MIN_STEP:
			_add(_last_pos)
			_add(pos)
	if not _last_pos_set or not _points.is_empty():
		_last_pos = pos
	_last_pos_set = true
	_rebuild(pos)


func _add(p: Vector3) -> void:
	_points.append(p)
	_ages.append(0.0)
	if _points.size() > MAX_POINTS:
		_points.pop_front()
		_ages.pop_front()


func _rebuild(head: Vector3) -> void:
	_imesh.clear_surfaces()
	# The head always sits on the ball, even between kept points.
	var pts: Array[Vector3] = _points.duplicate()
	var ages: Array[float] = _ages.duplicate()
	if pts.is_empty():
		visible = false
		return
	if head.distance_to(pts[-1]) > 0.0005:
		pts.append(head)
		ages.append(0.0)
	if pts.size() < 2:
		visible = false
		return
	visible = true
	var n := pts.size()
	_imesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in n:
		var a := pts[maxi(i - 1, 0)]
		var b := pts[mini(i + 1, n - 1)]
		var dir := b - a
		if dir.length_squared() < 1e-10:
			dir = Vector3.FORWARD
		var life := 1.0 - clampf(ages[i] / style.lifetime, 0.0, 1.0)
		# Thins and fades toward the tail, and as points age.
		var along := float(i) / float(n - 1)
		var k := life * along
		var half := style.width * 0.5 * lerpf(style.tail_width, 1.0, k)
		var c := Color(style.color, style.head_alpha * k * k)
		for s in [-1.0, 1.0]:
			_imesh.surface_set_color(c)
			_imesh.surface_set_normal(dir.normalized())
			_imesh.surface_set_uv(Vector2(s, half))
			_imesh.surface_add_vertex(pts[i])
	_imesh.surface_end()
