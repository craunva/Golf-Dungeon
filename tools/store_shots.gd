extends SceneTree
## The Steam page's screenshots, taken again from whatever the game looks like
## now: each entry of tools/store_shots.json is one picture of a chapter as it
## is really played (a connected run: its own sky, fog, lights, scenery, HUD).
##   godot --path . -s res://tools/store_shots.gd -- --desktop --out=<path prefix>
##       [--only=name,name] [--size=1920x1080] [--spec=<other json>]
## Shots that share a chapter, seed and half are taken in one run. Needs a
## window (not --headless). The golfers beside you are stood there for the
## picture (real bodies, clubs, balls and rules, no second machine).
##
## An entry: chapter, seed, holes ("back" leaves the random nine out), hole
## (the number on the card), from ("tee" or "cup"), and in metres right, up
## and forward of that spot, seen along the tee: cam, look, ball, aim,
## friends [{name, body, at, face, ball}]. Also fov, hud (default true), putt
## {speed, and past (metres forward) or hits (enemy id) with wait: when to
## take the picture}, strike (seconds into the enemy phase), down [enemy ids
## knocked over], hearts, settle. A workshop entry: workshop (hole file), course,
## page, brush, orbit, zoom, zoom_at, pan, hand.

const DP := preload("res://scripts/desktop_player.gd")
const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")
const COLORS_FROM := 2   # ids of the golfers beside you

var out := "user://store_"
var cam: Camera3D
var game: Node
var extra: Array[Node] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var spec := "res://tools/store_shots.json"
	var only: PackedStringArray = []
	root.size = Vector2i(1920, 1080)
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		match a.get_slice("=", 0):
			"--out": out = v
			"--spec": spec = v
			"--only": only = v.split(",")
			"--size": root.size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
	DP.settings_path = "user://store_shots_settings.cfg"
	GhostLook.settings_path = DP.settings_path
	ChapterDef.progress_path = "user://store_shots_progress.cfg"
	CombatReferee.enemy_phase_time = 6.0
	Engine.max_fps = 60
	var shots: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(spec))
	var groups := {}
	for n: String in shots:
		var s: Dictionary = shots[n]
		if not only.is_empty() and not n in only:
			continue
		s.name = n
		if s.has("workshop"):
			await _workshop(s)
			continue
		var key := "%s|%d|%s" % [s.chapter, int(s.get("seed", 21)), s.get("holes", "all")]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(s)
	for key: String in groups:
		var list: Array = groups[key]
		list.sort_custom(func(a, b): return a.hole < b.hole)
		await _play(key.get_slice("|", 0), int(key.get_slice("|", 1)), key.get_slice("|", 2) == "back", list)
	for p in [DP.settings_path, ChapterDef.progress_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	quit(0)


## The desktop hole workshop with a hole on the bench, its chapter's land round
## it, and an object from the palette in hand.
func _workshop(s: Dictionary) -> void:
	WorkshopBase.AUTOSAVE = "user://store_shots_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://store_shots_autosave_path.txt"
	var edit := HoleEdit.new(HoleData.load_json(s.workshop))
	edit.path = s.workshop
	WorkshopBase.session = edit
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	await _wait(1.0)
	ws.refresh_slot()
	if s.get("course", false):
		ws.show_course(true)
	await _wait(3.0)
	ws._show_page(s.get("page", "Objects"))
	ws.set_brush(s.get("brush", "slime"))
	ws.desk_orbit(Vector2(s.orbit[0], s.orbit[1]))
	ws.desk_zoom(ws.desk_camera.unproject_position(ws.content.to_global(Vector3(s.zoom_at[0], 0, s.zoom_at[1]))), float(s.zoom))
	ws.desk_pan_by(Vector2(s.pan[0], s.pan[1]))
	await _wait(6.0)   # the palette's little pictures are drawn one by one
	ws._desk_mouse = ws.desk_camera.unproject_position(ws.content.to_global(Vector3(s.hand[0], 0, s.hand[1])))
	await _wait(0.6)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(out + s.name + ".png"))
	current_scene = null
	ws.queue_free()
	await process_frame


## One run, stopping at every hole that has pictures.
func _play(id: String, run_seed: int, back: bool, list: Array) -> void:
	var def := ChapterDef.load_file("res://chapters/%s.json" % id)
	var shift := 0
	if back:
		shift = def.random_holes
		def.random_holes = 0
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, run_seed, RunState.LENGTH, def)
	await d.start()
	game = await _game()
	CaptureKit.instance.set_clean(CaptureKit.Clean.CLEAN)
	if CaptureKit.instance._overlay:
		CaptureKit.instance._overlay.modulate = Color(1, 1, 1, 0)   # its own "Clean mode" note
	cam = Camera3D.new()
	cam.far = 4000
	game.add_child(cam)
	var at := 0
	for s: Dictionary in list:
		var i := int(s.hole) - 1 - shift
		while at < i:
			at += 1
			d.state.index = at
			await d._go_to(at)
			await _wait(0.2)
		await _take(s, i)
	RunDirector.stop(self)
	await process_frame


