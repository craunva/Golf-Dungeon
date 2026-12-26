class_name NetSession
extends Node
## The multiplayer connection and lobby, living at /root/NetSession so it
## survives scene changes (lobby -> hall -> hole -> hall). Every RPC goes through
## this one node, because its path is the same on every machine at all times.
##
## Who owns what (map designer doc, "Who owns what"):
##   - The host is the referee. It keeps the player list and the
##     CombatReferee (rounds, strokes, hearts, enemies, ball spots) and sends
##     the whole state to everyone after every change. Clients never change
##     it, they report and ask.
##   - The hole: the host sends the hole JSON when a match starts, so random
##     and custom holes need no files on the other machines (no seed sharing).
##   - The ball in play: the shooter simulates their own putt (Jolt does not
##     give the same result on two machines) and streams the ball to the
##     others, then reports where it stopped, quoting the round. Everyone
##     putts at once in the player phase; the report includes the cutouts the
##     ball knocked over (CombatPlay).
##   - Moving parts: the host's clock, sent with every state and once a second.
##   - Late join and rejoin (Casey, 2026-12-13): a player may join a match in
##     progress (they sit out the current round, then play) and someone who
##     dropped out comes back as themselves (same name, strokes, hearts and
##     ball), recognised by the key in their hello (this install's id plus
##     their name). The host sends them the hole they are on (`late`).
##
##   - Between games the room stands in the mead hall (Casey, 2026-12-26):
##     hosting or joining goes there, everyone sees each other's ghosts
##     (hub_party.gd), and what the host picks there or in the flat menu
##     starts for the whole room (`play_run`, `play_hole`).
##
## The turn-based mode (TurnManager, NetPlay) was removed 2026-12-13: every
## match plays in rounds. The connection comes from a NetTransport (ENet on
## the network, EOS online).

const PROTOCOL := 15   # 15: rooms gather in the mead hall (notices, whether a match is on); 14: stroke reports say how many falls were into a trap; 13: scenery plans carry where paths begin and end, and the greens the course dips under; 12: the Pile of Prank Presents (the boss state carries its waves of presents); 11: The Longest Night's pieces (lanterns that light, presents, thrown snow, the slamming door); 10: ghost avatars (hello carries the look, avatar poses, look changes); 9: room names, late join and rejoin (hello carries a key), turn-based RPCs gone; 8: void combat strokes (stuck ball); 7: sealed cups (clear mode SEALED); 4: connected runs (a chapter in one space, holes switched in place); 5: arrived reports; 6: ball samples say when the ball is hidden in a pipe
const NODE_NAME := "NetSession"
const GAME_SCENE := "res://main.tscn"
const LOBBY_SCENE := "res://lobby.tscn"
## Where a room waits between games.
const HALL_SCENE := "res://hub.tscn"
const SETTINGS := "user://settings.cfg"
## Where the install id (and the lobby's name/address) are kept; tests point
## it at a scratch file. In an Engine meta like GhostLook.settings_path, as
## this script and GhostLook refer to each other and a reload resets statics.
const PATH_META := &"net_settings_path"
static var settings_path: String:
	get:
		return String(Engine.get_meta(PATH_META, SETTINGS))
	set(v):
		Engine.set_meta(PATH_META, v)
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
## New match state from the host (CombatReferee.state() plus "clock" and "run").
signal state_changed(state: Dictionary)
## A ball position streamed by the shooter (t = shooter's clock, seconds).
signal ball_sample(from_id: int, t: float, pos: Vector3, rot: Quaternion, hidden: bool)
signal shot_started(from_id: int, shot: int, speed: float)
## A player's club (their only avatar), about 15 times a second.
signal club_pose(from_id: int, xf: Transform3D, shown: bool, length: float)
## A player's ghost body (GhostAvatar): where it stands on the floor and which
## way it faces (yaw 0 = facing -Z), 30 times a second with the club.
signal avatar_pose(from_id: int, pos: Vector3, yaw: float)
## Combat: someone's ball tipped a cutout over (for the live animation; the
## referee only counts it from their stroke report).
signal knock_seen(from_id: int, enemy_id: int)
## Connected run: the match moved on to the chapter's hole `index` without a
## scene change (main.gd moves everyone's ball there and builds around it).
signal hole_moved(index: int)
## A line from the host for everyone in the hall ("Building ...").
signal noticed(text: String)

