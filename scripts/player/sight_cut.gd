extends RefCounted
## A window through whatever stands between the desktop aim camera and the
## ball (Casey, 2026-12-26: with the ball by a wall, a low camera was caught by
## the wall and pulled in close). DesktopPlayer calls `update` every frame.
##
## A hole's walls are merged into a few big meshes, so hiding or fading a whole
## mesh would take every wall along. Instead the meshes in the way wear a copy
## of their material that leaves out the pixels nearer than the ball, inside a
## round window about the ball's place on the screen, with a dithered edge. The
## copies are worn only while something is in the way (and for the short fade
## after), so a clear view and VR cost nothing. Shadows stay whole.

## The window's size: metres off the line of sight per metre from the camera.
const WINDOW := 0.42
## Share of the window that is the soft edge.
const EDGE := 0.3
const FADE_RATE := 7.0          # opens or closes in 1 / this seconds
## Nothing this close in front of the ball (along the sight line, m) is cut.
const BALL_GAP := 0.03
## The floor the ball lies on stays: only what rises above it is cut (m).
const FLOOR_GAP := 0.012
const LOOK_EVERY := 0.1         # how often the meshes in the way are looked up (s)
const FELT := ["res://scripts/themes/felt_grain.gdshader", "res://scripts/themes/snow.gdshader"]

const CUT_CODE := """
uniform vec3 cut_ball;
uniform float cut_floor_y = 0.0;
uniform float cut_open = 0.0;

// Every name starts with cut_: it goes into shaders with names of their own.
void sight_cut(vec3 view_pos, mat4 view_m, mat4 inv_view_m, vec2 px, bool in_shadow) {
	if (in_shadow || cut_open <= 0.0) {
		return;
	}
	vec3 cut_to_ball = (view_m * vec4(cut_ball, 1.0)).xyz;
	float cut_dist = length(cut_to_ball);
	vec3 cut_dir = cut_to_ball / max(cut_dist, 0.001);
	float cut_along = dot(view_pos, cut_dir);
	if (cut_along > cut_dist - %f || (inv_view_m * vec4(view_pos, 1.0)).y < cut_floor_y) {
		return;
	}
	float cut_off = length(view_pos - cut_dir * cut_along) / max(cut_along, 0.001);
	float cut_r = %f * cut_open;
	float cut_keep = smoothstep(cut_r * %f, cut_r, cut_off);
	float cut_noise = fract(52.9829189 * fract(dot(floor(px), vec2(0.06711056, 0.00583715))));
	if (cut_keep <= cut_noise) {
		discard;
	}
}
""" % [BALL_GAP, WINDOW, 1.0 - EDGE]
const CUT_CALL := "\n\tsight_cut(VERTEX, VIEW_MATRIX, INV_VIEW_MATRIX, FRAGCOORD.xy, IN_SHADOW_PASS);"

static var _shaders := {}   # shader code before the cut -> Shader with it

var open := 0.0             # 0 shut (nothing worn) .. 1 the full window
var _worn := {}             # instance id -> [[surface (-1 = material_override), the material before, the copy]]
var _copies := {}           # Material -> its cut copy (ShaderMaterial)
var _look_t := 0.0


## `on`: may the view be cut now (aiming). `with_floor`: floors in the way too.
func update(camera: Camera3D, ball_pos: Vector3, on: bool, with_floor: bool, delta: float) -> void:
	var blocked := {}
	if on:
		blocked = in_the_way(camera.get_world_3d().direct_space_state, ball_pos, camera.global_position)
	var cut: bool = blocked.get("wall", false) or (with_floor and blocked.get("floor", false))
	open = move_toward(open, 1.0 if cut else 0.0, FADE_RATE * delta)
	if open <= 0.0:
		clear()
		return
	_look_t -= delta
	if cut and (_look_t <= 0.0 or _worn.is_empty()):
		_look_t = LOOK_EVERY
		for n in _between(camera, ball_pos):
			_wear(n, with_floor and blocked.get("floor", false))
	var eased := smoothstep(0.0, 1.0, open)
	for m: ShaderMaterial in _copies.values():
		m.set_shader_parameter("cut_ball", ball_pos)
		m.set_shader_parameter("cut_floor_y", ball_pos.y - GolfBall.RADIUS + FLOOR_GAP)
		m.set_shader_parameter("cut_open", eased)


## Every mesh back in its own material.
func clear() -> void:
	for id in _worn:
		var n := instance_from_id(id) as GeometryInstance3D
		if n == null:
			continue
		for w in _worn[id]:
			# Leave it if someone else changed the material meanwhile.
			if w[0] < 0:
				if n.material_override == w[2]:
					n.material_override = w[1]
			elif (n as MeshInstance3D).get_surface_override_material(w[0]) == w[2]:
				(n as MeshInstance3D).set_surface_override_material(w[0], w[1])
	_worn.clear()
	_copies.clear()
	_look_t = 0.0
	open = 0.0


