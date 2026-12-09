extends SceneTree
## Writes res://scenery/barrow.tscn, a rough Viking burial mound chamber for
## chapter 1 (see scripts/scenery/scenery.gd), built only from generated
## shapes: no art files. Meshes and materials go to res://assets/barrow/.
## Run once; after that the scene can be edited by hand in the Godot editor
## (move the posts, stones, torches and placeholders), but running this again
## overwrites those edits.
##   godot --headless --path . -s res://tools/make_barrow.gd
##
## Layout (inside 22 x 26 m, long axis north-south, entrance in the south
## wall): a dry-stone footing with an earth bank above it leaning in towards a
## plank ceiling on cross beams and wall posts; roots hanging through the
## planks; four standing stones in the corners. Warm torches on the posts
## near the entrance side (safe), sickly green and purple wisps round the
## burial ship at the north end (corruption).
## Placeholders for the Meshy showpieces carry meta "placeholder" (what goes
## there): two runestones, the burial longship with its shields, urns.
## Three materials (ground, wood, glow), so the room merges into three draws.

const W := 22.0          # inside width (x)
const L := 26.0          # inside length (z)
const FOOT_H := 1.0      # dry-stone footing height
const WALL_H := 3.7      # where the earth bank meets the ceiling
const LEAN := 1.0        # how far the bank leans in at the top
const POST_X := 10.1     # wall posts and plates (|x|)
const PLATE_Y := 3.3     # underside of the wall plates
const BEAM_Y := 3.45     # underside of the cross beams
const CEIL_Y := 3.65     # plank ceiling
const BAYS := 8          # cross beams / post pairs along the room
const OUT := "res://assets/barrow/"

const EARTH := Color("#6b4f3a")
const EARTH_DARK := Color("#3f2e24")
const STONE := Color("#8a857c")
const STONE_DARK := Color("#5e5a54")
const MOSS := Color("#5f6b45")
const WOOD := Color("#7a5434")
const WOOD_DARK := Color("#4d3421")
const ROOT := Color("#5a4330")
const CLAY := Color("#a0603c")
const IRON := Color("#3a3633")
const FLAME := Color("#ff9a3c")
const FLAME_CORE := Color("#ffd27a")
const WISP_G := Color("#9cff5a")
const WISP_P := Color("#b45cff")
const NIGHT := Color("#120c0a")

var room: Node3D
var rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()
var ground: StandardMaterial3D
var wood: StandardMaterial3D
var glow: StandardMaterial3D
var saved := 0
var _bank_verts := 0   # vertices already in the earth bank (index offset)


func _init() -> void:
	rng.seed = 1066
	noise.seed = 9
	noise.frequency = 0.35
	DirAccess.make_dir_recursive_absolute(OUT)
	_materials()
	room = Node3D.new()
	room.name = "Barrow"
	# Mood for main.gd's environment (Scenery.add applies these).
	room.set_meta("ambient_color", Color("#5a4636"))
	room.set_meta("ambient_energy", 0.7)
	room.set_meta("background_color", NIGHT)
	room.set_meta("fog_color", Color("#21160f"))
	room.set_meta("fog_density", 0.035)
	room.set_meta("moon_energy", 0.25)

	_floor()
	_walls()
	_timber()
	_entrance()
	_stones()
	_torches()
	_grave()

	_own(room)
	var packed := PackedScene.new()
	var err := packed.pack(room)
	if err == OK:
		DirAccess.make_dir_recursive_absolute("res://scenery")
		err = ResourceSaver.save(packed, "res://scenery/barrow.tscn")
	print("barrow: ", error_string(err), ", ", saved, " meshes")
	room.free()
	quit(0 if err == OK else 1)


func _own(n: Node) -> void:
	for c in n.get_children():
		c.owner = room
		_own(c)


# --- Materials -----------------------------------------------------------------

func _noise_tex(freq: float, seed: int, lo: float) -> NoiseTexture2D:
	var t := NoiseTexture2D.new()
	t.width = 256
	t.height = 256
	t.seamless = true
	var n := FastNoiseLite.new()
	n.seed = seed
	n.frequency = freq
	n.fractal_octaves = 4
	t.noise = n
	var g := Gradient.new()
	g.set_color(0, Color(lo, lo, lo))
	g.set_color(1, Color.WHITE)
	t.color_ramp = g
	return t


