extends SceneTree
## Bakes the golf ball's dimple normal map to BallLook.NORMAL_PATH and the
## wooden ball's textures (BallWood) and the water ball's inside map (BallWater).
##   godot --headless --path . -s res://tools/make_ball_look.gd


func _initialize() -> void:
	var t := Time.get_ticks_msec()
	var img := BallLook.bake()
	print("baked in ", Time.get_ticks_msec() - t, " ms")
	var tex := ImageTexture.create_from_image(img)
	var err := ResourceSaver.save(tex, BallLook.NORMAL_PATH, ResourceSaver.FLAG_COMPRESS)
	print("saved ", BallLook.NORMAL_PATH, " err ", err)
	t = Time.get_ticks_msec()
	var wood := BallWood.bake()
	print("wood baked in ", Time.get_ticks_msec() - t, " ms")
	for pair in [[wood[0], BallWood.ALBEDO_PATH], [wood[1], BallWood.NORMAL_PATH]]:
		var e := ResourceSaver.save(ImageTexture.create_from_image(pair[0]), pair[1], ResourceSaver.FLAG_COMPRESS)
		print("saved ", pair[1], " err ", e)
		if e != OK:
			err = e
	t = Time.get_ticks_msec()
	var water := BallWater.bake()
	print("water baked in ", Time.get_ticks_msec() - t, " ms")
	var we := ResourceSaver.save(ImageTexture.create_from_image(water), BallWater.INSIDE_PATH, ResourceSaver.FLAG_COMPRESS)
	print("saved ", BallWater.INSIDE_PATH, " err ", we)
	if we != OK:
		err = we
	quit(0 if err == OK else 1)
