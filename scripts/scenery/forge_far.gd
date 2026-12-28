class_name ForgeFar
extends Node3D
## The cavern of the Old Workings, far and near (chapter 5's random half):
## the molten lake, great pillars going up into the dark, stacks of basalt,
## hearths and winding towers on their own rocks, smoke, ladles hanging from a
## low rock roof one can just make out, some of them pouring. Looks only; a
## few draws. Like ReefFar the cavern is cut into
## squares that always hold the same things for the same run; unlike the
## reef's rocks a pillar passes through the holes' own height, so none
## stands near a placed hole or walk (`show_round` leaves those out).

const SECTOR := 30.0
const REACH := 4
## No pillar within this many cells of a hole or a walk.
const CLEAR := 4
## [models, scale from, to, share, base: "lake" stands in it, "roof" hangs].
const KINDS := [
	["forge_pillar", 2.45, 2.9, 0.35, "lake"],
	["forge_basalt_c", 2.4, 5.0, 0.26, "lake"],
	["forge_furnace", 1.3, 1.7, 0.08, "rock"],
	["forge_headframe", 1.3, 1.7, 0.09, "rock"],
	["forge_ladle", 1.3, 1.9, 0.22, "roof"],
]
## Lowest a hanging thing comes over the first hole's felt (m).
const HEADROOM := 7.0
## The roof: this far over the lake on the whole (m, every pillar reaches it),
## hanging and rising by up to ROOF_HEAVE, in facets of ROOF_CELL; the same
## again every ROOF_REPEAT cells, so the one mesh just moves along.
const ROOF := 29.0
const ROOF_HEAVE := 4.0
const ROOF_CELL := 7.5
const ROOF_REPEAT := 12

var run_seed := 0
var lake_y := 0.0
var _shown := []
var _nodes: Array[MultiMeshInstance3D] = []
var _lake: MoltenLake
var _roof: MeshInstance3D
var _pour: MoltenPour
var _smoke: ForgeSmoke
static var _meshes: Array = []
static var _roof_mesh: ArrayMesh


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
	if _roof_mesh == null:
		_roof_mesh = _make_roof()
	f._roof = MeshInstance3D.new()
	f._roof.name = "Roof"
	f._roof.mesh = _roof_mesh
	f._roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(f._roof)
	f._pour = MoltenPour.make([])
	f.add_child(f._pour)
	f._smoke = ForgeSmoke.make()
	f.add_child(f._smoke)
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


## How far the roof hangs under (-) or over ROOF at a corner of its facets.
static func _roof_at(i: int, k: int) -> float:
	var h := hash(Vector2i(posmod(i, ROOF_REPEAT), posmod(k, ROOF_REPEAT)))
	var a := float(h % 1000) / 1000.0
	# Broad vaults, a rough face, and here and there a tooth of rock.
	var broad := sin(TAU * i / ROOF_REPEAT) * cos(TAU * k / ROOF_REPEAT)
	return ROOF_HEAVE * (broad * 0.5 + (a - 0.5) * 0.9) - (5.0 if h / 1000 % 9 == 0 else 0.0)


