extends SceneTree
## Bakes the golf ball's dimple normal map to BallLook.NORMAL_PATH.
##   godot --headless --path . -s res://tools/make_ball_look.gd


func _initialize() -> void:
	var t := Time.get_ticks_msec()
	var img := BallLook.bake()
	print("baked in ", Time.get_ticks_msec() - t, " ms")
	var tex := ImageTexture.create_from_image(img)
	var err := ResourceSaver.save(tex, BallLook.NORMAL_PATH, ResourceSaver.FLAG_COMPRESS)
	print("saved ", BallLook.NORMAL_PATH, " err ", err)
	quit(0 if err == OK else 1)
