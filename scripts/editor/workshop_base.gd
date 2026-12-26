extends Node3D
## Hole workshop, layer 1 of 5: the scene (room, bench, table), the hole being
## edited, autosave, the model built in 2 m pieces, and where the tool points.
## The workshop is split into layers that extend each other, all one node:
##   workshop_base.gd -> workshop_ball.gd (test ball) -> workshop_tools.gd
##   (tools, carrying, cursor, zoom, play/save) -> workshop_palette.gd (wrist
##   palette UI) -> workshop.gd (VR and desktop input; the scene script).
## A lower layer that needs something from a higher one calls a stub below,
## which the higher layer overrides. Shared state lives here.


const MENU_SCENE := "res://menu.tscn"
const GAME_SCENE := "res://main.tscn"
const SCENE := "res://workshop.tscn"
## Autosave files. Tests and screenshot tools point these elsewhere so they
## never overwrite the hole Casey is working on.
static var AUTOSAVE := "user://workshop_autosave.json"
static var AUTOSAVE_PATH := "user://workshop_autosave_path.txt"

# --- Bench and table ---------------------------------------------------------------
## The bench is a low stone plinth well below the model, so the hole can be
## slid and zoomed without running into it (Casey, 2026-11-29: the waist-high
## bench got in the way). The model starts floating at TABLE_HEIGHT.
const BENCH_HEIGHT := 0.3          # top of the plinth (m)
const BENCH_SIZE := Vector3(1.8, 0.3, 1.1)
const TABLE_HEIGHT := 0.85         # where the model's stone base starts (m). GUESS
const BENCH_DISTANCE := 0.75       # bench centre in front of the player (m)
## Model scale steps (model metres per hole metre) the zoom snaps to.
const SCALE_STEPS := [0.05, 0.2, 1.0]
const SCALE_SNAP := 0.15           # snap when within 15% of a step
const MIN_SCALE := 0.015
const MAX_SCALE := 1.0
## Letting go of a zoom at or above this scale plays the hole at life size.
const LIFE_SIZE_PLAY := 0.6
const GRID_MARGIN := 4             # grid cells drawn past the hole on every side

# --- Hands ---------------------------------------------------------------------------
const GRIP_PRESS := 0.6
const GRIP_RELEASE := 0.3
const TRIGGER_PRESS := 0.6
const TRIGGER_RELEASE := 0.3
const STICK_FLICK := 0.7
const STICK_REST := 0.3
## The tool tip sits this far in front of the fist (grip pose -Z), m. GUESS.
const TIP_OFFSET := Vector3(0, -0.01, -0.07)
## How far above or below a tile's floor (in real metres) the tip can be and
## still pick it up with the grip; farther away the grip slides the hole.
const GRAB_ABOVE := 0.12
const GRAB_BELOW := 0.05
## Wrist palette, relative to the left controller (m, degrees). GUESS.
const PALETTE_OFFSET := Vector3(0.0, 0.1, 0.02)
const PALETTE_TILT_DEG := -35.0
const PALETTE_WIDTH := 0.34
## The palette's layout size (UI pixels). Everything must fit inside it:
## the VR quad shows only this much (test_workshop checks it, with one
## tool's own row showing at a time).
const PALETTE_SIZE := Vector2(470, 740)

## Set by tests to build the VR bench without a headset.
static var force_vr := false
## The hole being edited; survives playing it and coming back.
static var session: HoleEdit = null

var edit: HoleEdit
var is_vr := false

## Tool state shared by VR and desktop.
var tool := "paint"                 # paint, erase, edges, ball, select, slope, shape, smooth, flatten, wall, raise, ramp
var brush := "plaza"                # a TileCatalog id or a HoleEdit.OBJECTS type
var rotation_deg := 0               # rotation for new tiles (90 steps) and objects
var layer := 0                      # height step new tiles go on
var snap := true                    # objects snap to 0.25 m / 15 degrees
## Free height: objects go at the tip's height (snapped to FREE_SNAP while
## Snap is on), even in the air, instead of on the floor. The cup stays on
## the floor.
var free_height := false
const FREE_SNAP := 0.05
## Small floor brush (sculpt squares): width in squares and height in
## FINE_STEP units. Stick left/right sizes it, up/down raises it.
const FINE_BRUSH := "fine"
## Bridge brush: the same small squares on layer 1, as decks that floor can
## pass under (they need Sculpt.HEADROOM of clear space below).
const DECK_BRUSH := "deck"
const FINE_SIZES := [1, 2, 4, 8]
## Every tool, in panel and Tab order: the panel's rows are TOOL_ROWS.
const TOOLS := ["paint", "erase", "edges", "wall", "snow", "slope", "raise", "smooth", "flatten", "ramp", "shape", "select", "ball"]
const TOOL_ROWS := {"Build": ["paint", "erase", "edges", "wall", "snow"],
		"Ground": ["slope", "raise", "smooth", "flatten", "ramp"],
		"More": ["shape", "select", "ball"]}
