extends SceneTree
## Art style test (Casey, 2026-12-11): one barrow chamber built twice from the
## same layout, in two looks, so Casey can walk both and pick a style before
## lots of decor gets made. Both are Quest 2 minded: the whole room is one
## textured material plus one additive glow material (two draw calls), two
## real lights, no shadows from the room.
##
##  A  palette-texture low-poly: every prop uses one tiny swatch texture
##     (res://assets/style_test/palette.png, 32 colours x 4 tones), flat
##     shaded faces, lit live by the two real lights; light pools on the floor
##     fake the other torches. Vertex colours carry soft ambient occlusion.
##  B  hand-painted stylized low-poly: every prop samples one 1024 px painted
##     atlas (painted_atlas.png, 16 regions of 256 px, paint over it freely)
##     and is unshaded: all light (every torch, the hearth, the wisps,
##     candles) is baked into vertex colours, so lights are free. The two
##     real lights only light the hole and the ball.
##
## Writes scenery/style_a_palette.tscn, scenery/style_b_painted.tscn, the
## holes holes/style_test/style_a_palette.json and style_b_painted.json, and
## the textures, materials and meshes in res://assets/style_test/.
## Two steps, because the PNGs must be imported before materials use them:
##   godot --headless --path . -s res://tools/make_style_tests.gd -- --textures
##   godot --headless --path . --import      (then this tool fixes the import
##                                            settings: run --textures again
##                                            and --import once more)
##   godot --headless --path . -s res://tools/make_style_tests.gd -- --build
## Running it again overwrites hand edits to those files.

const OUT := "res://assets/style_test/"
# Room size and timber spacing are vars so tools/make_barrow.gd (which
# extends this script) can build the 22 x 26 m chapter 1 barrow with them.
var W := 19.0            # inside width (x)
var L := 17.0            # inside length (z), entrance in the south (+z) wall
const FOOT_H := 0.9      # dry-stone footing
const WALL_H := 3.3      # where the earth bank meets the plates
const LEAN := 0.9
var POST_X := 8.75       # wall posts (|x|)
const PLATE_Y := 3.05
const BEAM_Y := 3.2
const CEIL_Y := 3.45
var POST_Z := [-6.0, -2.0, 2.0, 6.0]
## A: also write the painted atlas coordinates into UV2, so the palette room
## can later take a painted texture by a material swap (Casey, 2026-12-11).
var dual_uv := false
## Flagstones from the doorway in.
var door_path := [Vector3(0, 0, 8.6), Vector3(0.1, 0, 7.4), Vector3(-0.6, 0, 6.3), Vector3(-1.8, 0, 5.6), Vector3(-3.0, 0, 5.6)]
## Where the room's mesh and scene go.
var mesh_path := ""
var scene_path := ""
const GRID := 0.4        # floor and bank grid (m); painted texture repeats every 4 cells
const TEX_M := 1.6       # metres per painted texture repeat on floors and walls

## The hole both rooms stand round (the barrow demo's tiles, Barrow Mound).
const HOLE_TILES := [
	{"t": "tee", "x": 0, "y": 0, "z": 0, "r": 0},
	{"t": "straight", "x": 0, "y": 0, "z": -1, "r": 0},
	{"t": "corner", "x": 0, "y": 0, "z": -2, "r": 0},
	{"t": "straight", "x": 1, "y": 0, "z": -2, "r": 90},
	{"t": "ramp", "x": 2, "y": 0, "z": -2, "r": 270},
	{"t": "t_junction", "x": 4, "y": 1, "z": -2, "r": 270},
	{"t": "dead_end", "x": 4, "y": 1, "z": -1, "r": 180},
	{"t": "plaza", "x": 4, "y": 1, "z": -3, "r": 0},
	{"t": "plaza", "x": 5, "y": 1, "z": -3, "r": 0},
	{"t": "cup", "x": 5, "y": 1, "z": -4, "r": 0},
]
## Cells the hole covers (the ramp takes two), for floor shadows.
const HOLE_CELLS := [[0, 0], [0, -1], [0, -2], [1, -2], [2, -2], [3, -2], [4, -2], [4, -1], [4, -3], [5, -3], [5, -4]]
## Footprint middle in world cells*2 (Scenery.anchor_for): x -1..11, z -9..1.
const HOLE_MID := Vector2(5, -4)

# Swatch keys. A: one palette column each. B: an atlas region and a tint.
const COLS := {
	"earth": "#6b4c37", "stone": "#8d8578", "flag": "#9a9284", "wood": "#8a5d38",
	"wood_dark": "#553923", "moss": "#5f7a3c", "iron": "#45434a", "gold": "#e0b040",
	"clay": "#b0643c", "bone": "#ddd0b0", "cloth": "#9c2f2a", "rune": "#55525a",
	"root": "#5d4330", "fur": "#7a6048", "paint_red": "#a83228", "paint_cream": "#e2d2a0",
	"paint_blue": "#34587e", "paint_black": "#2c2a2a", "wax": "#efe4c8", "sack": "#a8916a",
	"stem": "#d8cfb8", "leaf": "#4d6a33", "dark": "#120d0b",
	# Emissive.
	"flame": "#ff8a2a", "flame_core": "#ffe08a", "ember": "#ff4a12", "glow_green": "#9cff5a",
	"glow_purple": "#c070ff", "rune_glow": "#8dff7a", "cap_glow": "#b8ff7a",
	# The Longest Night (2026-12-20): lying snow and dark pine. Added to
	# palette.png by hand in columns 30 and 31; keep them last.
	"snow": "#e9eef4", "pine": "#2e5a41",
}
const EMISSIVE := ["flame", "flame_core", "ember", "glow_green", "glow_purple", "rune_glow", "cap_glow"]
## B: key -> [region 0-15, tint]. Regions: 0 earth, 1 stone, 2 flagstone,
## 3 planks, 4 rough beam, 5 moss, 6 iron, 7 gold, 8 clay, 9 bone, 10 cloth,
## 11 runestone, 12 flame, 13 gesso (takes tints), 14 fur, 15 glow.
const REGION := {
	"earth": [0, "#ffffff"], "stone": [1, "#ffffff"], "flag": [2, "#ffffff"], "wood": [3, "#ffffff"],
	"wood_dark": [4, "#ffffff"], "moss": [5, "#ffffff"], "iron": [6, "#ffffff"], "gold": [7, "#ffffff"],
	"clay": [8, "#ffffff"], "bone": [9, "#ffffff"], "cloth": [10, "#ffffff"], "rune": [11, "#ffffff"],
	"root": [4, "#c8a890"], "fur": [14, "#ffffff"], "paint_red": [13, "#c03a2c"], "paint_cream": [13, "#fff4d8"],
	"paint_blue": [13, "#4a78a8"], "paint_black": [13, "#3a3634"], "wax": [9, "#fff8e8"], "sack": [13, "#c8b088"],
	"stem": [9, "#f0ead8"], "leaf": [5, "#b0c890"], "dark": [4, "#202020"],
	"flame": [12, "#ffffff"], "flame_core": [12, "#fff0c0"], "ember": [12, "#ff8060"], "glow_green": [15, "#a8ff70"],
	"glow_purple": [15, "#d090ff"], "rune_glow": [15, "#90ff80"], "cap_glow": [15, "#c8ff90"],
	"snow": [13, "#f4f6fa"], "pine": [5, "#7aa890"],
}
## Metres per texture repeat on props (B), per region; default 1.0.
const REGION_M := {0: TEX_M, 1: 1.2, 2: 1.6, 3: 1.4, 4: 1.4, 6: 0.8, 7: 0.6, 8: 0.9, 10: 1.5, 11: 1.6, 12: 0.5, 14: 1.0}

var style := "a"
## C (diorama) leaves the front walls, ceiling and beams out: while muted,
## shapes still run (so the random layout stays the same as A and B) but
## add no faces.
var muted := false
var rng := RandomNumberGenerator.new()
## Texture placement only (B), so both styles keep the same layout from `rng`.
var uv_rng := RandomNumberGenerator.new()
var noise := FastNoiseLite.new()
var keys: Array = []
var main_st: SurfaceTool
var glow_st: SurfaceTool
## B only: earth floor and walls on their own tiling texture (an atlas bleeds
## between regions at a distance, which showed as squares on big surfaces).
var terrain_st: SurfaceTool
var terrain_mat: Material
var terrain_tris := 0
var tris := 0
var room: Node3D
var room_mat: Material
var glow_mat: Material
## Baked light sources (room space): [pos, colour, energy, range].
var lights: Array = []
## Shadow casters on the floor: [centre xz, half size xz, strength, round?].
var occluders: Array = []


func _init() -> void:
	keys = COLS.keys()
	_run_tool()


## The command line entry point; make_barrow.gd overrides it.
func _run_tool() -> void:
	var args := OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(OUT)
	if "--textures" in args:
		var t0 := Time.get_ticks_msec()
		_write_palette()
		_write_palette("diorama")
		_write_atlas()
		_write_hole_textures()
		_fix_imports()
		print("textures written in %d ms" % (Time.get_ticks_msec() - t0))
		quit(0)
		return
	if "--build" in args:
		_write_holes()
		var ok := true
		for s in ["a", "b", "c"]:
			ok = _build_room(s) and ok
		quit(0 if ok else 1)
		return
	print("pass --textures or --build (see the top of this file)")
	quit(1)


# ============================================================ room assembly

func _build_room(s: String) -> bool:
	style = s
	mesh_path = OUT + "room_%s.res" % style
	scene_path = "res://scenery/%s.tscn" % {"a": "style_a_palette", "b": "style_b_painted", "c": "style_c_diorama"}[style]
	_begin_room()
	_mood()
	_light_sources()
	_hole_shadow()
	_layout()
	return _finish_room()


## Fresh random state, surface tools and materials, an empty room node.
func _begin_room() -> void:
	rng.seed = 793
	uv_rng.seed = 5
	noise.seed = 21
	noise.frequency = 0.35
	lights.clear()
	occluders.clear()
	tris = 0
	main_st = SurfaceTool.new()
	main_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	glow_st = SurfaceTool.new()
	glow_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	terrain_st = SurfaceTool.new()
	terrain_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	terrain_tris = 0
	_materials()
	room = Node3D.new()
	room.name = {"a": "StyleA", "b": "StyleB", "c": "StyleC"}[style]
	muted = false


## The room's mood metas (Scenery.apply_mood reads them).
func _mood() -> void:
	if style == "c":
		# A model on a table: brighter, little fog, a dusky backdrop.
		room.set_meta("ambient_color", Color("#9a8cb0"))
		room.set_meta("ambient_energy", 0.85)
		room.set_meta("background_color", Color("#3a3150"))
		room.set_meta("fog_color", Color("#2a2338"))
		room.set_meta("fog_density", 0.008)
		room.set_meta("moon_energy", 0.7)
	elif style == "a":
		room.set_meta("ambient_color", Color("#6a5a70"))
		room.set_meta("ambient_energy", 0.55)
		room.set_meta("background_color", Color("#0e0a0c"))
		room.set_meta("fog_color", Color("#1d1418"))
		room.set_meta("fog_density", 0.03)
		room.set_meta("moon_energy", 0.3)
	else:
		room.set_meta("ambient_color", Color("#7a6050"))
		room.set_meta("ambient_energy", 0.6)
		room.set_meta("background_color", Color("#0c0807"))
		room.set_meta("fog_color", Color("#20150e"))
		room.set_meta("fog_density", 0.028)
		room.set_meta("moon_energy", 0.25)


## What stands in the room. Props first (they register floor shadows), the
## floor last.
func _layout() -> void:
	_walls()
	_timber()
	_entrance()
	_hearth()
	_grave()
	_runestone_corner()
	_store_corner()
	_west_wall()
	_east_wall()
	_south_corner()
	_wisps()
	_floor()
	if style == "c":
		_diorama_base()