## Why the last session ended, for the lobby to show.
static var last_message := ""

var transport: NetTransport
var active := false
## Host's lobby list, mirrored to clients: id -> {name, look} (look: GhostLook)
var players := {}
var join_order: Array[int] = []
var local_name := "Player"
var hole: HoleData
var in_match := false
## Client: a match was under way when we were let in (we go straight to it).
var joined_match := false
## Host: something picked in the hall is being built for the room.
var preparing := false
## Host: the referee. Clients get its state.
var referee: CombatReferee
## Latest copy of the rules (host and clients).
var combat: CombatRules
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
## Scene changes on begin / back to the hall / session end (tests may switch off).
var switch_scenes := true
var _accepted := false
var _loaded := {}
## Host: each player's key from their hello (peer id -> key).
var _keys := {}
## Host: players who dropped out of the match, by key -> {id, name}, so they
## can rejoin as themselves. Cleared when the match ends.
var _dropped := {}
var _clock_timer := 0.0
## Counts tries to host or join, so one that was cancelled while it waited for
## the internet does not open a room behind the player's back.
var _attempt := 0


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
	return multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 0


## In a session with its connection up (not still joining, not just cut off).
func linked() -> bool:
	return active and multiplayer.has_multiplayer_peer() \
			and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## Player `id`'s ghost look ({body, cloth, hat}).
func player_look(id: int) -> Dictionary:
	return GhostLook.clean(players.get(id, {}).get("look", {}))


func player_name(id: int) -> String:
	return String(players.get(id, {}).get("name", "Player %d" % id))


func in_play() -> bool:
	return active and in_match


## In a room: hosting, or let in by the host.
func in_room() -> bool:
	return active and _accepted


## Player `id`'s place in the room (0 = the host); picks their colour.
func seat(id: int) -> int:
	return maxi(0, join_order.find(id))


## What others type to get in: the room's name, or this PC's address on the
## network ("" for a guest on the network, who can't pass it on).
func join_text() -> String:
	if not active or transport == null:
		return ""
	var code := transport.join_code()
	if code != "" or not is_host():
		return code
	return lan_address(IP.get_local_addresses())


## "Room GOLF42", "Room at 192.168.1.20" or "Room".
func room_label() -> String:
	var code := join_text()
	if code == "":
		return "Room"
	return ("Room %s" if transport.join_code() != "" else "Room at %s") % code


## This PC's address on the home network, picked from all it has: 192.168
## ones first (10. and 172. are more often a VPN's or a virtual machine's).
static func lan_address(all: PackedStringArray) -> String:
	for start in ["192.168.", "10.", "172."]:
		for a in all:
			if a.begins_with(start) and (start != "172." or int(a.get_slice(".", 1)) in range(16, 32)):
				return a
	return ""


# ---------------------------------------------------------------- connecting

## Host a lobby. Returns "" on success or a message for the player.
func host(where: Variant = null, player_name_text := "", kind := "enet") -> String:
	leave()
	transport = NetTransport.create(kind)
	if transport == null:
		return "That connection type is not available yet."
	return _hosting(transport.host(where), player_name_text)