static func _make_roof() -> ArrayMesh:
	var pm := PaletteMesher.new(11)
	pm.tint = func(p: Vector3, _n: Vector3) -> Color: return Color(0.66, 0.5, 0.47).lerp(Color(0.95, 0.52, 0.36), 0.45 * (1.0 - smoothstep(-6.0, 1.0, p.y)))
	var half := ROOF_REPEAT * 2
	for i in range(-half, half):
		for k in range(-half, half):
			var q: Array = []
			for o: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var c := Vector2i(i, k) + o
				var h := hash(Vector2i(posmod(c.x, ROOF_REPEAT) + 50, posmod(c.y, ROOF_REPEAT)))
				q.append(Vector3(c.x + (h % 100) / 180.0 - 0.27, 0, c.y + (h / 100 % 100) / 180.0 - 0.27) * ROOF_CELL + Vector3(0, _roof_at(c.x, c.y), 0))
			for t: Array in ([[0, 1, 2], [0, 2, 3]] if (i + k) % 2 == 0 else [[0, 1, 3], [1, 2, 3]]):
				var n: Vector3 = ((q[t[2]] as Vector3) - q[t[0]]).cross((q[t[1]] as Vector3) - q[t[0]]).normalized()
				pm.face([q[t[0]], q[t[1]], q[t[2]]], n if n.y < 0.0 else -n, "stone", 2 if hash([i, k, t[0], t[1]]) % 3 else 3)
	return PaletteMesher.make_mesh(pm.commit())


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
			# Its chain goes up into the rock.
			up = -INF
			for i in range(-1, 3):
				for j in range(-1, 3):
					up = maxf(up, y + ROOF + _roof_at(floori(at.x / ROOF_CELL) + i, floori(at.y / ROOF_CELL) + j))
			up = maxf(up, felt + HEADROOM + 7.0 * scale)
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
		_keep(taken, layout.placements[i].get("cells", []))   # a guest who has not got the hole yet
	for con in layout.connectors:
		_keep(taken, con.cells)
	if not is_finite(lowest):
		lowest = p.y
		felt = p.y
	lake_y = lowest - MoltenLake.BELOW
	_lake.position = Vector3(here.x * SECTOR, lake_y, here.y * SECTOR)
	var span := ROOF_CELL * ROOF_REPEAT
	_roof.position = Vector3(roundf(p.x / span) * span, lake_y + ROOF, roundf(p.z / span) * span)
	var per: Array = []
	for i in KINDS.size():
		per.append([])
	for sx in range(here.x - REACH, here.x + REACH + 1):
		for sz in range(here.y - REACH, here.y + REACH + 1):
			var t := thing_in(run_seed, Vector2i(sx, sz), lake_y, felt, taken)
			if not t.is_empty():
				(per[int(t.kind)] as Array).append(t.xf)
	var pours: Array = []
	var plumes: Array = []
	for i in KINDS.size():
		for xf: Transform3D in per[i]:
			var size := xf.basis.get_scale().x
			# Two ladles in three are tapped: none hangs over a hole or a walk.
			if String(KINDS[i][0]) == "forge_ladle" and hash(Vector3i(xf.origin)) % 3 and not _over_taken(xf.origin, taken):
				pours.append([xf.origin - Vector3(0, 6.95 * size, 0), lake_y, 0.13 * size])
			elif String(KINDS[i][0]) == "forge_furnace":
				plumes.append([xf.origin + Vector3(0, 8.8 * size, 0), 13.0, maxf(lake_y + ROOF + 2.0 - xf.origin.y - 8.8 * size, 6.0)])
	_pour.lay(pours)
	_smoke.lay(plumes)
	for i in KINDS.size():
		var mm := _nodes[i].multimesh
		var list: Array = per[i]
		mm.instance_count = list.size()
		for k in list.size():
			mm.set_instance_transform(k, list[k])
		_nodes[i].custom_aabb = AABB(Vector3(here.x - REACH - 1, 0, here.y - REACH - 1) * SECTOR + Vector3(0, lake_y - 10.0, 0),
				Vector3((REACH * 2 + 3) * SECTOR, 90.0, (REACH * 2 + 3) * SECTOR))


static func _over_taken(at: Vector3, taken: Dictionary) -> bool:
	return taken.has(Vector2i(roundi(at.x / TileCatalog.CELL), roundi(at.z / TileCatalog.CELL)))


static func _keep(taken: Dictionary, cells: Array) -> void:
	for c: Vector2i in cells:
		for x in range(-CLEAR, CLEAR + 1):
			for z in range(-CLEAR, CLEAR + 1):
				taken[c + Vector2i(x, z)] = true
