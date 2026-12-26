class_name GhostAvatar
extends Node3D
## A player's body as others see it: one of the four bedsheet ghosts
## (GhostLook), no arms or hands; the club stays its own object and floats
## beside it. Casey, 2026-12-18.
##
## - Other golfers' ghosts follow the pose their machine streams (CombatPlay,
##   NetSession.avatar_pose). The local player's own ghost (main.gd, desktop
##   only) follows the player's avatar_pose() and hides in first person, so
##   it never stands between the eye and the ball; VR never shows its own.
## - Looks only: no physics bodies, no collision layers, so balls, clubs,
##   walkers and camera rays never touch it.
## - Any camera within NEAR_HIDE of the ghost's body hides it (a sheet seen
##   from inside would fill the view; opaque, so it can't fade).
## - Cloth sway is all in ghost_cloth.gdshader; this script only feeds it a
##   smoothed velocity and turn rate through a damped spring.
## - Player colour: a thin ring on the ground under the hem (no light).
## - Cost per ghost: body (about 1000 triangles) + eyes (84) + ring (64), three
##   draw calls (plus the body and eyes in the shadow pass); a hat adds one
##   per material.

const SHADER := preload("res://scripts/player/ghost_cloth.gdshader")

## Hem radius per body (tools/blender/ghosts.py BODIES), for the ring and the
## near-camera check.
const HEM := {"shroud": 0.40, "wanderer": 0.31, "little_one": 0.42, "drifter": 0.34}
## The head dome (radius 0.11) and shoulders stay rigid: from this far below
## the top of the head down, the cloth sways.
const RIGID_BELOW_TOP := 0.24
## Idle ripple at the hem (m), and the Drifter's billow (m). GUESSes.
const RIPPLE := 0.012
const DRIFTER_BILLOW := 0.025
const DRIFTER_RIPPLE := 0.02
## Hem lag: metres of hem offset per m/s, its cap, and the spring that swings
## it there (stiffness 1/s^2 and damping ratio; under 1 overshoots). GUESSes.
const LAG := 0.08
const MAX_SWAY := 0.22
const SPRING := 60.0
const DAMPING := 0.35
## Turn lag: radians of hem twist per rad/s of turning, and its cap.
const TWIST_LAG := 0.08
const MAX_TWIST := 0.5
## Following a streamed pose: smoothing rate (1/s; poses arrive 30 a second).
const FOLLOW_RATE := 15.0
## A pose further than this from the last one is a jump (warp, new hole):
## no smoothing and no sway.
const SNAP_DISTANCE := 3.0
## Never glides faster than this (a desktop ghost floating over to where the
## ball stopped). GUESS.
const MAX_GLIDE := 8.0   # over desktop Shift-walking (7 m/s)
## Hide when a camera comes within this of the ghost's middle (m).
const NEAR_HIDE := 0.6
const NEAR_SHOW := 0.7
## While we may putt, other golfers' ghosts turn this see-through (0 solid,
## 1 gone) so their big sheets never hide the line (Casey, 2026-12-20).
## GUESS: "very translucent, see right through them".
const SEE_THROUGH := 0.82
## Fade speed (transparency per second).
const FADE_RATE := 4.0
## Ring under the hem: gap from the hem and width (m).
const RING_GAP := 0.03
const RING_WIDTH := 0.04

var look := {}
var color := Color.WHITE
## See-through while the local golfer may putt (CombatPlay sets it); the
## amount fades toward SEE_THROUGH or 0.
var see_through := false
var transparency := 0.0
## The owner's say (a remote golfer who is gone or holed may hide it).
var shown := true:
	set(v):
		shown = v
		_refresh_visible()
## A local player to follow (has avatar_pose()); null for a remote ghost.
var follow: Node
## The camera is too close: hidden for now.
var near_hidden := false
## Hide when a camera is nearer than this as well (our own ghost on desktop:
## only the far third-person views show it, never the aim view).
var min_camera_distance := 0.0

var model: Node3D
var body: MeshInstance3D
var ring: MeshInstance3D
var hat: Node3D
var cloth: ShaderMaterial
var _target := Vector3.ZERO
var _target_yaw := 0.0
var _has_target := false
var _last_pos := Vector3.ZERO
var _last_yaw := 0.0
var _vel := Vector3.ZERO
var _yaw_rate := 0.0
var _sway := Vector2.ZERO
var _sway_v := Vector2.ZERO
var _twist := 0.0
var _twist_v := 0.0


