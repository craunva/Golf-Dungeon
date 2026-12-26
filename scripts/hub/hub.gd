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
## The hall is the main menu (Casey, 2026-12-14): the game boots into it
## (hole_menu.gd, `--menu` for the flat one) and each station opens its mode.
##   Continue stone   the next chapter still to cleanse, on the last mode
##   Campaign map     a panel: every unlocked chapter and a quick 9-hole run,
##                    each on Easy, Normal or Hard
##   Practice cup     sinking a putt opens Free play (the flat hole list)
##   Guest stone      the multiplayer lobby (its Back comes here); in a room,
##                    a panel: its name, who is in, leave
##   Options          a panel: ball, trail, comfort (VR), flat menu, quit
##   Cosmetics  your ghost, sheet, helmet, club and ball, from live previews
##   Hearth, challenge board: a line saying what they will be
## Runs started here come back here. Desktop: E uses the station you are at; a
## click on a sign or keys 1-8 walk there and use it. VR: A at a station.
## Everything that leaves the hall goes through `_launch` (tests hook it).
##
## In a multiplayer room (Casey, 2026-12-26) hosting and joining land
## everyone here, as ghosts to each other (hub_party.gd). Whatever the host
## picks, at any station or in the flat menu, starts for the whole room
## (NetSession.play_run / play_hole), and the room comes back here after it.
## Guests can walk, putt and dress up; the picks are the host's.
##
## It began as a grey-box for checking scale, sight lines and how quickly
## each station is reached (`report()`).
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
## Desktop: WASD walks (Shift hurries), the mouse is locked and looks (Casey,
## 2026-12-18), E on the sign you face (or a click, at the view's middle) or
## keys 1-9 glide there and use it, E uses the station you are at, Esc closes a panel, Tab goes to the practice ball, [ and ] step the
## hall's restoration, M is the flat menu.

const Nav := preload("res://scripts/hub/hub_nav.gd")
const Station := preload("res://scripts/hub/hub_station.gd")
const Party := preload("res://scripts/hub/hub_party.gd")
const Cosmetics := preload("res://scripts/hub/cosmetics_panel.gd")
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

## What the hall looks like per restoration step: cold and moonlit when
## ruined, warm once the hearth burns. GUESSes, for the grey-box.
const MOODS := [
	{"ambient": "#5a668c", "energy": 0.65, "moon": 0.6, "fog": "#12151f", "bg": "#090b12", "density": 0.022},
	{"ambient": "#6a5f74", "energy": 0.6, "moon": 0.45, "fog": "#1a1418", "bg": "#0c0a0e", "density": 0.02},
	{"ambient": "#75614f", "energy": 0.6, "moon": 0.3, "fog": "#1d1410", "bg": "#0e0a08", "density": 0.018},
	{"ambient": "#84694f", "energy": 0.7, "moon": 0.3, "fog": "#20150e", "bg": "#0e0a08", "density": 0.014},
]
const RESTORE_NAMES := ["ruined", "hearth relit", "banners back, roof mended", "feast table set"]

const HUB_SCENE := "res://hub.tscn"
const LOBBY := preload("res://scripts/net/lobby.gd")
## How long a line from `tell` stays on the HUD (s).
const MESSAGE_TIME := 5.0
## "Building ..." stays until the hole opens, or this long (s).
const BUILD_MESSAGE_TIME := 60.0
## Where each golfer of a room loads in, metres right of the spawn, by seat.
const SPAWN_SIDE := [0.0, 0.9, -0.9, 1.8]
## What only the host may do in a room (`_launch` kinds).
const HOST_PICKS := ["run", "free_play", "flat_menu"]
const GUEST_WAITS := "The host picks what to play."
## What using each station does, as the prompt shows it.
const PROMPTS := {
	"map": "open the campaign map",
	"options": "open the options",
	"cosmetics": "choose your ghost, helmet, club and ball",
	"guests": "open the multiplayer lobby",
	"green": "go to the practice ball",
}
## Stations that do not open anything yet, and what they say instead.
const NOT_YET := {
	"hearth": "The ready ring is not built yet. In multiplayer the host picks the course at any station.",
	"challenges": "Challenge putts are not built yet.",
}

## The run mode last picked (Continue uses it).
static var last_mode := "normal"