## Commits the surfaces into one mesh (one surface per material), adds the
## lights and collision, saves the scene.
func _finish_room() -> bool:
	var mesh := ArrayMesh.new()
	var arrays := main_st.commit_to_arrays()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, room_mat)
	if terrain_tris > 0:
		var tr := terrain_st.commit_to_arrays()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, terrain_mat)
	var g := glow_st.commit_to_arrays()
	if not (g[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, g)
		mesh.surface_set_material(mesh.get_surface_count() - 1, glow_mat)
	ResourceSaver.save(mesh, mesh_path)
	mesh.take_over_path(mesh_path)
	var mi := MeshInstance3D.new()
	mi.name = "Room"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("no_merge", true)   # already one mesh per material (and UV2 must survive)
	room.add_child(mi)
	_real_lights()
	_colliders()

	for c in room.get_children():
		_own(c)
	var packed := PackedScene.new()
	var err := packed.pack(room)
	var path := scene_path
	if err == OK:
		err = ResourceSaver.save(packed, path)
	var gtris := (g[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	print("%s: %s, room %d triangles + %d glow triangles, %d baked lights" % [path, error_string(err), tris, gtris, lights.size()])
	room.free()
	return err == OK


func _own(n: Node) -> void:
	n.owner = room
	for c in n.get_children():
		_own(c)


func _materials() -> void:
	if style != "b":
		var pre := "palette" if style == "a" else "diorama"
		var m := StandardMaterial3D.new()
		m.resource_name = "style_%s_%s" % [style, pre]
		m.albedo_texture = load(OUT + pre + ".png")
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		m.vertex_color_use_as_albedo = true
		m.emission_enabled = true
		m.emission_texture = load(OUT + pre + "_emission.png")
		m.emission_energy_multiplier = 2.2
		m.roughness = 0.92
		m.metallic_specular = 0.25
		ResourceSaver.save(m, OUT + pre + "_mat.tres")
		m.take_over_path(OUT + pre + "_mat.tres")
		room_mat = m
	else:
		var m := StandardMaterial3D.new()
		m.resource_name = "style_b_painted"
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_texture = load(OUT + "painted_atlas.png")
		m.vertex_color_use_as_albedo = true
		# Vertex colours hold light / 2 (they clamp at 1), so lit spots can glow.
		m.albedo_color = Color(2.0, 2.0, 2.0).linear_to_srgb()
		ResourceSaver.save(m, OUT + "painted_mat.tres")
		m.take_over_path(OUT + "painted_mat.tres")
		room_mat = m
		var t := m.duplicate() as StandardMaterial3D
		t.resource_name = "style_b_terrain"
		t.albedo_texture = load(OUT + "painted_earth.png")
		ResourceSaver.save(t, OUT + "painted_terrain_mat.tres")
		t.take_over_path(OUT + "painted_terrain_mat.tres")
		terrain_mat = t
	var gl := load(OUT + "glow_mat.tres") as Material if ResourceLoader.exists(OUT + "glow_mat.tres") else null
	if gl == null:
		var g := StandardMaterial3D.new()
		g.resource_name = "style_glow"
		g.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		g.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		g.cull_mode = BaseMaterial3D.CULL_DISABLED
		g.vertex_color_use_as_albedo = true
		g.vertex_color_is_srgb = true
		g.disable_fog = true
		g.no_depth_test = false
		var gt := GradientTexture2D.new()
		gt.width = 64
		gt.height = 64
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(0.5, 0.0)
		var gr := Gradient.new()
		gr.set_color(0, Color(1, 1, 1, 1))
		gr.set_color(1, Color(1, 1, 1, 0))
		gr.add_point(0.3, Color(1, 1, 1, 0.5))
		gt.gradient = gr
		g.albedo_texture = gt
		ResourceSaver.save(g, OUT + "glow_mat.tres")
		g.take_over_path(OUT + "glow_mat.tres")
		gl = g
	glow_mat = gl


# ============================================================ faces and light

## One flat face (3 or 4 points, any winding) facing `n`, in swatch `key`.
## `tone` 0-3 (A: palette row, light to dark; B: a small tint step).
## `uv_axis`: "" = automatic, "long" = texture u along the face's longest edge
## (wood grain), "world" = world-aligned (floors, banks: seamless across faces).
func face(pts: Array, n: Vector3, key: String, tone := 1, uv_axis := "", vary := 0.0, uv01: Array = [],
		light_n: Array = []) -> void:
	if muted:
		return
	if pts.size() == 4:
		var a: Vector3 = pts[0]
		var b: Vector3 = pts[1]
		var c: Vector3 = pts[2]
		if (c - a).cross(b - a).dot(n) < 0.0:
			pts = [pts[0], pts[3], pts[2], pts[1]]
			if not uv01.is_empty():
				uv01 = [uv01[0], uv01[3], uv01[2], uv01[1]]
			if not light_n.is_empty():
				light_n = [light_n[0], light_n[3], light_n[2], light_n[1]]
	elif pts.size() == 3:
		var a: Vector3 = pts[0]
		if ((pts[2] as Vector3) - a).cross((pts[1] as Vector3) - a).dot(n) < 0.0:
			pts = [pts[0], pts[2], pts[1]]
	var uvs := _uvs(pts, n, key, tone, uv_axis) if uv01.is_empty() else _region_uvs(key, tone, uv01)
	var cols := []
	for vi in pts.size():
		var p: Vector3 = pts[vi]
		var col := _vertex_colour(p, n if light_n.is_empty() else light_n[vi], key, tone)
		if vary > 0.0:
			var v := 1.0 + vary * (noise.get_noise_3d(p.x * 0.55, p.y * 0.8, p.z * 0.55) * 1.3 + noise.get_noise_3d(p.x * 2.1, p.y * 2.1, p.z * 2.1 + 60.0) * 0.5)
			col = Color(minf(1.0, col.r * v), minf(1.0, col.g * v), minf(1.0, col.b * v))
		cols.append(col)
	var uv2 := []
	if dual_uv and style == "a" and not (key in EMISSIVE):
		style = "b"
		uv2 = _uvs(pts, n, key, tone, uv_axis) if uv01.is_empty() else _region_uvs(key, tone, uv01)
		style = "a"
	var st := main_st
	if style == "b" and key == "earth" and uv_axis == "world":
		st = terrain_st
		terrain_tris += 1
		uvs = []
		var u := Vector3.RIGHT
		var v := Vector3.FORWARD
		if absf(n.y) <= 0.7:
			u = Vector3.BACK if absf(n.x) > absf(n.z) else Vector3.RIGHT
			v = Vector3.DOWN
		for p in pts:
			uvs.append(Vector2((p as Vector3).dot(u), (p as Vector3).dot(v)) / TEX_M)
	var order := [0, 1, 2] if pts.size() == 3 else [0, 1, 2, 0, 2, 3]
	for i in order:
		st.set_color(cols[i])
		st.set_normal(n)
		st.set_uv(uvs[i])
		if dual_uv:
			st.set_uv2(uv2[i] if not uv2.is_empty() else Vector2.ZERO)
		st.add_vertex(pts[i])
	tris += 1 if pts.size() == 3 else 2


func _vertex_colour(p: Vector3, n: Vector3, key: String, tone: int) -> Color:
	if key in EMISSIVE:
		if style != "b":
			return Color.WHITE
		var t: Color = Color(REGION[key][1]).srgb_to_linear()
		return Color(t.r * 0.5, t.g * 0.5, t.b * 0.5)
	var ao := _ao(p, n)
	if style != "b":
		var k := lerpf(0.35, 1.0, ao)
		return Color(k, k, k)
	var tint: Color = Color(REGION[key][1]).srgb_to_linear()
	var shade: float = [1.12, 1.0, 0.86, 0.72][clampi(tone, 0, 3)]
	var li: Color = _light(p, n) * (ao * shade * 0.5)
	return Color(minf(1.0, tint.r * li.r), minf(1.0, tint.g * li.g), minf(1.0, tint.b * li.b))


## Baked light (linear) at a point: warm ambient, a little from above, every
## light source with a wrapped falloff. No ray tests: occlusion is _ao's job.
func _light(p: Vector3, n: Vector3) -> Color:
	var c := Color(0.16, 0.12, 0.11) * (0.8 + 0.35 * maxf(n.y, 0.0) - 0.15 * maxf(-n.y, 0.0))
	for l in lights:
		var d: Vector3 = (l[0] as Vector3) - p
		var dist := d.length()
		var rng_m: float = l[3]
		if dist >= rng_m:
			continue
		var att := pow(1.0 - dist / rng_m, 2.0)
		var ndl := clampf(n.dot(d / maxf(dist, 0.001)) * 0.7 + 0.3, 0.0, 1.0)
		c += (l[1] as Color) * (l[2] as float) * att * ndl
	return c


## Soft ambient occlusion from where a point is: low on walls and props, near
## the walls on the floor, under props and the hole, up in the rafters.
func _ao(p: Vector3, n: Vector3) -> float:
	if style == "c" and p.y < -0.05:
		return lerpf(1.0, 0.75, clampf(-p.y / 2.3, 0.0, 1.0))   # the block's cut sides stay readable
	var a := 1.0
	if n.y < 0.7:
		a *= lerpf(0.5, 1.0, smoothstep(0.0, 0.7, p.y))
	var dw := minf(W / 2.0 - absf(p.x), L / 2.0 - absf(p.z))
	if style == "c":   # only the back walls (north, west) stand
		dw = minf(W / 2.0 + p.x, L / 2.0 + p.z)
	a *= lerpf(0.55, 1.0, smoothstep(-0.2, 1.6, dw + p.y * 0.4))
	if p.y < 1.2:
		for o in occluders:
			var c: Vector2 = o[0]
			var h: Vector2 = o[1]
			var q := Vector2(absf(p.x - c.x), absf(p.z - c.y)) - h
			var d: float
			if o[3]:
				d = Vector2(p.x - c.x, p.z - c.y).length() - h.x
			else:
				d = Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0)
			var soft := 0.35 + h.length() * 0.25
			a *= lerpf(1.0 - (o[2] as float), 1.0, smoothstep(-0.05, soft, d + p.y * 0.6))
	if p.y > 2.6:
		a *= lerpf(1.0, 0.7, smoothstep(2.6, CEIL_Y, p.y))
	return clampf(a, 0.0, 1.0)


func _uvs(pts: Array, n: Vector3, key: String, tone: int, uv_axis: String) -> Array:
	var out := []
	if style != "b":
		var col := keys.find(key)
		var uv := Vector2((col + 0.5) / 32.0, (clampi(tone, 0, 3) + 0.5) / 4.0)
		for p in pts:
			out.append(uv)
		return out
	var region: int = REGION[key][0]
	var metres: float = REGION_M.get(region, 1.0)
	# Axes across the face.
	var u: Vector3
	var v: Vector3
	if uv_axis == "world":
		if absf(n.y) > 0.7:
			u = Vector3.RIGHT
			v = Vector3.FORWARD
		else:
			# Along the nearest world axis, so a whole wall shares one mapping.
			u = Vector3.BACK if absf(n.x) > absf(n.z) else Vector3.RIGHT
			v = Vector3.UP
		metres = TEX_M
	elif uv_axis == "long":
		var best := Vector3.RIGHT
		var best_len := -1.0
		for i in pts.size():
			var e: Vector3 = (pts[(i + 1) % pts.size()] as Vector3) - (pts[i] as Vector3)
			if e.length() > best_len:
				best_len = e.length()
				best = e
		u = best.normalized()
		v = n.cross(u).normalized()
	else:
		if absf(n.y) > 0.7:
			u = Vector3.RIGHT
			v = Vector3.FORWARD
		else:
			u = Vector3.UP.cross(n).normalized()
			v = n.cross(u).normalized()
	var raw := []
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in pts:
		var q := Vector2((p as Vector3).dot(u), (p as Vector3).dot(v)) / metres
		raw.append(q)
		lo = lo.min(q)
		hi = hi.max(q)
	var ext := hi - lo
	var shift: Vector2
	var squeeze := Vector2(1.0 / maxf(ext.x, 1.0), 1.0 / maxf(ext.y, 1.0))
	if uv_axis == "world":
		shift = Vector2(floorf(lo.x + 0.001), floorf(lo.y + 0.001))
		if hi.x - shift.x > 1.001 or hi.y - shift.y > 1.001:
			shift = lo
	else:
		# A face smaller than a repeat gets a random window, so neighbours differ.
		shift = lo - Vector2(uv_rng.randf() * maxf(0.0, 1.0 - ext.x), uv_rng.randf() * maxf(0.0, 1.0 - ext.y))
	var rx := float(region % 4)
	var ry := float(region / 4)
	const INSET := 6.0 / 256.0
	for q in raw:
		var t := ((q as Vector2) - shift)
		if uv_axis != "world" or squeeze != Vector2.ONE:
			t = Vector2(t.x * squeeze.x, t.y * squeeze.y) if (ext.x > 1.0 or ext.y > 1.0) else t
		t = t.clamp(Vector2.ZERO, Vector2.ONE)
		# Texture v runs down the image: up on a wall is the top of the region.
		t.y = 1.0 - t.y
		out.append(Vector2((rx + INSET + t.x * (1.0 - 2.0 * INSET)) / 4.0, (ry + INSET + t.y * (1.0 - 2.0 * INSET)) / 4.0))
	return out


## Region UVs from 0-1 coordinates (y down) given by the caller (A: the swatch).
func _region_uvs(key: String, tone: int, uv01: Array) -> Array:
	var out := []
	if style != "b":
		var col := keys.find(key)
		for q in uv01:
			out.append(Vector2((col + 0.5) / 32.0, (clampi(tone, 0, 3) + 0.5) / 4.0))
		return out
	var region: int = REGION[key][0]
	const INSET := 6.0 / 256.0
	for q in uv01:
		var t := (q as Vector2).clamp(Vector2.ZERO, Vector2.ONE)
		out.append(Vector2((region % 4 + INSET + t.x * (1.0 - 2.0 * INSET)) / 4.0, (region / 4 + INSET + t.y * (1.0 - 2.0 * INSET)) / 4.0))
	return out


## Glow (additive, unlit, shared by both styles): crossed soft quads round
## `p`, coloured `col` (sRGB, alpha = strength).
func halo(p: Vector3, size: float, col: Color, planes := 3) -> void:
	for i in planes:
		var a := PI * i / planes
		var side := Vector3(cos(a), 0, sin(a)) * size / 2.0
		var up := Vector3(0, size / 2.0, 0)
		_glow_quad([p - side - up, p + side - up, p + side + up, p - side + up], col)
	# One flat disc too, so it reads from above.
	var x := Vector3(size / 2.0, 0, 0)
	var z := Vector3(0, 0, size / 2.0)
	_glow_quad([p - x - z, p + x - z, p + x + z, p - x + z], col)


## A pool of light on the floor (style A fakes the torches it has no real
## light for; B has them baked).
func pool(p: Vector3, size: float, col: Color) -> void:
	if style == "b":
		return
	var x := Vector3(size / 2.0, 0, 0)
	var z := Vector3(0, 0, size / 2.0)
	var y := Vector3(0, 0.03, 0)
	_glow_quad([p - x - z + y, p + x - z + y, p + x + z + y, p - x + z + y], col)


func _glow_quad(pts: Array, col: Color) -> void:
	if muted:
		return
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for i in [0, 1, 2, 0, 2, 3]:
		glow_st.set_color(col)
		glow_st.set_uv(uvs[i])
		glow_st.set_normal(Vector3.UP)
		glow_st.add_vertex(pts[i])


# ============================================================ shapes

## A box under `xf`; `skip` leaves faces out by their outward axis ("-y" ...).
## Long boxes are cut into pieces of at most 2 m so painted textures keep their
## size.
func box(xf: Transform3D, size: Vector3, key: String, tone := 1, skip: Array = [], uv_axis := "long") -> void:
	if style == "b" and maxf(size.x, size.z) > 2.2:
		var along_x := size.x >= size.z
		var len := size.x if along_x else size.z
		var n := int(ceil(len / 2.0))
		var piece := len / n
		for i in n:
			var off := -len / 2.0 + piece * (i + 0.5)
			var sz := Vector3(piece, size.y, size.z) if along_x else Vector3(size.x, size.y, piece)
			var pxf := xf * Transform3D(Basis.IDENTITY, Vector3(off, 0, 0) if along_x else Vector3(0, 0, off))
			var sk := skip.duplicate()
			if i > 0:
				sk.append("-x" if along_x else "-z")
			if i < n - 1:
				sk.append("+x" if along_x else "+z")
			_box(pxf, sz, key, tone, sk, uv_axis)
		return
	_box(xf, size, key, tone, skip, uv_axis)


func _box(xf: Transform3D, size: Vector3, key: String, tone: int, skip: Array, uv_axis: String) -> void:
	var h := size / 2.0
	var axes := [["+x", Vector3.RIGHT], ["-x", Vector3.LEFT], ["+y", Vector3.UP], ["-y", Vector3.DOWN],
			["+z", Vector3.BACK], ["-z", Vector3.FORWARD]]
	for ax in axes:
		if ax[0] in skip:
			continue
		var nn: Vector3 = ax[1]
		var u := Vector3(nn.y, nn.z, nn.x).abs()
		var v := nn.cross(u).abs()
		var c := nn * h
		var hu := u * h
		var hv := v * h
		var t := tone
		if style != "b" and nn.y < 0.5 and nn.y > -0.5:
			t = mini(tone + 1, 3)   # sides a step darker than tops: crisp low-poly read
		face([xf * (c - hu - hv), xf * (c + hu - hv), xf * (c + hu + hv), xf * (c - hu + hv)],
				(xf.basis * nn).normalized(), key, t, uv_axis)


## A rough rock: rings of jittered points, wider at the foot. `flat` squashes
## it front to back (slabs, runestones).
func rock(xf: Transform3D, height: float, radius: float, key: String, flat := 1.0, taper := 0.6, sides := 7,
		rings := 3, uv_axis := "") -> void:
	var pts := []
	for r in rings + 1:
		var f := float(r) / rings
		var ring := []
		var rad := radius * lerpf(1.0, taper, f)
		for s in sides:
			var a := TAU * s / sides + rng.randf_range(-0.15, 0.15)
			var k := rad * rng.randf_range(0.84, 1.1)
			ring.append(Vector3(cos(a) * k, f * height + rng.randf_range(-0.04, 0.04) * height, sin(a) * k * flat))
		pts.append(ring)
	var top := Vector3(rng.randf_range(-0.1, 0.1) * radius, height * 1.05, 0)
	for r in rings:
		for s in sides:
			var a: Vector3 = pts[r][s]
			var b: Vector3 = pts[r][(s + 1) % sides]
			var c: Vector3 = pts[r + 1][(s + 1) % sides]
			var d: Vector3 = pts[r + 1][s]
			var out := ((a + b + c + d) / 4.0 - Vector3(0, (a.y + c.y) / 2.0, 0)).normalized()
			var nn := (c - a).cross(b - a).normalized()
			if nn.dot(out) < 0:
				nn = -nn
			var tone := 1 + (1 if rng.randf() < 0.45 else 0) + (1 if r == 0 and rng.randf() < 0.5 else 0)
			face([xf * a, xf * b, xf * c, xf * d], (xf.basis * nn).normalized(), key, tone, uv_axis)
	for s in sides:
		var a: Vector3 = pts[rings][s]
		var b: Vector3 = pts[rings][(s + 1) % sides]
		var nn := (b - a).cross(top - a).normalized()
		if nn.y < 0:
			nn = -nn
		face([xf * a, xf * b, xf * top], (xf.basis * nn).normalized(), key, 0, uv_axis)


## A turned shape: `profile` is (radius, height) from the foot up. `keys_by_ring`
## overrides the swatch per band (pots with painted bands).
func lathe(xf: Transform3D, profile: Array, key: String, sides := 8, keys_by_ring: Array = [], cap := true) -> void:
	for i in profile.size() - 1:
		var p0: Vector2 = profile[i]
		var p1: Vector2 = profile[i + 1]
		var k: String = keys_by_ring[i] if i < keys_by_ring.size() and keys_by_ring[i] != "" else key
		for s in sides:
			var a0 := TAU * s / sides
			var a1 := TAU * (s + 1) / sides
			var a := Vector3(cos(a0) * p0.x, p0.y, sin(a0) * p0.x)
			var b := Vector3(cos(a1) * p0.x, p0.y, sin(a1) * p0.x)
			var c := Vector3(cos(a1) * p1.x, p1.y, sin(a1) * p1.x)
			var d := Vector3(cos(a0) * p1.x, p1.y, sin(a0) * p1.x)
			var mid := (a0 + a1) / 2.0
			var slope := p1 - p0
			var nn := Vector3(cos(mid) * slope.y, -slope.x, sin(mid) * slope.y).normalized()
			if p0.x < 0.001:
				face([xf * a, xf * c, xf * d], (xf.basis * nn).normalized(), k, 1 + (i % 2))
			elif p1.x < 0.001:
				face([xf * a, xf * b, xf * c], (xf.basis * nn).normalized(), k, 1 + (i % 2))
			else:
				face([xf * a, xf * b, xf * c, xf * d], (xf.basis * nn).normalized(), k, 1 + (i % 2))
	if cap:
		var top: Vector2 = profile[profile.size() - 1]
		if top.x > 0.001:
			for s in sides:
				var a0 := TAU * s / sides
				var a1 := TAU * (s + 1) / sides
				face([xf * Vector3(0, top.y, 0), xf * Vector3(cos(a0) * top.x, top.y, sin(a0) * top.x),
						xf * Vector3(cos(a1) * top.x, top.y, sin(a1) * top.x)], (xf.basis * Vector3.UP).normalized(), key, 0)


## A low-poly flame (two nested teardrops) with its halo.
func flame(p: Vector3, h: float, w: float, halo_size := 0.0) -> void:
	var b := Basis(Vector3.UP, rng.randf_range(0, TAU))
	lathe(Transform3D(b, p), [Vector2(0.0, 0.0), Vector2(w * 0.5, h * 0.18), Vector2(w * 0.42, h * 0.45), Vector2(w * 0.18, h * 0.78), Vector2(0.0, h)], "flame", 5, [], false)
	lathe(Transform3D(b.rotated(Vector3.UP, 0.6), p + Vector3(0, h * 0.04, 0)), [Vector2(0.0, 0.0), Vector2(w * 0.3, h * 0.15), Vector2(w * 0.22, h * 0.42), Vector2(0.0, h * 0.68)], "flame_core", 4, [], false)
	if halo_size > 0.0:
		halo(p + Vector3(0, h * 0.45, 0), halo_size, Color(1.0, 0.55, 0.2, 0.55))


## A ball of low-poly faces (wisps, mushroom caps, skulls).
func blob(xf: Transform3D, r: float, key: String, squash := 1.0, sides := 6) -> void:
	var prof := [Vector2(0, -r * squash)]
	for i in range(1, 4):
		var a := -PI / 2.0 + PI * i / 4.0
		prof.append(Vector2(cos(a) * r, sin(a) * r * squash))
	prof.append(Vector2(0, r * squash))
	lathe(xf, prof, key, sides, [], false)


## Registers a floor shadow under a prop: round (`r`) or a box (`half` xz).
func shadow_round(c: Vector3, r: float, strength := 0.45) -> void:
	occluders.append([Vector2(c.x, c.z), Vector2(r, r), strength, true])


func shadow_box(c: Vector3, half: Vector2, strength := 0.5) -> void:
	occluders.append([Vector2(c.x, c.z), half, strength, false])


# ============================================================ the room

## Every light source (B bakes them all; A uses two real lights and pools).
func _light_sources() -> void:
	var warm := Color(1.0, 0.55, 0.22)
	lights.append([Vector3(-1.0, 0.9, -3.0), Color(1.0, 0.5, 0.18), 3.2, 9.5])   # hearth
	lights.append([Vector3(6.6, 1.5, -6.9), Color(0.45, 1.0, 0.35), 1.6, 6.0])   # wisps at the runestone
	lights.append([Vector3(-2.5, 1.6, -6.8), Color(0.7, 0.35, 1.0), 0.9, 4.5])    # purple over the ship
	for t in _torch_spots():
		lights.append([(t[0] as Vector3) + Vector3(0, 0.5, 0), warm, 1.4, 5.0])
	lights.append([Vector3(4.6, 1.25, -7.4), Color(1.0, 0.7, 0.35), 0.8, 2.6])    # altar candles
	lights.append([Vector3(0, 1.6, 9.0), Color(0.35, 0.45, 0.7), 0.5, 4.0])       # cool spill from the door


## Torch spots: [flame base, facing].
func _torch_spots() -> Array:
	return [
		[Vector3(-POST_X + 0.28, 1.95, -2.0), Vector3.RIGHT],
		[Vector3(-POST_X + 0.28, 1.95, 6.0), Vector3.RIGHT],
		[Vector3(POST_X - 0.28, 1.95, -2.0), Vector3.LEFT],
		[Vector3(POST_X - 0.28, 1.95, 6.0), Vector3.LEFT],
		[Vector3(-1.9, 1.55, 7.7), Vector3.BACK],
		[Vector3(1.9, 1.55, 7.7), Vector3.BACK],
	]


## The hole's footprint shades the floor round its stone base.
func _hole_shadow() -> void:
	for c in HOLE_CELLS:
		var p := Vector3(c[0] * 2.0 - HOLE_MID.x, 0, c[1] * 2.0 - HOLE_MID.y)
		shadow_box(p, Vector2(1.0, 1.0), 0.5)


func _floor() -> void:
	var hx := W / 2.0 + 0.4
	var hz := L / 2.0 + 0.4
	var x0 := floorf(-hx / GRID) * GRID
	var z0 := floorf(-hz / GRID) * GRID
	var nx := int(ceil((hx - x0) / GRID))
	var nz := int(ceil((hz - z0) / GRID))
	for i in nx:
		for j in nz:
			var x := x0 + i * GRID
			var z := z0 + j * GRID
			var c := Vector3(x + GRID / 2, 0, z + GRID / 2)
			face([Vector3(x, 0, z), Vector3(x + GRID, 0, z), Vector3(x + GRID, 0, z + GRID), Vector3(x, 0, z + GRID)],
					Vector3.UP, "earth", 1, "world", 0.35)
	# Moss in soft-edged patches, mostly along the walls and round the grave.
	for i in 34:
		var p: Vector3
		if i < 22:
			var side := i % 4
			match side:
				0: p = Vector3(rng.randf_range(-W / 2, W / 2), 0, -L / 2.0 + rng.randf_range(0.3, 1.4))
				1: p = Vector3(rng.randf_range(-W / 2, W / 2), 0, L / 2.0 - rng.randf_range(0.3, 1.4))
				2: p = Vector3(-W / 2.0 + rng.randf_range(0.3, 1.4), 0, rng.randf_range(-L / 2, L / 2))
				_: p = Vector3(W / 2.0 - rng.randf_range(0.3, 1.4), 0, rng.randf_range(-L / 2, L / 2))
		else:
			p = Vector3(rng.randf_range(-7.0, 8.5), 0, rng.randf_range(-8.0, -5.2))
		if _in_hole(p, 0.1) or (absf(p.x) < 1.5 and p.z > 6):
			continue
		_moss_patch(p, rng.randf_range(0.4, 0.8))
	# Flagstone path from the doorway to the tee.
	var path := door_path
	for k in path.size() - 1:
		var a: Vector3 = path[k]
		var b: Vector3 = path[k + 1]
		var steps := int(ceil(a.distance_to(b) / 0.55))
		for s in steps:
			var p := a.lerp(b, (s + 0.5) / steps) + Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.12, 0.12))
			for side: float in [-0.33, 0.33]:
				var q := p + (b - a).normalized().cross(Vector3.UP) * side
				var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(-0.35, 0.35)), q + Vector3(0, 0.025, 0))
				box(xf, Vector3(rng.randf_range(0.42, 0.6), 0.06, rng.randf_range(0.36, 0.5)), "flag", rng.randi_range(0, 2), ["-y"], "")
	# Pebbles and grass tufts.
	for i in 70:
		var p := Vector3(rng.randf_range(-W / 2 + 0.3, W / 2 - 0.3), 0, rng.randf_range(-L / 2 + 0.3, L / 2 - 0.3))
		if _in_hole(p, 0.3):
			continue
		rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p - Vector3(0, 0.02, 0)), rng.randf_range(0.04, 0.1),
				rng.randf_range(0.05, 0.12), "stone", 1.0, 0.6, 5, 1)
	for i in 55:
		var side := rng.randi_range(0, 3)
		var p: Vector3
		match side:
			0: p = Vector3(rng.randf_range(-W / 2, W / 2), 0, -L / 2.0 + rng.randf_range(0.6, 1.6))
			1: p = Vector3(rng.randf_range(-W / 2, W / 2), 0, L / 2.0 - rng.randf_range(0.6, 1.6))
			2: p = Vector3(-W / 2.0 + rng.randf_range(0.6, 1.6), 0, rng.randf_range(-L / 2, L / 2))
			_: p = Vector3(W / 2.0 - rng.randf_range(0.6, 1.6), 0, rng.randf_range(-L / 2, L / 2))
		if _in_hole(p, 0.2) or absf(p.x) < 1.5 and p.z > 6:
			continue
		_tuft(p)