## What solid things cross the sight line: {"wall": bool, "floor": bool}.
## Three lines, to the ball's foot, its middle and a little above, so a half
## hidden ball counts. The one to the foot skims the green: walls only.
static func in_the_way(space: PhysicsDirectSpaceState3D, ball_pos: Vector3, eye: Vector3) -> Dictionary:
	var found := {"wall": false, "floor": false}
	for lift in [-0.7 * GolfBall.RADIUS, 0.0, 0.08]:
		var q := PhysicsRayQueryParameters3D.create(ball_pos + Vector3.UP * lift, eye, GolfBall.SOLID_MASK)
		var skip: Array[RID] = []
		for i in 8:
			q.exclude = skip
			var hit := space.intersect_ray(q)
			if hit.is_empty():
				break
			skip.append(hit.rid)
			if hit.collider is GolfBall:
				continue
			var is_floor: bool = hit.collider is CollisionObject3D and (hit.collider as CollisionObject3D).collision_layer & HoleBuilder.FLOOR_LAYER != 0
			if not is_floor:
				found.wall = true
			elif lift >= 0.0:
				found.floor = true
	return found


## Drawn things round the sight line, but not the ball, the club or our own hands.
func _between(camera: Camera3D, ball_pos: Vector3) -> Array[GeometryInstance3D]:
	var eye := camera.global_position
	var box := AABB(eye, Vector3.ZERO).expand(ball_pos).grow(eye.distance_to(ball_pos) * WINDOW)
	var found: Array[GeometryInstance3D] = []
	var nodes: Array = []
	if DisplayServer.get_name() == "headless":   # the tests: no renderer to ask
		for n in camera.get_tree().root.find_children("*", "MeshInstance3D", true, false):
			if n.is_visible_in_tree() and (n.global_transform * n.get_aabb()).intersects(box):
				nodes.append(n)
	else:
		for id in RenderingServer.instances_cull_aabb(box, camera.get_world_3d().scenario):
			nodes.append(instance_from_id(id))
	for n in nodes:
		if (n is MeshInstance3D or n is MultiMeshInstance3D) and not _is_golfers(n):
			found.append(n)
	return found


static func _is_golfers(n: Node) -> bool:
	while n:
		if n is GolfBall or n is GhostAvatar or n.has_method("club_node"):
			return true
		n = n.get_parent()
	return false


func _wear(n: GeometryInstance3D, with_felt: bool) -> void:
	var worn: Array = _worn.get(n.get_instance_id(), [])
	var mesh: Mesh = n.mesh if n is MeshInstance3D else (n.multimesh.mesh if n.multimesh else null)
	if mesh == null:
		return
	if n.material_override or n is MultiMeshInstance3D:
		var mat := n.material_override
		if mat == null and mesh.get_surface_count() == 1:
			mat = mesh.surface_get_material(0)
		var copy := _cut_copy(mat, with_felt)
		if copy:
			worn.append([-1, n.material_override, copy])
			n.material_override = copy
	else:
		for i in mesh.get_surface_count():
			var copy := _cut_copy((n as MeshInstance3D).get_active_material(i), with_felt)
			if copy:
				worn.append([i, n.get_surface_override_material(i), copy])
				n.set_surface_override_material(i, copy)
	if not worn.is_empty():
		_worn[n.get_instance_id()] = worn


## The cut copy to wear for `mat`, or null to leave it (none, already a copy,
## or felt while no floor is in the way: a green rising to the camera stays).
func _cut_copy(mat: Material, with_felt: bool) -> ShaderMaterial:
	if mat == null or mat.has_meta("sight_cut"):
		return null
	if not with_felt and mat is ShaderMaterial and (mat as ShaderMaterial).shader and FELT.has((mat as ShaderMaterial).shader.resource_path):
		return null
	if not _copies.has(mat):
		var copy := cut_material(mat)
		if copy == null:
			return null
		_copies[mat] = copy
	return _copies[mat]


## A copy of a material that can be cut; null when it can't be copied.
static func cut_material(mat: Material) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	if mat is ShaderMaterial and (mat as ShaderMaterial).shader:
		var src := mat as ShaderMaterial
		var code := src.shader.code
		if not code.contains("shader_type spatial") or not code.contains("void fragment() {"):
			return null
		out.shader = _shader(code)
		for u in src.shader.get_shader_uniform_list():
			var v: Variant = src.get_shader_parameter(u.name)
			if v != null:
				out.set_shader_parameter(u.name, v)
	elif mat is BaseMaterial3D:
		var m := mat as BaseMaterial3D
		out.shader = _shader(_base_code(m))
		out.set_shader_parameter("albedo", m.albedo_color)
		out.set_shader_parameter("tex", m.albedo_texture)
		out.set_shader_parameter("normal_tex", m.normal_texture)
		out.set_shader_parameter("normal_scale", m.normal_scale)
		out.set_shader_parameter("roughness", m.roughness)
		out.set_shader_parameter("metallic", m.metallic)
		out.set_shader_parameter("specular", m.metallic_specular)
		out.set_shader_parameter("emission", m.emission)
		out.set_shader_parameter("emission_energy", m.emission_energy_multiplier)
		out.set_shader_parameter("emission_tex", m.emission_texture)
		out.set_shader_parameter("uv_scale", m.uv1_scale)
		out.set_shader_parameter("uv_offset", m.uv1_offset)
		out.set_shader_parameter("sharpness", m.uv1_triplanar_sharpness)
		out.set_shader_parameter("scissor", m.alpha_scissor_threshold)
	else:
		return null
	out.render_priority = mat.render_priority
	out.set_meta("sight_cut", true)
	return out