const FINE_STEP := 0.125            # quarter of a tile height step (m)
var fine_size := 2
var fine_level := 0
## Small tiles (SmallTiles): tile brushes put down a half-size copy made of
## small floor, on the 0.25 m grid at the small floor height (fine_level).
var small_tiles := false
var _small_last := Vector2i(1 << 30, 0)   # where the current drag last put one
## Folder new saves go to (Casey, 2026-12-03): "dungeon" or "neutral", for
## set pieces and polished holes alike.
var save_folder := "dungeon"
## The last copied selection, for Paste.
var _clipboard := {}
## Pieces page: the piece whose tags are shown, Try in generator results.
var _piece_sel: SetPiece = null
var _try_results: Array = []
var _trying := false
var _paste_button: Button
var _carry_row: Control
var _folder_button: Button
var _name_folder_button: Button
var _piece_box: Control
var _piece_title: Label
var _piece_diff: Label
var _piece_diff_max: Label
var _piece_combat: Button
var _piece_theme: Button
var _piece_size: Label
var _try_button: Button
var _try_play: Array = []          # Play 1..3 buttons
## A pipe just placed whose exit the next trigger press sets (-1 = none).
var _pipe_pending := -1
var _rail_mode := true              # this Edges drag places (true) or removes rails
var _snow_mode := true              # this Snow drag lays (true) or clears snow

## Drop-ball test (Ball tool): a real GolfBall rolls in a hidden life-size copy
## of the hole (its own physics world, like HoleBot), shown on the model as a
## marker with a trail. Trigger press picks the ball up at the tip, release
## lets it go with the hand's speed (scaled to the hole, capped at a full
## desktop putt), so a still release drops it and a flick rolls it.
const BALL_MARKER_MIN := 0.006      # marker radius on the model, real metres
const TRAIL_POINTS := 900
var sim_ball: GolfBall
var ball_marker: MeshInstance3D
var _sim: Dictionary = {}           # {vp, world} while built
var _sim_dirty := true
var _ball_held := false
var _ball_track: Array = []         # recent [time, hole point] while held
var _ball_drop := {}                # pending drop: {at: Vector3, vel: Vector3, wait}
var _trail: PackedVector3Array = []
var _trail_mesh: MeshInstance3D
var _sim_time := 0.0

## Box select: the Select tool's trigger drag marks a box of cells. Grip
## inside it carries everything in it (whole cells, raise with the stick);
## Copy on the palette makes a copy follow the right hand and each trigger
## pull stamps one down (grip or B stops); Delete removes it all.
var sel_lo := Vector2i.ZERO
var sel_hi := Vector2i.ZERO
var has_selection := false
var sel_box: MeshInstance3D
var _sel_start := Vector2i.ZERO
var _selecting := false
var _clip_serial := 0

## Slope tool: trigger on small floor grabs the nearest grid point; moving
## the hand up or down pulls it (the point follows the tip's height in the
## hole), and points within the radius follow with a smooth falloff. Stick
## left/right sets the radius. Heights snap to SLOPE_SNAP unless Snap is off.
const SLOPE_RADII := [0.0, 0.5, 1.0, 2.0, 4.0]
const SLOPE_SNAP := 0.05
## Warn when a square gets steeper than this (degrees); the ramp tile is 14.
const SLOPE_WARN_DEG := 20.0
var slope_radius := 1.0
var slope_cursor: MeshInstance3D
var _slope := {}                    # while pulling: {v, start_y, region, base}
var _last_rebuild := 0.0
## Smooth / Flatten brushes (tools "smooth" and "flatten"): radius on the
## stick (shared with Slope). Flatten takes the height where the trigger is
## pressed (snapped to 5 cm with Snap on) and holds everything it passes at
## exactly that height, so ledges line up; Smooth evens out bumps while held.
var _brushing := false
## Smooth brush modes (palette toggles): heights (across steps too) and edges
## (round off the outline with half squares).
var smooth_heights := true
var smooth_edges := true
var _flat_target := 0.0
var _brush_layer := 0

