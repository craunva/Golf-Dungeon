class_name KeyList
extends VBoxContainer
## The controls as rows: the key on a little cream cap, then what it does.
## `text` holds one control a line, "key  what it does" (two spaces between);
## a line without a key runs across, one ending in ":" is a section's title.

var text := "":
	set(v):
		if v != text:
			text = v
			_fill()


func _init() -> void:
	add_theme_constant_override("separation", 5)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _fill() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	for line in text.split("\n"):
		if line.strip_edges().is_empty():
			continue
		var cut := line.split("  ", false, 1)
		if cut.size() < 2:
			add_child(UIStyle.title(line.trim_suffix(":"), 18) if line.ends_with(":") else UIStyle.label(line, 14, UIStyle.MUTED, true))
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var side := HBoxContainer.new()
		side.custom_minimum_size = Vector2(150, 0)
		side.alignment = BoxContainer.ALIGNMENT_END
		side.mouse_filter = Control.MOUSE_FILTER_IGNORE
		side.add_child(_cap(cut[0].strip_edges()))
		row.add_child(side)
		var what := UIStyle.label(cut[1].strip_edges(), 15, UIStyle.TEXT, true)
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(what)
		add_child(row)


static func _cap(key: String) -> PanelContainer:
	var cap := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UIStyle.CAP
	sb.border_color = UIStyle.CAP_EDGE
	if UIStyle.look == "oak":
		sb.set_border_width_all(1)
	else:
		sb.border_width_bottom = 3
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_bottom = 3
	cap.add_theme_stylebox_override("panel", sb)
	cap.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cap.add_child(UIStyle.label(key, 13, UIStyle.CAP_TEXT))
	return cap
