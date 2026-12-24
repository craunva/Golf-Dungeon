extends SceneTree
## The music (scripts/game_music.gd):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_music.gd
## Every track loops and its layers are the same length and stay in step, each
## place asks for its tune, the combat layer follows the enemies, a boss's
## layers follow its stages, and tunes fade across without starting over.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	GameSound.settings_path = "user://test_music_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSound.settings_path))
	_test_files()
	_test_step()
	_test_boss()
	await _test_game()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSound.settings_path))
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _tracks() -> Array:
	var out := [GameMusic.HUB_TRACK, GameMusic.DEFAULT_TRACK]
	for t in GameMusic.THEME_TRACKS.values():
		if not t in out:
			out.append(t)
	for t in GameMusic.BOSS_TRACKS.values():
		if not t in out and not GameMusic.files(t).is_empty():
			out.append(t)   # a boss's tune may not be made yet
	return out


func _test_files() -> void:
	var missing := []
	var bad := []
	for t in _tracks():
		var paths := GameMusic.files(t)
		if paths.is_empty():
			missing.append(t)
			continue
		var long: float = load(paths[0]).get_length()
		for p in paths:
			var st := load(p) as AudioStreamOggVorbis
			if st == null or not st.loop or absf(st.get_length() - long) > 0.0005:
				bad.append(p)
	_check(missing.is_empty(), "every place has its tune (missing: %s)" % [missing])
	_check(bad.is_empty(), "every layer loops and is as long as its calm one (%s)" % [bad])


## Mixes a track across its loop point: the layers together must equal each on
## its own, added up, or they have slipped apart.
func _test_step() -> void:
	var a: AudioStream = load(GameMusic.DIR + "mead_hall_calm.ogg")
	var b: AudioStream = load(GameMusic.DIR + "mead_hall_combat.ogg")
	var both := _mix(GameMusic.make_stream([a, b] as Array[AudioStream]), a.get_length() - 0.5)
	var one := _mix(a, a.get_length() - 0.5)
	var two := _mix(b, a.get_length() - 0.5)
	var worst := 0.0
	var loud := 0.0
	for i in both.size():
		worst = maxf(worst, (both[i] - one[i] - two[i]).length())
		loud = maxf(loud, both[i].length())
	_check(loud > 0.01 and worst < 0.001, "calm and combat stay in step over the loop (off by %.5f, peak %.3f)" % [worst, loud])


func _mix(st: AudioStream, from: float) -> PackedVector2Array:
	var pb := st.instantiate_playback()
	pb.start(from)
	var out := PackedVector2Array()
	for i in 100:
		out.append_array(pb.mix_audio(1.0, 512))
	return out


## Just enough of main.gd for GameMusic.wanted.
class FakeGame extends Node:
	var practice := false
	var theme: HoleTheme
	var combat: CombatPlay
	func take_putt() -> void:
		pass


func _test_boss() -> void:
	var g := FakeGame.new()
	g.theme = HoleTheme.get_theme("dungeon")
	g.combat = CombatPlay.new()
	_check(GameMusic.wanted(g).is_empty(), "no change while the hole's rules are on their way")
	var fight := BossFight.new()
	g.combat.rules = fight
	_check(GameMusic.wanted(g) == {"track": "barrow", "over": []}, "the chapter's tune until the golfer reaches the boss's tee")
	g.combat.arrived_sent = true
	var own := not GameMusic.files("mound_king").is_empty()
	var w := GameMusic.wanted(g)
	if own:
		_check(w.track == "mound_king" and w.over == [0.0, 0.0], "the Mound-King's tune, calm in stage 1")
		fight.stage = 2
		_check(GameMusic.wanted(g).over == [1.0, 0.0], "stage 2 adds a layer")
		fight.stage = 3
		_check(GameMusic.wanted(g).over == [1.0, 1.0], "stage 3 adds the last")
	else:
		_check(w.track == "barrow" and w.over == [1.0], "no boss tune yet: the chapter's, combat layer up")
	fight.defeated = true
	_check((GameMusic.wanted(g).over as Array).is_empty(), "calm once the boss has fallen")
	var prank := PrankFight.new()
	var stages := []
	prank.waves = 3
	for i in 3:
		prank.wave = i + 1
		stages.append(GameMusic.boss_stage(prank))
	prank.waves = 1
	prank.wave = 1
	stages.append(GameMusic.boss_stage(prank))
	_check(stages == [1, 2, 3, 1], "the prank pile's waves count as stages (%s)" % [stages])
	g.combat.free()
	g.free()


func _test_game() -> void:
	_check(GameMusic.ensure(self) == null, "headless runs are silent")
	GameMusic.headless_too = true
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_path = "res://holes/combat_puzzle.json"
	root.add_child(main)
	current_scene = main
	await _frames(60)
	var m := GameMusic.current(self)
	_check(m != null and m.get_parent() == root and m == GameMusic.ensure(self), "one music node beside the scenes")
	if m == null:
		return
	await _until(func(): return m.level >= 1.0)
	_check(m.track == "barrow" and m.player.playing and m.player.bus == "Music", "a dungeon hole plays the Barrow's tune (%s)" % m.track)
	await _until(func(): return m.over[0] > 0.5)
	_check(m.over[0] > 0.5, "enemies standing: the combat layer is up (%.2f)" % m.over[0])
	for e in main.combat.rules.enemies:
		e.alive = false
	await _until(func(): return m.over[0] <= 0.0)
	_check(m.over[0] <= 0.0 and m.level >= 1.0, "enemies beaten: back to the calm tune")
	# The next scene is another hole of the same place: the tune plays on.
	var was := m.player.stream
	var next: Node = load("res://main.tscn").instantiate()
	next.hole_path = "res://holes/crypt_sampler.json"
	root.add_child(next)
	current_scene = next
	main.queue_free()
	await _frames(90)
	_check(m.player.stream == was and m.level >= 1.0, "the next hole keeps the tune going")
	# A menu: the hall's tune, after the old one has faded out.
	var menu := Node.new()
	root.add_child(menu)
	current_scene = menu
	next.queue_free()
	await _until(func(): return m.want == "mead_hall")
	_check(m.track == "barrow", "the old tune fades out first")
	await _until(func(): return m.track == "mead_hall" and m.level >= 1.0)
	_check(m.track == "mead_hall" and m.level >= 1.0 and m.player.playing, "then the hall's fades in")
	_check(absf(m.player.volume_db - GameMusic.MUSIC_DB) < 0.1, "at its full volume (%.1f dB)" % m.player.volume_db)
	m.player.stop()
	m.queue_free()
	menu.queue_free()
	await _frames(3)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## Waits (at most 12 s of game time) for `done`.
func _until(done: Callable) -> void:
	for i in 1080:
		if done.call():
			return
		await process_frame