## Shape tool: trigger drag draws a freehand outline on the floor (not tied to
## the grid). Trigger inside the outline then pulls it: a flat top whose skirt
## slopes away over the slope radius (stick), or a dome. Palette buttons fill
## it with small floor, flat at the brush height or draped over the ground.
var shape := PackedVector2Array()
var shape_dome := false
## Fill makes a round edge along the outline (2026-12-08) instead of 45
## degree half squares.
var round_fill := true
var _round_button: Button
var _wall_buttons := []             # [key, Button] in the wall row
var shape_line: MeshInstance3D
var _drawing := false
var _draw_points := PackedVector2Array()
var _draw_y := 0.0
## Wall tool (Casey, 2026-12-08: curved walls the ball can ride): trigger
## drag on open floor draws a freehand line that becomes one smooth curved
## wall (CurveWall); ending near the start makes a loop. Trigger on one of a
## wall's handles drags that point; on the wall between handles adds a point
## there and drags it. The palette's wall row sets the current wall's height
## and thickness, makes it a loop or not, and deletes a point or the wall.
## Raise brush (tool "raise"): trigger held raises (or, with Lower picked,
## lowers) the floor under it, most in the middle, at RAISE_SPEED; radius on
## the stick like Slope. Over a tile it lays small floor first. Ramp tool:
## trigger at one height, drag, let go at another: the floor between gets an
## even slope, as wide as the brush diameter (at least half a metre).
const RAISE_SPEED := 0.25           # m/s in the middle of the brush. GUESS
var raise_down := false
var _raise_last := 0
var _ramp := {}                     # while dragging: {a, ha, layer}
var _raise_row: Control
var _raise_button: Button
var _lower_button: Button
var wall_index := -1                # the current wall (last drawn or edited)
var wall_point := -1                # its last grabbed handle
var _wall_drag := {}                # while dragging a handle: {wall, point}
var _wall_drawing := false
var _wall_points := PackedVector2Array()
var _wall_y := 0.0
var wall_handles: MeshInstance3D
var _handles_key := ""
var _wall_row: Control
var _wall_label: Label
var _wall_loop_button: Button
var _wall_bank_button: Button
var _piece_list: VBoxContainer
var _name_target := "hole"          # the keyboard names the hole or a new set piece
var _smooth_row: Control
var _smooth_heights_button: Button
var _smooth_edges_button: Button
var _shape_row: Control
var _dome_button: Button
var _free_button: Button
## Palette browsing (2026-12-03): category tabs, page tabs, the Small toggle,
## the name line over each picture grid, and which categories are showing.
var _cat_buttons := {}
var _part_buttons := []             # [label, Button] in the moving-part settings box
var _piece_buttons := {}
var _tab_buttons := {}
var _small_button: Button
var _tile_name: Label
var _obj_name: Label
var _hover_brush := ""
var _tile_cat := "Floor"
var _obj_cat := "Props"
## The moving part the Objects page's settings change: the last one placed
## or moved (-1 = none).
var part_index := -1
var _part_box: Control
var _part_label: Label
var drop_line: MeshInstance3D
var _name_edit: Label
var _typed := ""
var _lower := false
var _delete_armed := ""
var _report_line := ""
var _report_time := 0
var _report_queued := false
var _sel_row: Control

## Node the hole is built under; its local space is hole metres.
var table: Node3D
var content: Node3D
var hole_root: Node3D
var bench: Node3D
var ghost: Node3D
var cursor: MeshInstance3D
var edge_cursor: MeshInstance3D
var fine_cursor: MeshInstance3D
var grid: MeshInstance3D
var status_label: Label3D

# VR
var origin: XROrigin3D
var camera: XRCamera3D
var left: XRController3D
var right: XRController3D
var pointer: VRPointer
var palette: VRPanel
## Tests fill this per controller name ("LeftHand"/"RightHand") with
## {grip, trigger, stick, ax, by}; the controllers are not read then.
var fake_input := {}
var _hands := {}                    # controller name -> state dictionary
var _two_hand := {}                 # world grab with both grips
var _trigger_on_panel := false

# Desktop
var desk_camera: Camera3D
var _desk_tool_down := false
var _desk_pan := false
var _desk_yaw := 0.0

# UI
var _ui: Control
var _pages := {}
var _status: Label
var _said := ""                     # the note's own text, while a hint covers it
var _title_label: Label
var _undo_button: Button
var _redo_button: Button
var _open_folds := {}               # Open page: section title -> folded out
var _help_back := "Tiles"           # the page Help was opened from
var _par_label: Label
var _clear_button: Button
var _scenery_button: Button
var _course_button: Button
## The chapter course shown round the hole (Course), when switched on;
## `course_wanted` keeps it on over a test play.
var course_view: Course
static var course_wanted := false
var _course_others: Array = []      # the chapter's other holes, placed
var _course_pads_sig := 0
var _course_timer: Timer
var _notes_at := 0.0                # table scale the course's notes were last sized for
## The hole's chapter slot: {chapter, slot, xf (hole to course space),
## terrace} or {} (ChapterDef.owning; xf and terrace only with a course).
var slot_info := {}
var terrace_line: Node3D
var cells_past := 0                 # cells of the hole past its terrace's edge
## A hole file to open when the workshop starts (the chapter map's "Edit
## this hole"), "" = none.
static var open_next := ""
var _slot_button: Button
var _slot_list: VBoxContainer
var _slot_chapter := 0
var _save_button: Button
var _ask_label: Label
var _ask_row: VBoxContainer
var _brush_buttons := {}
var _tool_buttons := {}
var _snap_button: Button
var _open_list: VBoxContainer
var _gen_difficulty := 2
var _gen_label: Label
var _busy := false
var _rebuild_queued := false
var _ghost_key := ""
var _carried := {}                  # what a hand is holding: {kind, data, hand, r, layer}


