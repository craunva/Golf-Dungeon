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
	# The hole's name, as every menu has its title. VR has no H key for help.
	var head := UIStyle.heading("", 24)
	_title_label = head.get_node("Title")
	_title_label.clip_text = true
	if is_vr:
		var hb := _button("?", toggle_help, 18, 34)
		hb.custom_minimum_size.x = 34
		hb.alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_child(hb)
	col.add_child(head)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	col.add_child(tabs)
	for page in ["Tiles", "Objects", "Pieces", "Hole", "Open"]:
		var b := _button(page, func(): _show_page(page), 16, 36)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		_tab_buttons[page] = b
		tabs.add_child(b)
	# Tools in rows by what they are for (seven in one row ran off the VR
	# quad's edge, Casey, 2026-11-29).
	var tools := VBoxContainer.new()
	tools.add_theme_constant_override("separation", 3)
	col.add_child(tools)
	for group in TOOL_ROWS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 3)
		tools.add_child(row)
		var gl := UIStyle.label(group, 13, UIStyle.MUTED)
		gl.custom_minimum_size.x = 52
		row.add_child(gl)
		for t in TOOL_ROWS[group]:
			var b := _button(TOOL_NAMES.get(t, t.capitalize()), func(): set_tool(t), 14, 32)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.toggle_mode = true
			b.mouse_entered.connect(_hint.bind(tool_note.bind(t)))
			b.mouse_exited.connect(_hint_off)
			_tool_buttons[t] = b
			row.add_child(b)
		if group == "More":
			_paste_button = _button("Paste", paste_clipboard, 14, 32)
			_paste_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(_paste_button)
	# What the tool or the thing under the pointer does, and what just happened.
	var note := UIStyle.paper(Vector2(12, 6))
	col.add_child(note)
	_status = UIStyle.label("", 13, UIStyle.INK, true)
	_status.custom_minimum_size = Vector2(0, 38)
	_status.max_lines_visible = 3
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	note.add_child(_status)
	var shape_row := GridContainer.new()
	shape_row.columns = 4
	shape_row.add_theme_constant_override("h_separation", 4)
	shape_row.add_theme_constant_override("v_separation", 4)
	for item in [["Fill floor", fill_shape.bind(false)], ["Fill on ground", fill_shape.bind(true)], ["dome", toggle_dome], ["round", toggle_round_fill],
			["Rails", rail_shape], ["Wall", wall_shape], ["Clear", clear_shape]]:
		var sb := _button(item[0], item[1], 13, 34)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if item[0] == "dome":
			_dome_button = sb
		elif item[0] == "round":
			_round_button = sb
		shape_row.add_child(sb)
	shape_row.visible = false
	_shape_row = shape_row
	col.add_child(shape_row)
	# Wall tool: the current wall's settings.
	var wall_box := VBoxContainer.new()
	wall_box.add_theme_constant_override("separation", 2)
	_wall_label = UIStyle.label("", 14, UIStyle.GOLD)
	wall_box.add_child(_wall_label)
	var wall_row := HBoxContainer.new()
	wall_row.add_theme_constant_override("separation", 3)
	for item in [["Lower", adjust_wall.bind("height", -0.05)], ["Higher", adjust_wall.bind("height", 0.05)],
			["Thinner", adjust_wall.bind("thickness", -0.02)], ["Thicker", adjust_wall.bind("thickness", 0.02)],
			["Loop", adjust_wall.bind("loop")], ["Bank", adjust_wall.bind("bank")], ["- Point", adjust_wall.bind("point")], ["Delete", adjust_wall.bind("delete")]]:
		var wb := _button(item[0], item[1], 12, 32)
		wb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if item[0] == "Loop":
			_wall_loop_button = wb
			wb.toggle_mode = true
		if item[0] == "Bank":
			_wall_bank_button = wb
		_wall_buttons.append([item[0], wb])
		if item[0] == "Loop":
			wall_box.add_child(wall_row)
			wall_row = HBoxContainer.new()
			wall_row.add_theme_constant_override("separation", 3)
		wall_row.add_child(wb)
	wall_box.add_child(wall_row)
	wall_box.visible = false
	_wall_row = wall_box
	col.add_child(wall_box)
	# Raise brush: raise or lower.
	var raise_row := HBoxContainer.new()
	raise_row.add_theme_constant_override("separation", 4)
	_raise_button = _button("Raise", set_raise_down.bind(false), 14, 34)
	_lower_button = _button("Lower", set_raise_down.bind(true), 14, 34)
	for rb in [_raise_button, _lower_button]:
		rb.toggle_mode = true
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		raise_row.add_child(rb)
	raise_row.visible = false
	_raise_row = raise_row
	col.add_child(raise_row)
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
	for item in [["Copy", copy_selection], ["Mirror", mirror], ["Save piece", start_save_piece], ["Rails", rail_selection], ["Delete", delete_selection], ["Deselect", clear_selection]]:
		var sb := _button(item[0], item[1], 13, 34)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sel_row.add_child(sb)
	sel_row.visible = false
	_sel_row = sel_row
	col.add_child(sel_row)
	# While a copy or selection is carried: mirror it, or stop.
	var carry_row := HBoxContainer.new()
	carry_row.add_theme_constant_override("separation", 4)
	for item in [["Mirror", mirror], ["Stop", cancel_carry]]:
		var cb := _button(item[0], item[1], 15, 34)
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		carry_row.add_child(cb)
	carry_row.visible = false
	_carry_row = carry_row
	col.add_child(carry_row)

	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.custom_minimum_size = Vector2(0, 150)
	stack.clip_contents = true
	col.add_child(stack)
	# Always at hand, whatever page is open.
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	_undo_button = _button("Undo", do_undo, 16, 38)
	_redo_button = _button("Redo", do_redo, 16, 38)
	_save_button = _button("Save", save_hole, 16, 38)
	var play_b := UIStyle.button("Play", 16, 38, true)
	play_b.name = "PlayButton"
	play_b.pressed.connect(play, CONNECT_DEFERRED)
	for bb: Button in [_undo_button, _redo_button, _save_button, play_b]:
		bb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_child(bb)
	col.add_child(bar)

	# Tiles and Objects: a row of category tabs, the name of what the
	# pointer is over (or the brush), and a grid of picture buttons
	# (PaletteIcons; text until the pictures are ready, and in tests).
	# Every catalog tile is listed, so new tiles show up without editor
	# changes (in the category TILE_GROUPS names, else the first).
	var tiles := _page(stack, "Tiles")
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 4)
	tiles.add_child(trow)
	for cat in TILE_GROUPS:
		var cb := _button(cat, func(): _tile_cat = cat; _refresh_ui(), 13, 32)
		cb.toggle_mode = true
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_cat_buttons["t:" + cat] = cb
		trow.add_child(cb)
	_small_button = _button("Small", func(): set_small_tiles(not small_tiles), 13, 32)
	_small_button.toggle_mode = true
	_small_button.tooltip_text = "Half-size tiles made of small floor"
	trow.add_child(_small_button)
	_tile_name = UIStyle.label("", 15, UIStyle.GOLD)
	_tile_name.clip_text = true
	tiles.add_child(_tile_name)
	var tgrid := _icon_grid(tiles)
	for id in palette_tiles():
		tgrid.add_child(_brush_button(id, brush_label(id)))

	var objs := _page(stack, "Objects")
	var orow := HBoxContainer.new()
	orow.add_theme_constant_override("separation", 4)
	objs.add_child(orow)
	for cat in OBJECT_GROUPS:
		var cb := _button(cat, func(): _obj_cat = cat; _refresh_ui(), 13, 32)
		cb.toggle_mode = true
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_cat_buttons["o:" + cat] = cb
		orow.add_child(cb)
	_obj_name = UIStyle.label("", 15, UIStyle.GOLD)
	_obj_name.clip_text = true
	objs.add_child(_obj_name)
	var ogrid := _icon_grid(objs, 60)
	for type in HoleEdit.OBJECTS:
		ogrid.add_child(_brush_button(type, brush_label(type)))
	var opt_row := HBoxContainer.new()
	opt_row.add_theme_constant_override("separation", 4)
	objs.add_child(opt_row)
	_snap_button = _button("Snap", toggle_snap, 14, 32)
	_snap_button.toggle_mode = true
	_snap_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt_row.add_child(_snap_button)
	_free_button = _button("Free height", toggle_free_height, 14, 32)
	_free_button.toggle_mode = true
	_free_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt_row.add_child(_free_button)
	# Settings of the moving part last placed or moved.
	var pbox := VBoxContainer.new()
	pbox.add_theme_constant_override("separation", 2)
	objs.add_child(pbox)
	_part_box = pbox
	_part_label = UIStyle.label("", 13, UIStyle.MUTED, true)
	pbox.add_child(_part_label)
	var pgrid := GridContainer.new()
	pgrid.columns = 4
	pgrid.add_theme_constant_override("h_separation", 3)
	pgrid.add_theme_constant_override("v_separation", 3)
	pbox.add_child(pgrid)
	for item in [["Slower", adjust_part.bind("period", 0.5)], ["Faster", adjust_part.bind("period", -0.5)],
			["Shorter", adjust_part.bind("travel", -1.0)], ["Longer", adjust_part.bind("travel", 1.0)],
			["Narrower", adjust_part.bind("width", -1.0)], ["Wider", adjust_part.bind("width", 1.0)],
			["Timing -", adjust_part.bind("phase", -0.125)], ["Timing +", adjust_part.bind("phase", 0.125)]]:
		var pb := _button(item[0], item[1], 13, 30)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pgrid.add_child(pb)
		_part_buttons.append([item[0], pb])
	PaletteIcons.request(self, palette_tiles() + HoleEdit.OBJECTS.keys(), _set_icon)

	# Hole page, in the order it is used: this hole, its settings, its place in
	# a chapter, then starting or leaving.
	var hole_page := _scroll_page(stack, "Hole")
	_row(hole_page, [_button("Rename", start_rename, 15, 36), _button("Play from test ball", play_from_ball, 15, 36)])

	_section(hole_page, "Settings")
	var par_row := HBoxContainer.new()
	hole_page.add_child(par_row)
	par_row.add_child(_step("-", func(): edit.set_par(edit.hole.par - 1)))
	_par_label = UIStyle.label("", 15)
	par_row.add_child(_par_label)
	par_row.add_child(_step("+", func(): edit.set_par(edit.hole.par + 1)))
	_folder_button = _button("", func(): save_folder = "neutral" if save_folder == "dungeon" else "dungeon"; _refresh_ui(), 14, 34)
	_folder_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	par_row.add_child(_folder_button)
	_clear_button = _button("", func(): edit.set_clear(HoleData.CLEAR_MODES[(HoleData.CLEAR_MODES.find(edit.hole.clear) + 1) % HoleData.CLEAR_MODES.size()]), 14, 34)
	_clear_button.name = "ClearButton"
	hole_page.add_child(_clear_button)
	# Backdrop room shown around the hole when it is played (Scenery).
	_scenery_button = _button("", func(): edit.set_scenery(Scenery.next_id(edit.hole.scenery)), 14, 34)
	_scenery_button.name = "SceneryButton"
	hole_page.add_child(_scenery_button)

	_section(hole_page, "Chapter")
	_slot_button = _button("", open_slots, 15, 36)
	_slot_button.name = "SlotButton"
	hole_page.add_child(_slot_button)
	# The chapter course round the hole (Course), for building holes in it.
	_course_button = _button("Course: off", func(): show_course(course_view == null), 15, 36)
	_course_button.name = "CourseButton"
	_row(hole_page, [_course_button, _button("Chapter map", open_chapter_map, 15, 36)])

	_section(hole_page, "Start another")
	var gen_row := HBoxContainer.new()
	hole_page.add_child(gen_row)
	var blank_button := _button("New blank", new_blank, 15, 36)
	blank_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gen_row.add_child(blank_button)
	var gen_button := _button("Generate", func(): guard_unsaved(func(): generate(_gen_difficulty)), 15, 36)
	gen_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gen_row.add_child(gen_button)
	gen_row.add_child(_step("-", _gen_step.bind(-1)))
	_gen_label = UIStyle.label("", 14)
	gen_row.add_child(_gen_label)
	gen_row.add_child(_step("+", _gen_step.bind(1)))
	hole_page.add_child(_button("Back to main menu", exit_to_menu, 14, 34))

	# Slots: which number the hole has in a chapter.
	var slots := _scroll_page(stack, "Slots")
	_slot_list = VBoxContainer.new()
	_slot_list.add_theme_constant_override("separation", 4)
	slots.add_child(_slot_list)

	# Ask: what to do with unsaved changes before something replaces them.
	var ask := _page(stack, "Ask")
	_ask_label = UIStyle.label("", 18, UIStyle.TEXT, true)
	_ask_label.custom_minimum_size = Vector2(0, 90)
	ask.add_child(_ask_label)
	_ask_row = VBoxContainer.new()
	_ask_row.add_theme_constant_override("separation", 8)
	ask.add_child(_ask_row)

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
	_name_folder_button = _button("", func(): save_folder = "neutral" if save_folder == "dungeon" else "dungeon"; _refresh_ui(), 14, 34)
	name_page.add_child(_name_folder_button)

	# Pieces: the set piece library (phase 3). Place stamps a copy.
	var pieces := _page(stack, "Pieces")
	var pscroll := ScrollContainer.new()
	pscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pscroll.custom_minimum_size = Vector2(0, 60)
	pscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pieces.add_child(pscroll)
	_piece_list = VBoxContainer.new()
	_piece_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pscroll.add_child(_piece_list)
	# The chosen piece's tags (Casey, 2026-12-03) and Try in generator.
	var pbox2 := VBoxContainer.new()
	pbox2.add_theme_constant_override("separation", 3)
	pieces.add_child(pbox2)
	_piece_box = pbox2
	_piece_title = UIStyle.label("", 15, UIStyle.GOLD)
	_piece_title.clip_text = true
	pbox2.add_child(_piece_title)
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 3)
	pbox2.add_child(drow)
	# Difficulty  [-] 1 [+]  to  [-] 5 [+]
	var dl := UIStyle.label("Difficulty", 14)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drow.add_child(dl)
	drow.add_child(_step("-", piece_tag.bind("min", -1)))
	_piece_diff = UIStyle.label("", 15, UIStyle.GOLD)
	drow.add_child(_piece_diff)
	drow.add_child(_step("+", piece_tag.bind("min", 1)))
	drow.add_child(UIStyle.label(" to ", 14, UIStyle.MUTED))
	drow.add_child(_step("-", piece_tag.bind("max", -1)))
	_piece_diff_max = UIStyle.label("", 15, UIStyle.GOLD)
	drow.add_child(_piece_diff_max)
	drow.add_child(_step("+", piece_tag.bind("max", 1)))
	var trow2 := HBoxContainer.new()
	trow2.add_theme_constant_override("separation", 3)
	pbox2.add_child(trow2)
	_piece_combat = _button("Combat", piece_tag.bind("combat"), 14, 32)
	_piece_combat.toggle_mode = true
	_piece_combat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow2.add_child(_piece_combat)
	_piece_theme = _button("", piece_tag.bind("theme"), 14, 32)
	_piece_theme.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow2.add_child(_piece_theme)
	_piece_size = UIStyle.label("", 13, UIStyle.MUTED)
	trow2.add_child(_piece_size)
	var tryrow := HBoxContainer.new()
	tryrow.add_theme_constant_override("separation", 3)
	pbox2.add_child(tryrow)
	_try_button = _button("Try in generator", try_piece, 14, 32)
	_try_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tryrow.add_child(_try_button)
	_try_play.clear()
	for i in 3:
		var pb2 := _button("Play %d" % (i + 1), play_try.bind(i), 13, 32)
		tryrow.add_child(pb2)
		_try_play.append(pb2)

	var open := _page(stack, "Open")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	open.add_child(scroll)
	_open_list = VBoxContainer.new()
	_open_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_open_list)

	if is_vr:
		var keys_list := KeyList.new()
		keys_list.text = VR_HELP
		var help := _scroll_page(stack, "Help")
		help.add_child(keys_list)
		help.add_child(_button("Back", toggle_help, 15, 36))
	_ui = frame
	_show_page("Tiles")
	_set_status(tool_note(tool))


