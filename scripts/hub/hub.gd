extends "res://scripts/main.gd"
## The hub: Golfhalla's mead hall, grey-box (Casey, 2026-12-14; design doc
## "Golfhalla hub lobby ideas", https://claude.ai/artifact/GRe5bAxJkdZ7QS6urk9BGQ).
## The hall is to become the main menu: you load in by the door at the
## Continue stone, the hearth with its gold ready ring is straight ahead, the
## map table (campaign, quick play) on the left wall, the practice green on
## the right, cosmetics in the back corner, the guest stone and options by
## the door. The hall starts ruined and each cleansed chapter restores part
## of it.
##
## This grey-box is for checking scale, sight lines and how quickly each
## station is reached. Nothing in it opens a mode yet.
##
## It is the game scene (main.gd) playing one hole, the practice green, with
## no rules (`practice`), so both players work as on any hole: the desktop
## player starts in its free walk at the spawn, the VR player stands there,
## and the green is putted on for real.
##
## hub.tscn (written by tools/make_hub.gd) holds, under World:
##   Hall      the shell: one mesh, walk collision (Scenery metas), lights.
##   Stations  one node each (hub_station.gd). MOVE THESE IN THE EDITOR: the
##             hub reads where they are, and `report()` (walk times and
##             sight lines from the spawn) follows. The practice green is
##             built where its station is (quarter turns only).
##   Spawn     where players load in, looking along its -z.
## Any node under World with meta `restore_from` = N shows once N chapters
## are cleansed, and one with `restore_until` = N shows until then.
##
## Run it: the menu's "Mead hall (grey-box)" button, or `-- --hub`.
## Desktop: WASD walks (Shift hurries, right-drag looks), a click on a
## station's sign or keys 1-9 glide there, Tab goes to the practice ball,
## [ and ] step the hall's restoration, M is the flat menu.

const Nav := preload("res://scripts/hub/hub_nav.gd")
const Station := preload("res://scripts/hub/hub_station.gd")
const VRP := preload("res://scripts/vr_player.gd")
const DP := preload("res://scripts/desktop_player.gd")

const GREEN_PATH := "res://hub/practice_green.json"
## The hall floor lies this far under the practice green, as mound floors do
## under their holes: only the rails show.
const SINK := 0.03
## Restoration steps (cleansed chapters that change the hall).
const MAX_RESTORE := 3
## Eye heights the sight lines are checked from (m over the floor).
const EYE_VR := 1.6
const EYE_DESKTOP := 1.5
## Half the view you have without turning, for "in view when you load in".
const VIEW_HALF_DEG := 45.0
## Quest 2: real lights lit at once in the hall (the key light aside).
const MAX_OMNI := 2
const GLIDE_SPEED := 6.0   # desktop glide to a station (m/s, GUESS)
## The practice ball goes back to the tee this long after it drops.
const GREEN_RESET_TIME := 2.0
## The title over the hall fades as you walk off from the spawn (m).
const TITLE_NEAR := 1.5
const TITLE_FAR := 4.5

## What the hall looks like per restoration step: cold and moonlit when
## ruined, warm once the hearth burns. GUESSes, for the grey-box.
const MOODS := [
	{"ambient": "#5a668c", "energy": 0.65, "moon": 0.6, "fog": "#12151f", "bg": "#090b12", "density": 0.022},
	{"ambient": "#6a5f74", "energy": 0.6, "moon": 0.45, "fog": "#1a1418", "bg": "#0c0a0e", "density": 0.02},
	{"ambient": "#75614f", "energy": 0.6, "moon": 0.3, "fog": "#1d1410", "bg": "#0e0a08", "density": 0.018},
	{"ambient": "#84694f", "energy": 0.7, "moon": 0.3, "fog": "#20150e", "bg": "#0e0a08", "density": 0.014},
]
const RESTORE_NAMES := ["ruined", "hearth relit", "banners back, roof mended", "feast table set"]

var world: Node3D
var hall: Node3D
var stations: Array = []
var nav: RefCounted
var restore_level := 0
## The station the visitor is at, or null.
var near: Node3D = null
var title_label: Label3D
var _glide := {}
var _walls: StaticBody3D
var _restore_bodies: Array = []


