extends SceneTree
## Clips for the trailer, played by script so they can be taken again whenever
## the game changes: each clip is a hole of a chapter as it is really played
## (a connected run: its own sky, lights, scenery, HUD, sounds), a camera move
## and the putts in it. One clip a run; `tools/trailer_clips.ps1` records them
## all with Godot's Movie Maker (60 fps, sound) and makes the MP4s.
##
##   godot --path . --fixed-fps 60 --resolution 1920x1080 [--write-movie <dir>/<clip>.png]
##       -s res://tools/trailer_clips.gd -- --desktop --clip=<name>
##       [--mark=<json>]      where the clip starts and ends, in movie frames
##       [--sheet=<png>]      no movie: a contact sheet, a small frame every --every=30 frames
##       [--frames=<prefix>]  no movie: full frames at --at=1.5,3 (seconds into the clip)
##       [--sweep=deg:n,speed:n]  try a fan of putts round the clip's own and list what each does
##       [--map=<png>]        no clip: the hole from above with a grid of its places, to plan with
##       [--hud=0]            without the score card
##       [--list]
##
## The golfers beside you are stood there by the tool (real bodies, clubs,
## rules and ghost balls; their balls roll by the felt's own numbers on a
## straight line, no second machine). Your own ball is the real thing.
##
## A new clip: an entry in CLIPS and a `_clip_<name>()` that stages it, calls
## `_roll()` and plays it out. Places are metres right, up and forward of the
## hole's tee (or cup, `"from": "cup"`), seen along the tee, as in store_shots.

const DP := preload("res://scripts/desktop_player.gd")
const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")
const FPS := 60.0
const COLORS_FROM := 2   # ids of the golfers beside you

## chapter, seed, back (leave the random nine out), hole (the number on the
## card), from; putt {ball, aim, speed}: the clip's main putt (what --sweep
## tries round).
const CLIPS := {
	"hero": {"chapter": "chapter_1", "hole": 1,
		"putt": {"ball": [0.45, 0, 3.8], "aim": [-1.9, 0, 8.1], "turn": -1.5, "speed": 7.5}},
	"leap": {"chapter": "chapter_1", "back": true, "hole": 16,
		"putt": {"aim": [0, 0, 10], "turn": 1.0, "speed": 7.45}},
	"bridge": {"chapter": "chapter_1", "back": true, "hole": 12,
		"putt": {"turn": 0.25, "speed": 8.0}},
	"revive": {"chapter": "chapter_1", "hole": 8,
		"putt": {"aim": [1.2, 0, 11.8], "speed": 4.6}},
	"door": {"chapter": "chapter_1", "hole": 10, "span": [-1.5, 28.5], "seconds": 12.0},
	"drowned": {"chapter": "bonus_drowned_hall", "back": true, "hole": 14,
		"putt": {"speed": 6.0}},
	"king": {"chapter": "chapter_1", "back": true, "hole": 18,
		"putt": {"aim": [-3.0, 0, 2.9], "speed": 3.6}},
	"king_putt": {"chapter": "chapter_1", "back": true, "hole": 18},
	"lipout": {"chapter": "chapter_1", "back": true, "hole": 16,
		"putt": {"ball": [1.5, -1.0, 9.4], "turn": 2.0, "speed": 3.2}},
	"longships": {"chapter": "chapter_2", "back": true, "hole": 10,
		"putt": {"aim": [0, 0, 10], "turn": 30.25, "speed": 11.0}},
	"workshop": {"workshop": true},
	"strike": {"chapter": "chapter_1", "hole": 6,
		"putt": {"aim": [-3.95, 0, 8.1], "speed": 5.4}},
}

var clip := ""
var info := {}
var sheet := ""
var every := 30
var frames_out := ""
var at: Array = []
var mark := ""
var sweep := ""
var map := ""
var hud := true

var count := 0            # process frames since the tool began: the movie's frame number
var rolling := false
var start := 0
var length := 0.0
var t := 0.0              # seconds into the clip
var game: Node
var cam: Camera3D
var hole: HoleData
var o := Vector3.ZERO     # the spot places are measured from
var f := Vector3.FORWARD  # along the tee
var r := Vector3.RIGHT
var keys: Array = []      # the camera's move: [{t, pos, look, fov}]
var track := 0.0          # how much the camera's look follows the ball (0..1)
var _look := Vector3.ZERO
var _ball0 := Vector3.ZERO
var _ball_s := Vector3.ZERO
var player_view := false
var friends := {}         # id -> {ghost, club, ball_at, dir, path, t0, back}
var _tiles: Array[Image] = []
var _events: Array = []   # what happened, for the log: [t, text]
var _cards: Array = []
var _labels: Array = []
var _shift := 0           # holes left out before the run's first
var _at_hole := 0
var holes := ""           # --holes=a-b with --map: a map of each
var chapter_arg := ""     # --chapter=, --seed=, --back with --map: any chapter, no clip needed
var seed_arg := -1
var solve := false        # --solve: where a ball must come from to bounce off an enemy into the cup


func _initialize() -> void:
	process_frame.connect(_on_frame)
	_run.call_deferred()


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		match a.get_slice("=", 0):
			"--clip": clip = v
			"--sheet": sheet = v
			"--every": every = int(v)
			"--frames": frames_out = v
			"--at": at = Array(v.split_floats(","))
			"--mark": mark = v
			"--sweep": sweep = v
			"--map": map = v
			"--holes": holes = v
			"--chapter": chapter_arg = v
			"--seed": seed_arg = int(v)
			"--hud": hud = v != "0"
			"--solve": solve = true
			"--list":
				print("Clips: ", ", ".join(CLIPS.keys()))
				quit(0)
				return
	if chapter_arg != "" and (map != "" or solve):
		info = {"chapter": chapter_arg, "back": "--back" in OS.get_cmdline_user_args(), "hole": int(holes.get_slice("-", 0))}
		if seed_arg >= 0:
			info.seed = seed_arg
	elif not CLIPS.has(clip):
		print("No clip '%s'. Clips: %s" % [clip, ", ".join(CLIPS.keys())])
		quit(1)
		return
	else:
		info = CLIPS[clip].duplicate(true)
	DP.settings_path = "user://trailer_clips_settings.cfg"
	GhostLook.settings_path = DP.settings_path
	ChapterDef.progress_path = "user://trailer_clips_progress.cfg"
	if info.get("workshop", false):
		await _clip_workshop()
		if rolling:
			await _until(length)
		await _finish()
		return
	root.disable_3d = true   # nothing to see until the clip is staged
	if (map != "" or solve) and holes != "":
		for n in range(int(holes.get_slice("-", 0)), int(holes.get_slice("-", 1 if "-" in holes else 0)) + 1):
			info.hole = n
			await _travel(n)
			if solve:
				_solve()
			else:
				await _map(map + "%02d.png" % n)
		await _finish()
		return
	await _travel()
	if solve:
		_solve()
		await _finish()
		return
	if map != "":
		await _map(map)
		await _finish()
		return
	if sweep != "":
		await _sweep()
		await _finish()
		return
	await call("_clip_" + clip)
	if rolling:
		await _until(length)
	await _finish()


