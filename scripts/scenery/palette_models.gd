class_name PaletteModels
extends RefCounted
## Props modelled in Blender (tools/blender/) for the palette low-poly look,
## exported as glTF into res://assets/blender/<name>.glb. The export script
## writes the same data PaletteMesher.face makes: UV = the centre of a swatch
## cell (colour key, tone) in palette.png, UV2 = painted-atlas coordinates, so
## a later painted look stays a material swap, vertex colour = baked ambient
## occlusion (alpha 0 on emissive faces, which get no shading). PaletteMesher.model() copies a model's triangles into its own
## surface, so a Blender prop costs no extra draw call.
##
## Meshes are read once and kept as plain arrays behind a mutex, so mound
## builds on a thread can use them.

const DIR := "res://assets/blender/"

static var _cache := {}
static var _lock := Mutex.new()


## {pos, nrm, uv, uv2, col: Packed arrays, idx: PackedInt32Array, tris} for
## model `name`, or {} when the file is missing.
static func arrays(name: String) -> Dictionary:
	_lock.lock()
	var hit: Variant = _cache.get(name)
	_lock.unlock()
	if hit != null:
		return hit
	var out := _read(name)
	_lock.lock()
	_cache[name] = out
	_lock.unlock()
	return out


static var _mesh_cache := {}

## True when model `name` is there (asks quietly: `arrays` warns).
static func has(name: String) -> bool:
	return ResourceLoader.exists(DIR + name + ".glb")


## Model `name` as a mesh of its own in the palette material (one draw), for
## a hole object that is its own node (a beacon, a wind lane's horn); null
## when the model is missing. Kept: every user shares the one mesh.
static func mesh(name: String) -> ArrayMesh:
	_lock.lock()
	var hit: Variant = _mesh_cache.get(name)
	_lock.unlock()
	if hit != null:
		return hit
	if not has(name):
		return null
	var pm := PaletteMesher.new(1)
	if not pm.model(Transform3D.IDENTITY, name):
		return null
	var built := pm.commit()
	var out := PaletteMesher.make_mesh(built)
	if out.get_surface_count() == 1:
		# The hole builder merges it into the hole's meshes from this copy
		# (reading a mesh back waits on the GPU).
		out.set_meta(HoleBuilder.ARRAYS_META, [built.main])
	_lock.lock()
	_mesh_cache[name] = out
	_lock.unlock()
	return out


static func _read(name: String) -> Dictionary:
	var path := DIR + name + ".glb"
	if not ResourceLoader.exists(path):
		push_warning("PaletteModels: no model at " + path)
		return {}
	var scene := load(path) as PackedScene
	if scene == null:
		return {}
	var node := scene.instantiate()
	var mi := _first_mesh(node)
	var out := {}
	if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
		var a := mi.mesh.surface_get_arrays(0)
		var xf := mi.transform
		var p := mi.get_parent()
		while p != null and p != node and p is Node3D:
			xf = (p as Node3D).transform * xf
			p = p.get_parent()
		var pos := PackedVector3Array()
		var nrm := PackedVector3Array()
		for v in a[Mesh.ARRAY_VERTEX]:
			pos.append(xf * v)
		for n in a[Mesh.ARRAY_NORMAL]:
			nrm.append((xf.basis * n).normalized())
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.is_empty():
			for i in pos.size():
				idx.append(i)
		var col: PackedColorArray = a[Mesh.ARRAY_COLOR] if a[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		var uv2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2] if a[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
		out = {"pos": pos, "nrm": nrm, "uv": a[Mesh.ARRAY_TEX_UV], "uv2": uv2, "col": col, "idx": idx,
				"tris": idx.size() / 3}
	node.free()
	return out


static func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var m := _first_mesh(c)
		if m != null:
			return m
	return null