## Host over a transport that has to wait (online: sign in, make a room).
## `room`: the room name to use ("" = a random one). Returns "" on success
## (the room name is then `transport.join_code()`).
func host_async(room := "", player_name_text := "", kind := "eos") -> String:
	leave()
	transport = NetTransport.create(kind)
	if transport == null:
		return "That connection type is not available yet."
	var mine := _attempt
	var t := transport
	var peer: MultiplayerPeer = await t.host_async({"name": _clean_name(player_name_text), "room": room})
	if mine != _attempt:
		return _cancelled(t, peer)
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
	players = {1: {"name": local_name, "look": GhostLook.current()}}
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
	var mine := _attempt
	var t := transport
	var peer: MultiplayerPeer = await t.join_async(where)
	if mine != _attempt:
		return _cancelled(t, peer)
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


## The player backed out while we were still going online.
func _cancelled(t: NetTransport, peer: MultiplayerPeer) -> String:
	if peer:
		peer.close()
	t.close()
	return "Cancelled."


## Leave the session (host: closes it for everyone).
func leave() -> void:
	_attempt += 1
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
	joined_match = false
	preparing = false
	combat = null
	_drop_referee()
	state = {}
	_loaded.clear()
	_keys.clear()
	_dropped.clear()
	_end_run()


## A run ends with the match (back to the hall, or the session closed).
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
	_hello.rpc_id(1, PROTOCOL, local_name, player_key(local_name), GhostLook.current())


## Who this player is across a dropped connection: this install's id plus
## the name (two copies on one PC with different names are different players).
static func player_key(name_text: String) -> String:
	var cfg := ConfigFile.new()
	cfg.load(settings_path)
	var install := str(cfg.get_value("net", "install_id", ""))
	if install == "":
		install = "%x%x" % [randi(), Time.get_ticks_usec()]
		cfg.set_value("net", "install_id", install)
		cfg.save(settings_path)
	return "%s:%s" % [install, name_text.strip_edges().left(20)]


func _on_connection_failed() -> void:
	last_message = "Could not connect to the host."
	_close()
	failed.emit(last_message)


func _on_server_disconnected() -> void:
	_end("The host left the game.")


func _on_peer_disconnected(id: int) -> void:
	if not is_host() or not players.has(id):
		return
	if in_match and _keys.has(id):
		_dropped[_keys[id]] = {"id": id, "name": player_name(id)}   # may rejoin
	players.erase(id)
	join_order.erase(id)
	_loaded.erase(id)
	_keys.erase(id)
	if in_match and referee:
		if referee.rules.phase == CombatRules.PHASE_WAITING:
			referee.rules.remove_player(id)
			_maybe_start()
		else:
			referee.remove_player(id)
	elif run:
		run.players.assign(run.players.filter(func(p): return p.id != id))
	_send_players()


@rpc("any_peer", "call_remote", "reliable")
func _hello(protocol: int, name_text: String, key := "", look := {}) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	var refuse := ""
	if protocol != PROTOCOL:
		refuse = "The host is running a different version of the game."
	elif players.size() >= NetTransport.MAX_PLAYERS:
		refuse = "That game is full."
	if refuse != "":
		_refused.rpc_id(id, refuse)
		get_tree().create_timer(0.5).timeout.connect(func():
			if multiplayer.multiplayer_peer:
				multiplayer.multiplayer_peer.disconnect_peer(id))
		return
	if key != "":
		_keys[id] = key
	if in_match and key != "" and _dropped.has(key):
		# Back after a drop: the same golfer under their new peer id.
		var was: Dictionary = _dropped[key]
		_dropped.erase(key)
		players[id] = {"name": _unique_name(String(was.name)), "look": GhostLook.clean(look)}
		join_order.append(id)
		rejoin_player(int(was.id), id)
		_send_players()
		_send_begin(id)
		return
	players[id] = {"name": _unique_name(_clean_name(name_text)), "look": GhostLook.clean(look)}
	join_order.append(id)
	if in_match:
		add_late_player(id)
	elif run:
		run.add_player(id, player_name(id))   # its first hole is still being built
	_send_players()
	if in_match:
		_send_begin(id)


