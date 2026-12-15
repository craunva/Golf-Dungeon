extends Node3D
## Chapter map (Casey's building tools doc, 2026-11-28; built 2026-12-10):
## lay a chapter's nine handcrafted holes out as one walkable course. Every
## hole stands on a table as a model; pick one up and move it (whole 2 m
## cells), turn it (quarter turns), raise or lower it (0.5 m steps). Holes may
## pass over or under each other. Walkways from each cup to the next tee are
## found again after every move (ChapterArrangement.plan) and drawn; problems
## (holes overlapping, a walk that crosses a hole or finds no way, a steep
## walk) are listed and the holes involved are outlined red. Save writes the
## arrangement into the chapter file; a chapter run then plays the nine
## where they are put here (ChapterLayout). Play tries it at once from the
## picked hole, unsaved changes included, and comes back here.
##
## The chapter's course backdrop (Course, 2026-12-14) stands under `content`
## at the arrangement's origin, with its terraces and hole spots labelled, so
## holes are laid out on the land they will be played in. It is rebuilt a
## moment after holes move (the ground drops under every green). "Fit to
## terraces" puts each hole on the terrace marked for it; "Course" hides it.
##
## Desktop: left drag a hole to move it, Q / E turn, R / F raise / lower,
## arrows nudge one cell, Tab / Shift+Tab next / previous hole, right drag
## orbits, middle drag or WASD pans, wheel zooms, Ctrl+Z / Ctrl+Y, Ctrl+S,
## P plays from the picked hole, Home fits the view, H help, Esc twice leaves.
## VR: point with the right hand; trigger on a hole picks it up and carries
## it, release puts it down; right stick turns / raises the picked hole; grip
## slides the table, both grips zoom; A plays from the picked hole, B next
## hole, left X / Y undo / redo; the palette is on the left wrist.

const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")
const SCENE := "res://chapter_map.tscn"
const MENU_SCENE := "res://menu.tscn"
const WORKSHOP_SCENE := "res://workshop.tscn"
const PANEL_SIZE := Vector2(470, 740)
const PANEL_WIDTH := 0.34
const PANEL_OFFSET := Vector3(0.0, 0.1, 0.02)
const PANEL_TILT_DEG := -35.0
const TABLE_HEIGHT := 0.8           # VR: the map floats at this height (m)
const TABLE_DISTANCE := 0.9
const VR_FIT := 1.6                 # VR: the map starts this wide (m)
const GRIP_PRESS := 0.6
const GRIP_RELEASE := 0.3
const TRIGGER_PRESS := 0.6
const TRIGGER_RELEASE := 0.3
const STICK_FLICK := 0.7
const STICK_REST := 0.3
const DESK_PITCH := deg_to_rad(55.0)
const DESK_ORBIT_SPEED := 0.006
const DESK_CLICK_PX := 5.0
const DESK_HELP := """Left drag a hole: move it
Q / E: turn   R / F: raise / lower
Arrows: nudge one cell
Tab / Shift+Tab: next / previous hole
Right drag: orbit   Middle drag, WASD: pan
Wheel: zoom   Home: fit view
Ctrl+Z / Ctrl+Y: undo / redo   Ctrl+S: save
P: play from the picked hole
Esc twice: main menu"""

## What survives a test play (the map comes back as it was, unsaved changes
## too): {chapter, arr, paths, undo, redo, dirty, selected}.
static var session := {}
## The hole to pick when the map opens (from the hole builder):
## {id: chapter id, slot} or {}.
static var start_at := {}
## Tests: build the VR rig without a headset; their own input per hand.
static var force_vr := false
var fake_input := {}

var chapters: Array[ChapterDef] = []
var chapter_index := 0
var def: ChapterDef
var arr: ChapterArrangement
var paths: Array[String] = []       # hole file per slot, in the order shown (saved with the layout)
var holes: Array = []               # HoleData per slot (own coordinates)
var plan := {}                      # ChapterArrangement.plan result
var selected := 0
var dirty := false
var _undo: Array = []
var _redo: Array = []
var is_vr := false

var table: Node3D                   # scaled in VR; its local space is hole metres
var content: Node3D
var _holders: Array = []            # Node3D per hole
var _labels: Array = []
var _walks: Node3D
var course_node: Course
var show_course := true
var _course_timer: Timer
var _course_button: Button
var _outline: MeshInstance3D
var _drag := {}                     # {hole, plane_y, start_hit, start_off}

# UI
var _ui: Control
var _status: Label
var _title: Label
var _sel_label: Label
var _problems: Label
var _save_button: Button
var _auto_button: Button
var _notes_button: Button
var all_notes := false              # every design note, or only the picked hole's
var _main_col: Control
var _ask: VBoxContainer
var _help: Control
var _status_text := ""
var _auto_armed := false

# Desktop
var desk_camera: Camera3D
var desk_focus := Vector3.ZERO
var desk_dist := 60.0
var desk_yaw := 0.0
var desk_pitch := DESK_PITCH
var _mouse := Vector2(-1, -1)
var _right := {}                    # right button: {start, moved}
var _middle := false
var _esc_time := -10.0

# VR
var origin: XROrigin3D
var camera: XRCamera3D
var left: XRController3D
var right: XRController3D
var pointer: VRPointer
var palette: VRPanel
var _hands := {}
var _two := {}                      # both grips: {dist, scale, mid}
var _trigger_on_panel := false