var world: Node3D
var hall: Node3D
var stations: Array = []
var nav: RefCounted
var restore_level := 0
## The station the visitor is at, or null.
var near: Node3D = null
var title_label: Node3D     # the carved board over the hall
var _glide := {}
var _walls: StaticBody3D
var _restore_bodies: Array = []
## func(kind: String, data: Dictionary): set by tests, called instead of
## leaving the hall (see `_launch`).
var launch_hook: Callable
## The panel open now (a station's id), or "".
var panel_id := ""
## The cosmetics panel's open tab (Cosmetics.TABS).
var cosmetics_tab := "body"
var _panel_layer: CanvasLayer   # desktop
var _vr_panel: VRPanel          # VR
## The others in our room (null on our own).
var party: Node
var _room_names := {}           # id -> name, to say who came and went
var _message := ""
var _message_time := 0.0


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
	# The flat menu opened from here (Free play) shows its list rather than
	# booting back into the hall, also when the hall was the first scene.
	load("res://scripts/hole_menu.gd")._skipped_once = true
	var sp := world.get_node("Spawn") as Node3D
	var dir := -sp.global_basis.z
	dir.y = 0
	spawn_dir = dir.normalized() if dir.length() > 0.01 else Vector3.FORWARD
	spawn_point = Vector3(sp.global_position.x, world.global_position.y, sp.global_position.z)
	var net := room()
	if net:   # side by side, not inside each other
		spawn_point += spawn_dir.cross(Vector3.UP) * float(SPAWN_SIDE[net.seat(net.my_id()) % SPAWN_SIDE.size()])

	super._ready()

	_prepare_scenery()
	# Out as the ball drops under the green's stone base (it never touches the
	# hall, so it sinks through the floor and is out just below it).
	ball.out_of_bounds_y = hole.min_floor_y() - HoleBuilder.BASE_THICKNESS + HoleBuilder.BALL_RADIUS
	holed.connect(_on_green_holed)
	for s in stations:
		s.show_blurb = is_vr
	_refresh_stations()
	if not is_vr:
		for i in stations.size():
			stations[i].number = i + 1
		player.walk_eye = EYE_DESKTOP
		player.walk_click_returns = false
		player.walk_place(spawn_point, atan2(-spawn_dir.x, -spawn_dir.z), 0.0, true)
	_build_title()
	_build_doorway()
	set_restore(_start_restore())
	_enter_room()
	_refresh_hud()


# --- The room (multiplayer) ----------------------------------------------------------

## The multiplayer room we are in, or null on our own.
func room() -> NetSession:
	if not is_inside_tree():
		return null
	var s := NetSession.current(get_tree())
	return s if s and s.in_room() else null


## In someone else's room: the host does the picking.
func is_guest() -> bool:
	var s := room()
	return s != null and not s.is_host()


func _enter_room() -> void:
	var s := room()
	if s == null:
		return
	party = Party.new()
	party.name = "Party"
	party.game = self
	party.session = s
	add_child(party)
	s.players_changed.connect(_on_room_changed)
	s.noticed.connect(func(text: String): tell(text, BUILD_MESSAGE_TIME if text.contains("Building") else MESSAGE_TIME))
	s.ended.connect(_on_room_closed)
	_room_names = _names(s)
	_refresh_stations()
	if is_vr:   # the desktop HUD has a line for it all the time
		tell("%s is open. Pick what to play when everyone is here." % s.room_label() if s.is_host()
				else "You are in %s's hall. The host picks what to play." % s.player_name(1), MESSAGE_TIME * 2.0)


static func _names(s: NetSession) -> Dictionary:
	var out := {}
	for id in s.players:
		out[id] = s.player_name(id)
	return out


func _on_room_changed() -> void:
	var s := room()
	if s == null:
		return
	var now := _names(s)
	for id in now:
		if not _room_names.has(id):
			tell("%s joined." % now[id])
	for id in _room_names:
		if not now.has(id):
			tell("%s left." % _room_names[id])
	_room_names = now
	_refresh_stations()
	if panel_id == "guests":
		open_panel("guests")
	_refresh_hud()


## The room is gone (we left, or the host did): the hall is ours again.
func _on_room_closed(reason: String) -> void:
	if party:
		party.queue_free()
		party = null
	NetSession.last_message = ""   # said here, not again in the lobby
	if own_ghost:
		own_ghost.set_color(GhostBall.COLORS[0])
	_refresh_stations()
	if panel_id == "guests":
		close_panel()
	tell(reason)


