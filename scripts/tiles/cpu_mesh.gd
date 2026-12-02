class_name CpuMesh
extends Mesh
## A mesh that only holds its arrays on the CPU and is never drawn: the
## input HoleBuilder gives the CSG floor union it bakes for collision, and
## the small CSG round each cup. CSGMesh3D reads its mesh with
## surface_get_arrays; on an ArrayMesh that reads the buffers back from the
## GPU, which made the floor union cost 20-45 ms a hole with a window open
## (and crashed on a thread). This one answers from memory.

var _surfaces: Array = []    # surface arrays (Mesh.ARRAY_MAX long)
var _materials: Array = []
var _aabb := AABB()


## A copy of mesh's surfaces: from HoleBuilder's kept arrays when it has
## them (no GPU), else read back.
static func from_mesh(m: Mesh) -> CpuMesh:
	var c := CpuMesh.new()
	for i in m.get_surface_count():
		c.add_surface(HoleBuilder._surface_arrays(m, i), m.surface_get_material(i))
	return c


func add_surface(arrays: Array, mat: Material = null) -> void:
	_surfaces.append(arrays)
	_materials.append(mat)
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for p in v:
		if _aabb.size == Vector3.ZERO and _aabb.position == Vector3.ZERO:
			_aabb = AABB(p, Vector3.ZERO)
		else:
			_aabb = _aabb.expand(p)


func _get_surface_count() -> int:
	return _surfaces.size()


func _surface_get_array_len(index: int) -> int:
	return (_surfaces[index][Mesh.ARRAY_VERTEX] as PackedVector3Array).size()


func _surface_get_array_index_len(index: int) -> int:
	var idx = _surfaces[index][Mesh.ARRAY_INDEX]
	return (idx as PackedInt32Array).size() if idx != null else 0


func _surface_get_arrays(index: int) -> Array:
	return _surfaces[index]


func _surface_get_blend_shape_arrays(_index: int) -> Array[Array]:
	return []


func _surface_get_lods(_index: int) -> Dictionary:
	return {}


func _surface_get_format(index: int) -> int:
	var a: Array = _surfaces[index]
	var f := Mesh.ARRAY_FORMAT_VERTEX
	if a[Mesh.ARRAY_NORMAL] != null:
		f |= Mesh.ARRAY_FORMAT_NORMAL
	if a[Mesh.ARRAY_TEX_UV] != null:
		f |= Mesh.ARRAY_FORMAT_TEX_UV
	if a[Mesh.ARRAY_INDEX] != null:
		f |= Mesh.ARRAY_FORMAT_INDEX
	return f


func _surface_get_primitive_type(_index: int) -> int:
	return Mesh.PRIMITIVE_TRIANGLES


func _surface_set_material(index: int, material: Material) -> void:
	_materials[index] = material


func _surface_get_material(index: int) -> Material:
	return _materials[index]


func _get_blend_shape_count() -> int:
	return 0


func _get_blend_shape_name(_index: int) -> StringName:
	return &""


func _set_blend_shape_name(_index: int, _name: StringName) -> void:
	pass


func _get_aabb() -> AABB:
	return _aabb
