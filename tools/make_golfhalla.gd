extends SceneTree
## Writes hole 18 of Chapter 1, "Gates of Golfhalla": the Mound-King boss
## fight (boss design step 4, Casey 2026-12-18) on a 34 x 26 m field round
## the barrow chamber of the course (scenery/courses/barrow_valley.tscn,
## BossChamber). The chamber's north and east walls stand (the course's);
## its south and west walls are broken open (rubble here, so the ball meets
## it), so phase 1 plays in the forecourt south of the chamber, phase 2 in
## the grave field west of it and phase 3 back inside at the throne.
## make_chapter1.gd calls make() for hole 18.
##   godot --headless --path . -s res://tools/make_golfhalla.gd     writes the hole
##   godot --path . -s res://tools/make_golfhalla.gd -- --out=<prefix>
##       (window) also plays it on the course and saves pictures: the tee, from
##       above, each phase area
## Running it again overwrites hand edits to the hole.

const PATH := "res://holes/dungeon/c1_18_golfhalla.json"

## Designed in course metres (the chamber marker's yaw is 0, so the hole is
## not turned): hole point = course point - ORIGIN. ORIGIN is the course
## point of hole cell (0, 0) at floor 0: the chapter's arrangement offset
## (10, 6, 20) in cells and steps, which ChapterArrangement.fit_to_course
## gives for this hole on the marker at (36, 3, 28).
const ORIGIN := Vector3(20, 3, 40)
## The field: course cells x 10..26, z 8..20 (x 19..53 m, z 15..41 m).
const FIELD := Rect2i(10, 8, 17, 13)
const THRONE := Vector2(43, 16.2)
## On the field's west edge, so the walk from hole 17 reaches the cell behind it.
const TEE := Vector2(20.4, 38)
const CUPS := [Vector2(38, 36), Vector2(24, 21), Vector2(43, 20.2)]
const STEPS := [Vector2(39.3, 35.5), Vector2(25.3, 21.6), Vector2(44.6, 20.8)]
# {kind, course point, stage, min_players}; each faces the tee side.
const GUARDS := [
	[CombatRules.SHIELD, Vector2(34.2, 34.6), 1, 0],
	[CombatRules.SHIELD, Vector2(41.4, 38.6), 1, 0],
	[CombatRules.SHIELD, Vector2(37.4, 32.6), 1, 2],
	[CombatRules.CASTER, Vector2(29.0, 26.6), 2, 0],
	[CombatRules.CASTER, Vector2(21.4, 27.8), 2, 0],
	[CombatRules.CASTER, Vector2(30.2, 18.4), 2, 2],
	[CombatRules.RUNE_STONE, Vector2(38.6, 18.6), 3, 0],
	[CombatRules.RUNE_STONE, Vector2(47.6, 18.8), 3, 0],
	[CombatRules.RUNE_STONE, Vector2(43.0, 24.6), 3, 0],
]
# The grave field: humps (low lumpy mounds) and standing stones. Cover from
# the grave-wind and posts to bank off all fight long.
const HUMPS := [Vector2(22.2, 33.4), Vector2(27.0, 31.2), Vector2(25.2, 26.0), Vector2(31.0, 29.4),
		Vector2(20.8, 23.6), Vector2(28.2, 22.2), Vector2(35.6, 39.2)]
const STONES := [Vector2(24.6, 36.6), Vector2(30.0, 34.8), Vector2(23.2, 29.6), Vector2(27.6, 18.0), Vector2(32.0, 21.4)]
# The broken walls: heaps of tumbled stones on the old west (x 33) and
# south (z 31) walls' lines, with gaps to play through.
const RUBBLE := [Vector2(33, 16.0), Vector2(33, 20.4), Vector2(33, 26.4), Vector2(33, 30.2),
		Vector2(35.2, 31), Vector2(40.6, 31), Vector2(46.4, 31), Vector2(51.6, 31)]
const RINGS := [Vector2(37.2, 24.4), Vector2(49.6, 25.2), Vector2(43.0, 28.4)]
## The victory lane (step 5): out of the room's east doorway (course cell
## z 9, the course's door "e:-4.75"), round to the south and down the slope
## beside the field in four ramps to the jetty (moved to x 56, its deck at
## 0.75 m (its boards 0.86), under the lane's 1 m felt so the jetty cup is open), to the jetty cup by the beacon. Course cell x 28; {z: [tile, step]},
## a ramp at its low (south) cell, its landing the cell north of it.
const LANE_X := 28
const LANE := {10: ["straight", 0], 11: ["straight", 0], 13: ["ramp", -1], 14: ["straight", -1], 15: ["straight", -1],
		17: ["ramp", -2], 18: ["straight", -2], 19: ["straight", -2], 21: ["ramp", -3], 23: ["ramp", -4],
		24: ["straight", -4], 25: ["straight", -4], 26: ["straight", -4], 27: ["straight", -4], 28: ["straight", -4],
		29: ["straight", -4], 30: ["straight", -4], 31: ["dead_end", -4]}
