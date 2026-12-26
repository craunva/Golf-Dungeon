@tool
class_name Course
extends Node3D
## A course backdrop (2026-12-14, Casey: "build the holes around the
## scenery"): the land a chapter's nine handcrafted holes are played in, laid
## out by hand in the editor and built procedurally as a grey-box in the
## style A palette. Chapter 1's is `res://scenery/courses/barrow_valley.tscn`:
## out of the chieftain's barrow, down a dusk valley along a stream to a
## jetty on the fjord, with the boss chamber above the pier.
##
## The scene's own space is the chapter arrangement's space (ChapterArrangement:
## cell (x, z) is centred on (2x, 2z) m, height step y is 0.5 y m), so a hole
## the chapter map puts at offset o sits on the course where o says.
##
## Editing: move, turn and size the `CourseShape` markers under `Shapes`
## (terraces, mounds, the chamber, the jetty, the arrival, hole spots) and
## the points of the `Stream` Path3D; in the editor the course rebuilds about
## half a second after a change. Valley-wide numbers are the exports below.
## Nothing built is saved into the scene (the build is a child with no owner).
##
## Building: `read_plan()` turns the scene into plain data, `build(plan, opts)`
## makes mesh arrays and collision faces (no nodes; plain data), `make_nodes`
## adds them. Opts: `pads` (cells of the placed holes, so the ground always
## sits just under every green and never pokes through one), `keep_out`
## (cells the generated barrow chain already uses in a run: the ground there
## drops under theirs and holds no props), `spots` (design notes shown),
## `arrival` (the stand-in barrow shown; a run hides it when the real
## chieftain's barrow stands there).
##
## Looks and walking only: the ball never touches it (walk collision on
## ChapterStage.WALK_LAYER, chamber walls on Scenery.WALL_LAYER).

## The playable land is this rectangle (course metres); the sea,
## the far country and mountains (out to ~1.7 km) lie beyond it.
@export var area := Rect2(-91, -101, 192, 182)
## Valley floor: `top_y` at `north_z` falling to `shore_y` at `shore_z`; past
## the shore the sea bed drops under the water (y 0).
@export var north_z := -80.0
@export var top_y := 16.0
@export var shore_z := 40.0
@export var shore_y := 0.6
## The valley floor is this wide (m) round `valley_x`; the sides rise past it.
@export var valley_x := 6.0
@export var half_width := 52.0
@export var side_rise := 0.2
@export var seed_value := 7
## "valley" (chapter 1's dusk valley down to the fjord) or "seabed" (the
## bonus chapter, 2026-12-20: the sea floor under Aegir's hall: sand and sea
## grass washed blue-green, kelp instead of trees, sea stacks rising into the
## murk instead of far land and mountains, no stream, no sky river of fog).
@export_enum("valley", "seabed", "fleet", "forge") var style := "valley"
## Designing aids (spots, terrace labels, the stand-in barrow).
@export var show_spots := true
@export var show_arrival := true
## Spot and terrace labels fade out past this distance (m); 0 = always shown
## and drawn over everything (the chapter map's small model).
@export var label_range := 60.0
## Walk collision (off on the chapter map's and the workshop's small models).
@export var collide := true
## Set before the node enters the tree (ChapterStage, chapter map, workshop).
var pads: Array = []
var keep_out: Array = []
var keep_y := 0.0
var keep_low: Array = []   # [cell, y]: kept cells whose green lies lower than keep_y
## What the last build made: {tris, ms, spots}.
var stats := {}
## The last build's data (heights grid etc.), for ground_at.
var last_built := {}
## Land made ahead for these very pads (`build`'s result): shown as the node
## enters the tree instead of building it then.
var made_ahead := {}

signal rebuilt
var _notes_for := 0

const GROUND_SINK := 0.03      # ground under a green (m), as the mounds
const STREAM_W := 4.4         # water ribbon width: its edges tuck into the banks
const STREAM_DROP := 1.3      # water surface under the surrounding land (m)
const STREAM_BANK := 5.0      # channel reaches full land height this far out (m)
const WATER := 0.0
const BUILT := "Built"

var _last_sig := 0
var _task := -1                # rebuild_soon's worker task (-1 = none)
var _again := false            # the pads changed again while it ran
var _poll := 0.0


func _ready() -> void:
	if made_ahead.is_empty():
		rebuild()
		return
	show_land(made_ahead, pads)
	made_ahead = {}


## Swap in land built elsewhere for `new_pads`.
func show_land(built: Dictionary, new_pads: Array) -> void:
	pads = new_pads
	_last_sig = hash(read_plan())
	_show(built)


func _process(delta: float) -> void:
	if not Engine.is_editor_hint():
		set_process(false)
		return
	_poll += delta
	if _poll < 0.5:
		return
	_poll = 0.0
	var sig := hash(read_plan())
	if sig != _last_sig:
		rebuild()


## Build (again) from the scene as it stands.
func rebuild() -> void:
	var t0 := Time.get_ticks_msec()
	var plan := read_plan()
	_last_sig = hash(plan)
	var built := build(plan, _opts())
	_show(built)
	stats.ms = Time.get_ticks_msec() - t0


func _opts() -> Dictionary:
	return {"pads": pads, "keep_out": keep_out, "keep_y": keep_y, "keep_low": keep_low, "spots": show_spots, "arrival": show_arrival}


## Build again with new `pads` on a worker thread (no hitch while editing)
## and swap the land in when it is ready; the old land stays until then. If
## the pads change again meanwhile it goes round once more.
func rebuild_soon(new_pads: Array) -> void:
	pads = new_pads
	if _task >= 0:
		_again = true
		return
	while true:
		_again = false
		var plan := read_plan()
		var opts := _opts()
		var box := {}
		_task = WorkerThreadPool.add_task(func(): box.built = build(plan, opts), false, "course land")
		while not WorkerThreadPool.is_task_completed(_task):
			await get_tree().process_frame
		ThreadJoin.wait_task(_task)
		_task = -1
		_show(box.built)
		rebuilt.emit()
		if not _again:
			return


func _exit_tree() -> void:
	if _task >= 0:
		ThreadJoin.wait_task(_task)
		_task = -1


func _show(built: Dictionary) -> void:
	var old := get_node_or_null(BUILT)
	if old:
		remove_child(old)
		old.queue_free()
	var node := make_nodes(built, label_range, collide)
	node.name = BUILT
	add_child(node)
	stats = {"tris": int(built.tris), "ms": 0, "spots": (built.labels as Array).size()}
	last_built = built
	_filter_labels()


## Show only the design notes for one hole (the ones that start "Hole 12:"
## or "12:"); 0 shows them all. The whole valley's notes at once covered the
## chapter map (2026-12-15).
func show_notes_for(number: int) -> void:
	_notes_for = number
	_filter_labels()


## Keep fixed-size labels the same size to the eye when their model is scaled
## down: Godot multiplies a fixed-size label by its node's scale, so on a
## tabletop model (VR map, builder bench) they were too small to see.
static func size_labels(labels: Array, pixel: float, model_scale: float) -> void:
	for l in labels:
		(l as Label3D).pixel_size = pixel / maxf(model_scale, 0.0001)


func _filter_labels() -> void:
	var node := get_node_or_null(BUILT)
	if node == null:
		return
	for l in node.find_children("*", "Label3D", true, false):
		var t := (l as Label3D).text.trim_prefix("Hole ")
		(l as Label3D).visible = _notes_for == 0 or t.begins_with("%d:" % _notes_for) or t == str(_notes_for)


## The scene as plain data (course metres).
func read_plan() -> Dictionary:
	var shapes: Array = []
	for n in find_children("*", "Marker3D", true, false):
		if n is CourseShape:
			shapes.append((n as CourseShape).to_plain(self))
	var stream := PackedVector2Array()
	var path := get_node_or_null("Stream") as Path3D
	if path and path.curve and path.curve.point_count > 1:
		var pts := path.curve.tessellate_even_length(5, 1.0)
		for p in pts:
			var q := path.transform * p
			stream.append(Vector2(q.x, q.z))
	return {"area": area, "north_z": north_z, "top_y": top_y, "shore_z": shore_z, "shore_y": shore_y,
			"valley_x": valley_x, "half_width": half_width, "side_rise": side_rise, "seed": seed_value,
			"shapes": shapes, "stream": stream, "style": style}


## The shapes of one kind ("terrace", ...), from a plan.
static func shapes_of(plan: Dictionary, kind: String) -> Array:
	return (plan.shapes as Array).filter(func(s): return s.kind == kind)


## A course scene's plan without keeping the scene (tools, tests).
static func plan_of(path: String) -> Dictionary:
	var ps := load(path) as PackedScene
	if ps == null:
		return {}
	var c := ps.instantiate() as Course
	if c == null:
		return {}
	var p := c.read_plan()
	c.free()
	return p


static func path_for(id: String) -> String:
	return "res://scenery/courses/%s.tscn" % id


static func exists(id: String) -> bool:
	return Scenery.valid_id(id) and ResourceLoader.exists(path_for(id))


## A new course node for `id` (not built until it enters the tree), or null.
static func instance(id: String) -> Course:
	if not exists(id):
		return null
	return (load(path_for(id)) as PackedScene).instantiate() as Course


## The transform that puts hole-local space onto the course for an
## arrangement entry (offset cells / height steps, quarter turns): the hole's
## point p lands on the course at xf * p. ChapterLayout.placed turns
## (x, z) -> (z, -x) per quarter turn, then shifts.
static func placement_xf(offset: Vector3i, rot: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, posmod(rot, 4) * PI / 2.0),
			Vector3(offset.x * TileCatalog.CELL, offset.y * TileCatalog.STEP, offset.z * TileCatalog.CELL))


## Pads for `build` from placed holes (course space): [{cells, y, low, cuts}].
## `low` holds the cells whose green dips under `y` (bowls, dips; Casey
## 2026-12-17: the land covered the bottom of Barrow Steps' bowl), as the
## mounds do with MoundPlan.lowest_in_cell.
static func pads_from(holes: Array) -> Array:
	var out: Array = []
	for h in holes:
		if h == null:
			continue
		var lay := HoleLayout.new(h)
		var y := (h as HoleData).min_floor_y()
		var cells := ChapterLayout.footprint(h)
		# Every cell's own lowest floor (2026-12-18: the boss hole's victory
		# lane runs 2 m downhill; capping the whole field at the lane's foot
		# would sink the ground 2 m under the fight).
		var low := {}
		for c in cells:
			var lo := MoundPlan.lowest_in_cell(lay, c)
			if not is_finite(lo):
				# Hardly any floor in it (a narrow lane's edge): as its
				# neighbours. At the hole's lowest it dug a pit beside a tee
				# standing higher, too deep to step out of (chapter 1's hole
				# 16; 2026-12-24).
				for dx in range(-1, 2):
					for dz in range(-1, 2):
						lo = minf(lo, MoundPlan.lowest_in_cell(lay, c + Vector2i(dx, dz)))
			if is_finite(lo) and absf(lo - y) > 0.001:
				low[c] = lo
		var pad := {"cells": cells, "y": y, "low": low, "cuts": HoleBuilder._cut_spots(h, lay)}
		pad.merge(ForgeCourse.rim_of(h, lay))
		out.append(pad)
	return out


# ============================================================ build

## Mesh arrays and collision for a plan (plain data; no nodes).
## {main, glow, tris, floor_faces: PackedVector3Array, walls: [[pos, size, yaw]],
##  labels: [[text, pos]], ground: Callable-free height samples for tests}
static func build(plan: Dictionary, opts := {}) -> Dictionary:
	if String(plan.get("style", "valley")) == "fleet":
		return FleetCourse.build(plan, opts)   # no land: ships, a pier and the harbour in the sky (chapter 2)
	if String(plan.get("style", "valley")) == "forge":
		return ForgeCourse.build(plan, opts)   # no land: stone floors over a molten lake (chapter 5)
	var b := _Builder.new(int(plan.get("seed", 7)))
	b.setup(plan, opts)
	b.run()
	var out := b.commit()
	out.floor_faces = b.floor_faces
	out.walls = b.walls
	out.labels = b.labels
	out.heights = b.heights
	out.grid = {"x0": b.x0, "z0": b.z0, "nx": b.nx, "nz": b.nz}
	out.water = b.water_samples
	out.footings = b.footings
	return out


