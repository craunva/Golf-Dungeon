extends SceneTree
## Renders the desktop HUD to PNGs for checking by eye: a solo hole with the
## help closed and open, and a solo combat hole with the help closed and open.
##   godot --path . -s res://tools/hud_shots.gd -- --desktop --out=<path prefix>
## Needs a window (not --headless).


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://hud_"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	var h := HoleData.load_json("res://holes/crypt_sampler.json")
	for combat in [false, true]:
		var main: Node = load("res://main.tscn").instantiate()
		main.hole_data = h
		if combat:
			var hc := h.duplicate_hole()
			for e in CombatRules.place_enemies(hc, 5, [CombatRules.SLIME, CombatRules.CASTER]):
				hc.objects.append(CombatRules.enemy_object(e))
			hc.clear = "sealed"
			main.hole_data = hc
		root.add_child(main)
		current_scene = main
		await _wait(1.0)
		var tag := "combat_" if combat else "solo_"
		await _shot(out + tag + "glance.png")
		main.show_help(true)
		await _wait(0.2)
		await _shot(out + tag + "help.png")
		main.queue_free()
		await process_frame
	quit(0)


func _wait(seconds: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < seconds * 1000.0:
		await process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	print("saved %s (%s)" % [path, error_string(err)])
