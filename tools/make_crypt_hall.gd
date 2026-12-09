extends SceneTree
## Writes res://scenery/crypt_hall.tscn, the first backdrop room (see
## scripts/scenery/scenery.gd), from KayKit Dungeon Remastered pieces.
## Run once; after that the scene is meant to be edited by hand in the Godot
## editor (drag kit pieces from res://assets/kaykit_dungeon/models in), and
## running this again overwrites those edits.
##   godot --headless --path . -s res://tools/make_crypt_hall.gd

const KIT := "res://assets/kaykit_dungeon/models/"
## Kit walls are 4 m wide and 4 m tall; 0.75 makes them 3 m (a crypt hall,
## not a cathedral). Props go in at `PROP` so barrels are about waist high.
const ARCH := 0.75
const PROP := 0.5
## Inside of the room: 7 x 7 floor tiles of 3 m = 21 m square (fits every
## hand-made hole but the 30 m Tile Showroom; 27 m felt empty around the
## 12 x 10 m Crypt Sampler).
const TILES := 7
const TILE := 4.0 * ARCH

var room: Node3D
var rng := RandomNumberGenerator.new()
var flame_mat: StandardMaterial3D
var flame_mesh: SphereMesh


func _init() -> void:
	rng.seed = 7
	room = Node3D.new()
	room.name = "CryptHall"
	flame_mat = StandardMaterial3D.new()
	flame_mat.resource_name = "flame"
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.albedo_color = Color("#F2A541")
	flame_mesh = SphereMesh.new()
	flame_mesh.radius = 0.07
	flame_mesh.height = 0.2
	flame_mesh.radial_segments = 8
	flame_mesh.rings = 4
	flame_mesh.material = flame_mat

	var half := TILES * TILE / 2.0
	_floor(half)
	_walls(half)
	_dress(half)

	_own(room)
	var packed := PackedScene.new()
	var err := packed.pack(room)
	if err == OK:
		DirAccess.make_dir_recursive_absolute("res://scenery")
		err = ResourceSaver.save(packed, "res://scenery/crypt_hall.tscn")
	print("crypt_hall: ", error_string(err), ", ", room.get_child_count(), " pieces")
	room.free()
	quit(0 if err == OK else 1)


func _own(n: Node) -> void:
	for c in n.get_children():
		c.owner = room
		if c.scene_file_path.is_empty():
			_own(c)


func piece(kind: String, pos: Vector3, yaw_deg := 0.0, scale := ARCH, parent: Node3D = null) -> Node3D:
	var path := KIT + kind + ".gltf.glb"
	if not ResourceLoader.exists(path):
		path = KIT + kind + ".glb"
	var n := (load(path) as PackedScene).instantiate() as Node3D
	n.name = kind.to_pascal_case()
	n.position = pos
	n.rotation_degrees.y = yaw_deg
	n.scale = Vector3.ONE * scale
	(parent if parent else room).add_child(n, true)
	return n


func group(name: String) -> Node3D:
	var g := Node3D.new()
	g.name = name
	room.add_child(g)
	return g


func _floor(half: float) -> void:
	var g := group("Floor")
	for i in TILES:
		for j in TILES:
			# (floor_tile_large_rocks has knee-high boulders on it: left out.)
			var kind := "floor_tile_large"
			# Floor pieces' top face is 0.05 above their origin.
			var p := Vector3(-half + TILE * (i + 0.5), -0.05 * ARCH, -half + TILE * (j + 0.5))
			piece(kind, p, 90.0 * rng.randi_range(0, 3), ARCH, g)