func _ready() -> void:
	world = get_node("World")
	hall = world.get_node("Hall")
	for n in world.find_children("*", "", true, false):
		if is_instance_valid(n) and n.has_meta("editor_only"):
			n.get_parent().remove_child(n)
			n.free()
	for n in world.get_node("Stations").get_children():
		if n is Node3D and n.get("id") != null and String(n.id) != "":
			stations.append(n)
	hole_data = _place_green()
	practice = true
	var sp := world.get_node("Spawn") as Node3D
	var dir := -sp.global_basis.z
	dir.y = 0
	spawn_dir = dir.normalized() if dir.length() > 0.01 else Vector3.FORWARD
	spawn_point = Vector3(sp.global_position.x, world.global_position.y, sp.global_position.z)

	super._ready()

	_prepare_scenery()
	# Out as the ball drops under the green's stone base (it never touches the
	# hall, so it sinks through the floor and is out just below it).
	ball.out_of_bounds_y = hole.min_floor_y() - HoleBuilder.BASE_THICKNESS + HoleBuilder.BALL_RADIUS
	holed.connect(_on_green_holed)
	for s in stations:
		s.show_blurb = is_vr
	if not is_vr:
		for i in stations.size():
			stations[i].number = i + 1
		player.walk_eye = EYE_DESKTOP
		player.walk_click_returns = false
		player.walk_place(spawn_point, atan2(-spawn_dir.x, -spawn_dir.z), 0.0, true)
	_build_title()
	set_restore(_start_restore())
	_refresh_hud()


## A station by id, or null.
func station(id: String) -> Node3D:
	for s in stations:
		if String(s.id) == id:
			return s
	return null


# --- The practice green -----------------------------------------------------------

## The green's hole data placed where its station stands. Holes live on the
## 2 m grid, so the whole hall (World) shifts by up to a metre to put the
## station's spot on a cell, and the station snaps to quarter turns. The
## station's origin is the tee cell; the green runs along its -z.
func _place_green() -> HoleData:
	var h := HoleData.load_json(GREEN_PATH)
	if h == null:
		h = default_green()
	world.position = Vector3(0, -SINK, 0)
	var g := station("green")
	if g == null:
		return h
	var rot := posmod(roundi(g.global_rotation.y / (PI / 2.0)), 4)
	g.global_rotation = Vector3(0, rot * PI / 2.0, 0)
	var p := g.global_position
	var cell := Vector2i(roundi(p.x / TileCatalog.CELL), roundi(p.z / TileCatalog.CELL))
	world.position += Vector3(cell.x * TileCatalog.CELL - p.x, 0, cell.y * TileCatalog.CELL - p.z)
	return ChapterLayout.placed(h, Vector3i(cell.x, 0, cell.y), rot)


## A plain four-tile strip, tee at the origin, cup three cells north.
static func default_green() -> HoleData:
	var h := HoleData.new()
	h.id = "hub-practice-green"
	h.hole_name = "Practice green"
	h.theme = "dungeon"
	h.par = 2
	h.add_tile("tee", 0, 0, 0)
	h.add_tile("straight", 0, 0, -1)
	h.add_tile("straight", 0, 0, -2)
	h.add_tile("cup", 0, 0, -3)
	h.refresh()
	return h


func _on_green_holed(_strokes: int) -> void:
	await get_tree().create_timer(GREEN_RESET_TIME).timeout
	if is_inside_tree() and is_holed:
		reset_hole()


## The label over the cup. Sinking the ball here is to open Free play.
func _plain_glance() -> String:
	if is_holed:
		return "In!  %d stroke%s\nFree play opens here (not built yet)" % [strokes, "" if strokes == 1 else "s"]
	return "Free play cup" if strokes == 0 else "Free play cup\nStrokes: %d" % strokes


# --- Scenery: collision, lights, restoration ---------------------------------------

