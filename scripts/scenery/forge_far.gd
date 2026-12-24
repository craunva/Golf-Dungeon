class_name ForgeFar
extends Node3D
## The cavern of the Old Workings, far and near (chapter 5's random half):
## the molten lake, great pillars going up into the dark, stacks of basalt,
## cold furnaces and winding towers on their own rocks, chains and ladles hanging from a roof
## nobody sees. Looks only; a few draws. Like ReefFar the cavern is cut into
## squares that always hold the same things for the same run; unlike the
## reef's rocks a pillar passes through the holes' own height, so none
## stands near a placed hole or walk (`show_round` leaves those out).

const SECTOR := 30.0
const REACH := 4
## No pillar within this many cells of a hole or a walk.
const CLEAR := 4
## [models, scale from, to, share, base: "lake" stands in it, "roof" hangs].
const KINDS := [
	["forge_pillar", 2.0, 2.6, 0.35, "lake"],
	["forge_basalt_c", 2.4, 5.0, 0.26, "lake"],
	["forge_furnace", 1.3, 1.7, 0.08, "rock"],
	["forge_headframe", 1.3, 1.7, 0.09, "rock"],
	["forge_ladle", 1.5, 2.1, 0.1, "roof"],
	["forge_chain", 1.6, 2.6, 0.12, "roof"],
]
## Lowest a hanging thing comes over the first hole's felt (m).
const HEADROOM := 7.0

var run_seed := 0
var lake_y := 0.0
var _shown := []
var _nodes: Array[MultiMeshInstance3D] = []
var _lake: MoltenLake
static var _meshes: Array = []


static func make(seed_value: int) -> ForgeFar:
	var f := ForgeFar.new()
	f.name = "ForgeFar"
	f.run_seed = seed_value
	_ensure()
	for i in KINDS.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _meshes[i]
		var n := MultiMeshInstance3D.new()
		n.name = String(KINDS[i][0]).to_pascal_case()
		n.multimesh = mm
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		f.add_child(n)
		f._nodes.append(n)
	f._lake = MoltenLake.make(Rect2(-160, -160, 320, 320), 0.0)
	f.add_child(f._lake)
	return f


static func _ensure() -> void:
	if not _meshes.is_empty():
		return
	for k in KINDS:
		var pm := PaletteMesher.new(3)
		# The lake's light on everything that stands in it, soot above.
		pm.tint = func(p: Vector3, _n: Vector3) -> Color: return Color(0.62, 0.55, 0.53).lerp(Color(1.0, 0.52, 0.32), 0.7 * (1.0 - smoothstep(0.0, 2.2, p.y)) if String(k[4]) != "roof" else 0.12)
		pm.model(Transform3D.IDENTITY, k[0], Callable(), true)
		if String(k[4]) == "rock":
			pm.model(Transform3D(Basis.from_scale(Vector3(2.4, 1.0, 2.4)), Vector3(0.4, -3.6, 0.4)), "forge_basalt_c", Callable(), true)
			pm.box(Transform3D(Basis.IDENTITY, Vector3(0, -1.5, 0)), Vector3(6.4, 3.0, 4.6), "stone", 3)
		_meshes.append(PaletteMesher.make_mesh(pm.commit()))


## What stands in square `s`: {kind, xf} or {}. `taken`: cells kept clear.
static func thing_in(seed_value: int, s: Vector2i, y: float, felt: float, taken: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, s.x, s.y, "forge far"])
	if rng.randf() < 0.12:
		return {}
	var roll := rng.randf()
	var kind := 0
	while kind < KINDS.size() - 1 and roll > float(KINDS[kind][3]):
		roll -= float(KINDS[kind][3])
		kind += 1
	var k: Array = KINDS[kind]
	var scale := rng.randf_range(k[1], k[2])
	var turn := rng.randf_range(0.0, TAU)
	for tries in 5:
		var at := Vector2(s.x + rng.randf_range(0.08, 0.92), s.y + rng.randf_range(0.08, 0.92)) * SECTOR
		var up := y - 0.4
		if String(k[4]) == "roof":
			# Its lowest point well over a golfer's head and a lobbed ball.
			up = felt + HEADROOM + 7.0 * scale + rng.randf_range(0.0, 8.0)
		elif taken.has(Vector2i(roundi(at.x / TileCatalog.CELL), roundi(at.y / TileCatalog.CELL))):
			continue
		if String(k[4]) == "rock":
			up = y + 1.6
		return {"kind": kind, "xf": Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * scale), Vector3(at.x, up, at.y))}
	return {}


## Draw the squares round p, clear of everything `layout` has placed, and lay
## the lake under the lowest green so far.
func show_round(p: Vector3, layout: ChapterLayout) -> void:
	var here := Vector2i(floori(p.x / SECTOR), floori(p.z / SECTOR))
	var key := [here, layout.placements.size(), layout.connectors.size()]
	if key == _shown:
		return
	_shown = key
	var taken := {}
	var felt := INF
	var lowest := INF
	for i in layout.placements.size():
		var h := layout.hole(i)
		if h and not layout.arranged.has(i):
			lowest = minf(lowest, h.min_floor_y())
			if not is_finite(felt):
				felt = h.min_floor_y()
		_keep(taken, layout.placements[i].cells)
	for con in layout.connectors:
		_keep(taken, con.cells)
	if not is_finite(lowest):
		lowest = p.y
		felt = p.y
	lake_y = lowest - MoltenLake.BELOW
	_lake.position = Vector3(here.x * SECTOR, lake_y, here.y * SECTOR)
	var per: Array = []
	for i in KINDS.size():
		per.append([])
	for sx in range(here.x - REACH, here.x + REACH + 1):
		for sz in range(here.y - REACH, here.y + REACH + 1):
			var t := thing_in(run_seed, Vector2i(sx, sz), lake_y, felt, taken)
			if not t.is_empty():
				(per[int(t.kind)] as Array).append(t.xf)
	for i in KINDS.size():
		var mm := _nodes[i].multimesh
		var list: Array = per[i]
		mm.instance_count = list.size()
		for k in list.size():
			mm.set_instance_transform(k, list[k])
		_nodes[i].custom_aabb = AABB(Vector3(here.x - REACH - 1, 0, here.y - REACH - 1) * SECTOR + Vector3(0, lake_y - 10.0, 0),
				Vector3((REACH * 2 + 3) * SECTOR, 90.0, (REACH * 2 + 3) * SECTOR))


static func _keep(taken: Dictionary, cells: Array) -> void:
	for c: Vector2i in cells:
		for x in range(-CLEAR, CLEAR + 1):
			for z in range(-CLEAR, CLEAR + 1):
				taken[c + Vector2i(x, z)] = true
