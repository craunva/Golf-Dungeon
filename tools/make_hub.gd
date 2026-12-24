extends "res://tools/make_style_tests.gd"
## Writes res://hub.tscn, the grey-box of the hub mead hall (Casey,
## 2026-12-14; see scripts/hub/hub.gd), its meshes in res://assets/hub and
## the practice green res://hub/practice_green.json. Blockout shapes in the
## palette low-poly style (style A of tools/make_style_tests.gd, whose shapes
## and swatches this reuses): the point is scale, sight lines and walk times,
## not looks. Final art comes later from Blender.
##   godot --headless --path . -s res://tools/make_hub.gd [-- --reset] [--green]
## Running it again rebuilds every mesh but KEEPS where the stations and the
## spawn stand in the existing hub.tscn (they are meant to be moved by hand in
## the editor); `--reset` puts them back at the places below. The practice
## green file is only written when missing, or with `--green`.
##
## The hall (inside 13 x 16 m, long axis north-south, door in the south end):
## a longhouse with two rows of roof posts 2.5 m either side of the middle, a
## 5 m nave between them and a 4 m aisle each side; walls 2.7 m, ridge 5.7 m,
## a smoke hole over the hearth. You load in just inside the door looking
## north, down the long table (Casey, 2026-12-14: "a big long table in the
## center with mugs around it ... with a spot where the map is").
##   Continue stone    a short reach ahead and left of the spawn
##   Long table        down the middle of the nave, benches either side; the
##                     campaign map is spread on its near end (the map station)
##   Hearth            past the far end of the table, a gold ready ring round it
##   Mead barrels      against the west (left) wall by the door
##   Second table      the west aisle, once three chapters are cleansed
##   Practice green    along the east (right) aisle, tee nearest the door
##   Challenge board   past the cup end of the green
##   Cosmetics         the north-west (back left) corner
##   Guest stone       left of the door;  Options  right of the door
##   North end         a low dais with the high seat, behind the hearth
## Restoration (hub.gd `set_restore`): 0 ruined (cold hearth, roof holes,
## rubble, mugs knocked over), 1 the hearth burns, 2 banners, torches and a
## mended roof, 3 the feast is laid and a second table stands. The long
## table itself grows: only its map end stands at 0, the middle comes back at
## 1, the far end at 2.

const HUB_SCRIPT := "res://scripts/hub/hub.gd"
const STATION_SCRIPT := "res://scripts/hub/hub_station.gd"
const OUT_DIR := "res://assets/hub/"
const SCENE := "res://hub.tscn"
const GREEN := "res://hub/practice_green.json"

const NAVE_X := 2.5        # roof post rows (|x|)
const PLATE := 2.7         # top of the side walls
const PURLIN := 4.3        # top of the roof posts
const RIDGE := 5.7
const BAYS := [-6.0, -2.0, 2.0, 6.0]   # post pairs (z)
const DOOR_HALF := 1.1
const DOOR_H := 2.3
const RING := 2.0          # the gold ready ring round the hearth
const TABLE_LEN := 5.4     # the long table, from the map end back
const TABLE_W := 1.1
const TABLE_H := 0.78
const BENCH_X := 0.95      # bench middles either side of the table
const DAIS_Z := -7.6
const HEARTH_Z := -5.0
const TABLE_Z := 3.2       # the map end of the long table
## Door torches either side of the door, clear of the open door leaves.
const TORCH_X := [-2.95, 2.95]
const SECOND_X := -4.4     # the second table (third cleansed chapter), west aisle
const SECOND_Z0 := 2.0
const SECOND_Z1 := -3.4       # the high seat's dais (middle, depth 0.8)

var hub: Node3D
var world: Node3D
var kept := {}
var _patch: Array = []     # roof panels left out of the ruined roof: [pts, normal]
var _counts: Array[String] = []


func _run_tool() -> void:
	pass   # the work waits for _initialize: hub.gd needs every global class


func _initialize() -> void:
	var ok := _make()
	quit(0 if ok else 1)


func _make() -> bool:
	var args := OS.get_cmdline_user_args()
	W = 13.0
	L = 16.0
	dual_uv = true
	style = "a"
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	DirAccess.make_dir_recursive_absolute("res://hub")
	if not FileAccess.file_exists(GREEN) or "--green" in args:
		var g: HoleData = load(HUB_SCRIPT).default_green()
		print("%s: %s" % [GREEN, error_string(g.save_json(GREEN))])
	if not "--reset" in args:
		_read_kept()
	_begin_room()
	room.free()

	hub = Node3D.new()
	hub.name = "Hub"
	hub.set_script(load(HUB_SCRIPT))
	world = Node3D.new()
	world.name = "World"
	hub.add_child(world)

	# The shell.
	room = Node3D.new()
	room.name = "Hall"
	room.set_meta("size", Vector2(W, L))
	room.set_meta("title_at", Vector3(0, 3.5, 1.2))
	world.add_child(room)
	_hall()
	var shell := _mesh_node(room, "Room", _take("hall"))
	shell.set_meta("no_merge", true)
	_hall_lights()
	_hall_colliders()

	# What each cleansed chapter changes.
	var restore := Node3D.new()
	restore.name = "Restore"
	world.add_child(restore)
	_ruined_roof()
	_restore_node(restore, "RuinedRoof", "until", 2, _take("ruined_roof"))
	_mended()
	_restore_node(restore, "Mended", "from", 2, _take("mended"))
	_second_table(restore)

	var spawn := Marker3D.new()
	spawn.name = "Spawn"
	spawn.transform = kept.get("Spawn", Transform3D(Basis.IDENTITY, Vector3(0, 0, 6.3)))
	world.add_child(spawn)

	# Stations: built round their own origin so they can be moved.
	var stations := Node3D.new()
	stations.name = "Stations"
	world.add_child(stations)
	W = 200.0   # no wall shading on station meshes
	L = 200.0
	occluders.clear()
	_continue_stone(stations)
	_hearth_station(stations)
	_map_table(stations)
	_green_station(stations)
	_challenge_board(stations)
	_cosmetics(stations)
	_guest_stone(stations)
	_options(stations)

	_own_all(hub, hub)
	var packed := PackedScene.new()
	var err := packed.pack(hub)
	if err == OK:
		err = ResourceSaver.save(packed, SCENE)
	for c in _counts:
		print("  ", c)
	print("%s: %s%s" % [SCENE, error_string(err), "" if kept.is_empty() else "  (stations and spawn kept where they stood)"])
	hub.free()
	return err == OK


## Where the stations and the spawn stand in the hub.tscn already on disk.
func _read_kept() -> void:
	if not ResourceLoader.exists(SCENE):
		return
	var packed := load(SCENE) as PackedScene
	var old := packed.instantiate() if packed else null
	if old == null:
		return
	var w := old.get_node_or_null("World")
	if w:
		var sp := w.get_node_or_null("Spawn") as Node3D
		if sp:
			kept["Spawn"] = sp.transform
		var st := w.get_node_or_null("Stations")
		if st:
			for n in st.get_children():
				if n is Node3D and n.get("id") != null:
					kept[String(n.name)] = {"xf": (n as Node3D).transform, "stand": n.stand, "reach": n.reach,
							"sign_height": n.sign_height, "sign_at": n.sign_at, "ring": n.ring}
	old.free()