# --- Hints ----------------------------------------------------------------------------

## Names on the tool buttons where the tool's own is unclear.
const TOOL_NAMES := {"edges": "Rails", "ball": "Test ball"}
## What each tool does, in words that hold for the trigger and the mouse.
const TOOL_NOTES := {
	"paint": "Pick a tile or object below, then drag to lay tiles or press to place one object. Tiles join up by themselves.",
	"erase": "Drag over tiles, small floor or objects to take them away.",
	"edges": "Press on a tile's edge to put up its rail or take it down. Drag to do several.",
	"wall": "Draw a line for a smooth curved wall, then drag its handles to bend it.",
	"snow": "Drag to lay fresh snow. Start on snow to clear it.",
	"slope": "Grab a point of the small floor and pull it up or down.",
	"raise": "Hold over the floor to raise it, or pick Lower to sink it.",
	"smooth": "Hold over bumps or stepped edges to even them out.",
	"flatten": "Drag from a spot to bring everything you pass to its height.",
	"ramp": "Drag from one height to another for an even slope between them.",
	"shape": "Draw an outline, then fill it with floor, wall it, or pull it up into a hill.",
	"select": "Drag a box, then move, copy, mirror or delete what is in it, or save it as a piece.",
	"ball": "Drop or flick a ball on the model to see how it rolls.",
}
## What the less obvious objects do.
const OBJECT_NOTES := {
	"slime": "Marks a circle round itself. A ball resting there loses a heart.",
	"caster": "Marks a circle round the healthiest golfer's ball. Move out of it with your next putt.",
	"patroller": "Slides along a track and marks it. Set the track's length below.",
	"shield_wall": "Blocks the lane and shoves back balls that rest in front of it.",
	"troll_bowler": "Rolls a boulder down a straight lane every other round.",
	"bellows_dwarf": "Puffs air that rolls a resting ball away from him. No hearts lost.",
	"snowman": "Lobs a snowball over walls towards the nearest ball, and leaves snow.",
	"nutcracker": "Only falls when hit from behind. Marks a short cone in front.",
	"door_slammer": "Slams his door on a ball rolling close by.",
	"present_lad": "An enemy hiding in a present. Put a few plain presents round him.",
	"present": "A plain present, to hide the Lad among.",
	"heal_spot": "Gives a heart back to a ball that rests here.",
	"mead_horn": "Heals the golfer who reaches it.",
	"brazier": "Heals everyone.",
	"lantern": "Lights when a ball rolls past, then heals inside its ring.",
	"gate": "Opens and shuts on a beat. Set it below.",
	"sliding_wall": "Slides back and forth. Set its speed and travel below.",
	"piston": "Pushes out and back on a beat. Set it below.",
	"hammer": "Drops on the lane on a beat and bats a ball under it on.",
	"belt": "Carries the ball the way it is turned.",
	"wind": "Pushes a rolling ball the way it is turned.",
	"pipe": "Place the mouth, then the spot where the ball comes out.",
	"plank": "A board to roll over. With free height it bridges a gap.",
	"kicker": "A small jump.",
	"cup": "The hole's cup, free of the grid.",
	"tee_spot": "The tee, free of the grid. It replaces the one there is.",
}
const VR_HELP := """Right hand:
Trigger  use the tool, or press a button here
Grip  pick up a tile, object or the selection
Stick  turn left and right, height up and down (brush tools: size)
B  next tool
A  play at life size
Left hand:
X  undo
Y  redo
Moving the model:
Grip on nothing  slide the hole
Both grips  zoom and turn; let go at life size to play"""