## An irregular flat patch of moss with a lighter middle.
func _moss_patch(c: Vector3, r: float) -> void:
	for layer in 2:
		var n := 9
		var rr := r * (1.0 if layer == 0 else 0.55)
		var y := 0.012 + layer * 0.004
		var ring := []
		for k in n:
			var a := TAU * k / n + rng.randf_range(-0.2, 0.2)
			ring.append(c + Vector3(cos(a) * rr * rng.randf_range(0.7, 1.15), y, sin(a) * rr * rng.randf_range(0.7, 1.15)))
		var mid := c + Vector3(rng.randf_range(-0.1, 0.1) * r, y, rng.randf_range(-0.1, 0.1) * r)
		for k in n:
			face([mid, ring[k], ring[(k + 1) % n]], Vector3.UP, "moss" if layer == 0 else "leaf", 1 if layer == 0 else 0, "world", 0.2)


## C: the room sits on a cut block of earth, like a model on a table: layered
## sides (turf lip, soil, dark soil, stone, bedrock) with lumpy faces,
## tapering to a rocky underside, and a grass lip round the open edges.
func _diorama_base() -> void:
	var hx := W / 2.0 + 0.4
	var hz := L / 2.0 + 0.4
	var layers := [[0.0, "moss"], [-0.12, "earth"], [-0.7, "clay"], [-1.25, "stone"], [-1.75, "flag"], [-2.3, ""]]
	# Corners of the block, walked round: N edge, E edge, S edge, W edge.
	var corners := [Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(-hx, 0, hz)]
	for e in 4:
		var a: Vector3 = corners[e]
		var b: Vector3 = corners[(e + 1) % 4]
		var out := (b - a).cross(Vector3.UP).normalized() * -1.0
		if out.dot((a + b) / 2.0) < 0:
			out = -out
		var len := a.distance_to(b)
		var steps := int(ceil(len / 0.6))
		for li in layers.size() - 1:
			var y0: float = layers[li][0]
			var y1: float = layers[li + 1][0]
			var key: String = layers[li][1]
			# Each band a little further in as it goes down (a rounded underside).
			var in0 := maxf(0.0, -y0 - 1.2) * 0.9
			var in1 := maxf(0.0, -y1 - 1.2) * 0.9
			for k in steps:
				var t0 := float(k) / steps
				var t1 := float(k + 1) / steps
				var p0 := a.lerp(b, t0)
				var p1 := a.lerp(b, t1)
				var j0 := noise.get_noise_2d(p0.x * 1.7 + li * 9.0, p0.z * 1.7) * 0.12
				var j1 := noise.get_noise_2d(p1.x * 1.7 + li * 9.0, p1.z * 1.7) * 0.12
				var q := [p0 + out * (j0 - in0) + Vector3(0, y0, 0), p1 + out * (j1 - in0) + Vector3(0, y0, 0),
						p1 + out * (j1 * 0.5 - in1) + Vector3(0, y1, 0), p0 + out * (j0 * 0.5 - in1) + Vector3(0, y1, 0)]
				var nn: Vector3 = ((q[2] as Vector3) - (q[0] as Vector3)).cross((q[1] as Vector3) - (q[0] as Vector3)).normalized()
				if nn.dot(out) < 0:
					nn = -nn
				face(q, nn, key, (k % 2) if key in ["stone", "flag"] else (2 if key == "clay" else 1))
		# Stones and roots poking out of the cut face.
		for k in int(len * 0.8):
			var p := a.lerp(b, rng.randf()) + Vector3(0, rng.randf_range(-1.1, -0.3), 0)
			var depth := maxf(0.0, -p.y - 1.2) * 0.9
			rock(Transform3D(Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf_range(0, TAU)), p - out * depth + out * 0.05),
					rng.randf_range(0.12, 0.25), rng.randf_range(0.1, 0.2), "stone", 1.0, 0.6, 5, 1)
		# Grass lip along the open (south, east) edges.
		if e == 1 or e == 2:
			for k in steps * 2:
				var p := a.lerp(b, (k + 0.5) / (steps * 2.0)) - out * 0.12
				_tuft(p)
	# Underside: a rough rock plug so it reads as a chunk from any angle.
	var bot := -2.3
	var inset := (2.3 - 1.2) * 0.9
	face([Vector3(-hx + inset, bot, -hz + inset), Vector3(hx - inset, bot, -hz + inset), Vector3(hx - inset, bot, hz - inset),
			Vector3(-hx + inset, bot, hz - inset)], Vector3.DOWN, "stone", 2)