## Start the chapter and go to the clip's hole, as a run does. Called again
## with a later hole it walks on from where it is.
func _travel(to_hole := -1) -> void:
	if to_hole < 0:
		to_hole = int(info.hole)
	var d := RunDirector.current(self)
	if d == null:
		var def := ChapterDef.load_file("res://chapters/%s.json" % info.chapter)
		if info.get("back", false):
			_shift = def.random_holes
			def.random_holes = 0
		d = RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, int(info.get("seed", 21)), RunState.LENGTH, def)
		await d.start()
		game = await _game()
	var i := to_hole - 1 - _shift
	while _at_hole < i:
		_at_hole += 1
		d.state.index = _at_hole
		await d._go_to(_at_hole)
		await _frames(12)
	game = await _game()
	if game.player.is_walking():
		game.player.end_walk()
	game.player.capture_walk_mouse = false
	game.player.slowmo_allowed = false   # the near-miss slow motion would stretch the clip's clock
	CaptureKit.instance.set_clean(CaptureKit.Clean.CLEAN)
	if CaptureKit.instance._overlay:
		CaptureKit.instance._overlay.modulate = Color(1, 1, 1, 0)   # its own "Clean mode" note
	GameSound.ensure_buses()
	var music := AudioServer.get_bus_index("Music")
	if music >= 0:
		AudioServer.set_bus_mute(music, true)   # the tune is laid over the whole cut afterwards
	if cam == null:
		cam = Camera3D.new()
		cam.far = 4000
		game.add_child(cam)
		var late := Late.new()
		late.fn = _late
		late.process_priority = 1000
		game.add_child(late)
	hole = game.chapter.hole(i)
	f = hole.tee_direction()
	r = f.cross(Vector3.UP)
	o = hole.cup if info.get("from", "tee") == "cup" else hole.tee
	var rules: CombatRules = game.combat.referee.rules
	print("%s: hole %d par %d clear %s, tee %s, cup %s (%s from the tee); enemies %s" % [clip, to_hole, hole.par, hole.clear,
			hole.tee, hole.cup, _local(hole.cup), rules.enemies.map(func(e): return [e.id, e.kind, _local(e.pos), int(e.get("r", 0))])])
	_card_number()
	for l in game.find_children("*", "CanvasLayer", true, false):
		(l as CanvasLayer).visible = hud


## Runs after everything else in a frame has moved.
class Late extends Node:
	var fn: Callable
	func _process(_delta: float) -> void:
		fn.call()


func _late() -> void:
	if game == null:
		return
	_card_number()
	if rolling:
		_step_camera()


# ---------------------------------------------------------------- the clock

func _on_frame() -> void:
	count += 1
	if not rolling:
		return
	t = float(count - start) / FPS
	_step_friends()
	if sheet != "" and (count - start) % every == 0:
		_grab(true)
	for want in at:
		if absf(float(want) - t) < 0.5 / FPS:
			_grab(false, "%s%s_%05.2f.png" % [frames_out, clip, t])


## The clip begins now and lasts `seconds`.
func _roll(seconds: float) -> void:
	root.disable_3d = false
	if game != null:
		_card_number()
		_step_camera()
		await _frames(150)   # the sky and the stage's light settle after the walk here
	# A few frames first, so the first one of the clip has everything drawn
	# (shaders, shadows, the camera's first place).
	rolling = true
	start = count + 60
	length = seconds
	t = -60.0 / FPS
	if game != null:
		_step_camera()
	await _until(0.0)


func _until(seconds: float) -> void:
	while t < seconds - 0.5 / FPS:
		await process_frame


func _frames(n: int) -> void:
	for k in n:
		await process_frame


