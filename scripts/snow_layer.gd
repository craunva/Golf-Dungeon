class_name SnowLayer
extends MeshInstance3D
## Draws a hole's fresh snow (SnowField): one thin sheet LIFT above the felt,
## following tile floors and small floor alike, cut to the snow's mask by its
## shader (res://scripts/themes/snow.gdshader). The mask is a small texture
## sent again only when a ball has ploughed more of it, at most REFRESH_HZ
## times a second. One draw call; no collision (snow only adds drag, in
## GolfBall).

const SHADER := preload("res://scripts/themes/snow.gdshader")
## The sheet sits this far above the floor (m): over the felt overlays (2 mm),
## and low enough that a ball looks nestled in it.
const LIFT := 0.006
const REFRESH_HZ := 30.0

var field: SnowField
var _texture: ImageTexture
var _shown_rev := -1
var _wait := 0.0


## The sheet for `field` over the hole's floors, or null if no floor lies
## under any of the snow.
static func make(snow: SnowField, data: HoleData, layout: HoleLayout, sculpt_layers: Array[Sculpt], felt: Color) -> SnowLayer:
	var area := snow.bounds()
	var verts := PackedVector3Array()
	var add := func(q: Array) -> void:
		# q: nw, ne, se, sw (Vector3). Front faces wind clockwise seen from above.
		for k in [0, 1, 2, 0, 2, 3]:
			verts.append(q[k] + Vector3(0, LIFT, 0))
	var half := TileCatalog.CELL / 2
	for tile in data.tiles:
		var def := TileCatalog.get_def(tile.t)
		if def.is_empty():
			continue
		for c in def.cells:
			var wc := HoleLayout.world_cell(tile, c)
			var mid := Vector2(wc.x, wc.z) * TileCatalog.CELL
			if not area.intersects(Rect2(mid - Vector2(half, half), Vector2(half, half) * 2.0)):
				continue
			# The floor's own grid on shaped tiles, so the sheet hugs it.
			var n: int = maxi(1, int(def.get("mesh", 1)))
			var step := TileCatalog.CELL / n
			for iz in n:
				for ix in n:
					var o := mid + Vector2(-half + ix * step, -half + iz * step)
					if n > 1 and (not area.intersects(Rect2(o, Vector2(step, step))) or is_nan(HoleLayout.floor_height(tile, o + Vector2(step, step) / 2.0))):
						continue
					var q := []
					for p in [o, o + Vector2(step, 0), o + Vector2(step, step), o + Vector2(0, step)]:
						var h := HoleLayout.floor_height(tile, p)
						if is_nan(h):
							break
						q.append(Vector3(p.x, h, p.y))
					if q.size() == 4:
						add.call(q)
	for sc in sculpt_layers:
		for c in sc.index:
			var cs := Sculpt.corners(c)
			if not area.intersects(Rect2(cs[0], Vector2(Sculpt.Q, Sculpt.Q))):
				continue
			if sc.is_clipped(c):
				# Cut by a round floor edge: only the part of the square that is floor.
				for poly: PackedVector2Array in sc.clip_of(c):
					var tri := Sculpt._triangulate(poly)
					for i in range(0, tri.size(), 3):
						var a2 := poly[tri[i]]
						var b2 := poly[tri[i + 1]]
						var c2 := poly[tri[i + 2]]
						if (b2 - a2).cross(c2 - a2) < 0.0:
							var swap := b2
							b2 = c2
							c2 = swap
						for p2 in [a2, b2, c2]:
							verts.append(Vector3(p2.x, sc.bilinear(c, p2) + LIFT, p2.y))
				continue
			var hs := sc.heights(c)
			var q := []
			for k in 4:
				q.append(Vector3(cs[k].x, float(hs[k]), cs[k].y))
			var cut := sc.cut_corner(c)
			if cut < 0:
				add.call(q)
			else:
				# A half square: the three corners that are left.
				var tri := [q[(cut + 1) % 4], q[(cut + 2) % 4], q[(cut + 3) % 4]]
				for p in tri:
					verts.append(p + Vector3(0, LIFT, 0))
	if verts.is_empty():
		return null
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	uvs.resize(verts.size())
	normals.resize(verts.size())
	for i in verts.size():
		uvs[i] = (Vector2(verts[i].x, verts[i].z) - area.position) / area.size
		normals[i] = Vector3.UP
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var layer := SnowLayer.new()
	layer.name = "Snow"
	layer.field = snow
	layer.mesh = mesh
	layer._texture = ImageTexture.create_from_image(snow.image())
	layer._shown_rev = snow.rev
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("mask", layer._texture)
	mat.set_shader_parameter("texel", Vector2.ONE / Vector2(snow.size))
	mat.set_shader_parameter("felt_color", felt)
	layer.material_override = mat
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.set_meta("no_merge", true)
	return layer


func _process(delta: float) -> void:
	_wait -= delta
	if field == null or field.rev == _shown_rev or _wait > 0.0:
		return
	_wait = 1.0 / REFRESH_HZ
	_shown_rev = field.rev
	_texture.update(field.image())