func _own_all(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		_own_all(c, root)


## Commits what has been drawn since the last call into res://assets/hub/<name>.res.
func _take(name: String) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var a := main_st.commit_to_arrays()
	if a[Mesh.ARRAY_VERTEX] != null and not (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		mesh.surface_set_material(mesh.get_surface_count() - 1, room_mat)
	var g := glow_st.commit_to_arrays()
	var gtris := 0
	if g[Mesh.ARRAY_VERTEX] != null and not (g[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		gtris = (g[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, g)
		mesh.surface_set_material(mesh.get_surface_count() - 1, glow_mat)
	var path := OUT_DIR + name + ".res"
	ResourceSaver.save(mesh, path)
	mesh.take_over_path(path)
	_counts.append("%s: %d triangles + %d glow" % [name, tris, gtris])
	main_st = SurfaceTool.new()
	main_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	glow_st = SurfaceTool.new()
	glow_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	tris = 0
	return mesh


func _mesh_node(parent: Node, node_name: String, mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## A mesh that shows from (`when` "from") or until ("until") `level` cleansed chapters.
func _restore_node(parent: Node, node_name: String, when: String, level: int, mesh: Mesh) -> MeshInstance3D:
	var mi := _mesh_node(parent, node_name, mesh)
	mi.set_meta("restore_" + when, level)
	mi.set_meta("no_merge", true)
	return mi


## A station node: `pos` and `yaw` in hall space (front = its +z), `stand`
## where a visitor stands, in its own space.
func _station(parent: Node, node_name: String, id: String, title: String, blurb: String, pos: Vector3, yaw: float,
		stand: Vector3, reach := 1.2, sign_height := 2.1, ring := 0.0, sign_at := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.set_script(load(STATION_SCRIPT))
	n.set("id", id)
	n.set("title", title)
	n.set("blurb", blurb)
	n.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	n.set("stand", stand)
	n.set("reach", reach)
	n.set("sign_height", sign_height)
	n.set("ring", ring)
	n.set("sign_at", sign_at)
	if kept.has(node_name):
		var k: Dictionary = kept[node_name]
		n.transform = k.xf
		n.set("stand", k.stand)
		n.set("reach", k.reach)
		n.set("sign_height", k.sign_height)
		n.set("sign_at", k.sign_at)
		n.set("ring", k.ring)
	parent.add_child(n)
	return n


## A small gold ring on the floor: stand here.
func _stand_mark(at: Vector3) -> void:
	var n := 12
	for i in n:
		var a := TAU * (i + 0.5) / n
		box(Transform3D(Basis(Vector3.UP, -a), at + Vector3(cos(a) * 0.3, 0.012, sin(a) * 0.3)), Vector3(0.05, 0.02, 0.17), "gold", i % 2, ["-y"])
	pool(at, 1.1, Color(1.0, 0.8, 0.35, 0.16))


# ============================================================ the hall

func _roof_y(x: float) -> float:
	var a := absf(x)
	if a <= NAVE_X:
		return lerpf(RIDGE, PURLIN, a / NAVE_X)
	return lerpf(PURLIN, PLATE, (a - NAVE_X) / (W / 2.0 - NAVE_X))


## Blender models of the hall (tools/blender/hall.py, Casey 2026-12-14: "make
## the mead hall look really good and not AI built"): the shell (walls,
## footing, frame, roof, door, dais and high seat) and the new thatch over the
## ruined roof's holes. Without them the hall is built from boxes as before.
const SHELL_MODEL := "hall_shell"
const PATCH_MODEL := "hall_roof_patch"


static func has_model(name: String) -> bool:
	return ResourceLoader.exists(PaletteModels.DIR + name + ".glb")


## Copy a Blender model (PaletteModels) into the mesh being built: its baked
## ambient occlusion is the vertex colour, as PaletteMesher.model does.
func _model(xf: Transform3D, name: String) -> bool:
	if not has_model(name):
		return false
	var m := PaletteModels.arrays(name)
	if m.is_empty():
		return false
	var pos: PackedVector3Array = m.pos
	var nrm: PackedVector3Array = m.nrm
	var uv: PackedVector2Array = m.uv
	var uv2: PackedVector2Array = m.uv2
	var col: PackedColorArray = m.col
	var nb := xf.basis.inverse().transposed()
	for i: int in m.idx:
		var k := col[i].r if i < col.size() else 1.0
		main_st.set_color(Color(k, k, k))
		main_st.set_normal((nb * nrm[i]).normalized())
		main_st.set_uv(uv[i])
		if dual_uv:
			main_st.set_uv2(uv2[i] if i < uv2.size() else Vector2.ZERO)
		main_st.add_vertex(xf * pos[i])
	tris += int(m.tris)
	return true


func _hall() -> void:
	if has_model(SHELL_MODEL):
		_model(Transform3D.IDENTITY, SHELL_MODEL)
		_hall_extras()
		return
	_hall_walls()
	_hall_frame()
	_hall_roof()
	_hall_door()
	# A low dais against the north wall with the high seat, behind the hearth.
	box(Transform3D(Basis.IDENTITY, Vector3(0, 0.1, DAIS_Z)), Vector3(3.2, 0.2, 0.8), "wood", 2, ["-y"])
	shadow_box(Vector3(0, 0, DAIS_Z), Vector2(1.6, 0.4), 0.3)
	var y := 0.2
	box(Transform3D(Basis.IDENTITY, Vector3(0, y + 0.25, DAIS_Z + 0.05)), Vector3(1.0, 0.5, 0.5), "wood_dark", 1)
	box(Transform3D(Basis.IDENTITY, Vector3(0, y + 1.15, DAIS_Z - 0.22)), Vector3(1.0, 1.8, 0.1), "wood_dark", 0)
	box(Transform3D(Basis.IDENTITY, Vector3(0, y + 2.1, DAIS_Z - 0.2)), Vector3(1.3, 0.14, 0.14), "gold", 1)
	for sx: float in [-0.55, 0.55]:
		box(Transform3D(Basis.IDENTITY, Vector3(sx, y + 0.65, DAIS_Z)), Vector3(0.1, 0.3, 0.5), "wood_dark", 2)
		rock(Transform3D(Basis(Vector3.BACK, sx * 0.3), Vector3(sx * 1.08, y + 2.05, DAIS_Z - 0.2)), 0.3, 0.05, "bone", 1.0, 0.2, 5, 2)
	_hall_extras()


## What stays code-built either way: barrels, the door torch brackets, the floor.
func _hall_extras() -> void:
	var barrels := Vector3(-W / 2.0 + 0.5, 0, 4.9)
	if not _model(Transform3D(Basis.IDENTITY, barrels), "mead_barrels"):
		_mead_barrels(barrels)
	# Unlit torch brackets by the door (their flames come back with the banners).
	if not _model(Transform3D.IDENTITY, "hall_torches"):
		for sx: float in TORCH_X:
			var p := Vector3(sx, 1.9, L / 2.0 - 0.3)
			box(Transform3D(Basis.IDENTITY, p - Vector3(0, 0.55, -0.12)), Vector3(0.1, 0.08, 0.16), "iron", 1)
			box(Transform3D(Basis(Vector3.RIGHT, -0.32), p - Vector3(0, 0.3, -0.06)), Vector3(0.06, 0.5, 0.06), "wood_dark", 1)
			lathe(Transform3D(Basis.IDENTITY, p - Vector3(0, 0.12, 0)), [Vector2(0.03, 0.0), Vector2(0.11, 0.12), Vector2(0.12, 0.14), Vector2(0.0, 0.14)], "iron", 6)
	if not _model(Transform3D.IDENTITY, "hall_floor"):
		_hall_floor()


## Mead barrels against a wall: three standing, one lying on a cradle with a tap.
func _mead_barrels(c: Vector3) -> void:
	var prof := [Vector2(0.0, 0.0), Vector2(0.27, 0.0), Vector2(0.32, 0.22), Vector2(0.34, 0.42), Vector2(0.32, 0.62), Vector2(0.27, 0.84), Vector2(0.0, 0.84)]
	for p: Vector3 in [c + Vector3(0, 0, -0.75), c + Vector3(0.05, 0, 0.0), c + Vector3(0, 0, 0.75)]:
		lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), prof, "wood", 9)
		for h: float in [0.16, 0.68]:
			lathe(Transform3D(Basis.IDENTITY, p + Vector3(0, h, 0)), [Vector2(0.0, 0.0), Vector2(0.325, 0.0), Vector2(0.325, 0.04), Vector2(0.0, 0.04)], "iron", 9)
		shadow_round(p, 0.36, 0.35)
	var q := c + Vector3(0.55, 0.42, 1.65)
	var lie := Basis(Vector3.UP, PI / 2.0) * Basis(Vector3.RIGHT, PI / 2.0)
	lathe(Transform3D(lie, q - lie * Vector3(0, 0.42, 0)), prof, "wood", 9)
	for sz: float in [-0.25, 0.25]:
		box(Transform3D(Basis.IDENTITY, Vector3(q.x + sz, 0.1, q.z)), Vector3(0.08, 0.2, 0.7), "wood_dark", 2)
	box(Transform3D(Basis.IDENTITY, Vector3(q.x + 0.46, q.y - 0.05, q.z)), Vector3(0.12, 0.05, 0.05), "iron", 1)
	lathe(Transform3D(Basis.IDENTITY, Vector3(q.x + 0.53, 0.0, q.z)), [Vector2(0.0, 0.0), Vector2(0.06, 0.0), Vector2(0.07, 0.14), Vector2(0.0, 0.14)], "clay", 7)


func _hall_floor() -> void:
	var g := 0.5
	var hx := W / 2.0 + 0.5
	var hz := L / 2.0 + 0.5
	for i in int(round(hx * 2.0 / g)):
		for j in int(round(hz * 2.0 / g)):
			var x := -hx + i * g
			var z := -hz + j * g
			face([Vector3(x, 0, z), Vector3(x + g, 0, z), Vector3(x + g, 0, z + g), Vector3(x, 0, z + g)], Vector3.UP, "earth", 1, "world", 0.3)
	# Flagstones down the nave, door to hearth.
	var z := L / 2.0 - 0.5
	while z > TABLE_Z + 0.4:   # flagstones from the door to the table
		for side: float in [-0.36, 0.36]:
			var q := Vector3(side + rng.randf_range(-0.08, 0.08), 0.02, z + rng.randf_range(-0.08, 0.08))
			box(Transform3D(Basis(Vector3.UP, rng.randf_range(-0.25, 0.25)), q), Vector3(rng.randf_range(0.5, 0.66), 0.05, rng.randf_range(0.4, 0.52)),
					"flag", rng.randi_range(0, 2), ["-y"], "")
		z -= 0.58
	for i in 14:
		var side := i % 4
		var p: Vector3
		match side:
			0: p = Vector3(rng.randf_range(-W / 2, -3.6), 0, -L / 2.0 + rng.randf_range(0.3, 1.2))
			1: p = Vector3(rng.randf_range(3.6, W / 2), 0, -L / 2.0 + rng.randf_range(0.3, 1.2))
			2: p = Vector3(-W / 2.0 + rng.randf_range(0.3, 1.0), 0, rng.randf_range(-L / 2, L / 2))
			_: p = Vector3(W / 2.0 - rng.randf_range(0.3, 1.0), 0, rng.randf_range(-L / 2, L / 2))
		_moss_patch(p, rng.randf_range(0.35, 0.7))


func _hall_walls() -> void:
	# Long walls: dry-stone footing, upright planks to the plate.
	for side: int in [-1, 1]:
		var out := Vector3(side, 0, 0)
		_footing(W / 2.0, L / 2.0, out, Vector3.UP.cross(out), false)
		var z := -L / 2.0 - 0.2
		while z < L / 2.0 + 0.2:
			var w := rng.randf_range(0.3, 0.46)
			var x := side * (W / 2.0 + 0.12)
			face([Vector3(x, FOOT_H - 0.06, z), Vector3(x, FOOT_H - 0.06, z + w - 0.02), Vector3(x, PLATE + 0.25, z + w - 0.02), Vector3(x, PLATE + 0.25, z)],
					-out, "wood", rng.randi_range(1, 3), "long")
			z += w
	# End walls: planks up to the roof line, the door cut out of the south one.
	for end: int in [-1, 1]:
		var out := Vector3(0, 0, end)
		_footing(L / 2.0, W / 2.0, out, Vector3.UP.cross(out), end == 1)
		var x := -W / 2.0 - 0.2
		while x < W / 2.0 + 0.2:
			var w := rng.randf_range(0.3, 0.46)
			var x2 := minf(x + w, W / 2.0 + 0.2)
			var zz := end * (L / 2.0 + 0.12)
			var low := FOOT_H - 0.06
			if end == 1 and absf((x + x2) / 2.0) < DOOR_HALF + 0.1:
				low = DOOR_H
			face([Vector3(x, low, zz), Vector3(x2 - 0.02, low, zz), Vector3(x2 - 0.02, _roof_y(x2) + 0.3, zz), Vector3(x, _roof_y(x) + 0.3, zz)],
					-out, "wood", rng.randi_range(1, 3), "long")
			x = x2


## Posts, plates, purlins, tie beams, rafters and the ridge.
func _hall_frame() -> void:
	for side: int in [-1, 1]:
		for z: float in BAYS:
			var p := Vector3(side * NAVE_X, 0, z)
			rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), PURLIN, 0.17, "wood", 1.0, 0.9, 6, 2, "long")
			rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p - Vector3(0, 0.05, 0)), 0.14, 0.3, "stone", 1.0, 0.8, 6, 1)
			shadow_round(p, 0.3, 0.35)
			# Wall post and the aisle beam from it to the roof post.
			box(Transform3D(Basis.IDENTITY, Vector3(side * (W / 2.0 - 0.1), PLATE / 2.0, z)), Vector3(0.24, PLATE, 0.24), "wood", 2)
			var span := W / 2.0 - NAVE_X
			box(Transform3D(Basis.IDENTITY, Vector3(side * (NAVE_X + span / 2.0), PLATE - 0.1, z)), Vector3(span, 0.18, 0.2), "wood_dark", 1)
			# Rafters: wall plate to purlin, purlin to ridge.
			_beam(Vector3(side * (W / 2.0), PLATE + 0.2, z), Vector3(side * NAVE_X, PURLIN + 0.2, z), 0.16, 0.2)
			_beam(Vector3(side * NAVE_X, PURLIN + 0.2, z), Vector3(0, RIDGE + 0.05, z), 0.16, 0.2)
		box(Transform3D(Basis.IDENTITY, Vector3(side * NAVE_X, PURLIN + 0.1, 0)), Vector3(0.26, 0.24, L + 0.3), "wood_dark", 1)
		box(Transform3D(Basis.IDENTITY, Vector3(side * (W / 2.0 - 0.1), PLATE + 0.1, 0)), Vector3(0.26, 0.22, L + 0.3), "wood_dark", 1)
	for z: float in BAYS:
		box(Transform3D(Basis(Vector3.BACK, rng.randf_range(-0.01, 0.01)), Vector3(0, PURLIN - 0.2, z)), Vector3(NAVE_X * 2.0 + 0.3, 0.22, 0.24), "wood_dark", rng.randi_range(0, 1))
	box(Transform3D(Basis.IDENTITY, Vector3(0, RIDGE, 0)), Vector3(0.22, 0.26, L + 0.3), "wood_dark", 2)


## A square timber from `a` to `b`.
func _beam(a: Vector3, b: Vector3, w: float, h: float, key := "wood_dark", tone := 1) -> void:
	var d := b - a
	var up := Vector3.UP if absf(d.normalized().y) < 0.95 else Vector3.RIGHT
	box(Transform3D(Basis.looking_at(d.normalized(), up), (a + b) / 2.0), Vector3(w, h, d.length()), key, tone)


## 0 = roofed; 1 = the smoke hole (always open); 2 = fallen in while the hall
## is ruined (mended with the banners).
func _roof_gap(strip: String, z: float) -> int:
	if strip.begins_with("nave_in") and absf(z - HEARTH_Z) < 1.0:
		return 1
	if strip.begins_with("aisle") and strip.ends_with("e") and z > -7.6 and z < -5.4:
		return 2   # the north-east corner
	if strip == "nave_out_w" and z > 3.4 and z < 5.2:
		return 2   # over the south-west of the nave
	return 0


## The underside of the roof: plank panels on the rafters, with the gaps.
func _hall_roof() -> void:
	var lift := 0.32
	for side: int in [-1, 1]:
		var tag := "w" if side < 0 else "e"
		var mid_n := NAVE_X / 2.0
		var mid_a := (NAVE_X + W / 2.0) / 2.0
		var strips := [
			["nave_in_" + tag, 0.0, mid_n], ["nave_out_" + tag, mid_n, NAVE_X],
			["aisle_in_" + tag, NAVE_X, mid_a], ["aisle_out_" + tag, mid_a, W / 2.0 + 0.3],
		]
		for s in strips:
			var x0: float = side * (s[1] as float)
			var x1: float = side * (s[2] as float)
			var y0 := _roof_y(x0) + lift
			var y1 := _roof_y(x1) + lift
			var z := -L / 2.0 - 0.25
			while z < L / 2.0 + 0.25 - 0.01:
				var z2 := z + 0.5
				var pts := [Vector3(x0, y0, z), Vector3(x1, y1, z), Vector3(x1, y1, z2), Vector3(x0, y0, z2)]
				var n := ((pts[2] as Vector3) - (pts[0] as Vector3)).cross((pts[1] as Vector3) - (pts[0] as Vector3)).normalized()
				if n.y > 0:
					n = -n
				var gap := _roof_gap(s[0], (z + z2) / 2.0)
				var tone := rng.randi_range(1, 3)
				if gap == 0:
					face(pts, n, "wood_dark", tone, "long")
				elif gap == 2:
					_patch.append([pts, n])
				z = z2


func _hall_door() -> void:
	var z := L / 2.0 - 0.02
	for sx: float in [-DOOR_HALF - 0.14, DOOR_HALF + 0.14]:
		box(Transform3D(Basis.IDENTITY, Vector3(sx, DOOR_H / 2.0, z)), Vector3(0.28, DOOR_H, 0.34), "wood_dark", 1)
	box(Transform3D(Basis.IDENTITY, Vector3(0, DOOR_H + 0.16, z)), Vector3(DOOR_HALF * 2.0 + 0.9, 0.32, 0.38), "wood_dark", 0)
	face([Vector3(-DOOR_HALF, 0, z + 0.3), Vector3(DOOR_HALF, 0, z + 0.3), Vector3(DOOR_HALF, DOOR_H, z + 0.3), Vector3(-DOOR_HALF, DOOR_H, z + 0.3)],
			Vector3.FORWARD, "dark", 2)
	# A stone threshold.
	box(Transform3D(Basis.IDENTITY, Vector3(0, 0.03, z - 0.25)), Vector3(DOOR_HALF * 2.0 + 0.3, 0.06, 0.6), "flag", 1, ["-y"], "")


func _hall_lights() -> void:
	var g := Node3D.new()
	g.name = "Lights"
	room.add_child(g)
	var fl := load("res://scripts/scenery/flicker_light.gd")
	# Ruined: moonlight down the smoke hole. It goes once the roof is mended
	# and the door torches burn, so no more than two lights are ever lit
	# (the hearth's own light is on the hearth station).
	var moon := OmniLight3D.new()
	moon.name = "MoonShaft"
	moon.light_color = Color("#a9b8ff")
	moon.light_energy = 1.8
	moon.omni_range = 11.0
	moon.omni_attenuation = 1.0
	moon.position = Vector3(0, 4.2, 0.6)
	moon.set_meta("restore_until", 2)
	g.add_child(moon)
	var torch := OmniLight3D.new()
	torch.name = "DoorTorches"
	torch.light_color = Color("#ffa24a")
	torch.light_energy = 2.0
	torch.omni_range = 10.0
	torch.omni_attenuation = 1.1
	torch.position = Vector3(0, 2.4, 6.4)
	torch.set_script(fl)
	torch.set_meta("flicker", 0.06)
	torch.set_meta("restore_from", 2)
	g.add_child(torch)


func _hall_colliders() -> void:
	var g := Node3D.new()
	g.name = "Collision"
	room.add_child(g)
	_col(g, "floor", Vector3(0, -0.1, 0), Vector3(W + 1.0, 0.2, L + 1.0))
	_col(g, "wall", Vector3(0, 1.25, -L / 2.0 - 0.3), Vector3(W + 1.0, 2.5, 0.6))
	_col(g, "wall", Vector3(0, 1.25, L / 2.0 + 0.3), Vector3(W + 1.0, 2.5, 0.6))
	_col(g, "wall", Vector3(-W / 2.0 - 0.3, 1.25, 0), Vector3(0.6, 2.5, L + 1.0))
	_col(g, "wall", Vector3(W / 2.0 + 0.3, 1.25, 0), Vector3(0.6, 2.5, L + 1.0))
	for side: int in [-1, 1]:
		for z: float in BAYS:
			_col(g, "wall", Vector3(side * NAVE_X, 1.5, z), Vector3(0.4, 3.0, 0.4))
	_col(g, "wall", Vector3(0, 0.6, DAIS_Z), Vector3(3.3, 1.2, 0.9))           # dais and high seat
	_col(g, "wall", Vector3(-W / 2.0 + 0.65, 0.45, 5.45), Vector3(1.5, 0.9, 3.1))  # mead barrels


# ============================================================ restoration

## Ruined: what fell through the two roof holes, and what grew.
func _ruined_roof() -> void:
	# North-east corner: planks, stones and a drift of snow under the hole.
	var c := Vector3(5.4, 0, -7.0)
	for i in 9:
		var p := c + Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.6, 0.6))
		rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p - Vector3(0, 0.03, 0)), rng.randf_range(0.12, 0.3), rng.randf_range(0.14, 0.28), "stone", 1.0, 0.5, 6, 2)
	for i in 6:
		var p := c + Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(0.06, 0.3), rng.randf_range(-0.6, 0.6))
		var b := Basis(Vector3.UP, rng.randf_range(0, TAU)) * Basis(Vector3.RIGHT, rng.randf_range(-0.35, 0.35))
		box(Transform3D(b, p), Vector3(0.24, 0.04, rng.randf_range(0.9, 1.6)), "wood_dark", rng.randi_range(1, 2))
	_snow(c + Vector3(0.0, 0, 0.0), 0.95)
	for p: Vector3 in [c + Vector3(-1.2, 0, 0.3), c + Vector3(-1.0, 0, -0.4), c + Vector3(0.6, 0, 0.9)]:
		_mushroom(p, rng.randf_range(0.06, 0.1))
	# South-west of the nave: a rafter down, leaning on the post, snow under it.
	_beam(Vector3(-3.7, 0.08, 4.5), Vector3(-2.62, 3.9, 4.35), 0.18, 0.2, "wood_dark", 2)
	_beam(Vector3(-3.9, 0.07, 3.6), Vector3(-2.9, 0.07, 5.3), 0.16, 0.14, "wood_dark", 1)
	_snow(Vector3(-2.0, 0, 4.3), 0.9)
	for i in 4:
		var p := Vector3(-2.9 + rng.randf_range(-0.6, 0.6), 0, 4.3 + rng.randf_range(-0.6, 0.6))
		rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p - Vector3(0, 0.03, 0)), rng.randf_range(0.1, 0.2), rng.randf_range(0.12, 0.2), "stone", 1.0, 0.5, 6, 2)