func _prepare_scenery() -> void:
	Scenery.prepare(hall)
	var floors := hall.get_node("SceneryFloor") as StaticBody3D
	var walls := hall.get_node("SceneryWalls") as StaticBody3D
	var inv0 := hall.global_transform.affine_inverse()
	# Blockers that come and go with the restoration (the long table's parts,
	# the second table) get a body each, switched by set_restore.
	for n in world.find_children("*", "Node3D", true, false):
		if not is_instance_valid(n) or not (n.has_meta("restore_from") or n.has_meta("restore_until")):
			continue
		if not n.get_children().any(func(c): return c.has_meta("collide_only")):
			continue
		var body := StaticBody3D.new()
		body.name = "Restore" + String(n.name)
		body.collision_layer = Scenery.WALL_LAYER
		body.collision_mask = 0
		for key in ["restore_from", "restore_until"]:
			if n.has_meta(key):
				body.set_meta(key, n.get_meta(key))
		hall.add_child(body)
		Scenery._collide(n, inv0 * (n as Node3D).global_transform, body, body)
		for c in n.get_children():
			if c.has_meta("collide_only"):
				n.remove_child(c)
				c.free()
		_restore_bodies.append(body)
	# Stations carry their own blockers (marked boxes), so they move with them.
	var inv := hall.global_transform.affine_inverse()
	for s in stations:
		Scenery._collide(s, inv * (s as Node3D).global_transform, floors, walls)
	for n in world.find_children("*", "", true, false):
		if is_instance_valid(n) and n.has_meta("collide_only"):
			n.get_parent().remove_child(n)
			n.free()
	for l in world.find_children("*", "Light3D", true, false):
		(l as Light3D).shadow_enabled = false
	_walls = walls
	_build_nav()


## The walk grid from the hall's walls and whichever restoration blockers
## stand now.
func _build_nav() -> void:
	var boxes := []
	for body in [_walls] + _restore_bodies:
		if (body as StaticBody3D).collision_layer == 0:
			continue
		for c in (body as Node).get_children():
			var cs := c as CollisionShape3D
			if cs and cs.shape is BoxShape3D:
				boxes.append({"xf": (body as Node3D).global_transform * cs.transform, "size": (cs.shape as BoxShape3D).size})
	var size: Vector2 = hall.get_meta("size", Vector2(13, 16))
	var o := hall.global_position
	nav = Nav.from_boxes(Rect2(o.x - size.x / 2.0, o.z - size.y / 2.0, size.x, size.y), boxes,
			Scenery.WALL_CLEARANCE + 0.05, o.y)


## Does something with restore metas show at restoration step `level`?
static func shown_at(n: Node, level: int) -> bool:
	if n.has_meta("restore_from") and level < int(n.get_meta("restore_from")):
		return false
	if n.has_meta("restore_until") and level >= int(n.get_meta("restore_until")):
		return false
	return true


## Chapters cleansed so far (each restores a part of the hall), or `--restore=N`.
func _start_restore() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--restore="):
			return int(a.trim_prefix("--restore="))
	var n := 0
	for c in ChapterDef.all():
		if ChapterDef.is_cleared(c.id):
			n += 1
	return n


## Show the hall as it stands after `level` cleansed chapters (0 = ruined).
func set_restore(level: int) -> void:
	restore_level = clampi(level, 0, MAX_RESTORE)
	for n in world.find_children("*", "Node3D", true, false):
		if n.has_meta("restore_from") or n.has_meta("restore_until"):
			(n as Node3D).visible = shown_at(n, restore_level)
	var changed := false
	for body in _restore_bodies:
		var layer := Scenery.WALL_LAYER if shown_at(body, restore_level) else 0
		if (body as StaticBody3D).collision_layer != layer:
			(body as StaticBody3D).collision_layer = layer
			changed = true
	if changed and _walls:
		_build_nav()
	var m: Dictionary = MOODS[restore_level]
	var we := get_node_or_null("Environment") as WorldEnvironment
	if we and we.environment:
		var e := we.environment
		e.ambient_light_color = Color(String(m.ambient))
		e.ambient_light_energy = m.energy
		e.background_color = Color(String(m.bg))
		e.fog_light_color = Color(String(m.fog))
		e.fog_density = m.density
	var moon := get_node_or_null("Moonlight") as DirectionalLight3D
	if moon:
		moon.light_energy = m.moon
	_refresh_hud()


## Real lights lit right now (the key light aside).
func lit_lights() -> int:
	var n := 0
	for l in world.find_children("*", "OmniLight3D", true, false):
		if (l as Node3D).is_visible_in_tree():
			n += 1
	return n