func leave_room() -> void:
	var s := room()
	if s == null:
		return
	var hosting := s.is_host()
	s.leave()
	_on_room_closed("You closed the room." if hosting else "You left the room.")


## What each station's words say, which goes with being in a room or not.
func _refresh_stations() -> void:
	for s in stations:
		var p := station_prompt(s)
		s.prompt = ("A: " + p) if is_vr and p != "" else ""


## "Room GOLF42, 2 players", for the HUD.
func room_line() -> String:
	var s := room()
	if s == null:
		return ""
	var n := s.players.size()
	return "%s, %d player%s.  %s" % [s.room_label(), n, "" if n == 1 else "s",
			"What you pick starts for everyone." if s.is_host() else GUEST_WAITS]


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


## Sinking a putt on the practice green opens Free play.
func _on_green_holed(_strokes: int) -> void:
	await get_tree().create_timer(GREEN_RESET_TIME).timeout
	if is_inside_tree() and is_holed:
		_launch("free_play")
		if is_inside_tree():
			reset_hole()


## The label over the cup. Sinking the ball here opens Free play.
func _plain_glance() -> String:
	if is_holed:
		return "In!  %d stroke%s\nOpening Free play..." % [strokes, "" if strokes == 1 else "s"]
	return "Free play cup\nSink a putt to pick any hole" if strokes == 0 else "Free play cup\nStrokes: %d" % strokes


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
		if ChapterDef.is_cleared(c.id) and not c.bonus:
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
	var cam := get_viewport().get_camera_3d()
	if cam:
		for s in stations:
			s.face(cam.global_position)
		# The desktop HUD names the station you look at from across the hall.
		var look: Node3D = pick_station(cam.global_position, -cam.global_basis.z) if near == null and not is_vr else null
		if look != _faced:
			_faced = look
			_refresh_hud()
	if _cup_label:
		_cup_label.visible = (near != null and near == station("green")) or p.distance_to(_cup_label.global_position) < 3.0
	_step_glide(delta)
	if _message_time > 0.0:
		_message_time -= delta
		if _message_time <= 0.0:
			_message = ""
			_refresh_hud()
	# A VR panel shut by the player (stick click) is gone: so is the panel.
	if panel_id != "" and _panel_layer == null and not is_instance_valid(_vr_panel):
		_vr_panel = null
		panel_id = ""


func _build_title() -> void:
	title_label = Node3D.new()
	title_label.name = "Title"
	var at: Vector3 = hall.get_meta("title_at", Vector3(0, 3.5, 1.2))
	title_label.position = at
	hall.add_child(title_label)
	var pm := PaletteMesher.new(5)
	for k in 3:
		# Three rough planks, their ends not quite in line.
		var w: float = [3.3, 3.42, 3.26][k]
		pm.box(Transform3D(Basis.IDENTITY, Vector3([0.02, 0.0, -0.03][k], (k - 1) * 0.215, 0)), Vector3(w, 0.205, 0.07), "wood", [2, 1, 2][k])
	for sx: float in [-1.35, 1.35]:
		pm.box(Transform3D(Basis.IDENTITY, Vector3(sx, 0, 0.045)), Vector3(0.09, 0.7, 0.03), "iron", 1)
		for k in 7:
			var turned := Basis(Vector3.UP, PI / 2.0 * (k % 2))
			pm.box(Transform3D(turned, Vector3(sx, 0.42 + k * 0.15, 0)), Vector3(0.07, 0.17, 0.022), "iron", 1)
	CarvedText.write(pm, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.036)), "GOLFHALLA", 0.36)
	var board := MeshInstance3D.new()
	board.name = "Board"
	board.mesh = PaletteMesher.make_mesh(pm.commit())
	title_label.add_child(board)


## What you see through the open door: dusk over the fjord. A pane just
## inside the doorway's black back wall whose shader looks along the viewer's
## own line of sight, so it shifts like a real view, in VR too.
func _build_doorway() -> void:
	var pane := MeshInstance3D.new()
	pane.name = "Outside"
	var q := QuadMesh.new()
	q.size = Vector2(2.2, 2.3)
	pane.mesh = q
	pane.position = Vector3(0, 1.15, 8.045)   # the footing's dark backing stands at 8.06
	pane.rotation.y = PI
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = OUTSIDE
	pane.material_override = m
	hall.add_child(pane)


