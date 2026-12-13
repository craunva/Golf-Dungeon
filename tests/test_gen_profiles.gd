extends SceneTree
## Generator profiles (Casey, 2026-12-13), a content suite (slow, about 80 s:
## run with -Content or by name when generator code changes):
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_gen_profiles.gd
## Profiles load from chapter files and change what the walk lays (the new
## kinds only show up when a profile turns them on); the default profile is
## the generator as before; generated combat holes are sealed or clear on
## knockdown. Sealed cups in play and co-op scaling: test_sealed_cup.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_profile_parse()
	_test_default_unchanged()
	_test_new_kinds()
	_test_profiles_differ()
	_test_sealed_generated()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_profile_parse() -> void:
	var d := HoleGenerator.profile_from(null)
	_check(d.name == "classic" and float(d.features.bumpy) == 0.0 and float(d.rooms.bank) == 0.0,
			"no profile: the default, with the new kinds off")
	var inline := HoleGenerator.profile_from({"features": {"bumpy": 3, "rock": 99}, "rooms_extra": 9, "cup_v": -1, "nonsense": 1})
	_check(float(inline.features.bumpy) == 3.0 and float(inline.features.rock) == 20.0 and float(inline.features.lane_walls) == 0.0,
			"inline keys go over the default one level deep, numbers clamped")
	_check(int(inline.rooms_extra) == 3 and float(inline.cup_v) == 0.0 and not inline.has("nonsense"), "and unknown keys are ignored")
	var file := HoleGenerator.profile_from("rolling_barrow")
	_check(file.name == "rolling_barrow" and float(file.features.bumpy) > 0.0 and float(file.turns.curve) > float(file.turns.corner),
			"a profile file by name (chapters/profiles)")
	var c := ChapterDef.load_file("res://chapters/chapter_1.json")
	_check(c != null and c.generator.name == "rolling_barrow", "chapter 1 names its profile")
	var rs := RunState.new()
	rs.setup_chapter(c, "normal", [{"id": 1, "name": "A"}, {"id": 2, "name": "B"}], 5)
	var o := rs.gen_options()
	_check(o.profile.name == "rolling_barrow" and o.players == 2, "a chapter run hands the generator its profile and party size")
	_check(c.subset(2).generator.name == "rolling_barrow", "the chapter map's test copy keeps it")


func _test_default_unchanged() -> void:
	var same := true
	for s in [3, 11]:
		var a := HoleGenerator.generate(3, s, 60)
		var b := HoleGenerator.generate(3, s, 60, -1.0, null, false, {"profile": "classic", "players": 1})
		same = same and a != null and b != null and JSON.stringify(a.to_dict()) == JSON.stringify(b.to_dict())
	_check(same, "the default profile makes the same holes as no profile")


## Count features over a few holes made with `prof`.
func _tally(prof: Variant, d: int, seeds: Array) -> Dictionary:
	var out := {"holes": 0}
	for s in seeds:
		var h := HoleGenerator.generate(d, s, 120, 0.0, null, false, {"profile": prof})
		if h == null:
			continue
		out.holes += 1
		for f in h.get_meta("generator").features:
			out[f] = int(out.get(f, 0)) + 1
		for t in h.tiles:
			out["tile:" + t.t] = int(out.get("tile:" + t.t, 0)) + 1
		for ob in h.objects:
			out["obj:" + ob.type] = int(out.get("obj:" + ob.type, 0)) + 1
	return out


func _test_new_kinds() -> void:
	# Each new kind, pushed hard, makes holes that pass the validator and planner.
	var cases := [
		["bumpy stretch", {"features": {"bumpy": 20.0}}, "bumpy"],
		["lane walls", {"features": {"lane_walls": 20.0}}, "lane_walls"],
		["floor hazard", {"features": {"hazard": 20.0}}, "hazard"],
		["bank room", {"rooms": {"bank": 20.0}, "moves": {"room": 5.0}}, "room_bank"],
		["curved wall room", {"rooms": {"curve": 20.0}, "moves": {"room": 5.0}}, "room_curve"],
		["bobsled turn", {"rooms": {"bobsled": 20.0}, "moves": {"room": 5.0}}, "room_bobsled"],
		["bumpy room", {"rooms": {"bumpy": 20.0}, "moves": {"room": 5.0}}, "room_bumpy"],
	]
	for cs in cases:
		var t := _tally(cs[1], 3, [1, 2, 3, 4])
		_check(int(t.holes) >= 3 and int(t.get(cs[2], 0)) >= 2, "%s: holes made with it (%d holes, %d laid)" % [cs[0], int(t.holes), int(t.get(cs[2], 0))])
	var diag := _tally({"turns": {"diagonal": 20.0}}, 2, [1, 2, 3, 4])
	_check(int(diag.get("tile:diagonal", 0)) >= 2, "diagonal bank corners (%d)" % int(diag.get("tile:diagonal", 0)))
	var bob := HoleGenerator.generate(3, 1, 120, 0.0, null, false, {"profile": {"rooms": {"bobsled": 20.0}, "moves": {"room": 5.0}, "bobsled_bank": 1.0}})
	var banked := bob != null and bob.objects.any(func(o): return CurveWall.is_wall(o) and CurveWall.bank_side(o) != 0)
	_check(banked, "a bobsled wall can be banked")


func _test_profiles_differ() -> void:
	var seeds := range(1, 9)
	var plain := _tally(null, 3, seeds)
	var barrow := _tally("rolling_barrow", 3, seeds)
	var banks := _tally("bank_shots", 3, seeds)
	var new_kinds := ["bumpy", "lane_walls", "hazard", "room_bank", "room_curve", "room_bobsled", "room_bumpy", "tile:diagonal"]
	_check(new_kinds.all(func(k): return not plain.has(k)), "default holes have none of the new kinds")
	var round_walls := int(barrow.get("bumpy", 0)) + int(barrow.get("room_curve", 0)) + int(barrow.get("room_bobsled", 0)) + int(barrow.get("room_bumpy", 0))
	_check(round_walls >= 4 and int(barrow.get("tile:curve", 0)) > int(barrow.get("tile:corner", 0)),
			"rolling barrow: bumpy greens and curved walls (%d), curves over corners" % round_walls)
	var angled := int(banks.get("lane_walls", 0)) + int(banks.get("room_bank", 0)) + int(banks.get("tile:diagonal", 0))
	_check(angled >= 4 and int(banks.get("bumpy", 0)) == 0, "bank shots: angled pieces (%d) and no bumpy stretches" % angled)


func _test_sealed_generated() -> void:
	var sealed := 0
	var either := 0
	var parity := true
	for s in range(1, 13):
		var h := HoleGenerator.generate(3, s, 120, 0.8, null, false, {"profile": {"combat": {"focus": 20.0, "sealed": 0.5}}})
		if h == null:
			continue
		var m: Dictionary = h.get_meta("generator")
		if h.clear == "sealed":
			sealed += 1
			parity = parity and h.par >= HoleGenerator.par_for(int(m.planned_shots)) and h.par <= 5
		elif h.clear == "either":
			either += 1
	_check(sealed >= 2 and either >= 2, "combat holes are sealed or clear-on-knockdown (%d sealed, %d either)" % [sealed, either])
	_check(parity, "a sealed hole's par allows for the enemies (still 5 at most)")
