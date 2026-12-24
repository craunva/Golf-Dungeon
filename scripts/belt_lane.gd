class_name BeltLane
extends MeshInstance3D
## How a conveyor belt (a `belt` object, WindField.belts) looks: one strip of
## iron slats laid on the floor, the slats run by the shader, one draw. The
## ball is carried by GolfBall. The node stands in the hole's own frame.

const SHADER := preload("res://scripts/themes/belt.gdshader")
## How far over the felt the strip lies (m).
const LIFT := 0.004
const STEP := 0.25

var belt := {}
var field: WindField
var _shown_rev := -1


static func make(b: Dictionary, wind: WindField, layout: HoleLayout, theme: HoleTheme, edges: Array = []) -> BeltLane:
	var node := BeltLane.new()
	node.name = "BeltLane"
	node.belt = b
	node.field = wind
	var half: Vector2 = b.half
	var rows := maxi(1, ceili(half.y * 2.0 / STEP))
	var cols := maxi(2, ceili(half.x * 2.0 / 0.5))
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var nrm := PackedVector3Array()
	var idx := PackedInt32Array()
	var last := float(b.y)
	for r in rows + 1:
		for c in cols + 1:
			var at := Vector2(lerpf(-half.x, half.x, float(c) / cols), lerpf(half.y, -half.y, float(r) / rows))
			var p := WindField.from_lane(b, at)
			var y := layout.floor_at(p.move_toward(b.c, 0.004))
			if is_nan(y):
				y = last
			last = y
			pos.append(Vector3(p.x, y + LIFT, p.y))
			uv.append(Vector2(at.x / maxf(half.x, 0.01), half.y - at.y))
	# On a round-edged green the strip is cut where the floor ends.
	var spos := PackedVector3Array()
	var suv := PackedVector2Array()
	var snrm := PackedVector3Array()
	for r in rows + 1:
		for c in cols + 1:
			var side := pos[r * (cols + 1) + mini(c + 1, cols)] - pos[r * (cols + 1) + maxi(c - 1, 0)]
			var fwd := pos[mini(r + 1, rows) * (cols + 1) + c] - pos[maxi(r - 1, 0) * (cols + 1) + c]
			nrm.append(side.cross(fwd).normalized())
			if r < rows and c < cols:
				var i := r * (cols + 1) + c
				if edges.is_empty():
					idx.append_array([i, i + cols + 1, i + 1, i + 1, i + cols + 1, i + cols + 2])
				else:
					_cut(b, half, edges, [pos[i], pos[i + 1], pos[i + cols + 2], pos[i + cols + 1]], spos, suv, snrm)
	if not edges.is_empty():
		if spos.is_empty():
			node.set_process(false)
			return node   # nothing of it lies on the green
		pos = spos
		uv = suv
		nrm = snrm
		idx = PackedInt32Array(range(spos.size()))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	node.mesh = m
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("along", half.y * 2.0)
	mat.set_shader_parameter("half_width", half.x)
	mat.set_shader_parameter("iron", theme.palette.iron)
	mat.set_shader_parameter("worn", (theme.palette.iron as Color).lerp(theme.palette.stone_light, 0.55))
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.set_meta("no_merge", true)
	node._apply()
	return node


## The part of quad `q` inside the round floor edges, as loose triangles.
static func _cut(b: Dictionary, half: Vector2, edges: Array, q: Array, pos: PackedVector3Array, uv: PackedVector2Array, nrm: PackedVector3Array) -> void:
	var flat := PackedVector2Array()
	for p: Vector3 in q:
		flat.append(Vector2(p.x, p.z))
	var plane := Plane(q[0], q[1], q[2])
	if absf(plane.normal.y) < 0.1:
		return
	for edge: PackedVector2Array in edges:
		for piece in Geometry2D.intersect_polygons(flat, edge):
			var tri := Geometry2D.triangulate_polygon(piece)
			for k in range(0, tri.size(), 3):
				var a := piece[tri[k]]
				var bb := piece[tri[k + 1]]
				var c := piece[tri[k + 2]]
				if (bb - a).cross(c - a) < 0.0:   # clockwise from above
					var s := bb
					bb = c
					c = s
				for v: Vector2 in [a, bb, c]:
					var at := WindField.to_lane(b, v)
					pos.append(Vector3(v.x, (plane.d - plane.normal.x * v.x - plane.normal.z * v.y) / plane.normal.y, v.y))
					uv.append(Vector2(at.x / maxf(half.x, 0.01), half.y - at.y))
					nrm.append(plane.normal if plane.normal.y > 0.0 else -plane.normal)


func _process(_delta: float) -> void:
	if field and field.rev != _shown_rev:
		_apply()


## Run the slats the way the belt runs now (a boss may have turned it back).
func _apply() -> void:
	_shown_rev = field.rev if field else 0
	var along := (belt.dir as Vector2).dot(belt.ax)
	(material_override as ShaderMaterial).set_shader_parameter("flow", float(belt.speed) * along)
