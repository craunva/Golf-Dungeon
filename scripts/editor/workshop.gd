extends Node3D
## The hole workshop (builder phase 1): the hole stands on a stone bench as a
## tabletop model and is built with the Quest controllers.
##
## VR controls (right hand = tool hand, left hand = palette on the wrist):
##   Grip on a tile or object: pick it up; it follows the hand on the grid
##     (green ghost = fits, red = taken). Release to drop; a red drop puts it
##     back where it was. While holding: stick left/right turns 90 degrees,
##     stick up/down raises or lowers it one height step (0.5 m).
##   Grip on empty space: slide the hole. Both grips: pull apart to zoom, push
##     together to shrink, twist to turn. Zoom snaps softly at 1:20, 1:5 and
##     1:1; letting go at life size (or pressing A) plays the hole from the tee.
##   Trigger (with the tool picked on the palette): Paint drops the palette
##     tile into every free cell the tip passes (cells next to each other join
##     on their own, outside edges get rails); a palette object is placed at
##     the tip (snapped to 0.25 m / 15 degrees unless Snap is off). Erase
##     removes what is under the tip. Edges flips the nearest edge between a
##     rail and open.
##   Right stick (not holding anything): turns / raises the paint ghost.
##   Ball: trigger picks up a test ball, release drops or flicks it.
##   Select: trigger-drag a box; grip inside it moves it; Copy stamps copies.
##   Slope: trigger on small floor and lift/lower the hand to pull a point;
##     stick left/right sets the radius.
##   Shape: trigger-drag draws a freehand outline; trigger inside it and lift
##     to pull it up (flat top with a smooth skirt, or a dome); Fill buttons
##     floor it with small squares.
##   B: next tool.  A: play at life size.  Left X: undo.  Left Y: redo.
##   Point at the palette with the right hand and pull the trigger to click.
## Desktop (for checking without a headset): left click/drag = tool, right
## drag on a tile = carry it, Q/E turn, PgUp/PgDn height, wheel zoom, middle
## drag pans, Ctrl+Z / Ctrl+Y, P play, Esc back to the menu.
##
## The hole being edited survives a trip to life size and back (static
## `session`), and every change is autosaved to user:// so a crash loses
## nothing. Everything marked GUESS was set without a headset on.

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
## the VR quad shows only this much (test_workshop checks it).
const PALETTE_SIZE := Vector2(470, 700)

## Set by tests to build the VR bench without a headset.
static var force_vr := false
## The hole being edited; survives playing it and coming back.
static var session: HoleEdit = null

var edit: HoleEdit
var is_vr := false

## Tool state shared by VR and desktop.
var tool := "paint"                 # paint, erase, edges, ball, select, slope, shape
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
const FINE_STEP := 0.125            # quarter of a tile height step (m)
var fine_size := 2
var fine_level := 0
var _rail_mode := true              # this Edges drag places (true) or removes rails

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
var _flat_target := 0.0
var _brush_layer := 0

