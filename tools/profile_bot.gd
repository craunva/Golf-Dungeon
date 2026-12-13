extends SceneTree
## Makes random holes with each generator profile (or one new kind pushed
## hard) and has the physics bot play them, to see the new kinds really play.
## Not a test suite: run it by hand after changing generator profiles or kinds.
##   godot --headless --fixed-fps 90 --path . -s res://tools/profile_bot.gd -- [--profiles=rolling_barrow,bank_shots] [--kinds] [--count=6] [--seed=1] [--save=user://profile_bot]
## --kinds also plays one profile per new kind (bumpy, lane_walls, hazard,
## bank, curve, bobsled, bumpy room, diagonal). --save writes each hole as JSON.

const KINDS := {
	"k_bumpy": {"features": {"bumpy": 20.0}},
	"k_lane_walls": {"features": {"lane_walls": 20.0}},
	"k_hazard": {"features": {"hazard": 20.0}},
	"k_bank": {"rooms": {"bank": 20.0}, "moves": {"room": 5.0}},
	"k_curve": {"rooms": {"curve": 20.0}, "moves": {"room": 5.0}},
	"k_bobsled": {"rooms": {"bobsled": 20.0}, "moves": {"room": 5.0}, "bobsled_bank": 1.0},
	"k_bumpy_room": {"rooms": {"bumpy": 20.0}, "moves": {"room": 5.0}},
	"k_diagonal": {"turns": {"diagonal": 20.0}},
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"profiles": "rolling_barrow,bank_shots,crumbling_crypt", "count": "6", "seed": "1", "save": "", "kinds": ""}
	for a in OS.get_cmdline_user_args():
		if a == "--kinds":
			args.kinds = "1"
		elif a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	if args.save != "":
		DirAccess.make_dir_recursive_absolute(args.save)
	var plan := {}
	for n in String(args.profiles).split(",", false):
		plan[n] = n
	if args.kinds != "":
		for k in KINDS:
			plan[k] = KINDS[k]
	var lines := PackedStringArray()
	var old := HoleBot.speed_up(6)
	for name in plan:
		var ok := 0
		var made := 0
		var notes := PackedStringArray()
		for i in int(args.count):
			var d := 2 + i % 3
			var h := HoleGenerator.generate(d, hash([int(args.seed), name, i]), 200, 0.5, null, false, {"profile": plan[name]})
			if h == null:
				notes.append("d%d: none" % d)
				continue
			made += 1
			if args.save != "":
				h.save_json("%s/%s_%d.json" % [args.save, name, i])
			var bot := HoleBot.new()
			root.add_child(bot)
			var res: Dictionary = await bot.play(h, h.par + 2)
			bot.queue_free()
			if res.ok:
				ok += 1
			else:
				notes.append("d%d par %d: %s (%s)" % [d, h.par, res.reason, ", ".join(h.get_meta("generator").features)])
		lines.append("%s: bot holed %d of %d made%s" % [name, ok, made, "" if notes.is_empty() else "\n    " + "\n    ".join(notes)])
	HoleBot.restore(old)
	print("\n".join(lines))
	quit()
