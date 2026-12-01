extends SceneTree
## Player's-eye views of slope grain: standing and crouched, from a ball spot.
##   godot --path . -s res://tools/grain_shots.gd -- --desktop --hole=res://holes/tile_showroom.json --ball=0,1 --yaw=0 --out=<prefix>
## yaw in degrees (0 = looking down -Z). Needs a window.

const DP := preload("res://scripts/desktop_player.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {"hole": "res://holes/tile_showroom.json", "ball": "0,0", "yaw": "0", "out": "user://grain_", "dist": "1.4"}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	DP.settings_path = "user://grain_shots_settings.cfg"
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = args.hole
	root.add_child(main)
	current_scene = main
	await create_timer(0.5).timeout
	var xz: PackedStringArray = args.ball.split(",")
	var x := float(xz[0])
	var z := float(xz[1])
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 5, z), Vector3(x, -5, z), 1)
	var hit: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(q)
	main.ball.place(Vector3(x, hit.position.y if not hit.is_empty() else 0.0, z))
	var dp: Node = main.player
	dp.yaw = deg_to_rad(float(args.yaw))
	dp.distance = float(args.dist)
	await create_timer(0.6).timeout
	await _shot(args.out + "stand.png")
	dp._crouch_key = true
	await create_timer(0.8).timeout
	await _shot(args.out + "crouch.png")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DP.settings_path))
	quit(0)


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(path)
	print("saved %s (%s)" % [path, error_string(err)])