## Host: a player joined during the match. They sit out the current round
## and play from the next; a run adds them for the holes still to come.
func add_late_player(id: int) -> void:
	var entry := {"id": id, "name": player_name(id)}
	if run:
		run.add_player(id, player_name(id))
		entry = run.entry(id, player_name(id))
	if referee and not referee.rules.is_finished():
		referee.add_player(entry)


## Host: golfer `old` came back as peer `id`: they keep their strokes,
## hearts and ball (in the run too).
func rejoin_player(old: int, id: int) -> void:
	if run:
		run.rename_player(old, id)
	if referee and not referee.rules.player(old).is_empty():
		referee.rejoin_player(old, id)
	elif referee and not referee.rules.is_finished():
		# They dropped on an earlier hole: they join this one like a late joiner.
		referee.add_player(run.entry(id, player_name(id)) if run else {"id": id, "name": player_name(id)})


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
	_players.rpc(players, join_order, in_match)
	players_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _players(list: Dictionary, order: Array, playing: bool) -> void:
	players = list
	join_order.assign(order)
	if not _accepted:
		_accepted = true
		joined_match = playing
		joined.emit()
	players_changed.emit()


# ---------------------------------------------------------------- the hall

## Go to the mead hall (the room is open, or we were let in).
func go_to_hall() -> void:
	if switch_scenes:
		_go(HALL_SCENE)


## Host: tell everyone in the hall something.
func send_notice(text: String) -> void:
	if is_host():
		_notice.rpc(text)
		noticed.emit(text)


@rpc("authority", "call_remote", "reliable")
func _notice(text: String) -> void:
	noticed.emit(text)


## Host: may something new be started for the room now?
func can_pick() -> bool:
	return is_host() and not preparing and not in_match


## Host: start a run for the whole room, as picked in the hall or the flat
## menu: campaign chapter `c` (or its practice), or 9 random holes with none.
## Hearts carry from hole to hole. False when it did not start.
func play_run(mode: String, c: ChapterDef = null, mound := false) -> bool:
	if not can_pick():
		return false
	preparing = true
	var what := "9 random holes"
	if c:
		what = c.title
	elif mound:
		what = "the barrow mound"
	send_notice("Next: %s (%s). Building it..." % [what, RunState.MODE_NAMES[mode]])
	var entries: Array = []
	for id in join_order:
		entries.append({"id": id, "name": player_name(id)})
	await RunDirector.begin(get_tree(), mode, entries, self, -1, RunState.LENGTH, c, mound).start()
	preparing = false
	if in_match:
		return true
	if active:
		RunDirector.stop(get_tree())
		send_notice("That could not be built. Pick again.")
	return false


## Host: everyone plays the single hole `h`.
func play_hole(h: HoleData) -> bool:
	if h == null or not can_pick():
		return false
	start_match(h)
	return true


# ---------------------------------------------------------------- the match

## Host: everyone plays `h` in rounds with the hole's enemies and hearts, the
## host running the referee. Players load it, then the first round starts.
## `entries`: [{id, name, hearts, max_hearts}] when hearts carry over (a run);
## default everyone in join order with full hearts. `chapter_at`: the
## connected run's hole index (-1: not a chapter).
func start_match(h: HoleData, entries: Array = [], chapter_at := -1) -> void:
	if not is_host():
		return
	hole = h
	in_match = true
	_loaded.clear()
	if entries.is_empty():
		for id in join_order:
			entries.append({"id": id, "name": player_name(id)})
	_drop_referee()
	combat = null
	referee = CombatReferee.new()
	referee.name = "Referee"
	add_child(referee)
	# Later holes of a connected run start while everyone walks over.
	referee.setup(entries, h, CombatRules.DEFAULT_HEARTS, null, Vector3.INF, chapter_at > 0 and chapter != null)
	referee.changed.connect(func(_d): _broadcast_state())
	combat = referee.rules
	state = referee.state()
	chapter_index = chapter_at if chapter_at >= 0 and chapter else -1
	var args := _begin_args()
	_begin.rpc(args[0], args[1], false)
	if chapter_at > 0 and chapter:
		hole_moved.emit(chapter_at)
	elif switch_scenes:
		_go(GAME_SCENE, true)