func _tuft(p: Vector3) -> void:
	var n := rng.randi_range(4, 6)
	for k in n:
		var a := TAU * k / n + rng.randf_range(-0.3, 0.3)
		var h := rng.randf_range(0.12, 0.26)
		var lean := Vector3(cos(a), 0, sin(a)) * h * 0.45
		var side := Vector3(-sin(a), 0, cos(a)) * 0.03
		var base := p + Vector3(cos(a), 0, sin(a)) * 0.03
		var tip := base + Vector3(0, h, 0) + lean
		var nn := (tip - base).cross(side).normalized()
		face([base - side, base + side, tip], nn, "moss" if k % 2 else "leaf", 0)
		face([base + side, base - side, tip], -nn, "moss" if k % 2 else "leaf", 1)


func _in_hole(p: Vector3, pad: float) -> bool:
	for c in HOLE_CELLS:
		var q := Vector2(c[0] * 2.0 - HOLE_MID.x, c[1] * 2.0 - HOLE_MID.y)
		if absf(p.x - q.x) < 1.0 + pad and absf(p.z - q.y) < 1.0 + pad:
			return true
	return false


## Four walls: dry-stone footing, an earth bank leaning in, stones in the bank.
func _walls() -> void:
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
		var along := Vector3.UP.cross(out)
		var door: bool = s[3] == "S"
		muted = style == "c" and s[3] in ["S", "E"]
		_bank(d, half + 0.4 if style == "c" else ceilf((half + 0.5) / TEX_M) * TEX_M, out, along, door)
		for k in int(half * 1.4):
			var u := rng.randf_range(-half + 0.4, half - 0.4)
			if door and absf(u) < 1.9:
				continue
			var y := rng.randf_range(FOOT_H + 0.25, WALL_H - 0.35)
			var p: Vector3 = out * (d + 0.28 - _lean(y) + _bump(u, y, d, out)) + along * u + Vector3(0, y, 0)
			var b := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf_range(0, TAU))
			rock(Transform3D(b, p), rng.randf_range(0.18, 0.32), rng.randf_range(0.14, 0.26), "stone", 1.0, 0.6, 6, 2)
		_footing(d, half, out, along, door)
		muted = false


func _bump(u: float, y: float, d: float, out: Vector3) -> float:
	return noise.get_noise_3d(u * 1.6, y * 2.0, d * 7.0 + out.x * 3.0) * 0.4 + noise.get_noise_3d(u * 5.0, y * 5.0, 40.0 + out.z * 9.0) * 0.07


func _lean(y: float) -> float:
	return LEAN * pow(clampf((y - FOOT_H) / (WALL_H - FOOT_H), 0.0, 1.0), 1.6)


## A lumpy earth bank facing the room, flat faces on a 0.4 m grid.
func _bank(d: float, half: float, out: Vector3, along: Vector3, door: bool) -> void:
	var cols := int(round(half * 2 / GRID))
	var rows := 7
	var grid := []
	for i in cols + 1:
		var u := -half + half * 2 * i / cols
		var col := []
		for j in rows + 1:
			var y := 0.8 + GRID * j   # rows on the texture grid (B)
			var lean := _lean(y)
			if door:
				lean *= clampf((absf(u) - 1.6) / 1.6, 0.0, 1.0)
			var bump := _bump(u, y, d, out)
			col.append(out * (d + 0.1 - lean + bump * (0.4 if y < FOOT_H + 0.1 else 1.0)) + along * u + Vector3(0, y, 0))
		grid.append(col)
	for i in cols:
		for j in rows:
			var a: Vector3 = grid[i][j]
			var b: Vector3 = grid[i + 1][j]
			var c: Vector3 = grid[i + 1][j + 1]
			var e: Vector3 = grid[i][j + 1]
			var nn := (c - a).cross(b - a).normalized()
			if nn.dot(-out) < 0:
				nn = -nn
			var key := "earth"
			var tone := 1
			# Two triangles, so the lumpy grid stays flat-shaded in A.
			var n1 := (c - a).cross(b - a).normalized()
			if n1.dot(-out) < 0:
				n1 = -n1
			var n2 := (e - a).cross(c - a).normalized()
			if n2.dot(-out) < 0:
				n2 = -n2
			if style != "b":
				face([a, b, c], n1, key, tone, "world", 0.3)
				face([a, c, e], n2, key, tone, "world", 0.3)
			else:
				# Smooth normals for the bake: soft light across the lumps.
				face([a, b, c, e], nn, key, tone, "world", 0.3, [],
						[_grid_n(grid, i, j, out), _grid_n(grid, i + 1, j, out), _grid_n(grid, i + 1, j + 1, out), _grid_n(grid, i, j + 1, out)])


## The smooth normal of the bank grid at (i, j), facing the room.
func _grid_n(grid: Array, i: int, j: int, out: Vector3) -> Vector3:
	var i0 := maxi(i - 1, 0)
	var i1 := mini(i + 1, grid.size() - 1)
	var j0 := maxi(j - 1, 0)
	var j1 := mini(j + 1, (grid[0] as Array).size() - 1)
	var du: Vector3 = (grid[i1][j] as Vector3) - (grid[i0][j] as Vector3)
	var dv: Vector3 = (grid[i][j1] as Vector3) - (grid[i][j0] as Vector3)
	var nn := du.cross(dv).normalized()
	return nn if nn.dot(-out) >= 0 else -nn


## Courses of flat stones, faces flush with the inside of the wall.
func _footing(d: float, half: float, out: Vector3, along: Vector3, door: bool) -> void:
	var y := 0.0
	var basis := Basis(along, Vector3.UP, out)
	while y < FOOT_H - 0.05:
		var h := minf(rng.randf_range(0.14, 0.24), FOOT_H - y)
		var u := -half - rng.randf_range(0.0, 0.4)
		while u < half + 0.4:
			var len := rng.randf_range(0.35, 0.8)
			var mid := u + len / 2.0
			if not (door and absf(mid) < 1.0):
				var inset := rng.randf_range(-0.05, 0.04)
				var c := out * (d + 0.2 + inset) + along * mid + Vector3(0, y + h / 2.0, 0)
				var tone := rng.randi_range(0, 2)
				box(Transform3D(basis.rotated(Vector3.UP, rng.randf_range(-0.04, 0.04)), c),
						Vector3(len - 0.03, h - 0.02, 0.4), "moss" if rng.randf() < 0.1 else "stone", tone, ["+z", "-y"], "")
			u += len
		y += h


## Posts, wall plates, cross beams, plank ceiling (seen from below), roots.
func _timber() -> void:
	for side: int in [-1, 1]:
		for z: float in POST_Z:
			var p := Vector3(side * POST_X, 0, z)
			rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), PLATE_Y, 0.17, "wood", 1.0, 0.9, 6, 2, "long")
			# A flat stone footing under each post.
			rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p - Vector3(0, 0.05, 0)), 0.14, 0.3, "stone", 1.0, 0.8, 6, 1)
			shadow_round(p, 0.3, 0.35)
		box(Transform3D(Basis.IDENTITY, Vector3(side * POST_X, PLATE_Y + 0.12, 0)), Vector3(0.28, 0.24, L + 0.6), "wood_dark", 1)
	muted = style == "c"   # the diorama is open above: no beams, ceiling or roots
	for z: float in [-8.0] + POST_Z + [8.0]:
		var sag := Basis(Vector3.BACK, rng.randf_range(-0.012, 0.012))
		box(Transform3D(sag, Vector3(0, BEAM_Y + 0.11, z)), Vector3(W - 0.4, 0.24, 0.3), "wood_dark", rng.randi_range(0, 1))
	# Ceiling planks, along z, cut every 1.4 m (B keeps texture size).
	var x := -W / 2.0 + 0.2
	while x < W / 2.0 - 0.2:
		var w := rng.randf_range(0.24, 0.36)
		var y := CEIL_Y + rng.randf_range(-0.02, 0.02)
		var tone := rng.randi_range(1, 3)
		var z := -L / 2.0 - 0.3
		var seg := 1.4 if style == "b" else L + 0.6
		while z < L / 2.0 + 0.3 - 0.01:
			var z2 := minf(z + seg, L / 2.0 + 0.3)
			face([Vector3(x, y, z), Vector3(x + w - 0.025, y, z), Vector3(x + w - 0.025, y, z2), Vector3(x, y, z2)], Vector3.DOWN, "wood", tone, "long")
			z = z2
		x += w
	# Roots through the planks, mostly near the walls.
	for i in 30:
		var rx := rng.randf_range(-W / 2.0 + 0.8, W / 2.0 - 0.8)
		if rng.randf() < 0.6:
			rx = signf(rx) * rng.randf_range(5.5, W / 2.0 - 0.9)
		var rz := rng.randf_range(-L / 2.0 + 0.8, L / 2.0 - 0.8)
		var b := Basis(Vector3.RIGHT, PI + rng.randf_range(-0.35, 0.35)).rotated(Vector3.UP, rng.randf_range(0, TAU))
		rock(Transform3D(b, Vector3(rx, CEIL_Y + 0.02, rz)), rng.randf_range(0.3, 1.0), rng.randf_range(0.025, 0.05), "root", 1.0, 0.15, 4, 2, "long")
	muted = false


## The doorway: two uprights and a lintel, dark passage beyond, torch poles.
func _entrance() -> void:
	var z := L / 2.0 - 0.1
	rock(Transform3D(Basis.IDENTITY, Vector3(-1.25, 0, z)), 2.3, 0.42, "stone", 0.7, 0.8, 6)
	rock(Transform3D(Basis.IDENTITY, Vector3(1.25, 0, z)), 2.25, 0.42, "stone", 0.7, 0.8, 6)
	box(Transform3D(Basis(Vector3.BACK, 0.03), Vector3(0, 2.45, z)), Vector3(3.4, 0.45, 0.7), "stone", 1, [], "")
	if style != "c":
		face([Vector3(-1.0, 0, z + 0.3), Vector3(1.0, 0, z + 0.3), Vector3(1.0, 2.3, z + 0.3), Vector3(-1.0, 2.3, z + 0.3)], Vector3.FORWARD, "dark", 2)
	# Standing torch poles either side of the door.
	for sx: float in [-1.9, 1.9]:
		var base := Vector3(sx, 0, L / 2.0 - 0.8)
		rock(Transform3D(Basis.IDENTITY, base), 0.12, 0.22, "stone", 1.0, 0.7, 6, 1)
		lathe(Transform3D(Basis.IDENTITY, base), [Vector2(0.05, 0.0), Vector2(0.04, 1.35), Vector2(0.0, 1.36)], "wood_dark", 5, [], false)
		lathe(Transform3D(Basis.IDENTITY, base + Vector3(0, 1.3, 0)), [Vector2(0.04, 0.0), Vector2(0.13, 0.22), Vector2(0.15, 0.27), Vector2(0.0, 0.27)], "iron", 6)
		_coals(base + Vector3(0, 1.55, 0), 0.11)
		flame(base + Vector3(0, 1.55, 0), 0.42, 0.24, 0.85)
		pool(base, 2.6, Color(1.0, 0.5, 0.2, 0.32))
		shadow_round(base, 0.25, 0.3)


func _coals(p: Vector3, r: float) -> void:
	for i in 4:
		var a := TAU * i / 4.0 + rng.randf()
		blob(Transform3D(Basis.IDENTITY, p + Vector3(cos(a) * r * 0.5, 0, sin(a) * r * 0.5)), r * 0.45, "ember", 0.6, 5)


