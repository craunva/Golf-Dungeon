extends SceneTree
## Writes hole 18 of Chapter 2, "The Eagle's Field": the Wind-Eagle boss
## fight (design doc step 5, on the doc's recommended answers; Casey's own
## answers may still change it). A round green 22.5 m across that covers the
## stone field under the harbour gate, its rim open to the sky but for a low kerb
## behind the tee and behind each cup; four wind lanes in a pinwheel round a
## calm eye, with a weather vane each; four standing stones with a mooring
## spot by each; cups west, in the eye and at the gate's foot. The Eagle sits
## on the course's harbour gate (FleetCourse._harbour: this hole brings only
## the portcullis in its doorway). When he is freed the portcullis rises and
## a last level lane runs through the gateway to a cup at the foot of the
## bridge; sinking it lights the two beacons there.
## The fight's layout is the test arena's (tools/make_eagle_test.gd), which
## the rules were tried on. make_chapter2_back9.gd calls make() for hole 18.
##   godot --headless --path . -s res://tools/make_eagles_field.gd     writes the hole
##   godot --path . -s res://tools/make_eagles_field.gd -- --out=<prefix>
##       (window) also stands it on the course and saves pictures
## Running it again overwrites hand edits to the hole.

const PATH := "res://holes/fleet/c2_18_eagles_field.json"

## Where the chapter's arrangement puts this hole (cells, steps, cells): the
## eye on the middle of the course's Eagle's Field. Not fit_course.gd's own
## answer, which centres the whole footprint, last lane and all.
const OFFSET := Vector3i(15, 24, -47)

# Hole metres: the tee is at (0, 0) facing north.
const EYE := Vector3(0, 0, -12)
const RADIUS := 11.25
## The harbour gate's doorway: the course's stone field ends at the green's
## rim (FleetCourse.FIELD_TRIM) and the gate stands GATE_OUT beyond that.
const GATE := Vector3(0, 0, -24)
# West, in the eye, at the gate's foot; then through the gateway.
const CUPS := [Vector3(-8.5, 0, -12.0), Vector3(0, 0, -12.0), Vector3(0, 0, -20.5)]
const STEPS := [Vector3(-7.4, 0, -13.0), Vector3(1.2, 0, -12.8), Vector3(1.3, 0, -20.2)]
const LANE_CUP := Vector3(0, 0, -30.0)
## The last lane's cells (x 0), south to north; the last is its dead end.
const LANE_CELLS := [-12, -13, -14, -15]
# The pinwheel: {middle, [across, along], r (0 blows north, 90 west, 180
# south, 270 east as laid)}. Each lane lies along one side of the eye.
const LANES := [
	[Vector3(2.5, 0, -15.5), [3.0, 9.0], 270],    # north of the eye
	[Vector3(3.5, 0, -9.5), [3.0, 9.0], 180],     # east
	[Vector3(-2.5, 0, -8.5), [3.0, 9.0], 90],     # south
	[Vector3(-3.5, 0, -14.5), [3.0, 9.0], 0],     # west
]
# {kind, pos, r, stage, min_players}: two oarsmen (shield walls), two ravens
# (casters), three great horns (rune stones), each by the lane it blows:
# west, north and east. The south lane has none and blows to the end.
const GUARDS := [
	[CombatRules.SHIELD, Vector3(-6.6, 0, -10.4), 45, 1, 0],
	[CombatRules.SHIELD, Vector3(-6.6, 0, -13.6), 135, 1, 0],
	[CombatRules.SHIELD, Vector3(-5.6, 0, -12.0), 90, 1, 2],
	[CombatRules.CASTER, Vector3(7.2, 0, -10.8), -90, 2, 0],
	[CombatRules.CASTER, Vector3(-1.2, 0, -5.6), 0, 2, 0],
	[CombatRules.CASTER, Vector3(0.0, 0, -18.4), 0, 2, 2],
	[CombatRules.RUNE_STONE, Vector3(-3.5, 0, -19.9), 0, 3, 0],
	[CombatRules.RUNE_STONE, Vector3(2.5, 0, -17.9), 0, 3, 0],
	[CombatRules.RUNE_STONE, Vector3(5.9, 0, -12.0), -90, 3, 0],
]
# Standing stones between the lanes, and a mooring spot by each.
const STONES := [Vector3(6.2, 0, -18.2), Vector3(6.2, 0, -5.8), Vector3(-6.2, 0, -5.8), Vector3(-6.2, 0, -18.2)]
const RINGS := [Vector3(7.4, 0, -18.2), Vector3(7.4, 0, -5.8), Vector3(-7.4, 0, -5.8), Vector3(-7.4, 0, -18.2)]
const MEAD := Vector3(9.2, 0, -14.6)
const BRAZIER := Vector3(-4.6, 0, -3.4)
const BEACONS := [Vector3(-2.7, 0, -31.2), Vector3(2.7, 0, -31.2)]
## Low kerbs on the rim, each [middle (degrees: 0 east, 90 south, 180 west,
## 270 north), from, to (degrees either side of the middle)]: either side of
## the tee, behind the west cup, either side of the gateway.
const KERBS := [[90, 5.4, 20.0], [90, -20.0, -5.4], [180, -15.0, 15.0], [270, 5.4, 26.0], [270, -26.0, -5.4]]
const KERB_HEIGHT := 0.15

