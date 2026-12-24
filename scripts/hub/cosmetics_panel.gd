extends RefCounted
## The mead hall's cosmetics station panel (Casey, 2026-12-18): tabs along
## the top (Ghost, Ball; cloth and hats go here later), each a grid of small
## live 3D previews to click. The pick is the same setting the desktop options
## and the VR pause menu cycle (GhostLook, BallLook): saved, applied at once
## and, for the ghost, sent to the other players.
##
## Each preview is its own little world (a SubViewport) with a key light, so
## it looks the same in the desktop window and on the VR board. The ghosts
## sway gently from side to side so their cloth moves; the balls turn.

const TABS := ["ghost", "ball"]
const TAB_NAMES := {"ghost": "Ghost", "ball": "Ball"}
const GHOST_CARD := Vector2i(200, 170)
const BALL_CARD := Vector2i(96, 84)
## A picked card's frame.
const PICKED := UIStyle.GOLD


## Fills `col` with the tab row and the open tab's grid. `reopen` rebuilds the
## panel on `tab` (after a pick, so the frame moves).
static func build(col: VBoxContainer, tab: String, reopen: Callable, colour: Color) -> void:
	col.add_child(UIStyle.heading("Cosmetics", 28))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	for t in TABS:
		var b := UIStyle.button(TAB_NAMES[t], 18, 38)
		b.name = "Tab_" + t
		b.toggle_mode = true
		b.button_pressed = t == tab
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): reopen.call(t), CONNECT_DEFERRED)
		tabs.add_child(b)
	col.add_child(tabs)
	var grid := GridContainer.new()
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	col.add_child(grid)
	if tab == "ball":
		grid.columns = 4
		for i in BallLook.STYLES.size():
			var pick := func(): BallLook.set_style(i); reopen.call("ball")
			grid.add_child(_card("Ball_%d" % i, BallLook.style_name(i), ball_preview(i), BALL_CARD, i == BallLook.style, pick, 12))
	else:
		grid.columns = 2
		var cur := GhostLook.current()
		for body in GhostLook.BODIES:
			var b: String = body
			var pick := func():
				var look := GhostLook.current()
				look.body = b
				GhostLook.set_current(look)
				reopen.call("ghost")
			grid.add_child(_card("Ghost_" + b, GhostLook.BODY_NAMES[b], ghost_preview(b, cur, colour), GHOST_CARD, b == cur.body, pick, 16))


## A clickable card: the preview with its name under it, framed gold when
## it is the current pick.
static func _card(card_name: String, title: String, world: Node3D, size: Vector2i, picked: bool, pick: Callable, font := 14) -> Control:
	var b := Button.new()
	b.name = card_name
	b.custom_minimum_size = Vector2(size)
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = title
	var normal := StyleBoxFlat.new()
	normal.bg_color = UIBox.FELT_DARK.darkened(0.35)
	normal.set_corner_radius_all(3)
	normal.set_border_width_all(3 if picked else 1)
	normal.border_color = PICKED if picked else UIBox.RAIL
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = UIBox.FELT_LINE
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.pressed.connect(pick, CONNECT_DEFERRED)
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 0)
	b.add_child(col)
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vpc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.add_child(world)
	vpc.add_child(vp)
	col.add_child(vpc)
	var l := UIStyle.label(title + ("  ✓" if picked else ""), font, PICKED if picked else UIStyle.TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(l)
	return b


## Light and camera shared by the previews.
static func _stage(cam_pos: Vector3, look_at: Vector3, fov: float) -> Node3D:
	var root := Node3D.new()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.52, 0.6)
	env.environment.ambient_light_energy = 0.8
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.light_color = Color(1.0, 0.92, 0.8)
	sun.light_energy = 1.2
	root.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = fov
	root.add_child(cam)
	cam.position = cam_pos
	cam.look_at_from_position(cam_pos, look_at)
	cam.current = true
	return root


static func ghost_preview(body: String, look: Dictionary, colour: Color) -> Node3D:
	var root := _stage(Vector3(0, 0.95, 2.7), Vector3(0, 0.62, 0), 34.0)
	var l := look.duplicate()
	l.body = body
	var g := GhostAvatar.make(l, colour)
	g.name = "Ghost"
	root.add_child(g)
	var spin := Sway.new()
	spin.ghost = g
	spin.t = float(GhostLook.BODIES.find(body)) * 1.3
	root.add_child(spin)
	return root


static func ball_preview(i: int) -> Node3D:
	var r := 0.3
	var root := _stage(Vector3(0, 0.25, 1.15), Vector3(0, 0.02, 0), 40.0)
	var ball := MeshInstance3D.new()
	ball.name = "Ball"
	ball.mesh = BallLook.mesh(r)
	ball.material_override = BallLook.material(i)
	var extra := BallLook.extra(r, i)
	if extra:
		ball.add_child(extra)
	root.add_child(ball)
	var spin := Turn.new()
	spin.ball = ball
	root.add_child(spin)
	return root


## Rocks a preview ghost a little from side to side so the hem trails.
class Sway extends Node:
	var ghost: GhostAvatar
	var t := 0.0
	func _process(delta: float) -> void:
		t += delta
		if ghost and is_instance_valid(ghost):
			# The bodies face +z; set_target adds PI, so -PI faces the camera.
			ghost.set_target(Vector3(sin(t * 0.8) * 0.12, 0, 0), -PI + sin(t * 0.6) * 0.5, false)


## Turns a preview ball slowly.
class Turn extends Node:
	var ball: Node3D
	func _process(delta: float) -> void:
		if ball and is_instance_valid(ball):
			ball.rotate_y(delta * 0.6)