func _ready() -> void:
	chapters = ChapterDef.all()
	is_vr = force_vr or _xr_available()
	_build_room()
	table = Node3D.new()
	table.name = "Table"
	add_child(table)
	content = Node3D.new()
	content.name = "Content"
	table.add_child(content)
	_walks = Node3D.new()
	_walks.name = "Walks"
	content.add_child(_walks)
	_outline = MeshInstance3D.new()
	_outline.name = "Outlines"
	_outline.mesh = ImmediateMesh.new()
	var om := StandardMaterial3D.new()
	om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	om.vertex_color_use_as_albedo = true
	om.no_depth_test = true
	_outline.material_override = om
	content.add_child(_outline)
	_course_timer = Timer.new()
	_course_timer.one_shot = true
	_course_timer.wait_time = 0.6
	_course_timer.timeout.connect(_update_course)
	add_child(_course_timer)
	_build_ui()
	if is_vr:
		_build_vr()
	else:
		_build_desktop()
	var start := int(session.get("chapter", 0))
	for i in chapters.size():
		if session.is_empty() and chapters[i].id == String(start_at.get("id", "")):
			start = i
	open_chapter(clampi(start, 0, maxi(0, chapters.size() - 1)), not session.is_empty())
	if session.is_empty() and start_at.has("slot") and def:
		select_hole(int(start_at.slot))
	session = {}
	start_at = {}
	fit_view()


static func _xr_available() -> bool:
	if "--desktop" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return false
	var xr := XRServer.find_interface("OpenXR")
	return xr != null and xr.is_initialized()


# --- Chapter, holes, arrangement -------------------------------------------------------

## Show chapter `i`: its holes laid out as saved, or chained like a random run
## if it has no arrangement yet. `resume`: take the arrangement and undo
## history kept over a test play.
func open_chapter(i: int, resume := false) -> void:
	if chapters.is_empty():
		_set_status("No chapters in res://chapters")
		return
	chapter_index = i
	def = chapters[i]
	paths = def.holes.duplicate()
	if resume and session.get("chapter", -1) == i and session.has("paths"):
		paths = session.paths
	_load_holes()
	_undo.clear()
	_redo.clear()
	selected = 0
	if resume and session.get("chapter", -1) == i and session.arr.entries.size() == holes.size():
		arr = session.arr
		_undo = session.undo
		_redo = session.redo
		dirty = session.dirty
		selected = int(session.selected)
	elif def.arrangement:
		arr = def.arrangement.copy()
		dirty = false
	else:
		arr = ChapterArrangement.auto(holes)
		dirty = true
	_build_holes()
	_replan()
	_build_course()
	if not resume:
		_set_status("No arrangement saved yet: laid out in a chain to start from" if def.arrangement == null else "")


func _load_holes() -> void:
	var saved := def.holes
	def.holes = paths
	holes = def.load_holes()
	def.holes = saved
	for k in holes.size():
		if holes[k] == null:
			var blank := HoleEdit.blank()
			blank.hole_name = "Empty slot"
			holes[k] = blank


func _build_holes() -> void:
	for h in _holders:
		(h as Node).queue_free()
	_holders.clear()
	_labels.clear()
	var theme := HoleTheme.get_theme(def.theme)
	for k in holes.size():
		var holder := Node3D.new()
		holder.name = "Hole%d" % (k + 1)
		content.add_child(holder)
		HoleBuilder.build(holes[k], holder, theme, {"preview": true})
		for n in holder.find_children("*", "OmniLight3D", true, false):
			n.queue_free()
		for n in holder.find_children("*", "CollisionObject3D", true, false):
			(n as CollisionObject3D).collision_layer = 0
			(n as CollisionObject3D).collision_mask = 0
		var label := Label3D.new()
		label.text = str(def.random_holes + k + 1)
		label.font_size = 40
		label.outline_size = 12
		label.pixel_size = 0.001
		label.fixed_size = true
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.modulate = UIStyle.GOLD
		label.position = holes[k].tee + Vector3(0, 1.5, 0)
		holder.add_child(label)
		_holders.append(holder)
		_labels.append(label)
		_place_holder(k, arr.entries[k].offset, int(arr.entries[k].rot))
	_size_labels()


func _place_holder(k: int, off: Vector3i, rot: int) -> void:
	var holder: Node3D = _holders[k]
	holder.transform = Transform3D(Basis(Vector3.UP, rot * PI / 2),
			Vector3(off.x * TileCatalog.CELL, off.y * TileCatalog.STEP, off.z * TileCatalog.CELL))


## The course backdrop for the holes where they stand now (none if the
## chapter has no course or it is switched off).
func _build_course() -> void:
	if course_node:
		course_node.queue_free()
		course_node = null
	if def == null or def.course == "" or not show_course:
		return
	course_node = Course.instance(def.course)
	if course_node == null:
		return
	course_node.name = "Course"
	course_node.label_range = 0.0
	course_node.collide = false
	course_node.pads = _pads()
	course_node.show_notes_for(_notes_number())
	content.add_child(course_node)
	_size_labels()
	course_node.rebuilt.connect(_size_labels)


func _pads() -> Array:
	return Course.pads_from(plan.holes.map(func(e): return e.hole))


## The land again after holes moved, made in the background.
func _update_course() -> void:
	if course_node == null:
		_build_course()
	else:
		course_node.rebuild_soon(_pads())


var _labels_at := 0.0               # table scale the labels were last sized for