func _materials() -> void:
	# Colour comes from the vertices; a tiling noise texture (made by Godot at
	# load, no file) breaks the flat look. 256 px, triplanar: no UVs needed.
	ground = StandardMaterial3D.new()
	ground.resource_name = "barrow_ground"
	ground.vertex_color_use_as_albedo = true
	ground.vertex_color_is_srgb = true
	ground.albedo_texture = _noise_tex(0.02, 3, 0.62)
	ground.uv1_triplanar = true
	ground.uv1_scale = Vector3.ONE * 0.8
	ground.roughness = 1.0
	ResourceSaver.save(ground, OUT + "ground.tres")
	ground.take_over_path(OUT + "ground.tres")

	wood = StandardMaterial3D.new()
	wood.resource_name = "barrow_wood"
	wood.vertex_color_use_as_albedo = true
	wood.vertex_color_is_srgb = true
	wood.albedo_texture = _noise_tex(0.05, 11, 0.7)
	wood.uv1_triplanar = true
	wood.uv1_scale = Vector3(0.35, 0.35, 0.35)
	wood.roughness = 0.9
	ResourceSaver.save(wood, OUT + "wood.tres")
	wood.take_over_path(OUT + "wood.tres")

	# Flames and wisps: soft radial blobs, added on top, never lit.
	glow = StandardMaterial3D.new()
	glow.resource_name = "barrow_glow"
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	glow.vertex_color_use_as_albedo = true
	glow.vertex_color_is_srgb = true
	glow.disable_fog = true
	var gt := GradientTexture2D.new()
	gt.width = 64
	gt.height = 64
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.35, Color(1, 1, 1, 0.55))
	gt.gradient = g
	glow.albedo_texture = gt
	ResourceSaver.save(glow, OUT + "glow.tres")
	glow.take_over_path(OUT + "glow.tres")


# --- Mesh building ----------------------------------------------------------------

func _st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


## One flat quad facing `n` (corner order does not matter for the facing).
func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color,
		uv := false) -> void:
	if (c - a).cross(b - a).dot(n) < 0.0:
		var t := b
		b = d
		d = t
	var pts := [a, b, c, a, c, d]
	var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1), Vector2(1, 0), Vector2(0, 0)]
	for i in 6:
		st.set_color(col)
		st.set_normal(n)
		if uv:
			st.set_uv(uvs[i])
		st.add_vertex(pts[i])


func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, col: Color) -> void:
	if (c - a).cross(b - a).dot(n) < 0.0:
		var t := b
		b = c
		c = t
	for p in [a, b, c]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(p)


## A box under transform `xf` (size in its own space). `skip`: faces left out,
## by their outward axis in box space ("-z", "+y" ...).
func box(st: SurfaceTool, xf: Transform3D, size: Vector3, col: Color, skip: Array = []) -> void:
	var h := size / 2.0
	var axes := [["+x", Vector3.RIGHT], ["-x", Vector3.LEFT], ["+y", Vector3.UP], ["-y", Vector3.DOWN],
			["+z", Vector3.BACK], ["-z", Vector3.FORWARD]]
	for ax in axes:
		if ax[0] in skip:
			continue
		var n: Vector3 = ax[1]
		var u := Vector3(n.y, n.z, n.x).abs()   # two axes across the face
		var v := n.cross(u).abs()
		var c := n * h
		var hu := u * h
		var hv := v * h
		var shade := col.darkened(0.12) if n.y < 0.5 and n.y > -0.5 else col
		quad(st, xf * (c - hu - hv), xf * (c + hu - hv), xf * (c + hu + hv), xf * (c - hu + hv),
				(xf.basis * n).normalized(), shade)


## A rough rock: a ring-built column, wider at the bottom, every vertex nudged.
## Flat shaded. `flat` squashes it front to back (a slab, for runestones).
func rock(st: SurfaceTool, xf: Transform3D, height: float, radius: float, col: Color, flat := 1.0,
		taper := 0.6, sides := 7) -> void:
	var rings := 4
	var pts := []
	for r in rings + 1:
		var f := float(r) / rings
		var ring := []
		var rad := radius * lerpf(1.0, taper, f)
		for s in sides:
			var a := TAU * s / sides + rng.randf_range(-0.15, 0.15)
			var k := rad * rng.randf_range(0.82, 1.12)
			ring.append(Vector3(cos(a) * k, f * height + rng.randf_range(-0.04, 0.04) * height, sin(a) * k * flat))
		pts.append(ring)
	var top := Vector3(rng.randf_range(-0.1, 0.1) * radius, height * 1.04, 0)
	var cen := Vector3.ZERO
	for r in rings:
		for s in sides:
			var a: Vector3 = pts[r][s]
			var b: Vector3 = pts[r][(s + 1) % sides]
			var c: Vector3 = pts[r + 1][(s + 1) % sides]
			var d: Vector3 = pts[r + 1][s]
			var out := ((a + b + c + d) / 4.0 - Vector3(0, (a.y + c.y) / 2.0, 0)).normalized()
			var n := (c - a).cross(b - a).normalized()
			if n.dot(out) < 0:
				n = -n
			var shade := col.lerp(col.darkened(0.25), rng.randf())
			quad(st, xf * a, xf * b, xf * c, xf * d, (xf.basis * n).normalized(), shade)
	for s in sides:
		var a: Vector3 = pts[rings][s]
		var b: Vector3 = pts[rings][(s + 1) % sides]
		var n := (b - a).cross(top - a).normalized()
		if n.y < 0:
			n = -n
		tri(st, xf * a, xf * b, xf * top, (xf.basis * n).normalized(), col.lightened(0.05))