func _ready() -> void:
	edit = _take_session()
	edit.changed.connect(_on_changed)
	is_vr = force_vr or _xr_available()
	_build_room()
	_build_table()
	_build_ui()
	if is_vr:
		_build_vr()
	else:
		_build_desktop()
	refresh_slot()
	_rebuild()
	_refresh_ui()
	var next := open_next
	open_next = ""
	if next != "" and next != edit.path:
		guard_unsaved(func():
			open_hole(next, false)
			show_course(true))
	elif (next != "" or course_wanted) and not slot_info.is_empty():
		show_course(true)


static func _xr_available() -> bool:
	if "--desktop" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return false
	var xr := XRServer.find_interface("OpenXR")
	return xr != null and xr.is_initialized()


## The hole to edit: the live session, else the autosave, else a blank one.
func _take_session() -> HoleEdit:
	if session != null:
		return session
	var h: HoleData = null
	if FileAccess.file_exists(AUTOSAVE):
		h = HoleData.load_json(AUTOSAVE)
	session = HoleEdit.new(h)
	if h != null and FileAccess.file_exists(AUTOSAVE_PATH):
		session.path = FileAccess.get_file_as_string(AUTOSAVE_PATH).strip_edges()
	if h != null:
		# Work from last time that never reached its file still counts as unsaved.
		var saved := HoleData.load_json(session.path) if session.path != "" and FileAccess.file_exists(session.path) else HoleEdit.blank()
		session.dirty = saved == null or _content_of(saved) != _content_of(session.hole)
	return session


## A hole's contents as text, without its id (to compare two).
static func _content_of(h: HoleData) -> String:
	var d := h.to_dict()
	d.erase("id")
	return JSON.stringify(d, "", true)


## Start editing another hole (New, Open, Copy, Generate).
func set_hole(h: HoleData, save_path := "") -> void:
	cancel_carry()
	clear_ball()
	if edit:
		edit.changed.disconnect(_on_changed)
	edit = HoleEdit.new(h)
	edit.path = save_path
	session = edit
	edit.changed.connect(_on_changed)
	layer = 0
	_centre_table()
	refresh_slot()
	if course_view:
		show_course(not slot_info.is_empty())
	_on_changed()


## The chapter course round the hole (2026-12-14, Casey: build the holes
## around the scenery): when the hole's file is one of a chapter's handcrafted
## holes and that chapter has a course and an arrangement, the course is
## shown placed so this hole sits where the chapter map puts it. Returns
## false (and says why) when there is none. The land follows the hole as it
## is edited (_course_soon).
func show_course(on: bool) -> bool:
	if course_view:
		course_view.queue_free()
		course_view = null
	course_wanted = on
	if not on:
		_refresh_course_button()
		return true
	var why := ""
	if slot_info.is_empty():
		why = "This hole isn't in a chapter yet: pick its number with \"Use in a chapter\""
	elif (slot_info.chapter as ChapterDef).course == "":
		why = "Its chapter has no course"
	elif (slot_info.chapter as ChapterDef).arrangement == null:
		why = "Its chapter has no arrangement yet (lay it out in the chapter map)"
	if why != "":
		course_wanted = false
		_set_status(why)
		_refresh_course_button()
		return false
	var def: ChapterDef = slot_info.chapter
	_course_others.clear()
	var others := def.load_holes()
	for k in others.size():
		if k != int(slot_info.slot) and others[k]:
			var e: Dictionary = def.arrangement.entries[k]
			_course_others.append(ChapterLayout.placed(others[k], e.offset, int(e.rot)))
	course_view = Course.instance(def.course)
	course_view.name = "Course"
	course_view.collide = false
	course_view.pads = _course_pads()
	_course_pads_sig = hash(course_view.pads)
	course_view.transform = (slot_info.xf as Transform3D).affine_inverse()
	course_view.show_notes_for(hole_number())
	content.add_child(course_view)
	course_view.rebuilt.connect(_size_notes)
	_size_notes()
	_set_status("Showing %s round hole %d" % [Scenery.display_name(def.course), hole_number()])
	_refresh_course_button()
	return true


## The course's design notes, readable at any zoom of the bench.
func _size_notes() -> void:
	_notes_at = table_scale()
	if course_view:
		Course.size_labels(course_view.find_children("*", "Label3D", true, false), 0.0005, _notes_at)


