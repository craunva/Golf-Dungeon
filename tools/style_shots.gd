extends SceneTree
## Same-angle pictures of the two art style test rooms (tools/make_style_tests.gd),
## with draw calls and triangles for each view, plus side-by-side pairs
## (A left, B right) for showing Casey.
##   godot --path . -s res://tools/style_shots.gd -- --out=<path prefix> [--size=1280x720]
## With --barrow it shoots chapter 1 holes in the chapter 1 barrow
## (tools/make_barrow.gd) from views for its 22 x 26 m room instead.
## Needs a window (not --headless).

const DP := preload("res://scripts/desktop_player.gd")
const HOLES := [["a", "res://holes/style_test/style_a_palette.json"], ["b", "res://holes/style_test/style_b_painted.json"],
		["c", "res://holes/style_test/style_c_diorama.json"]]
## [name, eye, look-at], room space (origin mid-floor, -z north).
var VIEWS := [
	["tee_eye", Vector3(-5.0, 1.65, 6.2), Vector3(1.0, 0.6, -4.0)],
	["hero_corner", Vector3(2.2, 1.7, -2.4), Vector3(7.0, 1.0, -7.2)],
	["longship", Vector3(-2.6, 1.6, -2.2), Vector3(-3.4, 0.7, -7.6)],
	["store", Vector3(-4.2, 1.7, -3.2), Vector3(-8.2, 0.7, -6.9)],
	["hearth", Vector3(1.4, 1.5, -0.4), Vector3(-1.0, 0.4, -3.0)],
	["to_door", Vector3(5.0, 1.7, -3.5), Vector3(-0.5, 1.1, 8.0)],
	["overview", Vector3(-8.0, 9.5, 10.5), Vector3(0.5, 0.0, -1.0)],
	["model", Vector3(13.0, 3.0, 15.0), Vector3(0.0, -0.8, -0.5)],
]

const BARROW_HOLES := [["h10", "res://holes/dungeon/c1_10_longship.json"], ["h14", "res://holes/dungeon/c1_14_troll_bridge.json"],
		["h18", "res://holes/dungeon/c1_18_golfhalla.json"]]
const BARROW_VIEWS := [
	["south_in", Vector3(-3.0, 1.7, 12.0), Vector3(0.5, 0.6, -2.0)],
	["north_end", Vector3(-2.0, 1.7, -4.5), Vector3(0.0, 0.8, -11.5)],
	["west_store", Vector3(-4.0, 1.7, -3.0), Vector3(-10.0, 0.7, -7.0)],
	["east_brazier", Vector3(4.0, 1.7, -1.5), Vector3(9.0, 0.9, -6.5)],
	["overview", Vector3(-10.0, 10.0, 15.0), Vector3(0.0, 0.0, -1.0)],
]

var out := "user://style_"
var stats := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var size := Vector2i(1280, 720)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--size="):
			var p := a.trim_prefix("--size=").split("x")
			size = Vector2i(int(p[0]), int(p[1]))
	DisplayServer.window_set_size(size)
	DP.settings_path = "user://style_shots_settings.cfg"
	if "--barrow" in OS.get_cmdline_user_args():
		VIEWS = BARROW_VIEWS
		for h in BARROW_HOLES:
			await _shoot(h[0], h[1])
		for k in stats:
			print("%-18s %4d draws %7d triangles" % [k, stats[k][0], stats[k][1]])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
		quit(0)
		return
	for h in HOLES:
		await _shoot(h[0], h[1])
	# Side by side pairs.
	for v in [["putt_view"]] + VIEWS:
		var a := Image.load_from_file(out + "a_" + v[0] + ".png")
		var b := Image.load_from_file(out + "b_" + v[0] + ".png")
		var cc := Image.load_from_file(out + "c_" + v[0] + ".png")
		if a == null or b == null or cc == null:
			continue
		var w := a.get_width()
		var pair := Image.create(w * 3 + 16, a.get_height(), false, a.get_format())
		pair.fill(Color.BLACK)
		pair.blit_rect(a, Rect2i(Vector2i.ZERO, a.get_size()), Vector2i.ZERO)
		pair.blit_rect(b, Rect2i(Vector2i.ZERO, b.get_size()), Vector2i(w + 8, 0))
		pair.blit_rect(cc, Rect2i(Vector2i.ZERO, cc.get_size()), Vector2i(w * 2 + 16, 0))
		pair.save_png(out + "trio_" + v[0] + ".png")
	var lines := ["%-12s %16s %16s %16s" % ["view", "A draws/tris", "B draws/tris", "C draws/tris"]]
	for v in [["putt_view"]] + VIEWS:
		var sa: Array = stats.get("a:" + v[0], [0, 0])
		var sb: Array = stats.get("b:" + v[0], [0, 0])
		var sc: Array = stats.get("c:" + v[0], [0, 0])
		lines.append("%-12s %7d / %6d %7d / %6d %7d / %6d" % [v[0], sa[0], sa[1], sb[0], sb[1], sc[0], sc[1]])
	print("\n".join(lines))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
	quit(0)


func _shoot(style: String, hole: String) -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = hole
	root.add_child(main)
	current_scene = main
	await create_timer(1.5).timeout
	await _shot(style, "putt_view")
	var room: Node3D = main.scenery
	var c: Vector3 = room.global_position if room else Vector3.ZERO
	var cam := Camera3D.new()
	cam.fov = 75
	main.add_child(cam)
	for v in VIEWS:
		cam.global_position = c + (v[1] as Vector3)
		cam.look_at(c + (v[2] as Vector3))
		cam.make_current()
		await _shot(style, v[0])
	main.queue_free()
	await process_frame
	await process_frame


func _shot(style: String, name: String) -> void:
	# No HUD in the comparisons.
	for n in root.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	for n in root.find_children("*", "Label3D", true, false):
		(n as Label3D).visible = false
	for i in 4:
		await process_frame
	var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	stats["%s:%s" % [style, name]] = [draws, prims]
	root.get_viewport().get_texture().get_image().save_png("%s%s_%s.png" % [out, style, name])