const OUTSIDE := """
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
varying vec3 at;
varying vec3 dir;
float ridge(float a, float f, float s) {
	float x = a * f + s;
	float i = floor(x);
	float t = x - i;
	float p = fract(i * 0.61803 + s * 0.37);
	float q = fract((i + 1.0) * 0.61803 + s * 0.37);
	return mix(p, q, t);
}
void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 d = normalize(at - CAMERA_POSITION_WORLD);
	float a = atan(d.x, d.z);
	float y = d.y;
	vec3 col = mix(vec3(0.93, 0.55, 0.36), vec3(0.60, 0.30, 0.46), smoothstep(0.0, 0.16, y));
	col = mix(col, vec3(0.20, 0.14, 0.34), smoothstep(0.12, 0.5, y));
	float open = smoothstep(0.02, 0.3, abs(a));
	float far = (0.06 + 0.17 * ridge(a, 5.0, 2.0)) * (0.15 + 0.85 * open);
	if (y < far) {
		col = mix(vec3(0.42, 0.28, 0.42), vec3(0.34, 0.24, 0.40), clamp(y / 0.2, 0.0, 1.0));
		if (y > 0.13 + 0.03 * ridge(a, 31.0, 5.0)) col = vec3(0.66, 0.54, 0.64);
	}
	float hills = (0.02 + 0.05 * ridge(a, 9.0, 7.0)) * smoothstep(0.08, 0.35, abs(a));
	if (y < hills) col = vec3(0.17, 0.17, 0.15);
	if (y < 0.0) {
		// The fjord, then the grass before the door with a worn path in it.
		float reach = CAMERA_POSITION_WORLD.y / max(-y, 0.001);
		vec2 g = CAMERA_POSITION_WORLD.xz + d.xz * reach;
		float shore = 26.0 + 3.0 * ridge(g.x, 0.23, 1.0);
		if (g.y > shore) {
			col = mix(vec3(0.17, 0.18, 0.28), vec3(0.62, 0.38, 0.36), smoothstep(-0.09, 0.0, y) * (1.0 - open * 0.7));
		} else {
			float cell = ridge(g.x + g.y * 0.7, 0.6, 3.0) * 0.5 + ridge(g.y - g.x * 0.4, 0.5, 9.0) * 0.5;
			col = mix(vec3(0.10, 0.125, 0.055), vec3(0.155, 0.17, 0.075), cell);
			float path = 0.75 + 0.35 * ridge(g.y, 0.8, 4.0);
			if (abs(g.x) < path) col = mix(vec3(0.17, 0.125, 0.09), vec3(0.14, 0.10, 0.075), cell);
		}
	}
	ALBEDO = pow(col, vec3(1.6));
}
"""


# --- Desktop: glide to a station ---------------------------------------------------

## Walk the desktop camera to a station along the clear way there. False when
## there is no way (or in VR, where you walk yourself).
func glide_to(s: Node3D, use := false) -> bool:
	if is_vr or player == null or s == null or nav == null:
		return false
	if not player.walking:
		player.start_walk()
	var pts: PackedVector3Array = nav.path(player.walker_position(), s.stand_point())
	if pts.size() < 2:
		return false
	_glide = {"pts": pts, "i": 1, "station": s, "use": use}
	return true


## A click on a station's sign (or its key): use it when you are there
## already, else walk there and use it on arrival.
func go_and_use(s: Node3D) -> void:
	if s == null:
		return
	if station_at(visitor_point()) == s:
		use_station(s)
	elif not glide_to(s, true):
		use_station(s)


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
		var use: bool = _glide.get("use", false)
		_glide = {}
		if use:
			use_station(s)
		elif String(s.id) == "green":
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


func _input(event: InputEvent) -> void:
	# Esc closes a panel before the desktop player sees it.
	if panel_id != "" and event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		close_panel()
		get_viewport().set_input_as_handled()


## The desktop player frees the locked mouse while this is true (a station's
## panel is open).
func wants_cursor() -> bool:
	return panel_id != ""