## A turned pot: `profile` is (radius, height) from the foot up.
func lathe(st: SurfaceTool, xf: Transform3D, profile: Array, col: Color, sides := 10) -> void:
	for i in profile.size() - 1:
		var p0: Vector2 = profile[i]
		var p1: Vector2 = profile[i + 1]
		for s in sides:
			var a0 := TAU * s / sides
			var a1 := TAU * (s + 1) / sides
			var a := Vector3(cos(a0) * p0.x, p0.y, sin(a0) * p0.x)
			var b := Vector3(cos(a1) * p0.x, p0.y, sin(a1) * p0.x)
			var c := Vector3(cos(a1) * p1.x, p1.y, sin(a1) * p1.x)
			var d := Vector3(cos(a0) * p1.x, p1.y, sin(a0) * p1.x)
			var mid := (a0 + a1) / 2.0
			var slope := p1 - p0
			var n := Vector3(cos(mid) * slope.y, -slope.x, sin(mid) * slope.y).normalized()
			quad(st, xf * a, xf * b, xf * c, xf * d, (xf.basis * n).normalized(), col.darkened(0.1 * (i % 2)))


## Crossed soft quads (a flame or wisp) around `p`.
func blob(st: SurfaceTool, p: Vector3, size: Vector2, col: Color, planes := 2) -> void:
	for i in planes:
		var a := PI * i / planes
		var side := Vector3(cos(a), 0, sin(a)) * size.x / 2.0
		var up := Vector3(0, size.y / 2.0, 0)
		var n := side.cross(up).normalized()
		quad(st, p - side - up, p + side - up, p + side + up, p - side + up, n, col, true)


func save_mesh(st_or_list, name: String) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var list: Array = st_or_list if st_or_list is Array else [[st_or_list, ground]]
	for pair in list:
		var st: SurfaceTool = pair[0]
		var arrays := st.commit_to_arrays()
		if (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, pair[1])
	var path := OUT + name + ".res"
	ResourceSaver.save(mesh, path)
	mesh.take_over_path(path)
	saved += 1
	return mesh


func inst(mesh: Mesh, name: String, parent: Node3D, xf := Transform3D.IDENTITY) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.transform = xf
	parent.add_child(mi, true)
	return mi


func group(name: String, parent: Node3D = null) -> Node3D:
	var g := Node3D.new()
	g.name = name
	(parent if parent else room).add_child(g)
	return g


## An invisible box that only gives collision (Scenery.prepare reads it, then
## drops it): "floor" = walkable slab at its top, "wall" = stops walking.
func collider(kind: String, centre: Vector3, size: Vector3, parent: Node3D, name: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = centre
	mi.visible = false
	mi.set_meta("collide", kind)
	mi.set_meta("collide_only", true)
	parent.add_child(mi, true)


# --- The room ------------------------------------------------------------------

## Packed earth floor, darker in patches, a few flat stones by the entrance.
func _floor() -> void:
	var g := group("Floor")
	var st := _st()
	var hx := W / 2.0 + 0.6
	var hz := L / 2.0 + 0.6
	var step := 1.0
	var nx := int(ceil(hx * 2 / step))
	var nz := int(ceil(hz * 2 / step))
	for i in nx:
		for j in nz:
			var x0 := -hx + i * step
			var z0 := -hz + j * step
			# Colour per corner, so the patches blend (no checkerboard).
			var a := Vector3(x0, 0, z0)
			var b := Vector3(x0 + step, 0, z0)
			var c := Vector3(x0 + step, 0, z0 + step)
			var d := Vector3(x0, 0, z0 + step)
			for p in [a, b, c, a, c, d]:
				st.set_color(_floor_col(p))
				st.set_normal(Vector3.UP)
				st.add_vertex(p)
	# Flagstones from the doorway in.
	for k in 9:
		var z := L / 2.0 - 0.6 - k * 0.55
		var x := rng.randf_range(-0.5, 0.5)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(-0.4, 0.4)), Vector3(x, 0.02, z))
		box(st, xf, Vector3(rng.randf_range(0.5, 0.8), 0.06, rng.randf_range(0.4, 0.55)),
				STONE.lerp(STONE_DARK, rng.randf()), ["-y"])
	inst(save_mesh(st, "floor"), "EarthFloor", g)
	collider("floor", Vector3(0, -0.1, 0), Vector3(W + 1.0, 0.2, L + 1.0), g, "FloorCollision")


