extends SceneTree
## Lays set pieces into random holes (the workshop's Try in generator) and has
## the physics bot play each hole, to see that the generator can really use
## them. Not a test suite: run it by hand after making or changing pieces.
##   godot --headless --fixed-fps 90 --path . -s res://tools/piece_bot.gd -- [--pieces=Hairpin,Crater Cup] [--count=3] [--seed=1] [--save=user://piece_bot]
## --save writes each generated hole as JSON there (to render or open).

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"pieces": "", "count": "3", "seed": "1", "save": ""}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	var want: PackedStringArray = args.pieces.split(",", false)
	if args.save != "":
		DirAccess.make_dir_recursive_absolute(args.save)
	var fails := 0
	var played := 0
	for sp in SetPiece.list_all():
		if not want.is_empty() and not sp.name in want:
			continue
		var tries := HoleGenerator.try_piece(sp, int(args.count), int(args.seed))
		for i in tries.size():
			var h: HoleData = tries[i].hole
			if h == null:
				print("%s d%d: no hole could use it" % [sp.name, tries[i].difficulty])
				fails += 1
				continue
			if args.save != "":
				h.save_json("%s/%s_%d.json" % [args.save, SetPiece._slug(sp.name), i])
			var old := HoleBot.speed_up(6)
			var bot := HoleBot.new()
			root.add_child(bot)
			var res: Dictionary = await bot.play(h, h.par + 2)
			bot.queue_free()
			HoleBot.restore(old)
			played += 1
			if not res.ok:
				fails += 1
			print("%s d%d par %d: %s in %d (%d falls) %s" % [sp.name, tries[i].difficulty, h.par,
					"holed" if res.ok else "FAILED", res.strokes, res.falls, res.reason])
	print("\n%d holes played, %d problems" % [played, fails])
	quit(1 if fails else 0)