var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


static func make() -> HoleData:
	var ed := HoleEdit.new(HoleData.new())
	var h := ed.hole
	h.tiles.clear()
	h.objects.clear()
	h.id = "c2-18-eagles-field"
	h.hole_name = "The Eagle's Field"
	h.author = "Claude for Casey (first draft)"
	h.par = 0
	h.clear = "boss"
	h.theme = "fleet"
	h.enclosure = "open_sky"
	h.scenery = ""
	ed.place_tile("tee", 0, 0, 0)
	for i in LANE_CELLS.size():
		ed.place_tile("dead_end" if i == LANE_CELLS.size() - 1 else "straight", 0, 0, int(LANE_CELLS[i]))
	_green(ed)
	for k in KERBS:
		var pts := PackedVector2Array()
		var n := 8
		for i in n + 1:
			var a := deg_to_rad(float(k[0]) + lerpf(float(k[1]), float(k[2]), float(i) / n))
			pts.append(Vector2(EYE.x, EYE.z) + Vector2(cos(a), sin(a)) * (RADIUS - 0.12))
		ed.add_curve_wall(pts, false, NAN, KERB_HEIGHT)
	# He sits on the course's gate; his arena is measured from the eye.
	_put(h, "boss", GATE, 0, {"arena": RADIUS + 1.0, "kind": EagleFight.KIND, "gate": false})
	for i in 3:
		_put(h, "cup", CUPS[i], 0, {"stage": i + 1})
		_put(h, "rune_step", STEPS[i], 0, {"stage": i + 1})
	_put(h, "cup", LANE_CUP, 0, {"stage": BossFight.LANE})
	for l in LANES:
		# A weather vane on the outer side (the pinwheel turns clockwise as
		# laid, so that is each lane's left), towards its downwind end.
		var sz: Array = l[1]
		_put(h, WindField.TYPE, l[0], l[2], {"size": sz, "horn": false,
				"vane": [-(float(sz[0]) / 2.0 + 0.35), -float(sz[1]) / 4.0]})
	for g in GUARDS:
		var e := CombatRules.enemy_object({"kind": g[0], "pos": g[1], "r": posmod(int(g[2]), 360)})
		e.params["stage"] = g[3]
		if int(g[4]) > 0:
			e.params["min_players"] = g[4]
		h.objects.append(e)
	for s in STONES:
		_put(h, "rock", s, 0, {"radius": 0.32, "height": 1.1, "cover": 0.4})
	for r in RINGS:
		_put(h, "gather_ring", r, 0, {})
	# Recovery: a Mead Horn for phase 2, a Brazier that lights in phase 3.
	_put(h, BossFight.MEAD, MEAD, 0, {"stage": 2})
	_put(h, BossFight.BRAZIER, BRAZIER, 0, {"stage": 3})
	# The portcullis in the gate's doorway, and the beacons at the bridge's foot.
	_put(h, "gate", GATE, 0, {"width": 1.9, "height": 2.4, "lift": 2.5, "hold": "boss"})
	for b in BEACONS:
		_put(h, "beacon", b, 0, {})
	h.refresh()
	return h