func tool_note(t: String) -> String:
	return TOOL_NOTES.get(t, "")


## The note for a tile or object: what it does, else its name.
func brush_note(key: String) -> String:
	return "%s: %s" % [brush_label(key), OBJECT_NOTES[key]] if OBJECT_NOTES.has(key) else ""


## Show a hint while the pointer is on something; `_hint_off` puts back what
## the note said.
func _hint(note: Callable) -> void:
	var text: String = note.call()
	if text != "":
		_status.text = text


func _hint_off() -> void:
	_status.text = _said


## A new tool says what it does.
func set_tool(t: String) -> void:
	var changed := t != tool
	super(t)
	if changed:
		_set_status(tool_note(t))


## VR: the controls as a page of the panel (the desktop has its own board).
func toggle_help() -> void:
	if not _pages.has("Help"):
		return
	if (_pages["Help"] as Control).visible:
		_show_page(_help_back)
		return
	for k in _pages:
		if (_pages[k] as Control).visible:
			_help_back = k
	_show_page("Help")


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
		var own := ChapterDef.owning(path)
		_set_status("Press Sure? to delete %s for good.%s" % [path.get_file(), "" if own.is_empty() else
				" It is hole %d of %s, which would be left empty." % [(own.chapter as ChapterDef).random_holes + int(own.slot) + 1, (own.chapter as ChapterDef).title]])
		return false
	_delete_armed = ""
	var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if err != OK:
		_set_status("Could not delete %s (error %d)." % [path.get_file(), err])
		return false
	if edit.path == path:
		edit.path = ""   # the hole stays open; Save writes a new file
		edit.dirty = true
		refresh_slot()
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
	guard_unsaved(func():
		set_hole(HoleEdit.blank())
		_show_page("Hole")
		_set_status("New hole."))


