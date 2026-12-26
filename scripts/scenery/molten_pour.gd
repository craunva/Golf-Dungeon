class_name MoltenPour
extends MultiMeshInstance3D
## Thin streams of molten metal falling from the Club Forge's ladles into the
## lake (chapter 5), each with a dull pool of light where it lands. Looks
## only, one draw for all of them (themes/molten_pour.gdshader).

const SHADER := preload("res://scripts/themes/molten_pour.gdshader")
const SIDES := 6
const POOL := 1.7       # the light on the lake reaches this far (m)

static var _mat: ShaderMaterial
static var _mesh: ArrayMesh


## `pours`: [[where it leaves the ladle: Vector3, the lake's height, its
## half-width], ...].
static func make(pours: Array) -> MoltenPour:
	var n := MoltenPour.new()
	n.name = "MoltenPour"
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = SHADER
		_mat.set_shader_parameter("crust", load(MoltenLake.CRUST))
	if _mesh == null:
		_mesh = _shape()
	n.material_override = _mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.multimesh = MultiMesh.new()
	n.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	n.multimesh.mesh = _mesh
	n.lay(pours)
	return n


func lay(pours: Array) -> void:
	multimesh.instance_count = pours.size()
	visible = not pours.is_empty()
	for i in pours.size():
		var top: Vector3 = pours[i][0]
		var foot := float(pours[i][1])
		var r := float(pours[i][2])
		# (The stream's half-width goes to the shader as the x scale: the pool
		# keeps its own size.)
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(r, maxf(top.y - foot, 0.1), r)), Vector3(top.x, foot, top.z)))


## A tube one high and one in radius (UV2.x 0), and the pool's disc at its
## foot (UV2.x 1, UV.x how far out).
static func _shape() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var put := func(p: Vector3, uv: Vector2, kind: float) -> void:
		st.set_normal(Vector3(p.x, 0, p.z).normalized() if kind < 0.5 else Vector3.UP)
		st.set_uv(uv)
		st.set_uv2(Vector2(kind, 0))
		st.add_vertex(p)
	for i in SIDES:
		var a := Vector3(cos(TAU * i / SIDES), 0, sin(TAU * i / SIDES))
		var b := Vector3(cos(TAU * (i + 1) / SIDES), 0, sin(TAU * (i + 1) / SIDES))
		for q: Array in [[a, 0.0], [a, 1.0], [b, 1.0], [a, 0.0], [b, 1.0], [b, 0.0]]:
			put.call((q[0] as Vector3) + Vector3.UP * float(q[1]), Vector2(0, q[1]), 0.0)
	for i in SIDES * 2:
		var a := Vector3(cos(PI * i / SIDES), 0, sin(PI * i / SIDES))
		var b := Vector3(cos(PI * (i + 1) / SIDES), 0, sin(PI * (i + 1) / SIDES))
		put.call(Vector3.ZERO, Vector2.ZERO, 1.0)
		put.call(a, Vector2(1, 0), 1.0)
		put.call(b, Vector2(1, 0), 1.0)
	return st.commit()