## The pads of the chapter's holes, this one as it is now.
func _course_pads() -> Array:
	var def: ChapterDef = slot_info.chapter
	var mine: Dictionary = def.arrangement.entries[int(slot_info.slot)]
	return Course.pads_from(_course_others + [ChapterLayout.placed(edit.hole, mine.offset, int(mine.rot))])


## The land follows the hole: a moment after the last change that moved a
## green or a cup, it is made again in the background.
func _course_soon() -> void:
	if course_view == null:
		return
	if _course_timer == null:
		_course_timer = Timer.new()
		_course_timer.one_shot = true
		_course_timer.wait_time = 0.5
		_course_timer.timeout.connect(_course_update)
		add_child(_course_timer)
	_course_timer.start()


func _course_update() -> void:
	if course_view == null or slot_info.is_empty():
		return
	var pads := _course_pads()
	if hash(pads) != _course_pads_sig:
		_course_pads_sig = hash(pads)
		course_view.rebuild_soon(pads)


# --- The hole's place in a chapter (its slot and terrace) ----------------------------

## Look up which chapter slot the hole's file has, and the course terrace
## that goes with it. Run whenever the file or the chapters change.
func refresh_slot() -> void:
	slot_info = ChapterDef.owning(edit.path)
	if not slot_info.is_empty():
		var def: ChapterDef = slot_info.chapter
		if def.course != "" and def.arrangement:
			var e: Dictionary = def.arrangement.entries[int(slot_info.slot)]
			slot_info.xf = Course.placement_xf(e.offset, int(e.rot))
			slot_info.terrace = ChapterArrangement.terraces(Course.plan_of(Course.path_for(def.course))).get(hole_number(), {})
	_draw_terrace()


## The number the hole is played as (10-18), 0 when it is in no chapter.
func hole_number() -> int:
	return 0 if slot_info.is_empty() else (slot_info.chapter as ChapterDef).random_holes + int(slot_info.slot) + 1


## The terrace's edge on the bench, gold, and a red frame on every cell of
## the hole that lies past it. A guide only: nothing stops a hole leaving it.
func _draw_terrace() -> void:
	if terrace_line:
		terrace_line.queue_free()
		terrace_line = null
	cells_past = 0
	var t: Dictionary = slot_info.get("terrace", {})
	if t.is_empty():
		return
	terrace_line = Node3D.new()
	terrace_line.name = "Terrace"
	content.add_child(terrace_line)
	var inv := (slot_info.xf as Transform3D).affine_inverse() * Transform3D(Basis(Vector3.UP, float(t.yaw)), t.pos as Vector3)
	_add_frame(terrace_line, inv, (t.size as Vector2) / 2.0, Color(UIStyle.GOLD, 0.95), 0.12)
	var off := ChapterArrangement.cells_off(ChapterLayout.footprint(edit.hole), t, slot_info.xf)
	cells_past = off.size()
	for c in off:
		var y := (inv * Vector3.ZERO).y
		_add_frame(terrace_line, Transform3D(Basis.IDENTITY, Vector3(c.x * TileCatalog.CELL, y, c.y * TileCatalog.CELL)),
				Vector2.ONE * (TileCatalog.CELL / 2 - 0.1), Color(1, 0.25, 0.2), 0.16)


## A flat rectangular frame, drawn over everything.
static func _add_frame(parent: Node3D, xf: Transform3D, half: Vector2, color: Color, width: float) -> void:
	var mi := MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var o := [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)]
	for i in 4:
		var a: Vector2 = o[i]
		var b: Vector2 = o[(i + 1) % 4]
		var ai := a - a.sign() * width
		var bi := b - b.sign() * width
		for p: Vector2 in [a, b, bi, a, bi, ai]:
			st.add_vertex(Vector3(p.x, 0.02, p.y))
	mi.mesh = st.commit()
	var m := _flat_material(color)
	m.no_depth_test = true
	m.render_priority = 5
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = xf
	parent.add_child(mi)


func _refresh_course_button() -> void:
	if _course_button:
		_course_button.text = "Course: on" if course_view else "Course: off"


func _on_changed() -> void:
	_sim_dirty = true
	# While a slope is being pulled the model is rebuilt ten times a second
	# at most (and once on release), and autosave waits for the release.
	if not _slope.is_empty() or _brushing:
		var now := Time.get_ticks_msec() / 1000.0
		if now - _last_rebuild < 0.1:
			_refresh_ui()
			return
	_autosave_soon()
	_course_soon()
	if not _rebuild_queued:
		_rebuild_queued = true
		_rebuild.call_deferred()
	_refresh_ui()


## Autosave, at most about once a second while edits keep coming (a drag
## changes the hole every frame); `force` writes now (stroke end, play, exit).
var _autosave_time := 0
var _autosave_queued := false


