extends SceneTree
## Slow: the physics bot plays the small-floor sample holes, proving the
## planner's reading of small floor, slopes and bridges holds up for real,
## and the Tile Showroom (jumps, drops, shaped floors; moved here from
## test_tiles when the quick tests were trimmed, 2026-12-01).
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_sculpt_bot.gd

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for path in ["res://holes/sculpt_sampler.json", "res://holes/bridge_sampler.json"]:
		await _bot(path)
	await _showroom()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _showroom() -> void:
	var h := HoleData.load_json("res://holes/tile_showroom.json")
	var old := HoleBot.speed_up(4)
	var bot := HoleBot.new()
	root.add_child(bot)
	# par + 4: since landings bounce and hard putts lift off crests
	# (2026-12-03) the bot's roll model misjudges the mound and dip lane more
	# often, and needed 10-11 strokes here instead of 9.
	var r: Dictionary = await bot.play(h, h.par + 4)
	bot.queue_free()
	HoleBot.restore(old)
	_check(r.ok, "the bot holes the Tile Showroom in %d (par %d, %d falls) %s" % [r.strokes, h.par, r.falls, r.reason])


func _bot(path: String) -> void:
	var h := HoleData.load_json(path)
	var t0 := Time.get_ticks_msec()
	var par := HoleEdit.suggest_par(h)
	_check(par >= 2 and par <= 5, "%s: suggested par %d (%d ms)" % [h.hole_name, par, Time.get_ticks_msec() - t0])
	if par < 0:
		return
	var old := HoleBot.speed_up(6)
	var bot := HoleBot.new()
	root.add_child(bot)
	var r: Dictionary = await bot.play(h, par + 2)
	bot.queue_free()
	HoleBot.restore(old)
	_check(r.ok, "%s: the bot holes it in %d (par %d) %s" % [h.hole_name, r.strokes, par, r.reason])
