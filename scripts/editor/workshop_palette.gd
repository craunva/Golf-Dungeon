extends "res://scripts/editor/workshop_tools.gd"
## Hole workshop, layer 4 of 5: the palette UI (wrist panel in VR, side panel
## on desktop): pages, buttons, the rename keyboard, the status lines. See
## workshop_base.gd for how the layers fit.

# --- Palette UI (wrist panel in VR, side panel on desktop) -----------------------------

func _build_ui() -> void:
	var frame := UIStyle.frame(0.94)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	frame.add_child(col)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	col.add_child(tabs)
	for page in ["Tiles", "Objects", "Pieces", "Hole", "Open"]:
		var b := _button(page, func(): _show_page(page), 16)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(b)
	# Tools in a grid: seven in one row made the panel wider than its quad,
	# so the right-hand buttons were off the edge in VR (Casey, 2026-11-29).
	var tools := GridContainer.new()
	tools.columns = 4
	tools.add_theme_constant_override("h_separation", 4)
	tools.add_theme_constant_override("v_separation", 4)
	col.add_child(tools)
	for t in ["paint", "erase", "edges", "ball", "select", "slope", "shape", "smooth", "flatten"]:
		var b := _button(t.capitalize(), func(): set_tool(t), 16)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		_tool_buttons[t] = b
		tools.add_child(b)
	var shape_row := HBoxContainer.new()
	shape_row.add_theme_constant_override("separation", 4)
	for item in [["Fill floor", fill_shape.bind(false)], ["Fill on ground", fill_shape.bind(true)], ["", toggle_dome], ["Rails", rail_shape], ["Clear", clear_shape]]:
		var sb := _button(item[0], item[1], 14, 34)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if item[0] == "":
			_dome_button = sb
		shape_row.add_child(sb)
	shape_row.visible = false
	_shape_row = shape_row
	col.add_child(shape_row)
	var smooth_row := HBoxContainer.new()
	smooth_row.add_theme_constant_override("separation", 4)
	_smooth_heights_button = _button("", func(): smooth_heights = not smooth_heights; _refresh_ui(), 14, 34)
	_smooth_heights_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	smooth_row.add_child(_smooth_heights_button)
	_smooth_edges_button = _button("", func(): smooth_edges = not smooth_edges; _refresh_ui(), 14, 34)
	_smooth_edges_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	smooth_row.add_child(_smooth_edges_button)
	smooth_row.visible = false
	_smooth_row = smooth_row
	col.add_child(smooth_row)
	var sel_row := HBoxContainer.new()
	sel_row.add_theme_constant_override("separation", 4)
	for item in [["Copy", copy_selection], ["Save piece", start_save_piece], ["Rails", rail_selection], ["Delete", delete_selection], ["Deselect", clear_selection]]:
		var sb := _button(item[0], item[1], 15, 34)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sel_row.add_child(sb)
	sel_row.visible = false
	_sel_row = sel_row
	col.add_child(sel_row)

	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.custom_minimum_size = Vector2(0, 300)
	col.add_child(stack)

	# Tiles: every catalog tile, so new tiles show up without editor changes.
	var tiles := _page(stack, "Tiles")
	var tscroll := ScrollContainer.new()
	tscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tiles.add_child(tscroll)
	var tgrid := GridContainer.new()
	tgrid.columns = 2
	tgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tgrid.add_theme_constant_override("h_separation", 4)
	tgrid.add_theme_constant_override("v_separation", 4)
	tscroll.add_child(tgrid)
	for id in palette_tiles():
		var b := _button(PALETTE_LABELS.get(id, TileCatalog.get_def(id).get("name", id)), func(): set_brush(id), 14, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.x = 150
		b.toggle_mode = true
		b.clip_text = true
		_brush_buttons[id] = b
		tgrid.add_child(b)

	var objs := _scroll_page(stack, "Objects")
	var ogrid := GridContainer.new()
	ogrid.columns = 2
	ogrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	objs.add_child(ogrid)
	for type in HoleEdit.OBJECTS:
		var b := _button(String(type).capitalize(), func(): set_brush(type), 14, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.x = 150
		b.toggle_mode = true
		_brush_buttons[type] = b
		ogrid.add_child(b)
	_snap_button = _button("", toggle_snap, 14, 34)
	objs.add_child(_snap_button)
	_free_button = _button("", toggle_free_height, 14, 34)
	objs.add_child(_free_button)
	# Settings of the moving part last placed or moved.
	var pbox := VBoxContainer.new()
	objs.add_child(pbox)
	_part_box = pbox
	_part_label = UIStyle.label("", 14, UIStyle.MUTED, true)
	pbox.add_child(_part_label)
	for pair in [[["Slower", adjust_part.bind("period", 0.5)], ["Faster", adjust_part.bind("period", -0.5)]],
			[["Shorter", adjust_part.bind("travel", -1.0)], ["Longer", adjust_part.bind("travel", 1.0)]],
			[["Narrower", adjust_part.bind("width", -1.0)], ["Wider", adjust_part.bind("width", 1.0)]],
			[["Timing -1/8", adjust_part.bind("phase", -0.125)], ["Timing +1/8", adjust_part.bind("phase", 0.125)]]]:
		var prow := HBoxContainer.new()
		pbox.add_child(prow)
		for item in pair:
			var pb := _button(item[0], item[1], 14, 32)
			pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			prow.add_child(pb)

	var hole_page := _scroll_page(stack, "Hole")
	var row := HBoxContainer.new()
	hole_page.add_child(row)
	row.add_child(_button("Undo", do_undo, 15, 36))
	row.add_child(_button("Redo", do_redo, 15, 36))
	row.add_child(_button("Save", save_hole, 15, 36))
	row.add_child(_button("Play", play, 15, 36))
	hole_page.add_child(_button("Play from the test ball", play_from_ball, 15, 36))
	var name_row := HBoxContainer.new()
	hole_page.add_child(name_row)
	_name_label = UIStyle.label("", 15)
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.clip_text = true
	name_row.add_child(_name_label)
	name_row.add_child(_button("Rename", start_rename, 15, 36))
	var par_row := HBoxContainer.new()
	hole_page.add_child(par_row)
	par_row.add_child(_button("-", func(): edit.set_par(edit.hole.par - 1), 15, 36))
	_par_label = UIStyle.label("", 15)
	par_row.add_child(_par_label)
	par_row.add_child(_button("+", func(): edit.set_par(edit.hole.par + 1), 15, 36))
	_clear_button = _button("", func(): edit.set_clear("hole_out" if edit.hole.clear == "either" else "either"), 15, 36)
	_clear_button.name = "ClearButton"
	hole_page.add_child(_clear_button)
	hole_page.add_child(_button("New blank hole", new_blank, 15, 36))
	var gen_row := HBoxContainer.new()
	hole_page.add_child(gen_row)
	gen_row.add_child(_button("-", _gen_step.bind(-1), 15, 36))
	_gen_label = UIStyle.label("", 15)
	gen_row.add_child(_gen_label)
	gen_row.add_child(_button("+", _gen_step.bind(1), 15, 36))
	gen_row.add_child(_button("Generate", func(): generate(_gen_difficulty), 15, 36))
	hole_page.add_child(_button("Back to main menu", exit_to_menu, 15, 36))

	# Name: an on-panel keyboard (VR has no other way to type).
	var name_page := _page(stack, "Name")
	_name_edit = UIStyle.label("", 18, UIStyle.GOLD)
	_name_edit.clip_text = true
	name_page.add_child(_name_edit)
	var keys := GridContainer.new()
	keys.columns = 8
	keys.add_theme_constant_override("h_separation", 3)
	keys.add_theme_constant_override("v_separation", 3)
	name_page.add_child(keys)
	for ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'-":
		var kb := _button(ch, type_key.bind(ch), 16, 36)
		kb.custom_minimum_size.x = 48
		keys.add_child(kb)
	var key_row := HBoxContainer.new()
	key_row.add_theme_constant_override("separation", 4)
	name_page.add_child(key_row)
	for item in [["Space", type_key.bind(" ")], ["Lower", toggle_lower], ["Back", type_back], ["Cancel", cancel_naming], ["Done", finish_rename]]:
		var kb := _button(item[0], item[1], 14, 36)
		kb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		key_row.add_child(kb)

	# Pieces: the set piece library (phase 3). Place stamps a copy.
	var pieces := _page(stack, "Pieces")
	var pscroll := ScrollContainer.new()
	pscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pscroll.custom_minimum_size = Vector2(0, 300)
	pscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pieces.add_child(pscroll)
	_piece_list = VBoxContainer.new()
	_piece_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pscroll.add_child(_piece_list)

	var open := _page(stack, "Open")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 300)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	open.add_child(scroll)
	_open_list = VBoxContainer.new()
	_open_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_open_list)

	_status = UIStyle.label("", 13, UIStyle.TEXT, true)
	_status.custom_minimum_size = Vector2(0, 60)
	col.add_child(_status)
	_ui = frame
	_show_page("Tiles")