## The round green: full tiles where they fit wholly inside, small floor
## out to a round edge (an open drop) for the rest.
static func _green(ed: HoleEdit) -> void:
	var h := ed.hole
	var eye := Vector2(EYE.x, EYE.z)
	for x in range(-6, 7):
		for z in range(-12, 0):
			var inside := true
			for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				if (Vector2(x, z) * TileCatalog.CELL + c).distance_to(eye) > RADIUS - 0.3:
					inside = false
			if inside:
				ed.place_tile("plaza", x, 0, z)
	var ring := PackedVector2Array()
	for i in 72:
		var a := TAU * i / 72.0
		ring.append(eye + Vector2(cos(a), sin(a)) * RADIUS)
	ed.fill_shape(ring, 0.0, false, 0, true)
	# Keep the small floor only where no tile lies, and drop the odd square
	# the fill laid just outside the round edge (it would stay whole).
	var tiled := {}
	for t in h.tiles:
		tiled[Vector2i(int(t.x), int(t.z))] = true
	var outline := PackedVector2Array()
	for o in h.objects:
		if CurveWall.is_edge(o):
			outline = CurveWall.outline(o)
	var kept: Array[Dictionary] = []
	for q in h.sculpt:
		var c := Vector2i(int(q.x), int(q.z))
		var mid := Sculpt.centre(c)
		if tiled.has(Vector2i(roundi(mid.x / TileCatalog.CELL), roundi(mid.y / TileCatalog.CELL))):
			continue
		var touches := false
		for piece in Geometry2D.intersect_polygons(PackedVector2Array(Sculpt.corners(c)), outline):
			touches = touches or absf(_area(piece)) > 1e-4
		if touches:
			kept.append(q)
	h.sculpt = kept
	ed._invalidate()


static func _area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i + 1) % poly.size()]
		a += p.x * q.y - q.x * p.y
	return a / 2.0


## An object at hole point `p` (cell plus offset), turned `r`.
static func _put(h: HoleData, type: String, p: Vector3, r: int, params: Dictionary) -> void:
	var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))
	var pr := params.duplicate()
	var local := TileCatalog.unrotate_point(Vector2(p.x - cell.x * TileCatalog.CELL, p.z - cell.y * TileCatalog.CELL), r)
	pr["offset"] = [snappedf(local.x, 0.001), snappedf(local.y, 0.001)]
	h.add_object(type, cell.x, 0, cell.y, r, pr)


func _run() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var h := make()
	var plan := EagleFight.eagle_plan(h)
	print("plan warnings: ", plan.warnings)
	print("eye ", plan.eagle.eye, "  lanes ", (plan.eagle.lanes as Array).size(), "  horns ", plan.eagle.horns)
	var rep := HoleValidator.check(h, false)
	print("valid ", rep.ok, " ", rep.errors, "  tiles ", h.tiles.size(), "  small squares ", h.sculpt.size())
	var err := h.save_json(ProjectSettings.globalize_path(PATH))
	print("saved ", PATH, " ", error_string(err))
	if out != "":
		await _shots(out)
	quit(0)