func _floor_col(p: Vector3) -> Color:
	var k := clampf(0.5 + noise.get_noise_2d(p.x * 1.7, p.z * 1.7) * 1.4, 0.0, 1.0)
	return EARTH.lerp(EARTH_DARK, k)


## The four walls: dry-stone footing, then an earth bank leaning in to the ceiling.
func _walls() -> void:
	var g := group("Walls")
	var earth := _st()
	var stones := _st()
	# [inside face distance, half length of the wall, outward normal, name]
	var sides := [
		[L / 2.0, W / 2.0, Vector3.FORWARD, "N"],
		[L / 2.0, W / 2.0, Vector3.BACK, "S"],
		[W / 2.0, L / 2.0, Vector3.LEFT, "W"],
		[W / 2.0, L / 2.0, Vector3.RIGHT, "E"],
	]
	for s in sides:
		var d: float = s[0]
		var half: float = s[1]
		var out: Vector3 = s[2]
		var along := Vector3.UP.cross(out)   # in the wall, left to right seen from inside
		var door: bool = s[3] == "S"
		_bank(earth, d, half + 0.8, out, along, door)
		# Stones sticking out of the bank.
		for k in int(half * 1.2):
			var u := rng.randf_range(-half + 0.5, half - 0.5)
			if door and absf(u) < 2.0:
				continue
			var y := rng.randf_range(FOOT_H + 0.2, WALL_H - 0.4)
			var p: Vector3 = out * (d + 0.3 - _lean(y) + _bump(u, y, d, out)) + along * u + Vector3(0, y, 0)
			var b := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf_range(0, TAU))
			rock(stones, Transform3D(b, p), rng.randf_range(0.2, 0.35), rng.randf_range(0.15, 0.28),
					STONE.lerp(STONE_DARK, rng.randf()), 1.0, 0.6, 6)
		_footing(stones, d, half, out, along, door)
		collider("wall", out * (d + 0.3) + Vector3(0, 1.25, 0),
				(along.abs() * (half * 2 + 1.0) + out.abs() * 0.6 + Vector3(0, 2.5, 0)), g, "WallCollision" + s[3])
	earth.generate_normals()
	inst(save_mesh(earth, "earth_bank"), "EarthBank", g)
	inst(save_mesh(stones, "footing"), "DryStoneFooting", g)


func _bump(u: float, y: float, d: float, out: Vector3) -> float:
	return noise.get_noise_3d(u * 1.6, y * 2.0, d * 7.0 + out.x * 3.0) * 0.45 			+ noise.get_noise_3d(u * 5.0, y * 5.0, 40.0 + out.z * 9.0) * 0.08


func _lean(y: float) -> float:
	return LEAN * pow(clampf((y - FOOT_H) / (WALL_H - FOOT_H), 0.0, 1.0), 1.6)


## A smooth, lumpy earth bank facing into the room (one-sided: from outside
## the room it is invisible, so orbit cameras behind it still see the hole).
func _bank(st: SurfaceTool, d: float, half: float, out: Vector3, along: Vector3, door: bool) -> void:
	var cols := int(half * 2 / 0.5)
	var rows := 8
	var base := _bank_verts
	var grid := []
	for i in cols + 1:
		var u := -half + half * 2 * i / cols
		var col := []
		for j in rows + 1:
			var y := lerpf(FOOT_H - 0.15, WALL_H + 0.1, float(j) / rows)
			var lean := _lean(y)
			if door:   # straight above the doorway so the lintel sits flat
				lean *= clampf((absf(u) - 1.6) / 1.6, 0.0, 1.0)
			var bump := _bump(u, y, d, out)
			var dist := d + 0.12 - lean + bump * (0.4 if y < FOOT_H + 0.1 else 1.0)
			var p := out * dist + along * u + Vector3(0, y, 0)
			var shade := EARTH.lightened(0.12).lerp(EARTH_DARK, clampf(0.45 + bump * 2.2 + (y - 2.0) * 0.12, 0.0, 1.0))
			if noise.get_noise_2d(u * 2.0 + 50.0, y * 2.0) > 0.35:
				shade = shade.lerp(MOSS, 0.35)
			col.append([p, shade])
		grid.append(col)
	# Indexed so generate_normals smooths it.
	for i in cols + 1:
		for j in rows + 1:
			st.set_color(grid[i][j][1])
			st.add_vertex(grid[i][j][0])
	for i in cols:
		for j in rows:
			var a := i * (rows + 1) + j
			var b := (i + 1) * (rows + 1) + j
			var c := (i + 1) * (rows + 1) + j + 1
			var e := i * (rows + 1) + j + 1
			# Facing the room (-out).
			var pa: Vector3 = grid[i][j][0]
			var pb: Vector3 = grid[i + 1][j][0]
			var pc: Vector3 = grid[i + 1][j + 1][0]
			if (pc - pa).cross(pb - pa).dot(-out) < 0.0:
				for k in [a, e, c, a, c, b]:
					st.add_index(k + base)
			else:
				for k in [a, b, c, a, c, e]:
					st.add_index(k + base)
	_bank_verts += (cols + 1) * (rows + 1)