func _finish() -> void:
	rolling = false
	var m := {"clip": clip, "start": start, "end": count, "fps": FPS, "seconds": float(count - start) / FPS, "events": _events}
	print("CLIP ", JSON.stringify(m))
	if mark != "":
		var file := FileAccess.open(mark, FileAccess.WRITE)
		file.store_string(JSON.stringify(m, "\t"))
		file.close()
	if sheet != "" and not _tiles.is_empty():
		await RenderingServer.frame_post_draw
		var cols := mini(6, _tiles.size())
		var rows := ceili(_tiles.size() / float(cols))
		var w := _tiles[0].get_width()
		var h := _tiles[0].get_height()
		var img := Image.create(cols * w, rows * h, false, Image.FORMAT_RGB8)
		for k in _tiles.size():
			img.blit_rect(_tiles[k], Rect2i(0, 0, w, h), Vector2i((k % cols) * w, (k / cols) * h))
		img.save_png(sheet)
		print("Sheet: %s (%d frames, one every %.2f s)" % [sheet, _tiles.size(), every / FPS])
	for p in [DP.settings_path, ChapterDef.progress_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	if RunDirector.current(self) != null:
		RunDirector.stop(self)
	await process_frame
	quit(0)


func _grab(small: bool, path := "") -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if small:
		img.convert(Image.FORMAT_RGB8)
		img.resize(480, 270, Image.INTERPOLATE_LANCZOS)
		_tiles.append(img)
	else:
		img.save_png(path)
		print("Frame: ", path)


func _note(text: String) -> void:
	_events.append([snappedf(t, 0.01), text])
	print("  %.2f s: %s" % [t, text])


# ---------------------------------------------------------------- places and camera

func P(v: Array) -> Vector3:
	return o + r * float(v[0]) + Vector3.UP * float(v[1]) + f * float(v[2])


## `v` set down on the floor there (v's height says near which floor).
func F(v: Array) -> Vector3:
	var p := P(v)
	var y := CombatPlay.floor_at(game.get_world_3d().direct_space_state, p.x, p.z, p.y)
	if is_nan(y):
		print("  no floor at %s" % [v])
		return p
	return Vector3(p.x, y, p.z)


## The clip's own putt (`putt` in CLIPS): [direction, speed], from where the
## ball lies.
func _putt_of() -> Array:
	var q: Dictionary = info.get("putt", {})
	var aim: Vector3 = P(q.aim) if q.has("aim") else hole.cup
	var dir: Vector3 = aim - (game.ball.global_position as Vector3)
	dir.y = 0
	return [dir.normalized().rotated(Vector3.UP, deg_to_rad(float(q.get("turn", 0.0)))), float(q.get("speed", 3.0))]


## The putt that rolls `dist` metres on level felt.
static func speed_for(dist: float) -> float:
	var lo := 0.2
	var hi := 12.0
	for k in 30:
		var mid := (lo + hi) / 2
		var path := roll_path(Vector3.ZERO, Vector3.FORWARD, mid)
		if (path[-1][1] as Vector3).length() < dist:
			lo = mid
		else:
			hi = mid
	return (lo + hi) / 2


func _local(p: Vector3) -> String:
	var d := p - o
	return "%.1f,%.1f,%.1f" % [d.dot(r), d.y, d.dot(f)]


## The camera's move: [[seconds, [place], [looks at], fov, ride], ...]. It
## passes through every key and is already moving at the first and still
## moving at the last, so a cut can fall anywhere. `ride` (0..1, default 0)
## carries the camera along with the ball: at 1 the places are measured from
## wherever the ball is now, as if it still lay where the clip began.
## `follow` (0..1) turns the look toward the ball.
func _camera(list: Array, follow := 0.0) -> void:
	keys.clear()
	for k: Array in list:
		keys.append({"t": float(k[0]), "pos": P(k[1]), "look": P(k[2]), "fov": float(k[3]) if k.size() > 3 else 60.0,
				"ride": Vector3(float(k[4]) if k.size() > 4 else 0.0, 0, 0)})
	track = follow
	player_view = false
	_look = keys[0].look
	_ball0 = game.ball.global_position
	_ball_s = _ball0
	cam.make_current()
	_step_camera()


## The game's own camera: what the player sees.
func _player_camera(pitch_deg := -15.0) -> void:
	keys.clear()
	player_view = true
	game.player.pitch = deg_to_rad(pitch_deg)   # the mouse's up and down
	game.player.camera.make_current()


func _step_camera() -> void:
	if player_view or keys.is_empty():
		return
	var n := keys.size()
	var i := 0
	while i < n - 2 and t > keys[i + 1].t:
		i += 1
	var a: Dictionary = keys[i]
	var b: Dictionary = keys[mini(i + 1, n - 1)]
	var span: float = maxf(b.t - a.t, 1e-3)
	var u: float = (t - a.t) / span   # runs on past the ends at the same pace
	var pos := _spline("pos", i, u)
	var look := _spline("look", i, u)
	cam.fov = lerpf(a.fov, b.fov, clampf(u, 0.0, 1.0))
	var ball: Vector3 = game.ball.global_position
	if ball.distance_to(_ball_s) > 3.0:
		_ball_s = ball   # set down somewhere else (a fall, a pipe)
	_ball_s = _ball_s.lerp(ball, 1.0 - exp(-8.0 / FPS))
	var ride := clampf(_spline("ride", i, clampf(u, 0.0, 1.0)).x, 0.0, 1.0)
	pos += (_ball_s - _ball0) * ride
	look += (_ball_s - _ball0) * ride
	if track > 0.0:
		_look = _look.lerp(look.lerp(ball, track), 1.0 - exp(-6.0 / FPS)) if t > 0.0 else look.lerp(ball, track)
		look = _look
	cam.global_position = pos
	if pos.distance_to(look) > 0.01:
		cam.look_at(look)


## Cubic through keys i and i+1 with the slopes of their neighbours (straight
## on past the first and last key).
func _spline(what: String, i: int, u: float) -> Vector3:
	var n := keys.size()
	if n == 1:
		return keys[0][what]
	var j := mini(i + 1, n - 1)
	var p0: Vector3 = keys[i][what]
	var p1: Vector3 = keys[j][what]
	var dt: float = maxf(keys[j].t - keys[i].t, 1e-3)
	var m0: Vector3 = (p1 - p0) / dt
	var m1: Vector3 = m0
	if i > 0:
		m0 = (p1 - keys[i - 1][what]) / maxf(keys[j].t - keys[i - 1].t, 1e-3)
	if j < n - 1:
		m1 = (keys[j + 1][what] - p0) / maxf(keys[j + 1].t - keys[i].t, 1e-3)
	if u < 0.0 or u > 1.0:
		return (p0 + m0 * dt * u) if u < 0.0 else (p1 + m1 * dt * (u - 1.0))
	var u2 := u * u
	var u3 := u2 * u
	return p0 * (2 * u3 - 3 * u2 + 1) + m0 * dt * (u3 - 2 * u2 + u) + p1 * (-2 * u3 + 3 * u2) + m1 * dt * (u3 - u2)


# ---------------------------------------------------------------- you

## Your ball at `v`, aimed at `aim` (default the cup).
func _set_ball(v: Array, aim: Variant = null) -> void:
	var p := F(v)
	game.ball.place(p)
	game.combat.referee.rules.player(1).pos = p
	_aim(P(aim) if aim is Array else hole.cup)
	await _frames(4)   # the player's own place follows the ball


func _aim(at_point: Vector3) -> Vector3:
	var to: Vector3 = at_point - (game.ball.global_position as Vector3)
	to.y = 0
	game.player.yaw = atan2(-to.x, -to.z)
	return to.normalized()


## Your ghost stands at the ball for the cinema camera (in play it hides from
## your own follow camera once you have putted).
func _show_me() -> void:
	var g: GhostAvatar = game.own_ghost
	var pose: Dictionary = game.player.avatar_pose()
	g.follow = null
	g.min_camera_distance = 0.0
	g.set_target(pose.pos, pose.yaw, true)
	g.shown = true


## The desktop club draws back and comes through the ball; the ball leaves at
## `speed` along `dir` (the same call as any putt in the game).
func _swing(dir: Vector3, speed: float, back := 0.24) -> void:
	var p: Node = game.player
	p.yaw = atan2(-dir.x, -dir.z)
	p.swing_active = true
	p._swing_hit = true    # the head follows us; the putt is ours to make
	p._max_back = back
	p._head_history.clear()
	var n := 30
	for k in n:
		p._swing_target = back * smoothstep(0.0, 1.0, float(k + 1) / n)
		await process_frame
	await _frames(7)
	n = clampi(roundi(13.0 - speed), 4, 10)
	for k in n:
		var u := float(k + 1) / n
		p._swing_target = back * (1.0 - u * u)
		await process_frame
	if not game.take_putt(dir, speed, BallPhysics.MAX_VR_PUTT_SPEED):
		_note("PUTT REFUSED")
	_note("putt %.2f m/s" % speed)
	n = 9
	for k in n:
		p._swing_target = -DP.FOLLOW_THROUGH * sin(float(k + 1) / n * PI / 2)
		await process_frame
	await _frames(24)
	p.end_swing()
	p._swing_hit = false


# ---------------------------------------------------------------- the others

## A golfer beside you: {name, body, hat, cloth, club, at, ball, aim}. Returns
## their id.
func _friend(d: Dictionary) -> int:
	var cp: CombatPlay = game.combat
	var id := COLORS_FROM + friends.size()
	var ball := F(d.ball)
	cp.referee.add_player({"id": id, "name": d.get("name", "Golfer"), "hearts": 3, "max_hearts": 3})
	var pl := cp.referee.rules.player(id)
	pl.pos = ball
	pl.shot = false   # a late joiner sits a round out: these are here from the start
	var dir: Vector3 = (P(d.aim) if d.has("aim") else hole.cup) - ball
	dir.y = 0
	dir = dir.normalized()
	var side := -dir.cross(Vector3.UP)
	var g := GhostAvatar.make({"body": d.get("body", "shroud"), "hat": d.get("hat", "none"), "cloth": d.get("cloth", "plain")}, GhostBall.COLORS[(id - 1) % GhostBall.COLORS.size()])
	game.add_child(g)
	var stand: Vector3 = F(d.at) if d.has("at") else ball + side * DP.GHOST_STANCE
	var face := ball - stand
	g.set_target(stand, atan2(-face.x, -face.z), true)
	var c := PutterModel.build(d.get("club", "steel"))
	game.add_child(c)
	friends[id] = {"ghost": g, "club": c, "ball": ball, "dir": dir, "back": 0.0, "path": [], "t0": 0.0, "sent": 0}
	_place_club(id)
	return id


## After the last `_friend`: the round as the referee now has it.
func _friends_ready() -> void:
	var cp: CombatPlay = game.combat
	cp.referee.rules._mark()
	cp.referee.rules.version += 1
	cp.referee._update_timer()
	cp.referee._emit()
	game.player._alert_t = 0.0
	_card_number()


func _place_club(id: int) -> void:
	var fr: Dictionary = friends[id]
	var dir: Vector3 = fr.dir
	var side := -dir.cross(Vector3.UP)
	var ball: Vector3 = fr.ball
	var head := ball - dir * (GolfBall.RADIUS + PutterModel.HEAD_SIZE.y / 2 + 0.01 + float(fr.back)) + Vector3.UP * (PutterModel.HEAD_SIZE.z / 2 + 0.002)
	var lie := deg_to_rad(PutterModel.LIE_DEG)
	var z := Vector3.UP * cos(lie) + side * sin(lie)
	var x := dir.cross(z).normalized()
	var b := Basis(x, z.cross(x), z)
	(fr.club as Node3D).global_transform = Transform3D(b, head - b * PutterModel.head_position())


## A friend putts: their club swings, their ghost ball rolls out along the
## felt's own slowing-down and the referee hears where it stopped.
func _friend_putt(id: int, speed: float, back := 0.2) -> void:
	var fr: Dictionary = friends[id]
	var cp: CombatPlay = game.combat
	var n := 26
	for k in n:
		fr.back = back * smoothstep(0.0, 1.0, float(k + 1) / n)
		_place_club(id)
		await process_frame
	await _frames(6)
	n = clampi(roundi(12.0 - speed), 4, 9)
	for k in n:
		var u := float(k + 1) / n
		fr.back = back * (1.0 - u * u)
		_place_club(id)
		await process_frame
	fr.path = roll_path(fr.ball + Vector3.UP * GolfBall.RADIUS, fr.dir, speed)
	fr.t0 = t
	fr.sent = 0
	fr.round = cp.referee.rules.round
	cp._on_shot_started(id, fr.round, speed)
	n = 8
	for k in n:
		fr.back = -0.2 * sin(float(k + 1) / n * PI / 2)
		_place_club(id)
		await process_frame
	await _frames(20)
	(fr.club as Node3D).visible = false


## Where a ball putted at `speed` is, 30 times a second, until it stops:
## [[seconds, place]]. Level felt, nothing in the way.
static func roll_path(from: Vector3, dir: Vector3, speed: float) -> Array:
	var out: Array = [[0.0, from]]
	var v := speed
	var s := 0.0
	var time := 0.0
	var h := 1.0 / 90.0
	var k := 0
	while v > 0.0:
		var decel := BallPhysics.felt_decel(v)
		if v < BallPhysics.SLOW_SPEED:
			decel = maxf(decel, BallPhysics.SLOW_DECEL)
		v -= decel * h
		s += maxf(v, 0.0) * h
		time += h
		k += 1
		if k % 3 == 0 or v <= 0.0:
			out.append([time, from + dir * s])
	return out


func _step_friends() -> void:
	var cp: CombatPlay = game.combat if game else null
	if cp == null:
		return
	for id: int in friends:
		var fr: Dictionary = friends[id]
		var path: Array = fr.path
		if path.is_empty():
			continue
		var since: float = t - fr.t0
		while fr.sent < path.size() and path[fr.sent][0] <= since:
			cp._on_sample(id, path[fr.sent][0], path[fr.sent][1], Quaternion.IDENTITY)
			fr.sent += 1
		if fr.sent >= path.size():
			var rest: Vector3 = path[-1][1] - Vector3.UP * GolfBall.RADIUS
			fr.ball = rest
			fr.path = []
			cp.referee.shot_done(id, fr.round, rest, false)
			_note("%s's ball stops at %s" % [cp.referee.rules.player(id).name, _local(rest)])


# ---------------------------------------------------------------- helpers

## Without the random nine the run counts from 1: show the number a whole
## chapter shows.
func _card_number() -> void:
	if game == null or not info.get("back", false):
		return
	if _cards.is_empty():
		_cards = game.find_children("*", "HoleCard", true, false)
	for c in _cards:
		var d: Dictionary = game.hud_info()
		d.hole = str(int(info.hole))
		d.hole_sub = "of 18"
		(c as HoleCard).show_info(d)


# ---------------------------------------------------------------- planning

## The hole from straight above, tee at the bottom, with its places written
## on it every 2 m (right, forward).
func _map(path: String) -> void:
	root.disable_3d = false
	for old in _labels:
		old.queue_free()
	_labels.clear()
	for l in game.find_children("*", "CanvasLayer", true, false):
		(l as CanvasLayer).visible = false
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var top := -INF
	for tile in hole.tiles:
		var c := HoleData.cell_center(int(tile.x), int(tile.y), int(tile.z)) - o
		var q := Vector2(c.dot(r), c.dot(f))
		lo = lo.min(q - Vector2(1.5, 1.5))
		hi = hi.max(q + Vector2(1.5, 1.5))
		top = maxf(top, c.y)
	for p: Vector3 in [hole.tee, hole.cup]:
		var q := Vector2((p - o).dot(r), (p - o).dot(f))
		lo = lo.min(q - Vector2(3, 3))
		hi = hi.max(q + Vector2(3, 3))
		top = maxf(top, p.y - o.y)
	var mid := (lo + hi) / 2
	var span := hi - lo
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(span.y, span.x * 9.0 / 16.0) + 1.0
	cam.global_position = P([mid.x, top + 30.0, mid.y])
	cam.look_at(P([mid.x, 0, mid.y]), f)
	cam.near = 30.0 - 1.7   # cut the roof off a barrow
	cam.make_current()
	var basis := Basis(r, f, Vector3.UP)
	for x in range(int(floor(lo.x / 2.0)) * 2, int(hi.x) + 1, 2):
		for z in range(int(floor(lo.y / 2.0)) * 2, int(hi.y) + 1, 2):
			var l := Label3D.new()
			l.text = "%d,%d" % [x, z]
			l.pixel_size = cam.size / 1080.0
			l.font_size = 15
			l.outline_size = 5
			l.no_depth_test = true
			l.modulate = Color(1, 1, 0.4)
			game.add_child(l)
			_labels.append(l)
			l.global_transform = Transform3D(basis, P([x, top + 5.0, z]))
	await _frames(30)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("Map: %s (%.0f m across)" % [path, cam.size * 16.0 / 9.0])


## Tries putts round the clip's own (`putt` in CLIPS): `--sweep=deg:n,speed:m`
## turns the aim up to `deg` degrees either way in n steps each side and the
## speed up to `speed` m/s either way in m steps each side. Real ball, real
## hole; enemies it touches are listed and stay standing.
func _sweep() -> void:
	var q: Dictionary = info.get("putt", {})
	var from: Vector3 = F(q.ball) if q.has("ball") else hole.tee
	var aim: Vector3 = P(q.aim) if q.has("aim") else hole.cup
	var dir := aim - from
	dir.y = 0
	dir = dir.normalized().rotated(Vector3.UP, deg_to_rad(float(q.get("turn", 0.0))))
	var a := sweep.get_slice(",", 0)
	var b := sweep.get_slice(",", 1)
	var deg := float(a.get_slice(":", 0))
	var n := int(a.get_slice(":", 1))
	var dv := float(b.get_slice(":", 0))
	var m := int(b.get_slice(":", 1))
	var ball: GolfBall = game.ball
	var seen := {"hits": [], "bounces": 0, "fell": false, "lip": false}
	ball.body_entered.connect(func(body: Node):
		if body is Cutout and not (body as Cutout).enemy_id in seen.hits:
			seen.hits.append((body as Cutout).enemy_id))
	ball.bounced.connect(func(_s: float): seen.bounces += 1)
	ball.fell_out.connect(func(): seen.fell = true)
	ball.lipped_out.connect(func(): seen.lip = true)
	AudioServer.set_bus_mute(0, true)
	var old := HoleBot.speed_up(12)
	print("Sweep from %s toward %s, base speed %.2f" % [_local(from), _local(aim), float(q.get("speed", 3.0))])
	for i in range(-n, n + 1):
		var turn := deg * i / maxf(n, 1)
		for j in range(-m, m + 1):
			var speed := float(q.get("speed", 3.0)) + dv * j / maxf(m, 1)
			game.is_holed = false
			ball.place(from)
			for k in 12:
				await physics_frame
			seen.hits = []
			seen.bounces = 0
			seen.fell = false
			seen.lip = false
			ball.putt(dir.rotated(Vector3.UP, deg_to_rad(turn)), speed, BallPhysics.MAX_VR_PUTT_SPEED)
			var ticks := 0
			var near := INF
			var high := 0.0
			while ticks < 90 * 30:
				await physics_frame
				ticks += 1
				var bp := ball.global_position
				near = minf(near, Vector2(bp.x - hole.cup.x, bp.z - hole.cup.z).length())
				high = maxf(high, bp.y - from.y)
				if game.is_holed or seen.fell or (ticks > 20 and ball.at_rest):
					break
			var what := "HOLED" if game.is_holed else ("fell" if seen.fell else "rest %s, %.2f m from the cup" % [_local(ball.global_position), Vector2(ball.global_position.x - hole.cup.x, ball.global_position.z - hole.cup.z).length()])
			print("  %+6.2f deg %5.2f m/s: %s; %.1f s, bounces %d, hits %s%s, nearest %.2f" % [turn, speed, what, ticks / 90.0,
					seen.bounces, seen.hits, ", LIP" if seen.lip else "", near])
			if seen.fell:
				for k in 30:
					await physics_frame
	HoleBot.restore(old)


## Planning: for every enemy board, the line a ball must arrive along to
## bounce off it into the cup, and the bank off a wall before that. Mirror
## bounces only: the sweep finds the real putt near each.
func _solve() -> void:
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var boards: Array = []
	var stack: Array = [game]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Cutout and (n as Cutout).collision_layer != 0:
			boards.append(n)
		stack.append_array(n.get_children())
	var up := Vector3.UP * GolfBall.RADIUS
	for c: Cutout in boards:
		var face := c.facing()
		var w := Cutout.body_width(c.kind)
		print("  enemy %d %s at %s, faces %.0f deg, board %.2f wide" % [c.enemy_id, c.kind, _local(c.global_position),
				rad_to_deg(atan2(face.dot(r), face.dot(f))), w])
		for side: float in [1.0, -1.0]:
			var n: Vector3 = face * side
			for k: float in [-0.6, 0.0, 0.6]:
				var across := n.cross(Vector3.UP)
				var h: Vector3 = c.global_position + across * (w / 2 * k) + n * (GolfBall.RADIUS + 0.03)
				h.y = CombatPlay.floor_at(space, h.x, h.z, c.global_position.y + 0.3) + GolfBall.RADIUS
				var cup := Vector3(hole.cup.x, h.y, hole.cup.z)
				var out := (cup - h).normalized()
				if out.dot(n) < 0.2:
					continue   # the cup is behind this face, or the bounce too glancing
				var q := PhysicsRayQueryParameters3D.create(h, cup, 1)
				if not space.intersect_ray(q).is_empty():
					continue   # something stands between board and cup
				var din := out - 2 * out.dot(n) * n   # the way the ball must be travelling
				var legs := "    %s face, %+.2f across: out %.1f m to the cup" % ["front" if side > 0 else "back", w / 2 * k, h.distance_to(cup)]
				var from := h
				var d: Vector3 = din
				for leg in 2:
					var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from - d * 0.01, from - d * 30.0, 1))
					if hit.is_empty():
						legs += "; open behind"
						break
					var wall: Vector3 = hit.position
					legs += "; %s %.1f m clear back to %s (heading %.1f deg)" % ["arrives" if leg == 0 else "banked, before that",
							from.distance_to(wall), _local(wall - up), rad_to_deg(atan2(d.dot(r), d.dot(f)))]
					var wn: Vector3 = hit.normal
					wn.y = 0
					if wn.length() < 0.5:
						break
					wn = wn.normalized()
					from = wall + wn * GolfBall.RADIUS
					d = d - 2 * d.dot(wn) * wn
				print(legs)


