extends SceneTree
## Writes the two test greens for wind lanes (WindField), the gimmick of
## chapter 2 "The Ascent":
##   holes/wind_lab.json   "Wind Lab": five stations along one fairway, each
##                         with plain felt to stop on before and after:
##                         1 a cross breeze (push 0.5) and 2 a cross gale
##                         (1.5) between rails, 3 a tail wind to ride, 4 a
##                         head wind to punch through, 5 a cross wind that
##                         blows towards an open edge, then the cup. 3 to 5
##                         are the usual push (BallPhysics.WIND_ACCEL).
##   holes/wind_deck.json  "Open Deck": a deck with no side rails, a mast in
##                         the middle and a gust from each side.
## With --out=<prefix> (needs a window, not --headless) it plays a few putts
## on each and saves pictures.
##   godot --path . -s res://tools/make_wind_lab.gd
##   godot --path . -s res://tools/make_wind_lab.gd -- --out=<prefix>
## Running it again overwrites hand edits to the holes.

const LAB := "res://holes/wind_lab.json"
const DECK := "res://holes/wind_deck.json"


func _initialize() -> void:
	_run.call_deferred()


## A wind lane as hole metres: its middle, [across, along] size and the
## quarter turn it blows (0 north, 90 west, 180 south, 270 east).
static func add_wind(h: HoleData, mid: Vector2, size: Vector2, r: int, more := {}) -> void:
	var cell := Vector2i(roundi(mid.x / TileCatalog.CELL), roundi(mid.y / TileCatalog.CELL))
	var off := TileCatalog.unrotate_point(mid - Vector2(cell) * TileCatalog.CELL, r)
	var params := {"size": [size.x, size.y], "offset": [off.x, off.y]}
	params.merge(more)
	h.add_object(WindField.TYPE, cell.x, 0, cell.y, r, params)


static func add_cup(h: HoleData, at: Vector2) -> void:
	var cell := Vector2i(roundi(at.x / TileCatalog.CELL), roundi(at.y / TileCatalog.CELL))
	h.add_object("cup", cell.x, 0, cell.y, 0, {"offset": [at.x - cell.x * TileCatalog.CELL, at.y - cell.y * TileCatalog.CELL]})


static func make_lab() -> HoleData:
	var h := HoleData.new()
	h.id = "wind-lab"
	h.hole_name = "Wind Lab"
	h.author = "Casey"
	h.par = 5
	h.enclosure = "open_sky"
	h.add_tile("tee", 0, 0, 0)
	for c in [[0, -1], [0, -2], [0, -3], [0, -4], [1, -4], [2, -4], [3, -4], [4, -4],
			[4, -3], [4, -2], [4, -1], [5, -1], [6, -1], [7, -1]]:
		h.add_tile("plaza", c[0], 0, c[1])
	# 1 and 2: cross winds between rails, blowing east: a breeze, then a gale.
	add_wind(h, Vector2(0, -2.5), Vector2(1.5, 2.0), 270, {"strength": 0.5})
	add_wind(h, Vector2(0, -5.5), Vector2(1.5, 2.0), 270, {"strength": 1.5})
	# 3: a tail wind along the east leg; its horn stands outside the north rail.
	add_wind(h, Vector2(4, -8), Vector2(2.0, 4.0), 270, {"horn_x": -1.32})
	# 4: a head wind on the way back south (it blows north).
	add_wind(h, Vector2(8, -5), Vector2(2.0, 3.0), 0, {"horn_x": 1.32})
	# 5: a cross wind blowing south, off the open side of the last leg.
	add_wind(h, Vector2(10.75, -2), Vector2(1.5, 2.0), 180)
	h.add_open_edge(5, 0, -1, "s")
	h.add_open_edge(6, 0, -1, "s")
	add_cup(h, Vector2(14.2, -2))
	h.refresh()
	return h


static func make_deck() -> HoleData:
	var h := HoleData.new()
	h.id = "wind-deck"
	h.hole_name = "Open Deck"
	h.author = "Casey"
	h.par = 3
	h.enclosure = "open_sky"
	h.add_tile("tee", 0, 0, 0)
	for z in range(-1, -6, -1):
		for x in [0, 1]:
			h.add_tile("plaza", x, 0, z)
			if z <= -2 and z >= -4:
				h.add_open_edge(x, 0, z, "w" if x == 0 else "e")
	# The mast, and a gust from each side: the first blows east, the second west.
	h.add_object("pillar", 0, 0, -3, 0, {"offset": [1.0, 0.0], "radius": 0.16, "height": 0.6})
	add_wind(h, Vector2(1, -4.25), Vector2(1.25, 4.0), 270)
	add_wind(h, Vector2(1, -7.75), Vector2(1.25, 4.0), 90)
	add_cup(h, Vector2(1.0, -9.9))
	h.refresh()
	return h


func _run() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	for item in [[make_lab(), LAB], [make_deck(), DECK]]:
		var err := (item[0] as HoleData).save_json(ProjectSettings.globalize_path(item[1]))
		print("saved ", item[1], " err ", err)
	if out != "":
		await _shots(HoleData.load_json(LAB), out + "lab_", [
			[Vector3(0, 0, 0), Vector3(0, 0, -1), 5.0, "cross"],
			[Vector3(0.6, 0, -8), Vector3(1, 0, 0), 1.6, "tail"],
			[Vector3(8, 0, -7.6), Vector3(0, 0, 1), 4.6, "head"],
			[Vector3(8.6, 0, -2.0), Vector3(1, 0, -0.1), 3.8, "edge"]])
		await _shots(HoleData.load_json(DECK), out + "deck_", [
			[Vector3(0, 0, 0), Vector3(0.1, 0, -1), 4.2, "gusts"]])
	quit(0)


## Plays each putt [from, dir, speed, name] and saves a picture of where the
## ball went (its trail), from above and from the putt's own spot.
func _shots(h: HoleData, out: String, putts: Array) -> void:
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
	var lo := Vector3(INF, 0, INF)
	var hi := -lo
	for t in h.tiles:
		var p := HoleData.cell_center(t.x, t.y, t.z)
		lo = lo.min(p)
		hi = hi.max(p)
	var mid := (lo + hi) / 2.0
	var span := maxf(hi.x - lo.x, (hi.z - lo.z) * 1.6) + 4.0
	cam.look_at_from_position(mid + Vector3(0, span * 0.62, span * 0.35), mid, Vector3.UP)
	await _shot(out + "overview.png")
	for putt in putts:
		var from: Vector3 = putt[0]
		var dir: Vector3 = (putt[1] as Vector3).normalized()
		ball.place(from)
		await _wait(0.3)
		cam.look_at_from_position(from - dir * 1.3 + Vector3(0, 1.5, 0), from + dir * 4.0, Vector3.UP)
		await _shot(out + "%s_eye.png" % putt[3])
		ball.putt(dir, float(putt[2]), BallPhysics.MAX_VR_PUTT_SPEED)
		await _rest(ball)
		var at := ball.global_position
		print("%s: %.1f m/s from %s towards %s came to rest at %s" % [putt[3], float(putt[2]), from, dir.snapped(Vector3.ONE * 0.01), at.snapped(Vector3.ONE * 0.01)])
		cam.look_at_from_position((from + at) / 2.0 + Vector3(0, 7.5, 2.5), (from + at) / 2.0, Vector3.UP)
		await _shot(out + "%s_after.png" % putt[3])
	root.remove_child(main)
	main.queue_free()
	await _wait(0.2)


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
