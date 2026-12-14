class_name BallFish
extends Node3D
## The "Goldfish" ball style (Casey, 2026-12-14, from a reference picture):
## the water ball (BallWater, a little clearer) with a fancy-tailed goldfish
## swimming inside. Looks only: physics never change.
##
## Casey: the dimples roll as usual, but the fish stays upright and swims the
## way the ball is moving until it stops; once the ball is still it slows and
## very slowly swims in circles.
## This node sits in the ball's look (BallLook.extra) but is top_level, so
## the ball's turn never reaches it: each frame `step()` puts it at the ball's
## centre, upright, and turns it from the ball's own movement (world position
## change, so remote and puppet balls work too). `calm` (0 moving .. 1 still)
## eases between heading along the ball's travel and a slow circle round the
## middle. The tail beats from an integrated phase (instance uniforms on one
## shared material), faster while the ball moves.
## Quest 2 cost: one extra draw, a few hundred triangles, vertex colours.

const LENGTH := 1.1         # nose to tail tip, in ball radii
## Moving faster than this (m/s) counts as moving.
const MOVING := 0.03
## Seconds for the fish to settle into circling once the ball is still.
const CALM_TIME := 2.5
const CENTRE_SHIFT := 0.16  # mesh slid forward so it is centred, in ball radii
const TAIL_ROLL := 0.75    # tail fans rolled this far (rad) from vertical, each side
const CIRCLE_R := 0.15      # circle radius, in ball radii
const CIRCLE_SPEED := 0.35  # rad/s round the circle when calm
const TURN_MOVING := 7.0    # rad/s it can turn to follow the ball
const TURN_CALM := 1.5

static var _mesh: ArrayMesh
static var _mat: ShaderMaterial
static var _glass: ShaderMaterial

var radius := 0.021335
var calm := 1.0
var yaw := 0.0
var orbit := 0.0
var phase := 0.0
var fish: MeshInstance3D
var _last := Vector3.INF
var _offset := Vector3.ZERO

const SHADER := """
shader_type spatial;
render_mode cull_disabled;

instance uniform float swim_phase = 0.0;
instance uniform float wag = 0.06;
uniform float radius = 0.021335;

void vertex() {
	// The back half of the fish sways side to side, more towards the tail.
	float z = VERTEX.z / radius;
	float w = smoothstep(-0.21, 0.44, z);
	VERTEX.x += sin(swim_phase - z * 4.0) * wag * w * w * radius * 2.0;
}

void fragment() {
	// Vertex colours are written in sRGB; light works in linear.
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	ALBEDO = c;
	// Fins are thin and catch the light; the body is glossy scales.
	ROUGHNESS = 0.35;
	SPECULAR = 0.5;
	EMISSION = c * 0.75;
}
"""


## The glass: the water ball's shader, clearer so the fish shows.
static func material() -> ShaderMaterial:
	if _glass == null:
		_glass = BallWater.material().duplicate()
		_glass.set_shader_parameter("clarity", 0.85)
		_glass.set_shader_parameter("rim_white", 0.2)
		# Bluer than the plain water ball (Casey, twice); the fish glows a little
		# more so its orange still reads through it.
		_glass.set_shader_parameter("deep", Color(0.0, 0.32, 0.85))
		_glass.set_shader_parameter("shallow", Color(0.05, 0.6, 1.0))
	return _glass


static func fish_material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new()
		sh.code = SHADER
		_mat = ShaderMaterial.new()
		_mat.shader = sh
	return _mat


static func make_node(r: float) -> BallFish:
	var n := BallFish.new()
	n.name = "Goldfish"
	n.radius = r
	n.top_level = true
	var mi := MeshInstance3D.new()
	mi.name = "Fish"
	mi.mesh = fish_mesh(r)
	mi.material_override = fish_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3.ONE * -r, Vector3.ONE * r * 2)
	mi.set_instance_shader_parameter("radius", r)
	n.add_child(mi)
	n.fish = mi
	return n


func _process(dt: float) -> void:
	var p := get_parent() as Node3D
	if p:
		step(p.global_position, dt)


## One step: the ball's centre is at `pos` after `dt` seconds.
func step(pos: Vector3, dt: float) -> void:
	if dt <= 0.0:
		return
	var v := Vector3.ZERO
	if _last != Vector3.INF:
		v = (pos - _last) / dt
		if v.length() > 15.0:
			v = Vector3.ZERO   # a reset or a teleport
	_last = pos
	var flat := Vector3(v.x, 0, v.z)
	var speed := flat.length()
	var target := yaw
	if speed > MOVING:
		calm = maxf(0.0, calm - dt * 3.0)
		# Godot's forward is -Z: face along the ball's travel.
		target = atan2(-flat.x, -flat.z)
	else:
		calm = minf(1.0, calm + dt / CALM_TIME)
		orbit += dt * CIRCLE_SPEED * calm
		# Head along the circle (anticlockwise seen from above).
		var tangent := Vector3(-sin(orbit), 0, cos(orbit))
		target = lerp_angle(yaw, atan2(-tangent.x, -tangent.z), calm)
	var turn := lerpf(TURN_MOVING, TURN_CALM, calm) * dt
	yaw = move_toward(yaw, yaw + wrapf(target - yaw, -PI, PI), turn)
	# Out to the circle when calm, back to the middle when moving.
	var goal := Vector3(cos(orbit), 0.04 * sin(orbit * 2.0), sin(orbit)) * CIRCLE_R * radius * smoothstep(0.2, 1.0, calm)
	_offset = _offset.lerp(goal, minf(1.0, dt * 2.0))
	global_transform = Transform3D(Basis(Vector3.UP, yaw), pos + _offset)
	# Tail: quick strong beats while chasing the ball, a lazy wave at rest.
	var beat := lerpf(9.0 + minf(speed, 3.0) * 4.0, 2.2, calm)
	phase += dt * beat
	if fish:
		fish.set_instance_shader_parameter("swim_phase", phase)
		fish.set_instance_shader_parameter("wag", lerpf(0.09, 0.05, calm))


