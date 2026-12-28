extends SceneTree
## Pictures of enemy boards standing on a green, to judge their art by eye: a
## row from where a golfer stands, each one close, from the side and behind.
##   godot --path . -s res://tools/enemy_shots.gd -- --desktop --out=<prefix> [--kinds=slime,patroller] [--theme=dungeon]
## --boards=yule_fox@0.8,prank_lad_peek@0.95 stands the big carved boards
## (CarvedArt: bosses' pictures, the forest's animals) in a row instead, each
## as wide as given (m), and pictures the row. Needs a window.

var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://enemy_"
	var kinds := ["slime", "patroller"]
	var theme := "dungeon"
	var boards := []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--kinds="):
			kinds = Array(a.trim_prefix("--kinds=").split(","))
		elif a.begins_with("--theme="):
			theme = a.trim_prefix("--theme=")
		elif a.begins_with("--boards="):
			boards = Array(a.trim_prefix("--boards=").split(","))
			kinds = []
	var gap := 0.9
	var half := int(ceil((kinds.size() * gap / 2.0 + 1.0) / 2.0))
	var tiles := [{"t": "tee", "x": 0, "y": 0, "z": 0, "r": 0}]
	for x in range(-half, half + 1):
		for z in [-1, -2]:
			tiles.append({"t": "plaza", "x": x, "y": 0, "z": z, "r": 0})
	tiles.append({"t": "cup", "x": 0, "y": 0, "z": -3, "r": 0})
	var d := {"format": "golfdungeon.hole", "version": 7, "id": "enemy-shots", "name": "Enemy shots", "author": "tool", "theme": theme,
			"enclosure": "indoor", "par": 3, "clear": "hole_out", "catalog_version": 1, "tiles": tiles, "objects": []}
	var path := OS.get_user_data_dir() + "/enemy_shots_hole.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	var h := HoleData.load_json(path)
	var spots := []
	for i in kinds.size():
		var at := Vector3((i - (kinds.size() - 1) / 2.0) * gap, 0, -2.6)
		spots.append(at)
		h.objects.append(CombatRules.enemy_object({"kind": kinds[i], "pos": at, "r": 0}))
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	current_scene = main
	await _wait(1.2)
	cam = Camera3D.new()
	cam.fov = 50
	main.add_child(cam)
	if not boards.is_empty():
		var x := 0.0
		var stood := []
		for entry in boards:
			var parts := String(entry).split("@")
			var w := float(parts[1]) if parts.size() > 1 else 1.0
			var q := CarvedArt.quad(parts[0], parts[0], w)
			q.position = Vector3(x + w / 2.0, 0, -2.6)
			x += w + 0.15
			main.add_child(q)
			stood.append(q)
		var tall := 0.0
		for q in stood:
			q.position.x -= (x - 0.15) / 2.0
			tall = maxf(tall, ((q as MeshInstance3D).mesh as QuadMesh).size.y)
		var back := maxf(x * 0.75, tall * 1.5) + 0.4
		_look(Vector3(0.2, tall * 0.6, -2.6 + back), Vector3(0, tall * 0.48, -2.6))
		await _shot(out + "boards.png")
		_look(Vector3(back * 0.6, tall * 0.7, -2.6 + back * 0.75), Vector3(0, tall * 0.48, -2.6))
		await _shot(out + "boards_turned.png")
		quit(0)
		return
	var mid := Vector3(0, 0.3, -2.6)
	_look(Vector3(0.3, 1.5, -0.2), mid)
	await _shot(out + "row.png")
	_look(Vector3(1.6, 0.9, -1.1), mid)
	await _shot(out + "side.png")
	_look(Vector3(-0.9, 0.8, -4.0), mid)
	await _shot(out + "behind.png")
	cam.fov = 40
	for i in kinds.size():
		var at: Vector3 = spots[i]
		_look(at + Vector3(0.12, 0.42, 1.15), at + Vector3(0, 0.34, 0))
		await _shot(out + "%s.png" % kinds[i])
		_look(at + Vector3(0.75, 0.5, 0.8), at + Vector3(0, 0.32, 0))
		await _shot(out + "%s_turned.png" % kinds[i])
	quit(0)


func _look(from: Vector3, at: Vector3) -> void:
	cam.current = true
	cam.global_position = from
	cam.look_at(at)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _shot(path: String) -> void:
	await _wait(0.4)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var p := ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path
	print("saved %s (%s)" % [path, error_string(img.save_png(p))])
