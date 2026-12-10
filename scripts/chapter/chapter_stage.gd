class_name ChapterStage
extends Node3D
## The part of a chapter (ChapterLayout) that is built: the hole being played,
## the next one (seen across the gap, and where the walkway leads), and the
## one just left until the party putts on the new hole. Everything else is
## not in the tree, so a 9-hole chapter costs about two holes of draw calls
## and nodes (Quest 2). main.gd owns one in a connected run.
##
## Holes are built by HoleBuilder exactly as single holes are, each under its
## own root; their data is already in world space (ChapterLayout.shifted).
## Walkways are plain stone paths with a gold guide line (build_walkway); the
## theme gives their materials, so a dungeon theme can dress them later.

## Physics layer 4: walkway floors. Only the VR player's floor-follow looks
## at it; the ball, its floor probes and combat zones never touch it, so a
## ball falling off a hole cannot land on a walkway and zones never spill.
const WALK_LAYER := 8
## Walkway width (a lane is 2 m between its rails).
const WALK_WIDTH := 1.4
const WALK_THICKNESS := 0.3
## Torch lights only burn on the hole being played (Quest 2: few lights).
const LIGHT_ONLY_ACTIVE := true

var layout: ChapterLayout
var theme: HoleTheme
## Hole being played.
var active := -1
## index -> what HoleBuilder.build returned (root, cup_sensor, cups, enemies, pickups)
var built := {}
## index of the hole a walkway leads to -> its Node3D
var walks := {}


## Make hole `i` the one being played: build it and the next one (and the
## walkway between) if missing, keep the hole just left and its walkway, free
## anything older. Returns hole i's build result.
func show_hole(i: int) -> Dictionary:
	active = i
	for k in built.keys():
		if k < i - 1 or k > i + 1:
			_free_hole(k)
	for k in walks.keys():
		if k < i or k > i + 1:
			_free_walk(k)
	for k in [i, i + 1]:
		if not built.has(k) and layout.hole(k) != null:
			_build_hole(k)
		if not walks.has(k) and not layout.connector_to(k).is_empty() and (k > i or built.has(k - 1)):
			var w := build_walkway(layout.connector_to(k), theme)
			w.name = "Walk%d" % k
			add_child(w)
			walks[k] = w
	_set_lights()
	return built.get(i, {})


## The party has started the new hole: the one behind and its walkway go.
func drop_behind() -> void:
	for k in built.keys():
		if k < active:
			_free_hole(k)
	for k in walks.keys():
		if k <= active:
			_free_walk(k)


func _build_hole(k: int) -> void:
	var holder := Node3D.new()
	holder.name = "Hole%d" % k
	add_child(holder)
	built[k] = HoleBuilder.build(layout.hole(k), holder, theme)
	built[k]["holder"] = holder


func _free_hole(k: int) -> void:
	var b: Dictionary = built[k]
	if is_instance_valid(b.holder):
		(b.holder as Node).queue_free()
	built.erase(k)


func _free_walk(k: int) -> void:
	if is_instance_valid(walks[k]):
		(walks[k] as Node).queue_free()
	walks.erase(k)


func _set_lights() -> void:
	for k in built:
		for l in (built[k].holder as Node).find_children("*", "OmniLight3D", true, false):
			(l as Light3D).visible = k == active or not LIGHT_ONLY_ACTIVE


## Holes in the tree now (tests, perf probe).
func built_indices() -> Array:
	var out := built.keys()
	out.sort()
	return out


## A walkway as nodes: a stone slab path through its cells (from the edge of
## the hole cell it leaves to the edge of the tee cell it reaches) with a
## gold guide line down the middle. Flat, or an even ramp when its ends are
## at different heights (arranged holes, ChapterArrangement). Collision is on
## WALK_LAYER only.
static func build_walkway(con: Dictionary, theme: HoleTheme) -> Node3D:
	var root := Node3D.new()
	var body := StaticBody3D.new()
	body.name = "WalkFloor"
	body.collision_layer = WALK_LAYER
	body.collision_mask = 0
	root.add_child(body)
	var stone := theme.material("stone_light", 2)
	var gold := theme.material("gold")
	var cells: Array = con.cells
	if cells.is_empty():
		return root
	var y0 := ChapterLayout.level_y(int(con.level))
	var y1 := ChapterLayout.level_y(int(con.get("level_to", con.level)))
	# Points along the middle: the edge it leaves, each cell's middle, the
	# edge of the tee cell.
	var pts: Array[Vector3] = []
	var first := ChapterLayout.cell_centre(cells[0], 0)
	var last := ChapterLayout.cell_centre(cells[-1], 0)
	var e0 := (ChapterLayout.cell_centre(con.enter, 0) + first) * 0.5
	var e1 := (ChapterLayout.cell_centre(con.exit, 0) + last) * 0.5
	pts.append(Vector3(e0.x, y0, e0.z))
	for k in cells.size():
		var p := ChapterLayout.cell_centre(cells[k], 0)
		p.y = ChapterLayout.walk_height(con, k)
		pts.append(p)
	pts.append(Vector3(e1.x, y1, e1.z))
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var along := b - a
		if along.length() < 0.001:
			continue
		var z := along.normalized()
		var x := Vector3.UP.cross(z).normalized()
		var y := z.cross(x)
		var basis := Basis(x, y, z)
		var mid := (a + b) * 0.5
		_slab_at(root, body, Transform3D(basis, mid - y * WALK_THICKNESS * 0.5), Vector3(WALK_WIDTH, WALK_THICKNESS, along.length()), stone)
		_box_at(root, Transform3D(basis, mid + y * 0.003), Vector3(0.05, 0.006, along.length()), gold)
		# A level square where the walkway turns, so the corner has no gap.
		if k > 0:
			var before := a - pts[k - 1]
			if absf(before.normalized().dot(z)) < 0.99:
				_slab(root, body, a, Vector3(WALK_WIDTH, WALK_THICKNESS, WALK_WIDTH), stone)
	HoleBuilder.merge_static(root)
	return root


static func _slab_at(root: Node3D, body: StaticBody3D, xf: Transform3D, size: Vector3, mat: Material) -> void:
	_box_at(root, xf, size, mat)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.transform = xf
	body.add_child(shape)


static func _box_at(root: Node3D, xf: Transform3D, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat
	mi.transform = xf
	root.add_child(mi)


static func _slab(root: Node3D, body: StaticBody3D, top_centre: Vector3, size: Vector3, mat: Material) -> void:
	var c := top_centre - Vector3(0, size.y * 0.5, 0)
	_box(root, c, size, mat)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = c
	body.add_child(shape)


static func _box(root: Node3D, centre: Vector3, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = mat
	mi.position = centre
	root.add_child(mi)