func _game() -> Node:
	while true:
		await process_frame
		var g := current_scene
		if g and g.get("combat") != null and g.combat.rules != null and g.combat.rules.phase == CombatRules.PHASE_PLAYER:
			return g
	return null


# ---------------------------------------------------------------- the clips

## The Valkyrie leap: the ball flies the gap and lands on the far green.
func _clip_leap() -> void:
	var q := _putt_of()
	_aim(hole.cup)
	_show_me()
	_camera([[0.0, [-3.4, 1.5, 1.6], [0.2, 0.3, 4.6], 58], [2.6, [-4.6, 1.0, 5.6], [0.1, 0.4, 7.0], 58],
			[6.0, [-4.4, 0.6, 9.5], [0.1, -0.8, 11.6], 55], [11.0, [-3.6, 0.2, 11.5], [0.2, -1.0, 12.1], 52]], 0.5)
	await _roll(11.0)
	await _until(0.5)
	await _swing(q[0], q[1])


## The beck bridge: one long putt over the humpback bridge and into the cup.
func _clip_bridge() -> void:
	var q := _putt_of()
	_aim(hole.cup)
	_show_me()
	_camera([[0.0, [-2.3, 1.1, -2.6], [0.0, 0.3, 3.0], 58], [1.3, [-2.0, 1.1, -2.4], [0.0, 0.2, 3.0], 58],
			[2.6, [-1.3, 1.6, -3.2], [0.0, 0.1, 2.5], 60, 1], [7.5, [-1.9, 1.4, -2.4], [0.0, 0.0, 1.0], 56, 1],
			[10.0, [-1.7, 0.9, -1.4], [0.0, 0.0, 0.0], 50, 1], [11.5, [-1.6, 0.8, -1.2], [0.0, 0.0, 0.0], 48, 1]])
	await _roll(11.5)
	await _until(0.6)
	await _swing(q[0], q[1])