## Courses of flat stones, front faces flush with the inside of the wall.
func _footing(st: SurfaceTool, d: float, half: float, out: Vector3, along: Vector3, door: bool) -> void:
	var y := 0.0
	var basis := Basis(along, Vector3.UP, out)   # box x along, y up, z outward
	while y < FOOT_H - 0.05:
		var h := minf(rng.randf_range(0.13, 0.22), FOOT_H - y)
		var u := -half - rng.randf_range(0.0, 0.4)
		while u < half + 0.4:
			var len := rng.randf_range(0.35, 0.85)
			var mid := u + len / 2.0
			if not (door and absf(mid) < 1.0):
				var inset := rng.randf_range(-0.05, 0.04)
				var c := out * (d + 0.2 + inset) + along * mid + Vector3(0, y + h / 2.0, 0)
				var tone := STONE.lerp(STONE_DARK, rng.randf())
				if rng.randf() < 0.15:
					tone = tone.lerp(MOSS, 0.5)
				box(st, Transform3D(basis.rotated(Vector3.UP, rng.randf_range(-0.04, 0.04)), c),
						Vector3(len - 0.03, h - 0.02, 0.4), tone, ["+z", "-y"])
			u += len
		y += h


## Wall posts, plates along the long walls, cross beams, plank ceiling, roots.
func _timber() -> void:
	var g := group("Timber")
	var post_st := _st()
	rock(post_st, Transform3D.IDENTITY, PLATE_Y, 0.17, WOOD, 1.0, 0.92, 8)
	var post := save_mesh([[post_st, wood]], "post")
	var span := L / BAYS
	for side: int in [-1, 1]:
		for k in BAYS + 1:
			if k == 0 or k == BAYS:
				continue   # the end walls hold the plates there
			var z := -L / 2.0 + k * span
			var p := inst(post, "Post", g, Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), Vector3(side * POST_X, 0, z)))
			p.set_meta("collide", "wall")
	var beams := _st()
	for side: int in [-1, 1]:
		box(beams, Transform3D(Basis.IDENTITY, Vector3(side * POST_X, PLATE_Y + 0.12, 0)), Vector3(0.28, 0.24, L + 0.6), WOOD_DARK)
	for k in BAYS + 1:
		var z := -L / 2.0 + k * span
		if k == 0 or k == BAYS:
			z -= signf(z) * 0.25
		var sag := Basis(Vector3.BACK, rng.randf_range(-0.01, 0.01))
		box(beams, Transform3D(sag, Vector3(0, BEAM_Y + 0.11, z)), Vector3(W - 0.6, 0.22, 0.3), WOOD.lerp(WOOD_DARK, rng.randf()))
	# Ceiling: planks along the room, seen from below only (open from above,
	# so the overhead camera still sees the hole).
	var x := -W / 2.0 + 0.4
	while x < W / 2.0 - 0.4:
		var w := rng.randf_range(0.22, 0.34)
		var c := WOOD_DARK.lerp(WOOD, rng.randf() * 0.6).darkened(rng.randf() * 0.2)
		var y := CEIL_Y + rng.randf_range(-0.02, 0.02)
		quad(beams, Vector3(x, y, -L / 2.0 - 0.3), Vector3(x + w - 0.02, y, -L / 2.0 - 0.3),
				Vector3(x + w - 0.02, y, L / 2.0 + 0.3), Vector3(x, y, L / 2.0 + 0.3), Vector3.DOWN, c)
		x += w
	inst(save_mesh([[beams, wood]], "beams_ceiling"), "BeamsAndCeiling", g)
	# Roots poking through between the planks, mostly near the walls.
	var roots := _st()
	for i in 34:
		var rx := rng.randf_range(-W / 2.0 + 0.8, W / 2.0 - 0.8)
		if rng.randf() < 0.6:
			rx = signf(rx) * rng.randf_range(6.0, W / 2.0 - 0.9)
		var rz := rng.randf_range(-L / 2.0 + 0.8, L / 2.0 - 0.8)
		var len := rng.randf_range(0.3, 1.1)
		var b := Basis(Vector3.RIGHT, PI + rng.randf_range(-0.35, 0.35)).rotated(Vector3.UP, rng.randf_range(0, TAU))
		rock(roots, Transform3D(b, Vector3(rx, CEIL_Y + 0.02, rz)), len, rng.randf_range(0.025, 0.05), ROOT, 1.0, 0.15, 5)
	inst(save_mesh([[roots, wood]], "roots"), "Roots", g)