## Old thatch come down through the hole: a low ragged heap with loose straws
## (it was a flat sheet of snow until 2026-12-24, with green fields outside).
func _snow(c: Vector3, r: float) -> void:
	var n := 11
	var rings := []
	for q: Array in [[1.0, 0.004], [0.66, 0.07], [0.3, 0.13]]:
		var ring := []
		for k in n:
			var a := TAU * k / n
			ring.append(c + Vector3(cos(a) * r * float(q[0]) * rng.randf_range(0.8, 1.15), float(q[1]) * rng.randf_range(0.7, 1.3), sin(a) * r * float(q[0]) * rng.randf_range(0.7, 1.0)))
		rings.append(ring)
	for i in 2:
		for k in n:
			var m := (k + 1) % n
			for tri: Array in [[rings[i][k], rings[i][m], rings[i + 1][m]], [rings[i][k], rings[i + 1][m], rings[i + 1][k]]]:
				var nn := ((tri[1] - tri[0]) as Vector3).cross(tri[2] - tri[0]).normalized()
				face(tri, nn if nn.y > 0.0 else -nn, "sack", rng.randi_range(2, 3))
	for k in n:
		face([rings[2][k], rings[2][(k + 1) % n], c + Vector3(0, 0.15, 0)], Vector3.UP, "sack", 2)
	for i in 46:
		var a := rng.randf_range(0, TAU)
		var d := r * sqrt(rng.randf()) * 1.25
		var p := c + Vector3(cos(a) * d, 0.02 + maxf(0.0, 0.14 * (1.0 - d / r)), sin(a) * d * 0.85)
		var b := Basis(Vector3.UP, rng.randf_range(0, TAU)) * Basis(Vector3.RIGHT, rng.randf_range(-0.25, 0.25))
		box(Transform3D(b, p), Vector3(0.018, 0.012, rng.randf_range(0.2, 0.5)), "sack", rng.randi_range(0, 2), ["-y"])