## What _begin carries for the hole being played: [hole JSON, chapter payload].
## A connected run sends the chapter's plan and the holes it needs (this one
## and the next, as their own JSON) instead of the world-space hole; after
## its first hole nobody changes scene.
func _begin_args() -> Array:
	if chapter_index >= 0 and chapter:
		var holes := {}
		for k in [chapter_index, chapter_index + 1]:
			if chapter.sources.has(k):
				holes[str(k)] = chapter.sources[k]
		return ["", {"layout": chapter.to_dict(), "index": chapter_index, "holes": holes}]
	return [hole.to_json(), {}]


## Host: send a late or returning player the hole the match is on.
func _send_begin(id: int) -> void:
	var args := _begin_args()
	_begin.rpc_id(id, args[0], args[1], true)


## `late`: we joined a match in progress, so load the game scene even for a
## later hole of a connected run.
@rpc("authority", "call_remote", "reliable")
func _begin(hole_json: String, payload := {}, late := false) -> void:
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
	combat = null
	state = {}
	if index > 0 and not late:
		hole_moved.emit(index)
	elif switch_scenes:
		_go(GAME_SCENE, true)


## Called by CombatPlay once this machine has the hole built.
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
		_broadcast_state()   # a late loader still gets the state
	else:
		_maybe_start()


func _maybe_start() -> void:
	if referee == null or referee.rules.phase != CombatRules.PHASE_WAITING:
		return
	for id in join_order:
		if not _loaded.has(id):
			return
	referee.start()   # its changed signal broadcasts


## Host: send the match state (and the run, if any) to everyone again.
func broadcast_state() -> void:
	if is_host() and referee:
		_broadcast_state()


func _broadcast_state() -> void:
	var d := referee.state()
	if run:
		d["run"] = run.to_dict()
	d["clock"] = Engine.get_physics_frames() - MovingPart.clock_origin
	_state.rpc(d)
	state = d
	state_changed.emit(d)


@rpc("authority", "call_remote", "reliable")
func _state(d: Dictionary) -> void:
	combat = CombatRules.from_dict(d)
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
		referee.shot_started(my_id(), shot_no)