static func make(look_d: Dictionary, player_color: Color) -> GhostAvatar:
	var g := GhostAvatar.new()
	g.name = "GhostAvatar"
	g.color = player_color
	g.set_look(look_d)
	return g


## Show look `d` ({body, cloth, hat}); rebuilds only what changed.
func set_look(d: Dictionary) -> void:
	var want := GhostLook.clean(d)
	if model == null or want.body != look.get("body", ""):
		_build_body(want.body)
		look = {}
	if want.cloth != look.get("cloth", ""):
		cloth.set_shader_parameter("cloth_tex", load(GhostLook.cloth_path(want.cloth)))
	if want.hat != look.get("hat", "") or hat == null and want.hat != "none":
		_build_hat(want.hat)
	look = want


func set_color(c: Color) -> void:
	color = c
	if ring:
		var mat := ring.material_override as StandardMaterial3D
		mat.albedo_color = Color(c, mat.albedo_color.a)   # keeps a see-through ring's alpha


## Where to stand: `pos` on the floor, facing yaw (radians, 0 = facing -Z
## like the cameras; the bodies are modelled facing +Z).
func set_target(pos: Vector3, yaw: float, snap := false) -> void:
	if not _has_target or snap or pos.distance_to(_target) > SNAP_DISTANCE:
		global_position = pos
		rotation = Vector3(0, yaw + PI, 0)
		_last_pos = pos
		_last_yaw = rotation.y
		_vel = Vector3.ZERO
		_yaw_rate = 0.0
		_sway = Vector2.ZERO
		_sway_v = Vector2.ZERO
		_twist = 0.0
		_twist_v = 0.0
	_target = pos
	_target_yaw = yaw + PI
	_has_target = true


func hem_radius() -> float:
	return float(HEM.get(look.get("body", "shroud"), 0.4))


func _build_body(id: String) -> void:
	if model:
		model.queue_free()
		remove_child(model)
	hat = null
	model = (load(GhostLook.body_path(id)) as PackedScene).instantiate() as Node3D
	model.name = "Body"
	add_child(model)
	body = model.get_node("body") as MeshInstance3D
	var top := body.mesh.get_aabb().end.y
	cloth = ShaderMaterial.new()
	cloth.shader = SHADER
	cloth.set_shader_parameter("rigid_y", top - RIGID_BELOW_TOP)
	cloth.set_shader_parameter("hem_y", body.mesh.get_aabb().position.y)
	cloth.set_shader_parameter("ripple", DRIFTER_RIPPLE if id == "drifter" else RIPPLE)
	cloth.set_shader_parameter("billow", DRIFTER_BILLOW if id == "drifter" else 0.0)
	cloth.set_shader_parameter("phase", randf() * 100.0)
	body.material_override = cloth
	var eyes := body.get_node_or_null("eyes") as MeshInstance3D
	if eyes:
		eyes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ring == null:
		ring = MeshInstance3D.new()
		ring.name = "Ring"
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.albedo_color = color
		ring.material_override = mat
		ring.position.y = 0.012
		add_child(ring)
	# Round the widest fold, so the ring shows past the hem.
	var box := body.mesh.get_aabb()
	var r := maxf(maxf(-box.position.x, box.end.x), maxf(-box.position.z, box.end.z)) * 0.92 + RING_GAP
	ring.mesh = ring_mesh(r, r + RING_WIDTH)
	_refresh_visible()
	_apply_transparency(transparency)


func _build_hat(id: String) -> void:
	if hat:
		hat.queue_free()
		hat = null
	var path := GhostLook.hat_path(id)
	if path == "" or body == null:
		return
	var anchor := body.get_node_or_null("hat_anchor") as Node3D
	hat = (load(path) as PackedScene).instantiate() as Node3D
	hat.name = "Hat"
	for m: MeshInstance3D in hat.find_children("*", "MeshInstance3D", true, false):
		GhostLook.show_colours(m.mesh)
	if hat is MeshInstance3D:
		GhostLook.show_colours((hat as MeshInstance3D).mesh)
	(anchor if anchor else body).add_child(hat)
	_apply_transparency(transparency)