## Shape tool: trigger drag draws a freehand outline on the floor (not tied to
## the grid). Trigger inside the outline then pulls it: a flat top whose skirt
## slopes away over the slope radius (stick), or a dome. Palette buttons fill
## it with small floor, flat at the brush height or draped over the ground.
var shape := PackedVector2Array()
var shape_dome := false
var shape_line: MeshInstance3D
var _drawing := false
var _draw_points := PackedVector2Array()
var _draw_y := 0.0
var _shape_row: Control
var _dome_button: Button
var _name_label: Label
var _free_button: Button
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
var check_label: Label3D
## Hole check: the planner's par and a physics bot round in the background
## (normal speed, its own world), shown on the card above the status line.
## Not run on save any more: Casey sets par by hand on custom holes
## (2026-11-29); the bot is for the random generator. Kept for later use.
var check := {}                     # {state: running|done, par, ok, strokes, reason, serial}
var _check_serial := 0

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
var _par_label: Label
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
	_rebuild()
	_refresh_ui()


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
	return session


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
	_on_changed()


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
	key.directional_shadow_max_distance = 12.0
	add_child(key)
	var ground := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 8.0
	gm.bottom_radius = 8.0
	gm.height = 0.1
	ground.mesh = gm
	ground.position.y = -0.05
	ground.material_override = theme.material("stone_light", 1)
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
	# The save check's card: suggested par and how the test bot got on.
	check_label = Label3D.new()
	check_label.font_size = 26
	check_label.pixel_size = 0.0009
	check_label.outline_size = 8
	check_label.modulate = Color("#F2D7A8")
	check_label.position = status_label.position + Vector3(0, 0.07, -0.02)
	check_label.rotation_degrees = Vector3(-60, 0, 0)
	bench.add_child(check_label)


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
	last_rebuild_pieces = made
	last_rebuild_ms = (Time.get_ticks_usec() - t0) / 1000
	_build_grid()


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
	for o in h.objects:
		var xz := HoleEdit.object_xz(o)
		put.call(Vector2i(roundi(xz.x / TileCatalog.CELL), roundi(xz.y / TileCatalog.CELL)), o)
	var base := h.min_floor_y()
	var out := {}
	for c in bucket:
		var near := [base]
		for dv in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			near.append(bucket.get(c + dv, 0))
		out[c] = hash(near)
	return out


static func _strip(root: Node) -> void:
	for n in root.find_children("*", "CollisionObject3D", true, false):
		(n as CollisionObject3D).collision_layer = 0
		(n as CollisionObject3D).collision_mask = 0
	for n in root.find_children("*", "CSGCombiner3D", true, false):
		(n as CSGCombiner3D).use_collision = false
	# Torch lights blow out at tabletop scale (and cost Quest lights).
	for n in root.find_children("*", "OmniLight3D", true, false):
		n.queue_free()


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


# --- Tool actions (shared by VR and desktop) -------------------------------------------

func is_object_brush() -> bool:
	return HoleEdit.OBJECTS.has(brush)


func is_fine_brush() -> bool:
	return brush == FINE_BRUSH or brush == DECK_BRUSH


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
				if brush == "cup":
					var cxz := HoleEdit.snap_xz(Vector2(p.x, p.z)) if snap else Vector2(p.x, p.z)
					var why := edit.cup_spot_problem(cxz)
					if why != "":
						_set_status(why)
						return false
				return edit.place_object(brush, Vector2(p.x, p.z), rotation_deg, snap, p.y, free_y_at(p, brush)) >= 0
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
				if edit.square_index(Sculpt.fine_of(xz), _brush_layer) < 0:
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
			return edit.smooth_step(xz, slope_radius, 0.25, _brush_layer)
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
	return false


## One trigger drag = one undo step.
func begin_stroke() -> void:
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
			_ghost_key = ""
			return true
	var o := grab_object_at(world)
	if o >= 0:
		var obj: Dictionary = edit.hole.objects[o]
		_carried = {"kind": "object", "index": o, "hand": hand, "r": int(obj.r), "type": obj.type}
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
		var cell := cell_of(p)
		ok = edit.drop_clip(_carried.clip, cell, _carried.dy)
		if ok:
			# The selection follows what was in it (turned too, if it was).
			var bounds := HoleEdit.clip_bounds(_carried.clip)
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
			ok = edit.move_object(_carried.index, Vector2(p.x, p.z), _carried.r, snap, p.y, free_y_at(p, _carried.type))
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


func carrying() -> Dictionary:
	return _carried


## Stick or key turn: the carried piece if any, else the paint brush.
func turn(steps: int) -> void:
	if _carried.is_empty() and tool in ["slope", "shape", "smooth", "flatten"]:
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
	if _carried.is_empty() and is_fine_brush():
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
	elif is_fine_brush():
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
	_clip_serial += 1
	_carried = {"kind": "stamp", "clip": clip, "hand": "RightHand", "dy": 0, "serial": _clip_serial}
	_ghost_key = ""
	_set_status("Pull the trigger to stamp copies down. Grip or B stops.")
	return true


