extends SceneTree
## Writes holes/bridge_sampler.json: the tee and cup raised half a metre and
## joined by a railed bridge of small floor, with a lane crossing under it
## (decor for now: nothing leads onto the lane).
##   godot --headless --path . -s res://tools/make_bridge_sampler.gd


func _initialize() -> void:
	var ed := HoleEdit.new(HoleData.new())
	var h := ed.hole
	h.id = "bridge-sampler"
	h.hole_name = "Bridge Sampler"
	h.author = "Casey"
	h.par = 3
	ed.place_tile("tee", 0, 1, 0)
	ed.place_tile("room_cup", 0, 1, -3)
	# The bridge: 1 m wide deck at 0.5 m from the tee to the cup, rails both sides.
	var deck := _rect(-2, -20, 1, -5)
	ed.paint_squares(deck, 0.5, 1)
	for z in range(-20, -4):
		ed.set_fine_rail(Vector2i(-2, z), "w", true, 1)
		ed.set_fine_rail(Vector2i(1, z), "e", true, 1)
	# A lane crossing under it, railed on its long sides.
	var lane := _rect(-12, -14, 11, -11)
	ed.paint_squares(lane, 0.0)
	for x in range(-12, 12):
		ed.set_fine_rail(Vector2i(x, -14), "n", true)
		ed.set_fine_rail(Vector2i(x, -11), "s", true)
	var err := h.save_json("res://holes/bridge_sampler.json")
	print("saved: %s, valid: %s" % [error_string(err), HoleValidator.check(h).ok])
	quit(0 if err == OK else 1)


func _rect(x0: int, z0: int, x1: int, z1: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			out.append(Vector2i(x, z))
	return out
