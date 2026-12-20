class_name SeeThrough
extends RefCounted
## Makes a model see-through by `t` (0 solid, 1 gone) through its materials.
## GeometryInstance3D.transparency would be simpler but the Mobile renderer
## (PC and Quest builds) ignores it (seen 2026-12-20), so:
## - StandardMaterial3D (material_override or surface materials): the node
##   gets its own copy the first time (glb materials are shared by every
##   copy of a model), then alpha blending and albedo alpha 1 - t; at 0 the
##   copy is opaque again (alpha blending off, so the opaque pass and shadows
##   are back).
## - ShaderMaterial: shader parameter `alpha` = 1 - t, swapped to the
##   shader's see-through variant (`#define SEE_THROUGH`, made once per
##   shader) while t > 0. The shader writes ALPHA only in that variant.
## Label3D and other non-mesh geometry are left alone.

static var _variants := {}   # Shader -> its SEE_THROUGH copy


static func apply(root: Node, t: float) -> void:
	root.set_meta("see_through", t)
	var meshes: Array = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.append(root)
	for m in meshes:
		_mesh(m as MeshInstance3D, t)


static func amount(root: Node) -> float:
	return float(root.get_meta("see_through", 0.0))


static func _mesh(m: MeshInstance3D, t: float) -> void:
	if m.material_override:
		m.material_override = _material(m, m.material_override, t)
		return
	if m.mesh == null:
		return
	for i in m.mesh.get_surface_count():
		var mat := m.get_surface_override_material(i)
		if mat == null:
			mat = m.mesh.surface_get_material(i)
		if mat:
			m.set_surface_override_material(i, _material(m, mat, t))


static func _material(m: MeshInstance3D, mat: Material, t: float) -> Material:
	if mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		var base: Shader = sm.get_meta("solid_shader", sm.shader)
		sm.set_meta("solid_shader", base)
		var want := _variant(base) if t > 0.0 else base
		if sm.shader != want:
			var keep := {}
			for u in sm.shader.get_shader_uniform_list():
				keep[u.name] = sm.get_shader_parameter(u.name)
			sm.shader = want
			for k in keep:
				sm.set_shader_parameter(k, keep[k])
		sm.set_shader_parameter("alpha", 1.0 - t)
		return sm
	if not mat is BaseMaterial3D:
		return mat
	var own := mat as BaseMaterial3D
	if not own.has_meta("see_through_owner") or own.get_meta("see_through_owner") != m.get_instance_id():
		own = own.duplicate() as BaseMaterial3D
		own.set_meta("see_through_owner", m.get_instance_id())
		own.set_meta("solid_alpha", own.albedo_color.a)
		own.set_meta("solid_mode", own.transparency)
	own.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if t > 0.0 else int(own.get_meta("solid_mode"))
	own.albedo_color.a = float(own.get_meta("solid_alpha")) * (1.0 - t)
	return own


static func _variant(base: Shader) -> Shader:
	if not _variants.has(base):
		var s := Shader.new()
		s.code = base.code.replace("shader_type spatial;", "shader_type spatial;\n#define SEE_THROUGH")
		_variants[base] = s
	return _variants[base]
