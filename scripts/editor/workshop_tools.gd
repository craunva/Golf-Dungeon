extends "res://scripts/editor/workshop_ball.gd"
## Hole workshop, layer 3 of 5: what the tools do (paint, erase, edges, select,
## slope, shape, smooth, flatten), carrying, the cursor and ghosts, zoom and
## pan, play at life size, save, open and generate. Input-free: VR and
## desktop input (workshop.gd) both call into this. See workshop_base.gd.

const ChapterMap := preload("res://scripts/editor/chapter_map.gd")

# --- Tool actions (shared by VR and desktop) -------------------------------------------

func is_object_brush() -> bool:
	return HoleEdit.OBJECTS.has(brush)


func is_fine_brush() -> bool:
	return brush == FINE_BRUSH or brush == DECK_BRUSH


## A tile brush that puts down small tiles right now.
func is_small_brush() -> bool:
	return small_tiles and SmallTiles.has_small(brush)


## Fine grid point a small tile's centre goes on, nearest a hole point.
static func small_at(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / Sculpt.Q), roundi(p.z / Sculpt.Q))


func set_small_tiles(on: bool) -> void:
	if on and not small_tiles:
		fine_level = layer * 4   # start level with the tiles, like Small floor
	small_tiles = on
	_ghost_key = ""
	_refresh_ui()


## The layer the brush paints: 0 small floor, 1 bridge decks.
func brush_layer() -> int:
	return 1 if brush == DECK_BRUSH else 0


## The small-floor layer at a point whose floor is nearest the tip's height
## (so pointing at a bridge edits the bridge, below it the floor). 0 if none.
func layer_at(p: Vector3) -> int:
	var c := Sculpt.fine_of(Vector2(p.x, p.z))
	var best := 0
	var best_d := INF
	for l in edit.layers_at(c):
		var h := edit.get_sculpt(l).height_at(Vector2(p.x, p.z))
		if is_nan(h):
			var q: Dictionary = edit.hole.sculpt[edit.square_index(c, l)]
			h = float((q.h as Array).max())
		if absf(h - p.y) < best_d:
			best_d = absf(h - p.y)
			best = l
	return best


func fine_height() -> float:
	return fine_level * FINE_STEP


## The fine squares the Small floor brush covers around a point.
func fine_block(p: Vector3) -> Array[Vector2i]:
	var c := Sculpt.fine_of(Vector2(p.x, p.z))
	var lo := c - Vector2i.ONE * ((fine_size - 1) / 2)
	var out: Array[Vector2i] = []
	for z in fine_size:
		for x in fine_size:
			out.append(lo + Vector2i(x, z))
	return out


## The tool's action at a hole-space point. `first` is true on the press
## (objects and edges act once per press; paint and erase act along a drag).
func tool_at(p: Vector3, first: bool) -> bool:
	var cell := cell_of(p)
	match tool:
		"paint":
			if is_object_brush():
				if not first:
					return false
				if brush == "pipe" and _pipe_pending >= 0:
					return set_pipe_exit_at(p)
				if brush == "cup":
					var cxz := HoleEdit.snap_xz(Vector2(p.x, p.z)) if snap else Vector2(p.x, p.z)
					var why := edit.cup_spot_problem(cxz)
					if why != "":
						_set_status(why)
						return false
				var placed := edit.place_object(brush, Vector2(p.x, p.z), rotation_deg, snap, p.y, free_y_at(p, brush))
				if placed >= 0 and (brush in MovingPart.TYPES or brush in ["patroller", WindField.TYPE, WindField.BELT]):
					part_index = placed
				if placed >= 0 and brush == "pipe":
					_pipe_pending = placed
					_set_status("Pipe mouth placed. Now point where the ball comes out and pull the trigger.")
				return placed >= 0
			if is_small_brush():
				# One on the press, then one each time the drag has moved a
				# whole small tile on, so a drag lays a lane.
				var at := small_at(p)
				if not first and maxi(absi(at.x - _small_last.x), absi(at.y - _small_last.y)) < 4:
					return false
				if edit.place_small(brush, at, snappedi(rotation_deg, 90), fine_height(), 0):
					_small_last = at
					return true
				if first:
					_set_status("No room for a small tile there.")
				return false
			if is_fine_brush():
				var block := fine_block(p)
				var done := edit.paint_squares(block, fine_height(), brush_layer())
				if not done and not edit.headroom_ok(block[0], fine_height(), fine_height(), brush_layer()):
					_set_status("Not enough room: a bridge needs %d cm clear under it." % roundi(Sculpt.HEADROOM * 100))
				return done
			if edit.tile_at(cell) >= 0:
				return false
			return edit.place_tile(brush, cell.x, layer, cell.y, snappedi(rotation_deg, 90))
		"erase":
			var o := edit.object_near(Vector2(p.x, p.z), 0.35)
			if o >= 0:
				return edit.remove_object(o)
			# Small floor first (with the brush size), then the tile.
			if not edit.layers_at(Sculpt.fine_of(Vector2(p.x, p.z))).is_empty():
				return edit.erase_squares(fine_block(p), layer_at(p))
			return edit.erase_at(cell)
		"slope":
			if first:
				return slope_grab(p)
			return slope_pull(p.y)
		"flatten", "smooth":
			var xz := Vector2(p.x, p.z)
			if first:
				_brush_layer = layer_at(p)
				if edit.square_index(Sculpt.fine_of(xz), _brush_layer) < 0 and tool == "flatten":
					return false
				_brushing = true
				var vm := edit.vertex_map(xz, 0.0, _brush_layer)
				var nv := nearest_vertex(p)
				_flat_target = edit._vertex_height(vm[nv]) if vm.has(nv) else edit.get_sculpt(_brush_layer).height_at(xz)
				if snap:
					_flat_target = snappedf(_flat_target, SLOPE_SNAP)
				_set_status("Flatten to %s m" % snappedf(_flat_target, 0.001) if tool == "flatten" else "Smoothing")
			if not _brushing:
				return false
			if tool == "flatten":
				return edit.flatten_step(xz, slope_radius, _flat_target, _brush_layer)
			var did := false
			if smooth_heights:
				did = edit.smooth_step(xz, slope_radius, 0.25, _brush_layer, true) or did
			if smooth_edges:
				did = edit.smooth_edges_step(xz, slope_radius, _brush_layer) or did
			return did
		"shape":
			if first:
				if shape.size() >= 3 and Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), shape):
					return shape_grab(p)
				_drawing = true
				_draw_points = PackedVector2Array([Vector2(p.x, p.z)])
				_draw_y = p.y
				_draw_shape_line(_draw_points, false)
				return true
			if _drawing:
				_draw_points.append(Vector2(p.x, p.z))
				_draw_shape_line(_draw_points, false)
				return true
			return slope_pull(p.y)
		"wall":
			return wall_at(p, first)
		"raise":
			var rxz := Vector2(p.x, p.z)
			var now := Time.get_ticks_msec()
			if first:
				_brushing = true
				_brush_layer = layer_at(p)
				_raise_last = now
				return false
			if not _brushing:
				return false
			var dt := clampf((now - _raise_last) / 1000.0, 0.0, 0.05)
			_raise_last = now
			if dt <= 0.0:
				return false
			return edit.raise_step(rxz, slope_radius, RAISE_SPEED * dt * (-1.0 if raise_down else 1.0), _brush_layer)
		"ramp":
			if first:
				var fy := edit.get_layout().floor_at(Vector2(p.x, p.z))
				_ramp = {"a": Vector2(p.x, p.z), "ha": p.y if is_nan(fy) else fy, "layer": layer_at(p)}
				_set_status("Ramp from %s m: drag to where it ends and let go." % snappedf(float(_ramp.ha), 0.01))
				return true
			if not _ramp.is_empty():
				_ramp.b = Vector2(p.x, p.z)
				_draw_ramp_line(p)
			return true
		"select":
			if first:
				_sel_start = cell
				_selecting = true
			if _selecting:
				set_selection(_sel_start, cell)
			return true
		"ball":
			if first:
				ball_grab(p)
			else:
				ball_hold(p)
			return true
		"edges":
			# Over small floor: draw rails. The press decides whether this
			# drag places rails or rubs them out; the drag then does the same
			# to every square edge it passes.
			var fl := layer_at(p)
			var fe := edit.nearest_fine_edge(Vector2(p.x, p.z), fl)
			if edit.square_index(fe.cell, fl) >= 0:
				if first:
					var st: Variant = edit.fine_edge_railed(fe.cell, fe.d, fl)
					_rail_mode = st != true
				return edit.set_fine_rail(fe.cell, fe.d, _rail_mode, fl)
			if not first:
				return false
			var e := HoleEdit.nearest_edge(Vector2(p.x, p.z))
			return edit.toggle_edge(e.cell.x, e.cell.y, e.d)
		"snow":
			# Fresh snow on the fine grid, with the brush size. The press
			# decides whether this drag lays snow or clears it.
			if first:
				_snow_mode = not edit.snow_at(Sculpt.fine_of(Vector2(p.x, p.z)))
			return edit.paint_snow(fine_block(p), _snow_mode)
	return false