static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var s := Shader.new()
		var at := code.find("void fragment() {")
		s.code = code.substr(0, at) + CUT_CODE + "\nvoid fragment() {" + CUT_CALL + code.substr(at + "void fragment() {".length())
		_shaders[code] = s
	return _shaders[code]


## What a StandardMaterial3D draws, for the features the game's walls and props
## use (the engine gives no access to the shader it writes itself).
static func _base_code(m: BaseMaterial3D) -> String:
	var modes: Array[String] = [["cull_back", "cull_front", "cull_disabled"][m.cull_mode]]
	if m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		modes.append("unshaded")
	var filter: String = ["filter_nearest", "filter_linear", "filter_nearest_mipmap", "filter_linear_mipmap", "filter_nearest_mipmap_anisotropic", "filter_linear_mipmap_anisotropic"][m.texture_filter]
	var hints := "%s, %s" % [filter, "repeat_enable" if m.texture_repeat else "repeat_disable"]
	var c := "shader_type spatial;\nrender_mode %s;\n" % ", ".join(modes)
	c += "uniform vec4 albedo : source_color;\nuniform float roughness;\nuniform float metallic;\nuniform float specular;\nuniform float normal_scale;\nuniform float scissor;\n"
	c += "uniform vec4 emission : source_color;\nuniform float emission_energy;\nuniform vec3 uv_scale;\nuniform vec3 uv_offset;\nuniform float sharpness;\n"
	c += "uniform sampler2D tex : source_color, hint_default_white, %s;\nuniform sampler2D emission_tex : source_color, hint_default_black, %s;\nuniform sampler2D normal_tex : hint_normal, %s;\n" % [hints, hints, hints]
	c += "varying vec3 tri_pos;\nvarying vec3 tri_w;\n"
	c += "vec4 look(sampler2D t, vec2 uv) {\n"
	if m.uv1_triplanar:
		c += "\treturn texture(t, tri_pos.xy) * tri_w.z + texture(t, tri_pos.xz) * tri_w.y + texture(t, tri_pos.zy * vec2(-1.0, 1.0)) * tri_w.x;\n}\n"
	else:
		c += "\treturn texture(t, uv);\n}\n"
	c += "void vertex() {\n"
	if m.vertex_color_use_as_albedo and m.vertex_color_is_srgb:
		c += "\tCOLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), COLOR.rgb * (1.0 / 12.92), lessThan(COLOR.rgb, vec3(0.04045)));\n"
	c += "\tUV = UV * uv_scale.xy + uv_offset.xy;\n"
	if m.uv1_triplanar:
		c += "\tvec3 n = %s;\n" % ("normalize(MODEL_NORMAL_MATRIX * NORMAL)" if m.uv1_world_triplanar else "NORMAL")
		c += "\ttri_w = pow(abs(n), vec3(sharpness));\n\ttri_w /= dot(tri_w, vec3(1.0));\n"
		c += "\ttri_pos = (%s * uv_scale + uv_offset) * vec3(1.0, -1.0, 1.0);\n" % ("(MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz" if m.uv1_world_triplanar else "VERTEX")
	c += "}\nvoid fragment() {\n\tvec4 c = albedo * look(tex, UV);\n"
	if m.vertex_color_use_as_albedo:
		c += "\tc *= COLOR;\n"
	c += "\tALBEDO = c.rgb;\n\tROUGHNESS = roughness;\n\tMETALLIC = metallic;\n\tSPECULAR = specular;\n"
	if m.normal_enabled and not m.uv1_triplanar:
		c += "\tNORMAL_MAP = texture(normal_tex, UV).rgb;\n\tNORMAL_MAP_DEPTH = normal_scale;\n"
	if m.emission_enabled:
		c += "\tEMISSION = (emission.rgb %s look(emission_tex, UV).rgb) * emission_energy;\n" % ("+" if m.emission_operator == BaseMaterial3D.EMISSION_OP_ADD else "*")
	match m.transparency:
		BaseMaterial3D.TRANSPARENCY_DISABLED:
			pass
		BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
			c += "\tALPHA = c.a;\n\tALPHA_SCISSOR_THRESHOLD = scissor;\n"
		_:
			c += "\tALPHA = c.a;\n"
	return c + "}\n"
