extends SceneTree
## Pictures of every menu and card, for checking the look by eye:
##   godot --path . -s res://tools/ui_shots.gd -- --desktop --out=<path prefix> [--only=hub,menu,lobby,room,lan,game,score,edit,vr,vrlobby]
## Needs a window (not --headless). Uses scratch settings files.

const DP := preload("res://scripts/desktop_player.gd")

var out := "user://ui_"
var only: PackedStringArray = []


func _initialize() -> void:
	_run.call_deferred()


func _wants(what: String) -> bool:
	return only.is_empty() or what in only


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	DP.settings_path = "user://ui_shots_settings.cfg"
	ChapterDef.progress_path = "user://ui_shots_progress.cfg"
	NetSession.settings_path = "user://ui_shots_net.cfg"
	root.size = Vector2i(1280, 720)
	if _wants("hub"):
		var hub: Node = await _scene("res://hub.tscn")
		for id in ["map", "options", "cosmetics"]:
			hub.open_panel(id)
			await _shot("hub_" + id)
		hub.close_panel()
		await _shot("hub_hud")
		await _clear()
	if _wants("menu"):
		load("res://scripts/hole_menu.gd")._skipped_once = true
		await _scene("res://menu.tscn")
		await _shot("menu")
		await _clear()
	if _wants("lobby"):
		await _scene("res://lobby.tscn")
		await _shot("lobby")
		await _clear()
	if _wants("room"):
		# Hosting, in the mead hall, with a pretend guest standing there.
		var net := NetSession.instance(self)
		net.switch_scenes = false
		net.host(40000 + randi() % 4000, "Casey")
		net.players[7] = {"name": "Freya", "look": GhostLook.clean({"body": "drifter", "hat": "horned"})}
		net.join_order.append(7)
		var hall: Node = await _scene("res://hub.tscn")
		var at: Vector3 = hall.spawn_point + hall.spawn_dir * 2.6 + Vector3(0.7, 0, 0)
		var held := Transform3D(Basis.from_euler(Vector3(deg_to_rad(-60), 0.4, 0)), at + Vector3(-0.35, 0.95, 0.1))
		for i in 3:
			net.avatar_pose.emit(7, at, PI)
			net.club_pose.emit(7, held, true, 0.9)
		await _shot("room_hall")
		hall.open_panel("guests")
		await _shot("room_panel")
		net.leave()
		net.switch_scenes = true
		await _clear()
	if _wants("game"):
		var h := HoleData.load_json("res://holes/crypt_sampler.json")
		for e in CombatRules.place_enemies(h, 5, [CombatRules.SLIME, CombatRules.CASTER]):
			h.objects.append(CombatRules.enemy_object(e))
		h.clear = "sealed"
		var main: Node = load("res://main.tscn").instantiate()
		main.hole_data = h
		await _add(main)
		await _shot("game")
		main.player.show_alert("Your stroke: 24 s", 9.0, false)
		main.player._meter.visible = true
		main.player._meter.value = main.player._meter.max_value * 0.6
		await _shot("game_alert")
		main.show_help(true)
		await _shot("game_help")
		main.show_help(false)
		main.player.show_options(true)
		await _shot("game_options")
		await _clear()
	if _wants("score"):
		for n: int in [9, 18]:
			var bg := ColorRect.new()
			bg.color = Color("#3c4a52")
			bg.set_anchors_preset(Control.PRESET_FULL_RECT)
			await _add(bg)
			var run := RunState.new()
			run.setup("normal", [{"id": 1, "name": "You"}, {"id": 2, "name": "Freya"}], 21, n)
			run.random_count = 9
			for i: int in n - 2:
				var par: int = 2 + (i * 7) % 4
				run.results.append({"par": par, "polished": i >= 9, "scores": {
						1: {"strokes": par - 1 + (i * 5) % 3, "gone": false, "fallen": false, "picked_up": false, "cleared": false},
						2: {"strokes": par + (i * 3) % 3, "gone": false, "fallen": i == 4, "picked_up": false, "cleared": false}}})
			run.over = true
			var p := RunScoreboard.build(run, "M: back to the hall")
			p.set_anchors_preset(Control.PRESET_CENTER)
			p.grow_horizontal = Control.GROW_DIRECTION_BOTH
			p.grow_vertical = Control.GROW_DIRECTION_BOTH
			bg.add_child(p)
			await _shot("score_%d" % n)
			await _clear()
	if _wants("lan"):
		var lobby2: Node = await _scene("res://lobby.tscn")
		lobby2.show_lan(true)
		await _shot("lobby_lan")
		await _clear()
	if _wants("edit"):
		await _scene("res://workshop.tscn")
		await _shot("workshop")
		await _clear()
	if _wants("vrlobby"):
		load("res://scripts/net/lobby.gd").force_vr = true
		var l: Node = await _scene("res://lobby.tscn")
		for what in ["online", "lan"]:
			if what == "lan":
				l.show_lan(true)
			await _wait(0.4)
			await RenderingServer.frame_post_draw
			l.room.panel.viewport.get_texture().get_image().save_png(ProjectSettings.globalize_path(out + "vrlobby_" + what + ".png"))
		load("res://scripts/net/lobby.gd").force_vr = false
		await _clear()
	if _wants("vr"):
		await _vr_boards()
	for p in [DP.settings_path, ChapterDef.progress_path, NetSession.settings_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	quit(0)


## The VR boards (pause menu, wrist card, campaign map, hole list, lobby) as
## flat pictures side by side, without a headset.
func _vr_boards() -> void:
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = HoleData.load_json("res://holes/crypt_sampler.json")
	await _add(game)
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = game
	game.add_child(vr)
	await physics_frame
	game.player = vr
	game._refresh_hud()
	var panels: Array[VRPanel] = [vr.menu_panel]
	var wrist := WristCard.new()   # its own, not the player's, which hides it
	game.add_child(wrist)
	wrist.show_info(game.hud_info())
	wrist._apply(1.0)
	panels.append(wrist.panel)
	var hub: Node = load("res://scripts/hub/hub.gd").new()
	hub.is_vr = true
	for id in ["map", "options", "cosmetics"]:
		var p := VRPanel.create(Vector2(460, 600), 0.8)
		p.set_ui(hub._panel_ui(id))
		game.add_child(p)
		panels.append(p)
	hub.free()
	for path in ["res://menu.tscn", "res://lobby.tscn"]:
		var n: Node = load(path).instantiate()
		var script: GDScript = n.get_script()
		script.force_vr = true
		if path.contains("menu"):
			script._skipped_once = true
		root.add_child(n)
		panels.append(n.vr_panel if path.contains("menu") else n.room.panel)
	await _wait(0.8)
	var shots: Array[Image] = []
	var wide := 0
	for p in panels:
		p.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await _wait(0.3)
	await RenderingServer.frame_post_draw
	for p in panels:
		var im := p.viewport.get_texture().get_image()
		im.convert(Image.FORMAT_RGBA8)
		shots.append(im)
		wide += im.get_width() + 20
	var sheet := Image.create(wide, 1500, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("#55606a"))
	var x := 10
	for im in shots:
		sheet.blend_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(x, 10))
		x += im.get_width() + 20
	sheet.save_png(ProjectSettings.globalize_path(out + "vr.png"))
	print("saved vr")


func _scene(path: String) -> Node:
	return await _add(load(path).instantiate())


func _add(n: Node) -> Node:
	root.add_child(n)
	current_scene = n
	await _wait(1.2)
	return n


func _clear() -> void:
	current_scene.queue_free()
	current_scene = null
	await process_frame
	await process_frame


func _wait(seconds: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < seconds * 1000.0:
		await process_frame


func _shot(what: String) -> void:
	await _wait(0.25)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(out + what + ".png"))
	print("saved ", what)