## Hole numbers and design notes, sized for the map's zoom (smaller notes, so
## they stay off each other).
func _size_labels() -> void:
	_labels_at = table.scale.x
	Course.size_labels(_labels, 0.0008 if is_vr else 0.001, _labels_at)
	if course_node:
		Course.size_labels(course_node.find_children("*", "Label3D", true, false), 0.0005 if is_vr else 0.0008, _labels_at)


func _notes_number() -> int:
	return 0 if all_notes else def.random_holes + selected + 1


func toggle_notes() -> void:
	all_notes = not all_notes
	if course_node:
		course_node.show_notes_for(_notes_number())
	_refresh_ui()


func toggle_course() -> void:
	show_course = not show_course
	_build_course()
	_refresh_ui()


## Each hole onto the course terrace marked with its number (undoable).
func fit_to_course() -> void:
	if def == null or def.course == "":
		_set_status("This chapter has no course to fit to")
		return
	_push_undo()
	arr = ChapterArrangement.fit_to_course(holes, _course_plan(), arr, def.random_holes + 1)
	_replan()
	_set_status("Holes put on their terraces")


var _plans := {}                    # course id -> its plan


func _course_plan() -> Dictionary:
	if def.course == "":
		return {}
	if not _plans.has(def.course):
		_plans[def.course] = Course.plan_of(Course.path_for(def.course))
	return _plans[def.course]


## Holes reaching past their terrace: worth knowing, not a problem (a hole
## may run into the loop mound or over the stream on purpose).
func past_terrace() -> Dictionary:
	var out := {}
	var spots := ChapterArrangement.terraces(_course_plan())
	for k in plan.get("holes", []).size():
		var s: Dictionary = spots.get(def.random_holes + k + 1, {})
		if s.is_empty():
			continue
		var n := ChapterArrangement.cells_off(plan.holes[k].cells, s).size()
		if n > 0:
			out[k] = n
	return out


## Play the picked hole one place earlier or later: it trades numbers (and
## terraces) with its neighbour. Undoable; Save writes the new order.
func swap_hole(by: int) -> void:
	var a := selected
	var b := a + by
	if b < 0 or b >= paths.size():
		_set_status("It is already the %s hole" % ("first" if by < 0 else "last"))
		_refresh_ui()
		return
	_push_undo()
	for list: Array in [paths, holes, arr.entries]:
		var keep: Variant = list[a]
		list[a] = list[b]
		list[b] = keep
	if def.course != "":
		arr = ChapterArrangement.fit_to_course(holes, _course_plan(), arr, def.random_holes + 1, [a, b])
	selected = b
	_build_holes()
	_replan()
	_set_status("It is hole %d now" % (def.random_holes + b + 1))
	_refresh_ui()


## Open the picked hole in the hole builder with the course round it.
func edit_hole() -> void:
	if not FileAccess.file_exists(paths[selected]):
		_set_status("This slot is empty: build a hole, then use \"Use in a chapter\" on its Hole page")
		_refresh_ui()
		return
	var path := paths[selected]
	guard_unsaved(func():
		WorkshopBase.open_next = path
		exit_to(WORKSHOP_SCENE))


## Walkways and problems again (after every change).
func _replan() -> void:
	plan = arr.plan(holes, def.random_holes + 1)
	for c in _walks.get_children():
		c.queue_free()
	var theme := HoleTheme.get_theme(def.theme)
	for e in plan.holes:
		if not (e.walk as Dictionary).is_empty():
			_walks.add_child(ChapterStage.build_walkway(e.walk, theme))
	for k in holes.size():
		_place_holder(k, arr.entries[k].offset, int(arr.entries[k].rot))
	_draw_outlines()
	_refresh_ui()
	if course_node and _course_timer:
		_course_timer.start()


func problem_holes() -> Dictionary:
	var out := {}
	for p in plan.get("problems", []):
		for k in p.holes:
			out[k] = true
	return out


func _draw_outlines() -> void:
	var im: ImmediateMesh = _outline.mesh
	im.clear_surfaces()
	var bad := problem_holes()
	var any := false
	for k in plan.holes.size():
		var e: Dictionary = plan.holes[k]
		var col := Color(1, 0.3, 0.25) if bad.has(k) else (UIStyle.GOLD if k == selected else Color(1, 1, 1, 0.35))
		if not bad.has(k) and k != selected:
			continue
		if not any:
			im.surface_begin(Mesh.PRIMITIVE_LINES)
			any = true
		var y := float(e.high) + 0.08
		var cells := {}
		for c in e.cells:
			cells[c] = true
		var h := TileCatalog.CELL * 0.5
		for c in e.cells:
			var m := Vector3(c.x * TileCatalog.CELL, y, c.y * TileCatalog.CELL)
			for side in [[Vector2i(0, -1), Vector3(-h, 0, -h), Vector3(h, 0, -h)], [Vector2i(1, 0), Vector3(h, 0, -h), Vector3(h, 0, h)],
					[Vector2i(0, 1), Vector3(h, 0, h), Vector3(-h, 0, h)], [Vector2i(-1, 0), Vector3(-h, 0, h), Vector3(-h, 0, -h)]]:
				if cells.has(c + side[0]):
					continue
				im.surface_set_color(col)
				im.surface_add_vertex(m + side[1])
				im.surface_set_color(col)
				im.surface_add_vertex(m + side[2])
	if any:
		im.surface_end()


func _push_undo() -> void:
	_undo.append(_state())
	if _undo.size() > 100:
		_undo.pop_front()
	_redo.clear()
	dirty = true


func _state() -> Dictionary:
	return {"arr": arr.copy(), "paths": paths.duplicate()}