## One trigger drag = one undo step.
func begin_stroke() -> void:
	_small_last = Vector2i(1 << 30, 0)
	edit.begin_stroke()


func end_stroke() -> void:
	edit.end_stroke()
	_autosave()


## Pick up the tile or object at a world point. Returns true if something is
## now carried by `hand`.
func pick_up(world: Vector3, hand: String) -> bool:
	if not _carried.is_empty():
		return false
	# Inside the selection: carry the whole selection.
	var at := cell_of(hole_point(world))
	if has_selection and in_selection(at):
		var clip := edit.lift_selection(edit.select_box(sel_lo, sel_hi), at)
		if not clip.is_empty():
			_clip_serial += 1
			_carried = {"kind": "group", "clip": clip, "hand": hand, "dy": 0, "anchor": at, "serial": _clip_serial}
			# Where in its cell it was grabbed, so a small floor piece does not
			# jump when it starts moving on the fine grid.
			_carried.grab = Sculpt.fine_of(Vector2(hole_point(world).x, hole_point(world).z)) - at * Sculpt.PER_CELL
			_ghost_key = ""
			return true
	var o := grab_object_at(world)
	if o >= 0:
		var obj: Dictionary = edit.hole.objects[o]
		_carried = {"kind": "object", "index": o, "hand": hand, "r": int(obj.r), "type": obj.type}
		if CurveWall.is_wall(obj):
			# Carried by where it was grabbed, not its middle.
			var gp := hole_point(world)
			_carried.off = CurveWall.centre(obj) - Vector2(gp.x, gp.z)
			_carried.params = (obj.params as Dictionary).duplicate(true)
			_carried.r0 = int(obj.r)
			wall_index = o
		_ghost_key = ""
		return true
	var i := grab_tile_at(world)
	if i < 0:
		return false
	var tile: Dictionary = edit.hole.tiles[i]
	var data := edit.lift_tile(i)
	_carried = {"kind": "tile", "data": data, "hand": hand, "r": int(tile.r), "layer": int(tile.y)}
	_ghost_key = ""
	return true


## Put down what is carried at a world point. A tile that does not fit goes
## back where it came from. Returns true if it landed where asked.
func drop_at(world: Vector3) -> bool:
	if _carried.is_empty():
		return false
	var p := hole_point(world)
	var ok := false
	if _carried.kind == "tile":
		var cell := cell_of(p)
		ok = edit.drop_lifted(_carried.data, cell.x, _carried.layer, cell.y, _carried.r)
		if not ok:
			edit.cancel_lift()
	elif _carried.kind == "group":
		var place := clip_place(p)
		var cell: Vector2i = place[0]
		var put: Dictionary = place[1]
		ok = edit.drop_clip(put, cell, _carried.dy)
		if ok:
			# The selection follows what was in it (turned too, if it was).
			var bounds := HoleEdit.clip_bounds(put)
			if not bounds.is_empty():
				set_selection(cell + (bounds[0] as Vector2i), cell + (bounds[1] as Vector2i))
		else:
			edit.cancel_lift()
	elif _carried.kind == "stamp":
		ok = false   # copies are stamped with the trigger; grip just stops
	else:
		var mxz := HoleEdit.snap_xz(Vector2(p.x, p.z)) if snap else Vector2(p.x, p.z)
		var why := edit.cup_spot_problem(mxz) if _carried.type == "cup" else ""
		if why != "":
			_set_status(why)
			ok = false
		else:
			var off: Vector2 = _carried.get("off", Vector2.ZERO)
			ok = edit.move_object(_carried.index, Vector2(p.x, p.z) + off, _carried.r, snap, p.y, free_y_at(p, _carried.type))
			if _carried.type in MovingPart.TYPES or _carried.type in ["patroller", "pipe", WindField.TYPE, WindField.BELT]:
				part_index = _carried.index
	_carried = {}
	_ghost_key = ""
	ghost.visible = false
	return ok


func cancel_carry() -> void:
	if not _carried.is_empty() and _carried.kind in ["tile", "group"]:
		edit.cancel_lift()
	_carried = {}
	_ghost_key = ""
	if ghost:
		ghost.visible = false
	_refresh_ui()


func carrying() -> Dictionary:
	return _carried


## Stick or key turn: the carried piece if any, else the paint brush.
func turn(steps: int) -> void:
	if _carried.is_empty() and tool in ["slope", "shape", "smooth", "flatten", "raise", "ramp"]:
		var i := clampi(SLOPE_RADII.find(slope_radius) - steps, 0, SLOPE_RADII.size() - 1)
		slope_radius = SLOPE_RADII[i]
		_refresh_ui()
		return
	if not _carried.is_empty() and _carried.kind in ["group", "stamp"]:
		# Turn the carried selection or the copy being stamped by 90 degrees.
		_carried.clip = HoleEdit.rotate_clip(_carried.clip, steps)
		_clip_serial += 1
		_carried.serial = _clip_serial
		_ghost_key = ""
		return
	var deg := 90 if (not _carried.is_empty() and _carried.kind == "tile") or not is_object_brush() else int(HoleEdit.SNAP_DEG)
	if _carried.is_empty() and (is_fine_brush() or tool == "snow"):
		var i := clampi(FINE_SIZES.find(fine_size) - steps, 0, FINE_SIZES.size() - 1)
		fine_size = FINE_SIZES[i]
		_refresh_ui()
		return
	if not _carried.is_empty():
		_carried.r = posmod(int(_carried.r) + steps * (90 if _carried.kind == "tile" else int(HoleEdit.SNAP_DEG)), 360)
	else:
		rotation_deg = posmod(rotation_deg + steps * deg, 360)
	_ghost_key = ""
	_refresh_ui()


func raise(steps: int) -> void:
	if not _carried.is_empty() and _carried.kind == "tile":
		_carried.layer = clampi(int(_carried.layer) + steps, -HoleData.MAX_SIZE.y, HoleData.MAX_SIZE.y)
	elif not _carried.is_empty() and _carried.kind in ["group", "stamp"]:
		_carried.dy = clampi(int(_carried.dy) + steps, -HoleData.MAX_SIZE.y, HoleData.MAX_SIZE.y)
	elif is_fine_brush() or is_small_brush():
		fine_level = clampi(fine_level + steps, -HoleData.MAX_SIZE.y * 4, HoleData.MAX_SIZE.y * 4)
	else:
		layer = clampi(layer + steps, -HoleData.MAX_SIZE.y, HoleData.MAX_SIZE.y)
		_build_grid()
	_refresh_ui()


# --- Box select ---------------------------------------------------------------------

func in_selection(c: Vector2i) -> bool:
	return has_selection and c.x >= sel_lo.x and c.x <= sel_hi.x and c.y >= sel_lo.y and c.y <= sel_hi.y


func set_selection(a: Vector2i, b: Vector2i) -> void:
	sel_lo = Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	sel_hi = Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
	has_selection = true
	_update_sel_box()
	_refresh_ui()


func clear_selection() -> void:
	has_selection = false
	_selecting = false
	_update_sel_box()
	_refresh_ui()


func delete_selection() -> bool:
	if not has_selection:
		return false
	var ok := edit.delete_selection(edit.select_box(sel_lo, sel_hi))
	clear_selection()
	return ok


## A copy of the selection (tee left out) follows the right hand; each
## trigger pull stamps one down. Grip or B stops.
func copy_selection() -> bool:
	if not has_selection or not _carried.is_empty():
		return false
	var clip := edit.clip_from(edit.select_box(sel_lo, sel_hi), sel_lo, true)
	_clipboard = clip
	_clip_serial += 1
	_carried = {"kind": "stamp", "clip": clip, "hand": "RightHand", "dy": 0, "serial": _clip_serial}
	_ghost_key = ""
	_set_status("Pull the trigger to stamp copies down. Grip or B stops. Paste brings it back later.")
	_refresh_ui()
	return true


## Pick the last copy up again to stamp more of it.
func paste_clipboard() -> bool:
	if _clipboard.is_empty():
		_set_status("Copy a selection first.")
		return false
	cancel_carry()
	_clip_serial += 1
	_carried = {"kind": "stamp", "clip": _clipboard.duplicate(true), "hand": "RightHand", "dy": 0, "serial": _clip_serial}
	_ghost_key = ""
	_set_status("Pasting: pull the trigger to stamp it down. Grip or B stops.")
	_refresh_ui()
	return true