const JETTY_CUP := Vector2(56, 62)
## The jetty model's beacon basket (course_jetty, jetty marker at (56, 1, 57)
## turned 180): the fire goes in it.
const BEACON := Vector3(52.6, 0.75, 64.5)


func _initialize() -> void:
	_run.call_deferred()


## Course point (x, z) at floor 0 -> hole point.
static func at(p: Vector2) -> Vector3:
	return Vector3(p.x - ORIGIN.x, 0, p.y - ORIGIN.z)


## Heading (degrees) for something at `p` facing towards `to`.
static func face(p: Vector2, to: Vector2) -> int:
	var d := to - p
	return posmod(roundi(rad_to_deg(atan2(d.x, d.y)) / 15.0) * 15, 360)


static func make() -> HoleData:
	var h := HoleData.new()
	h.id = "c1-18-golfhalla"
	h.hole_name = "Gates of Golfhalla"
	h.author = "Claude for Casey"
	h.par = 0
	h.clear = "boss"
	h.scenery = "barrow"
	var o := Vector2i(roundi(ORIGIN.x / TileCatalog.CELL), roundi(ORIGIN.z / TileCatalog.CELL))
	for x in range(FIELD.position.x, FIELD.end.x):
		for z in range(FIELD.position.y, FIELD.end.y):
			h.add_tile("plaza", x - o.x, 0, z - o.y)
	_put(h, "tee_spot", at(TEE), posmod(face(TEE, CUPS[0]) + 180, 360), {})   # a tee looks along its north
	_put(h, "boss", at(THRONE), 0, {"arena": 36.0})
	for i in 3:
		_put(h, "cup", at(CUPS[i]), 0, {"stage": i + 1})
		_put(h, "rune_step", at(STEPS[i]), 0, {"stage": i + 1})
	for g in GUARDS:
		var e := CombatRules.enemy_object({"kind": g[0], "pos": at(g[1]), "r": face(g[1], TEE if int(g[2]) == 1 else (STEPS[0] if int(g[2]) == 2 else CUPS[2] + Vector2(0, 8)))})
		e.params["stage"] = g[2]
		if int(g[3]) > 0:
			e.params["min_players"] = g[3]
		h.objects.append(e)
	var k := 0
	for p in HUMPS:
		_put(h, "rock", at(p), (k * 67) % 360, {"radius": 0.55, "cover": 0.6})
		k += 1
	for p in STONES:
		_put(h, "rock", at(p), (k * 41) % 360, {"radius": 0.3, "height": 1.15, "cover": 0.35})
		k += 1
	for p in RUBBLE:
		# Three stones along the line: one cover strip for the heap.
		var along := Vector2(0, 1) if p.x == 33 else Vector2(1, 0)
		_put(h, "rock", at(p), (k * 53) % 360, {"radius": 0.48, "cover": 0.75})
		_put(h, "rock", at(p + along * 0.7 + along.orthogonal() * 0.15), (k * 31) % 360, {"radius": 0.34})
		_put(h, "rock", at(p - along * 0.65 - along.orthogonal() * 0.1), (k * 17) % 360, {"radius": 0.3})
		k += 1
	for p in RINGS:
		_put(h, "gather_ring", at(p), 0, {})
	_put(h, "mead_horn", at(Vector2(31.6, 25.0)), 0, {"stage": 2})
	# The victory lane, the gate in the doorway and the jetty cup.
	h.add_tile("straight", 27 - o.x, 0, 9 - o.y, 90)
	h.add_tile("curve", LANE_X - o.x, 0, 9 - o.y, 270)
	for z in LANE:
		var e: Array = LANE[z]
		h.add_tile(String(e[0]), LANE_X - o.x, int(e[1]), z - o.y, 180 if e[0] == "dead_end" else 0)
	_put(h, "gate", at(Vector2(53.0, 18.0)), 90, {"width": 1.9, "height": 1.5, "lift": 1.6, "hold": "boss"})
	var cup4 := at(JETTY_CUP)
	cup4.y = -4 * TileCatalog.STEP
	_put(h, "cup", cup4, 0, {"stage": BossFight.LANE})
	var bp := Vector3(BEACON.x - ORIGIN.x, BEACON.y - ORIGIN.y, BEACON.z - ORIGIN.z)
	_put(h, "beacon", bp, 0, {"pole": false, "height": 2.85, "base": bp.y})
	_put(h, "brazier", at(Vector2(35.4, 16.6)), 0, {"stage": 3})
	for p in [Vector2(39.6, 15.6), Vector2(46.4, 15.6), Vector2(20.0, 40.0), Vector2(52.0, 40.0), Vector2(20.0, 16.0)]:
		_put(h, "torch", at(p), 0, {})
	h.refresh()
	return h