func _restore(st: Dictionary) -> void:
	arr = st.arr
	if st.paths != paths:
		paths = st.paths
		_load_holes()
		_build_holes()
	dirty = true
	_replan()


func undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(_state())
	_restore(_undo.pop_back())


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(_state())
	_restore(_redo.pop_back())


## Move hole `k` by whole cells (x, z) and height steps (y).
func move_hole(k: int, by: Vector3i) -> void:
	if by == Vector3i.ZERO or k < 0 or k >= arr.entries.size():
		return
	_push_undo()
	arr.entries[k].offset += by
	_replan()


## Turn hole `k` by quarter turns about its middle cell (or about `pivot`, a
## cell it covers, so a carried hole stays under the hand).
func turn_hole(k: int, steps: int, pivot: Variant = null) -> void:
	if k < 0 or k >= arr.entries.size():
		return
	var e: Dictionary = arr.entries[k]
	var off: Vector3i = e.offset
	var rot := int(e.rot)
	var p: Vector2i = pivot if pivot != null else _middle_cell(k)
	var own := TileCatalog.rotate_cell(p - Vector2i(off.x, off.z), -90 * rot)
	var new_rot := posmod(rot + steps, 4)
	var np := p - TileCatalog.rotate_cell(own, 90 * new_rot)
	_push_undo()
	e.rot = new_rot
	e.offset = Vector3i(np.x, off.y, np.y)
	_replan()


func _middle_cell(k: int) -> Vector2i:
	var cells: Array = plan.holes[k].cells
	if cells.is_empty():
		return Vector2i(arr.entries[k].offset.x, arr.entries[k].offset.z)
	var sum := Vector2.ZERO
	for c in cells:
		sum += Vector2(c)
	var m := sum / cells.size()
	var best: Vector2i = cells[0]
	for c in cells:
		if Vector2(c).distance_squared_to(m) < Vector2(best).distance_squared_to(m):
			best = c
	return best


func select_hole(k: int) -> void:
	selected = posmod(k, maxi(1, holes.size()))
	if course_node:
		course_node.show_notes_for(_notes_number())
	_draw_outlines()
	_refresh_ui()


func auto_arrange() -> void:
	if not _auto_armed:
		_auto_armed = true
		_refresh_ui()
		_set_status("Press again to lay all nine out in a chain (undo brings yours back)")
		return
	_auto_armed = false
	_push_undo()
	arr = ChapterArrangement.auto(holes)
	_replan()
	fit_view()


func save() -> void:
	var err := def.save_arrangement(arr) if paths == def.holes else def.save_holes(paths, arr)
	if err == OK:
		dirty = false
		_set_status("Saved to %s" % def.path)
	else:
		_set_status("Could not save (%s)" % error_string(err))
	_refresh_ui()


## Play the handcrafted holes from `from` in this layout (unsaved changes
## too) as a connected run, coming back here afterwards.
func play_from(from: int) -> RunDirector:
	session = {"chapter": chapter_index, "arr": arr, "paths": paths, "undo": _undo, "redo": _redo, "dirty": dirty, "selected": selected}
	var keep := def.arrangement
	var keep_holes := def.holes
	def.arrangement = arr
	def.holes = paths
	var sub := def.subset(clampi(from, 0, holes.size() - 1))
	def.arrangement = keep
	def.holes = keep_holes
	var d := RunDirector.begin(get_tree(), "normal", [{"id": 1, "name": "You"}], null, -1, RunState.LENGTH, sub)
	d.return_scene = SCENE
	d.start()
	return d


func exit_to(scene: String) -> void:
	session = {}
	get_tree().change_scene_to_file(scene)


# --- Picking ---------------------------------------------------------------------------

## The hole a ray (world space) hits first: {hole, point (map space)} or {}.
func pick(ray_from: Vector3, ray_dir: Vector3) -> Dictionary:
	var inv := content.global_transform.affine_inverse()
	var o := inv * ray_from
	var d := (inv.basis * ray_dir).normalized()
	if absf(d.y) < 0.0001:
		return {}
	var best := {}
	var best_t := INF
	for k in plan.get("holes", []).size():
		var e: Dictionary = plan.holes[k]
		var cells := {}
		for c in e.cells:
			cells[c] = true
		for y in [float(e.high), (float(e.low) + float(e.high)) * 0.5, float(e.low)]:
			var t: float = (y - o.y) / d.y
			if t <= 0 or t >= best_t:
				continue
			var p: Vector3 = o + d * t
			if cells.has(Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))):
				best_t = t
				best = {"hole": k, "point": p}
				break
	return best


## Where a ray meets the level plane at height y (map space), or null.
func ray_plane(ray_from: Vector3, ray_dir: Vector3, y: float) -> Variant:
	var inv := content.global_transform.affine_inverse()
	var o := inv * ray_from
	var d := inv.basis * ray_dir
	if absf(d.y) < 0.0001:
		return null
	var t := (y - o.y) / d.y
	return o + d * t if t > 0 else null


func begin_drag(ray_from: Vector3, ray_dir: Vector3) -> bool:
	var hit := pick(ray_from, ray_dir)
	if hit.is_empty():
		return false
	select_hole(hit.hole)
	_drag = {"hole": hit.hole, "plane_y": hit.point.y, "start_hit": hit.point, "start_off": arr.entries[hit.hole].offset, "moved": false}
	return true


