## Times HoleGenerator.generate over random seeds and reports where the
## attempts went. `godot --headless -s res://tools/gen_timing.gd -- [--d=1] [--n=40] [--from=0]`
extends SceneTree

func _init() -> void:
	var d := 1
	var n := 40
	var from := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--d="): d = int(a.substr(4))
		if a.begins_with("--n="): n = int(a.substr(4))
		if a.begins_with("--from="): from = int(a.substr(7))
	var times: Array = []
	for i in n:
		var seed := hash([from + i, "timing"])
		var t0 := Time.get_ticks_msec()
		var used := -1
		for a in HoleGenerator.DEFAULT_ATTEMPTS:
			if HoleGenerator.generate_attempt(d, seed, a):
				used = a
				break
		var ms := Time.get_ticks_msec() - t0
		times.append(ms)
		print("seed %d (%d): %d ms, attempt %d" % [from + i, seed, ms, used])
	times.sort()
	print("d%d n=%d median %d ms, p75 %d, max %d" % [d, n, times[n / 2], times[n * 3 / 4], times[-1]])
	quit()
