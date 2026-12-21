## Times the menu's Generate button (generator + bot test-play) over seeds.
## `godot --headless --fixed-fps 90 -s res://tools/menu_gen_timing.gd -- [--d=1] [--n=20]`
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var d := 1
	var n := 20
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--d="): d = int(a.substr(4))
		if a.begins_with("--n="): n = int(a.substr(4))
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await process_frame
	menu.set_difficulty(d)
	var times: Array = []
	for i in n:
		seed(i + 1)
		var t0 := Time.get_ticks_msec()
		var h: HoleData = await menu.generate_hole()
		var ms := Time.get_ticks_msec() - t0
		times.append(ms)
		print("seed %d: %d ms, %s, status: %s" % [i + 1, ms, h.id if h else "null", menu._status.text])
	times.sort()
	print("menu d%d n=%d median %d, p75 %d, max %d" % [d, n, times[n / 2], times[n * 3 / 4], times[-1]])
	quit()