## Three golfers putt among the slimes; your ball stops inside a marked ring,
## the slime strikes and a heart goes.
func _clip_strike() -> void:
	var q := _putt_of()
	_show_me()
	var ann := _friend({"name": "Ann", "body": "drifter", "hat": "horned", "ball": [-1.2, 0, 0.5], "aim": [-2.0, 0, 9.4]})
	var bob := _friend({"name": "Bob", "body": "little_one", "cloth": "argyle", "club": "hammer", "ball": [-1.9, 0, 1.6], "aim": [-3.5, 0, 11.0]})
	_friends_ready()
	_camera([[0.0, [1.9, 1.5, -2.4], [-2.0, 0.3, 5.0], 55], [3.2, [0.9, 1.5, -0.6], [-2.6, 0.2, 6.0], 55],
			[5.2, [-1.7, 1.3, 3.2], [-3.7, 0.2, 8.0], 52], [7.2, [-2.6, 0.8, 6.0], [-4.2, 0.25, 8.1], 46],
			[11.5, [-2.8, 0.7, 6.3], [-4.2, 0.25, 8.1], 44]])
	await _roll(11.5)
	await _until(0.4)
	_friend_putt(ann, speed_for((friends[ann].ball as Vector3).distance_to(F([-2.0, 0, 9.4]))))
	await _until(1.1)
	_friend_putt(bob, speed_for((friends[bob].ball as Vector3).distance_to(F([-3.5, 0, 11.0]))))
	await _until(1.9)
	await _swing(q[0], q[1])