## The way in: a doorway of two upright stones and a lintel in the south wall,
## dark beyond.
func _entrance() -> void:
	var g := group("Entrance")
	var st := _st()
	var z := L / 2.0 - 0.1
	rock(st, Transform3D(Basis.IDENTITY, Vector3(-1.25, 0, z)), 2.3, 0.4, STONE, 0.7, 0.8, 6)
	rock(st, Transform3D(Basis.IDENTITY, Vector3(1.25, 0, z)), 2.25, 0.4, STONE_DARK, 0.7, 0.8, 6)
	box(st, Transform3D(Basis(Vector3.BACK, 0.03), Vector3(0, 2.45, z)), Vector3(3.4, 0.45, 0.7), STONE)
	# The passage beyond: near black, a touch of earth colour.
	quad(st, Vector3(-1.0, 0, z + 0.3), Vector3(1.0, 0, z + 0.3), Vector3(1.0, 2.3, z + 0.3), Vector3(-1.0, 2.3, z + 0.3),
			Vector3.FORWARD, Color("#0d0907"))
	var e := inst(save_mesh(st, "entrance"), "Doorway", g)
	e.set_meta("collide", "wall")   # one box over the doorway: not a way out


## Four standing stones in the corners and boulders along the footing.
func _stones() -> void:
	var g := group("StandingStones")
	var spots := [Vector3(-8.6, 0, -10.6), Vector3(8.7, 0, -10.4), Vector3(-8.5, 0, 10.7), Vector3(8.6, 0, 10.5)]
	for i in spots.size():
		var st := _st()
		var h := rng.randf_range(2.1, 2.7)
		var lean := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.03, 0.08))
		rock(st, Transform3D(lean, Vector3(0, -0.1, 0)), h, 0.5, STONE.lerp(MOSS, 0.15 * i), 0.6, 0.55, 7)
		var s := inst(save_mesh(st, "standing_stone_%d" % i), "StandingStone", g,
				Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), spots[i]))
		s.set_meta("collide", "wall")
	var b := _st()
	for i in 40:
		var side := rng.randi_range(0, 3)
		var p: Vector3
		match side:
			0: p = Vector3(rng.randf_range(-W / 2, W / 2), 0, -L / 2.0 + rng.randf_range(0.2, 0.6))
			1: p = Vector3(rng.randf_range(-W / 2, W / 2), 0, L / 2.0 - rng.randf_range(0.2, 0.6))
			2: p = Vector3(-W / 2.0 + rng.randf_range(0.2, 0.6), 0, rng.randf_range(-L / 2, L / 2))
			_: p = Vector3(W / 2.0 - rng.randf_range(0.2, 0.6), 0, rng.randf_range(-L / 2, L / 2))
		if side == 1 and absf(p.x) < 1.8:
			continue   # keep the doorway clear
		rock(b, Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p - Vector3(0, 0.05, 0)),
				rng.randf_range(0.15, 0.45), rng.randf_range(0.18, 0.4), STONE.lerp(STONE_DARK, rng.randf()), 1.0, 0.5, 6)
	inst(save_mesh(b, "boulders"), "Boulders", g)


## Torches on the posts of the southern (entrance) half: warm, safe. One real
## light among them; the flames are glow blobs.
func _torches() -> void:
	var g := group("Torches")
	var body := _st()
	var flame := _st()
	# Bracket on the post's face, stick angled out into the room.
	box(body, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.12)), Vector3(0.12, 0.08, 0.2), IRON)
	var tilt := Basis(Vector3.RIGHT, 0.35)
	box(body, Transform3D(tilt, Vector3(0, 0.12, 0.22)), Vector3(0.06, 0.5, 0.06), WOOD_DARK)
	box(body, Transform3D(tilt, Vector3(0, 0.36, 0.3)), Vector3(0.12, 0.1, 0.12), IRON)
	blob(flame, Vector3(0, 0.6, 0.36), Vector2(0.32, 0.5), FLAME, 3)
	blob(flame, Vector3(0, 0.55, 0.36), Vector2(0.14, 0.24), FLAME_CORE, 2)
	var torch := save_mesh([[body, wood], [flame, glow]], "torch")
	var span := L / BAYS
	for side: int in [-1, 1]:
		for k: int in [4, 5, 6, 7]:
			var z := -L / 2.0 + k * span
			var p := Vector3(side * (POST_X - 0.16), 1.9, z)
			# Facing into the room (the torch's +z is its front).
			var b := Basis(Vector3.UP, -side * PI / 2.0)
			inst(torch, "Torch", g, Transform3D(b, p))
	var light := OmniLight3D.new()
	light.name = "TorchLight"
	light.light_color = Color("#ffa24a")
	light.light_energy = 2.2
	light.omni_range = 15.0
	light.omni_attenuation = 1.2
	light.position = Vector3(0, 3.0, 5.5)
	g.add_child(light)