# --- The visitor: where they are, what they are at ---------------------------------

## The floor point under the visitor's eyes.
func visitor_point() -> Vector3:
	var cam := player.get("camera") as Node3D if player else null
	if cam == null or not cam.is_inside_tree():
		return spawn_point
	return Vector3(cam.global_position.x, world.global_position.y, cam.global_position.z)


## The station the visitor at `p` is at (the nearest stand point wins).
func station_at(p: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for s in stations:
		if s.at(p):
			var d: float = (s.stand_point() as Vector3).distance_to(p)
			if d < best_d:
				best_d = d
				best = s
	return best


func _process(delta: float) -> void:
	if player == null:
		return
	var p := visitor_point()
	var now := station_at(p)
	if now != near:
		if near:
			near.set_active(false)
		near = now
		if near:
			near.set_active(true)
		_refresh_hud()
	if title_label:
		var d := Vector2(p.x - spawn_point.x, p.z - spawn_point.z).length()
		var a := 1.0 - smoothstep(TITLE_NEAR, TITLE_FAR, d)
		title_label.visible = a > 0.01
		title_label.modulate.a = a
		title_label.outline_modulate.a = a
	var cam := get_viewport().get_camera_3d()
	if cam:
		for s in stations:
			s.face(cam.global_position)
	_step_glide(delta)


func _build_title() -> void:
	title_label = Label3D.new()
	title_label.name = "Title"
	title_label.text = "GOLFHALLA"
	title_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	title_label.font_size = 200
	title_label.pixel_size = 0.004
	title_label.outline_size = 36
	title_label.modulate = Color("#E8C55A")
	var at: Vector3 = hall.get_meta("title_at", Vector3(0, 3.6, 0.5))
	title_label.position = at
	hall.add_child(title_label)


# --- Desktop: glide to a station ---------------------------------------------------

## Walk the desktop camera to a station along the clear way there. False when
## there is no way (or in VR, where you walk yourself).
func glide_to(s: Node3D) -> bool:
	if is_vr or player == null or s == null or nav == null:
		return false
	if not player.walking:
		player.start_walk()
	var pts: PackedVector3Array = nav.path(player.walker_position(), s.stand_point())
	if pts.size() < 2:
		return false
	_glide = {"pts": pts, "i": 1, "station": s}
	return true


func is_gliding() -> bool:
	return not _glide.is_empty()


func _step_glide(delta: float) -> void:
	if _glide.is_empty():
		return
	if not player.walking:
		_glide = {}
		return
	for k in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
		if Input.is_key_pressed(k):
			_glide = {}   # the visitor took over
			return
	var pts: PackedVector3Array = _glide.pts
	var s: Node3D = _glide.station
	var pos: Vector3 = player.walker_position()
	var left := GLIDE_SPEED * delta
	while left > 0.0 and int(_glide.i) < pts.size():
		var to := pts[int(_glide.i)]
		var d := Vector2(to.x - pos.x, to.z - pos.z)
		if d.length() <= left:
			pos = Vector3(to.x, pos.y, to.z)
			left -= d.length()
			_glide.i = int(_glide.i) + 1
		else:
			var step := d.normalized() * left
			pos += Vector3(step.x, 0, step.y)
			left = 0.0
	var space := get_world_3d().direct_space_state
	var y := HoleBuilder.floor_below(space, pos.x, pos.z, pos.y + 0.6, pos.y, HoleBuilder.FLOOR_LAYER | ChapterStage.WALK_LAYER)
	if not is_nan(y):
		pos.y = y
	# Look where you are going, then at the station once close.
	var done := int(_glide.i) >= pts.size()
	var target: Vector3 = s.global_position + Vector3(0, 1.1, 0)
	var eye := pos + Vector3(0, float(player.walk_eye), 0)
	var want_yaw: float = player._walk_yaw
	var want_pitch := 0.0
	var to_station := target - eye
	var remaining := Vector2(pts[pts.size() - 1].x - pos.x, pts[pts.size() - 1].z - pos.z).length()
	if done or remaining < 2.0:
		if Vector2(to_station.x, to_station.z).length() > 0.05:
			want_yaw = atan2(-to_station.x, -to_station.z)
			want_pitch = clampf(atan2(to_station.y, Vector2(to_station.x, to_station.z).length()), -0.6, 0.3)
	else:
		var ahead := pts[int(_glide.i)] - pos
		if Vector2(ahead.x, ahead.z).length() > 0.05:
			want_yaw = atan2(-ahead.x, -ahead.z)
	var k := 1.0 - exp(-8.0 * delta)
	var yaw: float = lerp_angle(player._walk_yaw, want_yaw, k)
	var pitch: float = lerpf(player._walk_pitch, want_pitch, k)
	if done:
		yaw = want_yaw
		pitch = want_pitch
	player.walk_place(pos, yaw, pitch)
	if done:
		_glide = {}
		if String(s.id) == "green":
			player.end_walk()   # to the practice ball


## The station under a click: the ray from the camera against a ball round
## each sign and each station's body. The one the ray passes nearest the
## middle of wins (so a sign seen past a nearer prop is still picked). Null
## when it hits none.
func pick_station(from: Vector3, dir: Vector3) -> Node3D:
	var best: Node3D = null
	var best_miss := 1.0
	for s in stations:
		for target in [[s.sign_point(), 0.5], [(s as Node3D).global_position + Vector3(0, 0.8, 0), 0.8]]:
			var c: Vector3 = target[0]
			var t := (c - from).dot(dir)
			if t <= 0.0:
				continue
			var miss := (from + dir * t).distance_to(c) / float(target[1])
			if miss <= best_miss:
				best_miss = miss
				best = s
	return best


func _unhandled_input(event: InputEvent) -> void:
	super._unhandled_input(event)
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).keycode
		if key == KEY_BRACKETLEFT:
			set_restore(restore_level - 1)
		elif key == KEY_BRACKETRIGHT:
			set_restore(restore_level + 1)
		elif key >= KEY_1 and key <= KEY_9 and not is_vr:
			var i := int(key - KEY_1)
			if i < stations.size():
				glide_to(stations[i])
	elif event is InputEventMouseButton and not is_vr:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and player and player.walking:
			var cam: Camera3D = player.camera
			var s := pick_station(cam.project_ray_origin(mb.position), cam.project_ray_normal(mb.position))
			if s:
				glide_to(s)
			get_viewport().set_input_as_handled()