# --- Name, delete, rails, play from here ------------------------------------------

func start_rename() -> void:
	_name_target = "hole"
	_typed = edit.hole.hole_name
	_name_edit.text = _typed + "_"
	_show_page("Name")


## Save the selection as a set piece: name it on the keyboard first.
func start_save_piece() -> void:
	if not has_selection:
		_set_status("Select something first (Select tool), then Save piece.")
		return
	_name_target = "piece"
	_typed = "Piece %d" % (SetPiece.list_all().size() + 1)
	_name_edit.text = _typed + "_"
	_show_page("Name")


func cancel_naming() -> void:
	_show_page("Pieces" if _name_target == "piece" else "Hole")


func type_key(ch: String) -> void:
	if _typed.length() >= 40:
		return
	_typed += ch.to_lower() if _lower and ch.length() == 1 and ch != " " else ch
	_name_edit.text = _typed + "_"


func type_back() -> void:
	_typed = _typed.substr(0, maxi(0, _typed.length() - 1))
	_name_edit.text = _typed + "_"


func toggle_lower() -> void:
	_lower = not _lower


func finish_rename() -> void:
	if _name_target == "piece":
		save_selection_as_piece(_typed.strip_edges())
		_show_page("Pieces")
		return
	edit.set_hole_name(_typed.strip_edges())
	_show_page("Hole")
	_set_status("Named \"%s\". Save to keep it." % edit.hole.hole_name)


