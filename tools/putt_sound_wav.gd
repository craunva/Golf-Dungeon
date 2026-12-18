extends SceneTree
## Saves the code-made combat cues (mark, hit, knock, heal) as WAV files to
## listen to outside the game. The putt and other recorded sounds are already
## WAVs in res://audio/sfx (tools/make_sfx.py).
##   godot --headless --path . -s res://tools/putt_sound_wav.gd -- --out=<folder>

func _initialize() -> void:
	var out := OS.get_user_data_dir()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	for which in CombatSound.NAMES:
		CombatSound.stream(which).save_to_wav(out.path_join("combat_%s.wav" % which))
	print("saved to ", out)
	quit(0)