func _unhandled_input(event: InputEvent) -> void:
	super._unhandled_input(event)
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).keycode
		if key == KEY_E and not is_vr and panel_id == "":
			if not use_station() and player and player.walking:
				# Not at a station: the sign you face (the mouse is locked, so
				# the view's middle is where you look).
				var cam: Camera3D = player.camera
				var faced := pick_station(cam.global_position, -cam.global_basis.z)
				if faced:
					go_and_use(faced)
		elif key == KEY_BRACKETLEFT:
			set_restore(restore_level - 1)
		elif key == KEY_BRACKETRIGHT:
			set_restore(restore_level + 1)
		elif key >= KEY_1 and key <= KEY_9 and not is_vr:
			var i := int(key - KEY_1)
			if i < stations.size():
				go_and_use(stations[i])
	elif event is InputEventMouseButton and not is_vr:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and player and player.walking and panel_id == "":
			var cam: Camera3D = player.camera
			var s := pick_station(cam.project_ray_origin(mb.position), cam.project_ray_normal(mb.position))
			if s:
				go_and_use(s)
			get_viewport().set_input_as_handled()


# --- HUD ---------------------------------------------------------------------------

## The desktop HUD line: where you are, and what you are standing at.
func hub_text() -> String:
	var text := "Golfhalla mead hall  (%s)" % RESTORE_NAMES[restore_level]
	if room():
		text += "\n" + room_line()
	if near:
		text += "\n%s" % near.plain_title()
		if String(near.blurb) != "":
			text += ": " + String(near.blurb).replace("\n", " ")
		var p := station_prompt(near)
		if p != "" and not is_vr:
			text += "\nE: " + p
	elif _faced and is_instance_valid(_faced):
		text += "\n%s\nE or %d: walk there" % [_faced.plain_title(), _faced.number]
	if _message != "":
		text += "\n" + _message
	return text


## The hall keeps a plain text line (no hole card) and the practice cup's
## words over its cup, which show only while you are at the green.
var _hud_label: Label
var _hud_board: PanelContainer
var _cup_label: Label3D
var _faced: Node3D      # the station looked at from afar (desktop)


func _build_hud() -> void:
	super._build_hud()
	_cup_label = Label3D.new()
	_cup_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_cup_label.font_size = 48
	_cup_label.pixel_size = 0.002
	_cup_label.outline_size = 12
	_cup_label.position = hole.cup + Vector3(0, 1.35, 0)
	_cup_label.add_to_group(CaptureKit.GROUP_HUD3D)
	add_child(_cup_label)
	if hud_card:
		var layer := hud_card.get_parent()
		hud_card.queue_free()
		hud_card = null
		_hud_board = PanelContainer.new()
		_hud_board.add_theme_stylebox_override("panel", UIBox.make(UIBox.Kind.PLANK, Vector2(14, 7), "hall"))
		_hud_board.position = Vector2(16, 12)
		_hud_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hud_label = UIStyle.label("", 15)
		_hud_board.add_child(_hud_label)
		layer.add_child(_hud_board)


func _refresh_hud() -> void:
	super._refresh_hud()
	if _cup_label:
		_cup_label.text = _plain_glance()
	if _hud_label:
		_hud_label.text = hub_text()
		_hud_board.reset_size()
		_hud_board.visible = panel_id == ""   # not behind an open panel


func controls_text() -> String:
	var base := super.controls_text()
	if is_vr:
		return base
	return "\n".join([
		"Face a station's sign and press E, or keys 1-%d  walk there and use it" % stations.size(),
		"E  use the station you are at (Esc closes a panel)",
		"WASD or arrows  walk (Shift to hurry), the mouse looks around",
		"Tab  to the practice ball and back",
		"[ and ]  step through the hall's restoration",
		"M  leave the room" if is_guest() else "M  the flat menu",
	]) + "\n\nOn the practice green:\n" + base


## The VR pause menu's last button.
func leave_label() -> String:
	return "Leave the room" if is_guest() else "Flat menu"


## M, or the VR pause menu's last button.
func back_to_menu() -> void:
	if is_guest():
		leave_room()
	else:
		_launch("flat_menu")


# --- Using the stations -------------------------------------------------------------

## What using station `s` does, for its prompt ("" when it does nothing yet).
func station_prompt(s: Node3D) -> String:
	var id := String(s.id)
	if is_guest() and id in ["continue", "map"]:
		return "see what the host can pick" if id == "map" else ""
	if room() and id == "guests":
		return "see the room, or leave it"
	if id == "continue":
		var c := next_chapter()
		return "play %s (%s)" % [chapter_label(c) if c else "a 9-hole run", RunState.MODE_NAMES[last_mode]]
	return PROMPTS.get(id, "")


