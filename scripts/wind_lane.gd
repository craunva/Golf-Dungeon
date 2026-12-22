class_name WindLane
extends Node3D
## How one wind lane (WindField) looks: a pale blue-green sheet on the felt
## with streaks running the way the wind blows, a few gust ribbons drifting
## above it, and a carved horn on a post at the upwind end with a pennant
## streaming downwind. No collision: the push is in GolfBall.
## Two draws a lane that cannot be merged (sheet, gusts); horn, post and
## pennant are plain static meshes in theme materials and merge with the
## hole's. The node stands at the lane's middle on its floor, turned so its
## -Z is the lane's own "along" (the wind as laid).

const SHEET_SHADER := preload("res://scripts/themes/wind.gdshader")
const GUST_SHADER := preload("res://scripts/themes/wind_gust.gdshader")
## The sheet sits this far above the floor (m): over the felt overlays
## (2 mm), under fresh snow (6 mm).
const LIFT := 0.004
const SQUARE := 0.25
## Gust ribbons: one per GUST_AREA m^2 of lane (at least 3, at most MAX_GUSTS).
const GUST_AREA := 0.45
const MAX_GUSTS := 28
const GUST_WIDTH := 0.014
## How far beyond the upwind end the horn's post stands (m), and how high
## the horn is.
const HORN_BACK := 0.32
const HORN_HEIGHT := 0.5
## A weather vane's post (m), how many times a horn's pennant its own is, and
## how far that hangs down in a calm (degrees).
const VANE_HEIGHT := 1.7
const VANE_PENNANT := 2.5
const VANE_DROOP := 75.0
const SHEET_COLOR := Color(0.62, 0.86, 0.88)
const GUST_COLOR := Color(0.9, 0.96, 0.97)
const PENNANT_COLOR := Color("#B32A2A")

var lane := {}
var field: WindField
var _shown_rev := -1
var _sheet: MeshInstance3D
var _gusts: MeshInstance3D
## A weather vane's pennant (its pivot at the post's top), or null.
var _vane: Node3D
## Are the gust ribbons made for a wind across the lane (see _apply)?
var _gusts_across := false


static func make(l: Dictionary, wind: WindField, layout: HoleLayout, theme: HoleTheme) -> WindLane:
	var node := WindLane.new()
	node.name = "WindLane"
	node.lane = l
	node.field = wind
	var c: Vector2 = l.c
	node.transform = Transform3D(Basis(Vector3.UP, float(l.rot)), Vector3(c.x, float(l.y), c.y))
	node._sheet = _make_sheet(l, layout)
	if node._sheet:
		node.add_child(node._sheet)
	node._gusts = _make_gusts(l)
	node.add_child(node._gusts)
	if l.has("vane"):
		var post := _make_vane(l, layout, theme)
		node._vane = post.get_node("Pennant")
		node.add_child(post)
	elif l.get("horn", true):
		node.add_child(_make_horn(l, layout, theme))
	node._apply()
	return node


func _process(_delta: float) -> void:
	if field and field.rev != _shown_rev:
		_apply()


## Point the streaks and gusts the way the wind blows now, at its strength.
func _apply() -> void:
	_shown_rev = field.rev if field else 0
	var ax: Vector2 = lane.ax
	var dir: Vector2 = lane.dir
	# The wind in the lane's own frame: (0, -1) as laid.
	var flow := Vector2(dir.dot(Vector2(-ax.y, ax.x)), dir.dot(ax) * -1.0)
	var k := clampf(float(lane.accel) / BallPhysics.WIND_ACCEL, 0.25, 2.5)
	# A lane stilled (a boss calming the wind) shows nothing.
	var blowing := float(lane.accel) > 0.01
	if _sheet:
		_sheet.visible = blowing
	if _gusts:
		_gusts.visible = blowing
	if _sheet:
		var sm := _sheet.material_override as ShaderMaterial
		sm.set_shader_parameter("flow", flow)
		sm.set_shader_parameter("strength", k)
	if _gusts:
		# A wind turned across the lane: ribbons made for the lane's other
		# measure, so they stay inside it.
		var across := absf(flow.x) > absf(flow.y)
		if across != _gusts_across:
			_gusts_across = across
			var shaped := lane.duplicate()
			var half: Vector2 = lane.half
			shaped.half = Vector2(half.y, half.x) if across else half
			_gusts.free()
			_gusts = _make_gusts(shaped)
			add_child(_gusts)
			_gusts.visible = blowing
		_gusts.rotation.y = atan2(-flow.x, -flow.y)
	if _vane:
		# The pennant streams downwind, and hangs when the lane is still.
		_vane.rotation = Vector3(0.0 if blowing else deg_to_rad(-VANE_DROOP), atan2(-flow.x, -flow.y), 0.0)
		(_gusts.material_override as ShaderMaterial).set_shader_parameter("strength", k)