## A longhouse hearth in the middle: a ring of stones, logs, embers, flames.
func _hearth() -> void:
	var c := Vector3(-1.0, 0, -3.0)
	for i in 11:
		var a := TAU * i / 11.0
		rock(Transform3D(Basis(Vector3.UP, a), c + Vector3(cos(a) * 0.95, -0.02, sin(a) * 0.7)), rng.randf_range(0.18, 0.28), 0.22, "stone", 1.0, 0.6, 6, 2)
	# Ash bed and glowing embers.
	face([c + Vector3(-0.75, 0.02, -0.5), c + Vector3(0.75, 0.02, -0.5), c + Vector3(0.75, 0.02, 0.5), c + Vector3(-0.75, 0.02, 0.5)], Vector3.UP, "paint_black", 2)
	for i in 9:
		blob(Transform3D(Basis.IDENTITY, c + Vector3(rng.randf_range(-0.5, 0.5), 0.04, rng.randf_range(-0.3, 0.3))), rng.randf_range(0.05, 0.09), "ember", 0.5, 5)
	# Logs in a tent.
	for i in 5:
		var a := TAU * i / 5.0 + 0.3
		var foot := c + Vector3(cos(a) * 0.55, 0.05, sin(a) * 0.4)
		var top := c + Vector3(0, 0.5, 0)
		var dir := (top - foot)
		var xf := Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), (foot + top) / 2.0)
		box(xf, Vector3(0.11, 0.11, dir.length() + 0.1), "wood_dark", 2)
	flame(c + Vector3(0, 0.08, 0), 0.75, 0.55, 0.0)
	flame(c + Vector3(0.22, 0.05, 0.1), 0.5, 0.3, 0.0)
	flame(c + Vector3(-0.2, 0.05, -0.08), 0.55, 0.34, 0.0)
	halo(c + Vector3(0, 0.45, 0), 1.9, Color(1.0, 0.5, 0.15, 0.5))
	pool(c, 4.5, Color(1.0, 0.45, 0.15, 0.25))
	# A cauldron on a tripod beside it.
	var k := c + Vector3(1.35, 0, 0.55)
	for i in 3:
		var a := TAU * i / 3.0
		var foot := k + Vector3(cos(a) * 0.4, 0, sin(a) * 0.4)
		var top := k + Vector3(0, 0.95, 0)
		var dir := top - foot
		box(Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), (foot + top) / 2.0), Vector3(0.04, 0.04, dir.length()), "iron", 2)
	lathe(Transform3D(Basis.IDENTITY, k + Vector3(0, 0.22, 0)), [Vector2(0.0, 0.0), Vector2(0.18, 0.04), Vector2(0.27, 0.2), Vector2(0.24, 0.36), Vector2(0.26, 0.38)], "iron", 8)
	shadow_round(c, 1.0, 0.25)
	shadow_round(k, 0.4, 0.35)
	# A log bench by the fire.
	var bxf := Transform3D(Basis(Vector3.UP, 0.25), c + Vector3(-0.6, 0.2, -1.45))
	box(bxf, Vector3(1.6, 0.16, 0.36), "wood", 1)
	for sx: float in [-0.6, 0.6]:
		box(bxf * Transform3D(Basis.IDENTITY, Vector3(sx, -0.12, 0)), Vector3(0.18, 0.2, 0.3), "wood_dark", 2)
	shadow_box(c + Vector3(-0.6, 0, -1.45), Vector2(0.8, 0.2), 0.4)


## The north wall: the burial longship (shields along its side, a dragon
## prow), purple wisps of corruption above it.
func _grave() -> void:
	var c := Vector3(-3.2, 0.42, -6.9)
	_hull(Transform3D(Basis.IDENTITY, c), 6.4, 2.0, 0.85)
	var shield_keys := [["paint_red", "paint_cream"], ["paint_black", "paint_cream"], ["paint_blue", "paint_cream"], ["paint_red", "paint_black"]]
	for i in 6:
		var x := -2.2 + i * 0.88
		var ks: Array = shield_keys[i % shield_keys.size()]
		_shield(Transform3D(Basis(Vector3.RIGHT, -0.15), c + Vector3(x, 0.26, 0.98)), 0.33, ks[0], ks[1])
	# Stones round the ship and treasure inside it.
	for i in 18:
		var a := TAU * i / 18.0
		var p := c + Vector3(cos(a) * 3.8, -0.42, sin(a) * 1.4)
		if p.z < -L / 2.0 + 0.5:
			continue
		rock(Transform3D(Basis(Vector3.UP, a), p), rng.randf_range(0.2, 0.36), 0.24, "stone", 1.0, 0.6, 6, 2)
	for i in 14:
		var p := c + Vector3(rng.randf_range(-1.6, 1.6), 0.08, rng.randf_range(-0.35, 0.35))
		lathe(Transform3D(Basis(Vector3.RIGHT, rng.randf_range(-0.3, 0.3)), p), [Vector2(0.0, 0.0), Vector2(0.06, 0.0), Vector2(0.06, 0.015), Vector2(0.0, 0.015)], "gold", 6)
	lathe(Transform3D(Basis.IDENTITY, c + Vector3(0.3, -0.05, 0)), [Vector2(0.0, 0.0), Vector2(0.45, 0.02), Vector2(0.3, 0.18), Vector2(0.0, 0.24)], "gold", 7, [], false)
	shadow_box(c, Vector2(3.2, 1.0), 0.6)


func _hull(xf: Transform3D, length: float, width: float, depth: float) -> void:
	var stations := 14
	var around := 5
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
			var nn := (c - a).cross(b - a).normalized()
			if nn.dot(Vector3(0, mid.y - 0.2, mid.z)) < 0:
				nn = -nn
			var tone := 1 + (j % 2)
			face([xf * a, xf * b, xf * c, xf * d], (xf.basis * nn).normalized(), "wood", tone, "long")
			face([xf * a, xf * b, xf * c, xf * d], (xf.basis * -nn).normalized(), "wood_dark", 2, "long")
	for side: int in [0, around]:
		for i in stations:
			var a: Vector3 = outer[i][side]
			var b: Vector3 = outer[i + 1][side]
			var dir := b - a
			box(xf * Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), (a + b) / 2.0), Vector3(0.09, 0.08, dir.length() + 0.02), "wood_dark", 1)
	# Prow (a dragon head) and a curling stern.
	for end: int in [-1, 1]:
		var base := Vector3(end * length / 2.0, 0.4, 0)
		var last := base
		var steps := 9
		for k in steps:
			var a := k / float(steps - 1) * PI * (0.75 if end == -1 else 1.05)
			var r := 0.75 - k * 0.04
			var p := base + Vector3(end * sin(a) * r * 0.6, (1.0 - cos(a)) * r + k * 0.06, 0)
			box(xf * Transform3D(Basis(Vector3.BACK, -end * a), p), Vector3(0.15, 0.25, 0.13 - k * 0.006), "wood_dark", 1)
			last = p
		if end == -1:
			# Dragon head: a snout box, jaw, eyes and horns.
			var hx := xf * Transform3D(Basis(Vector3.BACK, 0.35), last + Vector3(-0.12, 0.1, 0))
			box(hx, Vector3(0.42, 0.18, 0.18), "wood_dark", 0)
			box(hx * Transform3D(Basis(Vector3.BACK, -0.35), Vector3(-0.1, -0.12, 0)), Vector3(0.32, 0.06, 0.14), "paint_red", 1)
			for sz: float in [-0.095, 0.095]:
				box(hx * Transform3D(Basis.IDENTITY, Vector3(0.05, 0.05, sz)), Vector3(0.05, 0.04, 0.01), "rune_glow", 1)
				var horn := hx * Transform3D(Basis(Vector3.BACK, -0.9), Vector3(0.2, 0.12, sz * 0.8))
				rock(horn, 0.22, 0.03, "bone", 1.0, 0.1, 4, 1)


## A round shield facing +z: quartered paint, a rim, an iron boss.
func _shield(xf: Transform3D, r: float, a: String, b: String) -> void:
	var sides := 12
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var p0 := Vector3(cos(a0) * r, sin(a0) * r, 0)
		var p1 := Vector3(cos(a1) * r, sin(a1) * r, 0)
		var nrm := (xf.basis * Vector3.BACK).normalized()
		face([xf * Vector3.ZERO, xf * (p0 * 0.86), xf * (p1 * 0.86)], nrm, a if (s / 3) % 2 == 0 else b, 1)
		face([xf * (p0 * 0.86), xf * (p1 * 0.86), xf * p1, xf * p0], nrm, "iron", 1)
	lathe(xf * Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(0, 0, 0.0)), [Vector2(0.09, 0.0), Vector2(0.08, -0.04), Vector2(0.0, -0.07)], "iron", 6, [], false)


## The hero corner (north-east): a big carved runestone with glowing runes,
## an altar with candles, a skull and bones, urns, corruption mushrooms.
func _runestone_corner() -> void:
	var rs := Vector3(7.3, 0, -7.2)
	var rxf := Transform3D(Basis(Vector3.UP, -0.55), rs)
	rock(rxf, 2.9, 0.62, "rune", 0.4, 0.7, 7, 4)
	# Runes: a serpent band (short glowing bars) on the face towards the room.
	var face_n := (rxf.basis * Vector3.BACK).normalized()
	for k in 18:
		var t := k / 17.0
		var y := 0.55 + t * 1.75
		var x := sin(t * TAU * 1.2) * 0.22
		var p := rxf * Vector3(x, y, 0.255 - t * 0.03)
		var b := Basis.looking_at(-face_n, Vector3.UP).rotated(face_n, rng.randf_range(-0.6, 0.6))
		box(Transform3D(b, p), Vector3(0.04, 0.13, 0.02), "rune_glow", 1)
	halo(rxf * Vector3(0, 1.4, 0.4), 1.8, Color(0.4, 1.0, 0.3, 0.12), 2)
	shadow_round(rs, 0.8, 0.5)
	# Altar: a slab on two stones, candles, a skull, a bowl.
	var al := Vector3(4.6, 0, -7.5)
	rock(Transform3D(Basis.IDENTITY, al + Vector3(-0.55, 0, 0)), 0.62, 0.22, "stone", 0.8, 0.9, 5, 2)
	rock(Transform3D(Basis.IDENTITY, al + Vector3(0.55, 0, 0)), 0.62, 0.22, "stone", 0.8, 0.9, 5, 2)
	box(Transform3D(Basis(Vector3.UP, 0.03), al + Vector3(0, 0.7, 0)), Vector3(1.6, 0.14, 0.62), "flag", 1, [], "")
	for i in 7:
		var p := al + Vector3(rng.randf_range(-0.7, 0.7), 0.77, rng.randf_range(-0.2, 0.2))
		var h := rng.randf_range(0.08, 0.22)
		lathe(Transform3D(Basis.IDENTITY, p), [Vector2(0.03, 0.0), Vector2(0.03, h), Vector2(0.0, h + 0.005)], "wax", 5, [], false)
		flame(p + Vector3(0, h, 0), 0.07, 0.035, 0.22)
	_skull(Transform3D(Basis(Vector3.UP, 0.5), al + Vector3(0.15, 0.86, 0.05)), 0.09)
	lathe(Transform3D(Basis.IDENTITY, al + Vector3(-0.35, 0.77, 0.08)), [Vector2(0.0, 0.0), Vector2(0.1, 0.01), Vector2(0.14, 0.08), Vector2(0.12, 0.09)], "gold", 7)
	shadow_box(al, Vector2(0.8, 0.35), 0.5)
	# Bones scattered below.
	for i in 6:
		var p := al + Vector3(rng.randf_range(-1.2, 1.2), 0.03, rng.randf_range(0.3, 0.9))
		box(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), Vector3(0.32, 0.04, 0.05), "bone", 1)
	_skull(Transform3D(Basis(Vector3.UP, 2.2).rotated(Vector3.RIGHT, 0.3), al + Vector3(-0.9, 0.09, 0.6)), 0.09)
	# Urns with painted bands.
	var prof := [Vector2(0.1, 0), Vector2(0.2, 0.08), Vector2(0.26, 0.25), Vector2(0.22, 0.42), Vector2(0.12, 0.5), Vector2(0.14, 0.56)]
	for p: Vector3 in [Vector3(2.9, 0, -7.6), Vector3(3.45, 0, -7.9), Vector3(8.7, 0, -5.0), Vector3(8.4, 0, -4.4)]:
		var sc := rng.randf_range(0.8, 1.2)
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * sc), p), prof, "clay", 8, ["", "", "paint_black", "", "clay"])
		shadow_round(p, 0.28 * sc, 0.45)
	# Corruption: clusters of glowing mushrooms round the runestone's foot.
	for i in 16:
		var a := rng.randf_range(-PI, PI)
		var p := rs + Vector3(cos(a) * rng.randf_range(0.7, 1.6), 0, sin(a) * rng.randf_range(0.6, 1.2))
		if absf(p.x) > W / 2.0 - 0.3 or absf(p.z) > L / 2.0 - 0.3:
			continue
		_mushroom(p, rng.randf_range(0.07, 0.16))
	for i in 8:
		var p := Vector3(rng.randf_range(-6.0, -0.5), 0, rng.randf_range(-8.0, -5.7))
		_mushroom(p, rng.randf_range(0.05, 0.11))


func _mushroom(p: Vector3, s: float) -> void:
	lathe(Transform3D(Basis(Vector3.FORWARD, rng.randf_range(-0.2, 0.2)), p), [Vector2(s * 0.3, 0.0), Vector2(s * 0.22, s * 1.3), Vector2(0.0, s * 1.32)], "stem", 5, [], false)
	blob(Transform3D(Basis.IDENTITY, p + Vector3(0, s * 1.3, 0)), s * 0.85, "cap_glow", 0.55, 6)
	if s > 0.12:
		halo(p + Vector3(0, s * 1.4, 0), s * 5.0, Color(0.5, 1.0, 0.35, 0.3), 2)


func _skull(xf: Transform3D, r: float) -> void:
	blob(xf, r, "bone", 0.95, 6)
	box(xf * Transform3D(Basis.IDENTITY, Vector3(0, -r * 0.7, r * 0.35)), Vector3(r * 1.1, r * 0.5, r * 0.8), "bone", 2)
	for sx: float in [-0.38, 0.38]:
		box(xf * Transform3D(Basis.IDENTITY, Vector3(sx * r, -r * 0.05, r * 0.82)), Vector3(r * 0.38, r * 0.34, r * 0.1), "dark", 1)


