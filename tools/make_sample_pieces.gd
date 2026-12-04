extends SceneTree
## Writes the sample set pieces that ship in res://setpieces (all marked
## "Random: yes", so the generator uses them):
##   godot --headless --path . -s res://tools/make_sample_pieces.gd
## Casey's own pieces from the workshop land in the same folder.

func _initialize() -> void:
	var pieces := {
		"Crypt Chicane": [["chicane", 0, 0, 0], ["split", 0, 0, -1]],
		"Funnel Gate": [["funnel", 0, 0, 0], ["doorway", 0, 0, -1]],
		"Bowl Hall": [["bowl", 0, 0, 0], ["plaza", 1, 0, 0], ["crumble", 0, 0, -1], ["room_dip", 1, 0, -1]],
		"Bowl Cup": [["plaza", 0, 0, 0], ["plaza", 1, 0, 0], ["room_cup", 0, 0, -1], ["bowl", 1, 0, -1]],
	}
	DirAccess.make_dir_recursive_absolute("res://setpieces")
	var n := 0
	for name in pieces:
		var sp := SetPiece.new()
		sp.name = name
		sp.random_ok = true
		sp.theme = "neutral"
		sp.hole = HoleData.new()
		sp.hole.id = "sample%d" % n
		sp.hole.hole_name = name
		for t in pieces[name]:
			sp.hole.add_tile(t[0], t[1], t[2], t[3], 0)
		sp.hole.refresh()
		var err := sp.save("res://setpieces/neutral/sample_%s.json" % SetPiece._slug(name))
		var why := HoleGenerator.piece_check(sp)
		print("%s: %s %s" % [name, error_string(err), "usable" if why == "" else why])
		n += 1
	quit()