## Stamp the copied selection with its corner at this point.
func stamp_at(p: Vector3) -> bool:
	if _carried.is_empty() or _carried.kind != "stamp":
		return false
	var ok := edit.paste_clip(_carried.clip, cell_of(p), _carried.dy)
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
	var n := edit.fill_shape(shape, fine_height(), follow, brush_layer())
	_set_status("Filled %d small squares." % n if n > 0 else "Nothing to fill: the shape is already floored.")
	return n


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


func set_tool(t: String) -> void:
	tool = t
	_ghost_key = ""
	_refresh_ui()


func next_tool() -> void:
	var tools := ["paint", "erase", "edges", "ball", "select", "slope", "shape", "smooth", "flatten"]
	set_tool(tools[(tools.find(tool) + 1) % tools.size()])


func set_brush(b: String) -> void:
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
			ghost.position = HoleData.cell_center(anchor.x, _carried.dy, anchor.y)
			return
		if _carried.kind == "tile":
			var t: String = _carried.data.tile.t
			_show_ghost("tile", t, _carried.r, edit.fits(t, cell.x, cell.y, _carried.r))
			ghost.position = HoleData.cell_center(cell.x, _carried.layer, cell.y)
		else:
			var xz := HoleEdit.snap_xz(Vector2(p.x, p.z)) if snap else Vector2(p.x, p.z)
			_show_ghost("object", _carried.type, _carried.r, _carried.type != "cup" or edit.cup_spot_problem(xz) == "")
			_place_object_ghost(xz, p, _carried.type)
		return
	match tool:
		"slope", "smooth", "flatten":
			_show_slope_cursor(p)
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
	if not free_height or type == "cup":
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
	elif kind == "tile":
		h.add_tile(id, 0, 0, 0, r)
	else:
		h.add_object(id, 0, 0, 0, r, (HoleEdit.OBJECTS.get(id, {}) as Dictionary).duplicate(true))
	var holder := Node3D.new()
	ghost.add_child(holder)
	HoleBuilder.build(h, holder, null, {"preview": true})
	_strip(holder)
	var mat := _flat_material(Color(0.3, 0.9, 0.4, 0.45) if fits else Color(0.95, 0.2, 0.15, 0.45))
	for n in holder.find_children("*", "GeometryInstance3D", true, false):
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
	var game: Node = load(GAME_SCENE).instantiate()
	game.hole_data = edit.hole.duplicate_hole()
	game.return_scene = SCENE
	game.start_at = from
	var tree := get_tree()
	tree.root.add_child(game)
	tree.current_scene = game
	queue_free()
	return game


func exit_to_menu() -> void:
	cancel_carry()
	session = edit
	get_tree().change_scene_to_file(MENU_SCENE)


# --- Saving and starting points -------------------------------------------------------

func save_hole() -> Dictionary:
	cancel_carry()
	var res := edit.save()
	if res.ok:
		_set_status("Saved %s" % res.path + ("" if res.warnings.is_empty() else "\n" + "\n".join(res.warnings)))
	else:
		_set_status("Not saved: " + "; ".join(res.errors))
	return res


## Planner par plus a physics bot round, in the background. A newer save
## replaces a check still running.
func check_hole() -> void:
	_check_serial += 1
	var serial := _check_serial
	var h := edit.hole.duplicate_hole()
	check = {"state": "running", "serial": serial}
	_show_check("Checking: working out par...")
	var th := Thread.new()
	th.start(func(): return HoleEdit.suggest_par(h))
	while th.is_alive():
		await get_tree().process_frame
	var par: int = th.wait_to_finish()
	if serial != _check_serial or not is_inside_tree():
		return
	if par < 1:
		check = {"state": "done", "serial": serial, "par": -1, "ok": false, "strokes": 0,
				"reason": "the planner found no safe way round"}
		_show_check("Check: no suggested par. The planner found no safe way round (it plays straight putts only, keeping off open edges).")
		return
	check.par = par
	_show_check("Checking: par %d suggested. The test bot is playing it..." % par)
	var bot := HoleBot.new()
	bot.name = "CheckBot"
	add_child(bot)
	var r: Dictionary = await bot.play(h, par + 2)
	if is_instance_valid(bot):
		bot.queue_free()
	if serial != _check_serial or not is_inside_tree():
		return
	check = {"state": "done", "serial": serial, "par": par, "ok": r.ok, "strokes": r.strokes, "reason": r.reason}
	var set_par := edit.hole.par
	if r.ok:
		_show_check("Check: suggested par %d (yours: %d). The test bot holed it in %d." % [par, set_par, r.strokes])
	else:
		_show_check("Check: suggested par %d (yours: %d). The test bot could not finish it (%s)." % [par, set_par, r.reason])