## The chapter Continue plays: the first unlocked one not cleansed yet, else
## the last one. Null when there are no chapters (Continue plays a 9-hole run).
static func next_chapter() -> ChapterDef:
	var list := ChapterDef.all()
	var road := list.filter(func(c): return not c.bonus)
	for i in list.size():
		if not list[i].bonus and ChapterDef.is_unlocked(list, i) and not ChapterDef.is_cleared(list[i].id):
			return list[i]
	return road[road.size() - 1] if not road.is_empty() else null


static func chapter_label(c: ChapterDef) -> String:
	return c.label(ChapterDef.all().map(func(x): return x.id).find(c.id) + 1)


## Use station `s` (the one the visitor is at when null). False when there is
## nothing there to use (VR then jumps to the ball, as A does on a hole).
func use_station(s: Node3D = null) -> bool:
	if s == null:
		s = near
	if s == null:
		return false
	var id := String(s.id)
	match id:
		"continue":
			return _launch("run", {"chapter": next_chapter(), "mode": last_mode})
		"map", "options", "cosmetics":
			open_panel(id)
			return true
		"guests":
			if room():
				open_panel(id)
				return true
			return _launch("lobby")
		"green":
			if is_vr:
				return false   # A then jumps to the practice ball
			player.end_walk()
			return true
	if NOT_YET.has(id):
		tell(NOT_YET[id])
		return true
	return false


## A line on the HUD for a few seconds (a toast in VR).
func tell(text: String, seconds := MESSAGE_TIME) -> void:
	_message = text
	_message_time = seconds
	if is_vr and player and player.has_method("_show_toast"):
		player._show_toast(text, seconds)
	_refresh_hud()


## Leave the hall for `kind`:
##   run        a campaign chapter (data.chapter) or, with none, a 9-hole run,
##              on data.mode; it comes back here when left or over
##   lobby      the multiplayer lobby (its Back comes here)
##   free_play  the flat hole list
##   flat_menu  the flat menu
##   quit       the game
## In a room only the host's picks count, and a run starts for everyone.
## With `launch_hook` set (tests) it is called instead.
func _launch(kind: String, data := {}) -> bool:
	var net := room()
	if net and kind in HOST_PICKS and (is_guest() or net.preparing):
		close_panel()
		tell(GUEST_WAITS if is_guest() else "Still building what you picked.", MESSAGE_TIME if is_guest() else BUILD_MESSAGE_TIME)
		return true
	if kind == "run":
		last_mode = String(data.get("mode", last_mode))
	if launch_hook.is_valid():
		launch_hook.call(kind, data)
		return true
	close_panel()
	var tree := get_tree()
	match kind:
		"run" when net != null:
			net.play_run(last_mode, data.get("chapter"))   # everyone stays in the hall until it is built
		"run":
			begin_run(data.get("chapter"), last_mode).start()
		"lobby":
			LOBBY.back_scene = HUB_SCENE
			VRFade.change(tree, func(): tree.change_scene_to_file(NetSession.LOBBY_SCENE))
		"free_play", "flat_menu":
			RunDirector.stop(tree)
			VRFade.change(tree, func(): tree.change_scene_to_file(MENU_SCENE))
		"quit":
			tree.quit()
	return true


## A solo run that comes back to the hall (call start() on it).
func begin_run(chapter: ChapterDef, mode: String) -> RunDirector:
	var d := RunDirector.begin(get_tree(), mode, [{"id": 1, "name": "You"}], null, -1, RunState.LENGTH, chapter)
	d.return_scene = HUB_SCENE
	return d


## Open a station's panel: on the desktop a window over the view, in VR a
## board in front of the headset to point at (the pause menu's pointer).
func open_panel(id: String) -> void:
	close_panel()
	var ui := _panel_ui(id)
	if ui == null:
		return
	panel_id = id
	if is_vr or (player and player.has_method("open_extra_panel")):
		_vr_panel = VRPanel.create(Vector2(460, 600), 0.8)
		_vr_panel.name = "StationPanel"
		_vr_panel.set_ui(ui)
		player.open_extra_panel(_vr_panel)
	else:
		_panel_layer = CanvasLayer.new()
		_panel_layer.name = "StationPanel"
		_panel_layer.layer = 5
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel_layer.add_child(center)
		center.add_child(ui)
		add_child(_panel_layer)
	_refresh_hud()