## Plain brown mushrooms (Casey, 2026-12-24: no glow), a small troop.
func _mushroom(p: Vector3, s: float) -> void:
	_model(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3.ONE * s * 12.0), p), "barrow_mushrooms_b")


## Two chapters cleansed: the roof is whole, banners and shields hang on the
## roof posts, the door torches burn.
func _mended() -> void:
	for p in _patch:
		face(p[0], p[1], "wood", rng.randi_range(1, 2), "long")
	if has_model(SHELL_MODEL):
		_model(Transform3D.IDENTITY, PATCH_MODEL)
	if not _model(Transform3D.IDENTITY, "hall_banners"):
		for z: float in [-2.0, 2.0]:
			_banner(Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(-NAVE_X - 0.05, 3.9, z)), 0.8, 1.6)
			_banner(Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(NAVE_X + 0.05, 3.9, z)), 0.8, 1.6)
		var cols := [["paint_blue", "paint_cream"], ["paint_red", "paint_black"], ["paint_cream", "paint_red"], ["paint_black", "paint_cream"]]
		var i := 0
		for z: float in [-6.0, 6.0]:
			for side: int in [-1, 1]:
				var ks: Array = cols[i % cols.size()]
				i += 1
				_shield(Transform3D(Basis(Vector3.UP, -side * PI / 2.0), Vector3(side * (NAVE_X - 0.2), 2.6, z)), 0.34, ks[0], ks[1])
	for sx: float in TORCH_X:
		var p := Vector3(sx, 1.9, L / 2.0 - 0.3)
		_coals(p + Vector3(0, 0.02, 0), 0.08)
		flame(p, 0.4, 0.22, 0.8)
		pool(Vector3(p.x, 0, p.z - 1.0), 3.2, Color(1.0, 0.5, 0.2, 0.28))