func _show_check(text: String) -> void:
	if check_label:
		check_label.text = text
	_set_status(text)


## Planner's suggested par, worked out on a thread (it can take a second).
func suggest_par() -> int:
	if _busy:
		return -1
	_busy = true
	_set_status("Working out par...")
	var h := edit.hole.duplicate_hole()
	var th := Thread.new()
	th.start(func(): return HoleEdit.suggest_par(h))
	while th.is_alive():
		await get_tree().process_frame
	var p: int = th.wait_to_finish()
	_busy = false
	if p < 1:
		_set_status("No par: the planner found no way round (or the hole has errors).")
		return -1
	edit.set_par(p)
	_set_status("Suggested par %d (the planner's lay-up putts)." % p)
	return p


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
	_show_page("Tiles")


# --- Palette UI (wrist panel in VR, side panel on desktop) -----------------------------

func _build_ui() -> void:
	var frame := UIStyle.frame(0.94)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	frame.add_child(col)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	col.add_child(tabs)
	for page in ["Tiles", "Objects", "Hole", "Open"]:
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
	var sel_row := HBoxContainer.new()
	sel_row.add_theme_constant_override("separation", 4)
	for item in [["Copy", copy_selection], ["Rails", rail_selection], ["Delete", delete_selection], ["Deselect", clear_selection]]:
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
	for item in [["Space", type_key.bind(" ")], ["Lower", toggle_lower], ["Back", type_back], ["Cancel", func(): _show_page("Hole")], ["Done", finish_rename]]:
		var kb := _button(item[0], item[1], 14, 36)
		kb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		key_row.add_child(kb)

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
	_typed = edit.hole.hole_name
	_name_edit.text = _typed + "_"
	_show_page("Name")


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
	if _name_label:
		_name_label.text = edit.hole.hole_name
	if _sel_row:
		_sel_row.visible = has_selection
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


# --- VR --------------------------------------------------------------------------------

func _build_vr() -> void:
	if _xr_available():
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	origin = XROrigin3D.new()
	origin.name = "XROrigin"
	add_child(origin)
	camera = XRCamera3D.new()
	camera.near = 0.02
	camera.position = Vector3(0, 1.6, 0)
	origin.add_child(camera)
	left = _make_hand("left_hand", "LeftHand")
	right = _make_hand("right_hand", "RightHand")
	pointer = VRPointer.new()
	pointer.name = "Pointer"
	pointer.tracker = "right_hand"
	pointer.show_idle_ray = false
	origin.add_child(pointer)
	pointer.set_physics_process(false)   # fed from _physics_process with the same input
	palette = VRPanel.create(PALETTE_SIZE, PALETTE_WIDTH)
	palette.name = "Palette"
	palette.position = PALETTE_OFFSET
	palette.rotation_degrees = Vector3(PALETTE_TILT_DEG, 0, 0)
	left.add_child(palette)
	palette.set_ui(_ui)


func _make_hand(tracker: String, node_name: String) -> XRController3D:
	var c := XRController3D.new()
	c.name = node_name
	c.tracker = tracker
	c.pose = "grip"
	origin.add_child(c)
	var tip := MeshInstance3D.new()
	tip.name = "Tip"
	var sm := SphereMesh.new()
	sm.radius = 0.008
	sm.height = 0.016
	tip.mesh = sm
	tip.position = TIP_OFFSET
	tip.material_override = _flat_material(Color("#D4AF37"))
	c.add_child(tip)
	_hands[node_name] = {"grip": false, "trigger": false, "ax": false, "by": false,
			"stick_x": true, "stick_y": true, "mode": ""}
	return c


