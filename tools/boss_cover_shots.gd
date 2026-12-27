extends SceneTree
## Pictures of the cover in each boss fight with the attack it blocks marked
## (BossFight.cover_stands, TileKit.cover), for checking that every stone is as
## wide as its shelter: behind two of them at eye height, from the boss's side,
## and from straight above.
##   godot --path . -s res://tools/boss_cover_shots.gd -- --desktop --out=<path prefix> [--only=king,eagle,forge]
## Needs a window.

const HOLES := {
	"king": "res://holes/dungeon/c1_18_golfhalla.json",
	"eagle": "res://holes/fleet/c2_18_eagles_field.json",
	"forge": "res://holes/forge/c5_18_forge_masters_floor.json",
}
var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://boss_cover_"
	var only := HOLES.keys()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--only="):
			only = Array(a.trim_prefix("--only=").split(","))
	for key: String in only:
		var main: Node = load("res://main.tscn").instantiate()
		main.hole_data = HoleData.load_json(HOLES[key])
		root.add_child(main)
		current_scene = main
		await create_timer(1.0).timeout
		for n in main.find_children("*", "CanvasLayer", true, false):
			(n as CanvasLayer).hide()
		var cp: CombatPlay = main.combat
		cp._marks_root.visible = false
		cp.set_process(false)
		cp.set_physics_process(false)
		var b := cp.rules as BossFight
		b.stage = 2
		var m := {}
		for n in range(1, 9):   # the first round with the attack that cover stops
			b.stage_round = n
			m = b.boss_mark()
			if String(m.get("effect", "")) == "push_damage":
				break
		main.add_child(ZonePatch.make_area(m, CombatPlay.zone_color(m.color), main.get_world_3d().direct_space_state))
		cam = Camera3D.new()
		cam.fov = 60
		main.add_child(cam)
		cam.make_current()
		var strips: Array = m.cut.filter(func(c): return c.kind == "strip")
		for i in strips.size():
			var a: Vector3 = strips[i].a
			var u: Vector3 = (strips[i].b - a).normalized()
			var side := Vector3(-u.z, 0, u.x)
			if i in [0, strips.size() - 1]:
				cam.look_at_from_position(a + u * 3.6 + side * 0.8 + Vector3.UP * 1.6, a + Vector3.UP * 0.2)
				await _shot("%s%s_%d_behind.png" % [out, key, i])
				cam.look_at_from_position(a - u * 2.2 - side * 1.4 + Vector3.UP * 1.6, a + u * 0.6)
				await _shot("%s%s_%d_front.png" % [out, key, i])
				cam.look_at_from_position(a + u * 0.9 + Vector3.UP * 4.0, a + u * 0.9, u)
				await _shot("%s%s_%d_top.png" % [out, key, i])
		main.free()
		await process_frame
	quit(0)


func _shot(path: String) -> void:
	await create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	print("saved ", path, " ", error_string(root.get_texture().get_image().save_png(path)))
