extends SceneTree
## Writes holes/pipe_sampler.json: a terrace with the tee, a hidden pipe
## down to the floor below where the cup is (tests/test_pipes.gd's hole).
##   godot --headless --path . -s res://tools/make_pipe_sampler.gd

func _initialize() -> void:
	var h: HoleData = load("res://tests/test_pipes.gd").pipe_hole()
	h.id = "pipe-sampler"
	h.hole_name = "Pipe Sampler"
	h.author = "Casey"
	h.add_object("torch", 0, 1, 0, 0, {"offset": [-0.9, 0.9]})
	h.add_object("torch", 2, 0, -2, 0, {"offset": [0.9, -0.9]})
	h.refresh()
	var f := FileAccess.open("res://holes/pipe_sampler.json", FileAccess.WRITE)
	f.store_string(h.to_json())
	f.close()
	quit()