func tip_of(hand: XRController3D) -> Vector3:
	return hand.get_node("Tip").global_position


func _read(hand: XRController3D) -> Dictionary:
	if fake_input.has(hand.name):
		var f: Dictionary = fake_input[hand.name]
		return {"grip": f.get("grip", 0.0), "trigger": f.get("trigger", 0.0), "stick": f.get("stick", Vector2.ZERO),
				"ax": f.get("ax", false), "by": f.get("by", false)}
	return {"grip": hand.get_float("grip"), "trigger": hand.get_float("trigger"),
			"stick": hand.get_vector2("primary"), "ax": hand.is_button_pressed("ax_button"),
			"by": hand.is_button_pressed("by_button")}


func _physics_process(delta: float) -> void:
	if is_vr:
		vr_step(delta)
	ball_step(delta)


# --- Drop-ball test ----------------------------------------------------------------------

## Build (or rebuild after edits) the hidden life-size copy the test ball rolls in.
func _ensure_sim() -> void:
	if not _sim_dirty and not _sim.is_empty():
		return
	if not _sim.is_empty():
		(_sim.vp as Node).queue_free()
	_sim_dirty = false
	var vp := SubViewport.new()
	vp.name = "BallTestWorld"
	vp.own_world_3d = true
	vp.size = Vector2i(4, 4)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var world := Node3D.new()
	vp.add_child(world)
	var built := HoleBuilder.build(edit.hole.duplicate_hole(), world)
	for n in world.find_children("*", "OmniLight3D", true, false):
		n.queue_free()
	sim_ball = GolfBall.new()
	world.add_child(sim_ball)
	sim_ball.out_of_bounds_y = edit.hole.min_floor_y() - 2.0
	sim_ball.cups = built.cups
	sim_ball.place(Vector3(0, -50, 0))
	_sim = {"vp": vp, "world": world}


func ball_active() -> bool:
	return sim_ball != null and is_instance_valid(sim_ball) and ball_marker != null and ball_marker.visible


## Trigger press with the Ball tool: the ball is in the hand at the tip.
func ball_grab(p: Vector3) -> void:
	_ball_held = true
	_ball_track = [[_sim_time, p]]
	_ball_drop = {}
	_show_marker(p)


## While held: the ball follows the tip; remember where it was for the flick.
func ball_hold(p: Vector3) -> void:
	if not _ball_held:
		return
	_ball_track.append([_sim_time, p])
	while _ball_track.size() > 2 and _sim_time - float(_ball_track[0][0]) > 0.12:
		_ball_track.pop_front()
	_show_marker(p)


## Let go: drop on the floor under the tip, rolling with the hand's speed.
func ball_release(p: Vector3) -> void:
	if not _ball_held:
		return
	_ball_held = false
	var vel := Vector3.ZERO
	if _ball_track.size() >= 2:
		var a: Array = _ball_track[0]
		var dt := _sim_time - float(a[0])
		if dt > 0.0:
			vel = (p - (a[1] as Vector3)) / dt
	vel.y = 0
	drop_ball(p, vel)


## Drop the test ball at a hole-space point with a hole-space velocity.
func drop_ball(p: Vector3, vel := Vector3.ZERO) -> void:
	_ensure_sim()
	_ball_drop = {"at": p, "vel": vel, "wait": 2}
	_trail.clear()
	_show_marker(p)


func clear_ball() -> void:
	_ball_held = false
	_ball_drop = {}
	if ball_marker:
		ball_marker.visible = false
	_trail.clear()
	_draw_trail()


