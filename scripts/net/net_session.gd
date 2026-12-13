class_name NetSession
extends Node
## The multiplayer connection and lobby, living at /root/NetSession so it
## survives scene changes (lobby -> hole -> lobby). Every RPC goes through
## this one node, because its path is the same on every machine at all times.
##
## Who owns what (map designer doc, "Who owns what"):
##   - The host is the referee. It keeps the player list and the TurnManager
##     (turn, strokes, ball spots) and sends the whole state to everyone after
##     every change. Clients never change it, they report and ask.
##   - The hole: the host sends the hole JSON when a match starts, so random
##     and custom holes need no files on the other machines (no seed sharing).
##   - The ball in play: the shooter simulates their own putt (Jolt does not
##     give the same result on two machines) and streams the ball to the
##     others, then reports where it stopped. The host only accepts reports
##     from the player whose turn it is, quoting the current shot number.
##   - Moving parts: the host's clock, sent with every state and once a second.
##   - Combat holes (combat_mode): the host's CombatReferee keeps hearts,
##     enemies and phases instead of the TurnManager. Everyone putts at once
##     in the player phase; each shooter streams and reports their own ball,
##     including the cutouts it knocked over (CombatPlay).
##
## The connection itself comes from a NetTransport (ENet now, Steam later).

const PROTOCOL := 8   # 8: void combat strokes (stuck ball); 7: sealed cups (clear mode SEALED); 4: connected runs (a chapter in one space, holes switched in place); 5: arrived reports; 6: ball samples say when the ball is hidden in a pipe
const NODE_NAME := "NetSession"
const GAME_SCENE := "res://main.tscn"
const LOBBY_SCENE := "res://lobby.tscn"
## The host sends its moving-part clock this often (seconds).
const CLOCK_INTERVAL := 1.0
## A client's moving-part clock is only corrected when it is this many
## physics frames off (so it does not jitter by a frame back and forth).
const CLOCK_SLACK := 2

signal players_changed
## Client: the host accepted us into the lobby.
signal joined
## Could not connect, or the host refused us. The session is closed.
signal failed(reason: String)
## The session closed (host left, or we left).
signal ended(reason: String)
## New match state from the host (TurnManager.to_dict() plus "clock").
signal state_changed(state: Dictionary)
## A ball position streamed by the shooter (t = shooter's clock, seconds).
signal ball_sample(from_id: int, t: float, pos: Vector3, rot: Quaternion, hidden: bool)
signal shot_started(from_id: int, shot: int, speed: float)
## A player's club (their only avatar), about 15 times a second.
signal club_pose(from_id: int, xf: Transform3D, shown: bool, length: float)
## Combat: someone's ball tipped a cutout over (for the live animation; the
## referee only counts it from their stroke report).
signal knock_seen(from_id: int, enemy_id: int)
## Connected run: the match moved on to the chapter's hole `index` without a
## scene change (main.gd moves everyone's ball there and builds around it).
signal hole_moved(index: int)

## Why the last session ended, for the lobby to show.
static var last_message := ""

var transport: NetTransport
var active := false
## Host's lobby list, mirrored to clients: id -> {name}
var players := {}
var join_order: Array[int] = []
var local_name := "Player"
var hole: HoleData
var in_match := false
var order_mode := TurnManager.Order.FARTHEST
## Rounds with hearts and the hole's enemies (CombatReferee) instead of
## turns. The lobby always sets it; the turn-based mode stays for tests.
var combat_mode := false
## Host, combat: the referee. Clients get its state.
var referee: CombatReferee
## Combat: latest copy of the rules (host and clients).
var combat: CombatRules
## Host: the referee. Clients: the latest copy from the host.
var turns: TurnManager
## A 9-hole run (RunState): the host's RunDirector keeps it, clients get a
## copy with every state ("run" in the state dict). Null outside a run.
var run: RunState
## A connected run's chapter (ChapterLayout): the host's director keeps it,
## clients rebuild a copy from what each match start carries. Null otherwise.
var chapter: ChapterLayout
## Which of the chapter's holes the match is on (-1: not a chapter).
var chapter_index := -1
## Latest state dictionary (what state_changed carried).
var state := {}
## Scene changes on begin / back to lobby / session end (tests may switch off).
var switch_scenes := true
var _accepted := false
var _loaded := {}
var _clock_timer := 0.0