# --- Unsaved changes, chapter slots ------------------------------------------------

## Run `then`, asking first when the hole has unsaved changes: save them,
## drop them, or stay (New, Generate, Open and the map all replace the hole,
## and undo cannot bring the old one back).
func guard_unsaved(then: Callable, text := "", drop := "") -> void:
	if not edit.dirty:
		then.call()
		return
	_ask_label.text = text if text != "" else "\"%s\" has changes that are not saved." % edit.hole.hole_name
	for c in _ask_row.get_children():
		c.queue_free()
	_ask_row.add_child(_button("Save, then go on", func():
		if save_hole().ok:
			then.call()
			_leave_ask()
		else:
			_show_page("Hole"), 18, 46))
	_ask_row.add_child(_button(drop if drop != "" else "Throw the changes away", func():
		then.call()
		_leave_ask(), 18, 46))
	_ask_row.add_child(_button("Stay here", func(): _show_page("Hole"), 18, 46))
	_show_page("Ask")


func _leave_ask() -> void:
	if (_pages["Ask"] as Control).visible:
		_show_page("Hole")


func open_slots() -> void:
	if not slot_info.is_empty():
		var all := ChapterDef.all()
		for i in all.size():
			if all[i].id == (slot_info.chapter as ChapterDef).id:
				_slot_chapter = i
	_show_page("Slots")