func ball_step(delta: float) -> void:
	_sim_time += delta
	if not _ball_drop.is_empty():
		var space: PhysicsDirectSpaceState3D = sim_ball.get_world_3d().direct_space_state
		var at: Vector3 = _ball_drop.at
		if _ball_drop.has("placed"):
			_ball_drop.wait -= 1
			if _ball_drop.wait <= 0:
				var v: Vector3 = _ball_drop.vel
				# A tiny nudge wakes a ball dropped still; slopes take it from there.
				sim_ball.putt(v if v.length() > 0.02 else Vector3.BACK, maxf(v.length(), 0.01), BallPhysics.MAX_PUTT_SPEED)
				_ball_drop = {}
		else:
			# The floor nearest below the tip (under a bridge when the tip is under it).
			var fy := HoleBuilder.floor_below(space, at.x, at.z, at.y + 1.0, at.y)
			if is_nan(fy):
				# Not over any floor (or the world is not ready yet): try again.
				_ball_drop.tries = int(_ball_drop.get("tries", 0)) + 1
				if _ball_drop.tries > 5:
					_ball_drop = {}
					_set_status("No floor under the ball there.")
			else:
				sim_ball.place(Vector3(at.x, fy, at.z))
				_ball_drop.placed = true
	if sim_ball and is_instance_valid(sim_ball) and not _ball_held and _ball_drop.is_empty() and ball_marker and ball_marker.visible:
		var bp := sim_ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
		_show_marker(bp)
		if not sim_ball.at_rest and (_trail.is_empty() or _trail[_trail.size() - 1].distance_to(bp) > 0.03):
			_trail.append(bp + Vector3(0, 0.01, 0))
			if _trail.size() > TRAIL_POINTS:
				_trail.remove_at(0)
			_draw_trail()


func _show_marker(p: Vector3) -> void:
	if ball_marker == null:
		ball_marker = MeshInstance3D.new()
		ball_marker.name = "TestBall"
		var sm := SphereMesh.new()
		ball_marker.mesh = sm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1, 1, 1)
		m.emission_enabled = true
		m.emission = Color(1, 0.95, 0.8)
		m.emission_energy_multiplier = 0.4
		ball_marker.material_override = m
		content.add_child(ball_marker)
		_trail_mesh = MeshInstance3D.new()
		_trail_mesh.name = "BallTrail"
		_trail_mesh.material_override = _flat_material(Color(1, 0.95, 0.75, 0.9))
		content.add_child(_trail_mesh)
	# Big enough to see on the tabletop model, real size at life size.
	var r := maxf(GolfBall.RADIUS, BALL_MARKER_MIN / table_scale())
	(ball_marker.mesh as SphereMesh).radius = r
	(ball_marker.mesh as SphereMesh).height = r * 2
	ball_marker.visible = true
	ball_marker.position = p + Vector3(0, r, 0)


func _draw_trail() -> void:
	if _trail_mesh == null:
		return
	if _trail.size() < 2:
		_trail_mesh.mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINE_STRIP)
	for p in _trail:
		st.add_vertex(p)
	_trail_mesh.mesh = st.commit()