## The session node, made on first use.
static func instance(tree: SceneTree) -> NetSession:
	var n := tree.root.get_node_or_null(NODE_NAME) as NetSession
	if n == null:
		n = NetSession.new()
		n.name = NODE_NAME
		tree.root.add_child(n)
	return n


## The session node if one exists (null in single player).
static func current(tree: SceneTree) -> NetSession:
	return tree.root.get_node_or_null(NODE_NAME) as NetSession


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func is_host() -> bool:
	return active and multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id()


func player_name(id: int) -> String:
	return String(players.get(id, {}).get("name", "Player %d" % id))


func in_play() -> bool:
	return active and in_match


# ---------------------------------------------------------------- connecting

## Host a lobby. Returns "" on success or a message for the player.
func host(where: Variant = null, player_name_text := "", kind := "enet") -> String:
	leave()
	transport = NetTransport.create(kind)
	if transport == null:
		return "That connection type is not available yet."
	return _hosting(transport.host(where), player_name_text)


## Host over a transport that has to wait (online: sign in, make a lobby).
## Returns "" on success (the join code is then `transport.join_code()`).
func host_async(where: Variant = null, player_name_text := "", kind := "eos") -> String:
	leave()
	transport = NetTransport.create(kind)
	if transport == null:
		return "That connection type is not available yet."
	var peer: MultiplayerPeer = await transport.host_async(where if where != null else _clean_name(player_name_text))
	return _hosting(peer, player_name_text)


func _hosting(peer: MultiplayerPeer, player_name_text: String) -> String:
	if peer == null:
		var why := transport.last_error
		transport = null
		return why
	multiplayer.multiplayer_peer = peer
	active = true
	_accepted = true
	local_name = _clean_name(player_name_text)
	players = {1: {"name": local_name}}
	join_order = [1]
	players_changed.emit()
	return ""


## Join a host. Returns "" if the attempt started; `joined` or `failed` follows.
func join(where: Variant, player_name_text := "", kind := "enet") -> String:
	leave()
	transport = NetTransport.create(kind)
	if transport == null:
		return "That connection type is not available yet."
	return _joining(transport.join(where), player_name_text)


## Join over a transport that has to wait (online: `where` is the join code).
func join_async(where: Variant, player_name_text := "", kind := "eos") -> String:
	leave()
	transport = NetTransport.create(kind)
	if transport == null:
		return "That connection type is not available yet."
	var peer: MultiplayerPeer = await transport.join_async(where)
	return _joining(peer, player_name_text)


func _joining(peer: MultiplayerPeer, player_name_text: String) -> String:
	if peer == null:
		var why := transport.last_error
		transport = null
		return why
	multiplayer.multiplayer_peer = peer
	active = true
	_accepted = false
	local_name = _clean_name(player_name_text)
	return ""


## Leave the session (host: closes it for everyone).
func leave() -> void:
	if not active:
		return
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	_close()


func _close() -> void:
	if transport:
		transport.close()
	multiplayer.multiplayer_peer = null
	active = false
	_accepted = false
	players.clear()
	join_order.clear()
	in_match = false
	turns = null
	combat = null
	_drop_referee()
	state = {}
	_loaded.clear()
	_end_run()


## A run ends with the match (back to the lobby, or the session closed).
func _end_run() -> void:
	run = null
	chapter = null
	chapter_index = -1
	if is_inside_tree():
		RunDirector.stop(get_tree())


func _drop_referee() -> void:
	if referee:
		referee.queue_free()
		referee = null


func _end(reason: String) -> void:
	last_message = reason
	var was_in_match := in_match
	_close()
	ended.emit(reason)
	if switch_scenes and was_in_match:
		_go(LOBBY_SCENE)


func _clean_name(text: String) -> String:
	var n := text.strip_edges().left(20)
	return n if n != "" else "Player"


func _on_peer_connected(_id: int) -> void:
	pass   # the host waits for _hello before listing them


func _on_connected() -> void:
	_hello.rpc_id(1, PROTOCOL, local_name)


func _on_connection_failed() -> void:
	last_message = "Could not connect to the host."
	_close()
	failed.emit(last_message)


func _on_server_disconnected() -> void:
	_end("The host left the game.")