## Mirror left-right: the copy or selection being carried, else the
## selection where it stands.
func mirror() -> bool:
	if not _carried.is_empty() and _carried.kind in ["group", "stamp"]:
		_carried.clip = HoleEdit.mirror_clip(_carried.clip)
		if _carried.kind == "stamp" and not _clipboard.is_empty():
			_clipboard = _carried.clip
		_clip_serial += 1
		_carried.serial = _clip_serial
		_ghost_key = ""
		_set_status("Mirrored.")
		return true
	if has_selection:
		var ok := edit.mirror_selection(edit.select_box(sel_lo, sel_hi))
		_set_status("Mirrored the selection." if ok else "Nothing to mirror.")
		return ok
	_set_status("Select something (or carry a copy) to mirror it.")
	return false


# --- Moving parts ------------------------------------------------------------------

## The moving part the settings act on, or {} (none, or it was deleted).
func current_part() -> Dictionary:
	if part_index < 0 or part_index >= edit.hole.objects.size():
		return {}
	var o: Dictionary = edit.hole.objects[part_index]
	return o if o.type in MovingPart.TYPES or o.type in ["patroller", "pipe", WindField.TYPE, WindField.BELT] else {}


## One line on the current moving part's settings ("" = none).
func part_summary() -> String:
	var o := current_part()
	if o.is_empty():
		return ""
	if o.type == "patroller":
		return "Patroller: track %d cm (Shorter / Longer)" % roundi(float(o.get("params", {}).get("travel", CombatRules.PATROL_TRAVEL)) * 100)
	if o.type == WindField.TYPE:
		var lane := WindField.lane_of(o)
		var push := float(lane.accel)
		var word := "breeze" if push < BallPhysics.WIND_ACCEL * 0.75 else ("gale" if push > BallPhysics.WIND_ACCEL * 1.25 else "wind")
		return "Wind lane: %.1f m long, %.1f m wide, %s (push %.1f; Slower / Faster)" % [lane.half.y * 2.0, lane.half.x * 2.0, word, push]
	if o.type == WindField.BELT:
		var b := WindField.belt_of(o)
		return "Conveyor belt: %.1f m long, %.1f m wide, runs %.1f m/s (Slower / Faster)" % [b.half.y * 2.0, b.half.x * 2.0, float(b.speed)]
	if o.type == "pipe":
		var pp: Dictionary = o.get("params", {})
		return "Pipe exit: speed x%.2f, aim varies ±%d°" % [float(pp.get("speed", 1.0)), roundi(float(pp.get("spread", 0.0)))]
	var p: Dictionary = MovingPart.DEFAULTS[o.type].duplicate(true)
	p.merge(o.get("params", {}), true)
	var reach := "lifts %d cm" % roundi(float(p.lift) * 100) if o.type in ["gate", "hammer"] else "moves %d cm" % roundi(float(p.travel) * 100)
	var wide := float(p.width) if o.type == "gate" else float((p.size as Array)[0])
	return "%s: a cycle every %.1f s, %s, %d cm wide, timing %d/8" % [String(o.type).capitalize(), float(p.period), reach, roundi(wide * 100), roundi(fposmod(float(p.phase), 1.0) * 8)]


## Step one setting of the current moving part. `key` is period (seconds),
## travel (a step; a gate's lift), width (a step) or phase (cycles).
func adjust_part(key: String, step: float) -> bool:
	var o := current_part()
	if o.is_empty():
		_set_status("Place or move a gate, sliding wall, piston, patroller or wind lane first.")
		return false
	if o.type == "patroller":
		# Only its track length: Shorter / Longer in half-metre steps.
		if key != "travel":
			return false
		var cur := float(o.get("params", {}).get("travel", CombatRules.PATROL_TRAVEL))
		return edit.set_object_param(part_index, "travel", clampf(cur + step * CombatRules.PATROL_STEP, 0.5, 4.0))
	if o.type == WindField.BELT:
		# As a wind lane: its speed, its length, its width.
		var b := WindField.belt_of(o)
		if key == "period":
			return edit.set_object_param(part_index, "speed", clampf(snappedf(float(b.speed) - step / 0.5 * 0.2, 0.01), WindField.MIN_BELT, WindField.MAX_BELT))
		if key == "travel" or key == "width":
			var size := [b.half.x * 2.0, b.half.y * 2.0]
			var k := 1 if key == "travel" else 0
			size[k] = clampf(float(size[k]) + step * 0.5, WindField.MIN_SIZE, WindField.MAX_SIZE)
			return edit.set_object_param(part_index, "size", size)
		return false
	if o.type == WindField.TYPE:
		# Slower / Faster: the push. Shorter / Longer: along the wind.
		# Narrower / Wider: across it. Half-metre steps.
		var lane := WindField.lane_of(o)
		if key == "period":
			return edit.set_object_param(part_index, "strength", clampf(snappedf(float(lane.accel) - step / 0.5 * WindField.STRENGTH_STEP, 0.01), WindField.MIN_STRENGTH, WindField.MAX_STRENGTH))
		if key == "travel" or key == "width":
			var size := [lane.half.x * 2.0, lane.half.y * 2.0]
			var k := 1 if key == "travel" else 0
			size[k] = clampf(float(size[k]) + step * 0.5, WindField.MIN_SIZE, WindField.MAX_SIZE)
			return edit.set_object_param(part_index, "size", size)
		return false
	if o.type == "pipe":
		# Slower / Faster: exit speed x0.25 .. x3 in quarters. Narrower /
		# Wider: random aim 0 .. 30 degrees either way, in 5s.
		var pp: Dictionary = o.get("params", {})
		if key == "period":
			return edit.set_object_param(part_index, "speed", clampf(float(pp.get("speed", 1.0)) - step * 0.5, 0.25, 3.0))
		if key == "width":
			return edit.set_object_param(part_index, "spread", clampf(float(pp.get("spread", 0.0)) + step * 5.0, 0.0, 30.0))
		return false
	var p: Dictionary = MovingPart.DEFAULTS[o.type].duplicate(true)
	p.merge(o.get("params", {}), true)
	var ok := false
	match key:
		"period":
			ok = edit.set_object_param(part_index, "period", clampf(float(p.period) + step, 1.0, 10.0))
		"phase":
			ok = edit.set_object_param(part_index, "phase", fposmod(float(p.phase) + step, 1.0))
		"travel":
			if o.type == "gate":
				ok = edit.set_object_param(part_index, "lift", clampf(float(p.lift) + step * 0.05, 0.1, 0.6))
			else:
				ok = edit.set_object_param(part_index, "travel", clampf(float(p.travel) + step * 0.25, 0.25, 2.0))
		"width":
			if o.type == "gate":
				ok = edit.set_object_param(part_index, "width", clampf(float(p.width) + step * 0.25, 0.5, 4.0))
			else:
				var sz: Array = (p.size as Array).duplicate()
				sz[0] = clampf(float(sz[0]) + step * 0.25, 0.25, 2.0)
				ok = edit.set_object_param(part_index, "size", sz)
	return ok


# --- Set pieces -------------------------------------------------------------------

## Save the selection as a set piece in the library. Returns it (null if
## there was nothing to save). The tee is left out, as with Copy.
func save_selection_as_piece(piece_name: String) -> SetPiece:
	if not has_selection:
		return null
	var clip := edit.clip_from(edit.select_box(sel_lo, sel_hi), sel_lo, true)
	var sp := SetPiece.from_clip(clip, piece_name if piece_name != "" else "Set piece")
	sp.theme = save_folder
	if sp.is_empty():
		_set_status("Nothing in the selection to save.")
		return null
	var err := sp.save()
	if err != OK:
		_set_status("Could not save the set piece (error %d)." % err)
		return null
	var themed := sp.themed_props()
	if sp.theme == "neutral" and not themed.is_empty():
		_set_status("Saved \"%s\" in Neutral, but it uses crypt-only props: %s." % [sp.name, ", ".join(themed)])
	else:
		_set_status("Saved set piece \"%s\" in %s. Place it from the Pieces page." % [sp.name, sp.theme.capitalize()])
	HoleGenerator.reload_pieces()
	_piece_sel = sp
	return sp


# --- Set piece tags and Try in generator --------------------------------------------

## Step a tag of the piece shown on the Pieces page: "min" / "max"
## difficulty by step, "combat" toggles, "theme" swaps folder (moves it).
func piece_tag(key: String, step := 0) -> bool:
	var sp := _piece_sel
	if sp == null:
		return false
	match key:
		"min":
			sp.difficulty.x = clampi(sp.difficulty.x + step, 1, sp.difficulty.y)
		"max":
			sp.difficulty.y = clampi(sp.difficulty.y + step, sp.difficulty.x, 5)
		"combat":
			sp.combat = not sp.combat
		"theme":
			sp.theme = "neutral" if sp.theme == "dungeon" else "dungeon"
	var err := sp.save()
	HoleGenerator.reload_pieces()
	if key == "theme" and sp.theme == "neutral" and not sp.themed_props().is_empty():
		_set_status("Moved to Neutral, but it uses crypt-only props: %s." % ", ".join(sp.themed_props()))
	if key == "theme":
		_fill_piece_list()
	_refresh_ui()
	return err == OK