## The fish, nose towards -Z, built once per radius with vertex colours.
static func fish_mesh(r: float) -> ArrayMesh:
	if _mesh and is_equal_approx(_mesh.get_meta("radius", 0.0), r):
		return _mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := LENGTH / 0.92 * r
	# Body: an egg, fuller at the head, orange on top fading to gold below.
	var rings := 10
	var segs := 14
	var a := Vector3(0.12, 0.16, 0.27)
	var cz := -0.08
	var body := func(i: int, j: int) -> Array:
		var th := PI * i / rings          # 0 at the nose, PI at the tail
		var ph := TAU * j / segs
		var nz := -cos(th)
		var k := sin(th) * (1.0 - 0.25 * maxf(0.0, nz))   # slimmer towards the tail
		var n := Vector3(cos(ph) * k, sin(ph) * k, nz)
		var p := Vector3(n.x * a.x, n.y * a.y, n.z * a.z + cz)
		var up := clampf(n.y * 0.5 + 0.5, 0, 1)
		var col := Color(1.0, 0.78, 0.45).lerp(Color(1.0, 0.38, 0.04), up)
		if nz < -0.6:
			col = col.lerp(Color(0.95, 0.28, 0.04), 0.5)   # redder head
		return [p * s, n.normalized(), col]
	for i in rings:
		for j in segs:
			var q := [body.call(i, j), body.call(i, j + 1), body.call(i + 1, j + 1), body.call(i + 1, j)]
			for t in [[0, 1, 2], [0, 2, 3]]:
				for k in t:
					st.set_color(q[k][2])
					st.set_normal(q[k][1])
					st.add_vertex(q[k][0])
	var fin := Color(1.0, 0.5, 0.12)
	var fin_tip := Color(1.0, 0.78, 0.55)
	# Tail: a wide double fan, flowing back and down like the picture.
	var root := Vector3(0, 0.0, 0.16)
	# A fancy double tail: two fans splayed left and right (rolled ROLL off the
	# vertical) so it reads from above too (Casey: wider tail from above).
	for sx: float in [-1.0, 1.0]:
		var u := Vector3(sx * sin(TAIL_ROLL), cos(TAIL_ROLL), 0.0)
		var nrm := u.cross(Vector3.BACK).normalized()
		var steps := 6
		for k in steps:
			var a0 := -0.05 + (k - steps * 0.5) / steps * 1.1
			var a1 := -0.05 + (k + 1 - steps * 0.5) / steps * 1.1
			var len0 := 0.48 * (0.8 + 0.2 * sin(k * 1.7 + sx))
			var p0 := root + (u * sin(a0) + Vector3.BACK * cos(a0)) * len0
			var p1 := root + (u * sin(a1) + Vector3.BACK * cos(a1)) * len0
			_tri(st, [root * s, p0 * s, p1 * s], [fin, fin_tip, fin_tip], nrm)
	# Dorsal fin.
	_tri(st, [Vector3(0, 0.14, -0.1) * s, Vector3(0, 0.33, 0.04) * s, Vector3(0, 0.12, 0.14) * s],
		[fin, fin_tip, fin], Vector3.RIGHT)
	# Pectoral and pelvic fins, both sides.
	for sx in [-1.0, 1.0]:
		_tri(st, [Vector3(0.1 * sx, -0.04, -0.16) * s, Vector3(0.26 * sx, -0.12, -0.08) * s,
			Vector3(0.1 * sx, -0.07, -0.06) * s], [fin, fin_tip, fin], Vector3.UP)
		_tri(st, [Vector3(0.05 * sx, -0.13, 0.0) * s, Vector3(0.12 * sx, -0.3, 0.1) * s,
			Vector3(0.04 * sx, -0.12, 0.1) * s], [fin, fin_tip, fin], Vector3.UP)
		# Eye: a small dark diamond with a light glint above it.
		var e := Vector3(0.095 * sx, 0.05, -0.26)
		var dark := Color(0.05, 0.03, 0.02)
		for q in [[Vector3(0, 0.03, 0), Vector3(0, 0, -0.03)], [Vector3(0, 0, -0.03), Vector3(0, -0.03, 0)],
				[Vector3(0, -0.03, 0), Vector3(0, 0, 0.03)], [Vector3(0, 0, 0.03), Vector3(0, 0.03, 0)]]:
			_tri(st, [(e + Vector3(0.012 * sx, 0, 0)) * s, (e + q[0]) * s, (e + q[1]) * s], [dark, dark, dark],
				Vector3(sx, 0, 0))
	# Built tail-heavy (nose 0.42 R ahead, tail fan 0.74 R back): slide it so
	# nose and tail sit evenly about the ball's centre (Casey: tail cramped).
	var arrs := st.commit_to_arrays()
	var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		verts[i].z -= CENTRE_SHIFT * r
	arrs[Mesh.ARRAY_VERTEX] = verts
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs)
	_mesh.set_meta("radius", r)
	return _mesh


static func _tri(st: SurfaceTool, v: Array, c: Array, n: Vector3) -> void:
	for i in 3:
		st.set_color(c[i])
		st.set_normal(n)
		st.add_vertex(v[i])