func _autosave_soon() -> void:
	var now := Time.get_ticks_msec()
	if now - _autosave_time >= 1000:
		_autosave()
	elif not _autosave_queued:
		_autosave_queued = true
		get_tree().create_timer(1.0).timeout.connect(func():
			_autosave_queued = false
			if is_inside_tree():
				_autosave())


func _autosave() -> void:
	_autosave_time = Time.get_ticks_msec()
	edit.hole.save_json(AUTOSAVE)
	var f := FileAccess.open(AUTOSAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(edit.path)


# --- Room, bench, table --------------------------------------------------------------

func _build_room() -> void:
	var theme := HoleTheme.get_theme("dungeon")
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = theme.palette.shadow
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#6A6390")
	e.ambient_light_energy = 0.9
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_light_color = theme.palette.shadow
	e.fog_density = 0.04
	env.environment = e
	add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-60, 25, 0)
	key.light_color = Color("#F2D7A8")
	key.light_energy = 1.0
	key.shadow_enabled = true
	HoleTheme.apply_shadow_quality(key)
	key.directional_shadow_max_distance = 12.0
	add_child(key)
	var ground := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 8.0
	gm.bottom_radius = 8.0
	gm.height = 0.1
	ground.mesh = gm
	ground.position.y = -0.05
	ground.material_override = theme.material("stone_dark", 1)   # quiet, so the model and the panel stand out
	add_child(ground)
	# The bench: a stone table in front of the player (who starts at the origin facing -Z).
	bench = Node3D.new()
	bench.name = "Bench"
	bench.position = Vector3(0, 0, -BENCH_DISTANCE)
	add_child(bench)
	var top := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = BENCH_SIZE
	top.mesh = bm
	top.position.y = BENCH_HEIGHT - BENCH_SIZE.y / 2 - 0.004
	top.material_override = theme.material("stone_dark")
	bench.add_child(top)
	var rim := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(BENCH_SIZE.x + 0.04, 0.03, BENCH_SIZE.z + 0.04)
	rim.mesh = rm
	rim.position.y = BENCH_HEIGHT - 0.02
	rim.material_override = theme.material("gold")
	bench.add_child(rim)
	status_label = Label3D.new()
	status_label.font_size = 28
	status_label.pixel_size = 0.0009
	status_label.outline_size = 8
	status_label.position = Vector3(0, TABLE_HEIGHT - 0.1, BENCH_SIZE.z / 2)
	status_label.rotation_degrees = Vector3(-60, 0, 0)
	bench.add_child(status_label)



func _build_table() -> void:
	table = Node3D.new()
	table.name = "Table"
	add_child(table)
	content = Node3D.new()
	content.name = "Content"
	table.add_child(content)
	grid = MeshInstance3D.new()
	grid.name = "Grid"
	content.add_child(grid)
	cursor = MeshInstance3D.new()
	cursor.name = "Cursor"
	var q := BoxMesh.new()
	q.size = Vector3(TileCatalog.CELL * 0.96, 0.03, TileCatalog.CELL * 0.96)
	cursor.mesh = q
	cursor.material_override = _flat_material(Color(1, 0.85, 0.3, 0.35))
	cursor.visible = false
	content.add_child(cursor)
	edge_cursor = MeshInstance3D.new()
	edge_cursor.name = "EdgeCursor"
	var eb := BoxMesh.new()
	eb.size = Vector3(TileCatalog.CELL, 0.35, 0.12)
	edge_cursor.mesh = eb
	edge_cursor.visible = false
	content.add_child(edge_cursor)
	fine_cursor = MeshInstance3D.new()
	fine_cursor.name = "FineCursor"
	var fb := BoxMesh.new()
	fb.size = Vector3(1, 0.04, 1)
	fine_cursor.mesh = fb
	fine_cursor.visible = false
	content.add_child(fine_cursor)
	ghost = Node3D.new()
	ghost.name = "Ghost"
	content.add_child(ghost)
	_centre_table()


## Put the hole in the middle of the bench at tabletop scale.
func _centre_table() -> void:
	var lo := Vector2(INF, INF)
	var hi := -lo
	for i in edit.hole.tiles.size():
		var t: Dictionary = edit.hole.tiles[i]
		for c in HoleEdit.footprint(t.t, t.x, t.z, t.r):
			lo = lo.min(Vector2(c))
			hi = hi.max(Vector2(c))
	if lo.x == INF:
		lo = Vector2.ZERO
		hi = Vector2.ZERO
	var mid := (lo + hi) * 0.5 * TileCatalog.CELL
	var span := (hi - lo + Vector2.ONE) * TileCatalog.CELL
	# Fit the hole on the bench, but no bigger than 1:20.
	var s := minf(SCALE_STEPS[0], minf(BENCH_SIZE.x * 0.85 / span.x, BENCH_SIZE.z * 0.85 / span.y))
	table.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s),
			bench.position + Vector3(0, TABLE_HEIGHT + HoleBuilder.BASE_THICKNESS * s, 0))
	content.position = Vector3(-mid.x, 0, -mid.y)