## Main thread: nodes for a build.
static func make_nodes(built: Dictionary, label_range := 60.0, collide := true) -> Node3D:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = PaletteMesher.make_mesh(built)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	if not (built.get("far", {}) as Dictionary).is_empty():
		var far := MeshInstance3D.new()
		far.name = "Far"
		far.mesh = PaletteMesher.make_mesh(built.far)
		far.material_override = FleetCourse.haze_material()
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(far)
	if built.has("lake"):
		root.add_child(MoltenLake.make(built.lake.area, float(built.lake.y)))   # the forge's
	if not (built.get("pours", []) as Array).is_empty():
		root.add_child(MoltenPour.make(built.pours))
	var floors := StaticBody3D.new()
	floors.name = "CourseFloor"
	floors.collision_layer = ChapterStage.WALK_LAYER
	floors.collision_mask = 0
	if collide and (built.floor_faces as PackedVector3Array).size() > 0:
		var shape := CollisionShape3D.new()
		var cps := ConcavePolygonShape3D.new()
		cps.set_faces(built.floor_faces)
		cps.backface_collision = true
		shape.shape = cps
		floors.add_child(shape)
	root.add_child(floors)
	var walls := StaticBody3D.new()
	walls.name = "CourseWalls"
	walls.collision_layer = Scenery.WALL_LAYER
	walls.collision_mask = 0
	for w in (built.walls if collide else []):
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = w[1]
		shape.shape = bs
		shape.transform = Transform3D(Basis(Vector3.UP, float(w[2])), w[0])
		walls.add_child(shape)
	root.add_child(walls)
	for l in built.labels:
		var lab := Label3D.new()
		lab.text = String(l[0])
		lab.position = l[1]
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.fixed_size = true
		lab.pixel_size = 0.0012
		lab.font_size = 28
		lab.outline_size = 8
		lab.no_depth_test = label_range <= 0.0
		if label_range > 0.0:
			lab.visibility_range_end = label_range
			lab.visibility_range_end_margin = 10.0
			lab.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		lab.modulate = Color("#fff1c8")
		lab.outline_modulate = Color("#1d1a24")
		root.add_child(lab)
	return root