## One VR update from both controllers' input. Tests call this through the
## physics loop with `fake_input` set.
func vr_step(delta: float) -> void:
	var li := _read(left)
	var ri := _read(right)
	var ls: Dictionary = _hands[left.name]
	var rs: Dictionary = _hands[right.name]

	# Palette pointer on the right hand. A trigger pull that starts on the
	# panel belongs to the panel until it is let go; one that starts over the
	# table belongs to the tool.
	var trig_down: bool = ri.trigger > TRIGGER_PRESS and not rs.trigger
	var trig_up: bool = ri.trigger < TRIGGER_RELEASE and rs.trigger
	if trig_down:
		_trigger_on_panel = pointer.hovered != null
	var on_panel := _trigger_on_panel if rs.trigger or trig_down else pointer.hovered != null
	pointer.step(ri.trigger if (on_panel or not rs.trigger) else 0.0, ri.stick if pointer.hovered else Vector2.ZERO, delta)

	_grip_step(left, li, ls, right, rs)
	_grip_step(right, ri, rs, left, ls)
	if not _two_hand.is_empty():
		var a := tip_of(left) if _two_hand.get("hand_a", "") == left.name else tip_of(right)
		var b = null
		if _two_hand.b != null:
			b = tip_of(right) if _two_hand.get("hand_a", "") == left.name else tip_of(left)
		drag_world(a, b)

	# Tool on the right trigger, over the table.
	if trig_down:
		rs.trigger = true
		if not _trigger_on_panel and not _carried.is_empty() and _carried.kind == "stamp":
			stamp_at(hole_point(tip_of(right)))
		elif not _trigger_on_panel and _carried.is_empty():
			begin_stroke()
			tool_at(hole_point(tip_of(right)), true)
	elif trig_up:
		rs.trigger = false
		if tool == "ball" and not _trigger_on_panel:
			ball_release(hole_point(tip_of(right)))
		if tool in ["slope", "shape"]:
			if _drawing:
				shape_finish()
			else:
				slope_release()
				_autosave()
		brush_release()
		_selecting = false
		_trigger_on_panel = false
		end_stroke()
	elif rs.trigger and not _trigger_on_panel and _carried.is_empty() and (tool in ["edges", "ball", "select", "slope", "shape", "smooth", "flatten"] or (tool in ["paint", "erase"] and not is_object_brush())):
		tool_at(hole_point(tip_of(right)), false)

	# Right stick: turn / raise the carried piece or the brush (not while
	# pointing at the palette, where it scrolls).
	if pointer.hovered == null:
		var st: Vector2 = ri.stick
		if absf(st.x) > STICK_FLICK and rs.stick_x:
			rs.stick_x = false
			turn(-1 if st.x > 0 else 1)
		elif absf(st.x) < STICK_REST:
			rs.stick_x = true
		if absf(st.y) > STICK_FLICK and rs.stick_y:
			rs.stick_y = false
			raise(1 if st.y > 0 else -1)
		elif absf(st.y) < STICK_REST:
			rs.stick_y = true

	# Buttons (edge-triggered).
	if ri.ax and not rs.ax:
		play_button.call_deferred()
	if ri.by and not rs.by:
		if not _carried.is_empty() and _carried.kind == "stamp":
			cancel_carry()
		else:
			next_tool()
	if li.ax and not ls.ax:
		do_undo()
	if li.by and not ls.by:
		do_redo()
	rs.ax = ri.ax
	rs.by = ri.by
	ls.ax = li.ax
	ls.by = li.by

	var carry_hand: XRController3D = null
	if not _carried.is_empty():
		carry_hand = left if _carried.hand == left.name else right
	if carry_hand:
		show_cursor(tip_of(carry_hand))
	else:
		show_cursor(tip_of(right), pointer.hovered == null and _two_hand.is_empty())


func _grip_step(hand: XRController3D, inp: Dictionary, st: Dictionary, other: XRController3D, ost: Dictionary) -> void:
	var down: bool = inp.grip > GRIP_PRESS and not st.grip
	var up: bool = inp.grip < GRIP_RELEASE and st.grip
	if down:
		st.grip = true
		if ost.grip and ost.mode == "pan":
			# Second hand joins a pan: zoom and turn with both.
			ost.mode = "zoom"
			st.mode = "zoom"
			grab_world(tip_of(other), tip_of(hand))
			_two_hand.hand_a = other.name
		elif not _carried.is_empty() and _carried.kind == "stamp":
			cancel_carry()   # grip ends stamping copies
			st.mode = ""
		elif ost.grip and ost.mode == "carry":
			st.mode = ""   # other hand is carrying: ignore this grip
		elif pick_up(tip_of(hand), hand.name):
			st.mode = "carry"
			hand.trigger_haptic_pulse("haptic", 0.0, 0.4, 0.04, 0.0)
		else:
			st.mode = "pan"
			grab_world(tip_of(hand))
			_two_hand.hand_a = hand.name
	elif up:
		st.grip = false
		match st.mode:
			"carry":
				if not drop_at(tip_of(hand)):
					hand.trigger_haptic_pulse("haptic", 0.0, 0.8, 0.12, 0.0)
			"pan":
				release_world(tip_of(hand))
			"zoom":
				var life := release_world((tip_of(hand) + tip_of(other)) * 0.5)
				ost.mode = "pan" if ost.grip else ""
				if ost.grip:
					grab_world(tip_of(other))
					_two_hand.hand_a = other.name
				if life:
					play.call_deferred()
		st.mode = ""
		_refresh_ui()


# --- Desktop -------------------------------------------------------------------------