func _on_peer_disconnected(id: int) -> void:
	if not is_host() or not players.has(id):
		return
	players.erase(id)
	join_order.erase(id)
	_loaded.erase(id)
	if in_match and referee:
		if referee.rules.phase == CombatRules.PHASE_WAITING:
			referee.rules.remove_player(id)
			_maybe_start()
		else:
			referee.remove_player(id)
	elif in_match and turns:
		if turns.phase == TurnManager.PHASE_WAITING:
			turns.remove_player(id)
			_maybe_start()
		elif turns.remove_player(id):
			_broadcast_state()
	_send_players()


@rpc("any_peer", "call_remote", "reliable")
func _hello(protocol: int, name_text: String) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	var refuse := ""
	if protocol != PROTOCOL:
		refuse = "The host is running a different version of the game."
	elif in_match:
		refuse = "That game has already started."
	elif players.size() >= NetTransport.MAX_PLAYERS:
		refuse = "That game is full."
	if refuse != "":
		_refused.rpc_id(id, refuse)
		get_tree().create_timer(0.5).timeout.connect(func():
			if multiplayer.multiplayer_peer:
				multiplayer.multiplayer_peer.disconnect_peer(id))
		return
	players[id] = {"name": _unique_name(_clean_name(name_text))}
	join_order.append(id)
	_send_players()


func _unique_name(n: String) -> String:
	var taken := {}
	for p in players.values():
		taken[p.name] = true
	if not taken.has(n):
		return n
	var k := 2
	while taken.has("%s %d" % [n, k]):
		k += 1
	return "%s %d" % [n, k]


@rpc("authority", "call_remote", "reliable")
func _refused(reason: String) -> void:
	last_message = reason
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	_close()
	failed.emit(reason)


func _send_players() -> void:
	_players.rpc(players, join_order)
	players_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _players(list: Dictionary, order: Array) -> void:
	players = list
	join_order.assign(order)
	if not _accepted:
		_accepted = true
		joined.emit()
	players_changed.emit()


# ---------------------------------------------------------------- the match

## Host: everyone plays `h`. Players load it, then the first turn starts.
## `with_combat` (default: `combat_mode`) plays it in rounds with the hole's
## enemies and hearts, the host running the referee. `entries` (combat):
## [{id, name, hearts, max_hearts}] when hearts carry over (a run); default
## everyone in join order with full hearts.
func start_match(h: HoleData, with_combat: Variant = null, entries: Array = [], chapter_at := -1) -> void:
	if not is_host():
		return
	hole = h
	in_match = true
	combat_mode = combat_mode if with_combat == null else bool(with_combat)
	_loaded.clear()
	if entries.is_empty():
		for id in join_order:
			entries.append({"id": id, "name": player_name(id)})
	_drop_referee()
	turns = null
	combat = null
	if combat_mode:
		referee = CombatReferee.new()
		referee.name = "Referee"
		add_child(referee)
		# Later holes of a connected run start while everyone walks over.
		referee.setup(entries, h, CombatRules.DEFAULT_HEARTS, null, Vector3.INF, chapter_at > 0 and chapter != null)
		referee.changed.connect(func(_d): _broadcast_state())
		combat = referee.rules
		state = referee.state()
	else:
		turns = TurnManager.new()
		turns.setup(entries, h.tee, h.cup, h.par, order_mode)
		state = turns.to_dict()
	# A connected run sends the chapter's plan and the holes it needs (this one
	# and the next, as their own JSON) instead of the world-space hole; after
	# its first hole nobody changes scene.
	var payload := {}
	if chapter_at >= 0 and chapter:
		chapter_index = chapter_at
		var holes := {}
		for k in [chapter_at, chapter_at + 1]:
			if chapter.sources.has(k):
				holes[str(k)] = chapter.sources[k]
		payload = {"layout": chapter.to_dict(), "index": chapter_at, "holes": holes}
	_begin.rpc("" if not payload.is_empty() else h.to_json(), combat_mode, payload)
	if chapter_at > 0 and chapter:
		hole_moved.emit(chapter_at)
	elif switch_scenes:
		_go(GAME_SCENE, true)


@rpc("authority", "call_remote", "reliable")
func _begin(hole_json: String, with_combat := false, payload := {}) -> void:
	var index := -1
	if not payload.is_empty():
		index = int(payload.index)
		if chapter == null or index == 0:
			chapter = ChapterLayout.new()
		chapter.merge_dict(payload.layout)
		for k in payload.holes:
			chapter.add_source(int(k), String(payload.holes[k]))
		chapter_index = index
		hole = chapter.hole(index)
	else:
		hole = HoleData.from_json(hole_json)
	if hole == null:
		_end("The host's hole could not be read.")
		return
	in_match = true
	combat_mode = with_combat
	turns = null
	combat = null
	state = {}
	if index > 0:
		hole_moved.emit(index)
	elif switch_scenes:
		_go(GAME_SCENE, true)