## Lay the selected piece into three random holes across its difficulty
## range on a thread; the results get Play buttons.
func try_piece() -> void:
	var sp := _piece_sel
	if sp == null or _trying:
		return
	_trying = true
	_try_results = []
	_set_status("Trying \"%s\" in random holes..." % sp.name)
	_refresh_ui()
	var seed := randi()
	var th := Thread.new()
	th.start(func(): return HoleGenerator.try_piece(sp, 3, seed))
	while th.is_alive():
		await get_tree().process_frame
	_try_results = th.wait_to_finish()
	_trying = false
	var made := _try_results.filter(func(r): return r.hole != null).size()
	var why := HoleGenerator.piece_check(sp) if made == 0 else ""
	_set_status("\"%s\" fitted %d of 3 random holes.%s" % [sp.name, made, "" if made > 0 else " " + why])
	_refresh_ui()


## Play one of the Try holes at life size; the game's menu comes back here.
func play_try(i: int) -> Node:
	if i < 0 or i >= _try_results.size() or _try_results[i].hole == null:
		return null
	cancel_carry()
	session = edit
	_autosave()
	var hole: HoleData = (_try_results[i].hole as HoleData).duplicate_hole()
	var tree := get_tree()
	if VRFade.active(tree):
		VRFade.change(tree, func(): _swap_to_game(tree, hole, Vector3.INF))
		return null
	return _swap_to_game(tree, hole, Vector3.INF)


## Put a copy of a set piece in the right hand to stamp (like Copy): each
## trigger pull places one, grip or B stops. The stick turns it.
func place_piece(sp: SetPiece) -> bool:
	cancel_carry()
	var clip := sp.to_clip()
	_clip_serial += 1
	_carried = {"kind": "stamp", "clip": clip, "hand": "RightHand", "dy": 0, "serial": _clip_serial}
	_ghost_key = ""
	_set_status("Placing \"%s\": pull the trigger to put it down. Grip or B stops." % sp.name)
	return true


## Switch a piece in or out of the random generator's pool. Switching it in
## checks the generator can use it and says why not if it can't (it stays
## switched in: the walk just never picks a piece it cannot fit).
func toggle_piece_random(sp: SetPiece, button: Button = null) -> String:
	sp.random_ok = not sp.random_ok
	sp.save()
	HoleGenerator.reload_pieces()
	var why := HoleGenerator.piece_check(sp) if sp.random_ok else ""
	if button:
		button.button_pressed = sp.random_ok
		button.text = "Random" if why == "" else "Random !"
	if sp.random_ok:
		_set_status("\"%s\" is in the random pool." % sp.name if why == "" else "\"%s\" is in the pool, but the generator can't use it yet: %s" % [sp.name, why])
	else:
		_set_status("\"%s\" is out of the random pool." % sp.name)
	return why


## Delete a set piece file: the first press asks, the second deletes.
func delete_piece(sp: SetPiece, button: Button = null) -> bool:
	if _delete_armed != sp.path:
		_delete_armed = sp.path
		if button:
			button.text = "Sure?"
		_set_status("Press Sure? to delete the set piece \"%s\" for good." % sp.name)
		return false
	_delete_armed = ""
	var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(sp.path))
	HoleGenerator.reload_pieces()
	_set_status("Deleted set piece \"%s\"." % sp.name if err == OK else "Could not delete it (error %d)." % err)
	_show_page("Pieces")
	return err == OK


## Where the carried copy or selection goes for a point: [anchor cell, clip].
## With tiles in it, whole 2 m cells; with only small floor and objects, the
## 0.25 m small floor grid (the clip comes back shifted, anchored at 0, 0).
func clip_place(p: Vector3) -> Array:
	var clip: Dictionary = _carried.clip
	if not HoleEdit.is_fine_clip(clip):
		return [cell_of(p), clip]
	return [Vector2i.ZERO, HoleEdit.shift_clip(clip, clip_shift(p))]


## The fine shift (small floor squares) a tile-free clip gets at this point.
func clip_shift(p: Vector3) -> Vector2i:
	return Sculpt.fine_of(Vector2(p.x, p.z)) - (_carried.get("grab", Vector2i.ZERO) as Vector2i)


## Stamp the copied selection with its corner at this point.
func stamp_at(p: Vector3) -> bool:
	if _carried.is_empty() or _carried.kind != "stamp":
		return false
	var place := clip_place(p)
	var ok := edit.paste_clip(place[1], place[0], _carried.dy)
	if not ok:
		_set_status("A copy can't cover other tiles.")
	return ok


func _update_sel_box() -> void:
	if sel_box == null:
		sel_box = MeshInstance3D.new()
		sel_box.name = "Selection"
		sel_box.mesh = BoxMesh.new()
		sel_box.material_override = _flat_material(Color(0.4, 0.75, 1.0, 0.18))
		content.add_child(sel_box)
	sel_box.visible = has_selection
	if not has_selection:
		return
	var size := Vector2(sel_hi - sel_lo + Vector2i.ONE) * TileCatalog.CELL
	var mid := Vector2(sel_lo + sel_hi) * 0.5 * TileCatalog.CELL
	(sel_box.mesh as BoxMesh).size = Vector3(size.x, 1.0, size.y)
	sel_box.position = Vector3(mid.x, layer * TileCatalog.STEP + 0.3, mid.y)


# --- Slope tool ---------------------------------------------------------------------

static func nearest_vertex(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / Sculpt.Q), roundi(p.z / Sculpt.Q))


## Grab the small-floor point nearest the tip. Returns false off small floor.
func slope_grab(p: Vector3) -> bool:
	var v := nearest_vertex(p)
	var region := edit.slope_region(v, slope_radius, Vector2(p.x, p.z), layer_at(p))
	if region.is_empty():
		_slope = {}
		return false
	var base := []
	for item in region:
		base.append(float(edit.hole.sculpt[item[0]].h[item[1]]))
	_slope = {"v": v, "start_y": p.y, "region": region, "base": base}
	return true


## Pull the grabbed point to follow the tip's height (hole metres).
func slope_pull(tip_y: float) -> bool:
	if _slope.is_empty():
		return false
	var delta: float = tip_y - float(_slope.start_y)
	if snap:
		delta = snappedf(delta, SLOPE_SNAP)
	var changes := []
	var region: Array = _slope.region
	for i in region.size():
		var h: float = float(_slope.base[i]) + delta * float(region[i][2])
		if snap:
			h = snappedf(h, 0.005)
		if absf(float(edit.hole.sculpt[region[i][0]].h[region[i][1]]) - h) > 1e-5:
			changes.append([region[i][0], region[i][1], h])
	return edit.set_corner_heights(changes)


func slope_release() -> void:
	if _slope.is_empty():
		return
	_slope = {}
	var steep := edit.steepest_slope()
	if steep > SLOPE_WARN_DEG:
		_set_status("Steep: %d° somewhere (the ramp tile is 14°). A putt may not climb it." % roundi(steep))
	if _rebuild_queued == false:
		_rebuild_queued = true
		_rebuild.call_deferred()


# --- Shape tool --------------------------------------------------------------------

## Close the outline being drawn (trigger let go).
func shape_finish() -> void:
	if not _drawing:
		return
	_drawing = false
	var tidy := HoleEdit.tidy_shape(_draw_points)
	if tidy.is_empty():
		_set_status("Too small for a shape; draw a bigger loop.")
		_draw_shape_line(shape, true)
		return
	set_shape(tidy)


func set_shape(poly: PackedVector2Array) -> void:
	shape = poly
	_draw_shape_line(shape, true)
	_set_status("Shape drawn. Trigger inside it and lift to pull it up, or Fill it with small floor.")
	_refresh_ui()


func clear_shape() -> void:
	shape = PackedVector2Array()
	_drawing = false
	_draw_shape_line(shape, true)
	_refresh_ui()


func toggle_dome() -> void:
	shape_dome = not shape_dome
	_refresh_ui()


## Trigger inside the shape: grab it to pull (uses the slope pull).
func shape_grab(p: Vector3) -> bool:
	var region := edit.shape_region(shape, slope_radius, shape_dome, layer_at(p))
	if region.is_empty():
		_set_status("No small floor under the shape to pull. Fill it first.")
		return false
	var base := []
	for item in region:
		base.append(float(edit.hole.sculpt[item[0]].h[item[1]]))
	_slope = {"v": nearest_vertex(p), "start_y": p.y, "region": region, "base": base}
	return true