## A flat ring (annulus) mesh on the XZ plane, facing up.
static func ring_mesh(inner: float, outer: float, segments := 32) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var i0 := Vector3(cos(a0) * inner, 0, sin(a0) * inner)
		var o0 := Vector3(cos(a0) * outer, 0, sin(a0) * outer)
		var i1 := Vector3(cos(a1) * inner, 0, sin(a1) * inner)
		var o1 := Vector3(cos(a1) * outer, 0, sin(a1) * outer)
		for v in [i0, i1, o0, o0, i1, o1]:
			st.add_vertex(v)
	return st.commit()


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	if follow != null and is_instance_valid(follow) and follow.has_method("avatar_pose"):
		var p: Dictionary = follow.avatar_pose()
		set_target(p.pos, p.yaw, p.get("snap", false))
		shown = not p.get("first_person", false)
	if _has_target:
		var k := 1.0 - exp(-FOLLOW_RATE * delta)
		var to := global_position.lerp(_target, k)
		global_position = global_position.move_toward(to, MAX_GLIDE * delta) if MAX_GLIDE * delta < global_position.distance_to(to) else to
		rotation.y = lerp_angle(rotation.y, _target_yaw, k)
	_step_sway(delta)
	_check_near()
	var want := SEE_THROUGH if see_through else 0.0
	if transparency != want:
		_apply_transparency(move_toward(transparency, want, FADE_RATE * delta))


## Every mesh of the ghost (sheet, eyes, ring, hat) see-through by `t`. A
## see-through ghost casts no shadow: a solid shadow under a sheet you can
## see through would still hide the green.
func _apply_transparency(t: float) -> void:
	transparency = t
	SeeThrough.apply(self, t)
	for m in find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi == body or (hat and hat.is_ancestor_of(mi)):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if t > 0.0 \
					else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## The damped spring that drives the hem from the smoothed motion.
func _step_sway(delta: float) -> void:
	var pos := global_position
	var v := (pos - _last_pos) / delta
	var turn := wrapf(rotation.y - _last_yaw, -PI, PI) / delta
	_last_pos = pos
	_last_yaw = rotation.y
	var k := 1.0 - exp(-12.0 * delta)
	_vel = _vel.lerp(v, k)
	_yaw_rate = lerpf(_yaw_rate, turn, k)
	var local := global_basis.inverse() * _vel
	var want := (-Vector2(local.x, local.z) * LAG).limit_length(MAX_SWAY)
	var want_twist := clampf(-_yaw_rate * TWIST_LAG, -MAX_TWIST, MAX_TWIST)
	var damp := 2.0 * DAMPING * sqrt(SPRING)
	# Small fixed steps keep the spring steady at low frame rates.
	var steps := ceili(delta / 0.01)
	var h := delta / steps
	for i in steps:
		_sway_v += ((want - _sway) * SPRING - _sway_v * damp) * h
		_sway += _sway_v * h
		_twist_v += ((want_twist - _twist) * SPRING - _twist_v * damp) * h
		_twist += _twist_v * h
	_sway = _sway.limit_length(MAX_SWAY * 1.5)
	_twist = clampf(_twist, -MAX_TWIST * 1.5, MAX_TWIST * 1.5)
	cloth.set_shader_parameter("sway", _sway)
	cloth.set_shader_parameter("twist", _twist)


## Current hem offset and twist (tests and shot tools).
func sway_state() -> Dictionary:
	return {"sway": _sway, "twist": _twist}


func _check_near() -> void:
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam == null:
		return
	var d := camera_distance(cam.global_position)
	var limit := maxf(maxf(NEAR_HIDE, hem_radius() + 0.25), min_camera_distance)
	var hide := d < limit if not near_hidden else d < limit + (NEAR_SHOW - NEAR_HIDE)
	if hide != near_hidden:
		near_hidden = hide
		_refresh_visible()


## Distance from `p` to the ghost's upright middle line (hem to head top).
func camera_distance(p: Vector3) -> float:
	var top := body.mesh.get_aabb().end.y if body else 1.3
	var base := global_position
	var y := clampf(p.y, base.y, base.y + top)
	return p.distance_to(Vector3(base.x, y, base.z))


func _refresh_visible() -> void:
	if model:
		model.visible = shown and not near_hidden
	if ring:
		ring.visible = shown and not near_hidden