func _fill_slots() -> void:
	for c in _slot_list.get_children():
		c.queue_free()
	var all := ChapterDef.all()
	if all.is_empty():
		_slot_list.add_child(UIStyle.label("No chapters yet.", 15, UIStyle.MUTED))
		return
	_slot_chapter = posmod(_slot_chapter, all.size())
	var def := all[_slot_chapter]
	var head := HBoxContainer.new()
	var title := UIStyle.label(def.label(_slot_chapter + 1), 16, UIStyle.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true
	head.add_child(title)
	if all.size() > 1:
		head.add_child(_button("<", func(): _slot_chapter -= 1; _fill_slots(), 15, 32))
		head.add_child(_button(">", func(): _slot_chapter += 1; _fill_slots(), 15, 32))
	_slot_list.add_child(head)
	_slot_list.add_child(UIStyle.label("Pick this hole's number. It is saved first.", 13, UIStyle.MUTED))
	for k in def.holes.size():
		var mine := edit.path != "" and def.holes[k] == edit.path
		var h := HoleData.load_json(def.holes[k]) if def.holes[k] != "" and FileAccess.file_exists(def.holes[k]) else null
		var name := edit.hole.hole_name if mine else (h.hole_name if h else "(empty)")
		var b := _button("%d   %s%s" % [def.random_holes + k + 1, name, "   (this hole: centre it on its terrace)" if mine and def.course != "" else ("   (this hole)" if mine else "")],
				func():
					if use_in_slot(def, k):
						_show_page("Hole"), 14, 32)
		b.clip_text = true
		if mine:
			b.add_theme_color_override("font_color", UIStyle.GOLD)
		_slot_list.add_child(b)
	_slot_list.add_child(_button("Back", func(): _show_page("Hole"), 14, 34))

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
const PALETTE_LABELS := {"hammer": "Trip hammer", "belt": "Conveyor", "plaza": "Floor", "fine": "Small floor", "deck": "Bridge", "room_cup": "Cup", "tee_spot": "Tee", "corner": "Corner bank", "room_mound": "Floor with mound", "wind": "Wind lane"}


static func palette_tiles() -> Array:
	var out := PALETTE_ORDER.duplicate()
	for id in TileCatalog.ids():
		if not id in out and not id in HIDDEN_TILES:
			out.append(id)
	return out


## Palette categories (Casey, 2026-12-03: easier to browse). A tile or
## object in no list goes in the first category.
const TILE_GROUPS := {
	"Floor": ["plaza", "fine", "deck", "tee", "room_cup"],
	"Walls": ["corner", "curve", "bend", "diagonal", "doorway", "split", "chicane", "funnel"],
	"Slopes": ["ramp", "ramp_gentle", "ledge", "hill_e", "hill_w", "hill_both", "camber", "crown", "hump", "rollers", "mound", "dip", "room_mound", "room_dip", "bowl", "knoll", "basin"],
	"Hazards": ["gap", "half_gap", "pit", "side_pit", "crumble"],
}
const OBJECT_GROUPS := {
	"Props": ["block", "pillar", "rock", "low_wall", "kicker", "cup", "tee_spot", "pipe", "plank", "barrel", "crate", "anvil", "urn", "coffin"],
	"Moving": ["gate", "sliding_wall", "piston", "hammer", "belt", "wind"],
	"Enemies": ["slime", "caster", "patroller", "shield_wall", "troll_bowler", "bellows_dwarf", "snowman", "nutcracker", "door_slammer", "present_lad", "present"],
	"Items": ["heal_spot", "mead_horn", "brazier", "lantern"],
	"Decor": ["torch", "candles", "skull", "bones", "skeleton", "crypt_niche", "bridge"],
}
const ICON_BUTTON := Vector2(98, 80)
## Settings buttons shown per part kind (others: all).
const PART_BUTTONS := {"pipe": ["Slower", "Faster", "Narrower", "Wider"], "patroller": ["Shorter", "Longer"],
		"belt": ["Slower", "Faster", "Shorter", "Longer", "Narrower", "Wider"],
		"wind": ["Slower", "Faster", "Shorter", "Longer", "Narrower", "Wider"]}


## Which category a tile or object is listed under.
static func group_of(key: String) -> String:
	var groups: Dictionary = OBJECT_GROUPS if HoleEdit.OBJECTS.has(key) else TILE_GROUPS
	for g in groups:
		if key in groups[g]:
			return g
	return groups.keys()[0]


## The palette's name for a tile or object.
static func brush_label(key: String) -> String:
	if PALETTE_LABELS.has(key):
		return PALETTE_LABELS[key]
	if TileCatalog.has(key):
		return TileCatalog.get_def(key).get("name", key)
	return String(key).capitalize()


## A scrolling grid of picture buttons, four across.
func _icon_grid(page: VBoxContainer, min_h := 60) -> GridContainer:
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size = Vector2(0, min_h)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(sc)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	sc.add_child(grid)
	return grid


func _brush_button(key: String, label: String) -> Button:
	var b := _button(label, func(): set_brush(key), 12, int(ICON_BUTTON.y))
	b.custom_minimum_size.x = ICON_BUTTON.x
	b.toggle_mode = true
	b.clip_text = true
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.mouse_entered.connect(func(): _hover_brush = key; _show_pick_name(); _hint(brush_note.bind(key)))
	b.mouse_exited.connect(func():
		if _hover_brush == key:
			_hover_brush = ""
			_show_pick_name()
			_hint_off())
	_brush_buttons[key] = b
	return b


## Picking a brush (from code too) shows its category.
func set_brush(b: String) -> void:
	if HoleEdit.OBJECTS.has(b):
		_obj_cat = group_of(b)
	else:
		_tile_cat = group_of(b)
	super(b)
	var note := brush_note(b)
	_set_status(note if note != "" else tool_note("paint"))


## A rendered picture arrived: the button shows it instead of its name.
func _set_icon(key: String, tex: Texture2D) -> void:
	var b: Button = _brush_buttons.get(key)
	if b == null or not is_instance_valid(b):
		return
	b.icon = tex
	b.text = ""
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", int(ICON_BUTTON.y) - 8)


## The name line over the grid: what the pointer is over, else the brush.
func _show_pick_name() -> void:
	var key := _hover_brush if _hover_brush != "" else brush
	var txt := brush_label(key)
	if small_tiles and TileCatalog.has(key) and SmallTiles.has_small(key):
		txt += "  (small)"
	if _tile_name:
		_tile_name.text = txt if not HoleEdit.OBJECTS.has(key) else brush_label(brush)
	if _obj_name:
		_obj_name.text = txt if HoleEdit.OBJECTS.has(key) else (brush_label(brush) if HoleEdit.OBJECTS.has(brush) else "")


func _button(text: String, cb: Callable, size := 16, height := 40) -> Button:
	var b := UIStyle.button(text, size, height)
	# Deferred: the press arrives while the pointer is still feeding the panel.
	if cb.is_valid():
		b.pressed.connect(cb, CONNECT_DEFERRED)
	return b


## Buttons side by side, sharing the width.
func _row(page: Control, buttons: Array) -> void:
	var r := HBoxContainer.new()
	for b: Button in buttons:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(b)
	page.add_child(r)


func _section(page: Control, title: String) -> void:
	page.add_child(UIStyle.title(title, 18))


## A square - or + button.
func _step(sign: String, cb: Callable) -> Button:
	var b := _button(sign, cb, 16, 34)
	b.custom_minimum_size.x = 34
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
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
	_refresh_tabs()
	if name == "Open":
		_fill_open_list()
	elif name == "Pieces":
		_fill_piece_list()
	elif name == "Slots":
		_fill_slots()


func _refresh_tabs() -> void:
	for k in _tab_buttons:
		var on: bool = (_pages[k] as Control).visible
		if _pages.has("Name") and (_pages["Name"] as Control).visible:
			on = k == ("Pieces" if _name_target == "piece" else "Hole")
		elif (_pages["Slots"] as Control).visible or (_pages["Ask"] as Control).visible:
			on = k == "Hole"
		(_tab_buttons[k] as Button).button_pressed = on


func _fill_piece_list() -> void:
	for c in _piece_list.get_children():
		c.queue_free()
	_piece_buttons.clear()
	var all := SetPiece.list_all()
	if all.is_empty():
		_piece_list.add_child(UIStyle.label("No set pieces yet. Select part of a hole and press Save piece.", 14, UIStyle.MUTED, true))
	var keys := []
	var last_theme := ""
	all.sort_custom(func(a: SetPiece, b: SetPiece): return a.theme < b.theme)
	if _piece_sel != null and not all.any(func(p2): return p2.path == _piece_sel.path):
		_piece_sel = null
	if _piece_sel == null and not all.is_empty():
		_piece_sel = all[0]
	elif _piece_sel != null:
		for p2 in all:
			if p2.path == _piece_sel.path:
				_piece_sel = p2
	for sp in all:
		if sp.theme != last_theme:
			last_theme = sp.theme
			_piece_list.add_child(UIStyle.title("%s pieces" % sp.theme.capitalize(), 17))
		# One row: the piece's picture (press to place it), its name, whether
		# the random generator may use it, delete.
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var pic := _button(sp.name.substr(0, 10), place_piece.bind(sp), 12, 64)
		pic.custom_minimum_size.x = 80
		pic.clip_text = true
		pic.tooltip_text = "Place"
		row.add_child(pic)
		var key := "piece:" + sp.path
		_piece_buttons[key] = pic
		keys.append(key)
		var label := _button(sp.name, func(): _piece_sel = sp; _try_results = []; _refresh_ui(), 14, 34)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.clip_text = true
		label.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(label)
		var rnd := _button("Random", Callable(), 13, 34)
		rnd.toggle_mode = true
		rnd.button_pressed = sp.random_ok
		rnd.tooltip_text = "Let the random generator use this piece"
		rnd.pressed.connect(toggle_piece_random.bind(sp, rnd), CONNECT_DEFERRED)
		row.add_child(rnd)
		var del := _button("Delete", Callable(), 13, 34)
		del.pressed.connect(delete_piece.bind(sp, del), CONNECT_DEFERRED)
		row.add_child(del)
		_piece_list.add_child(row)
	PaletteIcons.request(self, keys, func(k: String, tex: Texture2D):
		var b: Button = _piece_buttons.get(k)
		if b and is_instance_valid(b):
			b.icon = tex
			b.text = ""
			b.expand_icon = true
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER)


var _open_numbers := {}             # hole path -> its number in a chapter


func _fill_open_list() -> void:
	for c in _open_list.get_children():
		c.queue_free()
	var menu_script := preload("res://scripts/hole_menu.gd")
	# Chapter holes show their number.
	_open_numbers.clear()
	for def in ChapterDef.all():
		for k in def.holes.size():
			_open_numbers[def.holes[k]] = def.random_holes + k + 1
	var loose: Array = []
	var by_path := {}
	for e in menu_script.list_holes():
		if _open_numbers.has(e.path):
			by_path[e.path] = e
		else:
			loose.append(e)
	# The chapters first, in playing order; the test holes are the last thing
	# one looks for.
	var sections: Array = []
	var all := ChapterDef.all()
	for i in all.size():
		var mine := (all[i].holes as Array).filter(func(p): return by_path.has(p)).map(func(p): return by_path[p])
		if not mine.is_empty():
			sections.append({"title": all[i].label(i + 1), "entries": mine})
	var rest: Array = menu_script.group_holes(loose)
	sections.append_array(rest.filter(func(s): return not String(s.title).begins_with("Built-in")))
	sections.append_array(rest.filter(func(s): return String(s.title).begins_with("Built-in")))
	for sec in sections:
		# Folded, but for the one with the hole that is open now.
		var title := String(sec.title)
		var out: bool = _open_folds.get(title, (sec.entries as Array).any(func(e): return e.path == edit.path))
		var h := _button("%s  %s   (%d)" % ["▼" if out else "▶", title, sec.entries.size()], func():
			_open_folds[title] = not out
			_fill_open_list(), 15, 34)
		h.clip_text = true
		h.add_theme_color_override("font_color", UIStyle.GOLD)
		_open_list.add_child(h)
		if out:
			for e in sec.entries:
				_add_open_row(e)


## A hole: press its name to edit it, Copy to start from it.
func _add_open_row(e: Dictionary) -> void:
	var row := HBoxContainer.new()
	var pad := Control.new()
	pad.custom_minimum_size.x = 8
	row.add_child(pad)
	var number := int(_open_numbers.get(e.path, 0))
	var here: bool = e.path == edit.path
	var path: String = e.path
	var open := _button(("%d  " % number if number > 0 else "") + (e.hole as HoleData).hole_name + ("  (open)" if here else ""),
			func(): guard_unsaved(open_hole.bind(path, false)), 14, 34)
	open.tooltip_text = "Edit this hole"
	open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open.clip_text = true
	if here:
		open.add_theme_color_override("font_color", UIStyle.GOLD)
	row.add_child(open)
	var copy := _button("Copy", func(): guard_unsaved(open_hole.bind(path, true)), 13, 34)
	copy.tooltip_text = "Start a new hole from this one"
	row.add_child(copy)
	var del := _button("Delete", Callable(), 13, 34)
	del.pressed.connect(delete_hole_file.bind(path, del), CONNECT_DEFERRED)
	row.add_child(del)
	_open_list.add_child(row)


func _set_status(text: String) -> void:
	_said = text
	if _status:
		_status.text = text


func _refresh_ui() -> void:
	if _ui == null:
		return
	for k in _brush_buttons:
		var bb := _brush_buttons[k] as Button
		bb.button_pressed = k == brush
		bb.visible = group_of(k) == (_obj_cat if HoleEdit.OBJECTS.has(k) else _tile_cat)
		# Small mode: tiles with no small version are dimmed (they place as normal).
		bb.modulate = Color(1, 1, 1, 0.45) if small_tiles and TileCatalog.has(k) and not SmallTiles.has_small(k) else Color.WHITE
	for k in _cat_buttons:
		(_cat_buttons[k] as Button).button_pressed = k == "t:" + _tile_cat or k == "o:" + _obj_cat
	_refresh_tabs()
	if _small_button:
		_small_button.button_pressed = small_tiles
	_show_pick_name()
	for k in _tool_buttons:
		(_tool_buttons[k] as Button).button_pressed = k == tool
	_snap_button.button_pressed = snap
	if _free_button:
		_free_button.button_pressed = free_height
	_par_label.text = "  Par %d  " % edit.hole.par
	if _scenery_button:
		_scenery_button.text = "Scenery when played alone: %s" % Scenery.display_name(edit.hole.scenery)
	if _clear_button:
		_clear_button.text = {"either": "Clear: hole out or knock every enemy over",
				"sealed": "Clear: cup sealed until every enemy is down"}.get(edit.hole.clear, "Clear: hole out")
	if _part_box:
		var ps := part_summary()
		_part_box.visible = ps != ""
		_part_label.text = ps
		# Only the buttons that do something for this kind of part.
		var kind: String = current_part().get("type", "")
		var keep: Array = PART_BUTTONS.get(kind, [])
		for pair in _part_buttons:
			(pair[1] as Button).visible = keep.is_empty() or pair[0] in keep
	if _title_label:
		_title_label.text = edit.hole.hole_name
		# As wide as the name, up to where the serpent still fits.
		_title_label.custom_minimum_size.x = minf(280.0, UIStyle.title_font().get_string_size(edit.hole.hole_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x + 2.0)
	if _undo_button:
		_undo_button.disabled = not edit.can_undo()
		_redo_button.disabled = not edit.can_redo()
	if _save_button:
		_save_button.text = "Save *" if edit.dirty else "Save"
	if _slot_button:
		_slot_button.text = "Use in a chapter..." if slot_info.is_empty() else "Hole %d of %s" % [hole_number(), (slot_info.chapter as ChapterDef).title]
	if _sel_row:
		_sel_row.visible = has_selection and (_carried.is_empty() or not _carried.kind in ["group", "stamp"])
	if _carry_row:
		_carry_row.visible = not _carried.is_empty() and _carried.kind in ["group", "stamp"]
	if _paste_button:
		_paste_button.disabled = _clipboard.is_empty()
	if _folder_button:
		_folder_button.text = "Folder: %s" % save_folder.capitalize()
	if _name_folder_button:
		_name_folder_button.text = "Folder: %s" % save_folder.capitalize()
		_name_folder_button.visible = _name_target == "piece"
	if _piece_box:
		var sp := _piece_sel
		_piece_box.visible = sp != null
		if sp:
			_piece_title.text = sp.name
			_piece_diff.text = " %d " % sp.difficulty.x
			_piece_diff_max.text = " %d " % sp.difficulty.y
			_piece_combat.button_pressed = sp.combat
			_piece_theme.text = sp.theme.capitalize()
			_piece_size.text = sp.size_class().capitalize()
			_try_button.disabled = _trying
			_try_button.text = "Trying..." if _trying else "Try in generator"
			for i in _try_play.size():
				(_try_play[i] as Button).visible = i < _try_results.size() and _try_results[i].hole != null
	if _raise_row:
		_raise_row.visible = tool == "raise"
		_raise_button.button_pressed = not raise_down
		_lower_button.button_pressed = raise_down
	if _smooth_row:
		_smooth_row.visible = tool == "smooth"
		_smooth_heights_button.text = "Heights: %s" % ("on" if smooth_heights else "off")
		_smooth_edges_button.text = "Round edges: %s" % ("on" if smooth_edges else "off")
	if _wall_row:
		var ws := wall_summary()
		_wall_row.visible = tool == "wall" and ws != ""
		_wall_label.text = ws
		_wall_loop_button.button_pressed = CurveWall.is_closed(current_wall()) if ws != "" else false
		var is_edge := CurveWall.is_edge(current_wall())
		for pair in _wall_buttons:
			(pair[1] as Button).visible = not is_edge or pair[0] in ["- Point", "Delete"]
		var side := CurveWall.bank_side(current_wall())
		_wall_bank_button.text = "Bank" if side == 0 else ("Flip" if side == CurveWall.auto_bank_side(current_wall()) else "Flat")
		for pair in _wall_buttons:
			if pair[0] == "Thinner" or pair[0] == "Thicker":
				(pair[1] as Button).text = ({"Thinner": "Narrower", "Thicker": "Wider"} if side != 0 else {"Thinner": "Thinner", "Thicker": "Thicker"})[pair[0]]
	if _shape_row:
		_shape_row.visible = tool == "shape" and shape.size() >= 3
		_dome_button.text = "Top: dome" if shape_dome else "Top: flat"
		_round_button.text = "Edge: round" if round_fill else "Edge: stepped"
	_gen_label.text = " Level %d " % _gen_difficulty
	if status_label:
		var what: String = brush_label(brush) + (" (small)" if is_small_brush() else "")
		# The hole check is the slow part of this (tens of ms on a big sculpted
		# hole), so it runs at most a few times a second, not every change.
		var now := Time.get_ticks_msec()
		if _report_line == "" or now - _report_time > 300:
			var report := HoleValidator.check(edit.hole, false)
			_report_line = "Ready to play" if report.ok else "Not playable yet: %s" % report.errors[0]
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
		if is_small_brush():
			how = "turn %d° · height %s m" % [rotation_deg, snappedf(fine_height(), 0.001)]
		if tool in ["slope", "smooth", "flatten", "raise"]:
			how = "radius %s m%s" % [slope_radius, " · snap 5 cm" if snap and tool != "raise" else ""]
			if tool == "raise":
				how += " · lowering" if raise_down else " · raising"
		elif tool == "snow":
			how = "size %d · drag to lay fresh snow, start on snow to clear it" % fine_size
		elif tool == "ramp":
			how = "width %s m · drag from one height to another" % maxf(slope_radius * 2.0, 0.5)
		elif tool == "wall":
			how = "draw a line, drag the handles"
		elif tool == "shape":
			how = ("dome" if shape_dome else "flat top, skirt %s m" % slope_radius) + (" · fill height %s m" % snappedf(fine_height(), 0.001))
		if tool == "paint":
			how = "%s · %s" % [what, how]
		elif tool in ["erase", "edges", "select", "ball"]:
			how = ""
		status_label.text = "%s%s · scale 1:%d%s\n%s" % [
			TOOL_NAMES.get(tool, tool.capitalize()), " · " + how if how != "" else "", roundi(1.0 / table_scale()),
			" · not saved" if edit.dirty else "",
			_report_line + ("" if cells_past == 0 else "  ·  %d %s past its terrace" % [cells_past, "square" if cells_past == 1 else "squares"])]