# ============================================================ stations

func _continue_stone(parent: Node) -> void:
	var s := _station(parent, "Continue", "continue", "Continue",
			"Touch the stone to carry on your campaign\nwhere you left it.",
			Vector3(-0.58, 0, 5.61), atan2(0.58, 0.69), Vector3(0, 0, 0.9), 0.9, 1.45)
	# A dressed standing stone with a gold arrow let in (Blender), else boxes.
	if not _model(Transform3D.IDENTITY, "continue_stone"):
		rock(Transform3D(Basis.IDENTITY, Vector3(0, -0.05, 0)), 1.25, 0.27, "rune", 0.55, 0.72, 7, 3)
		# A gold rune let into the face: an arrow up (go on).
		var zf := 0.16
		box(Transform3D(Basis(Vector3.RIGHT, -0.09), Vector3(0, 0.72, zf - 0.03)), Vector3(0.05, 0.5, 0.03), "gold", 0)
		for sx: float in [-1.0, 1.0]:
			box(Transform3D(Basis(Vector3.RIGHT, -0.09) * Basis(Vector3.BACK, sx * 0.75), Vector3(sx * 0.085, 0.86, zf - 0.045)), Vector3(0.05, 0.26, 0.03), "gold", 0)
		for i in 5:
			var a := TAU * i / 5.0 + 0.4
			rock(Transform3D(Basis(Vector3.UP, a), Vector3(cos(a) * 0.3, -0.03, sin(a) * 0.24)), rng.randf_range(0.1, 0.16), 0.11, "stone", 1.0, 0.6, 6, 1)
	_stand_mark(Vector3(0, 0, 0.9))
	_mesh_node(s, "Mesh", _take("continue"))
	_col(s, "wall", Vector3(0, 0.6, 0), Vector3(0.56, 1.2, 0.36))


func _hearth_station(parent: Node) -> void:
	var s := _station(parent, "Hearth", "hearth", "Hearth and\nready ring",
			"Everyone stands in the gold ring to start.\nGuests arrive here. The host chooses.",
			Vector3(0, 0, HEARTH_Z), 0.0, Vector3(0, 0, RING), 1.0, 2.5, RING)
	# A long hearth with a cauldron on its tripod (Blender), else a ring of rocks.
	if not _model(Transform3D.IDENTITY, "hearth"):
		for i in 12:
			var a := TAU * i / 12.0
			rock(Transform3D(Basis(Vector3.UP, a), Vector3(cos(a) * 0.9, -0.02, sin(a) * 0.9)), rng.randf_range(0.2, 0.3), 0.23, "stone", 1.0, 0.6, 6, 2)
		face([Vector3(-0.7, 0.02, -0.7), Vector3(0.7, 0.02, -0.7), Vector3(0.7, 0.02, 0.7), Vector3(-0.7, 0.02, 0.7)], Vector3.UP, "paint_black", 2)
	# The gold ready ring.
	var n := 44
	for i in n:
		var a := TAU * (i + 0.5) / n
		box(Transform3D(Basis(Vector3.UP, -a), Vector3(cos(a) * RING, 0.012, sin(a) * RING)), Vector3(0.09, 0.022, TAU * RING / n * 0.86), "gold", i % 2, ["-y"])
	pool(Vector3.ZERO, RING * 2.0 + 1.2, Color(1.0, 0.78, 0.3, 0.1))
	_mesh_node(s, "Mesh", _take("hearth"))

	# Cold until the first chapter is cleansed: charred logs, ash, a wisp of
	# the corruption that put it out.
	if not _model(Transform3D.IDENTITY, "hearth_cold"):
		for i in 4:
			var a := TAU * i / 4.0 + 0.5
			box(Transform3D(Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, rng.randf_range(-0.12, 0.12)), Vector3(cos(a) * 0.2, 0.09, sin(a) * 0.2)), Vector3(0.12, 0.12, 0.8), "paint_black", 1)
		for i in 5:
			blob(Transform3D(Basis.IDENTITY, Vector3(rng.randf_range(-0.45, 0.45), 0.05, rng.randf_range(-0.45, 0.45))), rng.randf_range(0.1, 0.18), "stone", 0.45, 5)
	for p: Vector3 in [Vector3(0.5, 0.02, 0.35), Vector3(-0.42, 0.02, -0.3)]:
		_mushroom(p, 0.07)
	var cold := _mesh_node(s, "Cold", _take("hearth_cold"))
	cold.set_meta("restore_until", 1)

	# Burning from then on.
	if not _model(Transform3D.IDENTITY, "hearth_fire"):
		for i in 5:
			var a := TAU * i / 5.0 + 0.3
			var foot := Vector3(cos(a) * 0.5, 0.05, sin(a) * 0.5)
			_beam(foot, Vector3(0, 0.5, 0), 0.11, 0.11, "wood_dark", 2)
		for i in 8:
			blob(Transform3D(Basis.IDENTITY, Vector3(rng.randf_range(-0.45, 0.45), 0.04, rng.randf_range(-0.4, 0.4))), rng.randf_range(0.05, 0.09), "ember", 0.5, 5)
	flame(Vector3(0, 0.08, 0), 0.8, 0.58, 0.0)
	flame(Vector3(0.22, 0.05, 0.1), 0.5, 0.3, 0.0)
	flame(Vector3(-0.2, 0.05, -0.08), 0.55, 0.34, 0.0)
	halo(Vector3(0, 0.5, 0), 2.0, Color(1.0, 0.5, 0.15, 0.5))
	pool(Vector3.ZERO, 5.0, Color(1.0, 0.45, 0.15, 0.25))
	var fire := _mesh_node(s, "Fire", _take("hearth_fire"))
	fire.set_meta("restore_from", 1)

	var light := OmniLight3D.new()
	light.name = "HearthLight"
	light.light_color = Color("#ffa04a")
	light.light_energy = 2.8
	light.omni_range = 15.0
	light.omni_attenuation = 1.1
	light.position = Vector3(0, 1.6, 0)
	light.set_script(load("res://scripts/scenery/flicker_light.gd"))
	light.set_meta("restore_from", 1)
	s.add_child(light)
	_col(s, "wall", Vector3(0, 0.4, 0), Vector3(1.9, 0.8, 1.9))


## The long table down the middle of the hall: benches either side, mugs, and
## the campaign map spread over its near end (that end is the map station).
## The station's origin is the middle of the map end; the table runs back
## along its -z. It grows as the hall is restored (Casey, 2026-12-14): only
## the map end stands in the ruined hall, the rest lies wrecked; the middle
## is mended with the first cleansed chapter, the far end with the second,
## the feast is laid with the third (and a second table, `_second_table`).
## All of it belongs to the station, so it moves with the table.
const TABLE_PARTS := [[0.0, -2.0, [-0.4, -1.9]], [-2.0, -3.7, [-3.6]], [-3.7, -TABLE_LEN, [-TABLE_LEN + 0.1]]]


