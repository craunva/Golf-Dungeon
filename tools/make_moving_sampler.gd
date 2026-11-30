extends SceneTree
## Writes holes/moving_sampler.json: a straight crypt run past one of each
## moving part. A portcullis across the first lane, a sliding wall in the
## middle room and a piston shooting across the last lane, then the cup.
##   godot --headless --path . -s res://tools/make_moving_sampler.gd


func _initialize() -> void:
	var ed := HoleEdit.new(HoleData.new())
	var h := ed.hole
	h.id = "moving-sampler"
	h.hole_name = "Moving Parts Sampler"
	h.author = "Casey"
	h.par = 3
	ed.place_tile("tee", 0, 0, 0)
	ed.place_tile("straight", 0, 0, -1)
	ed.place_tile("plaza", 0, 0, -2)
	ed.place_tile("straight", 0, 0, -3)
	ed.place_tile("cup", 0, 0, -4)
	var gate := ed.place_object("gate", Vector2(0, -2), 0, false)
	ed.set_object_param(gate, "period", 4.0)
	var wall := ed.place_object("sliding_wall", Vector2(-0.55, -4), 0, false)
	ed.set_object_param(wall, "travel", 1.1)
	ed.set_object_param(wall, "phase", 0.25)
	var piston := ed.place_object("piston", Vector2(0.6, -6), 90, false)
	ed.set_object_param(piston, "phase", 0.5)
	var err := h.save_json("res://holes/moving_sampler.json")
	print("saved: %s, valid: %s %s" % [error_string(err), HoleValidator.check(h).ok, HoleValidator.check(h).errors])
	quit(0 if err == OK else 1)