func fill_shape(follow: bool) -> int:
	if shape.size() < 3:
		return 0
	var n := edit.fill_shape(shape, fine_height(), follow, brush_layer(), round_fill)
	if n > 0 and edit.last_fill_note != "":
		_set_status(edit.last_fill_note)
	elif n > 0 and round_fill:
		wall_index = edit.hole.objects.size() - 1
		_set_status("Filled %d small squares with a round edge (the Wall tool reshapes it)." % n)
	else:
		_set_status("Filled %d small squares." % n if n > 0 else "Nothing to fill: the shape is already floored.")
	return n


func toggle_round_fill() -> void:
	round_fill = not round_fill
	_refresh_ui()


func _draw_shape_line(poly: PackedVector2Array, closed: bool) -> void:
	if shape_line == null:
		shape_line = MeshInstance3D.new()
		shape_line.name = "ShapeOutline"
		shape_line.material_override = _flat_material(Color(1.0, 0.55, 0.85, 0.95))
		content.add_child(shape_line)
	if poly.size() < 2:
		shape_line.mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINE_STRIP)
	var pts := Array(poly)
	if closed:
		pts.append(poly[0])
	for q in pts:
		st.add_vertex(Vector3(q.x, _outline_height(q) + 0.03, q.y))
	shape_line.mesh = st.commit()


## Floor height under an outline point (small floor, tile, or the draw height).
func _outline_height(q: Vector2) -> float:
	var sc := edit.get_sculpt()
	var c := Sculpt.fine_of(q)
	if sc.has(c):
		var h := sc.heights(c)
		return (float(h[0]) + float(h[1]) + float(h[2]) + float(h[3])) / 4.0
	var t := sc.tile_floor(q, edit.get_layout())
	return _draw_y if is_nan(t) else t


# --- Ramp tool ------------------------------------------------------------------

## Trigger let go: lay the ramp from where it was pressed to here.
func ramp_release(p: Vector3) -> bool:
	if _ramp.is_empty():
		return false
	var r := _ramp
	_ramp = {}
	_draw_ramp_line(Vector3.INF)
	var b := Vector2(p.x, p.z)
	if p == Vector3.INF:
		if not r.has("b"):
			return false
		b = r.b
	if (r.a as Vector2).distance_to(b) < 0.3:
		_set_status("Too short for a ramp: drag further.")
		return false
	var hb := edit.get_layout().floor_at(b)
	if is_nan(hb):
		hb = p.y if p != Vector3.INF else float(r.ha)
	var ok := edit.ramp(r.a, b, float(r.ha), hb, maxf(slope_radius * 2.0, 0.5), int(r.layer))
	if ok:
		var deg := rad_to_deg(atan(absf(hb - float(r.ha)) / (r.a as Vector2).distance_to(b)))
		_set_status("Ramp laid: %s m to %s m, %d°%s" % [snappedf(float(r.ha), 0.01), snappedf(hb, 0.01), roundi(deg),
				" (steep: the ramp tile is 14°)" if deg > SLOPE_WARN_DEG else ""])
		_autosave()
	return ok


func _draw_ramp_line(p: Vector3) -> void:
	if shape_line == null:
		_draw_shape_line(PackedVector2Array(), false)
	if p == Vector3.INF or _ramp.is_empty():
		if tool == "ramp":
			shape_line.mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var a: Vector2 = _ramp.a
	st.add_vertex(Vector3(a.x, float(_ramp.ha) + 0.03, a.y))
	st.add_vertex(Vector3(p.x, p.y + 0.03, p.z))
	shape_line.mesh = st.commit()


func set_raise_down(down: bool) -> void:
	raise_down = down
	_refresh_ui()


# --- Wall tool (curved walls) -------------------------------------------------

## How close (hole metres) the tip must be to a handle or a wall to grab it:
## about 2 cm on the model at any zoom, at least 12 cm in the hole.
func wall_reach() -> float:
	return maxf(0.12, 0.02 / table_scale())


func wall_at(p: Vector3, first: bool) -> bool:
	var xz := Vector2(p.x, p.z)
	if first:
		_wall_drag = {}
		_wall_drawing = false
		var near := edit.curve_point_near(xz, wall_reach())
		if near.is_empty():
			# On a wall between its handles: add a handle there.
			var o := edit.object_near(xz, wall_reach() * 0.6, true)
			if o >= 0 and CurveWall.is_curve(edit.hole.objects[o]):
				var k := edit.insert_curve_point(o, xz)
				if k >= 0:
					near = {"wall": o, "point": k}
		if not near.is_empty():
			_wall_drag = near
			wall_index = int(near.wall)
			wall_point = int(near.point)
			_refresh_ui()
			return true
		_wall_drawing = true
		_wall_y = p.y
		_wall_points = PackedVector2Array([xz])
		_draw_wall_line()
		return true
	if not _wall_drag.is_empty():
		return edit.set_curve_point(int(_wall_drag.wall), int(_wall_drag.point), xz)
	if _wall_drawing:
		if _wall_points[_wall_points.size() - 1].distance_to(xz) >= 0.02:
			_wall_points.append(xz)
			_draw_wall_line()
		return true
	return false


## Trigger let go: finish the line being drawn into a wall, or end a drag.
func wall_release() -> void:
	if not _wall_drag.is_empty():
		_wall_drag = {}
		_autosave()
		return
	if not _wall_drawing:
		return
	_wall_drawing = false
	var made := CurveWall.from_stroke(_wall_points)
	_wall_points = PackedVector2Array()
	_draw_wall_line()
	if made.is_empty():
		_set_status("Too short for a wall: drag a longer line.")
		return
	var i := edit.add_curve_wall(made.points, made.closed, _wall_y)
	if i >= 0:
		wall_index = i
		wall_point = -1
		_set_status("Curved wall made%s. Drag its handles to reshape it." % (" (a loop)" if made.closed else ""))
	_refresh_ui()


## The current wall's object, or {} (it may have been removed or undone).
func current_wall() -> Dictionary:
	if wall_index < 0 or wall_index >= edit.hole.objects.size() or not CurveWall.is_curve(edit.hole.objects[wall_index]):
		return {}
	return edit.hole.objects[wall_index]


func wall_summary() -> String:
	var o := current_wall()
	if o.is_empty():
		return ""
	if CurveWall.is_edge(o):
		return "Round edge: %.1f m round" % CurveWall.length_of(o)
	if CurveWall.bank_side(o) != 0:
		return "Banked: %d cm high, %d cm wide, %.1f m%s" % [roundi(CurveWall.bank_height_of(o) * 100), roundi(CurveWall.bank_width_of(o) * 100),
				CurveWall.length_of(o), ", loop" if CurveWall.is_closed(o) else ""]
	return "Wall: %d cm high, %d cm thick, %.1f m%s" % [roundi(CurveWall.height_of(o) * 100), roundi(CurveWall.thickness_of(o) * 100),
			CurveWall.length_of(o), ", loop" if CurveWall.is_closed(o) else ""]


## Palette steps for the current wall: "height" / "thickness" by step (m),
## "loop" toggles, "point" removes the last grabbed handle, "delete" the wall.
## "bank" steps a wall through flat -> banked (bobsled turn, bank towards the
## middle of the turn) -> banked on the other side -> flat. On a banked wall
## "height" sets the bank's height and "thickness" its width.
func adjust_wall(key: String, step := 0.0) -> bool:
	var o := current_wall()
	if o.is_empty():
		return false
	var done := false
	if CurveWall.is_edge(o) and key in ["height", "thickness", "loop", "bank"]:
		return false
	var banked := CurveWall.bank_side(o) != 0
	match key:
		"bank":
			var side := CurveWall.bank_side(o)
			var auto := CurveWall.auto_bank_side(o)
			var nxt := auto if side == 0 else (-side if side == auto else 0)
			done = edit.set_object_param(wall_index, "bank", nxt)
		"height" when banked:
			done = edit.set_object_param(wall_index, "bank_height", snappedf(clampf(CurveWall.bank_height_of(o) + step, CurveWall.MIN_BANK_HEIGHT, CurveWall.MAX_BANK_HEIGHT), 0.001))
		"thickness" when banked:
			done = edit.set_object_param(wall_index, "bank_width", snappedf(clampf(CurveWall.bank_width_of(o) + step * 2.5, CurveWall.MIN_BANK_WIDTH, CurveWall.MAX_BANK_WIDTH), 0.001))
		"height":
			done = edit.set_object_param(wall_index, "height", snappedf(clampf(CurveWall.height_of(o) + step, CurveWall.MIN_HEIGHT, CurveWall.MAX_HEIGHT), 0.001))
		"thickness":
			done = edit.set_object_param(wall_index, "thickness", snappedf(clampf(CurveWall.thickness_of(o) + step, CurveWall.MIN_THICKNESS, CurveWall.MAX_THICKNESS), 0.001))
		"loop":
			if (o.params.get("points", []) as Array).size() < 3:
				_set_status("A loop needs at least three handles.")
				return false
			done = edit.set_object_param(wall_index, "closed", not CurveWall.is_closed(o))
		"point":
			done = edit.remove_curve_point(wall_index, wall_point)
			if done:
				wall_point = -1
			else:
				_set_status("Grab a handle first (a wall keeps at least two, a loop three).")
		"delete":
			done = edit.remove_object(wall_index)
			if done:
				wall_index = -1
				wall_point = -1
	if done:
		_autosave()
	_refresh_ui()
	return done