func drag_to(ray_from: Vector3, ray_dir: Vector3) -> void:
	if _drag.is_empty():
		return
	var p: Variant = ray_plane(ray_from, ray_dir, _drag.plane_y)
	if p == null:
		return
	var dv: Vector3 = p - _drag.start_hit
	var cells := Vector3i(roundi(dv.x / TileCatalog.CELL), 0, roundi(dv.z / TileCatalog.CELL))
	var off: Vector3i = _drag.start_off + cells
	_drag.off = off
	_drag.moved = _drag.moved or cells != Vector3i.ZERO
	_place_holder(_drag.hole, off, int(arr.entries[_drag.hole].rot))


func end_drag() -> void:
	if _drag.is_empty():
		return
	var d := _drag
	_drag = {}
	if d.has("off") and d.off != arr.entries[d.hole].offset:
		move_hole(d.hole, d.off - arr.entries[d.hole].offset)
	else:
		_place_holder(d.hole, arr.entries[d.hole].offset, int(arr.entries[d.hole].rot))


## Turn or raise the picked hole; while carrying one, it turns about the
## cell under the hand and the carry carries on from there.
func turn_selected(steps: int) -> void:
	if not _drag.is_empty():
		var k: int = _drag.hole
		var off: Vector3i = _drag.get("off", arr.entries[k].offset)
		arr.entries[k].offset = off
		var g: Vector3 = _drag.start_hit + Vector3(off - _drag.start_off) * Vector3(TileCatalog.CELL, 0, TileCatalog.CELL)
		turn_hole(k, steps, Vector2i(roundi(g.x / TileCatalog.CELL), roundi(g.z / TileCatalog.CELL)))
		_drag.start_off = arr.entries[k].offset
		_drag.start_hit = g
		_drag.erase("off")
		return
	turn_hole(selected, steps)


func raise_selected(steps: int) -> void:
	var k: int = _drag.hole if not _drag.is_empty() else selected
	end_drag()
	move_hole(k, Vector3i(0, steps, 0))


# --- Scene -----------------------------------------------------------------------------

func _build_room() -> void:
	var theme := HoleTheme.get_theme("dungeon")
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = theme.palette.shadow
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#6A6390")
	e.ambient_light_energy = 1.0
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-60, 25, 0)
	key.light_color = Color("#F2D7A8")
	key.shadow_enabled = true
	HoleTheme.apply_shadow_quality(key)
	add_child(key)


## Map extent in map space: [centre, width].
func _extent() -> Array:
	var lo := Vector2(INF, INF)
	var hi := -lo
	var top := 0.0
	for e in plan.get("holes", []):
		for c in e.cells:
			lo = lo.min(Vector2(c) * TileCatalog.CELL)
			hi = hi.max(Vector2(c) * TileCatalog.CELL)
		top = maxf(top, float(e.high))
	if lo.x == INF:
		return [Vector3.ZERO, 10.0]
	var mid := (lo + hi) * 0.5
	return [Vector3(mid.x, top * 0.5, mid.y), maxf(hi.x - lo.x, hi.y - lo.y) + TileCatalog.CELL * 2]


func fit_view() -> void:
	var ex := _extent()
	if is_vr:
		var s := VR_FIT / float(ex[1])
		table.scale = Vector3.ONE * s
		table.position = Vector3(0, TABLE_HEIGHT, -TABLE_DISTANCE) - (ex[0] as Vector3) * s
	elif desk_camera:
		desk_focus = ex[0]
		desk_dist = float(ex[1]) * 1.25
		desk_yaw = 0.0
		desk_pitch = DESK_PITCH
		_place_camera()


# --- UI --------------------------------------------------------------------------------

func _build_ui() -> void:
	var panel := UIStyle.frame(0.92)
	panel.custom_minimum_size = PANEL_SIZE
	panel.size = PANEL_SIZE
	_ui = panel
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	col.add_child(UIStyle.label("Chapter map", 22, UIStyle.GOLD))
	var crow := HBoxContainer.new()
	crow.add_child(_button("<", func(): _step_chapter(-1), 20, 40))
	_title = UIStyle.label("", 18)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crow.add_child(_title)
	crow.add_child(_button(">", func(): _step_chapter(1), 20, 40))
	col.add_child(crow)
	var srow := HBoxContainer.new()
	srow.add_child(_button("< Hole", func(): select_hole(selected - 1), 16, 38))
	_sel_label = UIStyle.label("", 16, UIStyle.GOLD, true)
	_sel_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sel_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	srow.add_child(_sel_label)
	srow.add_child(_button("Hole >", func(): select_hole(selected + 1), 16, 38))
	col.add_child(srow)
	# The picked hole.
	_row(col, [["Edit this hole", edit_hole], ["Play from here", func(): play_from(selected)]], 17, 40)
	_row(col, [["Turn left", func(): turn_selected(1)], ["Turn right", func(): turn_selected(-1)],
			["Lower", func(): raise_selected(-1)], ["Raise", func(): raise_selected(1)]])
	var nudge: Array = []
	for b in [["North", Vector3i(0, 0, -1)], ["South", Vector3i(0, 0, 1)], ["West", Vector3i(-1, 0, 0)], ["East", Vector3i(1, 0, 0)]]:
		var by: Vector3i = b[1]
		nudge.append([b[0], func(): move_hole(selected, by)])
	_row(col, nudge)
	_row(col, [["Play it earlier", func(): swap_hole(-1)], ["Play it later", func(): swap_hole(1)]])
	# The whole course.
	col.add_child(UIStyle.label("Course", 15, UIStyle.MUTED))
	var main := _row(col, [["Undo", undo], ["Redo", redo], ["Save", save]], 16, 38)
	_save_button = main[2]
	col.add_child(_button("Play all nine", func(): play_from(0), 16, 38))
	_auto_button = _row(col, [["Lay out in a chain", auto_arrange], ["Fit to terraces", fit_to_course]])[0]
	var view := _row(col, [["Course", toggle_course], ["Notes", toggle_notes]])
	_course_button = view[0]
	_notes_button = view[1]
	col.add_child(UIStyle.label("Problems", 15, UIStyle.MUTED))
	_problems = UIStyle.label("", 14, UIStyle.TEXT, true)
	_problems.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Takes the height that is left and scrolls when there are many, so the
	# buttons under it always stay on the panel.
	var pscroll := ScrollContainer.new()
	pscroll.name = "Problems"
	pscroll.custom_minimum_size = Vector2(0, 60)
	pscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pscroll.add_child(_problems)
	col.add_child(pscroll)
	_status = UIStyle.label("", 14, UIStyle.MUTED, true)
	col.add_child(_status)
	_row(col, [["Hole builder", func(): guard_unsaved(exit_to.bind(WORKSHOP_SCENE))], ["Main menu", func(): guard_unsaved(exit_to.bind(MENU_SCENE))]])
	# Shown instead of the buttons while asking about unsaved changes.
	_main_col = col
	_ask = VBoxContainer.new()
	_ask.add_theme_constant_override("separation", 10)
	_ask.visible = false
	panel.add_child(_ask)