## The north end: the burial longship with its shields, runestones either
## side, urns, and the corruption wisps hanging round them.
func _grave() -> void:
	var g := group("Placeholders")
	var nz := -L / 2.0
	# Longship along the north wall, half sunk into the floor.
	var hull_st := _st()
	var paint := _st()
	_hull(hull_st, 8.0, 2.3, 0.9)
	var shield_cols := [[Color("#9e2b25"), Color("#d9c48a")], [Color("#2b2a28"), Color("#c9b98f")],
			[Color("#9e2b25"), Color("#2b2a28")], [Color("#d9c48a"), Color("#3c5a7a")]]
	for i in 7:
		var x := -2.7 + i * 0.9
		var cols: Array = shield_cols[i % shield_cols.size()]
		_shield(paint, Transform3D(Basis(Vector3.RIGHT, -0.12), Vector3(x, 0.36, 1.12)), 0.36, cols[0], cols[1])
	var ship := save_mesh([[hull_st, wood], [paint, ground]], "longship")
	var s := inst(ship, "Longship", g, Transform3D(Basis.IDENTITY, Vector3(0, 0.5, nz + 1.7)))
	s.set_meta("placeholder", "Meshy: burial longship, clinker planks, carved dragon prow, shields along the side")
	s.set_meta("collide", "wall")
	# Stone bed round the ship.
	var bed := _st()
	for i in 22:
		var a := TAU * i / 22.0
		var p := Vector3(cos(a) * 4.7, 0, sin(a) * 1.6) + Vector3(0, 0, nz + 1.7)
		if p.z < nz + 0.4:
			continue
		rock(bed, Transform3D(Basis(Vector3.UP, a), p), rng.randf_range(0.25, 0.45), 0.28, STONE.lerp(STONE_DARK, rng.randf()), 1.0, 0.6, 6)
	inst(save_mesh(bed, "ship_bed"), "ShipStones", g)

	# Runestones either side of the ship, runes glowing with corruption.
	for side: int in [-1, 1]:
		var st := _st()
		var runes := _st()
		rock(st, Transform3D.IDENTITY, 2.4, 0.55, STONE_DARK.lerp(STONE, 0.4), 0.38, 0.7, 6)
		for k in 7:
			var y := 0.55 + k * 0.22
			var col := WISP_G if k % 2 == 0 else WISP_P
			blob(runes, Vector3(rng.randf_range(-0.12, 0.12), y, 0.24 - k * 0.006), Vector2(0.12, 0.2), col.darkened(0.2), 1)
		var r := inst(save_mesh([[st, ground], [runes, glow]], "runestone_%d" % (side + 1)), "Runestone", g,
				Transform3D(Basis(Vector3.UP, side * 0.25), Vector3(side * 6.3, 0, nz + 2.4)))
		r.set_meta("placeholder", "Meshy: carved runestone, serpent band of runes, red paint")
		r.set_meta("collide", "wall")

	# Urns by the ship.
	var profile := [Vector2(0.1, 0), Vector2(0.2, 0.08), Vector2(0.26, 0.25), Vector2(0.22, 0.42),
			Vector2(0.12, 0.5), Vector2(0.14, 0.56)]
	var urn_st := _st()
	lathe(urn_st, Transform3D.IDENTITY, profile, CLAY)
	var urn := save_mesh(urn_st, "urn")
	for p: Vector3 in [Vector3(-4.9, 0, nz + 3.0), Vector3(-4.3, 0, nz + 3.5), Vector3(4.6, 0, nz + 3.2), Vector3(5.0, 0, nz + 3.7)]:
		var sc := rng.randf_range(0.8, 1.2)
		var u := inst(urn, "Urn", g, Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * sc), p))
		u.set_meta("placeholder", "Meshy: clay burial urn")

	# Wisps: corruption hanging round the grave. One real light, sickly green.
	var w := group("Wisps")
	var wisp_st := _st()
	blob(wisp_st, Vector3.ZERO, Vector2(0.55, 0.55), WISP_G.darkened(0.35), 3)
	blob(wisp_st, Vector3.ZERO, Vector2(0.18, 0.18), Color("#e8ffd0"), 3)
	var wisp_g := save_mesh([[wisp_st, glow]], "wisp_green")
	var wisp_pst := _st()
	blob(wisp_pst, Vector3.ZERO, Vector2(0.55, 0.55), WISP_P.darkened(0.35), 3)
	blob(wisp_pst, Vector3.ZERO, Vector2(0.18, 0.18), Color("#f1d8ff"), 3)
	var wisp_p := save_mesh([[wisp_pst, glow]], "wisp_purple")
	var spots := [Vector3(-3.2, 1.7, nz + 2.6), Vector3(-0.6, 2.2, nz + 3.2), Vector3(2.1, 1.5, nz + 2.9),
			Vector3(4.2, 2.0, nz + 1.4), Vector3(-6.3, 2.7, nz + 3.0), Vector3(6.4, 2.6, nz + 3.0),
			Vector3(0.8, 1.2, nz + 0.9)]
	for i in spots.size():
		inst(wisp_g if i % 2 == 0 else wisp_p, "Wisp", w, Transform3D(Basis.IDENTITY, spots[i]))
	var light := OmniLight3D.new()
	light.name = "WispLight"
	light.light_color = Color("#9fe07a")
	light.light_energy = 1.6
	light.omni_range = 9.0
	light.position = Vector3(0, 2.2, nz + 3.0)
	w.add_child(light)