## North-west corner: the store. Barrels, crates, a chest spilling coins, sacks.
func _store_corner() -> void:
	var barrel := [Vector2(0.27, 0.0), Vector2(0.32, 0.2), Vector2(0.34, 0.42), Vector2(0.32, 0.64), Vector2(0.27, 0.84)]
	var bands := ["iron", "wood", "wood", "iron"]
	for p: Vector3 in [Vector3(-8.5, 0, -7.6), Vector3(-7.75, 0, -7.85), Vector3(-8.55, 0, -6.85)]:
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), barrel, "wood", 8, bands)
		shadow_round(p, 0.36, 0.5)
	# One barrel on its side, one stacked.
	lathe(Transform3D(Basis(Vector3.UP, rng.randf()), Vector3(-8.15, 0.84, -7.35)), barrel, "wood", 8, bands)
	lathe(Transform3D(Basis(Vector3.FORWARD, PI / 2.0).rotated(Vector3.UP, 0.4), Vector3(-6.4, 0.34, -7.9)), barrel, "wood", 8, bands)
	shadow_round(Vector3(-6.0, 0, -7.6), 0.5, 0.45)
	# Crates.
	for c in [[Vector3(-8.55, 0.3, -5.6), 0.6, 0.1], [Vector3(-8.5, 0.82, -5.55), 0.44, 0.5], [Vector3(-7.8, 0.25, -5.0), 0.5, -0.3]]:
		var xf := Transform3D(Basis(Vector3.UP, c[2]), c[0])
		_crate(xf, c[1])
		shadow_box(Vector3(c[0].x, 0, c[0].z), Vector2(c[1] * 0.55, c[1] * 0.55), 0.5)
	# A chest, lid open, coins spilling.
	var ch := Vector3(-6.6, 0, -6.6)
	var cxf := Transform3D(Basis(Vector3.UP, 0.35), ch + Vector3(0, 0.25, 0))
	box(cxf, Vector3(0.8, 0.5, 0.5), "wood", 1, [], "long")
	for sx: float in [-0.3, 0.3]:
		box(cxf * Transform3D(Basis.IDENTITY, Vector3(sx, 0, 0)), Vector3(0.06, 0.52, 0.52), "iron", 1)
	var lid := cxf * Transform3D(Basis(Vector3.RIGHT, -1.9), Vector3(0, 0.25, -0.25)) * Transform3D(Basis.IDENTITY, Vector3(0, 0.0, 0.25))
	box(lid, Vector3(0.8, 0.08, 0.5), "wood", 0, [], "long")
	box(cxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.2, 0)), Vector3(0.72, 0.1, 0.42), "gold", 1)
	for i in 22:
		var p := ch + Vector3(rng.randf_range(-0.3, 0.6), 0.01, rng.randf_range(0.25, 0.9))
		lathe(Transform3D(Basis(Vector3.RIGHT, rng.randf_range(-0.2, 0.2)), p), [Vector2(0.0, 0.0), Vector2(0.05, 0.0), Vector2(0.05, 0.012), Vector2(0.0, 0.012)], "gold", 6)
	shadow_box(ch, Vector2(0.45, 0.3), 0.55)
	# Sacks.
	for p: Vector3 in [Vector3(-7.0, 0, -7.9), Vector3(-5.6, 0, -8.0)]:
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), [Vector2(0.24, 0.0), Vector2(0.3, 0.12), Vector2(0.27, 0.36), Vector2(0.12, 0.5), Vector2(0.06, 0.56), Vector2(0.1, 0.62)], "sack", 7)
		shadow_round(p, 0.32, 0.45)


func _crate(xf: Transform3D, s: float) -> void:
	box(xf, Vector3(s, s, s) * 0.96, "wood", 1, [], "long")
	# Corner battens.
	for ax in [Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, -1)]:
		box(xf * Transform3D(Basis.IDENTITY, ax * s * 0.47), Vector3(0.06, s, 0.06), "wood_dark", 1)
	for y: float in [-0.47, 0.47]:
		box(xf * Transform3D(Basis.IDENTITY, Vector3(0, y * s, 0)), Vector3(s * 1.0, 0.05, s * 1.0), "wood_dark", 2, ["-y"] if y < 0 else [])


## A torch on a post: bracket, stick, iron cup, coals, flame (`p` the flame's
## foot, `f` the way it faces).
func _wall_torch(p: Vector3, f: Vector3) -> void:
	var b := Basis.looking_at(-f, Vector3.UP)   # +z faces the room
	var post_face := p - f * 0.12 - Vector3(0, 0.55, 0)
	box(Transform3D(b, post_face), Vector3(0.1, 0.08, 0.16), "iron", 1)
	var tilt := b * Basis(Vector3.RIGHT, 0.32)
	box(Transform3D(tilt, post_face + f * 0.06 + Vector3(0, 0.24, 0)), Vector3(0.06, 0.5, 0.06), "wood_dark", 1)
	lathe(Transform3D(Basis.IDENTITY, p - Vector3(0, 0.12, 0)), [Vector2(0.03, 0.0), Vector2(0.11, 0.12), Vector2(0.12, 0.14), Vector2(0.0, 0.14)], "iron", 6)
	_coals(p + Vector3(0, 0.02, 0), 0.08)
	flame(p, 0.4, 0.22, 0.8)
	pool(Vector3(p.x, 0, p.z) + f * 1.0, 3.2, Color(1.0, 0.5, 0.2, 0.28))


## West wall: shields on the posts, a weapon rack, a bench with a fur.
func _west_wall() -> void:
	var cols := [["paint_blue", "paint_cream"], ["paint_red", "paint_black"], ["paint_cream", "paint_red"], ["paint_black", "paint_cream"]]
	for i in POST_Z.size():
		var z: float = POST_Z[i]
		var ks: Array = cols[i]
		_shield(Transform3D(Basis(Vector3.UP, PI / 2.0).rotated(Vector3.FORWARD, 0.0), Vector3(-POST_X + 0.22, 2.5, z)), 0.34, ks[0], ks[1])
	# Torch brackets on the posts (the ones in _torch_spots).
	for t in _torch_spots().slice(0, 4):
		_wall_torch(t[0], t[1])
	# Weapon rack: two uprights, a rail, spears and an axe.
	var rk := Vector3(-8.7, 0, 0.0)
	for dz: float in [-0.7, 0.7]:
		box(Transform3D(Basis.IDENTITY, rk + Vector3(0.1, 0.8, dz)), Vector3(0.1, 1.6, 0.1), "wood_dark", 1)
	box(Transform3D(Basis.IDENTITY, rk + Vector3(0.1, 1.45, 0)), Vector3(0.1, 0.08, 1.6), "wood_dark", 1)
	box(Transform3D(Basis.IDENTITY, rk + Vector3(0.1, 0.4, 0)), Vector3(0.1, 0.08, 1.6), "wood_dark", 1)
	for i in 4:
		var z := -0.5 + i * 0.33
		var lean := Basis(Vector3.FORWARD, -0.12)
		var sxf := Transform3D(lean, rk + Vector3(0.28, 1.0, z))
		box(sxf, Vector3(0.04, 2.0, 0.04), "wood", 1)
		rock(sxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.98, 0)), 0.26, 0.05, "iron", 0.3, 0.05, 4, 1)
	var axf := Transform3D(Basis(Vector3.FORWARD, -0.1), rk + Vector3(0.3, 0.75, 0.62))
	box(axf, Vector3(0.05, 1.3, 0.05), "wood", 0)
	box(axf * Transform3D(Basis.IDENTITY, Vector3(0, 0.55, 0.12)), Vector3(0.03, 0.26, 0.24), "iron", 0)
	shadow_box(rk + Vector3(0.2, 0, 0), Vector2(0.25, 0.8), 0.45)
	# Bench with a fur thrown over it.
	var bn := Vector3(-8.0, 0, 3.8)
	var bxf := Transform3D(Basis.IDENTITY, bn + Vector3(0, 0.42, 0))
	box(bxf, Vector3(0.45, 0.08, 1.7), "wood", 1)
	for dz: float in [-0.65, 0.65]:
		box(bxf * Transform3D(Basis.IDENTITY, Vector3(0, -0.22, dz)), Vector3(0.38, 0.4, 0.08), "wood_dark", 1)
	var fur := []
	for i in 5:
		var z := -0.55 + i * 0.27
		var y := 0.47 + sin(i * 1.7) * 0.02
		fur.append([Vector3(-0.32, y - 0.2, z), Vector3(-0.24, y, z), Vector3(0.24, y, z), Vector3(0.3, y - 0.22, z)])
	for i in fur.size() - 1:
		for k in 3:
			var a: Vector3 = bn + fur[i][k]
			var b: Vector3 = bn + fur[i][k + 1]
			var c: Vector3 = bn + fur[i + 1][k + 1]
			var d: Vector3 = bn + fur[i + 1][k]
			var nn := (c - a).cross(b - a).normalized()
			if nn.y < 0:
				nn = -nn
			face([a, b, c, d], nn, "fur", 1 + (k % 2))
	shadow_box(bn, Vector2(0.3, 0.9), 0.45)


## East wall: a banner on the beam, firewood, barrels, more urns.
func _east_wall() -> void:
	# Banners hang from the wall plates, between the posts.
	_banner(Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(POST_X - 0.45, PLATE_Y - 0.05, -4.0)), 1.0, 1.75)
	_banner(Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(-POST_X + 0.45, PLATE_Y - 0.05, 4.0 - 2.0)), 1.0, 1.75)
	# Firewood stack against the wall.
	var fw := Vector3(8.6, 0, 3.6)
	for row in 4:
		for k in 6 - row:
			var p := fw + Vector3(0, 0.08 + row * 0.15, -0.4 + k * 0.16 + row * 0.08)
			lathe(Transform3D(Basis(Vector3.FORWARD, PI / 2.0).rotated(Vector3.UP, rng.randf_range(-0.05, 0.05)), p + Vector3(0.4, 0, 0)), [Vector2(0.075, 0.0), Vector2(0.075, 0.8), Vector2(0.0, 0.8)], "wood", 5, ["wood_dark"], true)
	shadow_box(fw, Vector2(0.45, 0.6), 0.5)
	# Barrels by the east wall.
	var barrel := [Vector2(0.27, 0.0), Vector2(0.32, 0.2), Vector2(0.34, 0.42), Vector2(0.32, 0.64), Vector2(0.27, 0.84)]
	for p: Vector3 in [Vector3(8.55, 0, 0.3), Vector3(8.6, 0, -0.45)]:
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), barrel, "wood", 8, ["iron", "wood", "wood", "iron"])
		shadow_round(p, 0.36, 0.5)
	# A lantern hanging from the beam over the hole's middle.
	muted = style == "c"
	_hanging_lantern(Vector3(1.0, BEAM_Y, 2.0))
	muted = false


## A cloth banner under `xf` (hangs down from its origin, faces +z).
func _banner(xf: Transform3D, w: float, h: float) -> void:
	var top := Vector3.ZERO
	box(xf * Transform3D(Basis.IDENTITY, Vector3(0, -0.06, 0.2)), Vector3(w + 0.3, 0.05, 0.05), "wood_dark", 1)
	var rows := 6
	var colsn := 4
	var pts := []
	for j in rows + 1:
		var row := []
		var y := -h * j / rows
		for i in colsn + 1:
			var x := -w / 2.0 + w * i / colsn
			var wave := sin(i * 1.6 + j * 0.5) * 0.04 * (j / float(rows))
			row.append(xf * (top + Vector3(x, y - 0.08, 0.22 + wave)))
		pts.append(row)
	for j in rows:
		for i in colsn:
			var a: Vector3 = pts[j][i]
			var b: Vector3 = pts[j][i + 1]
			var c: Vector3 = pts[j + 1][i + 1]
			var d: Vector3 = pts[j + 1][i]
			var nn := (b - a).cross(d - a).normalized()
			var uv := [Vector2(float(i) / colsn, float(j) / rows), Vector2(float(i + 1) / colsn, float(j) / rows),
					Vector2(float(i + 1) / colsn, float(j + 1) / rows), Vector2(float(i) / colsn, float(j + 1) / rows)]
			if style == "b":
				# The painted cloth has its own gold borders.
				face([a, b, c, d], nn, "cloth", 1, "", 0.0, uv)
			else:
				var key := "gold" if j == 0 or j == rows - 1 else "cloth"
				if j == 2 and (i == 1 or i == 2):
					key = "paint_cream"   # the knot emblem
				face([a, b, c, d], nn, key, 1 + (i % 2), "", 0.0, uv)
			face([a, b, c, d], -nn, "cloth", 2, "", 0.0, uv)
	# A pointed tail.
	var last: Array = pts[rows]
	var tip: Vector3 = (last[0] + last[colsn]) / 2.0 + Vector3(0, -0.3, 0)
	var fwd := (xf.basis * Vector3.BACK).normalized()
	face([last[0], last[colsn], tip], fwd, "gold", 1)
	face([last[0], last[colsn], tip], -fwd, "cloth", 2)


func _hanging_lantern(top: Vector3) -> void:
	var p := top + Vector3(0, -1.05, 0)
	box(Transform3D(Basis.IDENTITY, (top + p) / 2.0 + Vector3(0, 0.15, 0)), Vector3(0.02, top.y - p.y - 0.3, 0.02), "iron", 2)
	lathe(Transform3D(Basis.IDENTITY, p - Vector3(0, 0.2, 0)), [Vector2(0.0, 0.0), Vector2(0.12, 0.02), Vector2(0.13, 0.05)], "iron", 6, [], false)
	for i in 4:
		var a := TAU * i / 4.0 + PI / 4.0
		box(Transform3D(Basis.IDENTITY, p + Vector3(cos(a) * 0.11, -0.05, sin(a) * 0.11)), Vector3(0.02, 0.3, 0.02), "iron", 1)
	lathe(Transform3D(Basis.IDENTITY, p + Vector3(0, 0.1, 0)), [Vector2(0.14, 0.0), Vector2(0.0, 0.16)], "iron", 6, [], false)
	flame(p - Vector3(0, 0.18, 0), 0.16, 0.08, 0.55)
	lights.append([p, Color(1.0, 0.6, 0.25), 0.9, 4.0])