## Delete a hole file from the Open page. The first press asks, the second
## (on the same row) deletes.
func delete_hole_file(path: String, button: Button) -> bool:
	if _delete_armed != path:
		_delete_armed = path
		button.text = "Sure?"
		_set_status("Press Sure? to delete %s for good." % path.get_file())
		return false
	_delete_armed = ""
	var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if err != OK:
		_set_status("Could not delete %s (error %d)." % [path.get_file(), err])
		return false
	if edit.path == path:
		edit.path = ""   # the hole stays open; Save writes a new file
	_set_status("Deleted %s." % path.get_file())
	_fill_open_list()
	return true


## Rail every open outside edge of the small floor in the selection (any
## layer), as one undo step.
func rail_selection() -> int:
	if not has_selection:
		return 0
	var sel := edit.select_box(sel_lo, sel_hi)
	var by_layer := {}
	for i in sel.squares:
		var q: Dictionary = edit.hole.sculpt[i]
		(by_layer.get_or_add(int(q.get("layer", 0)), []) as Array).append(Vector2i(q.x, q.z))
	return _rail_cells(by_layer)


## The same for the small floor inside the drawn shape.
func rail_shape() -> int:
	if shape.size() < 3:
		return 0
	var by_layer := {}
	for q in edit.hole.sculpt:
		var c := Vector2i(q.x, q.z)
		if Geometry2D.is_point_in_polygon(Sculpt.centre(c), shape):
			(by_layer.get_or_add(int(q.get("layer", 0)), []) as Array).append(c)
	return _rail_cells(by_layer)