func _take(s: Dictionary, i: int) -> void:
	if game.player.is_walking():
		game.player.end_walk()
	var h: HoleData = game.chapter.hole(i)
	var f := h.tee_direction()
	var r := f.cross(Vector3.UP)
	var o: Vector3 = h.cup if s.get("from", "tee") == "cup" else h.tee
	var pt := func(v: Array) -> Vector3: return o + r * float(v[0]) + Vector3.UP * float(v[1]) + f * float(v[2])
	var cp: CombatPlay = game.combat
	var rules: CombatRules = cp.referee.rules
	print("%s: hole %d par %d, tee %s, cup %s; enemies %s" % [s.name, int(s.hole), h.par, h.tee, h.cup,
			rules.enemies.map(func(e): return [e.id, e.kind, _local(e.pos, o, r, f)])])
	rules.player(1).hearts = int(s.get("hearts", 3))
	for id in s.get("down", []):
		rules.knock(int(id))
	if s.has("ball"):
		game.ball.place(pt.call(s.ball))
		rules.player(1).pos = pt.call(s.ball)
	var aim: Vector3 = pt.call(s.aim) if s.has("aim") else h.cup
	var to := aim - (game.ball.global_position as Vector3)
	game.player.yaw = atan2(-to.x, -to.z)
	var n := 0
	for fr: Dictionary in s.get("friends", []):
		var id := COLORS_FROM + n
		n += 1
		var ball: Vector3 = pt.call(fr.get("ball", fr.at))
		cp.referee.add_player({"id": id, "name": fr.get("name", "Golfer"), "hearts": 3, "max_hearts": 3})
		var p := rules.player(id)
		p.pos = ball
		p.shot = false   # a late joiner sits a round out: these are here from the start
		var g := GhostAvatar.make({"body": fr.get("body", "shroud")}, cp._color(id))
		game.add_child(g)
		var at: Vector3 = pt.call(fr.at)
		var face: Vector3 = (pt.call(fr.face) if fr.has("face") else ball) - at
		g.set_target(at, atan2(-face.x, -face.z), true)
		extra.append(g)
		if fr.has("ball"):
			_club(ball, (pt.call(fr.face) if fr.has("face") else h.cup) - ball if not fr.has("aim") else pt.call(fr.aim) - ball)
	rules._mark()
	rules.version += 1
	cp.referee._update_timer()   # nobody is the last golfer: no countdown
	cp.referee._emit()
	game.player._alert_t = 0.0
	var hud := bool(s.get("hud", true))
	for l in game.find_children("*", "CanvasLayer", true, false):
		(l as CanvasLayer).visible = hud
	if s.has("cam"):
		cam.fov = float(s.get("fov", 60))
		cam.global_position = pt.call(s.cam)
		cam.look_at(pt.call(s.look))
		cam.make_current()
	else:
		game.player.camera.make_current()
	await _wait(float(s.get("settle", 1.6)))
	if s.has("putt"):
		var q: Dictionary = s.putt
		# Nothing is drawn while the ball rolls, so a slow machine catches the
		# moment too; then everything stops for the picture.
		root.disable_3d = true
		game.take_putt(to.normalized(), float(q.speed), 12.0)
		var seen := -1.0
		for k in 3000:
			await physics_frame
			if q.has("past") and ((game.ball.global_position as Vector3) - o).dot(f) > float(q.past):
				break
			if q.has("hits") and (cp.cutouts[int(q.hits)] as Cutout).knocked:
				seen = maxf(seen, 0.0) + 1.0 / Engine.physics_ticks_per_second
				if seen >= float(q.get("wait", 0.15)):
					break
		paused = true
		root.disable_3d = false
		for k in 3:
			await process_frame
		print("  caught at %s" % _local(game.ball.global_position, o, r, f))
	if s.has("strike"):
		for p in rules.players:
			if rules.can_shoot(p.id):
				cp.referee.shot_done(p.id, rules.round, p.pos, false)
		while rules.phase != CombatRules.PHASE_ENEMY:
			await process_frame
		await _wait(float(s.strike))
	_card_number(int(s.hole))
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(out + s.name + ".png"))
	paused = false
	for e in extra:
		e.queue_free()
	extra.clear()
	for k in n:
		cp.referee.remove_player(COLORS_FROM + k)


## A friend's club at address behind their ball.
func _club(ball: Vector3, dir: Vector3) -> void:
	dir.y = 0
	dir = dir.normalized()
	var c := PutterModel.build()
	game.add_child(c)
	var side := -dir.cross(Vector3.UP)
	var head := ball - dir * (GolfBall.RADIUS + PutterModel.HEAD_SIZE.y / 2 + 0.01) + Vector3.UP * (PutterModel.HEAD_SIZE.z / 2 + 0.002)
	var lie := deg_to_rad(PutterModel.LIE_DEG)
	var z := Vector3.UP * cos(lie) + side * sin(lie)
	var x := dir.cross(z).normalized()
	var b := Basis(x, z.cross(x), z)
	c.global_transform = Transform3D(b, head - b * PutterModel.head_position())
	extra.append(c)


## Without the random nine the run counts from 1: show the number a whole
## chapter shows.
func _card_number(hole: int) -> void:
	for c in game.find_children("*", "HoleCard", true, false):
		var info: Dictionary = game.hud_info()
		info.hole = str(hole)
		info.hole_sub = "of 18"
		(c as HoleCard).show_info(info)


func _local(p: Vector3, o: Vector3, r: Vector3, f: Vector3) -> String:
	var d := p - o
	return "%.1f,%.1f,%.1f" % [d.dot(r), d.y, d.dot(f)]


func _game() -> Node:
	while true:
		await process_frame
		var g := current_scene
		if g and g.get("combat") != null and g.combat.rules != null and g.combat.rules.phase == CombatRules.PHASE_PLAYER:
			return g
	return null


func _wait(seconds: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < seconds * 1000.0:
		await process_frame