func table_scale() -> float:
	return table.transform.basis.get_scale().x


## Rebuild the model from the hole (after any edit). Collision is switched off:
## it is a model to look at, and the hands find things by grid maths.
## The model is built in pieces, one per 2 m tile cell, as plain meshes (no
## merged CSG floor: it is only to look at). After an edit only the pieces
## whose cell or neighbouring cells changed are rebuilt (Casey 2026-11-29:
## big holes hitched when the whole model was rebuilt every change).
var _pieces := {}                   # Vector2i cell -> {node, sig}
var _pieces_hole_id := ""
## How many pieces the last rebuild made, and how long it took (ms).
var last_rebuild_pieces := 0
var last_rebuild_ms := 0
var rebuild_profile := {}


func _rebuild() -> void:
	_rebuild_queued = false
	_last_rebuild = Time.get_ticks_msec() / 1000.0
	var t0 := Time.get_ticks_usec()
	if hole_root == null or _pieces_hole_id != edit.hole.id:
		if hole_root:
			hole_root.queue_free()
		hole_root = Node3D.new()
		hole_root.name = "HoleModel"
		content.add_child(hole_root)
		_snow_sheet = null
		_snow_sig = 0
		_pieces.clear()
		_pieces_hole_id = edit.hole.id
	var t_sig := Time.get_ticks_usec()
	var sigs := _piece_signatures()
	rebuild_profile = {"signatures": (Time.get_ticks_usec() - t_sig) / 1000.0}
	for c in _pieces.keys():
		if not sigs.has(c):
			(_pieces[c].node as Node).queue_free()
			_pieces.erase(c)
	var t_lay := Time.get_ticks_usec()
	var layout := edit.get_layout()
	var layers := edit.get_layers()
	var bottom := edit.hole.min_floor_y() - HoleBuilder.BASE_THICKNESS
	rebuild_profile.layout = (Time.get_ticks_usec() - t_lay) / 1000.0
	var t_pieces := Time.get_ticks_usec()
	var made := 0
	for c in sigs:
		if _pieces.has(c) and _pieces[c].sig == sigs[c]:
			continue
		if _pieces.has(c):
			(_pieces[c].node as Node).queue_free()
		var node := Node3D.new()
		node.name = "Piece_%d_%d" % [c.x, c.y]
		hole_root.add_child(node)
		HoleBuilder.build(edit.hole, node, null, {"preview": true, "cells": {c: true}, "layout": layout, "sculpt": layers, "bottom": bottom})
		_strip(node)
		_pieces[c] = {"node": node, "sig": sigs[c]}
		made += 1
	rebuild_profile.pieces = (Time.get_ticks_usec() - t_pieces) / 1000.0
	_rebuild_snow(layout, layers, hash(sigs))
	last_rebuild_pieces = made
	last_rebuild_ms = (Time.get_ticks_usec() - t0) / 1000
	_build_grid()
	var past := cells_past
	_draw_terrace()
	if cells_past != past:
		_refresh_ui()   # the status line counts them


## The fresh snow (HoleData.snow) as one sheet over the whole model, made
## again when the snow or any floor under it changed.
var _snow_sheet: Node3D
var _snow_sig := 0


func _rebuild_snow(layout: HoleLayout, layers: Array[Sculpt], floors_sig: int) -> void:
	var sig := hash([edit.hole.snow, floors_sig]) if not edit.hole.snow.is_empty() else 0
	if sig == _snow_sig and (sig == 0 or is_instance_valid(_snow_sheet)):
		return
	_snow_sig = sig
	if is_instance_valid(_snow_sheet):
		_snow_sheet.queue_free()
	_snow_sheet = null
	if sig == 0:
		return
	var field := SnowField.from_hole(edit.hole)
	if field == null:
		return
	for o in edit.hole.objects:
		if o.type == "cup":
			field.clear_disc(HoleEdit.object_xz(o), HoleBuilder.CUP_RADIUS + 0.04)
	for t in edit.hole.tiles:
		if t.t in ["cup", "room_cup"]:
			field.clear_disc(Vector2(t.x, t.z) * TileCatalog.CELL, HoleBuilder.CUP_RADIUS + 0.04)
	_snow_sheet = SnowLayer.make(field, edit.hole, layout, layers, HoleTheme.get_theme(edit.hole.theme).palette.felt)
	if _snow_sheet:
		_snow_sheet.name = "SnowSheet"
		hole_root.add_child(_snow_sheet)