## A friend has fallen: their ball is a cairn in a white ring. Your ball
## rolls into the ring and they are back in the game.
func _clip_revive() -> void:
	await _set_ball([-2.4, 0, 10.4], [1.2, 0, 11.8])
	var q := _putt_of()
	_show_me()
	var ann := _friend({"name": "Ann", "body": "drifter", "hat": "horned", "ball": [1.2, 0, 11.8], "at": [1.7, 0, 13.0]})
	_friend({"name": "Bob", "body": "little_one", "cloth": "argyle", "club": "hammer", "ball": [-3.6, 0, 12.6], "aim": [0.3, 0, 16.2]})
	var rules: CombatRules = game.combat.referee.rules
	var pl := rules.player(ann)
	pl.hearts = 0
	pl.fallen = true
	pl.cairn = pl.pos
	pl.cairn_reach = rules._reach(pl.pos, CombatRules.REVIVE_RADIUS)
	(friends[ann].club as Node3D).visible = false
	_friends_ready()
	_camera([[0.0, [2.7, 1.0, 8.9], [-0.4, 0.3, 11.2], 55], [4.0, [2.5, 0.8, 9.6], [0.4, 0.3, 11.6], 52],
			[9.0, [2.3, 0.7, 10.0], [0.8, 0.3, 11.8], 50]])
	await _roll(9.0)
	await _until(0.8)
	await _swing(q[0], speed_for(game.ball.global_position.distance_to(F([1.2, 0, 11.8])) - 0.38))


## Out of the last barrow: the camera walks the path from hole 9's cup,
## through the mound's door and out into the valley at dusk.
func _clip_door() -> void:
	var pts: Array[Vector3] = game.chapter.walk_points(int(info.hole) - 1 - _shift)
	var total := 0.0
	for k in range(1, pts.size()):
		total += pts[k].distance_to(pts[k - 1])
	print("  walk: %d points, %.1f m: %s" % [pts.size(), total, pts.map(func(q): return _local(q))])
	var span: Array = info.get("span", [0.0, total])
	var a := clampf(float(span[0]), 0.0, total)
	var b := clampf(float(span[1]), 0.0, total)
	var secs := float(info.get("seconds", 10.0))
	var list: Array = []
	var n := 12
	for k in n + 1:
		var u := float(k) / n
		var d := lerpf(a, b, u)
		var eye := _along(pts, d) + Vector3.UP * 1.45
		var ahead := _along(pts, d + 4.0 + 5.0 * u) + Vector3.UP * 1.2
		list.append([secs * u, L(eye), L(ahead), 62])
	_camera(list)
	await _roll(secs)