func _build_desktop() -> void:
	desk_camera = Camera3D.new()
	desk_camera.fov = 50
	add_child(desk_camera)
	_place_desk_camera()
	var layer_ui := CanvasLayer.new()
	add_child(layer_ui)
	_ui.anchor_top = 0.0
	_ui.anchor_bottom = 1.0
	_ui.offset_left = 16
	_ui.offset_top = 16
	_ui.offset_bottom = -16
	_ui.custom_minimum_size = Vector2(420, 0)
	layer_ui.add_child(_ui)


func _place_desk_camera() -> void:
	var target := bench.position + Vector3(0, TABLE_HEIGHT, 0)
	desk_camera.position = target + Basis(Vector3.UP, _desk_yaw) * Vector3(-0.35, 0.95, 1.0)
	desk_camera.look_at(target + Vector3(-0.25, 0, 0), Vector3.UP)


## Where the mouse points on the plane of the current height step (world), or null.
func _mouse_world(screen: Vector2) -> Variant:
	var from := desk_camera.project_ray_origin(screen)
	var dir := desk_camera.project_ray_normal(screen)
	var plane_y := content.to_global(Vector3(0, layer * TileCatalog.STEP, 0)).y
	if absf(dir.y) < 1e-4:
		return null
	var t := (plane_y - from.y) / dir.y
	return from + dir * t if t > 0 else null


func _unhandled_input(event: InputEvent) -> void:
	if is_vr:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_Q:
				turn(1)
			KEY_E:
				turn(-1)
			KEY_PAGEUP:
				raise(1)
			KEY_PAGEDOWN:
				raise(-1)
			KEY_P:
				play_button.call_deferred()
			KEY_ESCAPE:
				exit_to_menu()
			KEY_Z:
				if event.ctrl_pressed:
					do_undo()
			KEY_Y:
				if event.ctrl_pressed:
					do_redo()
			KEY_S:
				if event.ctrl_pressed:
					save_hole()
	elif event is InputEventMouseButton:
		var w: Variant = _mouse_world(event.position)
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_desk_tool_down = event.pressed
				if event.pressed and w != null:
					begin_stroke()
					tool_at(hole_point(w), true)
				elif not event.pressed:
					_selecting = false
					if tool in ["slope", "shape"]:
						if _drawing:
							shape_finish()
						else:
							slope_release()
							_autosave()
					if tool == "ball" and w != null:
						ball_release(hole_point(w))
					brush_release()
					end_stroke()
			MOUSE_BUTTON_RIGHT:
				if w == null:
					return
				# Carry: pick from just above the floor so the reach test passes.
				var lift: Vector3 = w + Vector3(0, 0.01, 0)
				if event.pressed:
					pick_up(lift, "mouse")
				elif not _carried.is_empty():
					drop_at(lift)
			MOUSE_BUTTON_MIDDLE:
				_desk_pan = event.pressed
				if event.pressed and w != null:
					grab_world(w)
				else:
					release_world(Vector3.ZERO)
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					var pivot: Vector3 = w if w != null else table.global_position
					var k := 1.1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1 / 1.1
					var s := table_scale()
					_scale_about(pivot, clampf(s * k, MIN_SCALE, 0.25) / s)
					_refresh_ui()
	elif event is InputEventMouseMotion:
		var w: Variant = _mouse_world(event.position)
		if w == null:
			show_cursor(Vector3.ZERO, false)
			return
		if _desk_pan:
			drag_world(w)
		elif _desk_tool_down and tool == "shape" and _drawing:
			tool_at(hole_point(w), false)
		elif _desk_tool_down and tool in ["slope", "shape"]:
			# Desktop: drag the mouse up to raise the point (1 cm per pixel).
			if not _slope.is_empty():
				_slope.mouse_y = float(_slope.get("mouse_y", 0.0)) - event.relative.y * 0.01
				slope_pull(float(_slope.start_y) + float(_slope.mouse_y))
			return
		elif _desk_tool_down and (tool in ["edges", "ball", "select", "smooth", "flatten"] or (tool in ["paint", "erase"] and not is_object_brush())):
			tool_at(hole_point(w), false)
		show_cursor(w + Vector3(0, 0.01, 0))
