extends SceneTree
## Writes hole 18 of Chapter 1, "Gates of Golfhalla": the Mound-King boss
## fight, laid out after Casey's sketch (2026-12-18): a wide shallow field
## (30 x 18 m) in three zones beside the shore, the throne at its seaward
## edge with a short pier behind it. Turned so the pier points at the sea:
## standing on the tee looking at the throne, zone 1 is on your right (west,
## a step down a gentle slope), zone 2 on your left (east, through two gaps
## in a crumbled wall), zone 3 in front at the throne. After he falls the
## gate behind the throne opens onto the pier and its cup; sinking it lights
## the beacon at the jetty's end. The course's BossChamber marker levels the
## field and stands the barrow's back wall behind the throne, with the door.
## make_chapter1.gd calls make() for hole 18.
##   godot --headless --path . -s res://tools/make_golfhalla.gd     writes the hole
##   godot --path . -s res://tools/make_golfhalla.gd -- --out=<prefix>
##       (window) also plays it on the course and saves pictures
## Running it again overwrites hand edits to the hole.

const PATH := "res://holes/dungeon/c1_18_golfhalla.json"

## Designed in course metres (the chamber marker's yaw is 0, so the hole is
## not turned): hole point = course point - ORIGIN, the chapter's arrangement
## offset (10, 6, 20) that ChapterArrangement.fit_to_course gives for this
## hole on the marker at (36, 3, 32).
const ORIGIN := Vector3(20, 3, 40)

## The field in course cells (2 m): [x from, x to, z from, z to, step].
## Zone 1 (west, one step down), zone 3 (middle, the tee and throne), zone 2
## (east, plus the column of the old wall, x 21, open but for its rubble).
const ZONES := [
	[11, 14, 13, 20, -1],   # zone 1
	[17, 20, 14, 20, 0],    # zone 3 (with the ramps' landings at x 16)
	[21, 21, 12, 14, 0],    # the crumbled wall's column: the gap nearer the tee,
	[21, 21, 17, 18, 0],    # the gap nearer the throne (z 15-16: the old wall, out of play)
	[22, 25, 12, 19, 0],    # zone 2
]
## The gentle slope down into zone 1 (Casey: 4 m long, reaching toward the
## tee): a gentle ramp per row over x 15-16, the sides between them opened.
const SLOPE_X := 15
const SLOPE_Z := [14, 20]
## The pier: behind the throne, out over the shore (course cell x 18).
const PIER := [[18, 21, "straight"], [18, 22, "straight"], [18, 23, "dead_end"]]

const THRONE := Vector2(36, 38.2)
const TEE := Vector2(36, 28)
const CUPS := [Vector2(25.6, 33.0), Vector2(47.2, 30.2), Vector2(36.0, 34.8)]
const STEPS := [Vector2(27.4, 33.4), Vector2(45.6, 30.6), Vector2(38.8, 37.0)]
const JETTY_CUP := Vector2(36, 46)
# {kind, course point, stage, min_players}.
const GUARDS := [
	[CombatRules.SHIELD, Vector2(27.2, 30.4), 1, 0],
	[CombatRules.SHIELD, Vector2(27.4, 37.0), 1, 0],
	[CombatRules.SHIELD, Vector2(23.4, 29.4), 1, 2],
	# Above the slope, by the tee (Casey 2026-12-21): turned 45 degrees so a
	# putt at him from the tee glances off down the slope into zone 1.
	[CombatRules.SHIELD, Vector2(35.0, 32.0), 1, 0, 225],
	[CombatRules.CASTER, Vector2(44.6, 26.6), 2, 0],
	[CombatRules.CASTER, Vector2(48.8, 35.4), 2, 0],
	[CombatRules.CASTER, Vector2(49.4, 25.4), 2, 2],
	[CombatRules.RUNE_STONE, Vector2(34.0, 35.4), 3, 0],
	[CombatRules.RUNE_STONE, Vector2(39.6, 35.0), 3, 0],
	[CombatRules.RUNE_STONE, Vector2(36.0, 31.4), 3, 0],
]
# Zone 2's grave field: humps and standing stones (cover from the
# grave-wind, posts to bank off).
const HUMPS := [Vector2(45.0, 33.6), Vector2(49.4, 30.6), Vector2(46.6, 24.4), Vector2(50.2, 37.6)]
const STONES := [Vector2(44.6, 29.0), Vector2(48.2, 27.6), Vector2(47.4, 36.6)]
# The old wall between zones 3 and 2 stands in course cells (21, 15-16),
# left out of the field so rails go round it; the course draws its stones
# (BossChamber `ruins`). A gap either side of it.
const RINGS := [Vector2(35.0, 30.2), Vector2(39.8, 31.2), Vector2(36.6, 29.4)]
## The jetty model's beacon basket (course_jetty, jetty marker at (36, 2.75,
## 52) turned 180): the fire goes in it.
const BEACON := Vector3(32.6, 2.75, 59.5)