## The cosmetics panel on `tab` (its tabs and picks reopen it).
func open_cosmetics(tab := "") -> void:
	if tab != "":
		cosmetics_tab = tab
	open_panel("cosmetics")


func close_panel() -> void:
	if _panel_layer:
		_panel_layer.queue_free()
		_panel_layer = null
	if _vr_panel and is_instance_valid(_vr_panel):
		if player and player.get("extra_panel") == _vr_panel:
			player.close_menu()
		else:
			_vr_panel.queue_free()
	_vr_panel = null
	panel_id = ""
	if _hud_board:
		_hud_board.visible = true


## The panel's buttons, found by name (tests press them).
func panel_button(button_name: String) -> Button:
	var root: Node = _panel_layer if _panel_layer else (_vr_panel if _vr_panel and is_instance_valid(_vr_panel) else null)
	return root.find_child(button_name, true, false) as Button if root else null


func _panel_ui(id: String) -> Control:
	var frame := UIStyle.frame(0.97)
	frame.custom_minimum_size = Vector2(440, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	frame.add_child(col)
	match id:
		"map": _map_panel(col)
		"options": _options_panel(col)
		"guests": _guests_panel(col)
		"cosmetics": Cosmetics.build(col, cosmetics_tab, open_cosmetics, GhostBall.COLORS[0])
		_: return null
	var close := UIStyle.button("Close" + ("" if is_vr else "  (Esc)"), 17)
	close.name = "Close"
	close.pressed.connect(close_panel, CONNECT_DEFERRED)
	col.add_child(close)
	return frame


## The room we are in: its name to pass on, who is here, and the way out.
func _guests_panel(col: VBoxContainer) -> void:
	var s := room()
	col.add_child(UIStyle.heading("Your room" if s == null or s.is_host() else "%s's room" % s.player_name(1), 28))
	if s == null:
		return
	if s.join_text() != "":
		var row := HBoxContainer.new()
		col.add_child(row)
		var code := UIStyle.label(s.room_label(), 26, UIStyle.GOLD)   # plain letters: O and 0 must not mix
		code.name = "JoinCode"
		code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(code)
		if not is_vr:
			var copy := UIStyle.button("Copy", 15, 34)
			copy.name = "Copy"
			copy.pressed.connect(func(): DisplayServer.clipboard_set(s.join_text()); copy.text = "Copied")
			row.add_child(copy)
		col.add_child(UIStyle.label("Friends type this under Multiplayer to come in." if s.transport.join_code() != ""
				else "Friends on your network open Same network and type this. Windows may ask to let the game through.", 14, UIStyle.MUTED, true))
	var card := UIStyle.paper()
	col.add_child(card)
	var names := VBoxContainer.new()
	card.add_child(names)
	names.add_child(UIStyle.title("Players  %d of %d" % [s.join_order.size(), NetTransport.MAX_PLAYERS], 18, UIStyle.INK_MUTED))
	for id in s.join_order:
		var tags := []
		if id == 1:
			tags.append("host")
		if id == s.my_id():
			tags.append("you")
		names.add_child(UIStyle.label(s.player_name(id) + ("" if tags.is_empty() else "  (%s)" % ", ".join(tags)), 18, UIStyle.INK))
	col.add_child(UIStyle.label("Whatever you pick in the hall starts for everyone." if s.is_host() else GUEST_WAITS, 15, UIStyle.TEXT, true))
	var leave := UIStyle.button("Close the room for everyone" if s.is_host() else "Leave the room", 18)
	leave.name = "LeaveRoom"
	leave.pressed.connect(leave_room, CONNECT_DEFERRED)
	col.add_child(leave)


## Every chapter (locked ones greyed), then a quick 9-hole run, each with
## its three modes.
func _map_panel(col: VBoxContainer) -> void:
	col.add_child(UIStyle.heading("Campaign map", 28))
	# Two chapters side by side on the desktop; one column to scroll in VR.
	var grid := GridContainer.new()
	grid.columns = 1 if is_vr else 2
	grid.add_theme_constant_override("h_separation", 22)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if is_vr:
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.add_child(grid)
		col.add_child(scroll)
	else:
		col.add_child(grid)
	var place := func() -> VBoxContainer:
		var box := VBoxContainer.new()
		box.custom_minimum_size = Vector2(0 if is_vr else 372, 0)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_theme_constant_override("separation", 5)
		grid.add_child(box)
		return box
	var list := ChapterDef.all()
	for i in list.size():
		var c := list[i]
		var box: VBoxContainer = place.call()
		if not ChapterDef.is_unlocked(list, i):
			box.add_child(UIStyle.title("Chapter %d" % (i + 1), 18, UIStyle.MUTED))
			box.add_child(UIStyle.label("Cleanse the chapter before it to open this one.", 15, UIStyle.MUTED, true))
			continue
		var cleared := ChapterDef.is_cleared(c.id)
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 10)
		name_row.add_child(UIStyle.title(c.label(i + 1), 18))
		if cleared:
			name_row.add_child(UIStyle.label("cleansed", 14, UIStyle.MUTED))
		box.add_child(name_row)
		box.add_child(_mode_row("Chapter_" + c.id, c))
		box.add_child(_practice_row(c, i + 1))
	var quick: VBoxContainer = place.call()
	quick.add_child(UIStyle.title("Quick play: 9 random holes", 18))
	quick.add_child(_mode_row("QuickRun", null))
	# Every hole, the generator and the workshop: the flat menu's hole list
	# (Casey, 2026-12-14: so nothing is out of reach from the hall).
	var fp := UIStyle.button("Free play: any hole, generator, workshop", 17)
	fp.name = "FreePlay"
	fp.pressed.connect(func(): _launch("free_play"), CONNECT_DEFERRED)
	col.add_child(fp)


