extends SceneTree
## Writes holes/yule_test.json ("Yule Lads Test Green"): a plain green for
## trying the pieces of the bonus chapter "The Longest Night" (step 2,
## 2026-12-20). From the tee: a lantern on the left, a nutcracker facing the
## tee on the line, a snowman on the right, three presents (a Yule Lad hides
## in one) on the left, then a wall across the green whose only way through
## is the Door-Slammer's door, a second lantern, and the cup.
## With --out=<prefix> (needs a window, not --headless) it plays a few putts
## and saves pictures of each piece.
##   godot --path . -s res://tools/make_yule_test.gd
##   godot --path . -s res://tools/make_yule_test.gd -- --out=<prefix>
## Running it again overwrites hand edits to the hole.

const PATH := "res://holes/yule_test.json"
const CUP := Vector3(0, 0, -13.5)
const LANTERN := Vector3(-1.4, 0, -2.6)
const LANTERN_2 := Vector3(1.3, 0, -12.3)
const NUTCRACKER := Vector3(0, 0, -4.5)
const SNOWMAN := Vector3(2.1, 0, -5.0)
const PRESENTS := [Vector3(-1.9, 0, -7.0), Vector3(-1.1, 0, -7.9)]
const LAD_PRESENT := Vector3(-2.3, 0, -8.4)
const DOOR := Vector3(0, 0, -10.5)
const WALL_HEIGHT := 0.3


func _initialize() -> void:
	_run.call_deferred()


static func make() -> HoleData:
	var h := HoleData.new()
	h.id = "yule-test"
	h.hole_name = "Yule Lads Test Green"
	h.author = "Casey"
	h.par = 4
	h.enclosure = "open_sky"
	h.add_tile("tee", 0, 0, 0)
	for z in range(-1, -8, -1):
		for x in range(-1, 2):
			h.add_tile("plaza", x, 0, z)
	_put(h, "cup", CUP)
	_put(h, "lantern", LANTERN, 180)   # post on the left, off the line
	_put(h, "lantern", LANTERN_2)
	_put(h, "nutcracker", NUTCRACKER)
	_put(h, "snowman", SNOWMAN)
	for p in PRESENTS:
		_put(h, "present", p)
	_put(h, "present_lad", LAD_PRESENT)
	# The wall across the green, with the door in the middle. The leaf and
	# the Lad are on the tee side.
	var frame := Door.WIDTH / 2 + Door.JAMB
	var wall := 3.0 - frame
	for side in [-1.0, 1.0]:
		_put(h, "block", DOOR + Vector3(side * (frame + wall / 2), 0, 0), 0, {"size": [wall, WALL_HEIGHT, 0.2]})
	_put(h, "door_slammer", DOOR)
	h.refresh()
	return h


## Adds an object at a point of the hole (metres).
static func _put(h: HoleData, type: String, at: Vector3, r := 0, params := {}) -> void:
	var cell := Vector2i(roundi(at.x / TileCatalog.CELL), roundi(at.z / TileCatalog.CELL))
	var local := TileCatalog.unrotate_point(Vector2(at.x, at.z) - Vector2(cell) * TileCatalog.CELL, r)
	var p := params.duplicate()
	p["offset"] = [snappedf(local.x, 0.001), snappedf(local.y, 0.001)]
	h.add_object(type, cell.x, 0, cell.y, r, p)


func _run() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var h := make()
	var err := h.save_json(ProjectSettings.globalize_path(PATH))
	print("saved ", PATH, " err ", err)
	if out != "":
		await _shots(HoleData.load_json(PATH), out)
	quit(0)


var _main: Node
var _cam: Camera3D