## Hole 18 on the course, as a run plays it.
func _shots(out: String) -> void:
	var def := ChapterDef.load_file("res://chapters/chapter_2.json")
	var holes := def.load_holes()
	var world := Node3D.new()
	root.add_child(world)
	var placed: Array = []
	for k in holes.size():
		var e: Dictionary = def.arrangement.entries[k]
		placed.append(ChapterLayout.placed(holes[k], e.offset, int(e.rot)))
	var theme := HoleTheme.get_theme(def.course_theme)
	var holder := Node3D.new()
	world.add_child(holder)
	var built := HoleBuilder.build(placed[8], holder, theme)
	var ref := HoleData.new()
	ref.enclosure = "open_sky"
	theme.build_environment(world, ref)
	var course := Course.instance(def.course)
	course.pads = Course.pads_from(placed)
	course.show_spots = false
	world.add_child(course)
	cam = Camera3D.new()
	cam.far = 1500
	world.add_child(cam)
	cam.make_current()
	for c in (built.enemies as Dictionary).values():
		(c as Cutout).set_dormant(false)
	await _wait(1.2)
	var o := Vector3(OFFSET.x * TileCatalog.CELL, OFFSET.y * TileCatalog.STEP, OFFSET.z * TileCatalog.CELL)
	var eye := o + EYE
	var gate := o + GATE
	await _shot(out + "tee.png", o + Vector3(0, 1.6, 1.2), gate + Vector3(0, 3.0, 0), 72)
	await _shot(out + "top.png", eye + Vector3(0, 34, -3.5), eye + Vector3(0, 0, -3.6), 55)
	await _shot(out + "side.png", eye + Vector3(24, 9, 8), eye + Vector3(0, 1, -5), 60)
	await _shot(out + "rim.png", eye + Vector3(7.5, 1.6, 3.0), eye + Vector3(10.5, 0.0, -6), 70)
	await _shot(out + "gate.png", eye + Vector3(1.5, 1.6, -3.0), gate + Vector3(0, 3.2, 0), 62)
	await _shot(out + "tee_join.png", o + Vector3(3.0, 2.4, 1.5), o + Vector3(0, 0, -2.0), 60)
	await _shot(out + "gate_foot.png", gate + Vector3(5.0, 7.0, 6.5), gate + Vector3(0, 0, 1.0), 60)
	var eagle: WindEagle = built.eagle
	eagle.show_state(WindEagle.FORWARD, true, 1)
	await _wait(1.0)
	await _shot(out + "grounded.png", eye + Vector3(2.5, 1.6, -1.0), gate + Vector3(0, 2.2, 0), 60)
	# He is freed: the portcullis rises; the last cup is sunk: the beacons catch.
	eagle.show_state(WindEagle.TUCKED, false, 0, true)
	for g in built.held_gates:
		(g as MovingPart).release()
	await _wait(MovingPart.OPEN_TIME + 0.8)
	await _shot(out + "freed.png", gate + Vector3(1.2, 1.6, 9.0), gate + Vector3(0, 2.6, 0), 62)
	for bc in built.beacons:
		(bc as Beacon).light()
	await _wait(1.5)
	await _shot(out + "lane.png", gate + Vector3(0.5, 1.6, 2.6), gate + Vector3(0, 1.2, -7), 70)
	await _shot(out + "bridge_foot.png", gate + Vector3(5.5, 3.2, -1.5), gate + Vector3(0, 1.0, -7.5), 66)
	await _shot(out + "far.png", eye + Vector3(-34, 14, 44), eye + Vector3(0, 6, -12), 55)


func _shot(path: String, from: Vector3, to: Vector3, fov: float) -> void:
	cam.fov = fov
	cam.look_at_from_position(from, to, Vector3.FORWARD if absf(from.x - to.x) + absf(from.z - to.z) < 0.5 else Vector3.UP)
	await _wait(0.4)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved ", path)


func _wait(t: float) -> void:
	await create_timer(t).timeout