## The sheet: squares on the lane's own grid, each on the floor under it (in
## the node's space). Null when no floor lies under the lane.
static func _make_sheet(l: Dictionary, layout: HoleLayout) -> MeshInstance3D:
	var half: Vector2 = l.half
	var nx := maxi(1, ceili(half.x * 2.0 / SQUARE))
	var nz := maxi(1, ceili(half.y * 2.0 / SQUARE))
	var step := Vector2(half.x * 2.0 / nx, half.y * 2.0 / nz)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var y0: float = l.y
	for iz in nz:
		for ix in nx:
			var o := Vector2(-half.x + ix * step.x, -half.y + iz * step.y)
			var mid_h := layout.floor_at(WindField.from_lane(l, o + step / 2.0))
			if is_nan(mid_h):
				continue
			var q := []
			for p: Vector2 in [o, o + Vector2(step.x, 0), o + step, o + Vector2(0, step.y)]:
				var h := layout.floor_at(WindField.from_lane(l, p))
				# A corner on the floor's edge (or over a step down): the square's own height.
				if is_nan(h) or absf(h - mid_h) > 0.2:
					h = mid_h
				# Lane frame (x across, y along with + = upwind) -> node space (+Z = upwind).
				q.append([Vector3(p.x, h - y0 + LIFT, p.y), p])
			# Front faces wind clockwise seen from above.
			for k in [0, 1, 2, 0, 2, 3]:
				verts.append(q[k][0])
				uvs.append(q[k][1])
	if verts.is_empty():
		return null
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "Sheet"
	mi.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = SHEET_SHADER
	mat.set_shader_parameter("half_size", half)
	mat.set_shader_parameter("tint", SHEET_COLOR)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("no_merge", true)
	return mi


## The gust ribbons: thin crossed strips the shader slides down the lane.
## Each starts at the upwind end (+Z in the node's space) at its own place
## across, height, length, speed and moment.
static func _make_gusts(l: Dictionary) -> MeshInstance3D:
	var half: Vector2 = l.half
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([snappedf(half.x, 0.01), snappedf(half.y, 0.01), int(l.get("index", 0))])
	var n := clampi(roundi(half.x * half.y * 4.0 / GUST_AREA), 3, MAX_GUSTS)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2 := PackedVector2Array()
	for i in n:
		var x := rng.randf_range(-half.x + 0.08, half.x - 0.08)
		var y := rng.randf_range(0.1, 0.5)
		var length := rng.randf_range(0.35, 0.7)
		var who := Vector2(rng.randf(), rng.randf_range(0.75, 1.25))
		for side: Vector3 in [Vector3(GUST_WIDTH / 2.0, 0, 0), Vector3(0, GUST_WIDTH / 2.0, 0)]:
			var a := Vector3(x, y, 0) - side
			var b := Vector3(x, y, 0) + side
			var c := b + Vector3(0, 0, length)
			var d := a + Vector3(0, 0, length)
			for p: Array in [[a, Vector2(0, 0)], [b, Vector2(1, 0)], [c, Vector2(1, 1)], [a, Vector2(0, 0)], [c, Vector2(1, 1)], [d, Vector2(0, 1)]]:
				verts.append(p[0])
				uvs.append(p[1])
				uv2.append(who)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# The shader moves the ribbons: give the mesh the whole lane as its bounds.
	mesh.custom_aabb = AABB(Vector3(-half.x, 0, -half.y - 0.8), Vector3(half.x * 2.0, 0.7, half.y * 2.0 + 1.6))
	var mi := MeshInstance3D.new()
	mi.name = "Gusts"
	mi.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = GUST_SHADER
	mat.set_shader_parameter("half_length", half.y)
	mat.set_shader_parameter("tint", GUST_COLOR)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("no_merge", true)
	return mi


