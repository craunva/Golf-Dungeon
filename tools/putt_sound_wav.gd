extends SceneTree
## Saves the putt tick and clack as WAV files to listen to outside the game.
##   godot --headless --path . -s res://tools/putt_sound_wav.gd -- --out=<folder>

func _initialize() -> void:
	var out := OS.get_user_data_dir()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	PuttSound.tick_stream().save_to_wav(out.path_join("putt_tick.wav"))
	PuttSound.clack_stream().save_to_wav(out.path_join("putt_clack.wav"))
	print("saved to ", out)
	quit(0)
