extends SceneTree
## Online (EOS) smoke test with real credentials (eos_credentials.cfg), through
## NetSession like the lobby. Not in the test suite: it goes on the internet.
##   godot --headless --path . -s res://tools/eos_smoke.gd -- --host [--room=GOLF42]
##       host online, print the room name, wait up to 120 s for a guest to say hello
##   godot --headless --path . -s res://tools/eos_smoke.gd -- --join=GOLF42 --eos-new-user
##       join by room name (--eos-new-user: a second copy on the same PC)

## Sizes the host sends after hello (a hole JSON is tens of KB).
const BIG: Array[int] = [500, 1100, 1300, 5000, 60000]
var _t0 := 0


func _initialize() -> void:
	_run.call_deferred()


func _say(t: String) -> void:
	print("[%5.1fs] %s" % [(Time.get_ticks_msec() - _t0) / 1000.0, t])


func _run() -> void:
	_t0 = Time.get_ticks_msec()
	var s := NetSession.instance(self)
	s.switch_scenes = false
	var join_code := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--join="):
			join_code = a.trim_prefix("--join=")
	if join_code != "":
		var err: String = await s.join_async(join_code, "Guest")
		_say("join_async -> '%s'" % err)
		var sizes: Array[int] = []
		(root.multiplayer as SceneMultiplayer).peer_packet.connect(func(_id, data): sizes.append(data.size()))
		var ok := err == "" and await _wait(func(): return s.players.size() >= 2, 30.0)
		_say("in the host's lobby: %s, players %s" % [ok, s.players])
		var got_big := await _wait(func(): return sizes.size() >= BIG.size(), 15.0)
		_say("big messages from the host arrived: %s %s" % [got_big, sizes])
		ok = ok and got_big
		await _wait(func(): return false, 2.0)
		s.leave()
		await _wait(func(): return false, 2.0)
		quit(0 if ok else 1)
		return
	var room := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--room="):
			room = a.trim_prefix("--room=")
	var e: String = await s.host_async(room, "Host")
	_say("host_async -> '%s' code=%s" % [e, s.transport.join_code() if s.transport else ""])
	if e != "":
		quit(1)
		return
	var got := await _wait(func(): return s.players.size() >= 2, 120.0)
	_say("guest said hello: %s, players %s" % [got, s.players])
	# A hole's JSON is tens of KB: check big reliable messages get through.
	await _wait(func(): return false, 1.0)
	for n in BIG:
		var data := PackedByteArray()
		data.resize(n)
		(root.multiplayer as SceneMultiplayer).send_bytes(data, 0, MultiplayerPeer.TRANSFER_MODE_RELIABLE)
		_say("sent %d bytes" % n)
	await _wait(func(): return false, 3.0)
	s.leave()
	await _wait(func(): return false, 2.0)
	quit(0 if got else 1)


func _wait(cond: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return cond.call()
