class_name ForgeSmoke
extends MultiMeshInstance3D
## Slow smoke going up from the far hearths of the Club Forge's cavern: tall
## sheets that turn to the eye (themes/forge_smoke.gdshader), one draw.
## Never near a hole: they are few, and see-through sheets cost on Quest.

const SHADER := preload("res://scripts/themes/forge_smoke.gdshader")

static var _mat: ShaderMaterial


static func make() -> ForgeSmoke:
	var n := ForgeSmoke.new()
	n.name = "ForgeSmoke"
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = SHADER
		_mat.set_shader_parameter("noise", load(MoltenLake.CRUST))
	n.material_override = _mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.center_offset = Vector3(0, 0.5, 0)
	n.multimesh = MultiMesh.new()
	n.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	n.multimesh.mesh = q
	return n


## `plumes`: [[foot: Vector3, how wide, how high], ...].
func lay(plumes: Array) -> void:
	multimesh.instance_count = plumes.size()
	visible = not plumes.is_empty()
	for i in plumes.size():
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(plumes[i][1], plumes[i][2], plumes[i][1])), plumes[i][0]))
