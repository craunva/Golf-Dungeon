extends SceneTree
## Writes holes/sculpt_sampler.json: a hole whose fairway is small floor
## squares (a 1 m lane, a corner, a 0.5 m wide run to the cup and a raised
## block to play round), to show and test the sculpt layer.
##   godot --headless --path . -s res://tools/make_sculpt_sampler.gd


func _initialize() -> void:
	var ed := HoleEdit.new(HoleData.new())
	var h := ed.hole
	h.id = "sculpt-sampler"
	h.hole_name = "Small Floor Sampler"
	h.author = "Casey"
	h.par = 3
	ed.place_tile("tee", 0, 0, 0)
	ed.place_tile("room_cup", 3, 0, -2)
	ed.paint_squares(_rect(-2, -12, 1, -5), 0.0)      # 1 m lane north from the tee
	ed.paint_squares(_rect(-2, -17, 9, -13), 0.0)     # the corner, heading east
	ed.paint_squares(_rect(10, -16, 19, -15), 0.0)    # 0.5 m wide run to the cup
	ed.paint_squares(_rect(3, -16, 4, -14), 0.25)     # a raised block to play round
	# Rails only where placed by hand: round the corner and the narrow run.
	# The 1 m lane from the tee is left open on both sides (fall off it).
	ed.rail_outline(_rect(-2, -17, 9, -13))
	ed.rail_outline(_rect(10, -16, 19, -15))
	for z in range(-12, -4):
		ed.set_fine_rail(Vector2i(-2, z), "w", false)
	# A soft hill pulled up in the corner (Slope tool, 0.75 m radius).
	var hill := []
	for item in ed.slope_region(Vector2i(0, -15), 0.75, Vector2(0.05, -3.7)):
		hill.append([item[0], item[1], 0.15 * float(item[2])])
	ed.set_corner_heights(hill)
	# A freehand blob filled north of the corner, pulled into a dome (Shape tool).
	var blob := PackedVector2Array()
	for i in 20:
		var ang := TAU * i / 20.0
		var r := 0.9 + 0.18 * sin(ang * 3.0)
		blob.append(Vector2(1.0, -5.1) + Vector2(cos(ang), sin(ang)) * r)
	ed.fill_shape(blob, 0.0, true)
	for x in range(-2, 10):
		ed.set_fine_rail(Vector2i(x, -17), "n", false)   # open onto the blob
	var dome := []
	for item in ed.shape_region(blob, 0.5, true):
		dome.append([item[0], item[1], float(ed.hole.sculpt[item[0]].h[item[1]]) + 0.2 * float(item[2])])
	ed.set_corner_heights(dome)
	ed.hole.objects.clear()
	var err := h.save_json("res://holes/sculpt_sampler.json")
	print("saved: %s, valid: %s" % [error_string(err), HoleValidator.check(h).ok])
	quit(0 if err == OK else 1)


func _rect(x0: int, z0: int, x1: int, z1: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			out.append(Vector2i(x, z))
	return out