func _shots(h: HoleData, out: String) -> void:
	_main = load("res://main.tscn").instantiate()
	_main.hole_data = h
	root.add_child(_main)
	current_scene = _main
	await _wait(1.2)
	_cam = Camera3D.new()
	_cam.fov = 55
	_main.add_child(_cam)
	_cam.make_current()
	var cp: CombatPlay = _main.combat
	_look(Vector3(0, 17.0, -6.8), Vector3(0, 0, -6.9), Vector3.FORWARD)
	await _shot(out + "top.png")
	_look(Vector3(-0.5, 1.7, 1.6), Vector3(0.2, 0, -6.0))
	await _shot(out + "tee.png")
	_look(NUTCRACKER + Vector3(0.9, 0.7, 1.6), NUTCRACKER + Vector3(0, 0.25, 0))
	await _shot(out + "nutcracker_front.png")
	_look(NUTCRACKER + Vector3(-0.7, 0.6, -1.3), NUTCRACKER + Vector3(0, 0.25, 0))
	await _shot(out + "nutcracker_back.png")
	_look(SNOWMAN + Vector3(-0.9, 0.6, 1.4), SNOWMAN + Vector3(0, 0.22, 0))
	await _shot(out + "snowman.png")
	_look(Vector3(-0.2, 0.9, -6.3), Vector3(-1.8, 0.05, -7.9))
	await _shot(out + "presents.png")
	_look(DOOR + Vector3(-1.5, 1.0, 2.2), DOOR + Vector3(-0.1, 0.35, 0))
	await _shot(out + "door_open.png")
	_look(LANTERN + Vector3(1.2, 0.9, 1.6), LANTERN + Vector3(-0.5, 0.45, 0))
	await _shot(out + "lantern_dark.png")
	# 1: a short putt stays in the snowman's circle: a heart, and snow.
	_main.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(0.3))
	await _wait(0.9)
	_look(Vector3(-1.6, 1.5, 1.8), Vector3(0.9, 0.2, -2.6))
	await _wait(CombatReferee.enemy_phase_time * 0.45 + 0.35)
	await _shot(out + "snowball_flying.png")
	await _next(cp)
	_look(Vector3(-0.9, 1.1, 1.6), Vector3(0.1, 0, -0.6))
	await _shot(out + "snowball_landed.png")
	# 2: past the lantern, out of the snow: it lights, and its ring heals.
	await _putt(cp, Vector3(-1.4, 0.03, -1.2), Vector3.FORWARD, BallPhysics.speed_for_distance(1.5))
	_look(LANTERN + Vector3(1.3, 0.9, 1.7), LANTERN + Vector3(-0.4, 0.4, 0))
	await _shot(out + "lantern_lit.png")
	# 3: into the nutcracker's front (he stands), then his back.
	await _putt(cp, NUTCRACKER + Vector3(0, 0.03, 1.5), Vector3.FORWARD, 3.0)
	await _putt(cp, NUTCRACKER + Vector3(0, 0.03, -1.2), Vector3.BACK, 3.0)
	# 4: a wrong present, then the Lad's.
	await _putt(cp, PRESENTS[1] + Vector3(0, 0.03, 1.2), Vector3.FORWARD, 2.5)
	_look(Vector3(-0.2, 0.9, -6.3), Vector3(-1.8, 0.05, -7.9))
	await _shot(out + "present_wrong.png")
	await _wait_can_putt()
	_main.ball.place(LAD_PRESENT + Vector3(0, 0.03, 1.2))
	await _wait(0.2)
	_main.take_putt(Vector3.FORWARD, 2.5)
	await _wait(0.75)
	await _shot(out + "present_lad.png")
	await _next(cp)
	# 5: up to the door on the hinge's side: the leaf swats the ball aside.
	# Three pictures through the swing, then the shut door.
	await _wait_can_putt()
	_main.ball.place(DOOR + Vector3(-0.2, 0.03, 2.6))
	await _wait(0.2)
	_look(DOOR + Vector3(0.9, 1.5, 1.9), DOOR + Vector3(0.1, 0.1, 0.3))
	_main.take_putt(Vector3.FORWARD, 2.5)
	var door: Door = cp.doors.values()[0]
	var t := 0.0
	while door.state == Door.State.OPEN and t < 4.0:
		await physics_frame
		t += 1.0 / 90.0
	for i in 3:
		await _wait(Door.SLAM_TIME / 4.0)
		await _shot(out + "door_swat_%d.png" % (i + 1))
	await _wait(Door.SLAM_TIME / 4.0 + 0.05)
	await _shot(out + "door_slam.png")
	await _next(cp)
	print("after the slam the ball is at ", _main.ball.global_position)
	_look(Vector3(0, 17.0, -6.8), Vector3(0, 0, -6.9), Vector3.FORWARD)
	await _shot(out + "top_after.png")


func _look(from: Vector3, at: Vector3, up := Vector3.UP) -> void:
	_cam.look_at_from_position(from, at, up)


func _wait_can_putt() -> void:
	var t := 0.0
	while not _main.can_putt() and t < 12.0:
		await physics_frame
		t += 1.0 / 90.0


## Wait for the round after this one to be ready.
func _next(cp: CombatPlay) -> void:
	var t := 0.0
	await _wait(0.3)
	while not (cp.rules.is_finished() or (_main.can_putt() and cp.rules.phase == CombatRules.PHASE_PLAYER)) and t < 25.0:
		await physics_frame
		t += 1.0 / 90.0
	await _wait(0.3)


func _putt(cp: CombatPlay, from: Vector3, dir: Vector3, speed: float) -> void:
	await _wait_can_putt()
	_main.ball.place(from)
	await _wait(0.2)
	_main.take_putt(dir.normalized(), speed)
	await _next(cp)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _shot(path: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	print("saved %s (%s)" % [path, error_string(err)])