func _rail_cells(by_layer: Dictionary) -> int:
	var n := 0
	edit.begin_stroke()
	for l in by_layer:
		var cells: Array[Vector2i] = []
		cells.assign(by_layer[l])
		n += edit.rail_outline(cells, l)
	edit.end_stroke()
	_set_status("Placed %d rails round the edges." % n if n > 0 else "No open edges to rail there.")
	return n


func play_from_ball() -> void:
	if ball_active():
		play(sim_ball.global_position - Vector3(0, GolfBall.RADIUS, 0))
	else:
		_set_status("Drop a test ball first (Ball tool), then play from where it lies.")


func toggle_snap() -> void:
	snap = not snap
	_ghost_key = ""
	_refresh_ui()


func new_blank() -> void:
	set_hole(HoleEdit.blank())
	_set_status("New hole.")


func _gen_step(d: int) -> void:
	_gen_difficulty = clampi(_gen_difficulty + d, HoleGenerator.MIN_DIFFICULTY, HoleGenerator.MAX_DIFFICULTY)
	_refresh_ui()


## Tiles the palette offers. With auto-join and edge toggles, plain floor
## covers every flat tile that only differs by its rails (straight, T, cross,
## dead end, walled cup), so those stay in the catalog for old holes and the
## generator but are left off the palette (Casey, 2026-11-29). Any tile added
## to the catalog later shows up at the end unless it is listed in HIDDEN_TILES.
const PALETTE_ORDER := ["plaza", "fine", "deck", "tee", "room_cup", "corner", "curve", "ramp", "ledge"]
const HIDDEN_TILES := ["straight", "t_junction", "cross", "dead_end", "cup"]
const PALETTE_LABELS := {"plaza": "Floor", "fine": "Small floor", "deck": "Bridge", "room_cup": "Cup", "corner": "Corner bank", "room_mound": "Floor with mound"}


static func palette_tiles() -> Array:
	var out := PALETTE_ORDER.duplicate()
	for id in TileCatalog.ids():
		if not id in out and not id in HIDDEN_TILES:
			out.append(id)
	return out


func _button(text: String, cb: Callable, size := 16, height := 40) -> Button:
	var b := UIStyle.button(text, size, height)
	# Deferred: the press arrives while the pointer is still feeding the panel.
	if cb.is_valid():
		b.pressed.connect(cb, CONNECT_DEFERRED)
	return b


## A page whose content scrolls when it is taller than the panel.
func _scroll_page(stack: Control, name: String) -> VBoxContainer:
	var page := _page(stack, name)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(sc)
	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 4)
	sc.add_child(inner)
	return inner


func _page(stack: Control, name: String) -> VBoxContainer:
	var p := VBoxContainer.new()
	p.name = name
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.add_theme_constant_override("separation", 4)
	stack.add_child(p)
	_pages[name] = p
	return p


func _show_page(name: String) -> void:
	for k in _pages:
		(_pages[k] as Control).visible = k == name
	if name == "Open":
		_fill_open_list()
	elif name == "Pieces":
		_fill_piece_list()


func _fill_piece_list() -> void:
	for c in _piece_list.get_children():
		c.queue_free()
	var all := SetPiece.list_all()
	if all.is_empty():
		_piece_list.add_child(UIStyle.label("No set pieces yet. Select part of a hole and press Save piece.", 14, UIStyle.MUTED, true))
	for sp in all:
		var row := HBoxContainer.new()
		var label := UIStyle.label(sp.name, 14)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.clip_text = true
		row.add_child(label)
		row.add_child(_button("Place", place_piece.bind(sp), 14, 32))
		var rnd := _button("Random: %s" % ("yes" if sp.random_ok else "no"), Callable(), 14, 32)
		rnd.pressed.connect(toggle_piece_random.bind(sp, rnd), CONNECT_DEFERRED)
		row.add_child(rnd)
		var del := _button("Delete", Callable(), 14, 32)
		del.pressed.connect(delete_piece.bind(sp, del), CONNECT_DEFERRED)
		row.add_child(del)
		_piece_list.add_child(row)