## A rough open hull along x (length), its keel down, with curling prow and
## stern posts.
func _hull(st: SurfaceTool, length: float, width: float, depth: float) -> void:
	var stations := 18
	var around := 6
	var outer := []
	for i in stations + 1:
		var t := lerpf(-1.0, 1.0, float(i) / stations)
		var hw := width / 2.0 * pow(maxf(0.0, 1.0 - pow(absf(t), 2.2)), 0.6)
		var dd := depth * pow(maxf(0.0, 1.0 - pow(absf(t), 3.0)), 0.5)
		var sheer := 0.4 * pow(absf(t), 3.0)
		var ring := []
		for j in around + 1:
			var a := PI * j / around
			ring.append(Vector3(t * length / 2.0, sheer - dd * sin(a), hw * cos(a)))
		outer.append(ring)
	for i in stations:
		for j in around:
			var a: Vector3 = outer[i][j]
			var b: Vector3 = outer[i + 1][j]
			var c: Vector3 = outer[i + 1][j + 1]
			var d: Vector3 = outer[i][j + 1]
			var mid := (a + b + c + d) / 4.0
			var n := (c - a).cross(b - a).normalized()
			var out := Vector3(0, mid.y - 0.2, mid.z)
			if n.dot(out) < 0:
				n = -n
			var plank := WOOD.lerp(WOOD_DARK, 0.25 * (j % 2) + 0.1 * rng.randf())
			quad(st, a, b, c, d, n, plank)          # outside
			quad(st, a, b, c, d, -n, plank.darkened(0.3))   # inside (open hull)
	# Gunwale rails.
	for side: int in [0, around]:
		for i in stations:
			var a: Vector3 = outer[i][side]
			var b: Vector3 = outer[i + 1][side]
			var dir := (b - a)
			var xf := Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), (a + b) / 2.0)
			box(st, xf, Vector3(0.1, 0.08, dir.length() + 0.02), WOOD_DARK)
	# Prow and stern: a curl of blocks rising off each end.
	for end: int in [-1, 1]:
		var base := Vector3(end * length / 2.0, 0.4, 0)
		for k in 9:
			var a := k / 8.0 * PI * 0.95
			var r := 0.75 - k * 0.04
			var p := base + Vector3(end * sin(a) * r * 0.6, (1.0 - cos(a)) * r + k * 0.06, 0)
			var xf := Transform3D(Basis(Vector3.BACK, -end * a), p)
			box(st, xf, Vector3(0.14, 0.24, 0.12 - k * 0.005), WOOD_DARK.lerp(WOOD, 0.3))


## A round shield (flat disc, two painted halves, iron boss) facing +z.
func _shield(st: SurfaceTool, xf: Transform3D, r: float, a: Color, b: Color) -> void:
	var sides := 12
	var c := Vector3.ZERO
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var p0 := Vector3(cos(a0) * r, sin(a0) * r, 0)
		var p1 := Vector3(cos(a1) * r, sin(a1) * r, 0)
		# Quartered, with a dark rim (halves read as a toy ball).
		var col := a if (s / 3) % 2 == 0 else b
		var nrm := (xf.basis * Vector3.BACK).normalized()
		tri(st, xf * c, xf * (p0 * 0.86), xf * (p1 * 0.86), nrm, col)
		quad(st, xf * (p0 * 0.86), xf * (p1 * 0.86), xf * p1, xf * p0, nrm, WOOD_DARK)
	box(st, xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.03)), Vector3(0.1, 0.1, 0.06), IRON)