## The point `dist` metres along a path (past its end: on along its last leg).
func _along(pts: Array[Vector3], dist: float) -> Vector3:
	for k in range(1, pts.size()):
		var leg := pts[k].distance_to(pts[k - 1])
		if dist <= leg or k == pts.size() - 1:
			return pts[k - 1] + (pts[k] - pts[k - 1]) / maxf(leg, 1e-3) * dist
		dist -= leg
	return pts[-1]


## A place in the world as P() takes it: [right, up, forward] of the tee.
func L(p: Vector3) -> Array:
	var d := p - o
	return [d.dot(r), d.y, d.dot(f)]


## The opening: one putt knocks the slime flat, comes back off it through the
## ring of posts and drops in the cup.
func _clip_hero() -> void:
	var q0: Dictionary = info.putt
	await _set_ball(q0.ball, q0.aim)
	game.strokes = 1   # the tee shot left the ball here
	game._refresh_hud()
	var q := _putt_of()
	_aim(game.ball.global_position + q[0])
	if info.get("view", "player") == "player":
		_player_camera()   # the opening is what the golfer sees
	else:
		_show_me()
		_camera([[0.0, [-3.3, 1.3, 9.4], [-1.3, 0.1, 5.2], 55], [9.0, [-3.0, 1.1, 9.0], [-1.5, 0.1, 5.0], 52]])
	await _roll(9.0)
	await _until(0.6)
	await _swing(q[0], q[1])


## The Mound-King: three golfers putt at his shield walls while his sword
## sweep is marked on the field, then the sweep lands.
func _clip_king() -> void:
	var b: BossFight = game.combat.referee.rules
	print("  king at %s facing %.0f deg; cups %s; steps %s; lane %s; rings %s; guards %s" % [_local(b.boss_pos()),
			rad_to_deg(atan2(b.boss_facing().dot(r), b.boss_facing().dot(f))),
			(b.plan.get("cups", {}) as Dictionary).values().map(func(v): return _local(v)),
			(b.plan.get("steps", {}) as Dictionary).values().map(func(v): return _local(v)),
			_local(b.stage_cup(BossFight.LANE)), (b.plan.get("rings", []) as Array).map(func(v): return _local(v)), b.plan.get("guards", {})])
	await _set_ball([-0.6, 0, 3.5], [-3.0, 0, 2.9])
	_show_me()
	var q := _putt_of()
	var ann := _friend({"name": "Ann", "body": "drifter", "hat": "horned", "ball": [-3.2, 0, -0.2], "aim": [-5.2, 0, 0.6]})
	var bob := _friend({"name": "Bob", "body": "little_one", "cloth": "argyle", "club": "hammer", "ball": [-1.0, 0, 1.6], "aim": [-4.6, 0, 4.6]})
	_friends_ready()
	_camera([[0.0, [2.6, 1.6, 0.4], [-7.4, 1.55, 4.6], 55], [5.0, [1.8, 1.9, 0.9], [-7.4, 1.4, 4.7], 55],
			[8.0, [1.2, 2.1, 1.2], [-7.4, 1.2, 4.8], 54], [12.0, [0.8, 2.2, 1.4], [-7.4, 1.1, 4.8], 53]])
	await _roll(12.0)
	await _until(0.5)
	_friend_putt(ann, speed_for((friends[ann].ball as Vector3).distance_to(F([-5.2, 0, 0.6]))))
	await _until(1.3)
	_friend_putt(bob, speed_for((friends[bob].ball as Vector3).distance_to(F([-4.6, 0, 4.6]))))
	await _until(2.2)
	await _swing(q[0], q[1])


## The putt that ends the Mound-King's first phase: his guards are down, the
## others are in, and your ball drops in the rune cup under his nose.
func _clip_king_putt() -> void:
	var b: BossFight = game.combat.referee.rules
	var cp: CombatPlay = game.combat
	var cup := b.stage_cup(1)
	var away := cup - b.boss_pos()
	away.y = 0
	away = away.normalized()
	var side := away.cross(Vector3.UP)
	await _set_ball(L(cup + away * 2.6 + Vector3.UP * 0.2), L(cup))
	_show_me()
	var ann := _friend({"name": "Ann", "body": "drifter", "hat": "horned", "ball": L(cup + side * 0.5), "at": L(cup + away * 0.3 + side * 1.9 + Vector3.UP * 0.2)})
	var bob := _friend({"name": "Bob", "body": "little_one", "cloth": "argyle", "club": "hammer", "ball": L(cup - side * 0.5), "at": L(cup - away * 0.6 - side * 1.7 + Vector3.UP * 0.2)})
	for id in [ann, bob]:
		(friends[id].club as Node3D).visible = false
	for e in b.live_guards():
		b.knock(int(e.id), 1)
		cp._on_knock_seen(1, int(e.id))
	_friends_ready()
	for id: int in [ann, bob]:
		cp.referee.shot_done(id, b.round, cup, true)
	game.strokes = 6
	b.player(1).strokes = 6
	game._refresh_hud()
	await _frames(90)   # the guards finish falling before the clip begins
	var ball: Vector3 = game.ball.global_position
	_camera([[0.0, L(ball + away * 1.7 - side * 1.3 + Vector3.UP * 0.6), L(cup + Vector3.UP * 0.1), 50],
			[5.0, L(ball + away * 1.2 - side * 1.1 + Vector3.UP * 0.5), L(cup + Vector3.UP * 0.1), 48]])
	await _roll(9.0)
	await _until(0.8)
	var to: Vector3 = cup - ball
	to.y = 0
	_swing(to.normalized(), speed_for(to.length() + 0.9))
	while t < 7.0 and not game.is_holed:
		await process_frame
	await _frames(6)
	# Cut to the king as the hit lands: he rocks back and his crown cracks.
	var king := b.boss_pos()
	var front := b.boss_facing()
	_camera([[t, L(king + front * 7.5 + Vector3.UP * 1.5), L(king + Vector3.UP * 1.9), 46],
			[9.0, L(king + front * 6.3 + Vector3.UP * 1.45), L(king + Vector3.UP * 2.0), 44]])


