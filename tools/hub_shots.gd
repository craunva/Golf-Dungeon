extends SceneTree
## Pictures of the hub mead hall grey-box (hub.tscn), for checking scale and
## sight lines by eye, with the walk and sight report and the draw calls of
## each restoration step:
##   godot --path . -s res://tools/hub_shots.gd -- --out=<path prefix> [--restore=N]
## Needs a window (not --headless). Shots: the desktop view on loading in, the
## same spot at VR eye height, the look left, right and back from the spawn,
## each station from its mark, a plan from above, the hall from the far end,
## and the spawn view at every restoration step.

const DP := preload("res://scripts/desktop_player.gd")

var out := "user://hub_"
var hub: Node
var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--restore="):
			level = int(a.trim_prefix("--restore="))
	DP.settings_path = "user://hub_shots_settings.cfg"
	root.size = Vector2i(1280, 720)
	for i in 5:
		await process_frame
	hub = load("res://hub.tscn").instantiate()
	root.add_child(hub)
	current_scene = hub
	await create_timer(1.5).timeout
	hub.set_restore(level)
	await _shot("spawn_desktop")

	var sp: Vector3 = hub.spawn_point
	var fwd: Vector3 = hub.spawn_dir
	var right := fwd.cross(Vector3.UP)
	var eye := sp + Vector3(0, hub.EYE_VR, 0)
	cam = Camera3D.new()
	cam.fov = 90   # about a Quest's view
	hub.add_child(cam)
	cam.make_current()
	await _view("spawn_vr", eye, eye + fwd * 6.0 - Vector3(0, 0.6, 0))
	await _view("spawn_left", eye, eye + (fwd - right).normalized() * 6.0 - Vector3(0, 0.8, 0))
	await _view("spawn_right", eye, eye + (fwd + right).normalized() * 6.0 - Vector3(0, 0.8, 0))
	await _view("spawn_back", eye - fwd * 0.2, eye - fwd * 6.0 - Vector3(0, 0.3, 0))
	cam.fov = 75
	for s in hub.stations:
		var from: Vector3 = s.stand_point() + Vector3(0, hub.EYE_VR, 0)
		var to: Vector3 = (s as Node3D).global_position + Vector3(0, 1.2, 0)
		if String(s.id) == "green":
			to = hub.hole.cup + Vector3(0, 0.3, 0)
		await _view("at_" + String(s.id), from, to)
	var c: Vector3 = hub.hall.global_position
	var size: Vector2 = hub.hall.get_meta("size")
	await _view("far_end", c + Vector3(1.2, 1.6, -size.y / 2.0 + 2.6), c + Vector3(0, 1.0, size.y / 2.0))
	await _view("from_green", hub.hole.cup + Vector3(0.6, 1.6, -0.8), c + Vector3(-2.0, 1.0, 3.0))
	cam.fov = 50
	cam.global_position = c + Vector3(0, 24, 0.01)
	cam.look_at(c, Vector3.FORWARD)
	await _shot("plan")
	await _view("high", c + Vector3(-9.5, 10, size.y / 2.0 + 5.0), c + Vector3(0.5, 0, -1.0))

	cam.fov = 90
	var draws := []
	for l in hub.MAX_RESTORE + 1:
		hub.set_restore(l)
		await _view("restore_%d" % l, eye, eye + fwd * 6.0 - Vector3(0, 0.2, 0))
		draws.append(int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
		await _view("restore_%d_far" % l, c + Vector3(-1.2, 1.6, size.y / 2.0 - 5.0), c + Vector3(0.5, 1.6, -size.y / 2.0))
	print("draw calls from the spawn per restoration step: ", draws)
	print(hub.report_text())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
	quit(0)


func _view(name: String, from: Vector3, to: Vector3) -> void:
	cam.global_position = from
	cam.look_at(to)
	await _shot(name)


func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	var path := out + name + ".png"
	root.get_viewport().get_texture().get_image().save_png(path)
	print("wrote ", path)