## A fingerprint per tile cell that has anything in it: its own contents and
## its four side neighbours' (rails, joins and walls depend on them), plus
## the base depth all floors are built down to.
func _piece_signatures() -> Dictionary:
	var h := edit.hole
	var bucket := {}
	var put := func(c: Vector2i, thing: Variant) -> void:
		bucket[c] = hash([bucket.get(c, 0), thing.hash()])
	for t in h.tiles:
		for c in HoleEdit.footprint(t.t, t.x, t.z, t.r):
			put.call(c, t)
	for list in [h.open_edges, h.rails]:
		for e in list:
			put.call(Vector2i(e.x, e.z), e)
	for q in h.sculpt:
		put.call(Sculpt.cell_of_fine(Vector2i(q.x, q.z)), q)
	for e in h.sculpt_rails:
		put.call(Sculpt.cell_of_fine(Vector2i(e.x, e.z)), e)
	var floors := bucket.duplicate()
	for o in h.objects:
		var xz := HoleEdit.object_xz(o)
		var oc := Vector2i(roundi(xz.x / TileCatalog.CELL), roundi(xz.y / TileCatalog.CELL))
		put.call(oc, o)
		if CurveWall.is_edge(o):
			# A round edge changes the squares in every cell it crosses.
			for wc in CurveWall.cells(o):
				put.call(wc, o)
		if CurveWall.is_wall(o):
			# Built in its middle's piece but it follows the floor all along:
			# that piece changes when any floor under it does.
			for wc in CurveWall.cells(o):
				put.call(oc, [floors.get(wc, 0)])
	var base := h.min_floor_y()
	var out := {}
	for c in bucket:
		var near := [base]
		for dv in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			near.append(bucket.get(c + dv, 0))
		out[c] = hash(near)
	return out


static func _strip(root: Node) -> void:
	HoleBuilder.look_only(root)


func _build_grid() -> void:
	var lo := Vector2i(0, 0)
	var hi := Vector2i(0, 0)
	for t in edit.hole.tiles:
		for c in HoleEdit.footprint(t.t, t.x, t.z, t.r):
			lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
			hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	lo -= Vector2i.ONE * GRID_MARGIN
	hi += Vector2i.ONE * GRID_MARGIN
	var y := layer * TileCatalog.STEP + 0.01
	var half := TileCatalog.CELL / 2
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	for x in range(lo.x, hi.x + 2):
		st.add_vertex(Vector3(x * TileCatalog.CELL - half, y, lo.y * TileCatalog.CELL - half))
		st.add_vertex(Vector3(x * TileCatalog.CELL - half, y, (hi.y + 1) * TileCatalog.CELL - half))
	for z in range(lo.y, hi.y + 2):
		st.add_vertex(Vector3(lo.x * TileCatalog.CELL - half, y, z * TileCatalog.CELL - half))
		st.add_vertex(Vector3((hi.x + 1) * TileCatalog.CELL - half, y, z * TileCatalog.CELL - half))
	grid.mesh = st.commit()
	grid.material_override = _flat_material(Color(0.83, 0.69, 0.22, 0.35))


static func _flat_material(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if c.a < 1.0 else BaseMaterial3D.TRANSPARENCY_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# --- Where the tool points -------------------------------------------------------------

## A world point in hole space (metres, the hole's own frame).
func hole_point(world: Vector3) -> Vector3:
	return content.to_local(world)


static func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))


## The tile index the grip would pick up at this world point (close enough
## above or below its floor), or -1.
func grab_tile_at(world: Vector3) -> int:
	var p := hole_point(world)
	var i := edit.tile_at(cell_of(p))
	if i < 0:
		return -1
	var floor_y: float = edit.hole.tiles[i].y * TileCatalog.STEP
	var above := (p.y - floor_y) * table_scale()
	return i if above <= GRAB_ABOVE and above >= -GRAB_BELOW else -1


## The object the grip would pick up at this world point, or -1.
func grab_object_at(world: Vector3) -> int:
	var p := hole_point(world)
	var reach := maxf(0.35, 0.03 / table_scale())
	var i := edit.object_near(Vector2(p.x, p.z), reach)
	if i < 0:
		return -1
	var floor_y: float = edit.hole.objects[i].y * TileCatalog.STEP
	var above := (p.y - floor_y) * table_scale()
	return i if above <= GRAB_ABOVE and above >= -GRAB_BELOW else -1




# --- Overridden by higher layers -----------------------------------------------------

func _refresh_ui() -> void:
	pass


func _set_status(_text: String) -> void:
	pass


func _build_ui() -> void:
	pass


func _build_vr() -> void:
	pass


func _build_desktop() -> void:
	pass


func cancel_carry() -> void:
	pass


func clear_ball() -> void:
	pass


func guard_unsaved(_then: Callable, _text := "", _drop := "") -> void:
	pass


func open_hole(_path: String, _as_copy: bool) -> void:
	pass


func _show_page(_name: String) -> void:
	pass


func _fill_piece_list() -> void:
	pass