func _fill_open_list() -> void:
	for c in _open_list.get_children():
		c.queue_free()
	for e in preload("res://scripts/hole_menu.gd").list_holes():
		var row := HBoxContainer.new()
		var name := UIStyle.label((e.hole as HoleData).hole_name, 14)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.clip_text = true
		row.add_child(name)
		var path: String = e.path
		row.add_child(_button("Edit", func(): open_hole(path, false), 14, 32))
		row.add_child(_button("Copy", func(): open_hole(path, true), 14, 32))
		var del := _button("Delete", Callable(), 14, 32)
		del.pressed.connect(delete_hole_file.bind(path, del), CONNECT_DEFERRED)
		row.add_child(del)
		_open_list.add_child(row)


func _set_status(text: String) -> void:
	if _status:
		_status.text = text


func _refresh_ui() -> void:
	if _ui == null:
		return
	for k in _brush_buttons:
		(_brush_buttons[k] as Button).button_pressed = k == brush
	for k in _tool_buttons:
		(_tool_buttons[k] as Button).button_pressed = k == tool
	_snap_button.text = "Snap: %s" % ("on (objects 0.25 m / 15°, slopes 5 cm)" if snap else "off")
	if _free_button:
		_free_button.text = "Height: %s" % ("free (follows your hand)" if free_height else "on the floor")
	_par_label.text = "  Par %d  " % edit.hole.par
	if _clear_button:
		_clear_button.text = "Clear: hole out or knock every enemy over" if edit.hole.clear == "either" else "Clear: hole out"
	if _part_box:
		var ps := part_summary()
		_part_box.visible = ps != ""
		_part_label.text = ps
	if _name_label:
		_name_label.text = edit.hole.hole_name
	if _sel_row:
		_sel_row.visible = has_selection
	if _smooth_row:
		_smooth_row.visible = tool == "smooth"
		_smooth_heights_button.text = "Heights: %s" % ("on" if smooth_heights else "off")
		_smooth_edges_button.text = "Round edges: %s" % ("on" if smooth_edges else "off")
	if _shape_row:
		_shape_row.visible = tool == "shape" and shape.size() >= 3
		_dome_button.text = "Top: dome" if shape_dome else "Top: flat"
	_gen_label.text = "  Difficulty %d  " % _gen_difficulty
	if status_label:
		var what: String = PALETTE_LABELS.get(brush, TileCatalog.get_def(brush).get("name", brush.capitalize())) if not is_object_brush() else brush.capitalize()
		# The hole check is the slow part of this (tens of ms on a big sculpted
		# hole), so it runs at most a few times a second, not every change.
		var now := Time.get_ticks_msec()
		if _report_line == "" or now - _report_time > 300:
			var report := HoleValidator.check(edit.hole, false)
			_report_line = "Ready to play" if report.ok else report.errors[0]
			_report_time = now
		elif not _report_queued:
			_report_queued = true
			get_tree().create_timer(0.35).timeout.connect(func():
				_report_queued = false
				_report_line = ""
				if is_inside_tree():
					_refresh_ui())
		var how := "size %d · height %s m" % [fine_size, snappedf(fine_height(), 0.001)] if is_fine_brush() \
				else "turn %d° · height %d" % [rotation_deg, layer]
		if tool in ["slope", "smooth", "flatten"]:
			how = "radius %s m%s" % [slope_radius, " · snap 5 cm" if snap else ""]
		elif tool == "shape":
			how = ("dome" if shape_dome else "flat top, skirt %s m" % slope_radius) + (" · fill height %s m" % snappedf(fine_height(), 0.001))
		status_label.text = "%s · %s · %s · 1:%d%s\n%s" % [
			tool.capitalize(), what, how, roundi(1.0 / table_scale()),
			"  · unsaved" if edit.dirty else "",
			_report_line]