## Practice (Casey 2026-12-18): the chapter's handcrafted back nine in its
## scenery, or its last hole alone (the boss), on the last mode played.
func _practice_row(c: ChapterDef, number: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	for kind in ChapterDef.PRACTICE:
		var b := UIStyle.button("Practice: " + ("back nine" if kind == "back9" else "hole %d alone" % (c.random_holes + c.holes.size())), 15, 34)
		b.name = "Practice_%s_%s" % [c.id, kind]
		b.tooltip_text = c.practice_label(number, kind)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): _launch("run", {"chapter": c.practice(kind), "mode": last_mode}), CONNECT_DEFERRED)
		row.add_child(b)
	return row


func _mode_row(prefix: String, c: ChapterDef) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	for mode in RunState.MODES:
		var b := UIStyle.button("%s %d%s" % [RunState.MODE_NAMES[mode], RunState.MODES[mode], CombatPlay.HEART], 16, 38)
		b.name = "%s_%s" % [prefix, mode]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): _launch("run", {"chapter": c, "mode": mode}), CONNECT_DEFERRED)
		row.add_child(b)
	return row


func _options_panel(col: VBoxContainer) -> void:
	col.add_child(UIStyle.heading("Options", 28))
	var items := [
		["Trail", "Ball trail: %s" % ("on" if BallTrail.enabled else "off"), func(): BallTrail.set_enabled(not BallTrail.enabled)],
		["Ball", "Ball: %s" % BallLook.style_name(), func(): BallLook.next_style()],
	]
	if is_vr and player:
		items.append(["Vignette", "Comfort vignette: %s" % ("on" if player.vignette_enabled else "off"), func(): player.vignette_enabled = not player.vignette_enabled])
		items.append(["SwapHand", "Swap putter hand", func(): player.swap_putter_hand()])
	for it in items:
		var b := UIStyle.button(it[1], 18)
		b.name = it[0]
		var act: Callable = it[2]
		b.pressed.connect(func(): act.call(); open_panel("options"), CONNECT_DEFERRED)
		col.add_child(b)
	for it in [["FlatMenu", "Flat menu (holes, workshop, multiplayer)", "flat_menu"], ["Quit", "Quit the game", "quit"]]:
		var b := UIStyle.button(it[1], 18)
		b.name = it[0]
		var kind: String = it[2]
		b.pressed.connect(func(): _launch(kind), CONNECT_DEFERRED)
		col.add_child(b)


# --- The grey-box report: walk times and sight lines -------------------------------

## How much of a station's sign is in sight from `eye` (0-1): rays across the
## width of the sign, as large as it is drawn for that viewer, against
## everything that stops walking (walls, posts, props).
func sight(eye: Vector3, s: Node3D) -> float:
	var space := get_world_3d().direct_space_state
	var c: Vector3 = s.sign_point()
	var half: Vector2 = s.sign_half_size()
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
	var half: Vector2 = s.sign_half_size()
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