func _map_table(parent: Node) -> void:
	var s := _station(parent, "MapTable", "map", "Campaign map",
			"Campaign and Quick play: pick a chapter on\nthe map of Golfhalla. Cursed ones glow red.",
			Vector3(0, 0, TABLE_Z), 0.0, Vector3(0, 0, 0.75), 1.0, 1.35)
	var top := TABLE_H
	var head: Array = TABLE_PARTS[0]
	_table_part(head[0], head[1], head[2])
	# The map: a hide with the chapters as lumps along a path, the first
	# cleansed (moss), the rest cursed (an ember each); a model of the hall at
	# the near corner and a lantern.
	box(Transform3D(Basis(Vector3.UP, 0.03), Vector3(0, top + 0.012, -0.7)), Vector3(0.95, 0.02, 1.15), "sack", 0, ["-y"])
	var spots := [Vector3(-0.22, top, -0.3), Vector3(0.18, top, -0.55), Vector3(-0.15, top, -0.85), Vector3(0.2, top, -1.1)]
	for i in spots.size():
		var p: Vector3 = spots[i]
		rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), rng.randf_range(0.08, 0.13), 0.1, "moss" if i == 0 else "rune", 1.0, 0.5, 6, 2)
		if i > 0:
			blob(Transform3D(Basis.IDENTITY, p + Vector3(0, 0.18, 0)), 0.03, "ember", 1.0, 5)
		if i < spots.size() - 1:
			_beam(p + Vector3(0, 0.03, 0), (spots[i + 1] as Vector3) + Vector3(0, 0.03, 0), 0.03, 0.01, "paint_cream", 1)
	box(Transform3D(Basis.IDENTITY, Vector3(0.33, top + 0.06, -0.2)), Vector3(0.1, 0.08, 0.16), "wood", 0)
	var lp := Vector3(-0.4, top, -1.45)
	box(Transform3D(Basis.IDENTITY, lp + Vector3(0, 0.12, 0)), Vector3(0.14, 0.24, 0.14), "iron", 1)
	flame(lp + Vector3(0, 0.14, 0), 0.12, 0.07, 0.5)
	_mug(Vector3(0.36, top, -1.6), 1.0)
	_stand_mark(Vector3(0, 0, 0.75))
	_mesh_node(s, "Mesh", _take("long_table"))
	_table_cols(s, head[0], head[1])

	# The rest of the table, a part per cleansed chapter: wrecked until then.
	for k in range(1, TABLE_PARTS.size()):
		var part: Array = TABLE_PARTS[k]
		var z0: float = part[0]
		var z1: float = part[1]
		_table_wreck(z0, z1)
		var wreck := _mesh_node(s, "Wreck%d" % k, _take("long_table_wreck_%d" % k))
		wreck.set_meta("restore_until", k)
		var grown := Node3D.new()
		grown.name = "Part%d" % k
		grown.set_meta("restore_from", k)
		s.add_child(grown)
		_table_part(z0, z1, part[2])
		var n := int(round(absf(z1 - z0) / 0.6))
		for i in n:
			var side := -1.0 if (i + k) % 2 == 0 else 1.0
			_mug(Vector3(side * 0.36, top, z0 - 0.3 - i * (absf(z1 - z0) - 0.4) / maxf(n - 1, 1)), side)
		_mesh_node(grown, "Mesh", _take("long_table_part_%d" % k))
		_table_cols(grown, z0, z1)

	# Until the feast: mugs knocked over and spilt, mushrooms at a trestle.
	# One set per part, shown while that part stands.
	for k in TABLE_PARTS.size():
		var part: Array = TABLE_PARTS[k]
		var z0: float = part[0] - (1.5 if k == 0 else 0.3)
		var z1: float = part[1] + 0.2
		var z := z0
		var i := 0
		while z > z1:
			var side := 1.0 if i % 2 == 0 else -1.0
			_mug(Vector3(side * rng.randf_range(0.12, 0.38), top, z), side, true)
			_flat_disc(Vector3(side * 0.2, top + 0.004, z + 0.1), rng.randf_range(0.1, 0.15), 7, "dark", 1)
			z -= 0.7
			i += 1
		if k > 0:
			_mushroom(Vector3(0.2, 0.0, (part[2] as Array)[0] + 0.12), 0.07)
		var tipped := _mesh_node(s, "Tipped%d" % k, _take("long_table_tipped_%d" % k))
		if k > 0:
			tipped.set_meta("restore_from", k)
		tipped.set_meta("restore_until", 3)

	# Three chapters cleansed: the feast. Platters, bread, a roast, horns,
	# candles and a full mug at every place.
	_feast_on(0.0, -1.8, 7)
	var feast := _mesh_node(s, "Feast", _take("long_table_feast"))
	feast.set_meta("restore_from", 3)


## One stretch of a long table from z0 back to z1 (z1 < z0), middle at x
## `cx`: top, trestles at `trestles`, a stretcher, benches either side.
func _table_part(z0: float, z1: float, trestles: Array, cx := 0.0) -> void:
	var mid := (z0 + z1) / 2.0
	var span := absf(z0 - z1)
	if _model(Transform3D(Basis.IDENTITY, Vector3(cx, 0, 0)), _table_model(z0, cx)):
		shadow_box(Vector3(cx, 0, mid), Vector2(1.5, span / 2.0), 0.35)
		return
	box(Transform3D(Basis.IDENTITY, Vector3(cx, TABLE_H - 0.04, mid)), Vector3(TABLE_W, 0.08, span - 0.02), "wood", rng.randi_range(0, 2))
	for z: float in trestles:
		box(Transform3D(Basis.IDENTITY, Vector3(cx, (TABLE_H - 0.08) / 2.0, z)), Vector3(TABLE_W - 0.2, TABLE_H - 0.08, 0.1), "wood_dark", 1)
		box(Transform3D(Basis.IDENTITY, Vector3(cx, 0.04, z)), Vector3(TABLE_W - 0.1, 0.08, 0.16), "wood_dark", 2)
		for side: float in [-1.0, 1.0]:
			box(Transform3D(Basis.IDENTITY, Vector3(cx + side * BENCH_X, 0.2, z)), Vector3(0.26, 0.4, 0.08), "wood_dark", 1)
	box(Transform3D(Basis.IDENTITY, Vector3(cx, 0.3, mid)), Vector3(0.1, 0.08, span), "wood_dark", 2)
	for side: float in [-1.0, 1.0]:
		box(Transform3D(Basis.IDENTITY, Vector3(cx + side * BENCH_X, 0.42, mid)), Vector3(0.34, 0.07, span - 0.04), "wood", 2)
	shadow_box(Vector3(cx, 0, mid), Vector2(1.5, span / 2.0), 0.35)


## The Blender model of the table stretch starting at z0 (tools/blender/hub_props.py).
func _table_model(z0: float, cx: float) -> String:
	if cx != 0.0:
		return "table_second"
	if is_zero_approx(z0):
		return "table_head"
	return "table_part1" if absf(z0 - float(TABLE_PARTS[1][0])) < 0.01 else "table_part2"


## Walk blockers for that stretch: the table and both benches.
func _table_cols(parent: Node3D, z0: float, z1: float, cx := 0.0) -> void:
	var mid := (z0 + z1) / 2.0
	var span := absf(z0 - z1)
	_col(parent, "wall", Vector3(cx, TABLE_H / 2.0, mid), Vector3(TABLE_W + 0.05, TABLE_H, span))
	for side: float in [-1.0, 1.0]:
		_col(parent, "wall", Vector3(cx + side * BENCH_X, 0.23, mid), Vector3(0.36, 0.46, span))