## Called by NetPlay once this machine has the hole built.
func report_loaded() -> void:
	if is_host():
		_on_loaded(1)
	else:
		_loaded_rpc.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _loaded_rpc() -> void:
	if is_host():
		_on_loaded(multiplayer.get_remote_sender_id())


func _on_loaded(id: int) -> void:
	_loaded[id] = true
	if referee and referee.rules.phase != CombatRules.PHASE_WAITING:
		_broadcast_state()
	elif turns and turns.phase != TurnManager.PHASE_WAITING:
		_broadcast_state()   # a late loader still gets the state
	else:
		_maybe_start()


func _maybe_start() -> void:
	if referee:
		if referee.rules.phase != CombatRules.PHASE_WAITING:
			return
	elif turns == null or turns.phase != TurnManager.PHASE_WAITING:
		return
	for id in join_order:
		if not _loaded.has(id):
			return
	if referee:
		referee.start()   # its changed signal broadcasts
	else:
		turns.start()
		_broadcast_state()


## Host: send the match state (and the run, if any) to everyone again.
func broadcast_state() -> void:
	if is_host() and (referee or turns):
		_broadcast_state()


func _broadcast_state() -> void:
	var d := referee.state() if referee else turns.to_dict()
	if run:
		d["run"] = run.to_dict()
	d["clock"] = Engine.get_physics_frames() - MovingPart.clock_origin
	_state.rpc(d)
	state = d
	state_changed.emit(d)


@rpc("authority", "call_remote", "reliable")
func _state(d: Dictionary) -> void:
	if String(d.get("mode", "")) == "combat":
		combat = CombatRules.from_dict(d)
	else:
		turns = TurnManager.from_dict(d)
	if d.has("run"):
		run = RunState.from_dict(d.run)
	state = d
	_sync_clock(int(d.get("clock", 0)))
	state_changed.emit(d)


func _process(delta: float) -> void:
	if not (is_host() and in_match):
		return
	_clock_timer += delta
	if _clock_timer >= CLOCK_INTERVAL:
		_clock_timer = 0.0
		_clock.rpc(Engine.get_physics_frames() - MovingPart.clock_origin)


@rpc("authority", "call_remote", "unreliable_ordered")
func _clock(frames: int) -> void:
	_sync_clock(frames)


## Line this machine's moving-part clock up with the host's.
func _sync_clock(host_frames: int) -> void:
	var mine := Engine.get_physics_frames() - MovingPart.clock_origin
	if absi(mine - host_frames) > CLOCK_SLACK:
		MovingPart.clock_origin = Engine.get_physics_frames() - host_frames


## Shooter: tell everyone a stroke started (they start watching, play the sound).
func send_shot_start(shot_no: int, speed: float) -> void:
	_shot_start.rpc(shot_no, speed)
	if referee:
		referee.shot_started(my_id())