## Buttons side by side sharing the width: [[text, callable], ...]. Returns them.
func _row(parent: Control, items: Array, size := 15, height := 36) -> Array:
	var r := HBoxContainer.new()
	var out: Array = []
	for it in items:
		var b := _button(it[0], it[1], size, height)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.add_child(b)
		out.append(b)
	parent.add_child(r)
	return out


## Run `then`, asking first when the layout has unsaved changes.
func guard_unsaved(then: Callable) -> void:
	if not dirty:
		then.call()
		return
	for c in _ask.get_children():
		c.queue_free()
	_ask.add_child(UIStyle.label("The layout has changes that are not saved.", 18, UIStyle.TEXT, true))
	_ask.add_child(_button("Save, then go on", func():
		save()
		_close_ask()
		if not dirty:
			then.call(), 18, 46))
	_ask.add_child(_button("Throw the changes away", func():
		_close_ask()
		then.call(), 18, 46))
	_ask.add_child(_button("Stay here", _close_ask, 18, 46))
	_main_col.visible = false
	_ask.visible = true


func _close_ask() -> void:
	_ask.visible = false
	_main_col.visible = true


func _button(text: String, cb: Callable, size := 18, height := 40) -> Button:
	var b := UIStyle.button(text, size, height)
	b.name = text.replace(" ", "").replace("<", "Prev").replace(">", "Next")
	b.pressed.connect(cb)
	b.focus_mode = Control.FOCUS_NONE
	return b


func _step_chapter(d: int) -> void:
	if chapters.size() < 2:
		return
	guard_unsaved(func():
		open_chapter(posmod(chapter_index + d, chapters.size()))
		fit_view())


func _set_status(t: String) -> void:
	_status_text = t
	if _status:
		_status.text = t


func _refresh_ui() -> void:
	if _title == null or def == null:
		return
	_title.text = def.label(chapter_index + 1)
	if selected < holes.size():
		var h: HoleData = holes[selected]
		var e: Dictionary = arr.entries[selected]
		_sel_label.text = "%d  %s (par %d)\nturned %d°, height %+d" % [def.random_holes + selected + 1, h.hole_name, h.par, int(e.rot) * 90, (e.offset as Vector3i).y]
	var lines: Array = []
	for p in plan.get("problems", []):
		lines.append("• " + String(p.text))
	_problems.add_theme_color_override("font_color", UIStyle.TEXT if lines.is_empty() else Color(1, 0.55, 0.45))
	if lines.is_empty():
		lines.append("None: every hole is clear and joined by a walkway")
	var past := past_terrace()
	for k in past:
		lines.append("• Hole %d reaches %d %s past its terrace" % [def.random_holes + k + 1, past[k], "square" if past[k] == 1 else "squares"])
	_problems.text = "\n".join(lines)
	_save_button.text = "Save *" if dirty else "Save"
	if _notes_button:
		_notes_button.text = "Notes: all" if all_notes else "Notes: this hole"
	if _course_button:
		_course_button.text = "Course: on" if show_course and def.course != "" else "Course: off"
	_auto_button.text = "Sure?" if _auto_armed else "Lay out in a chain"
	_status.text = _status_text


# --- Desktop ---------------------------------------------------------------------------

func _build_desktop() -> void:
	desk_camera = Camera3D.new()
	desk_camera.name = "DeskCamera"
	desk_camera.fov = 50
	desk_camera.far = 1000
	add_child(desk_camera)
	var layer := CanvasLayer.new()
	add_child(layer)
	# Scrolls when the window is shorter than the panel.
	var scroll := ScrollContainer.new()
	scroll.name = "PanelScroll"
	scroll.anchor_bottom = 1.0
	scroll.offset_left = 16
	scroll.offset_top = 16
	scroll.offset_right = 16 + PANEL_SIZE.x + 12
	scroll.offset_bottom = -16
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(_ui)
	layer.add_child(scroll)
	var hint := UIStyle.label("H  controls", 15, UIStyle.GOLD)
	hint.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hint.offset_left = -130
	hint.offset_top = 14
	hint.offset_right = -16
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	layer.add_child(hint)
	_help = UIStyle.frame(0.94)
	_help.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_help.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_help.offset_top = 44
	_help.offset_right = -16
	_help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help.add_child(UIStyle.label(DESK_HELP.replace("\r", ""), 15))
	_help.visible = false
	layer.add_child(_help)