## A closed wall round the Shape tool's outline.
func wall_shape() -> int:
	if shape.size() < 3:
		return -1
	var pts := CurveWall.simplify(shape, CurveWall.SIMPLIFY)
	if pts.size() > 3 and pts[pts.size() - 1].distance_to(pts[0]) < CurveWall.MIN_GAP:
		pts.remove_at(pts.size() - 1)
	var i := edit.add_curve_wall(pts, true, _draw_y)
	if i >= 0:
		wall_index = i
		_set_status("Walled the outline. Pick the Wall tool to reshape it.")
	_refresh_ui()
	return i


func _draw_wall_line() -> void:
	if shape_line == null:
		_draw_shape_line(PackedVector2Array(), false)
	if _wall_points.size() < 2:
		if tool == "wall":
			shape_line.mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINE_STRIP)
	for q in _wall_points:
		st.add_vertex(Vector3(q.x, _outline_height(q) + 0.03, q.y))
	shape_line.mesh = st.commit()


## Handles on every curved wall's points while the Wall tool is picked
## (gold; the current wall's in white), redrawn when the hole or zoom changes.
func _update_wall_handles() -> void:
	var on := tool == "wall"
	var key := "%s:%d:%d:%s" % [on, wall_index, wall_point, snappedf(table_scale(), 0.001)]
	if on:
		var walls := []
		for o in edit.hole.objects:
			if CurveWall.is_curve(o):
				walls.append(o)
		key += ":%d" % hash(walls)
	if key == _handles_key:
		return
	_handles_key = key
	if wall_handles == null:
		wall_handles = MeshInstance3D.new()
		wall_handles.name = "WallHandles"
		wall_handles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.no_depth_test = true
		wall_handles.material_override = mat
		content.add_child(wall_handles)
	wall_handles.visible = on
	if not on:
		return
	var size := maxf(0.04, 0.006 / table_scale())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var layout := edit.get_layout()
	var layers := edit.get_layers()
	var any := false
	for i in edit.hole.objects.size():
		var o: Dictionary = edit.hole.objects[i]
		if not CurveWall.is_curve(o):
			continue
		var cp := CurveWall.control_points(o)
		var ys := CurveWall.floor_heights(o, cp, layout, layers)
		var top := CurveWall.height_of(o) if CurveWall.is_wall(o) else 0.03
		# Walls gold, round floor edges green; the current one white.
		var idle := Color(0.95, 0.75, 0.25) if CurveWall.is_wall(o) else Color(0.35, 0.95, 0.45)
		for k in cp.size():
			var col := Color(0.4, 0.85, 1.0) if i == wall_index and k == wall_point else (Color.WHITE if i == wall_index else idle)
			st.set_color(col)
			var c := Vector3(cp[k].x, ys[k] + top + size, cp[k].y)
			# A small diamond (octahedron).
			var v := [c + Vector3(size, 0, 0), c + Vector3(0, 0, size), c + Vector3(-size, 0, 0), c + Vector3(0, 0, -size)]
			for side in 4:
				for tip in [c + Vector3(0, size, 0), c - Vector3(0, size, 0)]:
					st.add_vertex(v[side])
					st.add_vertex(v[(side + 1) % 4])
					st.add_vertex(tip)
			any = true
	wall_handles.mesh = st.commit() if any else null


func set_tool(t: String) -> void:
	_pipe_pending = -1
	tool = t
	_ghost_key = ""
	_wall_drawing = false
	_wall_drag = {}
	_refresh_ui()
	_update_wall_handles()


func next_tool() -> void:
	set_tool(TOOLS[(TOOLS.find(tool) + 1) % TOOLS.size()])


## Second step of placing a pipe: its exit here, facing away from the mouth
## (to the nearest 45 degrees).
func set_pipe_exit_at(p: Vector3) -> bool:
	var i := _pipe_pending
	if i < 0 or i >= edit.hole.objects.size() or edit.hole.objects[i].type != "pipe":
		_pipe_pending = -1
		return false
	var xz := HoleEdit.snap_xz(Vector2(p.x, p.z)) if snap else Vector2(p.x, p.z)
	var d := (xz - HoleEdit.object_xz(edit.hole.objects[i])).normalized()
	var deg := posmod(roundi(snappedf(rad_to_deg(atan2(-d.x, -d.y)), 45.0)), 360)
	var why := edit.set_pipe_exit(i, xz, deg)
	if why != "":
		_set_status(why)
		return false
	_pipe_pending = -1
	part_index = i
	_refresh_ui()
	_set_status("Pipe done. Set its exit speed and aim spread under the objects.")
	return true


func set_brush(b: String) -> void:
	_pipe_pending = -1
	if b == FINE_BRUSH and brush != FINE_BRUSH:
		fine_level = layer * 4   # start level with the tiles
	elif b == DECK_BRUSH and brush != DECK_BRUSH:
		fine_level = layer * 4 + 4   # a bridge starts 0.5 m up
	brush = b
	tool = "paint"
	_ghost_key = ""
	_refresh_ui()


func do_undo() -> void:
	if _carried.is_empty():
		edit.undo()


func do_redo() -> void:
	if _carried.is_empty():
		edit.redo()


# --- Ghost and cursor -----------------------------------------------------------------