@rpc("any_peer", "call_remote", "reliable")
func _shot_start(shot_no: int, speed: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	if referee:
		referee.shot_started(id)
	if _may_stream(id):
		shot_started.emit(id, shot_no, speed)


## Whose ball samples to accept: the current player's in turns, anyone still
## in the match in combat (everyone putts at once).
func _may_stream(id: int) -> bool:
	if combat:
		var p := combat.player(id)
		return not p.is_empty() and not p.gone
	return turns != null and turns.current == id


## Shooter: one ball sample (unreliable: a lost one is just skipped).
## `hidden`: the ball is inside a hidden pipe (watchers hide it too).
func send_ball(t: float, pos: Vector3, rot: Quaternion, hidden := false) -> void:
	_ball.rpc(t, pos, rot, hidden)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _ball(t: float, pos: Vector3, rot: Quaternion, hidden: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if _may_stream(id):
		ball_sample.emit(id, t, pos, rot, hidden)


## Our club (avatar) pose for the others. `club` is a PutterModel; its length
## goes too, because the VR player's shaft stretches to keep the head on the
## floor (without it a VR club looks to float or sink on other screens).
func send_club(club: Node3D) -> void:
	var head := club.get_node_or_null("Head") as Node3D
	var length := -head.position.z if head else PutterModel.LENGTH
	_club.rpc(club.global_transform, club.visible, length)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _club(xf: Transform3D, shown: bool, length: float) -> void:
	club_pose.emit(multiplayer.get_remote_sender_id(), xf, shown, length)


## Shooter: the stroke is over. `pos` is the floor point under the ball.
func report_shot(shot_no: int, pos: Vector3, holed: bool, penalties: int) -> void:
	if is_host():
		_on_shot(1, shot_no, pos, holed, penalties)
	else:
		_shot_rpc.rpc_id(1, shot_no, pos, holed, penalties)


@rpc("any_peer", "call_remote", "reliable")
func _shot_rpc(shot_no: int, pos: Vector3, holed: bool, penalties: int) -> void:
	if is_host():
		_on_shot(multiplayer.get_remote_sender_id(), shot_no, pos, holed, penalties)


func _on_shot(id: int, shot_no: int, pos: Vector3, holed: bool, penalties: int) -> void:
	if turns and turns.shot_done(id, shot_no, pos, holed, penalties):
		_broadcast_state()


## We reached our ball on this hole (connected runs: the last-golfer timer
## waits for walkers; see CombatReferee.walk_grace).
func report_arrived() -> void:
	if is_host():
		if referee:
			referee.arrived(1)
	else:
		_arrived_rpc.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _arrived_rpc() -> void:
	if is_host() and referee:
		referee.arrived(multiplayer.get_remote_sender_id())


## Combat shooter: the stroke is over (see CombatRules.shot_done).
func report_combat_shot(round_no: int, pos: Vector3, holed: bool, falls: int, knocked: Array) -> void:
	if is_host():
		_on_combat_shot(1, round_no, pos, holed, falls, knocked)
	else:
		_combat_shot_rpc.rpc_id(1, round_no, pos, holed, falls, knocked)


@rpc("any_peer", "call_remote", "reliable")
func _combat_shot_rpc(round_no: int, pos: Vector3, holed: bool, falls: int, knocked: Array) -> void:
	if is_host():
		_on_combat_shot(multiplayer.get_remote_sender_id(), round_no, pos, holed, falls, knocked)


func _on_combat_shot(id: int, round_no: int, pos: Vector3, holed: bool, falls: int, knocked: Array) -> void:
	if referee:
		referee.shot_done(id, round_no, pos, holed, falls, knocked)


## Combat shooter: our ball got stuck and went back, so the stroke is void.
func report_combat_void(round_no: int, falls: int, knocked: Array) -> void:
	if is_host():
		_on_combat_void(1, round_no, falls, knocked)
	else:
		_combat_void_rpc.rpc_id(1, round_no, falls, knocked)


@rpc("any_peer", "call_remote", "reliable")
func _combat_void_rpc(round_no: int, falls: int, knocked: Array) -> void:
	if is_host():
		_on_combat_void(multiplayer.get_remote_sender_id(), round_no, falls, knocked)


func _on_combat_void(id: int, round_no: int, falls: int, knocked: Array) -> void:
	if referee:
		referee.shot_void(id, round_no, falls, knocked)


## Combat shooter: our ball just tipped a cutout (everyone animates it now).
func send_knock(enemy_id: int) -> void:
	_knock.rpc(enemy_id)


@rpc("any_peer", "call_remote", "reliable")
func _knock(enemy_id: int) -> void:
	knock_seen.emit(multiplayer.get_remote_sender_id(), enemy_id)


## Host: everyone goes back to the lobby (connection kept).
func back_to_lobby() -> void:
	if not is_host():
		return
	_to_lobby.rpc()
	_to_lobby_local()


@rpc("authority", "call_remote", "reliable")
func _to_lobby() -> void:
	_to_lobby_local()


func _to_lobby_local() -> void:
	in_match = false
	turns = null
	combat = null
	_drop_referee()
	state = {}
	_loaded.clear()
	_end_run()
	if switch_scenes:
		_go(LOBBY_SCENE)


func _go(path: String, reload := false) -> void:
	var tree := get_tree()
	var cur := tree.current_scene
	# In VR the view fades to black over the change (VRFade).
	if reload and cur and cur.scene_file_path == path:
		VRFade.change(tree, func(): tree.reload_current_scene.call_deferred())   # play it again
		return
	VRFade.change(tree, func(): tree.change_scene_to_file.call_deferred(path))