## The same stretch wrecked: top boards fallen, a trestle on its side, bench
## planks on the floor, snow blown in. Low enough to step over (no blocker).
func _table_wreck(z0: float, z1: float) -> void:
	var mid := (z0 + z1) / 2.0
	var span := absf(z0 - z1)
	if _model(Transform3D.IDENTITY, _table_model(z0, 0.0).replace("part", "wreck")):
		_snow(Vector3(rng.randf_range(-0.3, 0.3), 0.0, mid), 0.6)
		return
	for i in 3:
		var p := Vector3(rng.randf_range(-0.4, 0.4), 0.05 + i * 0.03, mid + rng.randf_range(-span * 0.25, span * 0.25))
		box(Transform3D(Basis(Vector3.UP, rng.randf_range(-0.35, 0.35)) * Basis(Vector3.BACK, rng.randf_range(-0.12, 0.12)), p), Vector3(0.34, 0.05, span * rng.randf_range(0.6, 0.9)), "wood", 2)
	box(Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3(0.1, 0.06, z1 + 0.35)), Vector3(TABLE_W - 0.2, 0.6, 0.1), "wood_dark", 2)
	for side: float in [-1.0, 1.0]:
		box(Transform3D(Basis(Vector3.UP, side * rng.randf_range(0.05, 0.2)), Vector3(side * (BENCH_X + 0.1), 0.04, mid)), Vector3(0.32, 0.06, span * 0.8), "wood", 3)
	_snow(Vector3(rng.randf_range(-0.3, 0.3), 0.0, mid), 0.6)


## A feast down a table whose middle is at x `cx`: `n` places from z `z_from`
## back, 0.55 m apart.
func _feast_on(cx: float, z_from: float, n: int) -> void:
	var top := TABLE_H
	for i in n:
		var z := z_from - i * 0.55
		var side := 1.0 if i % 2 == 0 else -1.0
		lathe(Transform3D(Basis.IDENTITY, Vector3(cx - side * 0.3, top, z)), [Vector2(0.0, 0.0), Vector2(0.13, 0.0), Vector2(0.15, 0.025), Vector2(0.0, 0.025)], "clay" if i % 3 else "gold", 7)
		_mug(Vector3(cx + side * 0.42, top, z - 0.2), side)
		if i % 2 == 0:
			blob(Transform3D(Basis.IDENTITY, Vector3(cx - side * 0.3, top + 0.06, z)), 0.07, "clay", 0.6, 6)
		else:
			rock(Transform3D(Basis(Vector3.BACK, side * 1.35), Vector3(cx - side * 0.05, top + 0.05, z - 0.1)), 0.3, 0.045, "bone", 1.0, 0.15, 5, 2)
	var last := z_from - (n - 1) * 0.55
	for z: float in [lerpf(z_from, last, 0.15), lerpf(z_from, last, 0.85)]:
		lathe(Transform3D(Basis.IDENTITY, Vector3(cx, top, z)), [Vector2(0.0, 0.0), Vector2(0.26, 0.0), Vector2(0.28, 0.04), Vector2(0.0, 0.04)], "wood_dark", 8)
		blob(Transform3D(Basis.IDENTITY, Vector3(cx, top + 0.1, z)), 0.16, "paint_red", 0.6, 7)
		blob(Transform3D(Basis.IDENTITY, Vector3(cx + 0.05, top + 0.17, z - 0.03)), 0.09, "clay", 0.7, 6)
	for t: float in [0.0, 0.5, 1.0]:
		var z := lerpf(z_from - 0.1, last - 0.1, t)
		lathe(Transform3D(Basis.IDENTITY, Vector3(cx, top, z)), [Vector2(0.03, 0.0), Vector2(0.025, 0.18), Vector2(0.0, 0.18)], "wax", 5)
		flame(Vector3(cx, top + 0.2, z), 0.1, 0.05, 0.4)
	pool(Vector3(cx, top + 0.005, (z_from + last) / 2.0), 2.8, Color(1.0, 0.6, 0.25, 0.18))


## Three chapters cleansed: the hall has outgrown one table. A second long
## table with its own feast stands in the west aisle.
func _second_table(parent: Node) -> void:
	var n := Node3D.new()
	n.name = "SecondTable"
	n.set_meta("restore_from", 3)
	parent.add_child(n)
	_table_part(SECOND_Z0, SECOND_Z1, [SECOND_Z0 - 0.4, (SECOND_Z0 + SECOND_Z1) / 2.0, SECOND_Z1 + 0.4], SECOND_X)
	_feast_on(SECOND_X, SECOND_Z0 - 0.35, 9)
	var mi := _mesh_node(n, "Mesh", _take("second_table"))
	mi.set_meta("no_merge", true)
	_table_cols(n, SECOND_Z0, SECOND_Z1, SECOND_X)


## A wooden mug at `p` (its foot), handle out to `side` (+x or -x); `tipped`
## lies it on its side, mouth towards the table's edge.
func _mug(p: Vector3, side: float, tipped := false) -> void:
	var b := Basis(Vector3.UP, rng.randf_range(-0.4, 0.4))
	var at := p
	if tipped:
		b = Basis(Vector3.UP, rng.randf_range(-0.8, 0.8)) * Basis(Vector3.BACK, -side * PI / 2.0)
		at = p + Vector3(0, 0.05, 0)
	var xf := Transform3D(b, at)
	lathe(xf, [Vector2(0.0, 0.0), Vector2(0.045, 0.0), Vector2(0.05, 0.13), Vector2(0.0, 0.13)], "wood_dark", 7)
	lathe(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.09, 0)), [Vector2(0.0, 0.0), Vector2(0.051, 0.0), Vector2(0.052, 0.018), Vector2(0.0, 0.018)], "iron", 7)
	box(xf * Transform3D(Basis.IDENTITY, Vector3(side * 0.065, 0.065, 0)), Vector3(0.02, 0.08, 0.025), "wood_dark", 2)
	if not tipped:
		_flat_disc(xf * Vector3(0, 0.12, 0), 0.042, 7, "clay", 2)


## A flat disc facing up (a spill, the mead in a mug), as a fan of triangles.
func _flat_disc(c: Vector3, r: float, n: int, key: String, tone := 1) -> void:
	for k in n:
		var a0 := TAU * k / n
		var a1 := TAU * (k + 1) / n
		face([c, c + Vector3(cos(a0) * r, 0, sin(a0) * r), c + Vector3(cos(a1) * r, 0, sin(a1) * r)], Vector3.UP, key, tone)


func _green_station(parent: Node) -> void:
	var s := _station(parent, "PracticeGreen", "green", "Practice\ngreen",
			"Warm up here (Tab on desktop). The cup opens\nFree play: any hole you like.",
			Vector3(4.5, 0, 2.5), 0.0, Vector3(-1.4, 0, 0.3), 1.5, 2.2, 0.0, Vector3(0.3, 0, -2.0))
	_stand_mark(Vector3(-1.4, 0, 0.3))
	_mesh_node(s, "Mesh", _take("green_mark"))
	# In the editor only: where the green will be built (the game builds the
	# real hole here and drops this).
	box(Transform3D(Basis.IDENTITY, Vector3(0, 0.03, -3.0)), Vector3(2.0, 0.06, 8.0), "moss", 1, ["-y"])
	for sx: float in [-0.95, 0.95]:
		box(Transform3D(Basis.IDENTITY, Vector3(sx, 0.11, -3.0)), Vector3(0.1, 0.15, 8.0), "stone", 1, ["-y"])
	for sz: float in [0.95, -6.95]:
		box(Transform3D(Basis.IDENTITY, Vector3(0, 0.11, sz)), Vector3(2.0, 0.15, 0.1), "stone", 1, ["-y"])
	lathe(Transform3D(Basis.IDENTITY, Vector3(0, 0.07, -6.0)), [Vector2(0.0, 0.0), Vector2(0.08, 0.0), Vector2(0.08, 0.005), Vector2(0.0, 0.005)], "dark", 8)
	box(Transform3D(Basis.IDENTITY, Vector3(0, 0.07, 0)), Vector3(0.3, 0.01, 0.3), "paint_cream", 1, ["-y"])
	var preview := _mesh_node(s, "EditorPreview", _take("green_preview"))
	preview.set_meta("editor_only", true)