## Ground height of a build at (x, z) (bilinear on its grid), tests.
static func ground_at(built: Dictionary, x: float, z: float) -> float:
	var g: Dictionary = built.grid
	var fx := clampf((x - float(g.x0)) / 2.0, 0.0, float(g.nx) - 1.001)
	var fz := clampf((z - float(g.z0)) / 2.0, 0.0, float(g.nz) - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var h: PackedFloat32Array = built.heights
	var nx := int(g.nx)
	var a := lerpf(h[iz * nx + ix], h[iz * nx + ix + 1], tx)
	var c := lerpf(h[(iz + 1) * nx + ix], h[(iz + 1) * nx + ix + 1], tx)
	return lerpf(a, c, tz)


class _Builder extends PaletteMesher:
	var plan: Dictionary
	var opts: Dictionary
	var x0 := 0.0
	var z0 := 0.0
	var nx := 0
	var nz := 0
	var heights := PackedFloat32Array()
	var floor_faces := PackedVector3Array()
	var walls: Array = []
	var labels: Array = []
	var water_samples: Array = []        # [Vector3] along the stream
	var _pad_y := {}                     # corner Vector2i (odd metres / 2) -> y
	var _pad_cells := {}                 # cell -> y
	var footings := 0                    # boulders set under overhanging greens
	var _cuts := {}                      # grid square Vector2i -> [cup centres] left open
	var _keep := {}                      # cell -> the height the ground stays under
	var _stream: PackedVector2Array
	var _wl := PackedFloat32Array()      # water level per stream sample
	var _clear: Array = []               # [Vector2 centre, radius] kept free of props
	var _buckets := {}                   # Vector2i (8 m) -> stream sample indices
	var sea := false                     # the seabed style (bonus chapter)
	const SEA_WASH := Color(0.74, 0.9, 0.97)

	func setup(p: Dictionary, o: Dictionary) -> void:
		plan = p
		opts = o
		sea = String(p.get("style", "valley")) == "seabed"
		if sea:
			wash = SEA_WASH
		var a: Rect2 = p.area
		x0 = a.position.x
		z0 = a.position.y
		nx = int(a.size.x / 2.0) + 1
		nz = int(a.size.y / 2.0) + 1
		for pad in o.get("pads", []):
			for c: Vector2i in pad.cells:
				_pad_cells[c] = minf(float(_pad_cells.get(c, INF)), float(pad.get("low", {}).get(c, pad.y)))
			# Cups and pipe mouths: the ground under a green leaves them open
			# (it sits 3 cm under the felt, the cup is 10 cm deep).
			for q: Vector3 in pad.get("cuts", []):
				for sx in [floori((q.x - PaletteMesher.CUP_GAP - x0) / 2.0), floori((q.x + PaletteMesher.CUP_GAP - x0) / 2.0)]:
					for sz in [floori((q.z - PaletteMesher.CUP_GAP - z0) / 2.0), floori((q.z + PaletteMesher.CUP_GAP - z0) / 2.0)]:
						var k := Vector2i(sx, sz)
						if not _cuts.has(k):
							_cuts[k] = []
						if not (_cuts[k] as Array).has(q):
							_cuts[k].append(q)
		for c in o.get("keep_out", []):
			_keep[c] = float(o.get("keep_y", 0.0))
		for e in o.get("keep_low", []):
			_keep[e[0]] = minf(float(e[1]), float(_keep.get(e[0], INF)))
		_stream = p.get("stream", PackedVector2Array())
		for i in _stream.size():
			var bk := Vector2i(floori(_stream[i].x / 8.0), floori(_stream[i].y / 8.0))
			if not _buckets.has(bk):
				_buckets[bk] = []
			_buckets[bk].append(i)

	func run() -> void:
		_water_levels()
		_terrain()
		_stream_water()
		if sea:
			_seabed_backdrop()
		else:
			_sea_and_backdrop()
			_footings()
		for s in plan.shapes:
			match String(s.kind):
				"mound":
					_mound(s)
				"chamber":
					_chamber(s)
				"jetty":
					_jetty(s)
				"arrival":
					if opts.get("arrival", true):
						_arrival(s)
				"spot":
					if opts.get("spots", false):
						_spot(s)
				"terrace":
					_terrace_dressing(s)
		if sea:
			_kelp_forest()
		else:
			_trees()
			_undergrowth()

	# ---------------------------------------------------------------- heights

	## The valley before anything is cut into it.
	func _base(x: float, z: float) -> float:
		var t := clampf((z - float(plan.north_z)) / (float(plan.shore_z) - float(plan.north_z)), 0.0, 1.0)
		var h := lerpf(float(plan.top_y), float(plan.shore_y), t)
		h -= 3.5 * smoothstep(float(plan.shore_z) - 1.0, float(plan.shore_z) + 12.0, z)
		var side := maxf(0.0, absf(x - float(plan.valley_x)) - float(plan.half_width))
		h += pow(side, 1.3) * float(plan.side_rise)
		h += maxf(0.0, float(plan.north_z) - z) * 0.4
		h += noise.get_noise_2d(x * 0.9, z * 0.9) * 1.4
		return h

	## Shape-local (across, forward) of a point.
	static func _local(s: Dictionary, x: float, z: float) -> Vector2:
		var d := Vector2(x - (s.pos as Vector3).x, z - (s.pos as Vector3).z)
		var yaw := float(s.yaw)
		return Vector2(d.x * cos(yaw) - d.y * sin(yaw), -(d.x * sin(yaw) + d.y * cos(yaw)))

	## 1 inside a shape's rectangle, falling to 0 `blend` m outside it.
	static func _rect_w(s: Dictionary, x: float, z: float, blend: float, grow := 0.0) -> float:
		var l := _local(s, x, z)
		var half: Vector2 = (s.size as Vector2) / 2.0 + Vector2(grow, grow)
		var dx := maxf(0.0, absf(l.x) - half.x)
		var dz := maxf(0.0, absf(l.y) - half.y)
		var d := sqrt(dx * dx + dz * dz)
		return 1.0 - smoothstep(0.0, blend, d)

	## Ground with terraces, mounds and the holes' pads, before the stream.
	func _shaped(x: float, z: float) -> float:
		var h := _base(x, z)
		for s in plan.shapes:
			var k := String(s.kind)
			if k == "terrace" or k == "chamber" or k == "arrival":
				var w := _rect_w(s, x, z, 7.0, 0.5)
				if w > 0.0:
					h = lerpf(h, (s.pos as Vector3).y - GROUND_SINK, w)
			elif k == "mound" and _is_loop(s):
				# Flat floor in and round a hollow mound a hole loops through.
				var p: Vector3 = s.pos
				var r := (s.size as Vector2).x / 2.0
				var d := Vector2(x - p.x, z - p.z).length()
				var w := 1.0 - smoothstep(r - 0.5, r + 3.5, d)
				# A level way in and out through the door, out past the trench's
				# mouth (Casey, 2026-12-16: walk and putt in and out), blending
				# into the land: no dip or rise just outside.
				var l := _local(s, x, z)
				if l.y > 0.0:
					w = maxf(w, (1.0 - smoothstep(2.5, 5.0, absf(l.x))) * (1.0 - smoothstep(r + 3.0, r + 8.0, l.y)))
				if w > 0.0:
					h = lerpf(h, p.y - GROUND_SINK, w)
		for s in plan.shapes:
			if String(s.kind) == "mound" and not _is_loop(s):
				h += _dome(s, x, z)
			elif String(s.kind) == "arrival" and opts.get("arrival", true):
				h += _dome(_arrival_mound(s), x, z)
		# The placed holes: the ground sits just under every green.
		if not _pad_cells.is_empty():
			var c := Vector2i(roundi(x / 2.0), roundi(z / 2.0))
			var best := INF
			for dx in range(-2, 3):
				for dz in range(-2, 3):
					var q := c + Vector2i(dx, dz)
					if not _pad_cells.has(q):
						continue
					var e := maxf(0.0, maxf(absf(x - q.x * 2.0), absf(z - q.y * 2.0)) - 1.0)
					best = minf(best, float(_pad_cells[q]) - GROUND_SINK + e * 0.7)
			h = minf(h, best)
		return h

	## A hollow mound with one wide doorway: a hole goes in and comes back out
	## (Casey's sketch, 2026-12-15). dressing "loop".
	static func _is_loop(s: Dictionary) -> bool:
		return String(s.get("dressing", "")).contains("loop")

	## A mound's rise over the ground at (x, z): a smooth dome, steeper
	## near the top than at the foot (kerb stones sit round the foot).
	static func _dome(s: Dictionary, x: float, z: float) -> float:
		var p: Vector3 = s.pos
		var r := (s.size as Vector2).x / 2.0
		var d := Vector2(x - p.x, z - p.z).length() / r
		if d >= 1.0:
			return 0.0
		var h := float(s.height) * pow(1.0 - d * d, 0.9)
		if String(s.get("kind", "")) == "mound":
			# The entrance passage: a straight cut from the foot in to the door,
			# so the doorway stands at ground level, set into the mound.
			var yaw := float(s.yaw)
			var u := (x - p.x) * -sin(yaw) + (z - p.z) * -cos(yaw)
			var v := (x - p.x) * cos(yaw) + (z - p.z) * -sin(yaw)
			var ud := _door_reach(s)
			var cut := (1.0 - smoothstep(PASSAGE_HALF, PASSAGE_HALF + 0.6, absf(v))) * smoothstep(ud - 1.1, ud - 0.5, u)
			h *= 1.0 - cut
		return h

	const DOOR_TOP := 2.9          # mound door lintel height over the foot (m)
	const PASSAGE_HALF := 1.7      # entrance passage half width (m)

	## How far out from a mound's middle its door stands: where the dome is
	## just higher than the lintel, so the mound closes over the doorway.
	static func _door_reach(s: Dictionary) -> float:
		var r := (s.size as Vector2).x / 2.0
		var hh := maxf(float(s.height), DOOR_TOP + 0.5)
		return r * sqrt(maxf(0.0, 1.0 - pow((DOOR_TOP + 0.4) / hh, 1.0 / 0.9)))

	## Total mound rise at (x, z), for keeping mound sides grassy.
	func _mound_rise(x: float, z: float) -> float:
		var t := 0.0
		for s in plan.shapes:
			if String(s.kind) == "mound" and not _is_loop(s):
				t += _dome(s, x, z)
		return t

	## The stand-in barrow sits behind the arrival marker.
	static func _arrival_mound(s: Dictionary) -> Dictionary:
		var yaw := float(s.yaw)
		var back := Vector3(sin(yaw), 0, cos(yaw))
		var r := 14.0
		return {"kind": "mound", "pos": (s.pos as Vector3) + back * (r + 1.0), "size": Vector2(r * 2.0, r * 2.0), "height": 7.0, "yaw": yaw}

	func _water_levels() -> void:
		var n := _stream.size()
		_wl.resize(n)
		var ground := PackedFloat32Array()
		ground.resize(n)
		for i in n:
			ground[i] = _shaped(_stream[i].x, _stream[i].y) - STREAM_DROP
		# Running low point (water never climbs), then eased so the surface
		# slopes gently instead of stepping, never above where it was.
		var prev := INF
		for i in n:
			prev = minf(prev, ground[i])
			_wl[i] = maxf(prev, WATER)
		for pass_i in 3:
			var eased := _wl.duplicate()
			for i in range(1, n - 1):
				eased[i] = minf(_wl[i], (_wl[i - 1] + _wl[i] * 2.0 + _wl[i + 1]) / 4.0)
			_wl = eased
		prev = INF
		for i in n:
			prev = minf(prev, _wl[i])
			_wl[i] = maxf(prev, WATER)
			water_samples.append(Vector3(_stream[i].x, _wl[i], _stream[i].y))

	## Nearest stream sample within about 8 m: [distance, index] (INF, -1 if none).
	func _near_stream(x: float, z: float) -> Array:
		var best := INF
		var bi := -1
		var bk := Vector2i(floori(x / 8.0), floori(z / 8.0))
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				for i in _buckets.get(bk + Vector2i(dx, dz), []):
					var d := (_stream[i] - Vector2(x, z)).length_squared()
					if d < best:
						best = d
						bi = i
		return [sqrt(best), bi]

	func height(x: float, z: float) -> float:
		var h := _shaped(x, z)
		if _stream.size() > 1:
			var ns := _near_stream(x, z)
			if float(ns[0]) < STREAM_BANK:
				# A real channel: a flat bed under the water, banks rising out of it.
				# As deep as the water a few metres on: over a fall the 2 m
				# ground squares otherwise stuck up through it as a wedge of land.
				var bed := float(_wl[mini(int(ns[1]) + 5, _wl.size() - 1)]) - 0.5
				h = minf(h, lerpf(bed, h, smoothstep(1.8, STREAM_BANK - 0.5, float(ns[0]))))
		if not _keep.is_empty():
			var c := Vector2i(roundi(x / 2.0), roundi(z / 2.0))
			for dx in range(-2, 3):
				for dz in range(-2, 3):
					h = minf(h, float(_keep.get(c + Vector2i(dx, dz), INF)) - 0.4)
		return h

	# ---------------------------------------------------------------- ground

	func _terrain() -> void:
		heights.resize(nx * nz)
		for iz in nz:
			for ix in nx:
				heights[iz * nx + ix] = height(x0 + ix * 2.0, z0 + iz * 2.0)
		tint = _sand_tint if sea else _grass_tint
		for iz in nz - 1:
			for ix in nx - 1:
				var p := [_v(ix, iz), _v(ix + 1, iz), _v(ix + 1, iz + 1), _v(ix, iz + 1)]
				var pieces: Array = cut_quad(p, _cuts[Vector2i(ix, iz)]) if _cuts.has(Vector2i(ix, iz)) else []
				if pieces.size() > 1:
					# A cup over this square: the looks leave it open, the walk floor stays whole.
					for tri in [[p[0], p[1], p[2]], [p[0], p[2], p[3]]]:
						floor_faces.append_array(PackedVector3Array([tri[0], tri[2], tri[1]]))
					for q in pieces:
						for tri in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
							var nn := ((tri[2] as Vector3) - (tri[0] as Vector3)).cross((tri[1] as Vector3) - (tri[0] as Vector3)).normalized()
							face(tri, -nn if nn.y < 0 else nn, _sea_ground(p[0]) if sea else "moss", 1)
					continue
				for tri in [[p[0], p[1], p[2]], [p[0], p[2], p[3]]]:
					var a: Vector3 = tri[0]
					var b: Vector3 = tri[1]
					var c: Vector3 = tri[2]
					var nn := (c - a).cross(b - a).normalized()
					if nn.y < 0:
						nn = -nn
					var my := (a.y + b.y + c.y) / 3.0
					var mid := (a + b + c) / 3.0
					var key := _sea_ground(mid) if sea else "moss"
					if nn.y < 0.55 and _mound_rise(mid.x, mid.z) < 0.2 and not _near_mound(mid.x, mid.z) \
							and _bank_top(mid) == -INF:
						key = "earth"
					face(tri, nn, key, 1)
					floor_faces.append_array(PackedVector3Array([a, c, b]))
		tint = Callable()

	## Height up to which the ground near the stream is a bare earth bank
	## (-INF away from it), so the channel reads as cut into the land.
	func _bank_top(p: Vector3) -> float:
		if _stream.size() < 2:
			return -INF
		var ns := _near_stream(p.x, p.z)
		if float(ns[0]) > STREAM_BANK or float(_wl[int(ns[1])]) <= WATER + 0.05:
			return -INF
		return float(_wl[int(ns[1])]) + STREAM_DROP * 0.75

	func _v(ix: int, iz: int) -> Vector3:
		return Vector3(x0 + ix * 2.0, heights[iz * nx + ix], z0 + iz * 2.0)

	func _g(x: float, z: float) -> float:
		var fx := clampf((x - x0) / 2.0, 0.0, nx - 1.001)
		var fz := clampf((z - z0) / 2.0, 0.0, nz - 1.001)
		var ix := int(fx)
		var iz := int(fz)
		var a := lerpf(heights[iz * nx + ix], heights[iz * nx + ix + 1], fx - ix)
		var c := lerpf(heights[(iz + 1) * nx + ix], heights[(iz + 1) * nx + ix + 1], fx - ix)
		return lerpf(a, c, fz - iz)

	## Inside (or just round) a mound's foot: its sides and passage stay grassy.
	func _near_mound(x: float, z: float) -> bool:
		for s in plan.shapes:
			if String(s.kind) == "mound":
				var p: Vector3 = s.pos
				if Vector2(x - p.x, z - p.z).length() < (s.size as Vector2).x / 2.0 + 2.5:
					return true
		return false

	func _grass_tint(p: Vector3, n: Vector3) -> Color:
		var c0 := _grass_tint_base(p, n)
		# Stream banks fade to bare earth toward the water (per vertex, so the
		# edge is a smooth blend rather than the 2 m grid's teeth).
		var top := _bank_top(p)
		if top > -INF:
			var e := smoothstep(top + 0.2, top - 0.5, p.y)
			c0 = c0.lerp(Color(1.08, 0.7, 0.48), e * 0.8)
		# Shingle at the shore: muted grey rather than bright sand.
		if p.y < WATER + 0.7:
			var w := smoothstep(WATER + 0.7, WATER + 0.1, p.y)
			c0 = c0.lerp(Color(c0.r * 0.78, c0.g * 0.7, c0.b * 0.66), w)
		return c0

	func _grass_tint_base(p: Vector3, n: Vector3) -> Color:
		var drift := noise.get_noise_2d(p.x * 0.05 + 300.0, p.z * 0.05) * 0.5 + 0.5
		var c := Color(1.04, 1.02, 0.9).lerp(Color(0.92, 1.0, 1.02), drift)
		var k := 0.95 + noise.get_noise_2d(p.x * 0.11, p.z * 0.11 + 90.0) * 0.06
		var bare := smoothstep(0.92, 0.6, n.y) if n.y >= 0.55 else 0.0
		c = c.lerp(Color(1.12, 0.92, 0.72), bare * 0.7)
		return Color(c.r * k, c.g * k, c.b * k)

	# ---------------------------------------------------------------- the sea floor

	## All sand; the patches of sea grass are in its tint, so their edges are a
	## soft blend and not the ground grid's squares (2026-12-23).
	func _sea_ground(_p: Vector3) -> String:
		return "sack"

	## Ripples in the sand: a soft banding across the current, a little drift.
	func _sand_tint(p: Vector3, n: Vector3) -> Color:
		var rip := 0.94 + 0.06 * sin(p.x * 0.7 + p.z * 0.35 + noise.get_noise_2d(p.x * 0.2, p.z * 0.2) * 3.0)
		var drift := noise.get_noise_2d(p.x * 0.04 + 300.0, p.z * 0.04) * 0.5 + 0.5
		var c := Color(1.0, 0.98, 0.92).lerp(Color(0.9, 0.97, 1.0), drift)
		var bare := smoothstep(0.92, 0.6, n.y) if n.y >= 0.55 else 0.0
		c = c.lerp(Color(0.86, 0.84, 0.82), bare * 0.6)
		var sand: Color = Color(c.r * rip, c.g * rip, c.b * rip)
		var weed := smoothstep(0.08, 0.3, noise.get_noise_2d(p.x * 0.06 + 40.0, p.z * 0.06))
		return Color(sand.r * lerpf(1.0, 0.42, weed), sand.g * lerpf(1.0, 0.72, weed), sand.b * lerpf(1.0, 0.5, weed))

	## Past the playable floor: low dunes out to where the murk (the deep
	## theme's fog, ~150 m) hides everything, and sea stacks standing up into
	## it like the legs of the world. Far smaller than the valley's 1.7 km of
	## land, since nothing past ~160 m shows through the water.
	const SEA_RINGS: Array[float] = [0.0, 8.0, 20.0, 40.0, 70.0, 110.0, 170.0]
	func _seabed_backdrop() -> void:
		var a: Rect2 = plan.area
		var c := a.get_center()
		var ring: Array = []
		for r in SEA_RINGS.size():
			var row: Array = []
			for k in FAR_SIDES:
				var ang := TAU * k / FAR_SIDES
				var d := Vector2(cos(ang), sin(ang))
				var q := c + d * (_rect_reach(a, d) - 4.0 + SEA_RINGS[r])
				var y := _g(q.x, q.y) - 0.5
				if r > 0:
					var t := SEA_RINGS[r]
					y = lerpf(y, float(plan.shore_y), smoothstep(0.0, 60.0, t)) + noise.get_noise_2d(q.x * 0.03, q.y * 0.03) * minf(t, 60.0) * 0.12
				row.append(Vector3(q.x, y, q.y))
			ring.append(row)
		tint = _sand_tint
		for r in SEA_RINGS.size() - 1:
			for k in FAR_SIDES:
				var k2 := (k + 1) % FAR_SIDES
				var p0: Vector3 = ring[r][k]
				var p1: Vector3 = ring[r][k2]
				var p2: Vector3 = ring[r + 1][k2]
				var p3: Vector3 = ring[r + 1][k]
				for tri in [[p0, p1, p2], [p0, p2, p3]]:
					var ta: Vector3 = tri[0]
					var tb: Vector3 = tri[1]
					var tc: Vector3 = tri[2]
					var nn := (tc - ta).cross(tb - ta).normalized()
					if nn.y < 0:
						nn = -nn
					face(tri, nn, _sea_ground((ta + tb + tc) / 3.0), 1)
		tint = Callable()
		# Sea stacks: tall tapering rock towers round the edge, some close.
		for k in 26:
			var ang := rng.randf_range(0, TAU)
			var dir := Vector2(cos(ang), sin(ang))
			var q := c + dir * (_rect_reach(a, dir) + rng.randf_range(-6.0, 120.0))
			if _blocked(q.x, q.y):
				continue
			var hh := rng.randf_range(14.0, 46.0)
			var r := rng.randf_range(3.0, 7.0)
			var base := _g(clampf(q.x, a.position.x, a.end.x), clampf(q.y, a.position.y, a.end.y)) - 1.5
			lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), Vector3(q.x, base, q.y)),
					[Vector2(r, 0), Vector2(r * 0.8, hh * 0.35), Vector2(r * 0.9, hh * 0.6), Vector2(r * 0.45, hh * 0.92), Vector2(0, hh)],
					"stone" if k % 3 else "rune", 7, [], false)
			# Kelp up its foot.
			for j in 4:
				var a2 := rng.randf_range(0, TAU)
				var kp := Vector3(q.x + cos(a2) * (r + 0.6), base + 1.4, q.y + sin(a2) * (r + 0.6))
				_kelp(kp, rng.randf_range(1.2, 2.2))

	func _kelp(p: Vector3, s: float) -> void:
		kelp(p, s)

	## Any placed green within `r` m of `p`?
	func _near_pad(p: Vector3, r: float) -> bool:
		var n := ceili(r / 2.0) + 1
		var c := Vector2i(roundi(p.x / 2.0), roundi(p.z / 2.0))
		for dx in range(-n, n + 1):
			for dz in range(-n, n + 1):
				var q := c + Vector2i(dx, dz)
				if _pad_cells.has(q) and Vector2(q.x * 2.0 - p.x, q.y * 2.0 - p.z).length() < r + 1.0:
					return true
		return false

	## Kelp beds and boulders over the playable floor (the valley's trees).
	func _kelp_forest() -> void:
		var a: Rect2 = plan.area
		var pad_hits := func(x: float, z: float) -> bool:
			var c := Vector2i(roundi(x / 2.0), roundi(z / 2.0))
			for dx in range(-2, 3):
				for dz in range(-2, 3):
					if _pad_cells.has(c + Vector2i(dx, dz)) or _keep.has(c + Vector2i(dx, dz)):
						return true
			return false
		var placed := 0
		for k in 1400:
			if placed >= 520:
				break
			var x := rng.randf_range(a.position.x, a.end.x)
			var z := rng.randf_range(a.position.y, a.end.y)
			# Kelp grows in beds: dense where the noise is high, none elsewhere.
			if noise.get_noise_2d(x * 0.035 + 11.0, z * 0.035) < -0.05 and rng.randf() > 0.12:
				continue
			if _blocked(x, z) or pad_hits.call(x, z):
				continue
			var p := Vector3(x, _g(x, z) - 0.05, z)
			placed += 1
			if rng.randf() < 0.82:
				_kelp(p, rng.randf_range(0.55, 1.5))
			else:
				rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), rng.randf_range(0.5, 1.4), rng.randf_range(0.4, 0.9), "stone", 1.0, 0.6, 6, 2)

	## A sea dressing prop from the Blender kit, standing on the floor at `p`
	## facing `yaw`; `fallback` draws a stand-in when the glb is missing.
	func _sea_prop(name: String, p: Vector3, yaw: float, scale := 1.0, away := Vector3.ZERO) -> void:
		# Props never stand on a hole: step out (`away`, flat) until clear.
		var r := 4.0 * scale
		for k in 16:
			if away == Vector3.ZERO or not _near_pad(p, r):
				break
			p += away.normalized() * 1.0
		var q := Vector3(p.x, _g(p.x, p.z) - 0.1, p.z)
		var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale), q)
		if not model(xf, name):
			rock(xf, 2.0 * scale, 1.2 * scale, "iron", 1.0, 0.6, 7, 1)
		_clear.append([Vector2(q.x, q.z), 3.5 * scale])

	# ---------------------------------------------------------------- water

	const SEA_TONE := 3
	func _sea_tint(_p: Vector3, _n: Vector3) -> Color:
		return Color(0.78, 0.86, 0.5)

	func _stream_water() -> void:
		if _stream.size() < 2:
			return
		# One continuous ribbon: each sample's edge points come from the
		# averaged direction, so bends join without gaps or overlaps.
		var edges: Array = []
		for i in _stream.size():
			# Over a few samples, so a tight bend fans out evenly.
			var d := _stream[mini(i + 3, _stream.size() - 1)] - _stream[maxi(i - 3, 0)]
			d = d.normalized() if d.length() > 0.001 else Vector2(0, 1)
			var sd := Vector3(-d.y, 0, d.x) * STREAM_W / 2.0
			var c := Vector3(_stream[i].x, _wl[i], _stream[i].y)
			edges.append([c - sd, c + sd])
		# The same colour, tone and flat light as the sea (polish 2026-12-16): no
		# lighter facets where it slopes, no seam where it meets the sea.
		tint = _sea_tint
		for i in _stream.size() - 1:
			if _wl[i] <= WATER + 0.01 and _wl[i + 1] <= WATER + 0.01:
				continue
			var l0: Vector3 = edges[i][0]
			var r0: Vector3 = edges[i][1]
			var l1: Vector3 = edges[i + 1][0]
			var r1: Vector3 = edges[i + 1][1]
			# Two triangles, each turned up on its own: in a tight bend the inner
			# edge runs backwards and a whole quad showed its back, a hole in the water.
			for t: Array in [[l0, r0, r1], [l0, r1, l1]]:
				if ((t[1] as Vector3) - (t[0] as Vector3)).cross((t[2] as Vector3) - (t[0] as Vector3)).length() > 0.0001:
					face(t, Vector3.UP, "paint_blue", SEA_TONE)
		tint = Callable()
		# A ring of stones round the spring where the stream rises.
		var head := _stream[0]
		for k in 9:
			var a := TAU * k / 9 + rng.randf_range(-0.2, 0.2)
			var q := head + Vector2(cos(a), sin(a)) * rng.randf_range(2.4, 3.2)
			rock(Transform3D(Basis(Vector3.UP, a), Vector3(q.x, _g(q.x, q.y) - 0.2, q.y)), rng.randf_range(0.4, 0.8), rng.randf_range(0.4, 0.7), "stone", 1.0, 0.6, 6, 1)
		# Bank stones.
		for i in range(0, _stream.size(), 3):
			var p := _stream[i]
			for s: float in [-1.0, 1.0]:
				if rng.randf() < 0.5:
					continue
				var dir := (_stream[mini(i + 1, _stream.size() - 1)] - _stream[maxi(i - 1, 0)]).normalized()
				var o := Vector2(-dir.y, dir.x) * s * rng.randf_range(2.5, 3.4)
				var q := p + o
				rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), Vector3(q.x, _g(q.x, q.y) - 0.1, q.y)), rng.randf_range(0.2, 0.5), rng.randf_range(0.3, 0.6), "stone", 1.0, 0.6, 6, 1)

	## A rough stone (tools/blender/mound_stones.py) `h` m high and about `r` m
	## in radius: a standing stone when tall, a kerb stone when squat. For stones
	## seen up close; the many small ones along the stream and up the hills stay
	## rock()s, half the triangles (the course has a budget of 70k).
	func _stone(xf: Transform3D, h: float, r: float) -> void:
		var pick := absi(int(xf.origin.x * 37.0) + int(xf.origin.z * 53.0))
		if h > r * 2.4:
			model(xf * Transform3D(Basis.from_scale(Vector3(r / 0.42, h, r / 0.42)), Vector3.ZERO), ["mound_upright_a", "mound_upright_b"][pick % 2])
		else:
			model(xf * Transform3D(Basis.from_scale(Vector3(r / 0.42, h / 0.5, r / 0.36)), Vector3.ZERO),
					["mound_kerb_a", "mound_kerb_b", "mound_kerb_c", "mound_kerb_d"][pick % 4])

	func _sea_and_backdrop() -> void:
		var a: Rect2 = plan.area
		# Reaches in under the land well before the shore: it shows only where the
		# ground is under the sea's level, so the stream's mouth fills from bank
		# to bank (it used to end in a straight edge across the water).
		var sz := float(plan.shore_z) - 34.0
		tint = _sea_tint
		face([Vector3(a.position.x - 1500, WATER, sz), Vector3(a.end.x + 1500, WATER, sz),
				Vector3(a.end.x + 1500, WATER, sz + 2400), Vector3(a.position.x - 1500, WATER, sz + 2400)], Vector3.UP, "paint_blue", SEA_TONE)
		tint = Callable()
		_far_land()
		_peaks()
		# No ships on the fjord (Casey, 2026-12-15: clutter). `_longship` stays for
		# the one to board at the end, if it comes back.

	## Far land and mountains read as big and far away through the open-sky
	## depth fog (HoleTheme.build_environment); the tint here only adds a slight
	## cool cast, since vertex tints can't brighten (Casey, 2026-12-15).
	const HAZE := Color(0.85, 0.8, 1.0)
	const FAR_RINGS: Array[float] = [0.0, 6.0, 14.0, 26.0, 42.0, 64.0, 95.0, 135.0, 190.0, 260.0, 350.0, 470.0, 620.0, 800.0, 1050.0, 1350.0, 1700.0]
	const FAR_SIDES := 72

	func _haze(p: Vector3) -> float:
		var a: Rect2 = plan.area
		var d := maxf(0.0, Vector2(p.x, p.z).distance_to(a.get_center()) - 90.0)
		return 1.0 - exp(-d / 420.0)

	## Distance from the area's middle to its edge along a flat direction.
	static func _rect_reach(a: Rect2, d: Vector2) -> float:
		var h := a.size / 2.0
		var tx := h.x / maxf(absf(d.x), 0.0001)
		var tz := h.y / maxf(absf(d.y), 0.0001)
		return minf(tx, tz)

	## Fjord channel centre and half width at z (metres), past the shore.
	func _fjord(z: float) -> Vector2:
		var t := maxf(0.0, z - float(plan.shore_z))
		return Vector2(float(plan.valley_x) + 20.0 + t * 0.18 + sin(t * 0.004) * 60.0, 48.0 + t * 0.22)

	## Height of the land beyond the course: carries the edge of the valley out,
	## rises into long hills, and leaves the fjord open to the sea.
	func far_height(x: float, z: float) -> float:
		var a: Rect2 = plan.area
		var cx := clampf(x, a.position.x, a.end.x)
		var cz := clampf(z, a.position.y, a.end.y)
		var edge := _g(cx, cz)
		var d := Vector2(x - cx, z - cz).length()
		var rise := 8.0 * (1.0 - exp(-d / 120.0)) + 150.0 * smoothstep(250.0, 1300.0, d)
		rise *= 0.75 + 0.5 * (noise.get_noise_2d(x * 0.004, z * 0.004) * 0.5 + 0.5)
		rise += noise.get_noise_2d(x * 0.02 + 50.0, z * 0.02) * minf(d, 300.0) * 0.06
		# Ease the valley's edge toward open rolling country before the far hills.
		var t := clampf((z - float(plan.north_z)) / (float(plan.shore_z) - float(plan.north_z)), 0.0, 1.0)
		var country := lerpf(float(plan.top_y) + 6.0, 4.0, t)
		var h := lerpf(edge, country, smoothstep(10.0, 180.0, d)) + rise * smoothstep(0.0, 30.0, d)
		# The fjord: open water south of the shore, widening out to sea.
		var f := _fjord(z)
		var across := absf(x - f.x) - f.y
		var into := smoothstep(float(plan.shore_z) - 20.0, float(plan.shore_z) + 30.0, z)
		var open := (1.0 - smoothstep(-30.0, 25.0, across)) * into
		h = lerpf(h, minf(h, WATER - 3.0), open)
		return h

	## The land beyond the playable valley, out to the horizon: rings round the
	## area from just inside its edge (tucked under the real ground) outwards.
	func _far_land() -> void:
		var a: Rect2 = plan.area
		var c := a.get_center()
		var ring: Array = []
		for r in FAR_RINGS.size():
			var row: Array = []
			for k in FAR_SIDES:
				var ang := TAU * k / FAR_SIDES
				var d := Vector2(cos(ang), sin(ang))
				var q := c + d * (_rect_reach(a, d) - 4.0 + FAR_RINGS[r])
				var y := far_height(q.x, q.y)
				if r == 0:
					y = _g(q.x, q.y) - 0.5
				row.append(Vector3(q.x, y, q.y))
			ring.append(row)
		tint = func(p: Vector3, n: Vector3) -> Color:
			var g := _grass_tint(p, n)
			var forest := smoothstep(0.1, 0.35, noise.get_noise_2d(p.x * 0.012 + 700.0, p.z * 0.012))
			g = g * (1.0 - 0.32 * forest * (1.0 - smoothstep(60.0, 160.0, p.y)))
			g.a = 1.0
			return g.lerp(HAZE, _haze(p) * 0.85)
		for r in FAR_RINGS.size() - 1:
			for k in FAR_SIDES:
				var k2 := (k + 1) % FAR_SIDES
				var p0: Vector3 = ring[r][k]
				var p1: Vector3 = ring[r][k2]
				var p2: Vector3 = ring[r + 1][k2]
				var p3: Vector3 = ring[r + 1][k]
				for tri in [[p0, p1, p2], [p0, p2, p3]]:
					var ta: Vector3 = tri[0]
					var tb: Vector3 = tri[1]
					var tc: Vector3 = tri[2]
					if maxf(ta.y, maxf(tb.y, tc.y)) < WATER - 0.5:
						continue
					var nn := (tc - ta).cross(tb - ta).normalized()
					if nn.y < 0:
						nn = -nn
					var my := (ta.y + tb.y + tc.y) / 3.0
					var key := "moss"
					if my > 150.0 and nn.y < 0.8:
						key = "stone"
					elif nn.y < 0.6:
						key = "stone"
					face(tri, nn, key, 1)
		tint = Callable()
		# A fringe of trees just past the edge so the valley's forest runs on.
		tint = func(p: Vector3, _n: Vector3) -> Color: return Color(1, 1, 1).lerp(HAZE, _haze(p) * 0.85)
		var placed := 0
		for i in 1200:
			if placed >= 220:
				break
			var ang := rng.randf_range(0, TAU)
			var d := Vector2(cos(ang), sin(ang))
			var q := c + d * (_rect_reach(a, d) + rng.randf_range(2.0, 140.0))
			if noise.get_noise_2d(q.x * 0.012 + 700.0, q.y * 0.012) < 0.05:
				continue
			var y := far_height(q.x, q.y)
			if y < WATER + 1.5:
				continue
			_tree(Vector3(q.x, y - 0.2, q.y), rng.randf_range(2.0, 3.6))
			placed += 1
		tint = Callable()

	## Big mountains far off, hazed toward the sky: they give the valley its scale.
	func _peaks() -> void:
		var a: Rect2 = plan.area
		var c := a.get_center()
		tint = func(p: Vector3, _n: Vector3) -> Color:
			var h := clampf(p.y / 500.0, 0.0, 1.0)
			return Color(1, 1, 1).lerp(HAZE, _haze(p) * 0.9 - h * 0.15)
		for k in 34:
			var ang := rng.randf_range(0, TAU)
			var dir := Vector2(cos(ang), sin(ang))
			var dist := rng.randf_range(1000.0, 1900.0)
			var q := c + dir * dist
			# Keep the view down the fjord open to the sea.
			var f := _fjord(q.y)
			if q.y > float(plan.shore_z) + 100.0 and absf(q.x - f.x) < f.y + 220.0:
				continue
			var hh := rng.randf_range(220.0, 480.0) * (0.7 + dist / 2500.0)
			var r := hh * rng.randf_range(0.75, 1.05)
			_peak(Vector3(q.x, 0, q.y), far_height(q.x, q.y) - 20.0 + hh, r, "rune" if k % 3 else "stone")
		tint = Callable()

	## One mountain: ridges running down from the top with gullies between, snow
	## lying on the upper slopes. Its foot spreads on down under the sea's level:
	## the far land falls away and ends out here, and a foot that stopped at the
	## land's height under the peak hung in the air with the sky under it
	## (2026-12-23). The shapes come from the mountain's own place, not from
	## `rng`, so the valley's later randoms stay put.
	func _peak(at: Vector3, top: float, r: float, key: String) -> void:
		const SIDES := 14
		const RINGS: Array[Vector2] = [Vector2(1.0, 0.0), Vector2(0.72, 0.2), Vector2(0.47, 0.44), Vector2(0.27, 0.68), Vector2(0.1, 0.89)]   # (reach, height)
		const FOOT := -40.0
		var turn := noise.get_noise_2d(at.x, at.z) * TAU
		var tip := Vector3(at.x, top, at.z)
		var rows: Array = []
		for i in RINGS.size():
			var row: Array = []
			for s in SIDES:
				var a := turn + TAU * s / SIDES
				var n := noise.get_noise_2d(at.x * 3.1 + cos(a) * 60.0 + i * 17.0, at.z * 3.1 + sin(a) * 60.0)
				var ridge := 1.1 if s % 2 == 0 else 0.86
				var reach := r * RINGS[i].x * ridge * (1.0 + n * 0.5)
				var y := lerpf(FOOT, top, clampf(RINGS[i].y + n * 0.09, 0.0, 0.95)) if i > 0 else FOOT
				row.append(Vector3(at.x + cos(a) * reach, y, at.z + sin(a) * reach))
			rows.append(row)
		var snow_from := lerpf(0.0, top, 0.6)
		for i in RINGS.size():
			for s in SIDES:
				var p0: Vector3 = rows[i][s]
				var p1: Vector3 = rows[i][(s + 1) % SIDES]
				var tris_here: Array = [[p0, p1, tip]]
				if i < RINGS.size() - 1:
					var p2: Vector3 = rows[i + 1][(s + 1) % SIDES]
					var p3: Vector3 = rows[i + 1][s]
					tris_here = [[p0, p1, p2], [p0, p2, p3]] if s % 2 else [[p0, p1, p3], [p1, p2, p3]]
				for tri: Array in tris_here:
					var mid: Vector3 = ((tri[0] as Vector3) + (tri[1] as Vector3) + (tri[2] as Vector3)) / 3.0
					var nn := ((tri[2] as Vector3) - (tri[0] as Vector3)).cross((tri[1] as Vector3) - (tri[0] as Vector3)).normalized()
					if nn.dot(mid - Vector3(at.x, mid.y - r * 0.5, at.z)) < 0.0:
						nn = -nn
					var line := snow_from + noise.get_noise_2d(mid.x * 0.05, mid.z * 0.05) * top * 0.16
					face(tri, nn, "snow" if mid.y > line else key, 1)

	## Boulders under a green that reaches out over the stream or a hollow
	## (hole 16's landing hung over the water, 2026-12-23): one under each cell
	## with green on every side of it and the ground well below, its top hidden
	## in the hole's stone base. Lanes as narrow as a bridge never get any.
	func _footings() -> void:
		var own := RandomNumberGenerator.new()
		own.seed = 16
		var was := rng
		rng = own   # the valley's later randoms stay put
		for c: Vector2i in _pad_cells:
			var inside := true
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				inside = inside and _pad_cells.has(c + d)
			var p := Vector3(c.x * 2.0, 0, c.y * 2.0)
			var low := _g(p.x, p.z)
			var y := float(_pad_cells[c])
			if not inside or y - low < 0.9:
				continue
			_stone(Transform3D(Basis(Vector3.UP, own.randf_range(0, TAU)), Vector3(p.x, low - 0.3, p.z)), y - 0.2 - (low - 0.3), own.randf_range(1.15, 1.4))
			footings += 1
		rng = was

	## A blockout longship along its -Z.
	func _longship(xf: Transform3D, s: float) -> void:
		var k := xf * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s), Vector3.ZERO)
		box(k * Transform3D(Basis.IDENTITY, Vector3(0, 0.45, 0)), Vector3(2.4, 0.9, 11), "wood_dark", 1)
		box(k * Transform3D(Basis.IDENTITY, Vector3(0, 0.2, 0)), Vector3(1.4, 0.5, 13), "wood_dark", 2)
		for e: float in [-1.0, 1.0]:
			box(k * Transform3D(Basis(Vector3.RIGHT, e * 0.5), Vector3(0, 1.6, e * 6.6)), Vector3(0.3, 2.4, 0.3), "wood_dark", 1)
		box(k * Transform3D(Basis.IDENTITY, Vector3(0, 3.6, 0)), Vector3(0.18, 6, 0.18), "wood", 1)
		box(k * Transform3D(Basis.IDENTITY, Vector3(0, 4.2, 0)), Vector3(3.8, 3.0, 0.08), "paint_cream", 0)
		for x: float in [-1.2, 0.0, 1.2]:
			box(k * Transform3D(Basis.IDENTITY, Vector3(x, 4.2, 0.05)), Vector3(0.5, 3.0, 0.06), "paint_red", 1)
		for z in range(-4, 5, 2):
			for sx: float in [-1.0, 1.0]:
				box(k * Transform3D(Basis.IDENTITY, Vector3(sx * 1.22, 0.75, z)), Vector3(0.06, 0.6, 0.6),
						["paint_cream", "paint_blue", "paint_red"][posmod(z, 3)], 1)

	# ---------------------------------------------------------------- shapes

	func _shape_xf(s: Dictionary) -> Transform3D:
		return Transform3D(Basis(Vector3.UP, float(s.yaw)), s.pos)

	func _mound(s: Dictionary) -> void:
		var p: Vector3 = s.pos
		var r := (s.size as Vector2).x / 2.0
		_clear.append([Vector2(p.x, p.z), r + 2.0])
		if _is_loop(s):
			_loop_mound(s, r)
			return
		# Kerb stones round the foot.
		var n := int(r * 2.2)
		for k in n:
			var a := TAU * k / n
			var q := p + Vector3(cos(a), 0, sin(a)) * (r - 0.3)
			_stone(Transform3D(Basis(Vector3.UP, a), Vector3(q.x, _g(q.x, q.z) - 0.15, q.z)), 0.55, 0.45)
		_door(s, r)

	const LOOP_DOOR_W := 2.6      # the single doorway: a 2 m hole lane and its rails (m)
	const LOOP_DOOR_H := 2.0

	## A hollow mound over a flat floor, open at the front (-Z) in one single
	## doorway (Casey, 2026-12-15: no middle post). No collision on the shell
	## (the hole brings its own walls).
	##
	## Built like the solid mounds (Casey, 2026-12-16: "looks like an unnaturally
	## perfect dome"): the shell is a heightfield on a ~2 m grid, the same dome
	## profile, outline wobble and terrain bumps as the ground, the same grass
	## tint, its foot sunk into the ground so there is no edge. A trench cuts in
	## to the door like the other mounds' passages. Inside, a ceiling follows the
	## shell 0.7 m in, down to the ground at its edge, over the flattened floor,
	## with an earth wall behind the door.
	const LOOP_SHELL := 0.7        # shell thickness (m)
	const LOOP_PASS := 1.85        # trench half width at the door (the jambs cover the edge)

	func _loop_mound(s: Dictionary, r: float) -> void:
		var p: Vector3 = s.pos
		p.y -= GROUND_SINK
		var floor_y := p.y
		var hh := float(s.height)
		var yaw := float(s.yaw)
		var f := Vector3(-sin(yaw), 0, -cos(yaw))
		var side := Vector3(cos(yaw), 0, -sin(yaw))
		var front := atan2(f.z, f.x)
		var seed_o := (p.x * 13.1 + p.z * 7.7)
		var top := LOOP_DOOR_H + 0.85        # the lintel's top over the floor
		var wob := func(a: float) -> float:
			return 1.0 + noise.get_noise_2d(seed_o + cos(a) * 40.0, sin(a) * 40.0) * 0.16
		# The door stands where the dome is just over the lintel, on the front.
		var t_door := sqrt(maxf(0.0, 1.0 - pow((top + 0.45) / maxf(hh, top + 0.8), 1.0 / 0.9)))
		var uw: float = r * float(wob.call(0.0)) * t_door   # the door's back plane
		var rd := uw + 0.1
		var ph := LOOP_PASS
		# Rise of the uncut dome at local (u forward, v across).
		var rise := func(u: float, v: float) -> float:
			var t := Vector2(u, v).length() / (r * float(wob.call(atan2(v, u))))
			return 0.0 if t >= 1.0 else hh * pow(1.0 - t * t, 0.9)
		var cut := func(u: float, v: float) -> float:
			return (1.0 - smoothstep(ph, ph + 0.8, absf(v))) * smoothstep(uw, uw + 0.5, u)
		var world := func(u: float, v: float) -> Vector3:
			return p + f * u + side * v
		# Outer surface height (world y) and whether the shell is there at all.
		var outer := func(u: float, v: float, cut_it: bool) -> Vector3:
			var q: Vector3 = world.call(u, v)
			var ru: float = rise.call(u, v)
			var k: float = (1.0 - float(cut.call(u, v))) if cut_it else 1.0
			var g := _g(q.x, q.z)
			if ru * k <= 0.0:
				return Vector3(q.x, g - 0.12, q.z)
			var bump := noise.get_noise_2d(q.x * 0.9, q.z * 0.9) * 1.0 * smoothstep(0.0, 1.2, ru) \
					* smoothstep(1.0, 3.0, Vector2(u - rd, v).length())
			bump = maxf(bump, -ru * 0.5)   # never down into the ground
			return Vector3(q.x, g + (ru + bump) * k, q.z)
		# Grid lines: about 1.8 m apart, plus the lines the doorway needs.
		var reach := r * 1.3
		var us := _loop_lines(reach, [uw, uw + 0.5])
		var vs := _loop_lines(reach, [-ph - 0.8, -ph, -LOOP_DOOR_W / 2.0, LOOP_DOOR_W / 2.0, ph, ph + 0.8])
		var o := []    # outer points per (i, j)
		var c := []    # ceiling points, or null in front of the door
		var lifted := []
		for i in us.size():
			var orow := []
			var crow := []
			var lrow := []
			for j in vs.size():
				var u: float = us[i]
				var v: float = vs[j]
				var q: Vector3 = outer.call(u, v, true)
				if absf(u - uw) < 0.01 and absf(v) <= ph + 0.01:
					q.y = floor_y + top - 0.05   # tuck the rim under the capstone
				orow.append(q)
				lrow.append(float(rise.call(u, v)) * (1.0 - float(cut.call(u, v))) > 0.0)
				if u <= uw + 0.01:
					var qu: Vector3 = outer.call(u, v, false)
					crow.append(Vector3(qu.x, maxf(_g(qu.x, qu.z) - 0.05, qu.y - LOOP_SHELL), qu.z))
				else:
					crow.append(null)
			o.append(orow)
			c.append(crow)
			lifted.append(lrow)
		tint = _grass_tint
		for i in us.size() - 1:
			for j in vs.size() - 1:
				var uc: float = (us[i] + us[i + 1]) / 2.0
				var vc: float = (vs[j] + vs[j + 1]) / 2.0
				var window := absf(vc) < ph and uc > uw
				var idx := [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]]
				for tri in [[0, 1, 2], [0, 2, 3]]:
					var any := false
					for t in tri:
						any = any or lifted[idx[t][0]][idx[t][1]]
					if any and not window:
						var pts := [o[idx[tri[0]][0]][idx[tri[0]][1]], o[idx[tri[1]][0]][idx[tri[1]][1]], o[idx[tri[2]][0]][idx[tri[2]][1]]]
						var nn := ((pts[2] as Vector3) - (pts[0] as Vector3)).cross((pts[1] as Vector3) - (pts[0] as Vector3)).normalized()
						face(pts, nn if nn.y >= 0.0 else -nn, "moss", 1)
		tint = Callable()
		# The inside: the ceiling, facing down, dark earth.
		for i in us.size() - 1:
			for j in vs.size() - 1:
				if c[i][j] == null or c[i + 1][j] == null:
					continue
				var idx := [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]]
				for tri in [[0, 1, 2], [0, 2, 3]]:
					# Drawn everywhere, also just under the ground at the edge, so no
					# slit opens where the floor rises to meet it.
					var pts := []
					for t in tri:
						pts.append(c[idx[t][0]][idx[t][1]])
					var nn := ((pts[2] as Vector3) - (pts[0] as Vector3)).cross((pts[1] as Vector3) - (pts[0] as Vector3)).normalized()
					face(pts, nn if nn.y <= 0.0 else -nn, "earth", 3)
		# The earth wall behind the door, open in the doorway: from the floor up
		# to the outer surface and out to the foot, so no gap shows beside it.
		var iw := us.find(uw)
		for j in vs.size() - 1:
			if not (lifted[iw][j] or lifted[iw][j + 1]):
				continue
			var a: Vector3 = o[iw][j]
			var b2: Vector3 = o[iw][j + 1]
			# Down into the ground at each end, wherever the ground falls away.
			var lo_a := minf(floor_y, _g(a.x, a.z)) - 0.1
			var lo_b := minf(floor_y, _g(b2.x, b2.z)) - 0.1
			if absf((vs[j] + vs[j + 1]) / 2.0) < LOOP_DOOR_W / 2.0:
				lo_a = floor_y + LOOP_DOOR_H + 0.25   # the capstone's underside
				lo_b = lo_a
				if a.y <= lo_a and b2.y <= lo_b:
					continue
			face([Vector3(a.x, lo_a, a.z), Vector3(b2.x, lo_b, b2.z), Vector3(b2.x, maxf(b2.y, lo_b), b2.z), Vector3(a.x, maxf(a.y, lo_a), a.z)], -f, "earth", 3)
		# The doorway at the end of the trench, at floor level.
		var d := p + f * rd
		d.y = floor_y
		var b := Basis(side, Vector3.UP, -f)
		if not model(Transform3D(b, d + Vector3(0, -0.02, 0)), "course_loop_door"):
			_loop_door_boxes(d, b, side)
		# Slabs lining the trench, stepping down with the mound to its foot.
		var steps := int(ceilf((r * 1.05 - rd) / 1.15))
		for i in steps:
			var u := rd + 0.75 + i * 1.15
			for k: float in [-1.0, 1.0]:
				var q := p + f * u + side * k * (ph + 0.15)
				var h: float = float(rise.call(u, ph + 0.8)) + 0.25
				if h < 0.35:
					continue
				var g := _g(q.x, q.z)
				var slab := Transform3D(b.scaled_local(Vector3(1.6, h + 0.2, 1)), Vector3(q.x, g - 0.1, q.z))
				if not model(slab, "course_slab_a" if (i + int(k > 0)) % 2 == 0 else "course_slab_b"):
					box(Transform3D(b, Vector3(q.x, g + h / 2.0 - 0.1, q.z)), Vector3(0.6, h + 0.2, 1.15), "stone", 1)
		# Kerb stones round the foot, leaving the trench open.
		var n := int(r * 2.2)
		for k in n:
			var a := TAU * k / n
			# Out past where the built shell (its 2 m facets reach a little past
			# the true foot) is down at the ground, so none shows inside.
			var rr: float = r * float(wob.call(a)) - 0.3
			while rr < reach - 0.5 and _loop_mesh_y(us, vs, o, rr * cos(a), rr * sin(a)) > _g(p.x + (f.x * cos(a) + side.x * sin(a)) * rr, p.z + (f.z * cos(a) + side.z * sin(a)) * rr) + 0.1:
				rr += 0.25
			rr += 0.3
			if absf(rr * sin(a)) < ph + 1.0 and cos(a) > 0.0:
				continue
			var q := p + (f * cos(a) + side * sin(a)) * rr
			_stone(Transform3D(Basis(Vector3.UP, a + front), Vector3(q.x, _g(q.x, q.z) - 0.15, q.z)), 0.55, 0.45)
		_clear.append([Vector2(p.x, p.z) + Vector2(f.x, f.z) * (r + 4.0), 5.0])

	## Height of the built shell (grid points `o` over lines `us`, `vs`, split
	## into triangles as drawn) at local (u, v).
	static func _loop_mesh_y(us: Array, vs: Array, o: Array, u: float, v: float) -> float:
		var i := clampi(us.bsearch(u) - 1, 0, us.size() - 2)
		var j := clampi(vs.bsearch(v) - 1, 0, vs.size() - 2)
		var s := clampf((u - float(us[i])) / (float(us[i + 1]) - float(us[i])), 0.0, 1.0)
		var t := clampf((v - float(vs[j])) / (float(vs[j + 1]) - float(vs[j])), 0.0, 1.0)
		var y00: float = (o[i][j] as Vector3).y
		var y10: float = (o[i + 1][j] as Vector3).y
		var y11: float = (o[i + 1][j + 1] as Vector3).y
		var y01: float = (o[i][j + 1] as Vector3).y
		# Triangles (00, 10, 11) and (00, 11, 01).
		if s >= t:
			return y00 + (y10 - y00) * s + (y11 - y10) * t
		return y00 + (y11 - y01) * s + (y01 - y00) * t

	## Sorted grid lines from -reach to reach about 1.8 m apart, with `need`
	## added and the even lines near them dropped.
	static func _loop_lines(reach: float, need: Array) -> Array:
		var out: Array = need.duplicate()
		var n := int(ceilf(reach * 2.0 / 1.8))
		for k in n + 1:
			var x := -reach + reach * 2.0 * k / n
			var near := false
			for m: float in need:
				near = near or absf(x - m) < 0.6
			if not near:
				out.append(x)
		out.sort()
		return out

	func _loop_door_boxes(d: Vector3, b: Basis, side: Vector3) -> void:
		for k: float in [-1.0, 1.0]:
			box(Transform3D(b, d + side * k * (LOOP_DOOR_W / 2.0 + 0.2) + Vector3(0, LOOP_DOOR_H / 2.0 + 0.15, 0)),
					Vector3(0.7, LOOP_DOOR_H + 0.3, 0.9), "stone", 1)
		box(Transform3D(b, d + Vector3(0, LOOP_DOOR_H + 0.55, 0)), Vector3(LOOP_DOOR_W + 2.0, 0.6, 1.1), "stone", 1)

	## A dark door in a stone frame on a dome's -Z side. Mounds get it at the
	## end of their entrance passage (see _dome), lined with stone slabs; the
	## arrival stand-in keeps a plain door at its foot.
	func _door(s: Dictionary, r: float) -> void:
		var yaw := float(s.yaw)
		var f := Vector3(-sin(yaw), 0, -cos(yaw))
		var side := Vector3(cos(yaw), 0, -sin(yaw))
		var passage := String(s.get("kind", "")) == "mound"
		var reach := _door_reach(s) if passage else r * 0.9
		var d: Vector3 = (s.pos as Vector3) + f * reach
		d.y = _g(d.x, d.z)
		var b := Basis(side, Vector3.UP, -f)
		if not model(Transform3D(b, d), "course_door"):
			face([d - side * 0.9 - f * 0.3, d + side * 0.9 - f * 0.3, d + side * 0.9 + Vector3(0, 2.1, 0) - f * 0.3, d - side * 0.9 + Vector3(0, 2.1, 0) - f * 0.3], f, "dark", 2)
			for k: float in [-1.0, 1.0]:
				box(Transform3D(b, d + side * k * 1.3 + Vector3(0, 1.2, 0)), Vector3(0.6, 2.6, 0.8), "stone", 1)
			box(Transform3D(b, d + Vector3(0, 2.7, 0)), Vector3(3.6, 0.6, 1.0), "stone", 1)
		if passage:
			# Upright slabs lining the cut, stepping down with the mound.
			var r2 := (s.size as Vector2).x / 2.0
			var steps := int(ceilf((r2 - reach) / 1.2))
			for i in steps:
				var u := reach + 0.6 + i * 1.2
				for k: float in [-1.0, 1.0]:
					var q: Vector3 = (s.pos as Vector3) + f * u + side * k * (PASSAGE_HALF + 0.15)
					var top := _dome({"kind": "", "pos": s.pos, "size": s.size, "height": s.height}, q.x, q.z)
					if top < 0.25:
						continue
					var g := _g(q.x, q.z)
					var slab := Transform3D(b.scaled_local(Vector3(1, top + 0.2, 1)), Vector3(q.x, g - 0.1, q.z))
					if not model(slab, "course_slab_a" if (i + int(k > 0)) % 2 == 0 else "course_slab_b"):
						box(Transform3D(b, Vector3(q.x, g + top / 2.0 - 0.1, q.z)), Vector3(0.4, top + 0.2, 1.15), "stone", 1)
		_clear.append([Vector2(d.x, d.z) + Vector2(f.x, f.z) * 5.0, 6.5])

	func _arrival(s: Dictionary) -> void:
		var m := _arrival_mound(s)
		var p: Vector3 = m.pos
		var r := (m.size as Vector2).x / 2.0
		_clear.append([Vector2(p.x, p.z), r + 2.0])
		var n := int(r * 2.2)
		for k in n:
			var a := TAU * k / n
			var q := p + Vector3(cos(a), 0, sin(a)) * (r - 0.3)
			_stone(Transform3D(Basis(Vector3.UP, a), Vector3(q.x, _g(q.x, q.z) - 0.15, q.z)), 0.7, 0.5)
		_door(m, r * 0.98)
		_clear.append([Vector2((s.pos as Vector3).x, (s.pos as Vector3).z), 6.0])

	## The open boss chamber: dry-stone wall round a flat floor, a wide gap
	## down to the pier at -Z, a narrow way in at +Z, a high seat inside.
	func _chamber(s: Dictionary) -> void:
		if (s.get("room", Vector2.ZERO) as Vector2) != Vector2.ZERO:
			_chamber_room(s)
			return
		var xf := _shape_xf(s)
		var half: Vector2 = (s.size as Vector2) / 2.0
		var y := (s.pos as Vector3).y
		_clear.append([Vector2((s.pos as Vector3).x, (s.pos as Vector3).z), half.length() + 2.0])
		var segs: Array = []
		# Edges in shape space: (across, forward) from a to b.
		segs.append([Vector2(-half.x, -half.y), Vector2(half.x, -half.y), 7.0])     # front (-Z): wide gap
		segs.append([Vector2(-half.x, half.y), Vector2(half.x, half.y), 2.5])       # back: way in
		segs.append([Vector2(-half.x, -half.y), Vector2(-half.x, half.y), 0.0])
		segs.append([Vector2(half.x, -half.y), Vector2(half.x, half.y), 0.0])
		for e in segs:
			var a: Vector2 = e[0]
			var b: Vector2 = e[1]
			var gap := float(e[2])
			var len := (b - a).length()
			var steps := int(len / 1.6)
			for k in steps:
				var t := (k + 0.5) / steps
				var m := a.lerp(b, t)
				if gap > 0.0 and absf(m.x) < gap / 2.0:
					continue
				var hh := 1.3 + 0.5 * (noise.get_noise_2d(m.x * 0.7, m.y * 0.7) + 0.5)
				if rng.randf() < 0.12:
					hh *= 0.45   # tumbled
				var p := xf * Vector3(m.x, 0, -m.y)
				p.y = y
				var along := (b - a).normalized()
				var yaw := float(s.yaw) + atan2(along.y, along.x)
				var wb := Basis(Vector3.UP, yaw)
				var wname := "course_wall_low" if hh < 1.0 else ("course_wall_a" if k % 2 == 0 else "course_wall_b")
				var wxf := Transform3D(wb.scaled_local(Vector3(1, hh / (0.7 if hh < 1.0 else 1.6), 1)), p + Vector3(0, -0.05, 0))
				if not model(wxf, wname):
					box(Transform3D(wb, p + Vector3(0, hh / 2.0 - 0.05, 0)), Vector3(1.65, hh, 0.9), "stone", 1)
				walls.append([p + Vector3(0, 1.0, 0), Vector3(1.65, 2.0, 0.9), yaw])
		# Corner stones and the high seat at the back.
		for c in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(-half.x, half.y), Vector2(half.x, half.y)]:
			var p := xf * Vector3(c.x, 0, -c.y)
			p.y = y
			_stone(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), 3.0, 0.6)
		var seat := xf * Vector3(0, 0, half.y - 1.6)
		seat.y = y
		var sb := Basis(Vector3.UP, float(s.yaw))
		box(Transform3D(sb, seat + Vector3(0, 0.3, 0)), Vector3(3.2, 0.6, 2.2), "stone", 1)
		box(Transform3D(sb, seat + Vector3(0, 1.6, 0.8)), Vector3(3.0, 2.6, 0.5), "stone", 2)
		box(Transform3D(sb, seat + Vector3(0, 0.75, 0.1)), Vector3(1.6, 0.3, 1.2), "fur", 1)

	## The boss field (2026-12-18, Casey: the fight plays on a field bigger
	## than the chamber, its walls broken open): the marker's rectangle is the
	## levelled field; a walled room stands inside it with some sides left
	## open (the hole's own rubble marks them) and one doorway (the victory
	## lane's gate). No seat: the Mound-King brings his own throne.
	func _chamber_room(s: Dictionary) -> void:
		var xf := _shape_xf(s)
		var half: Vector2 = (s.size as Vector2) / 2.0
		var y := (s.pos as Vector3).y
		_clear.append([Vector2((s.pos as Vector3).x, (s.pos as Vector3).z), half.length() + 2.0])
		var rh: Vector2 = (s.room as Vector2) / 2.0
		var ro: Vector2 = s.get("room_offset", Vector2.ZERO)
		var open := String(s.get("open_sides", "")).replace(" ", "").split(",", false)
		var door := String(s.get("door", "")).split(":")
		# Sides as local (x, z) from a to b; along = the coordinate the door uses.
		var sides := {
			"n": [Vector2(ro.x - rh.x, ro.y - rh.y), Vector2(ro.x + rh.x, ro.y - rh.y)],
			"s": [Vector2(ro.x - rh.x, ro.y + rh.y), Vector2(ro.x + rh.x, ro.y + rh.y)],
			"w": [Vector2(ro.x - rh.x, ro.y - rh.y), Vector2(ro.x - rh.x, ro.y + rh.y)],
			"e": [Vector2(ro.x + rh.x, ro.y - rh.y), Vector2(ro.x + rh.x, ro.y + rh.y)]}
		for side: String in sides:
			if side in open:
				continue
			var a: Vector2 = sides[side][0]
			var b: Vector2 = sides[side][1]
			var gap_at := INF
			var gap_w := 0.0
			if door.size() == 3 and door[0] == side:
				gap_at = float(door[1])
				gap_w = float(door[2])
			var len := (b - a).length()
			var steps := maxi(1, int(len / 1.6))
			for k in steps:
				var t := (k + 0.5) / steps
				var m := a.lerp(b, t)
				var along := (m.x - ro.x) if side in ["n", "s"] else (m.y - ro.y)
				if absf(along - gap_at) < gap_w / 2.0 + 0.6:
					continue
				var hh := 1.3 + 0.5 * (noise.get_noise_2d(m.x * 0.7, m.y * 0.7) + 0.5)
				if rng.randf() < 0.12:
					hh *= 0.45   # tumbled
				var p := xf * Vector3(m.x, 0, m.y)
				p.y = y
				var dir := (b - a).normalized()
				var yaw := float(s.yaw) + atan2(-dir.y, dir.x)
				var wb := Basis(Vector3.UP, yaw)
				var wname := "course_wall_low" if hh < 1.0 else ("course_wall_a" if k % 2 == 0 else "course_wall_b")
				var wxf := Transform3D(wb.scaled_local(Vector3(1, hh / (0.7 if hh < 1.0 else 1.6), 1)), p + Vector3(0, -0.05, 0))
				if not model(wxf, wname):
					box(Transform3D(wb, p + Vector3(0, hh / 2.0 - 0.05, 0)), Vector3(1.65, hh, 0.9), "stone", 1)
				walls.append([p + Vector3(0, 1.0, 0), Vector3(1.65, 2.0, 0.9), yaw])
			if gap_w > 0.0:
				# Tall door posts either side of the doorway.
				for sx in [-1.0, 1.0]:
					var at: float = gap_at + sx * (gap_w / 2.0 + 0.35)
					var q := Vector2(ro.x + at, a.y) if side in ["n", "s"] else Vector2(a.x, ro.y + at)
					var p := xf * Vector3(q.x, 0, q.y)
					p.y = y
					box(Transform3D(Basis(Vector3.UP, float(s.yaw)), p + Vector3(0, 1.2, 0)), Vector3(0.7, 2.4, 0.7), "stone", 2)
					walls.append([p + Vector3(0, 1.2, 0), Vector3(0.7, 2.4, 0.7), float(s.yaw)])
		# Stubs of the old walls out on the field (`ruins`): the same stones,
		# lower and broken.
		for run in String(s.get("ruins", "")).split(";", false):
			var v := run.split(",")
			if v.size() != 4:
				continue
			var a := Vector2(float(v[0]), float(v[1]))
			var b := Vector2(float(v[2]), float(v[3]))
			var steps := maxi(1, ceili((b - a).length() / 1.6))
			for k in steps:
				var m := a.lerp(b, (k + 0.5) / steps)
				var hh := 0.8 + 0.7 * (noise.get_noise_2d(m.x * 0.9, m.y * 0.9) + 0.5)
				var p := xf * Vector3(m.x, 0, m.y)
				p.y = y
				var dir := (b - a).normalized()
				var yaw := float(s.yaw) + atan2(-dir.y, dir.x) + rng.randf_range(-0.12, 0.12)
				var wb := Basis(Vector3.UP, yaw)
				var wname := "course_wall_low" if hh < 1.0 else ("course_wall_a" if k % 2 == 0 else "course_wall_b")
				var wxf := Transform3D(wb.scaled_local(Vector3(1, hh / (0.7 if hh < 1.0 else 1.6), 1)), p + Vector3(0, -0.05, 0))
				if not model(wxf, wname):
					box(Transform3D(wb, p + Vector3(0, hh / 2.0 - 0.05, 0)), Vector3(1.65, hh, 0.9), "stone", 1)
				walls.append([p + Vector3(0, 1.0, 0), Vector3(1.65, 2.0, 0.9), yaw])
		# Corner stones where two standing walls meet.
		for c in [["n", "w"], ["n", "e"], ["s", "w"], ["s", "e"]]:
			if c[0] in open or c[1] in open:
				continue
			var q := Vector2(ro.x + (rh.x if c[1] == "e" else -rh.x), ro.y + (rh.y if c[0] == "s" else -rh.y))
			var p := xf * Vector3(q.x, 0, q.y)
			p.y = y
			_stone(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), 1.6, 0.6)

	func _jetty(s: Dictionary) -> void:
		var xf := _shape_xf(s)
		var half: Vector2 = (s.size as Vector2) / 2.0
		var y := (s.pos as Vector3).y
		var b := Basis(Vector3.UP, float(s.yaw))
		if (s.size as Vector2).is_equal_approx(Vector2(8, 20)):
			var c := xf.origin
			c.y = y
			if model(Transform3D(b, c), "course_jetty"):
				return
		var n := int(s.size.y / 0.5)
		for k in n:
			var f := -half.y + (k + 0.5) * 0.5
			var p := xf * Vector3(0, 0, -f)
			p.y = y - 0.12
			box(Transform3D(b, p), Vector3(s.size.x, 0.2, 0.46), "wood" if k % 3 else "wood_dark", 1)
		for f in range(int(-half.y), int(half.y) + 1, 3):
			for sx: float in [-1.0, 1.0]:
				var p := xf * Vector3(sx * (half.x - 0.2), 0, -f)
				var bottom := minf(_g(p.x, p.z), WATER - 1.5)
				var top := y + 0.5
				box(Transform3D(b, Vector3(p.x, (top + bottom) / 2.0, p.z)), Vector3(0.32, top - bottom, 0.32), "wood_dark", 1)
		# The carved gate at the far end and the beacon basket.
		var end := xf * Vector3(0, 0, -half.y + 1.0)
		end.y = y
		var side := b * Vector3(1, 0, 0)
		for sx: float in [-1.0, 1.0]:
			box(Transform3D(b, end + side * sx * 3.0 + Vector3(0, 3.0, 0)), Vector3(0.6, 6.0, 0.6), "wood_dark", 1)
		box(Transform3D(b, end + Vector3(0, 6.2, 0)), Vector3(7.0, 0.6, 0.7), "wood", 1)
		var beacon := xf * Vector3(half.x - 0.6, 0, -half.y + 2.5)
		beacon.y = y
		box(Transform3D(b, beacon + Vector3(0, 1.4, 0)), Vector3(0.14, 2.8, 0.14), "iron", 1)
		lathe(Transform3D(Basis.IDENTITY, beacon + Vector3(0, 2.8, 0)), [Vector2(0.25, 0), Vector2(0.55, 0.55)], "iron", 6, [], false)

	func _spot(s: Dictionary) -> void:
		var p: Vector3 = s.pos
		p.y = _g(p.x, p.z)
		box(Transform3D(Basis.IDENTITY, p + Vector3(0, 0.6, 0)), Vector3(0.12, 1.2, 0.12), "wood_dark", 1)
		box(Transform3D(Basis(Vector3.UP, float(s.yaw)), p + Vector3(0, 1.2, 0)), Vector3(0.8, 0.45, 0.06), "paint_cream", 0)
		var txt := String(s.note)
		if int(s.hole) > 0:
			txt = "%d: %s" % [int(s.hole), txt]
		labels.append([txt, p + Vector3(0, 1.9, 0)])

	func _terrace_dressing(s: Dictionary) -> void:
		var xf := _shape_xf(s)
		var half: Vector2 = (s.size as Vector2) / 2.0
		var y := (s.pos as Vector3).y
		if opts.get("spots", false) and int(s.hole) > 0:
			var lab := "Hole %d" % int(s.hole)
			if String(s.note) != "":
				lab += ": " + String(s.note)
			labels.append([lab, xf * Vector3(-half.x, 0, half.y) + Vector3(0, 1.2, 0)])
		for d in String(s.dressing).split(",", false):
			_dressing(s, d.strip_edges(), xf, half, y)

	## Inside a room chamber's field (the boss fight's floor, grown by 1 m):
	## other holes' dressing stays off it.
	func _in_field(p: Vector3) -> bool:
		for c in plan.shapes:
			if String(c.kind) == "chamber" and (c.get("room", Vector2.ZERO) as Vector2) != Vector2.ZERO \
					and _rect_w(c, p.x, p.z, 0.01, 1.0) > 0.0:
				return true
		return false

	## `p` pushed out past the nearest edge of a room chamber's field it is
	## on (moved, not dropped, so the valley's later randoms stay put).
	func _off_field(p: Vector3) -> Vector3:
		for c in plan.shapes:
			if String(c.kind) != "chamber" or (c.get("room", Vector2.ZERO) as Vector2) == Vector2.ZERO:
				continue
			var cx := _shape_xf(c)
			var l := cx.affine_inverse() * p
			var h: Vector2 = (c.size as Vector2) / 2.0 + Vector2(1.0, 1.0)
			if absf(l.x) >= h.x or absf(l.z) >= h.y:
				continue
			if h.x - absf(l.x) < h.y - absf(l.z):
				l.x = signf(l.x) * h.x
			else:
				l.z = signf(l.z) * h.y
			var q := cx * l
			return Vector3(q.x, p.y, q.z)
		return p

	func _dressing(s: Dictionary, d: String, xf: Transform3D, half: Vector2, y: float) -> void:
		var yaw := float(s.yaw)
		match d:
			# The sea floor (bonus chapter). Each stands just off the terrace.
			"kettle":
				# Aegir's brewing kettle, past the terrace's far end.
				_sea_prop("deep_kettle", xf * Vector3(0, 0, -half.y - 6.5), yaw + 0.4, 1.15, xf.basis * Vector3.FORWARD)
			"anchor":
				_sea_prop("deep_anchor", xf * Vector3(half.x + 3.0, 0, -half.y * 0.3), yaw + 1.1, 1.0, xf.basis * Vector3.RIGHT)
			"ribs":
				# A whale's ribcage along the terrace's side.
				_sea_prop("deep_ribs", xf * Vector3(-half.x - 4.5, 0, 0), yaw, 1.0, xf.basis * Vector3.LEFT)
			"figurehead":
				_sea_prop("deep_figurehead", xf * Vector3(half.x + 2.5, 0, half.y * 0.5), yaw - 0.6, 1.3, xf.basis * Vector3.RIGHT)
			"wreck":
				# The sunken longship the golfers came in, on its side by the terrace.
				var w := xf * Vector3(-half.x - 5.0, 0, -1.0)
				w.y = _g(w.x, w.z) - 0.6
				_longship(Transform3D(Basis(Vector3.UP, yaw + 0.2) * Basis(Vector3.BACK, 0.45), w), 1.0)
				_clear.append([Vector2(w.x, w.z), 8.0])
			"kelp_ring":
				for k in 22:
					var a := TAU * k / 22 + rng.randf_range(-0.1, 0.1)
					var p := xf * Vector3(cos(a) * (half.x + rng.randf_range(1.8, 3.5)), 0, sin(a) * (half.y + rng.randf_range(1.8, 3.5)))
					_kelp(Vector3(p.x, _g(p.x, p.z) - 0.05, p.z), rng.randf_range(0.8, 1.6))
			"ship_stones":
				# A ship-shaped ring of standing stones round the terrace.
				var n := 24
				for k in n:
					var a := TAU * k / n
					var l := Vector2(cos(a) * (half.y + 3.0), sin(a) * (half.x + 2.0) * (1.0 - 0.55 * pow(absf(cos(a)), 6)))
					var p := xf * Vector3(l.y, 0, -l.x)
					var tall := 2.6 if absf(cos(a)) > 0.97 else 1.1 + 0.5 * (1.0 - absf(cos(a)))
					_stone(Transform3D(Basis(Vector3.UP, a), Vector3(p.x, _g(p.x, p.z) - 0.1, p.z)), tall, 0.38)
			"palisade":
				for k in range(-int(half.x) - 4, int(half.x) + 5):
					if absf(k) < 1.6:
						continue
					var p := xf * Vector3(k * 0.65, 0, 0)
					var hh := rng.randf_range(1.8, 2.3)
					lathe(Transform3D(Basis.IDENTITY, Vector3(p.x, _g(p.x, p.z) - 0.1, p.z)), [Vector2(0.17, 0), Vector2(0.17, hh), Vector2(0, hh + 0.3)], "wood", 5, [], true)
				var b := Basis(Vector3.UP, float(s.yaw))
				for sx: float in [-1.0, 1.0]:
					var gp := xf * Vector3(sx * 1.35, 0, 0)
					box(Transform3D(b, Vector3(gp.x, y + 1.4, gp.z)), Vector3(0.35, 2.8, 0.35), "wood_dark", 1)
				var top := xf * Vector3(0, 0, 0)
				box(Transform3D(b, Vector3(top.x, y + 2.85, top.z)), Vector3(3.4, 0.3, 0.35), "wood_dark", 1)
			"cairn_ring":
				for k in 14:
					var a := TAU * k / 14
					var p := xf * Vector3(cos(a) * (half.x + 1.8), 0, sin(a) * (half.y + 1.8))
					p = _off_field(p)
					rock(Transform3D(Basis(Vector3.UP, a), Vector3(p.x, _g(p.x, p.z) - 0.1, p.z)), rng.randf_range(1.0, 1.9), 0.42, "rune", 0.6, 0.8, 5, 2)
				var t := xf * Vector3(-half.x - 3.0, 0, -half.y + 2.0)
				t.y = _g(t.x, t.z)
				if not _in_field(t):
					lathe(Transform3D(Basis.IDENTITY, t), [Vector2(0.22, 0), Vector2(0.1, 3.6), Vector2(0, 3.8)], "root", 5, [], false)
				for k in 6:
					var q := xf * Vector3(rng.randf_range(-half.x, half.x), 0, rng.randf_range(-half.y, half.y) + half.y + 2.0)
					if _in_field(q):
						continue
					blob(Transform3D(Basis.IDENTITY, Vector3(q.x, _g(q.x, q.z) + 0.08, q.z)), 0.14, "stone", 0.6, 5)

	# ---------------------------------------------------------------- trees

	func _trees() -> void:
		var a: Rect2 = plan.area
		var pad_hits := func(x: float, z: float) -> bool:
			var c := Vector2i(roundi(x / 2.0), roundi(z / 2.0))
			for dx in range(-2, 3):
				for dz in range(-2, 3):
					if _pad_cells.has(c + Vector2i(dx, dz)) or _keep.has(c + Vector2i(dx, dz)):
						return true
			return false
		for k in 900:
			var x := rng.randf_range(a.position.x, a.end.x)
			var z := rng.randf_range(a.position.y, minf(a.end.y, float(plan.shore_z) - 2.0))
			var off := absf(x - float(plan.valley_x)) / float(plan.half_width)
			if rng.randf() > lerpf(0.18, 1.0, smoothstep(0.35, 1.0, off)):
				continue
			if _blocked(x, z) or pad_hits.call(x, z):
				continue
			var p := Vector3(x, _g(x, z) - 0.05, z)
			if p.y < WATER + 0.3:
				continue
			if rng.randf() < 0.8:
				_tree(p, rng.randf_range(0.9, 1.8))
			else:
				rock(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p), rng.randf_range(0.5, 1.3), rng.randf_range(0.5, 1.0), "stone", 1.0, 0.6, 6, 2)

	## Grass clumps and a few with small pale flowers round the greens, thick by the
	## kerbs and thinning out over a few metres, where players stand close
	## enough to see the bare ground. Its own dice: nothing else moves.
	const CLUMPS := 620
	func _undergrowth() -> void:
		var dice := RandomNumberGenerator.new()
		dice.seed = 4711
		var cells := _pad_cells.keys()
		if cells.is_empty():
			return
		cells.sort()
		var left := CLUMPS
		for k in CLUMPS * 12:
			if left <= 0:
				break
			var c: Vector2i = cells[dice.randi() % cells.size()]
			var a := dice.randf_range(0, TAU)
			var x := c.x * 2.0 + cos(a) * dice.randf_range(1.5, 5.5)
			var z := c.y * 2.0 + sin(a) * dice.randf_range(1.5, 5.5)
			if not _open_grass(x, z):
				continue
			left -= 1
			var p := Vector3(x, _g(x, z) - 0.03, z)
			# Lit like the ground they stand in, so they read as grass and not as dark flecks.
			var blades := dice.randi_range(3, 5)
			var tall := dice.randf_range(0.16, 0.34)
			var flowers := dice.randf() < 0.16
			for b in blades:
				var t := TAU * b / blades + dice.randf_range(-0.4, 0.4)
				var out := Vector3(cos(t), 0, sin(t))
				var side := Vector3(-sin(t), 0, cos(t)) * 0.035
				var root := p + out * dice.randf_range(0.02, 0.1)
				var tip := root + Vector3(0, tall * dice.randf_range(0.7, 1.1), 0) + out * tall * 0.4
				var key := "leaf" if b % 2 else "moss"
				_blade(root - side, root + side, tip, key, b % 2)
				if flowers:
					_blade(tip - side * 0.9 - Vector3(0, 0.07, 0), tip + side * 0.9 - Vector3(0, 0.07, 0), tip + Vector3(0, 0.05, 0), "paint_cream", 2)

	## A blade seen from both sides, shaded as if it faced the sky.
	func _blade(a: Vector3, b: Vector3, c: Vector3, key: String, tone: int) -> void:
		var n := (b - a).cross(c - a).normalized()
		for s: float in [1.0, -1.0]:
			face([a, b, c], (n * 0.35 * s + Vector3.UP).normalized() if n.y * s >= 0.0 else (n * 0.75 * s + Vector3.UP * 0.65).normalized(), key, tone)

	## Plain grass near a green: clear of every hole's cells, mounds, the boss
	## field, the stream, the shore, rock faces and other holes' kept ground.
	func _open_grass(x: float, z: float) -> bool:
		var near := Vector2i(roundi(x / 2.0), roundi(z / 2.0))
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var q := near + Vector2i(dx, dz)
				if _keep.has(q):
					return false
				if _pad_cells.has(q) and maxf(absf(q.x * 2.0 - x), absf(q.y * 2.0 - z)) < 1.35:
					return false
		var g := _g(x, z)
		if g < WATER + 1.0 or absf(_g(x + 0.8, z) - g) > 0.45 or absf(_g(x, z + 0.8) - g) > 0.45:
			return false
		if _near_mound(x, z) or _in_field(Vector3(x, 0, z)):
			return false
		return _stream.size() < 2 or float(_near_stream(x, z)[0]) > STREAM_BANK

	func _blocked(x: float, z: float) -> bool:
		for s in plan.shapes:
			var k := String(s.kind)
			if k == "terrace" or k == "chamber" or k == "jetty" or k == "spot":
				if _rect_w(s, x, z, 0.01, 4.0) > 0.0:
					return true
		for c in _clear:
			if (Vector2(x, z) - (c[0] as Vector2)).length() < float(c[1]):
				return true
		if _stream.size() > 1 and float(_near_stream(x, z)[0]) < STREAM_BANK + 0.5:
			return true
		return false

	func _tree(p: Vector3, s: float) -> void:
		lathe(Transform3D(Basis.IDENTITY, p), [Vector2(0.16 * s, 0.0), Vector2(0.12 * s, 1.4 * s), Vector2(0.0, 1.5 * s)], "wood_dark", 5, [], false)
		for k in 3:
			var y := (1.0 + k * 0.9) * s
			var r := (1.3 - k * 0.32) * s
			lathe(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)), p + Vector3(0, y, 0)), [Vector2(r, 0.0), Vector2(0.0, 1.4 * s)],
					"leaf" if k % 2 == 0 else "moss", 6, [], true)