## An object at hole point `p` (cell plus offset), turned `r`.
static func _put(h: HoleData, type: String, p: Vector3, r: int, params: Dictionary) -> void:
	var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))
	var pr := params.duplicate()
	var local := TileCatalog.unrotate_point(Vector2(p.x - cell.x * TileCatalog.CELL, p.z - cell.y * TileCatalog.CELL), r)
	pr["offset"] = [snappedf(local.x, 0.001), snappedf(local.y, 0.001)]
	h.add_object(type, cell.x, roundi(p.y / TileCatalog.STEP), cell.y, r, pr)


func _run() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var h := make()
	print("plan warnings: ", BossFight.plan_from_hole(h).warnings)
	var rep := HoleValidator.check(h, false)
	print("valid ", rep.ok, " ", rep.errors)
	var err := h.save_json(ProjectSettings.globalize_path(PATH))
	print("saved ", PATH, " ", error_string(err))
	if out != "":
		await _shots(out)
	quit(0)


var cam: Camera3D


## Hole 18 on the course, as a run plays it: the tee, from above, each phase.
func _shots(out: String) -> void:
	var def := ChapterDef.load_file("res://chapters/chapter_1.json")
	var holes := def.load_holes()
	var world := Node3D.new()
	root.add_child(world)
	var placed: Array = []
	for k in holes.size():
		var e: Dictionary = def.arrangement.entries[k]
		placed.append(ChapterLayout.placed(holes[k], e.offset, int(e.rot)))
	var holder := Node3D.new()
	world.add_child(holder)
	var built := HoleBuilder.build(placed[8], holder, HoleTheme.get_theme(def.theme))
	var ref := HoleData.new()
	ref.enclosure = "open_sky"
	HoleTheme.get_theme(def.theme).build_environment(world, ref)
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
	await _wait(1.0)
	var t := Vector3(TEE.x, 3, TEE.y)
	await _shot(out + "tee.png", t + Vector3(-3.0, 1.7, 2.2), Vector3(40, 3.5, 24), 70)
	await _shot(out + "phase1.png", Vector3(27, 6.0, 41), Vector3(39, 3, 34), 62)
	await _shot(out + "phase2.png", Vector3(36, 7.0, 34), Vector3(25, 3, 24), 64)
	await _shot(out + "phase3.png", Vector3(43, 5.0, 33), Vector3(43, 4.0, 18), 60)
	await _shot(out + "throne.png", Vector3(43, 3.8, 25), Vector3(43, 4.6, 16), 62)
	await _shot(out + "side.png", Vector3(8, 12, 50), Vector3(38, 2, 26), 60)
	await _shot(out + "lane.png", Vector3(54.5, 4.6, 16.5), Vector3(56, 1.5, 40), 64)
	await _shot(out + "lane_side.png", Vector3(66, 9, 30), Vector3(55, 1.5, 44), 62)
	await _shot(out + "jetty.png", Vector3(59, 3.2, 52), Vector3(55, 2.0, 64), 64)
	# He falls: the gate opens; the last cup is sunk: the beacon catches.
	var king: MoundKing = built.boss
	king.show_state(MoundKing.IDLE, true, 3)
	king.topple()
	for g in built.held_gates:
		(g as MovingPart).release()
	await _wait(MovingPart.OPEN_TIME + 0.5)
	await _shot(out + "gate_open.png", Vector3(49, 3.9, 21), Vector3(56, 3.2, 17.5), 62)
	for bc in built.beacons:
		(bc as Beacon).light()
	await _wait(Beacon.CATCH_TIME + 0.4)
	await _shot(out + "beacon_lit.png", Vector3(59, 3.2, 52), Vector3(54, 2.6, 64), 64)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 62
	await _shot(out + "top.png", Vector3(40, 80, 38), Vector3(40, 0, 38.01), 60)


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _shot(path: String, from: Vector3, at_p: Vector3, fov: float) -> void:
	cam.global_position = from
	cam.look_at(at_p, Vector3.UP if absf((at_p - from).normalized().y) < 0.99 else Vector3.FORWARD)
	cam.fov = fov
	for k in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path, " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
