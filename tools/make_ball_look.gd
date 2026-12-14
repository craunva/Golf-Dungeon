extends SceneTree
## Bakes the golf ball's dimple normal map to BallLook.NORMAL_PATH and the
## wooden ball's textures (BallWood) the water ball's inside map (BallWater) and the
## fireball's map and lettering (BallFire; lettering from tools/ball_letters) and
## the flower and snow globes' atlases (BallGarden, BallSnow).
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
	t = Time.get_ticks_msec()
	var fire := BallFire.bake()
	print("fire baked in ", Time.get_ticks_msec() - t, " ms")
	var fe := ResourceSaver.save(ImageTexture.create_from_image(fire), BallFire.FIRE_PATH, ResourceSaver.FLAG_COMPRESS)
	print("saved ", BallFire.FIRE_PATH, " err ", fe)
	var fl := ResourceSaver.save(ImageTexture.create_from_image(BallFire.bake_flame()), BallFire.FLAME_PATH, ResourceSaver.FLAG_COMPRESS)
	print("saved ", BallFire.FLAME_PATH, " err ", fl)
	fe = fe if fe != OK else fl
	var ge := ResourceSaver.save(ImageTexture.create_from_image(BallGarden.bake()), BallGarden.ATLAS_PATH, ResourceSaver.FLAG_COMPRESS)
	print("saved ", BallGarden.ATLAS_PATH, " err ", ge)
	fe = fe if fe != OK else ge
	var se := ResourceSaver.save(ImageTexture.create_from_image(BallSnow.bake()), BallSnow.ATLAS_PATH, ResourceSaver.FLAG_COMPRESS)
	print("saved ", BallSnow.ATLAS_PATH, " err ", se)
	fe = fe if fe != OK else se
	var letters := BallFire.bake_letters()
	if letters:
		var le := ResourceSaver.save(ImageTexture.create_from_image(letters), BallFire.LETTERS_PATH, ResourceSaver.FLAG_COMPRESS)
		print("saved ", BallFire.LETTERS_PATH, " err ", le)
		fe = fe if fe != OK else le
	else:
		print("no lettering source at ", BallFire.LETTERS_SOURCE)
		fe = FAILED
	if fe != OK:
		err = fe
	quit(0 if err == OK else 1)