## The longships above the clouds: one putt across the windy deck, off the
## rails, down the narrow lane and into the cup.
func _clip_longships() -> void:
	var q := _putt_of()
	_aim(game.ball.global_position + q[0])
	_show_me()
	_camera([[0.0, [-3.2, 2.6, -3.4], [0.6, 0.3, 6.0], 58], [2.0, [-3.4, 3.0, -1.0], [0.8, 0.2, 9.0], 58],
			[5.0, [-2.6, 3.2, 6.0], [0.2, 0.0, 16.0], 56], [9.0, [-1.8, 2.6, 11.0], [0.0, 0.0, 19.5], 52]], 0.3)
	await _roll(9.0)
	await _until(0.6)
	await _swing(q[0], q[1])


## The Drowned Hall: a putt along the seabed green past the wreck.
func _clip_drowned() -> void:
	var q := _putt_of()
	_aim(game.ball.global_position + q[0])
	_show_me()
	_camera([[0.0, [3.4, 1.5, -2.0], [-2.0, 0.6, 5.0], 60], [5.0, [3.6, 1.8, 3.0], [-3.0, 0.6, 10.0], 60],
			[10.0, [3.2, 1.6, 8.0], [-3.0, 0.4, 14.0], 58]], 0.25)
	await _roll(10.0)
	await _until(0.6)
	await _swing(q[0], q[1])


## So close: the ball catches the lip, swings round and stays out, and the
## ghost just stands there.
func _clip_lipout() -> void:
	var q0: Dictionary = info.putt
	await _set_ball(q0.ball)
	game.strokes = 1
	game._refresh_hud()
	var q := _putt_of()
	_aim(game.ball.global_position + q[0])
	_show_me()
	_camera([[0.0, [0.5, -0.2, 15.6], [0.7, -0.9, 11.6], 40], [4.0, [0.45, -0.25, 15.4], [0.7, -0.9, 11.9], 39],
			[8.0, [0.4, -0.3, 15.3], [0.7, -0.9, 12.1], 38]])
	await _roll(8.0)
	await _until(0.8)
	await _swing(q[0], q[1])


# ---------------------------------------------------------------- the workshop

var ws: Node
var _mouse := Vector2.ZERO
var _pointer: Polygon2D
var _held := false


## The hole workshop on the desktop: paint a green beside the lane, stand a
## troll on it, drop a test ball. Everything is done with the mouse, as a
## player would (real mouse events; the arrow is drawn because a recording
## has no mouse pointer of its own).
func _clip_workshop() -> void:
	WorkshopBase.AUTOSAVE = "user://trailer_clips_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://trailer_clips_autosave_path.txt"
	var edit := HoleEdit.new()
	edit.hole.hole_name = "My first hole"
	WorkshopBase.session = edit
	ws = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	await _frames(60)
	ws.refresh_slot()
	GameSound.ensure_buses()
	var music := AudioServer.get_bus_index("Music")
	if music >= 0:
		AudioServer.set_bus_mute(music, true)
	await _frames(400)   # the palette's little pictures are drawn one by one
	ws.desk_orbit(Vector2(-60, -25))
	ws.desk_pan_by(Vector2(0.3, -0.03))   # room on the bench for what gets built
	ws.desk_zoom(_bench(Vector2(2.0, 0.0)), 0.8)
	var layer := CanvasLayer.new()
	layer.layer = 120
	root.add_child(layer)
	var edge := Polygon2D.new()
	edge.polygon = PackedVector2Array([Vector2(-1.5, -2.5), Vector2(-1.5, 18.5), Vector2(4, 14.5), Vector2(7.2, 21.5), Vector2(11.5, 19.5), Vector2(8.4, 13), Vector2(15, 13)])
	edge.color = Color(0.1, 0.08, 0.06)
	_pointer = Polygon2D.new()
	_pointer.polygon = PackedVector2Array([Vector2(0, 0), Vector2(0, 15.5), Vector2(3.8, 12.2), Vector2(6.6, 18.6), Vector2(9, 17.5), Vector2(6.2, 11.3), Vector2(11.2, 11.3)])
	_pointer.color = Color(1, 1, 1)
	layer.add_child(edge)
	edge.add_child(_pointer)
	_pointer = edge
	_mouse = Vector2(root.get_visible_rect().size) * Vector2(0.55, 0.6)
	_pointer.position = _mouse
	await _roll(12.5)
	# Lay open floor beside the lane: the tiles join up by themselves.
	await _mouse_to(_bench(Vector2(2.0, 0.6)), 0.8)
	_press(true)
	for q: Vector2 in [Vector2(2.0, -2.0), Vector2(4.0, -2.0), Vector2(4.0, 0.0), Vector2(4.0, 1.6)]:
		await _mouse_to(_bench(q), 0.45)
	_press(false)
	_note("floor laid")
	await _frames(20)
	# A troll to guard it.
	await _mouse_to(_button_at(ws._tab_buttons["Objects"]), 0.7)
	await _click()
	await _frames(8)
	await _mouse_to(_button_at(ws._cat_buttons["o:Enemies"]), 0.4)
	await _click()
	await _frames(8)
	await _mouse_to(_button_at(ws._brush_buttons["troll_bowler"]), 0.5)
	await _click()
	await _mouse_to(_bench(Vector2(4.0, -1.2)), 0.8)
	await _click()
	_note("troll placed")
	await _frames(40)
	# Drop a test ball on the tee and flick it up the lane.
	await _mouse_to(_button_at(ws._tool_buttons["ball"]), 0.8)
	await _click()
	await _mouse_to(_bench(Vector2(0.0, 2.4)), 0.8)
	_press(true)
	await _frames(10)
	await _mouse_to(_bench(Vector2(0.02, 1.5)), 0.2)
	_press(false)
	_note("ball dropped")


func _button_at(b: Control) -> Vector2:
	return b.get_global_rect().get_center()


## A place on the bench's hole (hole metres) as a place on the screen.
func _bench(xz: Vector2) -> Vector2:
	return ws.desk_camera.unproject_position(ws.content.to_global(Vector3(xz.x, 0, xz.y)))


func _mouse_to(to: Vector2, seconds: float) -> void:
	var from := _mouse
	var n := maxi(1, roundi(seconds * FPS))
	for k in n:
		var u := smoothstep(0.0, 1.0, float(k + 1) / n)
		var next := from.lerp(to, u)
		var e := InputEventMouseMotion.new()
		e.position = next
		e.global_position = next
		e.relative = next - _mouse
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if _held else 0
		_mouse = next
		_pointer.position = next
		root.push_input(e, true)
		await process_frame


func _press(down: bool) -> void:
	_held = down
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = _mouse
	e.global_position = _mouse
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	root.push_input(e, true)


func _click() -> void:
	_press(true)
	await _frames(4)
	_press(false)
	await _frames(4)