## South-east: a weapon of a troll (a huge club), sacks and a cart wheel.
func _south_corner() -> void:
	var c := Vector3(7.4, 0, 7.0)
	var wxf := Transform3D(Basis(Vector3.RIGHT, PI / 2.0 - 0.25).rotated(Vector3.UP, -0.6), c + Vector3(0.8, 0.62, 0.45))
	lathe(wxf, [Vector2(0.0, -0.06), Vector2(0.6, -0.06), Vector2(0.6, 0.06), Vector2(0.0, 0.06)], "wood", 10, [], false)
	lathe(wxf, [Vector2(0.48, -0.065), Vector2(0.62, -0.065), Vector2(0.62, 0.065), Vector2(0.48, 0.065)], "iron", 10, [], false)
	for i in 6:
		var a := TAU * i / 6.0
		box(wxf * Transform3D(Basis(Vector3.UP, a), Vector3(cos(a) * 0.25, 0, -sin(a) * 0.25)), Vector3(0.5, 0.07, 0.05), "wood_dark", 1)
	for p: Vector3 in [Vector3(6.6, 0, 7.6), Vector3(7.1, 0, 7.9), Vector3(5.9, 0, 7.9)]:
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), [Vector2(0.24, 0.0), Vector2(0.3, 0.12), Vector2(0.27, 0.36), Vector2(0.12, 0.5), Vector2(0.06, 0.56), Vector2(0.1, 0.62)], "sack", 7)
		shadow_round(p, 0.32, 0.45)
	# A troll's club leaning on the wall.
	var club := Transform3D(Basis(Vector3.RIGHT, -0.35), Vector3(4.3, 0, 8.1))
	lathe(club, [Vector2(0.05, 0.0), Vector2(0.06, 0.6), Vector2(0.16, 1.1), Vector2(0.18, 1.35), Vector2(0.0, 1.5)], "wood", 6)
	for k in 5:
		var a := TAU * k / 5.0
		rock(club * Transform3D(Basis(Vector3.FORWARD, PI / 2.0).rotated(Vector3.UP, a), Vector3(cos(a) * 0.15, 1.2, sin(a) * 0.15)), 0.1, 0.03, "iron", 1.0, 0.1, 4, 1)
	shadow_round(Vector3(4.3, 0, 8.0), 0.25, 0.4)
	# SW corner: a grave mound with a sword.
	var gm := Vector3(-7.6, 0, 7.4)
	rock(Transform3D(Basis(Vector3.UP, 0.4), gm), 0.35, 0.8, "earth", 0.7, 0.5, 8, 2)
	var sw := Transform3D(Basis(Vector3.FORWARD, 0.08), gm + Vector3(0.1, 0.55, 0))
	box(sw, Vector3(0.07, 0.9, 0.015), "iron", 0)
	box(sw * Transform3D(Basis.IDENTITY, Vector3(0, 0.5, 0)), Vector3(0.3, 0.05, 0.05), "gold", 1)
	box(sw * Transform3D(Basis.IDENTITY, Vector3(0, 0.63, 0)), Vector3(0.04, 0.22, 0.04), "wood_dark", 1)
	shadow_round(gm, 0.8, 0.35)


## Wisps of corruption: glowing low-poly balls with halos.
func _wisps() -> void:
	var spots := [[Vector3(6.2, 1.9, -6.6), "glow_green"], [Vector3(7.9, 2.5, -6.0), "glow_green"],
			[Vector3(5.6, 1.4, -5.6), "glow_green"], [Vector3(-2.9, 1.7, -6.6), "glow_purple"],
			[Vector3(-4.6, 2.2, -7.2), "glow_purple"], [Vector3(-1.2, 1.3, -7.4), "glow_purple"]]
	for s in spots:
		var p: Vector3 = s[0]
		blob(Transform3D(Basis(Vector3.UP, rng.randf()), p), 0.07, s[1], 1.0, 5)
		var col := Color(0.5, 1.0, 0.35, 0.6) if s[1] == "glow_green" else Color(0.7, 0.35, 1.0, 0.6)
		halo(p, 0.75, col)


## The two real lights (A lights the room with them; in B only the hole and
## ball see them), with a slow flicker.
func _real_lights() -> void:
	var g := Node3D.new()
	g.name = "Lights"
	room.add_child(g)
	var fl := load("res://scripts/scenery/flicker_light.gd")
	var hearth := OmniLight3D.new()
	hearth.name = "HearthLight"
	hearth.light_color = Color("#ffa04a")
	hearth.light_energy = 2.6
	hearth.omni_range = 11.0
	hearth.omni_attenuation = 1.1
	hearth.position = Vector3(-1.0, 1.6, -3.0)
	hearth.set_script(fl)
	g.add_child(hearth)
	var wisp := OmniLight3D.new()
	wisp.name = "WispLight"
	wisp.light_color = Color("#9fe07a")
	wisp.light_energy = 1.5
	wisp.omni_range = 7.0
	wisp.position = Vector3(6.4, 1.8, -6.6)
	wisp.set_script(fl)
	wisp.set_meta("flicker", 0.08)
	g.add_child(wisp)


## Walk collision: the floor slab, the walls, the bigger props.
func _colliders() -> void:
	var g := Node3D.new()
	g.name = "Collision"
	room.add_child(g)
	_col(g, "floor", Vector3(0, -0.1, 0), Vector3(W + 1.0, 0.2, L + 1.0))
	_col(g, "wall", Vector3(0, 1.25, -L / 2.0 - 0.3), Vector3(W + 1.0, 2.5, 0.6))
	_col(g, "wall", Vector3(0, 1.25, L / 2.0 + 0.3), Vector3(W + 1.0, 2.5, 0.6))
	_col(g, "wall", Vector3(-W / 2.0 - 0.3, 1.25, 0), Vector3(0.6, 2.5, L + 1.0))
	_col(g, "wall", Vector3(W / 2.0 + 0.3, 1.25, 0), Vector3(0.6, 2.5, L + 1.0))
	_col(g, "wall", Vector3(-3.2, 0.6, -6.9), Vector3(6.6, 1.2, 2.0))      # ship
	_col(g, "wall", Vector3(7.3, 1.2, -7.2), Vector3(1.3, 2.4, 1.0))       # runestone
	_col(g, "wall", Vector3(4.6, 0.5, -7.5), Vector3(1.6, 1.0, 0.7))       # altar
	_col(g, "wall", Vector3(-1.0, 0.4, -3.0), Vector3(2.0, 0.8, 1.5))      # hearth
	_col(g, "wall", Vector3(-7.6, 0.6, -6.9), Vector3(3.0, 1.2, 2.2))      # store
	_col(g, "wall", Vector3(-8.5, 0.8, 0.0), Vector3(0.6, 1.6, 1.6))       # rack
	_col(g, "wall", Vector3(8.5, 0.5, 2.0), Vector3(0.9, 1.0, 4.4))        # firewood, barrels
	for side: int in [-1, 1]:
		for z: float in POST_Z:
			_col(g, "wall", Vector3(side * POST_X, 1.5, z), Vector3(0.4, 3.0, 0.4))
	_col(g, "wall", Vector3(0, 1.2, L / 2.0 - 0.1), Vector3(3.0, 2.4, 0.6))  # doorway: not a way out


