extends SceneTree
## The look shared by the menus (UIStyle): the carved lettering has what the
## titles need, and no panel is bigger than the screen or VR board it is on.
##   godot --headless --path . -s res://tests/test_ui.gd

var _failed := 0


func _initialize() -> void:
	_run()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_failed += 1


func _run() -> void:
	await process_frame
	UIStyle.settings_path = "user://test_ui.cfg"
	var missing := ""
	for path in UIStyle.FONT_PATHS.values():
		var f: FontFile = load(path)
		for c in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 .,:;!?'\"()-+/%&":
			if not f.has_char(c.unicode_at(0)):
				missing += c
	_check(missing == "", "the title lettering has every letter, figure and stop (missing: '%s')" % missing)
	_check(UIStyle.title_font().fallbacks.size() == 1, "and falls back to the plain font for the rest")

	for look in UIStyle.LOOKS:
		UIStyle.look = look
		await _panels(look)
	var before := UIStyle.look
	UIStyle.next_look()
	_check(UIStyle.look != before and UIStyle._saved_look() == UIStyle.look, "the menu look switches and is remembered")
	_check(UIStyle.GOLD == UIStyle.COLORS[UIStyle.look].GOLD and UIBox.make(UIBox.Kind.FELT, Vector2.ZERO).oak == (UIStyle.look == "oak"), "colours and boxes follow it")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(UIStyle.settings_path))

	var keys := KeyList.new()
	keys.text = "On the green:\nO  putting options\nJust a note"
	_check(keys.get_child_count() == 3 and keys.get_child(1) is HBoxContainer, "the controls list makes a row of a key and what it does")
	keys.free()
	# Drawn shape by shape, a board of buttons took over 300 draw calls in VR.
	var boxes := FileAccess.get_file_as_string("res://scripts/ui/ui_box.gd")
	_check(boxes.count("RenderingServer.canvas_item_add") == 1, "every drawn box is a single draw call")
	print("PASS (0 failures)" if _failed == 0 else "FAIL (%d failures)" % _failed)
	quit(1 if _failed else 0)


func _panels(look: String) -> void:
	var hub: Node = load("res://scripts/hub/hub.gd").new()
	for vr in [false, true]:
		hub.is_vr = vr
		var room := Vector2(460, 600) if vr else Vector2(1152, 648)
		for id in ["map", "options", "cosmetics"]:
			await _fits(hub._panel_ui(id), room, "%s, %s panel %s" % [look, "VR" if vr else "desktop", id])
	hub.free()

	for vr in [false, true]:
		var menu: Node = load("res://scripts/hole_menu.gd").new()
		menu.is_vr = vr
		await _fits(menu._build_list_panel(), Vector2(460, 600) if vr else Vector2(1152, 648), "%s, %s hole list" % [look, "VR" if vr else "desktop"])
		menu.free()

	var run := RunState.new()
	run.setup("normal", [{"id": 1, "name": "You"}, {"id": 2, "name": "Freya"}], 1, 9)
	await _fits(RunScoreboard.build(run, "A: back"), Vector2(560, 648), look + ", scoreboard")


## `ui` laid out at `room`'s size needs no more than that.
func _fits(ui: Control, room: Vector2, what: String) -> void:
	root.add_child(ui)
	ui.size = Vector2(minf(room.x, maxf(ui.get_combined_minimum_size().x, 1.0)), 0)
	await process_frame
	await process_frame
	var need := ui.get_combined_minimum_size()
	_check(need.x <= room.x and need.y <= room.y, "%s fits its %d x %d (needs %d x %d)" % [what, room.x, room.y, need.x, need.y])
	ui.queue_free()
	await process_frame
