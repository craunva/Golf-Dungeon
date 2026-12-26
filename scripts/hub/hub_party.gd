extends Node
## Everyone in the room, together in the mead hall (Casey, 2026-12-26): sends
## where we stand and hold our club to the others, and shows theirs (ghost
## and club), as CombatPlay does on a hole. The hall stands at the same spot
## on every machine, so positions go as they are. Practice balls are not
## shared: each golfer sees only their own.
##
## The hub makes one when it opens with a room (NetSession.in_room).

const SEND_RATE := 30.0
## A golfer we have not heard from for this long is not in the hall (the host
## is at the hole list, or they are still loading): their ghost goes.
const GONE_AFTER := 2.0

var game: Node            # hub.gd
var session: NetSession
var golfers := {}         # id -> {ghost: GhostAvatar, club: Node3D or null, target, heard}
var _acc := 0.0


func _ready() -> void:
	session.avatar_pose.connect(_on_avatar)
	session.club_pose.connect(_on_club)
	session.players_changed.connect(_on_players_changed)
	_on_players_changed()


func _physics_process(delta: float) -> void:
	_acc += delta
	if not session.in_room() or _acc < 1.0 / SEND_RATE:
		return
	_acc = 0.0
	var player: Node = game.player
	if player == null:
		return
	var club: Node3D = player.club_node()
	if club and club.is_inside_tree():
		session.send_club(club)
	var pose: Dictionary = player.avatar_pose()
	session.send_avatar(pose.pos, pose.yaw)


func _process(delta: float) -> void:
	# Lining up a practice putt: nobody hides the ball, as on a hole.
	var see: bool = game.can_putt() and game.player_near_ball()
	for id in golfers.keys():
		var g: Dictionary = golfers[id]
		g.heard += delta
		if g.heard > GONE_AFTER:
			_drop(id)
			continue
		(g.ghost as GhostAvatar).see_through = see
		if g.club:
			var n: Node3D = g.club
			n.global_transform = n.global_transform.interpolate_with(g.target, 1.0 - exp(-20.0 * delta))
			PutterModel.fade_toward(n, GhostAvatar.SEE_THROUGH if see else 0.0, delta * GhostAvatar.FADE_RATE / PutterModel.FADE_RATE)


func color_of(id: int) -> Color:
	return GhostBall.COLORS[session.seat(id) % GhostBall.COLORS.size()]


func _on_avatar(id: int, pos: Vector3, yaw: float) -> void:
	if not session.players.has(id):
		return
	if not golfers.has(id):
		var ghost := GhostAvatar.make(session.player_look(id), color_of(id))
		ghost.name = "Avatar_%d" % id
		game.add_child(ghost)
		ghost.set_target(pos, yaw, true)
		golfers[id] = {"ghost": ghost, "club": null, "target": Transform3D.IDENTITY, "heard": 0.0}
		return
	golfers[id].heard = 0.0
	(golfers[id].ghost as GhostAvatar).set_target(pos, yaw)


func _on_club(id: int, xf: Transform3D, shown: bool, length: float) -> void:
	if not golfers.has(id):
		return   # their ghost comes first
	var g: Dictionary = golfers[id]
	if g.club == null:
		g.club = PutterModel.build(session.player_look(id).club)
		g.club.name = "Club_%d" % id
		game.add_child(g.club)
		g.club.global_transform = xf
	g.target = xf
	g.club.visible = shown
	PutterModel.set_length(g.club, clampf(length, 0.3, 2.0))


## Someone came, left or changed their look.
func _on_players_changed() -> void:
	for id in golfers.keys():
		if not session.players.has(id):
			_drop(id)
			continue
		var g: Dictionary = golfers[id]
		(g.ghost as GhostAvatar).set_look(session.player_look(id))
		(g.ghost as GhostAvatar).set_color(color_of(id))
		if g.club:
			PutterModel.set_style(g.club, session.player_look(id).club)
	var own: GhostAvatar = game.own_ghost
	if own:
		own.set_color(color_of(session.my_id()))


func _drop(id: int) -> void:
	for key in ["ghost", "club"]:
		var n: Node = golfers[id][key]
		if n and is_instance_valid(n):
			n.queue_free()
	golfers.erase(id)


func _exit_tree() -> void:
	for id in golfers.keys():
		_drop(id)