## The horn: a post just beyond the upwind end, a carved horn on it with its
## mouth to the lane, and a pennant streaming downwind from the post's top.
static func _make_horn(l: Dictionary, layout: HoleLayout, theme: HoleTheme) -> Node3D:
	var half: Vector2 = l.half
	var root := Node3D.new()
	root.name = "Horn"
	var at := Vector2(float(l.get("horn_x", 0.0)), half.y + HORN_BACK)
	var ground := layout.floor_at(WindField.from_lane(l, at))
	# Off the green it stands against the hole's stone base.
	var foot := -HoleBuilder.BASE_THICKNESS if is_nan(ground) else ground - float(l.y)
	root.position = Vector3(at.x, 0, at.y)
	var top := HORN_HEIGHT + 0.42
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.022
	pm.bottom_radius = 0.03
	pm.height = top - foot
	pm.radial_segments = 6
	pm.rings = 1
	post.mesh = pm
	post.position = Vector3(0, foot + pm.height / 2.0, 0)
	post.material_override = theme.material("wood_dark")
	root.add_child(post)
	# The horn lies along the wind, its wide mouth towards the lane (-Z),
	# tipped up a little at the narrow end like a blown lur.
	var horn := Node3D.new()
	horn.position = Vector3(0, HORN_HEIGHT, 0)
	horn.rotation.x = deg_to_rad(-12.0)
	root.add_child(horn)
	# The Blender lur (tools/blender/ascent_props.py) in one piece, else a
	# plain horn of cylinders.
	var lur := PaletteModels.mesh("wind_horn")
	if lur:
		var lm := MeshInstance3D.new()
		lm.name = "Lur"
		lm.mesh = lur
		horn.add_child(lm)
		root.add_child(_pennant(top))
		return root
	var body := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.105    # the mouth (the cylinder's +Y is turned to -Z)
	bm.bottom_radius = 0.022
	bm.height = 0.46
	bm.radial_segments = 8
	bm.rings = 1
	bm.cap_bottom = true
	bm.cap_top = false
	body.mesh = bm
	body.rotation.x = deg_to_rad(-90.0)
	body.position = Vector3(0, 0, -0.08)
	body.material_override = theme.material("bone")
	horn.add_child(body)
	# The dark inside of the mouth, set just within the rim.
	var inside := MeshInstance3D.new()
	var im := CylinderMesh.new()
	im.top_radius = 0.092
	im.bottom_radius = 0.085
	im.height = 0.01
	im.radial_segments = 8
	im.rings = 1
	inside.mesh = im
	inside.rotation.x = deg_to_rad(-90.0)
	inside.position = Vector3(0, 0, -0.08 - 0.22)
	inside.material_override = theme.material("shadow")
	horn.add_child(inside)
	for band in [[-0.26, 0.103], [0.0, 0.058]]:
		var ring := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = float(band[1])
		rm.bottom_radius = float(band[1]) - 0.004
		rm.height = 0.03
		rm.radial_segments = 8
		rm.rings = 1
		rm.cap_top = false
		rm.cap_bottom = false
		ring.mesh = rm
		ring.rotation.x = deg_to_rad(-90.0)
		ring.position = Vector3(0, 0, float(band[0]))
		ring.material_override = theme.material("iron")
		horn.add_child(ring)
	root.add_child(_pennant(top))
	return root


## A weather vane: a tall post at the lane's `vane` point with a large
## pennant on a pivot at its top, which _apply turns to the wind. The post is
## looks only, like the horn's.
static func _make_vane(l: Dictionary, layout: HoleLayout, theme: HoleTheme) -> Node3D:
	var at: Vector2 = l.vane
	var root := Node3D.new()
	root.name = "Vane"
	var ground := layout.floor_at(WindField.from_lane(l, at))
	var foot := -HoleBuilder.BASE_THICKNESS if is_nan(ground) else ground - float(l.y)
	root.position = Vector3(at.x, 0, at.y)
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.025
	pm.bottom_radius = 0.04
	pm.height = VANE_HEIGHT - foot
	pm.radial_segments = 6
	pm.rings = 1
	post.mesh = pm
	post.position = Vector3(0, foot + pm.height / 2.0, 0)
	post.material_override = theme.material("wood_dark")
	root.add_child(post)
	var pivot := Node3D.new()
	var finial := PaletteModels.mesh("wind_vane_top")
	if finial:
		var fm := MeshInstance3D.new()
		fm.name = "Finial"
		fm.mesh = finial
		fm.position = Vector3(0, VANE_HEIGHT, 0)
		root.add_child(fm)
	pivot.name = "Pennant"
	pivot.position = Vector3(0, VANE_HEIGHT, 0)
	pivot.set_meta("no_merge", true)   # it turns
	var flag := _pennant(0.0)
	flag.name = "Cloth"
	flag.scale = Vector3.ONE * VANE_PENNANT
	pivot.add_child(flag)
	root.add_child(pivot)
	return root


## A small swallow-tailed pennant at the post's top, streaming downwind (-Z).
static func _pennant(top: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hoist := 0.11
	var length := 0.26
	var pts := [Vector3(0, top, 0), Vector3(0, top - hoist, 0), Vector3(0.012, top - hoist + 0.012, -length),
			Vector3(0.02, top - hoist / 2.0, -length + 0.07), Vector3(0.012, top - 0.012, -length)]
	for tri in [[0, 1, 3], [1, 2, 3], [0, 3, 4]]:
		for both in [tri, [tri[0], tri[2], tri[1]]]:
			var n := ((pts[both[1]] - pts[both[0]]) as Vector3).cross(pts[both[2]] - pts[both[0]]).normalized()
			for k in both:
				st.set_normal(n)
				st.add_vertex(pts[k])
	var mi := MeshInstance3D.new()
	mi.name = "Pennant"
	mi.mesh = HoleBuilder.kept_mesh(st)
	mi.material_override = _pennant_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static var _pennant_mat: StandardMaterial3D

static func _pennant_material() -> StandardMaterial3D:
	if _pennant_mat == null:
		_pennant_mat = StandardMaterial3D.new()
		_pennant_mat.albedo_color = PENNANT_COLOR
		_pennant_mat.roughness = 0.9
	return _pennant_mat
