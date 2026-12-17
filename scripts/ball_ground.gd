class_name BallGround
## What ties a see-through ball to the ground (Casey, 2026-12-17: the Fireball
## seemed to hover an inch over the back-nine greens). Alpha-blended balls
## cast no shadow in Godot, so under the open sky they looked like they
## floated. Looks only, no lights (Quest 2 cost): one flat disc laid on the
## floor under the ball, upright while the ball spins, fading as it rises.
##   glow(): the Fireball's warm pool, as if the fire lit the green (additive).
##   shadow(): a soft dark contact shadow for the glass and water styles. (An
##     opaque shadow-only sphere was tried first: a 2 cm ball leaves only a
##     faint smudge in a 25 m shadow map, so it still looked like hovering.)

const GLOW_RADIUS := 0.11
const GLOW_COLOR := Color(1.0, 0.55, 0.15)
## Shadow disc radius as a share of the ball's, and how dark its middle is.
const SHADOW_SIZE := 1.9
const SHADOW_ALPHA := 0.7
## How far under the ball the floor is looked for; the disc fades out over it.
const REACH := 0.4

static var _shaders := {}


static func glow() -> MeshInstance3D:
	return _disc("GroundGlow", GLOW_RADIUS, true, GLOW_COLOR)


static func shadow(ball_radius: float) -> MeshInstance3D:
	return _disc("GroundShadow", ball_radius * SHADOW_SIZE, false, Color(0, 0, 0, SHADOW_ALPHA))


static func _disc(node_name: String, radius: float, additive: bool, color: Color) -> MeshInstance3D:
	var mi := Disc.new()
	mi.name = node_name
	var q := QuadMesh.new()
	q.size = Vector2(radius * 2.0, radius * 2.0)
	q.orientation = PlaneMesh.FACE_Y
	mi.mesh = q
	var mat := ShaderMaterial.new()
	mat.shader = _shader(additive)
	mat.set_shader_parameter("color", color)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _shader(additive: bool) -> Shader:
	if not _shaders.has(additive):
		var s := Shader.new()
		var body := "ALBEDO = color.rgb * t * t * strength;" if additive else "ALBEDO = color.rgb;\n\tALPHA = color.a * t * strength;"
		s.code = """
shader_type spatial;
render_mode %s, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec4 color : source_color;
uniform float strength = 1.0;
void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float t = clamp(1.0 - d, 0.0, 1.0);
	%s
}
""" % ["blend_add" if additive else "blend_mix", body]
		_shaders[additive] = s
	return _shaders[additive]


## Laid on the floor under its parent (the ball's look) every frame.
class Disc extends MeshInstance3D:
	## 1 on the floor, fading to 0 as the ball rises REACH above it.
	var strength := 1.0

	func _ready() -> void:
		top_level = true
		_follow()

	func _process(_delta: float) -> void:
		_follow()

	## On any solid within REACH below the ball's centre, 3 mm up.
	func _follow() -> void:
		var p := get_parent() as Node3D
		if p == null or not is_inside_tree():
			return
		var from := p.global_position
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * REACH, GolfBall.SOLID_MASK)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			visible = false
			return
		visible = true
		var n: Vector3 = hit.normal
		var x := n.cross(Vector3.FORWARD)
		if x.length_squared() < 1e-6:
			x = Vector3.RIGHT
		x = x.normalized()
		global_transform = Transform3D(Basis(x, n, x.cross(n)), hit.position + n * 0.003)
		var rise := from.distance_to(hit.position) - GolfBall.RADIUS
		strength = clampf(1.0 - rise / (REACH - GolfBall.RADIUS), 0.0, 1.0)
		(material_override as ShaderMaterial).set_shader_parameter("strength", strength)