func _place_camera() -> void:
	if desk_camera == null:
		return
	var off := Basis(Vector3.UP, desk_yaw) * Basis(Vector3.RIGHT, -desk_pitch) * Vector3(0, 0, desk_dist)
	desk_camera.position = desk_focus + off
	desk_camera.look_at(desk_focus, Vector3.UP)
	var view := get_viewport().get_visible_rect().size
	if view.x > 0 and view.y > 0:
		var half_w := desk_dist * tan(deg_to_rad(desk_camera.fov) / 2) * view.x / view.y
		desk_camera.h_offset = -clampf((PANEL_SIZE.x + 32.0) / view.x, 0.0, 0.6) * half_w


func _process(delta: float) -> void:
	if not is_equal_approx(table.scale.x, _labels_at):
		_size_labels()
	if is_vr or desk_camera == null:
		return
	var v := Vector2.ZERO
	if not Input.is_key_pressed(KEY_CTRL):
		if Input.is_key_pressed(KEY_W):
			v.y -= 1
		if Input.is_key_pressed(KEY_S):
			v.y += 1
		if Input.is_key_pressed(KEY_A):
			v.x -= 1
		if Input.is_key_pressed(KEY_D):
			v.x += 1
	if v != Vector2.ZERO:
		desk_pan(v.normalized() * desk_dist * 0.8 * delta)
	_place_camera()


func desk_pan(v: Vector2) -> void:
	desk_focus += Basis(Vector3.UP, desk_yaw) * Vector3(v.x, 0, v.y)


func desk_ray(screen: Vector2) -> Array:
	return [desk_camera.project_ray_origin(screen), desk_camera.project_ray_normal(screen)]


func _over_ui(screen: Vector2) -> bool:
	var r := _ui.get_global_rect()
	r.size.y = maxf(r.size.y, get_viewport().get_visible_rect().size.y)
	return r.has_point(screen)


func _unhandled_input(event: InputEvent) -> void:
	if is_vr:
		return
	if event is InputEventMouseButton:
		_desk_button(event)
	elif event is InputEventMouseMotion:
		_desk_motion(event)
	elif event is InputEventKey and event.pressed and not event.echo:
		_desk_key(event)