@rpc("any_peer", "call_remote", "reliable")
func _shot_start(shot_no: int, speed: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	if referee:
		referee.shot_started(id, shot_no)
	if _may_stream(id):
		shot_started.emit(id, shot_no, speed)


## Whose ball samples to accept: anyone still in the match (everyone putts at once).
func _may_stream(id: int) -> bool:
	if combat == null:
		return false
	var p := combat.player(id)
	return not p.is_empty() and not p.gone


## Shooter: one ball sample (unreliable: a lost one is just skipped).
## `hidden`: the ball is inside a hidden pipe (watchers hide it too).
func send_ball(t: float, pos: Vector3, rot: Quaternion, hidden := false) -> void:
	if linked():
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
	var length := PutterModel.length_of(club) if club.has_node("Shaft") else PutterModel.LENGTH
	if linked():
		_club.rpc(club.global_transform, club.visible, length)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _club(xf: Transform3D, shown: bool, length: float) -> void:
	club_pose.emit(multiplayer.get_remote_sender_id(), xf, shown, length)


## Our ghost body's pose for the others (see avatar_pose).
func send_avatar(pos: Vector3, yaw: float) -> void:
	if linked():
		_avatar.rpc(pos, yaw)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _avatar(pos: Vector3, yaw: float) -> void:
	avatar_pose.emit(multiplayer.get_remote_sender_id(), pos, yaw)


## We picked a new ghost look (GhostLook.set_current): the host updates the
## player list and sends it to everyone.
func send_look(look: Dictionary) -> void:
	if not active:
		return
	if is_host():
		_set_look(my_id(), look)
	else:
		_look_rpc.rpc_id(1, look)


@rpc("any_peer", "call_remote", "reliable")
func _look_rpc(look: Dictionary) -> void:
	if is_host():
		_set_look(multiplayer.get_remote_sender_id(), look)


func _set_look(id: int, look: Dictionary) -> void:
	if not players.has(id):
		return
	players[id].look = GhostLook.clean(look)
	_send_players()


## We reached our ball on this hole (connected runs: the last-golfer timer
## waits for walkers; see CombatReferee.walk_grace).
func report_arrived() -> void:
	if not active:
		return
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
func report_combat_shot(round_no: int, pos: Vector3, holed: bool, falls: int, knocked: Array, trapped: int) -> void:
	if is_host():
		_on_combat_shot(1, round_no, pos, holed, falls, knocked, trapped)
	else:
		_combat_shot_rpc.rpc_id(1, round_no, pos, holed, falls, knocked, trapped)


@rpc("any_peer", "call_remote", "reliable")
func _combat_shot_rpc(round_no: int, pos: Vector3, holed: bool, falls: int, knocked: Array, trapped: int) -> void:
	if is_host():
		_on_combat_shot(multiplayer.get_remote_sender_id(), round_no, pos, holed, falls, knocked, trapped)


func _on_combat_shot(id: int, round_no: int, pos: Vector3, holed: bool, falls: int, knocked: Array, trapped: int) -> void:
	if referee:
		referee.shot_done(id, round_no, pos, holed, falls, knocked, trapped)


## Combat shooter: our ball got stuck and went back, so the stroke is void.
func report_combat_void(round_no: int, falls: int, knocked: Array, trapped: int) -> void:
	if is_host():
		_on_combat_void(1, round_no, falls, knocked, trapped)
	else:
		_combat_void_rpc.rpc_id(1, round_no, falls, knocked, trapped)


@rpc("any_peer", "call_remote", "reliable")
func _combat_void_rpc(round_no: int, falls: int, knocked: Array, trapped: int) -> void:
	if is_host():
		_on_combat_void(multiplayer.get_remote_sender_id(), round_no, falls, knocked, trapped)


func _on_combat_void(id: int, round_no: int, falls: int, knocked: Array, trapped: int) -> void:
	if referee:
		referee.shot_void(id, round_no, falls, knocked, trapped)


## Combat shooter: our ball just tipped a cutout (everyone animates it now).
func send_knock(enemy_id: int) -> void:
	_knock.rpc(enemy_id)


@rpc("any_peer", "call_remote", "reliable")
func _knock(enemy_id: int) -> void:
	knock_seen.emit(multiplayer.get_remote_sender_id(), enemy_id)


## Host: everyone goes back to the mead hall (connection kept).
func back_to_hall() -> void:
	if not is_host():
		return
	_to_hall.rpc()
	_to_hall_local()


@rpc("authority", "call_remote", "reliable")
func _to_hall() -> void:
	_to_hall_local()


func _to_hall_local() -> void:
	in_match = false
	preparing = false
	combat = null
	_drop_referee()
	state = {}
	_loaded.clear()
	_dropped.clear()
	_end_run()
	go_to_hall()


func _go(path: String, reload := false) -> void:
	var tree := get_tree()
	var cur := tree.current_scene
	# In VR the view fades to black over the change (VRFade).
	if reload and cur and cur.scene_file_path == path:
		VRFade.change(tree, func(): tree.reload_current_scene.call_deferred())   # play it again
		return
	VRFade.change(tree, func(): tree.change_scene_to_file.call_deferred(path))


## The player's control help, adapted to a match (no resets, M leaves).
static func adapt_help(help: String) -> String:
	return help.replace("R  reset the ball\n", "").replace("M  hole menu", "M  leave the game")