## Show where the next action lands: the carried piece or paint brush as a
## see-through ghost (green fits, red does not), a cell highlight for erase,
## or the edge about to flip.
func show_cursor(world: Vector3, visible_now := true) -> void:
	if not visible_now:
		cursor.visible = false
		edge_cursor.visible = false
		ghost.visible = false
		fine_cursor.visible = false
		if slope_cursor:
			slope_cursor.visible = false
		return
	_update_wall_handles()
	var p := hole_point(world)
	var cell := cell_of(p)
	edge_cursor.visible = false
	cursor.visible = false
	ghost.visible = false
	fine_cursor.visible = false
	if slope_cursor:
		slope_cursor.visible = false
	if drop_line:
		drop_line.visible = false
	var under_layer := layer_at(p)
	var under := edit.square_index(Sculpt.fine_of(Vector2(p.x, p.z)), under_layer)
	if not _carried.is_empty():
		if _carried.kind in ["group", "stamp"]:
			var anchor := cell
			_show_ghost("clip", str(_carried.serial), 0, edit.fits_clip(_carried.clip, anchor), _carried.clip)
			if HoleEdit.is_fine_clip(_carried.clip):
				var fs := clip_shift(p)
				ghost.position = HoleData.cell_center(0, _carried.dy, 0) + Vector3(fs.x, 0, fs.y) * Sculpt.Q
			else:
				ghost.position = HoleData.cell_center(anchor.x, _carried.dy, anchor.y)
			return
		if _carried.kind == "tile":
			var t: String = _carried.data.tile.t
			_show_ghost("tile", t, _carried.r, edit.fits(t, cell.x, cell.y, _carried.r))
			ghost.position = HoleData.cell_center(cell.x, _carried.layer, cell.y)
		else:
			var off: Vector2 = _carried.get("off", Vector2.ZERO)
			var xz := HoleEdit.snap_xz(Vector2(p.x, p.z) + off) if snap else Vector2(p.x, p.z) + off
			_show_ghost("object", _carried.type, _carried.r, _carried.type != "cup" or edit.cup_spot_problem(xz) == "")
			_place_object_ghost(xz, p, _carried.type)
		return
	match tool:
		"slope", "smooth", "flatten", "raise", "ramp":
			_show_slope_cursor(p)
			return
		"snow":
			# White = will lay snow here, red = will clear it.
			var sy := edit.get_layout().floor_at(Vector2(p.x, p.z))
			var clearing := edit.snow_at(Sculpt.fine_of(Vector2(p.x, p.z)))
			_show_fine_cursor(p, p.y if is_nan(sy) else sy, Color(0.85, 0.25, 0.2, 0.5) if clearing else Color(0.95, 0.97, 1.0, 0.6))
			return
		"paint" when is_fine_brush():
			_show_fine_cursor(p, fine_height(), Color(0.35, 0.7, 1.0, 0.5) if brush == DECK_BRUSH else Color(0.3, 0.9, 0.4, 0.5))
		"erase" when under >= 0:
			var sq: Dictionary = edit.hole.sculpt[under]
			_show_fine_cursor(p, float((sq.h as Array).max()), Color(0.85, 0.25, 0.2, 0.5))
		"edges" when under >= 0:
			var fe := edit.nearest_fine_edge(Vector2(p.x, p.z), under_layer)
			var fr: Variant = edit.fine_edge_railed(fe.cell, fe.d, under_layer)
			if fr == null:
				return
			var sc := edit.get_sculpt(under_layer)
			edge_cursor.visible = true
			if fe.d == "x":
				# The diagonal of a half square.
				var dg := sc.diagonal(fe.cell)
				var cs := Sculpt.corners(fe.cell)
				var hh := sc.heights(fe.cell)
				var dmid := (cs[dg[0]] + cs[dg[1]]) / 2
				var along := cs[dg[1]] - cs[dg[0]]
				edge_cursor.position = Vector3(dmid.x, (float(hh[dg[0]]) + float(hh[dg[1]])) / 2 + 0.1, dmid.y)
				edge_cursor.rotation = Vector3(0, -atan2(along.y, along.x), 0)
				edge_cursor.scale = Vector3(Sculpt.Q * 1.414 / TileCatalog.CELL, 0.6, 0.5)
			else:
				var eh := sc.edge_heights(fe.cell, fe.d)
				var dv2: Vector2i = TileCatalog.DIR_VEC[fe.d]
				var mid := Sculpt.centre(fe.cell) + Vector2(dv2) * (Sculpt.Q / 2)
				edge_cursor.position = Vector3(mid.x, (eh[0] + eh[1]) / 2 + 0.1, mid.y)
				edge_cursor.rotation = Vector3(0, PI / 2 if dv2.x != 0 else 0.0, 0)
				edge_cursor.scale = Vector3(Sculpt.Q / TileCatalog.CELL, 0.6, 0.5)
			edge_cursor.material_override = _flat_material(Color(0.83, 0.69, 0.22, 0.7) if fr else Color(0.85, 0.25, 0.2, 0.7))
		"paint":
			if is_object_brush():
				var xz := HoleEdit.snap_xz(Vector2(p.x, p.z)) if snap else Vector2(p.x, p.z)
				_show_ghost("object", brush, rotation_deg, brush != "cup" or edit.cup_spot_problem(xz) == "")
				_place_object_ghost(xz, p, brush)
			elif is_small_brush():
				var at := small_at(p)
				_show_ghost("small", brush, snappedi(rotation_deg, 90), true)
				ghost.position = Vector3(at.x * Sculpt.Q, fine_height(), at.y * Sculpt.Q)
			else:
				_show_ghost("tile", brush, snappedi(rotation_deg, 90), edit.fits(brush, cell.x, cell.y, snappedi(rotation_deg, 90)))
				ghost.position = HoleData.cell_center(cell.x, layer, cell.y)
		"erase":
			var i := edit.tile_at(cell)
			cursor.visible = true
			var y: float = (edit.hole.tiles[i].y if i >= 0 else layer) * TileCatalog.STEP
			cursor.position = HoleData.cell_center(cell.x, 0, cell.y) + Vector3(0, y + 0.02, 0)
			(cursor.material_override as StandardMaterial3D).albedo_color = Color(0.85, 0.25, 0.2, 0.45)
		"edges":
			var e := HoleEdit.nearest_edge(Vector2(p.x, p.z))
			var railed: Variant = edit.edge_railed(e.cell.x, e.cell.y, e.d)
			if railed == null:
				return
			var i := edit.tile_at(e.cell)
			var y: float = (edit.hole.tiles[i].y if i >= 0 else layer) * TileCatalog.STEP
			var dv: Vector2i = TileCatalog.DIR_VEC[e.d]
			edge_cursor.visible = true
			edge_cursor.scale = Vector3.ONE
			edge_cursor.position = HoleData.cell_center(e.cell.x, 0, e.cell.y) + Vector3(dv.x, 0, dv.y) * (TileCatalog.CELL / 2) + Vector3(0, y + 0.15, 0)
			edge_cursor.rotation = Vector3(0, PI / 2 if dv.x != 0 else 0.0, 0)
			# Gold = railed now (will open), red = open now (will get a rail).
			edge_cursor.material_override = _flat_material(Color(0.83, 0.69, 0.22, 0.7) if railed else Color(0.85, 0.25, 0.2, 0.7))


## End of a Smooth / Flatten stroke: rebuild and autosave once.
func brush_release() -> void:
	if not _brushing:
		return
	_brushing = false
	var steep := edit.steepest_slope()
	if steep > SLOPE_WARN_DEG:
		_set_status("Steep: %d° somewhere (the ramp tile is 14°)." % roundi(steep))
	_autosave()
	if not _rebuild_queued:
		_rebuild_queued = true
		_rebuild.call_deferred()


## The point the Slope tool would grab, with a disc showing its radius.
func _show_slope_cursor(p: Vector3) -> void:
	if slope_cursor == null:
		slope_cursor = MeshInstance3D.new()
		slope_cursor.name = "SlopeCursor"
		var cm := CylinderMesh.new()
		cm.height = 0.02
		cm.top_radius = 1.0
		cm.bottom_radius = 1.0
		slope_cursor.mesh = cm
		slope_cursor.material_override = _flat_material(Color(0.95, 0.8, 0.3, 0.35))
		content.add_child(slope_cursor)
	var v := nearest_vertex(p) if _slope.is_empty() else (_slope.v as Vector2i)
	var vp := Vector2(v) * Sculpt.Q
	var y := p.y
	var sc := edit.get_sculpt(layer_at(p))
	for c in [v, v - Vector2i(1, 0), v - Vector2i(0, 1), v - Vector2i(1, 1)]:
		if sc.has(c):
			var cs := Sculpt.corners(c)
			for k in 4:
				if cs[k].distance_to(vp) < 1e-4:
					y = float(sc.heights(c)[k])
	var r := maxf(slope_radius, Sculpt.Q * 0.3)
	slope_cursor.visible = true
	slope_cursor.scale = Vector3(r, 1, r)
	slope_cursor.position = Vector3(vp.x, y + 0.02, vp.y)


## The height an object of `type` goes at with free height on (NAN = on the floor).
func free_y_at(p: Vector3, type: String) -> float:
	if not free_height or type == "cup" or type == "tee_spot":
		return NAN
	return snappedf(p.y, FREE_SNAP) if snap else p.y


func toggle_free_height() -> void:
	free_height = not free_height
	_refresh_ui()


## Put the object ghost at its floor, or at the free height with a thin line
## down to the floor below so the height can be judged.
func _place_object_ghost(xz: Vector2, p: Vector3, type: String) -> void:
	var floor_h := _object_floor(xz, p.y)
	var fy := free_y_at(p, type)
	ghost.position = Vector3(xz.x, floor_h if is_nan(fy) else fy, xz.y)
	if drop_line == null:
		drop_line = MeshInstance3D.new()
		drop_line.name = "DropLine"
		var bm := BoxMesh.new()
		bm.size = Vector3(0.02, 1.0, 0.02)
		drop_line.mesh = bm
		drop_line.material_override = _flat_material(Color(1, 1, 1, 0.6))
		content.add_child(drop_line)
	var gap := 0.0 if is_nan(fy) else fy - floor_h
	drop_line.visible = absf(gap) > 0.01
	if drop_line.visible:
		var w := 0.003 / table_scale() / 0.02   # about 3 mm thick at any zoom
		drop_line.scale = Vector3(w, absf(gap), w)
		drop_line.position = Vector3(xz.x, floor_h + gap / 2, xz.y)


## Floor height under an object spot (small floor nearest the tip, else
## the tile), for its ghost.
func _object_floor(xz: Vector2, hint := NAN) -> float:
	var f := edit.floor_for_object(xz, hint)
	if not is_nan(f):
		return f
	var h := edit.get_layout().floor_at(xz)
	return edit.level_at(xz) * TileCatalog.STEP if is_nan(h) else h


## The Small floor brush footprint at a height, as a see-through slab.
func _show_fine_cursor(p: Vector3, h: float, c: Color) -> void:
	var block := fine_block(p)
	var lo := Vector2(block[0]) * Sculpt.Q
	var size := fine_size * Sculpt.Q
	fine_cursor.visible = true
	fine_cursor.scale = Vector3(size, 1, size)
	fine_cursor.position = Vector3(lo.x + size / 2, h + 0.02, lo.y + size / 2)
	fine_cursor.material_override = _flat_material(c)


