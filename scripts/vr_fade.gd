class_name VRFade
extends Node
## VR only: fade to black over a scene change (the next hole of a run, a
## co-op match starting, the hole menu and back) and back in once the new
## scene runs smoothly, so the load hitch (40-80 ms on desktop, several times
## that on a Quest) is never seen as a frozen or juddering frame (Casey,
## 2026-12-02). On desktop the change happens at once, as before.
##
## Lives at /root/VRFade beside the scenes, so it survives the change. The
## black is a full-screen quad drawn in clip space (like the comfort
## vignette) on whatever camera is current; the old scene's camera takes it
## along when it goes, so a new one is put on the new camera.
##
##   VRFade.change(get_tree(), func(): get_tree().change_scene_to_file(path))

const NODE_NAME := "VRFade"
## Seconds to fade out before the change and to fade back in.
const OUT_TIME := 0.25
const IN_TIME := 0.35
## Fade in once this many frames in a row took under SETTLE_MS (the new
## hole has built its zones and settled), or after MAX_BLACK seconds anyway.
const SETTLE_FRAMES := 4
const SETTLE_MS := 30.0
const MAX_BLACK := 2.0

## Tests: behave as if a headset were on.
static var force_vr := false

const SHADER := """
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
uniform float alpha = 0.0;
void vertex() {
	// Full-screen quad drawn straight in clip space, once per eye.
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
}
void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = alpha;
}
"""

enum State { IDLE, OUT, BLACK, IN }

var state := State.IDLE
## How black the view is, 0..1.
var alpha := 0.0
## Seconds spent black after the change was made (for tests).
var black_time := 0.0
var _then: Callable
var _from_scene: Node
var _quad: MeshInstance3D
var _mat: ShaderMaterial
var _calm := 0
var _last_us := 0


## Whether hole changes fade: a headset is driving the main viewport.
static func active(tree: SceneTree) -> bool:
	if force_vr:
		return true
	var xr := XRServer.primary_interface
	return tree.root.use_xr and xr != null and xr.is_initialized()


## Run `change` (a scene change) behind a fade in VR, at once on desktop.
static func change(tree: SceneTree, do_change: Callable) -> void:
	if not active(tree):
		do_change.call()
		return
	instance(tree).begin(do_change)


static func instance(tree: SceneTree) -> VRFade:
	var f := tree.root.get_node_or_null(NODE_NAME) as VRFade
	if f == null:
		f = VRFade.new()
		f.name = NODE_NAME
		tree.root.add_child(f)
	return f


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000   # after the scene's own frame work
	_mat = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = SHADER
	_mat.shader = shader
	_mat.render_priority = 127   # over everything, the comfort vignette too


## Start fading out; `do_change` runs once the view is black. A change asked
## for while one is already fading replaces it (the newest wins).
func begin(do_change: Callable) -> void:
	_then = do_change
	_from_scene = get_tree().current_scene
	if state == State.BLACK:
		_run_change()   # already black: go straight on
	else:
		state = State.OUT


func _run_change() -> void:
	state = State.BLACK
	black_time = 0.0
	_calm = 0
	var c := _then
	_then = Callable()
	if c.is_valid():
		c.call()


func _process(_delta: float) -> void:
	# Real time: the hitch frames and HoleBot's sped-up clock must not skip
	# the fade.
	var now := Time.get_ticks_usec()
	var dt := 0.0 if _last_us == 0 else (now - _last_us) / 1e6
	_last_us = now
	match state:
		State.OUT:
			alpha = minf(1.0, alpha + minf(dt, 0.05) / OUT_TIME)
			if alpha >= 1.0:
				_run_change()
		State.BLACK:
			black_time += dt
			var changed := get_tree().current_scene != _from_scene and get_tree().current_scene != null
			_calm = _calm + 1 if dt * 1000.0 < SETTLE_MS else 0
			if (changed and _calm >= SETTLE_FRAMES) or black_time > MAX_BLACK:
				state = State.IN
		State.IN:
			alpha = maxf(0.0, alpha - minf(dt, 0.05) / IN_TIME)
			if alpha <= 0.0:
				state = State.IDLE
	_show()


## Keep the black quad on the current camera, as dark as `alpha`.
func _show() -> void:
	var cam := get_viewport().get_camera_3d()
	if alpha <= 0.0 or cam == null:
		if is_instance_valid(_quad):
			_quad.visible = false
		return
	if not is_instance_valid(_quad) or _quad.get_parent() != cam:
		if is_instance_valid(_quad):
			_quad.queue_free()
		_quad = MeshInstance3D.new()
		_quad.name = "VRFadeQuad"
		var q := QuadMesh.new()
		q.size = Vector2(2, 2)
		_quad.mesh = q
		_quad.material_override = _mat
		_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_quad.extra_cull_margin = 16384.0   # never frustum-culled
		cam.add_child(_quad)
	_quad.visible = true
	_mat.set_shader_parameter("alpha", alpha)