func _col(parent: Node3D, kind: String, centre: Vector3, size: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.name = kind.capitalize() + "Collision"
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = centre
	mi.visible = false
	mi.set_meta("collide", kind)
	mi.set_meta("collide_only", true)
	parent.add_child(mi, true)


# ============================================================ holes

func _write_holes() -> void:
	DirAccess.make_dir_recursive_absolute("res://holes/style_test")
	for s in [["a", "style_a_palette", "Style A: Palette low-poly", "dungeon_palette"],
			["b", "style_b_painted", "Style B: Hand-painted", "dungeon_painted"],
			["c", "style_c_diorama", "Style C: Diorama", "dungeon_diorama"]]:
		var d := {
			"format": "golfdungeon.hole", "version": 1, "id": s[1], "name": s[2], "author": "Claude",
			"theme": s[3], "enclosure": "indoor", "par": 4, "catalog_version": 1, "scenery": s[1],
			"tiles": HOLE_TILES,
			"objects": [{"type": "block", "x": 4, "y": 1, "z": -3, "r": 45, "params": {"offset": [0.6, 0.0], "size": [0.5, 0.12, 0.5]}}],
			"open_edges": [{"x": 5, "y": 1, "z": -3, "d": "e"}, {"x": 4, "y": 1, "z": -1, "d": "e"}],
		}
		var f := FileAccess.open("res://holes/style_test/%s.json" % s[1], FileAccess.WRITE)
		f.store_string(JSON.stringify(d, "  "))
		f.close()


# ============================================================ textures

## A: 32 swatches x 4 tones (light to dark, shadows cooler), 4 px each.
func _write_palette(kind := "palette") -> void:
	var img := Image.create(128, 16, false, Image.FORMAT_RGBA8)
	var em := Image.create(128, 16, false, Image.FORMAT_RGBA8)
	em.fill(Color.BLACK)
	var warm := Color("#ffd9a0")
	var cool := Color("#2a2440")
	for i in keys.size():
		var base := Color(COLS[keys[i]])
		if kind == "diorama":
			# Toy paint: brighter and a bit more saturated.
			base = Color.from_hsv(base.h, minf(1.0, base.s * 1.18), minf(1.0, base.v * 1.18 + 0.04))
		var tones := [base.lerp(warm, 0.14).lightened(0.06), base, base.lerp(cool, 0.16), base.lerp(cool, 0.34)]
		for t in 4:
			img.fill_rect(Rect2i(i * 4, t * 4, 4, 4), tones[t])
			if keys[i] in EMISSIVE:
				em.fill_rect(Rect2i(i * 4, t * 4, 4, 4), tones[t])
	img.save_png(OUT + kind + ".png")
	em.save_png(OUT + kind + "_emission.png")


var _nz := {}


## Seamless noise image (256 px) by frequency and seed, sampled 0-1.
func _noise_img(freq: float, seed: int, octaves := 4) -> Image:
	var k := "%f:%d:%d" % [freq, seed, octaves]
	if not _nz.has(k):
		var n := FastNoiseLite.new()
		n.seed = seed
		n.frequency = freq
		n.fractal_octaves = octaves
		_nz[k] = n.get_seamless_image(256, 256, false, false, 0.1, true)
	return _nz[k]


func _n(img: Image, x: float, y: float) -> float:
	return img.get_pixel(posmod(int(x), 256), posmod(int(y), 256)).r


## A stable random value for a cell.
func _hash(a: int, b: int, s: int) -> float:
	var h := (a * 73856093) ^ (b * 19349663) ^ (s * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return float(posmod(h, 10007)) / 10007.0


## Painterly finish: soft value bands and a directional brush grain.
func _paint(c: Color, x: int, y: int, streak := 1.0) -> Color:
	var v := c.get_luminance()
	if v > 0.001:
		var q := roundf(v * 7.0) / 7.0
		var k := lerpf(1.0, q / v, 0.35)
		c = Color(c.r * k, c.g * k, c.b * k)
	var br := _n(_noise_img(0.09, 77, 2), x * 0.5, y * 2.5)
	var m := 0.9 + 0.2 * br * streak + 0.1 * (1.0 - streak)
	return Color(clampf(c.r * m, 0, 1), clampf(c.g * m, 0, 1), clampf(c.b * m, 0, 1))


func _write_atlas() -> void:
	var img := Image.create(1024, 1024, false, Image.FORMAT_RGBA8)
	var painters := [_p_earth, _p_rock, _p_flag, _p_planks, _p_beam, _p_moss, _p_iron, _p_gold,
			_p_clay, _p_bone, _p_cloth, _p_rune, _p_flame, _p_gesso, _p_fur, _p_glow]
	for r in 16:
		var ox := (r % 4) * 256
		var oy := (r / 4) * 256
		var f: Callable = painters[r]
		for y in 256:
			for x in 256:
				img.set_pixel(ox + x, oy + y, f.call(x, y))
	img.save_png(OUT + "painted_atlas.png")
	var earth := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	for y in 256:
		for x in 256:
			earth.set_pixel(x, y, _p_earth(x, y))
	earth.save_png(OUT + "painted_earth.png")


func _write_hole_textures() -> void:
	# Light, near-neutral detail maps: the theme's colour tints them.
	var stone := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	var felt := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	var wood := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	for y in 256:
		for x in 256:
			var s := _p_fieldstone(x, y)
			var l := s.get_luminance()
			stone.set_pixel(x, y, Color(1, 1, 1).lerp(s, 0.25) * (0.55 + l * 0.75))
			var n := _n(_noise_img(0.02, 31), x, y)
			var b := _n(_noise_img(0.12, 32, 2), x * 0.6, y * 1.8)
			var fv := 0.86 + n * 0.18 + b * 0.1
			felt.set_pixel(x, y, _paint(Color(fv, fv * 1.02, fv * 0.95), x, y, 0.6))
			var w := _p_planks(x, y)
			wood.set_pixel(x, y, Color(1, 1, 1).lerp(w, 0.2) * (0.6 + w.get_luminance() * 0.8))
	stone.save_png(OUT + "hole_stone.png")
	felt.save_png(OUT + "hole_felt.png")
	wood.save_png(OUT + "hole_wood.png")


## After `godot --import` made .import files with defaults: mipmaps on and
## VRAM compression for the painted textures (the palette stays exact).
func _fix_imports() -> void:
	for f in ["painted_atlas.png", "painted_earth.png", "hole_stone.png", "hole_felt.png", "hole_wood.png"]:
		var p := ProjectSettings.globalize_path(OUT + f + ".import")
		if not FileAccess.file_exists(p):
			print("no import file yet for ", f, ": run godot --headless --import, then --textures again")
			continue
		var s := FileAccess.get_file_as_string(p)
		s = s.replace("compress/mode=0", "compress/mode=2").replace("mipmaps/generate=false", "mipmaps/generate=true")
		s = s.replace("detect_3d/compress_to=1", "detect_3d/compress_to=0")
		var w := FileAccess.open(p, FileAccess.WRITE)
		w.store_string(s)
		w.close()


# --- atlas regions (x, y in 0-255; y down; seamless) ---------------------------

func _p_earth(x: int, y: int) -> Color:
	var base := Color("#6e4e38")
	var lo := _n(_noise_img(0.012, 1), x, y)
	var mid := _n(_noise_img(0.05, 2), x, y)
	var c := base.lerp(Color("#58402f"), smoothstep(0.5, 0.8, lo) * 0.7)
	c = c.lerp(Color("#86644a"), smoothstep(0.62, 0.8, mid) * 0.6)
	# Pebbles on a jittered 22 px grid.
	var cell := 32
	var cx := int(floorf(x / float(cell)))
	var cy := int(floorf(y / float(cell)))
	for dy: int in [-1, 0, 1]:
		for dx: int in [-1, 0, 1]:
			var gx := cx + dx
			var gy := cy + dy
			var hx := posmod(gx, 256 / cell)
			var hy := posmod(gy, 256 / cell)
			if _hash(hx, hy, 5) > 0.42:
				continue
			var px := gx * cell + _hash(hx, hy, 6) * cell
			var py := gy * cell + _hash(hx, hy, 7) * cell
			var r := 2.0 + _hash(hx, hy, 8) * 3.0
			var d := Vector2(_wrap_d(x - px), _wrap_d(y - py))
			if d.length() < r:
				var stone := Color("#8a7a68").lerp(Color("#66594c"), _hash(hx, hy, 9))
				c = stone.lightened(0.18) if d.y < -r * 0.3 else (stone.darkened(0.25) if d.y > r * 0.35 else stone)
			elif d.length() < r + 1.5 and d.y > 0:
				c = c.darkened(0.25)
	return _paint(c, x, y)


func _wrap_d(d: float) -> float:
	if d > 128:
		return d - 256
	if d < -128:
		return d + 256
	return d


## Plain rock surface (each wall stone and boulder is its own mesh): mottled
## grey-brown, lichen spots, a few cracks.
func _p_rock(x: int, y: int) -> Color:
	var lo := _n(_noise_img(0.02, 201), x, y)
	var mid := _n(_noise_img(0.07, 202, 3), x, y)
	var c := Color("#958c80").lerp(Color("#6c665f"), smoothstep(0.3, 0.75, lo))
	c = c * (0.85 + 0.3 * mid)
	if _n(_noise_img(0.05, 203), x, y) > 0.7:
		c = c.lerp(Color("#8a9a52"), 0.45)
	if _n(_noise_img(0.09, 204, 2), x, y) > 0.8:
		c = c.lerp(Color("#c8b890"), 0.35)
	var crack := absf(_n(_noise_img(0.025, 205, 2), x, y) - 0.5)
	if crack < 0.01:
		c = c.darkened(0.4)
	elif crack < 0.02:
		c = c.lightened(0.08)
	return _paint(c, x, y)


## Dry fieldstones (rounded, irregular, no courses): a seamless Voronoi on an
## 8 x 8 jittered grid, lit from the top of each stone, dark gaps.
func _p_fieldstone(x: int, y: int) -> Color:
	const N := 8
	var cell := 256.0 / N
	var gx := int(x / cell)
	var gy := int(y / cell)
	var best := 1e9
	var second := 1e9
	var bid := Vector2i.ZERO
	var bpos := Vector2.ZERO
	for dy: int in [-1, 0, 1]:
		for dx: int in [-1, 0, 1]:
			var cx := gx + dx
			var cy := gy + dy
			var hx := posmod(cx, N)
			var hy := posmod(cy, N)
			# Stones a little wider than tall.
			var px := (cx + 0.15 + _hash(hx, hy, 211) * 0.7) * cell
			var py := (cy + 0.2 + _hash(hx, hy, 212) * 0.6) * cell
			var d := Vector2((x - px) * 0.8, y - py)
			var dl := d.length()
			if dl < best:
				second = best
				best = dl
				bid = Vector2i(hx, hy)
				bpos = d
			elif dl < second:
				second = dl
	var edge := second - best
	var c := Color("#a0968a").lerp(Color("#6e675f"), _hash(bid.x, bid.y, 213)).lerp(Color("#9a8a70"), _hash(bid.x, bid.y, 214) * 0.4)
	c = c * (0.88 + 0.24 * _n(_noise_img(0.06, 215), x, y))
	# Rounded: lighter towards the top of the stone, darker underneath.
	var k := clampf(-bpos.y / (cell * 0.6), -1.0, 1.0)
	c = c.lightened(maxf(k, 0.0) * 0.18) if k > 0 else c.darkened(-k * 0.22)
	if edge < 5.0:
		c = c.darkened(0.35 * (1.0 - edge / 5.0))
	if edge < 1.6:
		c = Color("#2b2522")
	return _paint(c, x, y)


## Rows of dry stones, highlight on top edges, dark mortar (unused since
## 2026-12-11: it read as a castle wall).
func _p_stone(x: int, y: int, seed := 0) -> Color:
	var heights := [34, 28, 38, 30, 36, 26, 34, 30]   # sums to 256
	var row := 0
	var top := 0
	while row < heights.size() - 1 and y >= top + heights[row]:
		top += heights[row]
		row += 1
	var h: int = heights[row]
	var dy_top := y - top
	var dy_bot := top + h - 1 - y
	# Stones along the row: widths from a hash, wrapping at 256.
	var off := int(_hash(row, 1, seed) * 256)
	var xx := posmod(x + off, 256)
	var start := 0
	var k := 0
	var w := 0
	while true:
		w = 40 + int(_hash(row, k, seed + 2) * 40)
		if start + w > 256 or start + w + 40 > 256:
			w = 256 - start
		if xx < start + w:
			break
		start += w
		k += 1
	var dx := mini(xx - start, start + w - 1 - xx)
	var tint := _hash(row, k, seed + 3)
	var c := Color("#958c80").lerp(Color("#6a655f"), tint).lerp(Color("#8a7a68"), _hash(row, k, seed + 4) * 0.5)
	var n := _n(_noise_img(0.06, 11 + seed), x, y)
	c = c * (0.85 + 0.3 * n)
	# Rounded edges: light from above, shadow below.
	var edge := minf(dx, minf(dy_top, dy_bot))
	if dy_top < 5 and dy_top <= dx:
		c = c.lightened(0.22 * (1.0 - dy_top / 5.0))
	if dy_bot < 6 and dy_bot <= dx:
		c = c.darkened(0.3 * (1.0 - dy_bot / 6.0))
	if dx < 3 and dx < dy_top:
		c = c.darkened(0.18)
	if edge < 1.5:
		c = Color("#2e2724")
	if seed == 0 and dy_bot < 10 and _n(_noise_img(0.04, 12), x, y) > 0.62:
		c = c.lerp(Color("#5f7a3c"), 0.55)
	return _paint(c, x, y)


func _p_flag(x: int, y: int) -> Color:
	# Big slabs on a jittered 2 x 2 grid with cracks.
	var sx := 128 + int((_n(_noise_img(0.01, 21), x, 0) - 0.5) * 30)
	var sy := 128 + int((_n(_noise_img(0.01, 22), 0, y) - 0.5) * 30)
	var cx := 0 if x < sx else 1
	var cy := 0 if y < sy else 1
	var dx := mini(absi(x - sx), mini(x, 255 - x))
	var dy := mini(absi(y - sy), mini(y, 255 - y))
	var c := Color("#a49a8a").lerp(Color("#857c70"), _hash(cx, cy, 23))
	c = c * (0.88 + 0.24 * _n(_noise_img(0.05, 24), x, y))
	if dy < 6:
		c = c.lightened(0.15 * (1.0 - dy / 6.0)) if (y > sy) == (cy == 1) else c.darkened(0.2 * (1.0 - dy / 6.0))
	if dx < 4:
		c = c.darkened(0.15)
	if mini(dx, dy) < 2:
		c = Color("#3a332e")
	var crack := absf(_n(_noise_img(0.03, 25, 2), x, y) - 0.5)
	if crack < 0.012:
		c = c.darkened(0.35)
	return _paint(c, x, y)


## Planks: grain along x, four planks per tile.
func _p_planks(x: int, y: int) -> Color:
	var pw := 64
	var i := y / pw
	var dy := y % pw
	var c := Color("#8f6240").lerp(Color("#6e4a2f"), _hash(i, 0, 31))
	var grain := _n(_noise_img(0.08, 32, 3), x * 0.25, y * 3.0)
	c = c * (0.82 + 0.3 * grain)
	var knot := Vector2(_wrap_d(x - _hash(i, 1, 33) * 256), dy - 32).length()
	if knot < 7:
		c = c.darkened(0.35)
	elif knot < 12:
		c = c.darkened(0.12)
	if dy < 4:
		c = c.lightened(0.2 * (1.0 - dy / 4.0))
	if dy > pw - 6:
		c = c.darkened(0.3 * ((dy - (pw - 6)) / 6.0))
	if dy == pw - 1:
		c = Color("#2a1c12")
	return _paint(c, x, y, 1.5)


func _p_beam(x: int, y: int) -> Color:
	var c := Color("#5c3e27")
	var grain := _n(_noise_img(0.1, 41, 3), x * 0.2, y * 2.5)
	c = c * (0.75 + 0.45 * grain)
	# Adze marks: bands across.
	var band := fmod(x + _n(_noise_img(0.02, 42), x, y) * 30.0, 42.0)
	if band < 3:
		c = c.lightened(0.12)
	elif band < 6:
		c = c.darkened(0.12)
	if y < 5:
		c = c.lightened(0.15)
	return _paint(c, x, y, 1.5)


func _p_moss(x: int, y: int) -> Color:
	var lo := _n(_noise_img(0.02, 51), x, y)
	var hi := _n(_noise_img(0.2, 52, 2), x, y)
	var c := Color("#4f6a32").lerp(Color("#76923e"), smoothstep(0.35, 0.75, lo))
	if hi > 0.7:
		c = c.lightened(0.18)
	elif hi < 0.25:
		c = c.darkened(0.2)
	return _paint(c, x, y)


func _p_iron(x: int, y: int) -> Color:
	var c := Color("#4a4852")
	var br := _n(_noise_img(0.1, 61, 2), x * 3.0, y * 0.3)
	c = c * (0.8 + 0.4 * br)
	if _n(_noise_img(0.03, 62), x, y) > 0.66:
		c = c.lerp(Color("#7a4a2a"), 0.5)
	var rv := Vector2(posmod(x, 64) - 32, posmod(y, 64) - 32)
	if rv.length() < 5:
		c = Color("#7a7884") if rv.y < 0 else Color("#2c2a30")
	return _paint(c, x, y)


func _p_gold(x: int, y: int) -> Color:
	var c := Color("#d6a43a") * (0.8 + 0.4 * _n(_noise_img(0.05, 71), x, y))
	var cell := 24
	var gx := x / cell
	var gy := y / cell
	var d := Vector2(posmod(x, cell) - cell / 2.0, posmod(y, cell) - cell / 2.0)
	if d.length() < 10 and _hash(gx, gy, 72) > 0.3:
		c = Color("#f5d26a") if d.y < -3 else (Color("#a7781e") if d.y > 4 else Color("#e2b448"))
	if _hash(x, y, 73) > 0.995:
		c = Color("#fff6c8")
	return _paint(c, x, y)


func _p_clay(x: int, y: int) -> Color:
	var c := Color("#b56a40") * (0.85 + 0.3 * _n(_noise_img(0.04, 81), x, y))
	var band := y % 128
	if band > 50 and band < 60:
		c = Color("#3a2a22")
	elif band > 62 and band < 80:
		var zig := absi((x % 24) - 12)
		if absi(band - 62 - zig) < 2:
			c = Color("#e8d6b0")
	elif band > 82 and band < 88:
		c = Color("#3a2a22")
	return _paint(c, x, y)


func _p_bone(x: int, y: int) -> Color:
	var c := Color("#e2d6b6") * (0.86 + 0.22 * _n(_noise_img(0.04, 91), x, y))
	if absf(_n(_noise_img(0.03, 92, 2), x, y) - 0.5) < 0.01:
		c = c.darkened(0.3)
	return _paint(c, x, y)


func _p_cloth(x: int, y: int) -> Color:
	var c := Color("#a3302a")
	var fold := 0.85 + 0.2 * sin(x / 256.0 * TAU * 3.0)
	c = c * fold * (0.92 + 0.12 * _hash(x / 2, y / 2, 101))
	if y < 36 or y > 220:
		c = Color("#d9b04a") * (0.9 + 0.15 * _n(_noise_img(0.08, 102), x, y))
		var yy := y if y < 36 else 255 - y
		var dia := absi((x % 32) - 16) + absi(yy - 18)
		if dia < 10 and dia > 6:
			c = Color("#5a1a16")
	return _paint(c, x, y)


func _p_rune(x: int, y: int) -> Color:
	var c := Color("#5c5960") * (0.8 + 0.35 * _n(_noise_img(0.035, 111), x, y))
	if _n(_noise_img(0.05, 112), x, y) > 0.68:
		c = c.lerp(Color("#5f7a3c"), 0.4)
	var lines := absf(_n(_noise_img(0.015, 113, 1), x, y) - 0.5)
	if lines < 0.008:
		c = c.darkened(0.35)
	return _paint(c, x, y)


func _p_flame(x: int, y: int) -> Color:
	var t := y / 255.0   # 0 top
	var n := _n(_noise_img(0.05, 121), x, y * 0.5)
	var k := clampf(t + (n - 0.5) * 0.35, 0.0, 1.0)
	var c := Color("#fff3c0").lerp(Color("#ffb03a"), smoothstep(0.1, 0.5, k)).lerp(Color("#e8401a"), smoothstep(0.55, 0.95, k))
	return c


func _p_gesso(x: int, y: int) -> Color:
	var c := Color("#e8dcc4") * (0.88 + 0.2 * _n(_noise_img(0.08, 131, 3), x * 0.3, y * 2.0))
	return _paint(c, x, y, 1.3)


func _p_fur(x: int, y: int) -> Color:
	var s := _n(_noise_img(0.15, 141, 3), x * 2.0, y * 0.3)
	var c := Color("#6e5440").lerp(Color("#a38a6c"), smoothstep(0.4, 0.8, s))
	c = c * (0.85 + 0.25 * _n(_noise_img(0.02, 142), x, y))
	return _paint(c, x, y, 1.6)


func _p_glow(x: int, y: int) -> Color:
	var v := 0.85 + 0.15 * _n(_noise_img(0.06, 151), x, y)
	return Color(v, v, v)