func _show_ghost(kind: String, id: String, r: int, fits: bool, clip := {}) -> void:
	var key := "%s:%s:%d:%s" % [kind, id, r, fits]
	ghost.visible = true
	if key == _ghost_key:
		return
	_ghost_key = key
	for c in ghost.get_children():
		c.queue_free()
	var h := HoleData.new()
	if kind == "clip":
		h = HoleEdit.clip_hole(clip)
	elif kind == "small":
		h = HoleEdit.clip_hole(SmallTiles.clip(id, r))
	elif kind == "tile":
		h.add_tile(id, 0, 0, 0, r)
	elif id == CurveWall.TYPE and _carried.has("params"):
		# The carried wall itself, turned by how far the stick has turned it.
		var wp: Dictionary = (_carried.params as Dictionary).duplicate(true)
		wp.erase("base")
		wp.offset = [0.0, 0.0]
		wp.points = HoleEdit._turned_points(wp.get("points", []), r - int(_carried.get("r0", 0)))
		h.add_object(id, 0, 0, 0, 0, wp)
	else:
		h.add_object(id, 0, 0, 0, r, (HoleEdit.OBJECTS.get(id, {}) as Dictionary).duplicate(true))
	var holder := Node3D.new()
	ghost.add_child(holder)
	HoleBuilder.build(h, holder, null, {"preview": true})
	_strip(holder)
	var mat := _flat_material(Color(0.3, 0.9, 0.4, 0.45) if fits else Color(0.95, 0.2, 0.15, 0.45))
	for n in holder.find_children("*", "GeometryInstance3D", true, false):
		if (n as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			(n as GeometryInstance3D).visible = false   # only a shadow: casting off would draw it
		(n as GeometryInstance3D).material_override = mat
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# --- Zoom, pan, turn -------------------------------------------------------------------

## Begin moving the table with one hand (pan) or two (zoom and turn).
func grab_world(a: Vector3, b = null) -> void:
	_two_hand = {"a": a, "b": b, "start": table.transform}


## Update the world grab with the hands' current points.
func drag_world(a: Vector3, b = null) -> void:
	if _two_hand.is_empty():
		return
	var start: Transform3D = _two_hand.start
	if b == null or _two_hand.b == null:
		table.transform = Transform3D(start.basis, start.origin + (a - _two_hand.a))
		return
	var a0: Vector3 = _two_hand.a
	var b0: Vector3 = _two_hand.b
	var mid0 := (a0 + b0) * 0.5
	var mid1: Vector3 = (a + b) * 0.5
	var d0 := b0 - a0
	var d1: Vector3 = b - a
	var s0 := start.basis.get_scale().x
	var k := clampf(d1.length() / maxf(d0.length(), 0.01), MIN_SCALE / s0, MAX_SCALE / s0)
	var f0 := Vector2(d0.x, d0.z)
	var f1 := Vector2(d1.x, d1.z)
	var yaw := 0.0
	if f0.length() > 0.02 and f1.length() > 0.02:
		yaw = -f0.angle_to(f1)
	var xf := Transform3D(Basis(Vector3.UP, yaw) * Basis.IDENTITY.scaled(Vector3.ONE * k), Vector3.ZERO)
	var moved := Transform3D(Basis.IDENTITY, mid1) * xf * Transform3D(Basis.IDENTITY, -mid0) * start
	# Keep it level: rebuild from yaw and uniform scale only.
	var s := clampf(s0 * k, MIN_SCALE, MAX_SCALE)
	var fwd := moved.basis.z
	var yaw_total := atan2(fwd.x, fwd.z)
	table.transform = Transform3D(Basis(Vector3.UP, yaw_total).scaled(Vector3.ONE * s), moved.origin)


## Let go of the world. Snaps the zoom to a nearby step around the hands'
## midpoint; returns true when that left the hole at life size.
func release_world(pivot: Vector3) -> bool:
	if _two_hand.is_empty():
		return false
	var was_two: bool = _two_hand.b != null
	_two_hand = {}
	if not was_two:
		return false
	var s := table_scale()
	for step in SCALE_STEPS:
		if absf(s - step) <= step * SCALE_SNAP:
			_scale_about(pivot, step / s)
			s = step
			break
	return s >= LIFE_SIZE_PLAY


func _scale_about(pivot: Vector3, k: float) -> void:
	var xf := table.transform
	table.transform = Transform3D(xf.basis.scaled(Vector3.ONE * k), pivot + (xf.origin - pivot) * k)


func world_grabbed() -> bool:
	return not _two_hand.is_empty()


# --- Play at life size -----------------------------------------------------------------

## Play the hole as it is now, at life size from the tee. Main's menu brings
## the player back here with the same hole and undo history.
## A or P: with the Ball tool and a test ball out, play from where it lies;
## otherwise from the tee.
func play_button() -> void:
	if tool == "ball" and ball_active():
		play(sim_ball.global_position - Vector3(0, GolfBall.RADIUS, 0))
	else:
		play()


## Play at life size, from the tee or from `from` (a floor point: "play from
## here"; reset in the game goes back there too).
func play(from := Vector3.INF) -> Node:
	cancel_carry()
	var report := HoleValidator.check(edit.hole, false)
	if not report.ok:
		_set_status("Can't play yet: " + "; ".join(report.errors))
		return null
	session = edit
	_autosave()
	var hole := edit.hole.duplicate_hole()
	var tree := get_tree()
	if VRFade.active(tree):
		VRFade.change(tree, func(): _swap_to_game(tree, hole, from))   # black over the load in VR
		return null
	return _swap_to_game(tree, hole, from)


func _swap_to_game(tree: SceneTree, hole: HoleData, from: Vector3) -> Node:
	var game: Node = load(GAME_SCENE).instantiate()
	game.hole_data = hole
	game.return_scene = SCENE
	game.start_at = from
	if course_view:
		# With Course on, the hole is played where it stands in its chapter.
		hole.enclosure = "open_sky"
		game.course_setup = {"course": (slot_info.chapter as ChapterDef).course, "xf": (slot_info.xf as Transform3D).affine_inverse(),
				"pads": _course_pads(), "others": _course_others}
	tree.root.add_child(game)
	tree.current_scene = game
	queue_free()
	return game


## The chapter map (lay a chapter's handcrafted holes out as one course).
## With this hole picked if it has a slot. The map shows saved files, so
## unsaved changes are asked about first (they are kept here either way).
func open_chapter_map() -> void:
	cancel_carry()
	guard_unsaved(_go_to_map, "Save before the chapter map?\nThe map shows the saved hole. Unsaved changes wait here.", "Go without saving")


func _go_to_map() -> void:
	session = edit
	_autosave()
	ChapterMap.start_at = {} if slot_info.is_empty() else {"id": (slot_info.chapter as ChapterDef).id, "slot": int(slot_info.slot)}
	get_tree().change_scene_to_file("res://chapter_map.tscn")


## Give this hole number `slot` (0-8) in a chapter. It is saved first; the
## hole that had the number keeps its file. Says what happened.
func use_in_slot(def: ChapterDef, slot: int) -> bool:
	if not save_hole().ok:
		return false
	var was := def.holes[slot]
	var err := def.assign_hole(slot, edit.path)
	if err != OK:
		_set_status("Could not write the chapter file (%s)" % error_string(err))
		return false
	refresh_slot()
	if course_view:
		show_course(true)
	var number := def.random_holes + slot + 1
	if was == edit.path:
		_set_status("Hole %d put back on the middle of its terrace." % number)
	else:
		_set_status("This is hole %d now.%s" % [number, " The one it replaced is still under Open." if was != "" and not def.holes.has(was) else ""])
	_refresh_ui()
	return true


func exit_to_menu() -> void:
	cancel_carry()
	session = edit
	_autosave()
	get_tree().change_scene_to_file(MENU_SCENE)


# --- Saving and starting points -------------------------------------------------------

func save_hole() -> Dictionary:
	cancel_carry()
	var res := edit.save("", save_folder)
	if res.ok:
		refresh_slot()
		_set_status(("Moved to %s holes: %s" if res.moved else "Saved in %s holes: %s") % [save_folder.capitalize(), res.path.get_file()] + ("" if res.warnings.is_empty() else "\n" + "\n".join(res.warnings)))
	else:
		_set_status("Not saved: " + "; ".join(res.errors))
	return res


func generate(difficulty: int) -> HoleData:
	if _busy:
		return null
	_busy = true
	_set_status("Generating a difficulty %d hole..." % difficulty)
	var seed := randi()
	var th := Thread.new()
	th.start(func(): return HoleGenerator.generate(difficulty, seed))
	while th.is_alive():
		await get_tree().process_frame
	var h: HoleData = th.wait_to_finish()
	_busy = false
	if h == null:
		_set_status("The generator gave up, try again.")
		return null
	h.id = HoleData._new_id()
	h.hole_name = "Polished random (difficulty %d)" % difficulty
	h.author = "Casey"
	set_hole(h)
	_set_status("Generated: par %d. Edit away; Save writes a new file." % h.par)
	return h


func open_hole(path: String, as_copy: bool) -> void:
	var h := HoleData.load_json(path)
	if h == null:
		_set_status("Could not open %s" % path)
		return
	if as_copy:
		h.id = HoleData._new_id()
		h.hole_name += " (copy)"
		set_hole(h)
		_set_status("Copy of %s. Save writes a new file." % path.get_file())
	else:
		set_hole(h, path)
		_set_status("Editing %s. Save overwrites it." % path.get_file())
	var f := HoleEdit.folder_of(path)
	if f != "":
		save_folder = f
	_show_page("Tiles")
