extends SceneTree
## The hole card instead of text over the flag (Casey, 2026-12-20):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_hole_card.gd
## No label floats over the cup and no hole name shows. Desktop: the card top
## left (hole number, par, strokes, hearts, what clears the hole). VR: the
## same card on the off-hand wrist, shown only while you look at it; the end
## of a run puts the scoreboard on a panel in front of you.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_card()
	await _test_card_height()
	await _test_desktop()
	await _test_clear_lines()
	_test_wrist_maths()
	await _test_vr()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _game(h: HoleData) -> Node:
	var game: Node = load("res://main.tscn").instantiate()
	game.hole_data = h
	root.add_child(game)
	current_scene = game
	for i in 5:
		await physics_frame
	return game


func _free(game: Node) -> void:
	game.queue_free()
	await process_frame


func _test_card() -> void:
	var c := HoleCard.new()
	c.show_info({"hole": "3", "hole_sub": "of 9", "par": 4, "strokes": 2, "hearts": "♥♥", "clear": "Cup sealed", "clear_kind": "sealed", "lines": ["Enemy phase!"]})
	var t := c.plain_text()
	_check(t.begins_with("Hole 3 of 9  Par 4  Strokes 2") and t.contains("Cup sealed") and t.contains("Enemy phase!"), "the card holds number, par, strokes, clear line and status (%s)" % t.replace("\n", " | "))
	c.show_info({"par": -1, "strokes": 5})
	_check(c.plain_text() == "Strokes 5", "no number or par (a boss hole off a run): strokes only")
	c.free()


## The card grows by one line for one line, also the first time the status
## lines show (found 2026-12-28: the first "Enemy phase!" on a hole tripled it).
func _test_card_height() -> void:
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var c := HoleCard.new()
	layer.add_child(c)
	var info := {"hole": "6", "hole_sub": "of 18", "par": 4, "strokes": 2, "hearts": "♥♥♥",
			"clear": "Defeat all enemies or hole out (4 left)", "clear_kind": "either", "lines": []}
	c.show_info(info)
	await process_frame
	await process_frame
	var bare := c.size.y
	info.lines = ["Enemy phase!"]
	c.show_info(info)
	var tallest := 0.0
	for i in 4:
		await process_frame
		tallest = maxf(tallest, c.size.y)
	_check(tallest > bare and tallest < bare + 40.0, "the first status line makes the card one line taller, not more (%d to %d px)" % [bare, tallest])
	info.lines = []
	c.show_info(info)
	await process_frame
	await process_frame
	_check(is_equal_approx(c.size.y, bare), "and it shrinks back when the line goes")
	layer.queue_free()
	await process_frame


func _test_desktop() -> void:
	var h := HoleData.load_json("res://holes/test_hole.json")
	var game: Node = await _game(h)
	var labels: Array = game.find_children("*", "Label3D", false, false)
	_check(labels.is_empty(), "no text floats over the flag")
	_check(game.hud_card != null and game.hud_card.is_visible_in_tree(), "desktop: the hole card shows")
	var t: String = game.hud_card.plain_text()
	_check(t.contains("Par %d" % h.par) and t.contains("Strokes 0") and not t.contains(h.hole_name), "it shows par and strokes, not the hole's name (%s)" % t.replace("\n", " | "))
	_check(not game.glance_text().contains(h.hole_name), "the glance text has no hole name either")
	game.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(0.3))
	_check(game.hud_card.plain_text().contains("Strokes 1"), "a putt counts on the card")
	game.is_holed = true
	_check(game._plain_glance().contains("1 stroke (par"), "a hole in one is one stroke, not \"1 strokes\" (%s)" % game._plain_glance())
	game.strokes = 2
	_check(game._plain_glance().contains("2 strokes (par"), "and two are strokes")
	game.is_holed = false
	await _free(game)


func _with_slime(clear: String) -> HoleData:
	var h := HoleData.load_json("res://holes/test_hole.json")
	h.objects.append(CombatRules.enemy_object({"kind": CombatRules.SLIME, "pos": Vector3(-0.7, 0, -4.5), "r": 0}))
	h.clear = clear
	return h


func _test_clear_lines() -> void:
	var game: Node = await _game(HoleData.load_json("res://holes/test_hole.json"))
	var info: Dictionary = game.hud_info()
	_check(info.clear == "" and info.hearts == CombatPlay.hearts_text(3, 3), "no enemies: no clear line, the hearts show")
	await _free(game)
	for c in [["hole_out", "hole_out", "won't"], ["either", "either", "or hole out"], ["sealed", "sealed", "Cup sealed: defeat all"]]:
		game = await _game(_with_slime(c[0]))
		info = game.hud_info()
		_check(info.clear_kind == c[1] and String(info.clear).contains(c[2]) and String(info.clear).contains("1 left") == (c[0] != "hole_out"),
				"%s hole: the card says what clears it (%s)" % [c[0], info.clear])
		_check(not "Cup sealed: knock" in "\n".join(PackedStringArray(info.lines)), "%s: the old sealed line is not repeated below" % c[0])
		if c[0] == "sealed":
			for e in game.combat.rules.enemies:
				e.alive = false
			info = game.hud_info()
			_check(info.clear_kind == "open" and String(info.clear).contains("Cup open"), "sealed: once every enemy is down it says the cup is open")
		await _free(game)


