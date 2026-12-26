extends SceneTree
## The sheets, helmets and clubs as the game shows them (needs a window):
##   godot --path . -s res://tools/cosmetic_shots.gd -- --desktop --out=<path prefix> [--hole=res://holes/x.json] [--only=ghosts,heads,clubs,panels]
## Saves: every sheet on every body, each helmet close from the front, side and
## back, each club in your own hands and close by the ball, the cosmetics tabs.

const DP := preload("res://scripts/desktop_player.gd")
var out := "user://cosmetics"
var only: PackedStringArray = []


func _initialize() -> void:
	_run.call_deferred()


func _wants(what: String) -> bool:
	return only.is_empty() or what in only


func _run() -> void:
	var hole := "res://holes/crypt_sampler.json"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--hole="):
			hole = a.trim_prefix("--hole=")
		elif a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	GhostLook.settings_path = "user://cosmetic_shots.cfg"
	DP.settings_path = GhostLook.settings_path
	GhostLook.reload()
	root.size = Vector2i(1600, 900)
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = hole
	root.add_child(main)
	await _frames(40)
	var tee: Vector3 = main.ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
	var ahead: Vector3 = main.player.aim_direction()
	var right := ahead.cross(Vector3.UP).normalized()
	if _wants("clubs"):
		for id in PutterModel.STYLES:
			GhostLook.pick("club", id)
			await _frames(10)
			await _save("club_%s_hands" % id)
	var cam := Camera3D.new()
	main.add_child(cam)
	cam.current = true
	if _wants("clubs"):
		cam.fov = 28
		for id in PutterModel.STYLES:
			GhostLook.pick("club", id)
			cam.look_at_from_position(tee + ahead * 0.55 + right * 0.45 + Vector3(0, 0.40, 0), tee - ahead * 0.02 + Vector3(0, 0.05, 0))
			await _frames(6)
			await _save("club_%s_close" % id)
	main.player.set_process(false)
	main.player.club_node().visible = false
	main.own_ghost.visible = false
	var face := atan2(ahead.x, ahead.z)
	var ghosts: Array[GhostAvatar] = []
	for i in 4:
		var g := GhostAvatar.make({}, GhostBall.COLORS[i])
		main.add_child(g)
		ghosts.append(g)
	await _frames(2)   # a ghost redressed in the frame it was made logs a null material
	var hats: Array = GhostLook.choices("hat")
	if _wants("ghosts"):
		cam.fov = 45
		for cloth in GhostLook.CLOTHS:
			for i in 4:
				ghosts[i].set_look({"body": GhostLook.BODIES[i], "cloth": cloth, "hat": hats[(i + 1) % 4]})
				ghosts[i].set_target(tee + ahead * 1.6 + right * (i - 1.5) * 0.95, face + (i - 1.5) * 0.15, true)
			cam.look_at_from_position(tee - ahead * 1.6 + Vector3(0, 1.25, 0), tee + ahead * 1.6 + Vector3(0, 0.62, 0))
			await _frames(8)
			await _save("sheet_%s" % cloth)
	if _wants("heads"):
		cam.fov = 26
		for id in hats:
			if id == "none":
				continue
			for i in 4:
				ghosts[i].set_look({"body": GhostLook.BODIES[(i + 2) % 4], "cloth": GhostLook.CLOTHS.keys()[i], "hat": id})
				var top := ghosts[i].body.mesh.get_aabb().end.y
				# heads level with each other
				ghosts[i].set_target(tee + ahead * 1.2 + right * (i - 1.5) * 0.62 + Vector3(0, 1.3 - top, 0), face + [0.0, 0.8, 1.6, 3.3][i], true)
			cam.look_at_from_position(tee - ahead * 2.6 + Vector3(0, 1.55, 0), tee + ahead * 1.2 + Vector3(0, 1.16, 0))
			await _frames(8)
			await _save("helm_%s" % id)
	main.queue_free()
	await _frames(4)
	if _wants("panels"):
		root.size = Vector2i(1280, 720)
		var hub: Node = load("res://hub.tscn").instantiate()
		root.add_child(hub)
		await _frames(40)
		GhostLook.set_current({"body": "wanderer", "cloth": "sail", "hat": "horned", "club": "axe"})
		for tab in hub.Cosmetics.TABS:
			hub.open_cosmetics(tab)
			await _frames(20)
			await _save("panel_%s" % tab)
		hub.close_panel()
		hub.player.show_options(true)
		await _frames(6)
		await _save("panel_options")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GhostLook.settings_path))
	quit()


func _save(what: String) -> void:
	print("shot ", what)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s_%s.png" % [out, what])


func _frames(n: int) -> void:
	for i in n:
		await process_frame