func _initialize() -> void:
	_run.call_deferred()


## Course point (x, z) at floor 0 -> hole point.
static func at(p: Vector2, step := 0) -> Vector3:
	return Vector3(p.x - ORIGIN.x, step * TileCatalog.STEP, p.y - ORIGIN.z)


## Heading (degrees) for something at `p` facing towards `to`.
static func face(p: Vector2, to: Vector2) -> int:
	var d := to - p
	return posmod(roundi(rad_to_deg(atan2(d.x, d.y)) / 15.0) * 15, 360)


## The floor step of the field at a course point (zone 1 is one down).
static func step_at(p: Vector2) -> int:
	return -1 if p.x < 29.0 else 0


static func make() -> HoleData:
	var h := HoleData.new()
	h.id = "c1-18-golfhalla"
	h.hole_name = "Gates of Golfhalla"
	h.author = "Claude for Casey"
	h.par = 0
	h.clear = "boss"
	h.scenery = "barrow"
	h.enclosure = "open_sky"   # the field is out of doors, under the course's dusk
	var o := Vector2i(roundi(ORIGIN.x / TileCatalog.CELL), roundi(ORIGIN.z / TileCatalog.CELL))
	for zn in ZONES:
		for x in range(zn[0], zn[1] + 1):
			for z in range(zn[2], zn[3] + 1):
				h.add_tile("plaza", x - o.x, zn[4], z - o.y)
	# The slope: ramps turned so they climb east (r 270: north edge east).
	for z in range(SLOPE_Z[0], SLOPE_Z[1] + 1):
		h.add_tile("ramp_gentle", SLOPE_X - o.x, -1, z - o.y, 270)
		for x in [SLOPE_X, SLOPE_X + 1]:
			if z > SLOPE_Z[0]:
				h.add_open_edge(x - o.x, -1, z - o.y, "n")
			if z < SLOPE_Z[1]:
				h.add_open_edge(x - o.x, -1, z - o.y, "s")
	for pc in PIER:
		h.add_tile(String(pc[2]), int(pc[0]) - o.x, 0, int(pc[1]) - o.y, 180 if pc[2] == "dead_end" else 0)
	_put(h, "tee_spot", at(TEE), posmod(face(TEE, CUPS[0]) + 180, 360), {})   # a tee looks along its north
	_put(h, "boss", at(THRONE), 180, {"arena": 24.0})   # facing the field (north)
	for i in 3:
		_put(h, "cup", at(CUPS[i], step_at(CUPS[i])), 0, {"stage": i + 1})
		_put(h, "rune_step", at(STEPS[i], step_at(STEPS[i])), 0, {"stage": i + 1})
	_put(h, "cup", at(JETTY_CUP), 0, {"stage": BossFight.LANE})
	for g in GUARDS:
		var st := int(g[2])
		var look: Vector2 = TEE if st == 1 else (STEPS[0] if st == 2 else STEPS[1])
		var r: int = g[4] if g.size() > 4 else face(g[1], look)
		var e := CombatRules.enemy_object({"kind": g[0], "pos": at(g[1], step_at(g[1])), "r": r})
		e.params["stage"] = st
		if int(g[3]) > 0:
			e.params["min_players"] = g[3]
		h.objects.append(e)
	var k := 0
	for p in HUMPS:
		_put(h, "rock", at(p), (k * 67) % 360, {"radius": 0.65, "cover": 0.7})
		k += 1
	for p in STONES:
		_put(h, "rock", at(p), (k * 41) % 360, {"radius": 0.38, "height": 1.25, "cover": 0.45})
		k += 1
	for p in RINGS:
		_put(h, "gather_ring", at(p), 0, {})
	_put(h, "mead_horn", at(Vector2(49.0, 32.8)), 0, {"stage": 2})
	_put(h, "brazier", at(Vector2(33.8, 39.4)), 0, {"stage": 3})
	# The gate between the throne and the pier.
	_put(h, "gate", at(Vector2(36.0, 41.0)), 0, {"width": 1.9, "height": 1.5, "lift": 1.6, "hold": "boss"})
	var bp := Vector3(BEACON.x - ORIGIN.x, BEACON.y - ORIGIN.y, BEACON.z - ORIGIN.z)
	_put(h, "beacon", bp, 0, {"pole": false, "height": 2.85, "base": bp.y})
	for p in [Vector2(33.6, 40.4), Vector2(38.6, 40.4), Vector2(21.4, 25.4), Vector2(50.6, 23.4), Vector2(50.6, 38.6)]:
		_put(h, "torch", at(p, step_at(p)), 0, {})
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
	await _shot(out + "tee.png", t + Vector3(0, 1.6, -2.6), Vector3(36, 3.6, 37), 70)
	await _shot(out + "tee_right.png", t + Vector3(0.6, 1.6, -1.0), Vector3(25, 2.6, 33), 70)
	await _shot(out + "phase1.png", Vector3(34, 6.0, 26), Vector3(25, 2.5, 34), 62)
	await _shot(out + "phase2.png", Vector3(38, 6.0, 25), Vector3(47, 3, 31), 64)
	await _shot(out + "wall.png", Vector3(37, 3.9, 31), Vector3(44, 3.2, 31), 66)
	await _shot(out + "wall_near.png", Vector3(39.2, 4.4, 27.6), Vector3(42, 3.4, 31), 60)
	await _shot(out + "stone.png", Vector3(42.4, 3.9, 27.2), Vector3(44.6, 3.6, 29), 55)
	await _shot(out + "slope.png", Vector3(36, 3.9, 25.5), Vector3(28, 2.6, 33), 64)
	await _shot(out + "slope_side.png", Vector3(31, 3.3, 22.6), Vector3(31, 2.7, 33), 60)
	await _shot(out + "guards1.png", Vector3(33.5, 5.2, 28), Vector3(25.5, 2.5, 33), 60)
	# Phase 1 as you see it in play: only its guards (no co-op extra) and its flag.
	for c in (built.enemies as Dictionary).values():
		var cp := Vector2((c as Cutout).global_position.x, (c as Cutout).global_position.z)
		var p1 := false
		for g in GUARDS:
			p1 = p1 or (int(g[2]) == 1 and int(g[3]) == 0 and cp.distance_to(g[1]) < 0.3)
		(c as Cutout).set_dormant(not p1)
	for i in (built.flags as Array).size():
		(built.flags[i] as Node3D).visible = i == 0
	await _wait(0.5)
	await _shot(out + "tee_phase1.png", t + Vector3(0.3, 1.6, -2.4), Vector3(31, 3.0, 34), 72)
	await _shot(out + "top_phase1.png", Vector3(30, 14, 22), Vector3(30, 2.5, 33), 60)
	for c in (built.enemies as Dictionary).values():
		(c as Cutout).set_dormant(false)
	for f in built.flags:
		(f as Node3D).visible = true
	await _wait(0.5)
	await _shot(out + "phase3.png", Vector3(36, 4.8, 28), Vector3(36, 4.0, 38), 60)
	await _shot(out + "side.png", Vector3(12, 14, 12), Vector3(36, 2, 34), 60)
	await _shot(out + "jetty.png", Vector3(40, 5.0, 40), Vector3(35, 3.0, 52), 64)
	# He falls: the gate opens; the last cup is sunk: the beacon catches.
	var king: MoundKing = built.boss
	king.show_state(MoundKing.IDLE, true, 3)
	king.topple()
	for g in built.held_gates:
		(g as MovingPart).release()
	await _wait(MovingPart.OPEN_TIME + 0.5)
	await _shot(out + "gate_open.png", Vector3(40.5, 4.2, 37.5), Vector3(36, 3.6, 42.5), 62)
	for bc in built.beacons:
		(bc as Beacon).light()
	await _wait(Beacon.CATCH_TIME + 0.4)
	await _shot(out + "beacon_lit.png", Vector3(39.4, 5.0, 46.5), Vector3(33, 4.5, 59), 64)
	# From above, laid out like Casey's sketch: the pier at the top (south).
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 40
	await _shot(out + "top.png", Vector3(36, 60, 36), Vector3(36, 0, 36), 60, Vector3.BACK)


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _shot(path: String, from: Vector3, at_p: Vector3, fov: float, up := Vector3.ZERO) -> void:
	cam.global_position = from
	if up == Vector3.ZERO:
		up = Vector3.UP if absf((at_p - from).normalized().y) < 0.99 else Vector3.FORWARD
	cam.look_at(at_p, up)
	cam.fov = fov
	for k in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path, " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
