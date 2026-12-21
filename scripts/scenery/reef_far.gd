class_name ReefFar
extends Node3D
## The rest of Wreck Reef, far off (chapter 2): floating rocks all round,
## above and below the holes, a wreck on some. Looks only: three draws and
## about 8,000 triangles.
##
## The sky is cut into squares SECTOR on a side; a square holds none, one or
## two rocks, always the same ones for the same run (their places come from
## the run's seed and the square), so they stand still as the party moves
## on. Only the squares within REACH of the hole being played are drawn:
## beyond that the night's fog has taken them anyway. Rocks hang well above
## the holes or well below them, never level: a later hole can be placed
## anywhere and still not meet one.

const SECTOR := 56.0
const REACH := 3
## A rock above hangs with its lowest point at least this far over the
## first hole's lowest felt (m): over the tallest hole, a golfer's head and
## a lobbed ball. A rock below has its highest point (its wreck's mast, if
## it has one) at least this far under it: under the points of the holes'
## own rocks (ReefBuilder.DEPTH, 16 m). Both allow the later holes to stand
## DRIFT higher or lower than the first: each tee is level with the cup
## before it, so a run climbs or sinks a little (0 to 1.5 m over nine holes
## in 6 sample runs, 2026-12-21).
const DRIFT := 4.0
const ABOVE := 14.0
const BELOW := 26.0
## Mesh variants: [radius (m), with a wreck].
const VARIANTS := [[7.0, false], [9.0, false], [8.0, true]]

var run_seed := 0
var level_y := 0.0
var _shown := Vector2i(1 << 20, 0)
var _nodes: Array[MultiMeshInstance3D] = []
static var _meshes: Array = []
## A variant's mesh reaches this far [above, below] its origin, unscaled (m).
static var _spans: Array = []


static func make(seed_value: int, y: float) -> ReefFar:
	var f := ReefFar.new()
	f.name = "ReefFar"
	f.run_seed = seed_value
	f.level_y = y
	_ensure()
	for i in VARIANTS.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _meshes[i]
		var n := MultiMeshInstance3D.new()
		n.name = "Rocks%d" % i
		n.multimesh = mm
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		f.add_child(n)
		f._nodes.append(n)
	return f


static func _ensure() -> void:
	if not _meshes.is_empty():
		return
	for i in VARIANTS.size():
		var mesh := PaletteMesher.make_mesh(ReefBuilder.far_rock(101 + i * 17, float(VARIANTS[i][0]), bool(VARIANTS[i][1])))
		var box := mesh.get_aabb()
		_meshes.append(mesh)
		_spans.append([box.end.y, -box.position.y])


## How far variant v reaches [above, below] its origin at scale 1 (m).
static func span(v: int) -> Array:
	_ensure()
	return _spans[v]


## The rocks of one square: [{variant, xf}]. `y` is the holes' lowest felt.
static func rocks_in(seed_value: int, s: Vector2i, y: float) -> Array:
	_ensure()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, s.x, s.y, "reef far"])
	var roll := rng.randf()
	var count := 0 if roll < 0.3 else (1 if roll < 0.78 else 2)
	var out: Array = []
	for i in count:
		var v := rng.randi_range(0, VARIANTS.size() - 1)
		var scale := rng.randf_range(1.0, 2.4)
		var x := (s.x + rng.randf_range(0.15, 0.85)) * SECTOR
		var z := (s.y + rng.randf_range(0.15, 0.85)) * SECTOR
		var up: float = float(_spans[v][0]) * scale
		var down: float = float(_spans[v][1]) * scale
		var top := y + ABOVE + down + rng.randf_range(0.0, 34.0) if rng.randf() < 0.45 else y - BELOW - up - rng.randf_range(0.0, 36.0)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * scale)
		out.append({"variant": v, "xf": Transform3D(basis, Vector3(x, top, z))})
	return out


## Draw the squares round p (a point on the hole being played).
func show_round(p: Vector3) -> void:
	var here := Vector2i(floori(p.x / SECTOR), floori(p.z / SECTOR))
	if here == _shown:
		return
	_shown = here
	var per: Array = []
	for i in VARIANTS.size():
		per.append([])
	for sx in range(here.x - REACH, here.x + REACH + 1):
		for sz in range(here.y - REACH, here.y + REACH + 1):
			for r in rocks_in(run_seed, Vector2i(sx, sz), level_y):
				(per[int(r.variant)] as Array).append(r.xf)
	for i in VARIANTS.size():
		var mm := _nodes[i].multimesh
		var list: Array = per[i]
		mm.instance_count = list.size()
		for k in list.size():
			mm.set_instance_transform(k, list[k])
		# Far-off things: never culled by a box that is still at the origin.
		_nodes[i].custom_aabb = AABB(Vector3(here.x - REACH - 1, 0, here.y - REACH - 1) * SECTOR + Vector3(0, level_y - 120.0, 0),
				Vector3((REACH * 2 + 3) * SECTOR, 240.0, (REACH * 2 + 3) * SECTOR))


func count() -> int:
	var n := 0
	for node in _nodes:
		n += node.multimesh.instance_count
	return n