# --- HUD ---------------------------------------------------------------------------

## The desktop HUD line: where you are, and what you are standing at.
func hub_text() -> String:
	var text := "Golfhalla mead hall  (grey-box, %s)" % RESTORE_NAMES[restore_level]
	if near:
		text += "\n%s" % near.plain_title()
		if String(near.blurb) != "":
			text += ": " + String(near.blurb).replace("\n", " ")
	return text


func _refresh_hud() -> void:
	super._refresh_hud()
	if _hud_label:
		_hud_label.text = hub_text()


func controls_text() -> String:
	var base := super.controls_text()
	if is_vr:
		return base
	return "\n".join([
		"Click a station's sign, or keys 1-%d  walk there" % stations.size(),
		"WASD or arrows  walk (Shift to hurry, right-drag to look)",
		"Tab  to the practice ball and back",
		"[ and ]  step through the hall's restoration",
		"M  the flat menu",
	]) + "\n\nOn the practice green:\n" + base


## The VR pause menu's last button.
func leave_label() -> String:
	return "Flat menu"


# --- The grey-box report: walk times and sight lines -------------------------------

## How much of a station's sign is in sight from `eye` (0-1): rays across the
## width of the sign, as large as it is drawn for that viewer, against
## everything that stops walking (walls, posts, props).
func sight(eye: Vector3, s: Node3D) -> float:
	var space := get_world_3d().direct_space_state
	var c: Vector3 = s.sign_point()
	var half: Vector2 = s.sign_half_size(eye)
	var side := (c - eye).cross(Vector3.UP).normalized() * half.x
	var clear := 0
	var rays := [-1.0, -0.5, 0.0, 0.5, 1.0]
	for k in rays:
		var q := PhysicsRayQueryParameters3D.create(eye, c + side * k, Scenery.WALL_LAYER)
		if space.intersect_ray(q).is_empty():
			clear += 1
	return float(clear) / rays.size()


