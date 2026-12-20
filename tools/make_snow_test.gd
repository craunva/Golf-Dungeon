extends SceneTree
## Writes holes/snow_test.json ("Snow Test Green"): a plain green for trying
## fresh snow (SnowField), the gimmick of the bonus chapter "The Longest
## Night". Straight at the cup lies a band of snow; a bare lane runs down the
## left; the right of the band covers a mound; a strip of snow behind the cup
## catches a putt that runs past.
## With --out=<prefix> (needs a window, not --headless) it plays three putts
## and saves pictures: the fresh snow, the first track, and a second putt
## along it.
##   godot --path . -s res://tools/make_snow_test.gd
##   godot --path . -s res://tools/make_snow_test.gd -- --out=<prefix>
## Running it again overwrites hand edits to the hole.

const PATH := "res://holes/snow_test.json"
const CUP := Vector3(0, 0, -9.5)
## Hole metres (x, z, width, depth).
const SNOW := [
	Rect2(-1.0, -6.5, 4.0, 3.5),    # the band: centre and right, with the mound in it
	Rect2(-1.5, -11.0, 3.0, 1.0),   # behind the cup
]


func _initialize() -> void:
	_run.call_deferred()


static func make() -> HoleData:
	var h := HoleData.new()
	h.id = "snow-test"
	h.hole_name = "Snow Test Green"
	h.author = "Casey"
	h.par = 2
	h.enclosure = "open_sky"
	h.add_tile("tee", 0, 0, 0)
	for z in range(-1, -6, -1):
		for x in range(-1, 2):
			h.add_tile("room_mound" if x == 1 and z == -2 else "plaza", x, 0, z)
	var cell := Vector2i(roundi(CUP.x / TileCatalog.CELL), roundi(CUP.z / TileCatalog.CELL))
	h.add_object("cup", cell.x, 0, cell.y, 0, {"offset": [CUP.x - cell.x * TileCatalog.CELL, CUP.z - cell.y * TileCatalog.CELL]})
	for r in SNOW:
		h.add_snow_rect(r)
	h.refresh()
	return h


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


func _shots(h: HoleData, out: String) -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	var cam := Camera3D.new()
	cam.fov = 55
	main.add_child(cam)
	cam.make_current()
	var ball: GolfBall = main.ball
	cam.look_at_from_position(Vector3(0, 12.5, -5.3), Vector3(0, 0, -5.4), Vector3.FORWARD)
	await _shot(out + "fresh_top.png")
	cam.look_at_from_position(Vector3(-0.6, 1.6, 0.9), Vector3(0.3, 0, -6.0), Vector3.UP)
	await _shot(out + "fresh_tee.png")
	# 1: straight at the cup through the fresh band.
	ball.putt(Vector3.FORWARD, 4.5)
	await _rest(ball)
	print("putt 1 (4.5 m/s, fresh snow) rolled %.2f m" % -ball.global_position.z)
	await _shot(out + "track_tee.png")
	cam.look_at_from_position(ball.global_position + Vector3(0.5, 0.45, 0.9), ball.global_position + Vector3(0, 0, -0.4), Vector3.UP)
	await _shot(out + "track_close.png")
	# 2: the same putt again, now along the track.
	ball.place(h.tee)
	await _wait(0.3)
	ball.putt(Vector3.FORWARD, 4.5)
	await _rest(ball)
	print("putt 2 (4.5 m/s, along the track) rolled %.2f m" % -ball.global_position.z)
	# 3: across the snowy mound.
	ball.place(h.tee)
	await _wait(0.3)
	ball.putt(Vector3(0.36, 0, -1).normalized(), 5.0)
	await _rest(ball)
	cam.look_at_from_position(Vector3(0, 12.5, -5.3), Vector3(0, 0, -5.4), Vector3.FORWARD)
	await _shot(out + "tracks_top.png")
	cam.look_at_from_position(Vector3(3.6, 1.7, -0.6), Vector3(0.6, 0, -5.6), Vector3.UP)
	await _shot(out + "tracks_side.png")


func _rest(ball: GolfBall) -> void:
	var t := 0.0
	await _wait(0.2)
	while not ball.at_rest and t < 20.0:
		await physics_frame
		t += 1.0 / 90.0
	await _wait(0.2)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _shot(path: String) -> void:
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	print("saved %s (%s)" % [path, error_string(err)])