func _desk_button(e: InputEventMouseButton) -> void:
	_mouse = e.position
	match e.button_index:
		MOUSE_BUTTON_LEFT:
			if e.pressed:
				if not _over_ui(e.position):
					var r := desk_ray(e.position)
					begin_drag(r[0], r[1])
			else:
				end_drag()
		MOUSE_BUTTON_RIGHT:
			_right = {"start": e.position} if e.pressed else {}
		MOUSE_BUTTON_MIDDLE:
			_middle = e.pressed
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if e.pressed and not _over_ui(e.position):
				desk_dist = clampf(desk_dist * (0.9 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 4.0, 400.0)
				_place_camera()


func _desk_motion(e: InputEventMouseMotion) -> void:
	_mouse = e.position
	if not _drag.is_empty():
		var r := desk_ray(e.position)
		drag_to(r[0], r[1])
	elif not _right.is_empty() and not Input.is_key_pressed(KEY_SHIFT):
		desk_yaw -= e.relative.x * DESK_ORBIT_SPEED
		desk_pitch = clampf(desk_pitch + e.relative.y * DESK_ORBIT_SPEED, deg_to_rad(10), deg_to_rad(88))
		_place_camera()
	elif _middle or (not _right.is_empty() and Input.is_key_pressed(KEY_SHIFT)):
		var k := desk_dist * 0.0015
		desk_pan(Vector2(-e.relative.x, -e.relative.y) * k)
		_place_camera()


func _desk_key(e: InputEventKey) -> void:
	var ctrl := e.ctrl_pressed
	match e.keycode:
		KEY_Q:
			turn_selected(1)
		KEY_E:
			turn_selected(-1)
		KEY_R, KEY_PAGEUP:
			raise_selected(1)
		KEY_F, KEY_PAGEDOWN:
			raise_selected(-1)
		KEY_TAB:
			select_hole(selected + (-1 if e.shift_pressed else 1))
		KEY_UP:
			move_hole(selected, Vector3i(0, 0, -1))
		KEY_DOWN:
			move_hole(selected, Vector3i(0, 0, 1))
		KEY_LEFT:
			move_hole(selected, Vector3i(-1, 0, 0))
		KEY_RIGHT:
			move_hole(selected, Vector3i(1, 0, 0))
		KEY_Z:
			if ctrl and e.shift_pressed:
				redo()
			elif ctrl:
				undo()
		KEY_Y:
			if ctrl:
				redo()
		KEY_S:
			if ctrl:
				save()
		KEY_P:
			play_from(selected)
		KEY_HOME:
			fit_view()
		KEY_H, KEY_F1:
			if _help:
				_help.visible = not _help.visible
		KEY_ESCAPE:
			if not _drag.is_empty():
				var k: int = _drag.hole
				_drag = {}
				_place_holder(k, arr.entries[k].offset, int(arr.entries[k].rot))
			elif Time.get_ticks_msec() / 1000.0 - _esc_time < 1.5:
				guard_unsaved(exit_to.bind(MENU_SCENE))
			else:
				_esc_time = Time.get_ticks_msec() / 1000.0
				_set_status("Esc again to leave for the main menu%s" % (" (unsaved changes)" if dirty else ""))
		_:
			return
	get_viewport().set_input_as_handled()


# --- VR --------------------------------------------------------------------------------

func _build_vr() -> void:
	if _xr_available():
		get_viewport().use_xr = true
	origin = XROrigin3D.new()
	add_child(origin)
	camera = XRCamera3D.new()
	camera.position = Vector3(0, 1.6, 0)
	camera.near = 0.02
	origin.add_child(camera)
	left = _make_hand("left_hand", "LeftHand")
	right = _make_hand("right_hand", "RightHand")
	pointer = VRPointer.new()
	pointer.name = "Pointer"
	pointer.tracker = "right_hand"
	origin.add_child(pointer)
	pointer.set_physics_process(false)
	palette = VRPanel.create(PANEL_SIZE, PANEL_WIDTH)
	palette.position = PANEL_OFFSET
	palette.rotation_degrees = Vector3(PANEL_TILT_DEG, 0, 0)
	left.add_child(palette)
	palette.set_ui(_ui)


func _make_hand(tracker: String, node_name: String) -> XRController3D:
	var c := XRController3D.new()
	c.name = node_name
	c.tracker = tracker
	c.pose = "grip"
	origin.add_child(c)
	_hands[node_name] = {"grip": false, "trigger": false, "ax": false, "by": false, "sx": true, "sy": true, "last": Vector3.ZERO}
	return c


func _read(hand: XRController3D) -> Dictionary:
	return VRPointer.read_hand(hand, fake_input)


func _physics_process(delta: float) -> void:
	if is_vr:
		vr_step(delta)


## The right hand's ray (world): the pointer's aim pose, -Z.
func vr_ray() -> Array:
	return [pointer.global_position, -pointer.global_basis.z]


func vr_step(delta: float) -> void:
	var li := _read(left)
	var ri := _read(right)
	var ls: Dictionary = _hands[left.name]
	var rs: Dictionary = _hands[right.name]
	var trig_down: bool = ri.trigger > TRIGGER_PRESS and not rs.trigger
	var trig_up: bool = ri.trigger < TRIGGER_RELEASE and rs.trigger
	if trig_down:
		_trigger_on_panel = pointer.hovered != null
	var on_panel := _trigger_on_panel if rs.trigger or trig_down else pointer.hovered != null
	pointer.step(ri.trigger if (on_panel or not rs.trigger) else 0.0, ri.stick if pointer.hovered else Vector2.ZERO, delta)
	var ray := vr_ray()
	if trig_down:
		rs.trigger = true
		if not _trigger_on_panel:
			begin_drag(ray[0], ray[1])
	elif trig_up:
		rs.trigger = false
		_trigger_on_panel = false
		end_drag()
	elif rs.trigger and not _trigger_on_panel:
		drag_to(ray[0], ray[1])
	# Stick: turn / raise the picked hole (not while pointing at the palette).
	if pointer.hovered == null:
		var st: Vector2 = ri.stick
		if absf(st.x) > STICK_FLICK and rs.sx:
			rs.sx = false
			turn_selected(-1 if st.x > 0 else 1)
		elif absf(st.x) < STICK_REST:
			rs.sx = true
		if absf(st.y) > STICK_FLICK and rs.sy:
			rs.sy = false
			raise_selected(1 if st.y > 0 else -1)
		elif absf(st.y) < STICK_REST:
			rs.sy = true
	_grips(li, ri, ls, rs)
	if ri.ax and not rs.ax:
		play_from.call_deferred(selected)
	if ri.by and not rs.by:
		select_hole(selected + 1)
	if li.ax and not ls.ax:
		undo()
	if li.by and not ls.by:
		redo()
	rs.ax = ri.ax
	rs.by = ri.by
	ls.ax = li.ax
	ls.by = li.by


## Grip slides the table with the hand; both grips scale it about their middle.
func _grips(li: Dictionary, ri: Dictionary, ls: Dictionary, rs: Dictionary) -> void:
	for pair in [[left, li, ls], [right, ri, rs]]:
		var st: Dictionary = pair[2]
		var g: float = pair[1].grip
		if g > GRIP_PRESS and not st.grip:
			st.grip = true
			st.last = (pair[0] as Node3D).global_position
		elif g < GRIP_RELEASE and st.grip:
			st.grip = false
	var lp := left.global_position
	var rp := right.global_position
	if ls.grip and rs.grip:
		var dist := lp.distance_to(rp)
		var mid := (lp + rp) * 0.5
		if _two.is_empty():
			_two = {"dist": maxf(dist, 0.01), "mid": mid}
		else:
			var k := clampf(dist / float(_two.dist), 0.5, 2.0)
			var s := clampf(table.scale.x * k, 0.002, 1.0) / table.scale.x
			table.position = mid + (table.position - _two.mid) * s
			table.scale *= s
			_two = {"dist": maxf(dist, 0.01), "mid": mid}
	else:
		_two = {}
		for pair in [[left, ls], [right, rs]]:
			var st: Dictionary = pair[1]
			if st.grip:
				var p := (pair[0] as Node3D).global_position
				table.position += p - st.last
	ls.last = lp
	rs.last = rp