## Where a station's sign sits in the view from `eye` looking along the spawn
## direction: {turn, rise (degrees right of and above straight ahead), half
## (its half width and height in degrees)}.
func sign_in_view(eye: Vector3, s: Node3D) -> Dictionary:
	var d: Vector3 = s.sign_point() - eye
	var flat := Vector3(d.x, 0, d.z)
	var dist := maxf(d.length(), 0.01)
	var half: Vector2 = s.sign_half_size(eye)
	return {
		"turn": -rad_to_deg(spawn_dir.signed_angle_to(flat.normalized(), Vector3.UP)) if flat.length() > 0.01 else 0.0,
		"rise": rad_to_deg(atan2(d.y, flat.length())),
		"half": Vector2(rad_to_deg(atan(half.x / dist)), rad_to_deg(atan(half.y / dist))),
	}


## Titles of the other signs that overlap this one in the view from `eye`.
func sign_overlaps(eye: Vector3, s: Node3D) -> Array:
	var a := sign_in_view(eye, s)
	var out := []
	for o in stations:
		if o == s:
			continue
		var b := sign_in_view(eye, o)
		var h: Vector2 = (a.half as Vector2) + (b.half as Vector2)
		if absf(angle_difference(deg_to_rad(a.turn), deg_to_rad(b.turn))) < deg_to_rad(h.x) and absf(a.rise - b.rise) < h.y:
			out.append(String(o.plain_title()))
	return out


## Is the station's sign in view from the spawn without turning?
func in_first_view(s: Node3D) -> bool:
	var d: Vector3 = s.sign_point() - spawn_point
	d.y = 0
	return d.length() < 0.01 or rad_to_deg(spawn_dir.angle_to(d.normalized())) <= VIEW_HALF_DEG


## One row per station, from the spawn: {id, title, straight (m), walk (m,
## round the props), vr_s (stick walking), desk_s, desk_fast_s (Shift),
## sight_vr, sight_desk (0-1 of the sign in sight), turn (degrees right of
## straight ahead), first_view, overlaps (other signs across it), at_spawn}.
func report() -> Array:
	var out := []
	for s in stations:
		var stand: Vector3 = s.stand_point()
		var walk: float = nav.distance(spawn_point, stand)
		out.append({
			"id": String(s.id), "title": String(s.plain_title()),
			"straight": Vector2(stand.x - spawn_point.x, stand.z - spawn_point.z).length(),
			"walk": walk,
			"vr_s": walk / VRP.MOVE_SPEED,
			"desk_s": walk / DP.WALK_SPEED,
			"desk_fast_s": walk / DP.WALK_FAST,
			"sight_vr": sight(spawn_point + Vector3(0, EYE_VR, 0), s),
			"sight_desk": sight(spawn_point + Vector3(0, EYE_DESKTOP, 0), s),
			"turn": sign_in_view(spawn_point + Vector3(0, EYE_VR, 0), s).turn,
			"first_view": in_first_view(s),
			"overlaps": sign_overlaps(spawn_point + Vector3(0, EYE_VR, 0), s),
			"at_spawn": s.at(spawn_point),
		})
	return out


func report_text() -> String:
	var lines := ["%-22s %8s %8s %7s %8s %8s  %-10s %s" % ["station", "straight", "walk", "VR", "desktop", "hurried", "sign seen", "where it is when you load in"]]
	for r in report():
		var where := "ahead" if absf(r.turn) < 4.0 else "%d deg %s" % [roundi(absf(r.turn)), "right" if r.turn > 0.0 else "left"]
		if not r.first_view:
			where += ", a turn of the head"
		if r.at_spawn:
			where += "  (at the spawn)"
		if not (r.overlaps as Array).is_empty():
			where += "  (sign across: %s)" % ", ".join(r.overlaps)
		lines.append("%-22s %6.1f m %6.1f m %5.1f s %6.1f s %6.1f s  %-10s %s" % [r.title, r.straight, r.walk, r.vr_s, r.desk_s,
				r.desk_fast_s, "%d%%" % roundi(minf(r.sight_vr, r.sight_desk) * 100.0), where])
	return "\n".join(lines)