## Four walls of 7 pieces each (a portcullis in the middle of the north and
## south walls), pillars in the corners, torches and banners on the inside.
func _walls(half: float) -> void:
	var g := group("Walls")
	var t := 0.5 * ARCH   # half the wall's thickness
	var pattern := ["wall_cracked", "wall", "wall_arched", "wall_gated", "wall_arched", "wall",
			"wall_window_closed"]
	# side: [centre of the wall line, along-axis, yaw so the inside face looks in]
	var sides := [
		[Vector3(0, 0, -half - t), Vector3(1, 0, 0), 0.0, "N"],
		[Vector3(0, 0, half + t), Vector3(-1, 0, 0), 180.0, "S"],
		[Vector3(-half - t, 0, 0), Vector3(0, 0, -1), 90.0, "W"],
		[Vector3(half + t, 0, 0), Vector3(0, 0, 1), -90.0, "E"],
	]
	var lights := 0
	for s in sides:
		var centre: Vector3 = s[0]
		var along: Vector3 = s[1]
		var yaw: float = s[2]
		var inward := -centre.normalized()
		for k in TILES:
			var kind: String = pattern[k]
			if s[3] in ["W", "E"] and kind == "wall_gated":
				kind = "wall_pillar"
			var p: Vector3 = centre + along * (-half + TILE * (k + 0.5))
			piece(kind, p, yaw, ARCH, g)
			var face := p + inward * t
			if k in [1, 5]:
				# Torch on the inside face, with a glowing flame.
				var torch := piece("torch_mounted", face + Vector3(0, 1.6, 0), yaw, ARCH, g)
				var f := MeshInstance3D.new()
				f.name = "Flame"
				f.mesh = flame_mesh
				# A sibling, not a child: children of an instanced piece are not saved.
				f.transform = torch.transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.62, 0.36))
				g.add_child(f, true)
				if s[3] in ["W", "E"] and k == 1 and lights < 2:
					var l := OmniLight3D.new()
					l.name = "TorchLight"
					l.light_color = Color("#F2A541")
					l.light_energy = 1.4
					l.omni_range = 10.0
					l.position = face + inward * 0.6 + Vector3(0, 2.1, 0)
					g.add_child(l)
					lights += 1
			elif k in [2, 4]:
				piece(["banner_red", "banner_patternA_red", "banner_shield_red"][rng.randi_range(0, 2)],
						face + Vector3(0, 0.05, 0), yaw, ARCH, g)
	for cx in [-1, 1]:
		for cz in [-1, 1]:
			piece("pillar", Vector3(cx * (half + t), 0, cz * (half + t)), 0.0, ARCH, g)


## Props along the walls, kept within 2.4 m of them so holes have room.
func _dress(half: float) -> void:
	var g := group("Props")
	var e := half - 1.0   # one metre in from the walls
	piece("barrel_large", Vector3(-e, 0, -e + 0.2), 20.0, PROP, g)
	piece("barrel_small", Vector3(-e + 1.0, 0, -e), 0.0, PROP, g)
	piece("barrel_small_stack", Vector3(-e, 0, -e + 1.3), 70.0, PROP, g)
	piece("crates_stacked", Vector3(e - 0.3, 0, -e + 0.3), -15.0, PROP, g)
	piece("box_large", Vector3(e - 1.6, 0, -e), 10.0, PROP, g)
	piece("chest_gold", Vector3(e - 0.2, 0, e - 1.6), -90.0, PROP, g)
	piece("coin_stack_large", Vector3(e - 0.9, 0, e - 0.6), 0.0, PROP, g)
	piece("coin_stack_small", Vector3(e - 0.4, 0, e - 0.4), 30.0, PROP, g)
	piece("rubble_half", Vector3(-e + 0.6, 0, e - 0.4), 135.0, PROP, g)
	piece("table_long_decorated_A", Vector3(-e + 0.4, 0, 0), 90.0, PROP, g)
	piece("stool", Vector3(-e + 1.3, 0, 0.8), 0.0, PROP, g)
	piece("keg_decorated", Vector3(-e + 0.2, 0, 2.4), 0.0, PROP, g)
	piece("shelf_small_candles", Vector3(e + 0.4, 0, 0), -90.0, PROP, g)
	piece("candle_triple", Vector3(e - 0.5, 0, -1.6), 0.0, PROP, g)
	piece("candle_lit", Vector3(e - 0.4, 0, 1.6), 0.0, PROP, g)
	piece("candle_melted", Vector3(-1.8, 0, -e - 0.2), 0.0, PROP, g)
	piece("candle_triple", Vector3(1.8, 0, -e - 0.2), 0.0, PROP, g)
	piece("sword_shield", Vector3(-4.5, 1.2, half - 0.15), 180.0, PROP, g)   # hung on the south wall
	piece("trunk_large_A", Vector3(4.5, 0, e - 0.1), 180.0, PROP, g)
	for cx in [-1, 1]:
		for cz in [-1, 1]:
			piece("pillar_decorated", Vector3(cx * (e - 0.6) * 0.62, 0, cz * (half - 0.9)), 0.0, ARCH * 0.6, g)