func _test_wrist_maths() -> void:
	# Eyes at 1.6 m looking ahead; the off hand raised in front of them, in
	# any orientation (Casey couldn't find the side the first version needed).
	var eyes := Transform3D(Basis(), Vector3(0, 1.6, 0))
	for basis in [Basis(), Basis(Vector3.UP, 1.4), Basis(Vector3.FORWARD, 2.5), Basis(Vector3.RIGHT, -1.2)]:
		var hand := Transform3D(basis, Vector3(0.05, 1.45, -0.35))
		var card := WristCard.wrist_transform(hand, eyes.looking_at(hand.origin, Vector3.UP))
		var to_eyes := (eyes.origin - card.origin).normalized()
		_check(card.basis.z.dot(to_eyes) > 0.999 and card.basis.y.dot(Vector3.UP) > 0.7,
				"the card faces the eyes, upright, however the hand is turned (%s)" % basis.get_euler())
		_check(WristCard.is_looked_at(card.origin, eyes.looking_at(card.origin, Vector3.UP)), "looking at the raised hand shows it")
	var raised := Vector3(0.05, 1.5, -0.4)
	_check(not WristCard.is_looked_at(raised, eyes.looking_at(Vector3(2, 1.6, -0.4), Vector3.UP)), "looking elsewhere: hidden")
	var hip := Vector3(-0.2, 0.85, -0.25)
	_check(not WristCard.is_looked_at(hip, eyes.looking_at(hip, Vector3.UP)), "the hand down by the hip (putting): hidden even when looked at")
	var far := Vector3(0, 1.5, -1.2)
	_check(not WristCard.is_looked_at(far, eyes.looking_at(far, Vector3.UP)), "too far off: hidden")


func _test_vr() -> void:
	var game: Node = await _game(_with_slime("either"))
	var vr: Node = load("res://scripts/vr_player.gd").new()
	vr.game = game
	game.add_child(vr)
	await physics_frame
	game.player = vr
	game._refresh_hud()
	var w: WristCard = vr.wrist
	_check(w != null and w.card.plain_text().contains("Par") and w.card.plain_text().contains("or hole out"), "VR: the wrist card has par, strokes and the clear line (%s)" % w.card.plain_text().replace("\n", " | "))
	for i in 10:
		await process_frame
	_check(not w.visible and w.panel.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "not looked at: hidden and not drawn")
	# Put the off (left) hand up in front of the eyes and look at it.
	var eyes: Transform3D = vr.camera.global_transform
	var hand := Transform3D(Basis(Vector3.UP, -PI / 2.0), eyes.origin + Vector3(0, -0.15, -0.35))
	var look := Transform3D(Basis(), eyes.origin).looking_at(hand.origin, Vector3.UP)
	w.follow(hand, look, 1.0 / 60.0)
	_check(not w.visible, "not the first frame: a glance past the hand doesn't flash it")
	for i in 30:
		w.follow(hand, look, 1.0 / 60.0)
	_check(WristCard.is_looked_at(w.global_position, look) and w.visible and w.shown == 1.0 and w.panel.viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
			"looking at the wrist fades the card in")
	for i in 30:
		w.follow(hand, look, 1.0 / 60.0, true)
	_check(not w.visible, "the menu open hides it")
	# The putter hand raised and looked at instead (the club held up).
	var low := Transform3D(Basis(), eyes.origin + Vector3(-0.2, -0.8, -0.2))
	for i in 40:
		w.follow_hands([low, hand], look, 1.0 / 60.0)
	_check(w.hand_index == 1 and w.visible and w.shown == 1.0, "holding the club up by the eyes shows it at the grip")
	for i in 40:
		w.follow_hands([low, low], look, 1.0 / 60.0)
	_check(not w.visible, "both hands down: hidden")
	_check(w.panel.body.collision_layer == 0, "the pointer passes through it")
	var run := RunState.new()
	run.setup("normal", [{"id": 1, "name": "You"}], 1, 2)
	vr.show_run_over(run, "The run is over.  A: back to the hole menu")
	_check(vr.run_board != null and vr.run_board.is_inside_tree() and vr.run_board.find_child("RunScoreboard", true, false) != null,
			"the end of a run puts the scoreboard on a panel in front of you")
	await _free(game)