func _challenge_board(parent: Node) -> void:
	var s := _station(parent, "ChallengeBoard", "challenges", "Challenge\nputts",
			"Set putts on the practice green.\nBeating them unlocks cosmetics.",
			Vector3(5.2, 0, -5.9), 0.0, Vector3(0, 0, 1.1), 1.2, 2.5)
	if not _model(Transform3D.IDENTITY, "challenge_board"):
		for sx: float in [-0.85, 0.85]:
			box(Transform3D(Basis.IDENTITY, Vector3(sx, 1.0, 0)), Vector3(0.1, 2.0, 0.1), "wood_dark", 1)
		box(Transform3D(Basis.IDENTITY, Vector3(0, 1.45, 0.02)), Vector3(1.8, 1.1, 0.06), "wood", 1)
		box(Transform3D(Basis.IDENTITY, Vector3(0, 1.87, 0.06)), Vector3(0.9, 0.14, 0.02), "paint_cream", 1)
		# Eight tokens: the first three won (gold), the rest still iron.
		for i in 8:
			var p := Vector3(-0.6 + (i % 4) * 0.4, 1.58 - (i / 4) * 0.4, 0.06)
			lathe(Transform3D(Basis(Vector3.RIGHT, PI / 2.0), p), [Vector2(0.0, 0.0), Vector2(0.12, 0.0), Vector2(0.11, 0.03), Vector2(0.0, 0.03)], "gold" if i < 3 else "iron", 8)
	_stand_mark(Vector3(0, 0, 1.1))
	_mesh_node(s, "Mesh", _take("challenge_board"))
	_col(s, "wall", Vector3(0, 1.0, 0), Vector3(1.9, 2.0, 0.24))


func _cosmetics(parent: Node) -> void:
	var s := _station(parent, "Cosmetics", "cosmetics", "Cosmetics",
			"Chest, mirror and rack: balls, putters,\ntrails and the rune stones you have won.",
			Vector3(-5.3, 0, -6.3), atan2(0.6, 0.8), Vector3(0, 0, 1.35), 1.3, 2.4)
	if not _model(Transform3D.IDENTITY, "cosmetics"):
		# The chest, lid open.
		var cxf := Transform3D(Basis.IDENTITY, Vector3(0, 0.26, 0))
		box(cxf, Vector3(0.9, 0.5, 0.55), "wood", 1)
		for sx: float in [-0.33, 0.33]:
			box(cxf * Transform3D(Basis.IDENTITY, Vector3(sx, 0, 0)), Vector3(0.06, 0.52, 0.57), "iron", 1)
		box(cxf * Transform3D(Basis(Vector3.RIGHT, -1.9), Vector3(0, 0.25, -0.27)) * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.27)), Vector3(0.9, 0.08, 0.55), "wood", 0)
		box(cxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.21, 0)), Vector3(0.8, 0.1, 0.45), "gold", 1)
		# The mirror, left.
		var mxf := Transform3D(Basis(Vector3.UP, 0.35), Vector3(-1.15, 0, -0.25))
		box(mxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.95, 0)), Vector3(0.72, 1.75, 0.08), "wood_dark", 1)
		box(mxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.98, 0.045)), Vector3(0.56, 1.5, 0.01), "iron", 0)
		box(mxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.04, 0.1)), Vector3(0.8, 0.08, 0.4), "wood_dark", 2)
		# The putter rack, right.
		var rxf := Transform3D(Basis(Vector3.UP, -0.35), Vector3(1.2, 0, -0.3))
		for sx: float in [-0.5, 0.5]:
			box(rxf * Transform3D(Basis.IDENTITY, Vector3(sx, 0.65, 0)), Vector3(0.08, 1.3, 0.08), "wood_dark", 1)
		box(rxf * Transform3D(Basis.IDENTITY, Vector3(0, 1.2, 0)), Vector3(1.1, 0.07, 0.1), "wood_dark", 1)
		box(rxf * Transform3D(Basis.IDENTITY, Vector3(0, 0.08, 0.12)), Vector3(1.1, 0.07, 0.34), "wood_dark", 2)
		for i in 4:
			var pxf := rxf * Transform3D(Basis(Vector3.RIGHT, -0.16), Vector3(-0.36 + i * 0.24, 0.62, 0.16))
			box(pxf, Vector3(0.025, 1.05, 0.025), "iron" if i % 2 else "wood", 0)
			box(pxf * Transform3D(Basis.IDENTITY, Vector3(0.04, -0.5, 0)), Vector3(0.12, 0.035, 0.04), "iron" if i != 1 else "gold", 1)
		# Won rune stones on a shelf above.
		for sx: float in [-1.25, 1.25]:
			box(Transform3D(Basis.IDENTITY, Vector3(sx, 0.98, -0.8)), Vector3(0.08, 1.96, 0.08), "wood_dark", 1)
		box(Transform3D(Basis.IDENTITY, Vector3(0, 1.95, -0.8)), Vector3(2.7, 0.06, 0.22), "wood", 1)
		for i in 5:
			var p := Vector3(-0.9 + i * 0.45, 1.98, -0.8)
			rock(Transform3D(Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)), p), 0.2, 0.08, "rune" if i < 2 else "stone", 0.5, 0.7, 6, 1)
			if i < 2:
				box(Transform3D(Basis.IDENTITY, p + Vector3(0, 0.1, 0.045)), Vector3(0.03, 0.1, 0.01), "gold", 0)
	_stand_mark(Vector3(0, 0, 1.35))
	_mesh_node(s, "Mesh", _take("cosmetics"))
	_col(s, "wall", Vector3(0, 0.6, -0.32), Vector3(3.0, 1.2, 1.1))


func _guest_stone(parent: Node) -> void:
	var s := _station(parent, "GuestStone", "guests", "Guest stone",
			"Play together: host and show the room\ncode here, or join a friend's hall.",
			Vector3(-2.1, 0, 7.25), atan2(2.1, -0.95), Vector3(0, 0, 0.9), 1.0, 1.95)
	if not _model(Transform3D.IDENTITY, "guest_stone"):
		rock(Transform3D(Basis.IDENTITY, Vector3(0, -0.05, 0)), 1.4, 0.4, "stone", 0.4, 0.75, 7, 3)
		box(Transform3D(Basis(Vector3.RIGHT, -0.07), Vector3(0, 0.98, 0.15)), Vector3(0.5, 0.3, 0.03), "paint_cream", 0)
		for i in 6:
			box(Transform3D(Basis(Vector3.RIGHT, -0.07) * Basis(Vector3.BACK, rng.randf_range(-0.4, 0.4)), Vector3(-0.19 + i * 0.076, 0.98, 0.17)), Vector3(0.022, 0.16, 0.012), "paint_black", 1)
	_stand_mark(Vector3(0, 0, 0.9))
	_mesh_node(s, "Mesh", _take("guest_stone"))
	_col(s, "wall", Vector3(0, 0.7, 0), Vector3(0.8, 1.4, 0.45))


func _options(parent: Node) -> void:
	var s := _station(parent, "Options", "options", "Options",
			"Comfort, controls, sound and looks.",
			Vector3(2.1, 0, 7.25), atan2(-2.1, -0.95), Vector3(0, 0, 0.9), 1.0, 1.95)
	if not _model(Transform3D.IDENTITY, "options_post"):
		box(Transform3D(Basis.IDENTITY, Vector3(0, 0.75, 0)), Vector3(0.14, 1.5, 0.14), "wood_dark", 1)
		rock(Transform3D(Basis.IDENTITY, Vector3(0, -0.04, 0)), 0.14, 0.26, "stone", 1.0, 0.7, 6, 1)
		box(Transform3D(Basis.IDENTITY, Vector3(0, 1.3, 0.09)), Vector3(0.72, 0.5, 0.05), "wood", 1)
		for i in 3:
			var p := Vector3(-0.22 + i * 0.22, 1.3, 0.12)
			lathe(Transform3D(Basis(Vector3.RIGHT, PI / 2.0), p), [Vector2(0.0, 0.0), Vector2(0.07, 0.0), Vector2(0.06, 0.05), Vector2(0.0, 0.05)], "gold" if i == 1 else "iron", 7)
		# A horn hanging off the side.
		rock(Transform3D(Basis(Vector3.BACK, 2.3), Vector3(0.42, 1.2, 0.05)), 0.34, 0.06, "bone", 1.0, 0.15, 5, 2)
	_stand_mark(Vector3(0, 0, 0.9))
	_mesh_node(s, "Mesh", _take("options"))
	_col(s, "wall", Vector3(0, 0.75, 0.03), Vector3(0.8, 1.5, 0.4))
