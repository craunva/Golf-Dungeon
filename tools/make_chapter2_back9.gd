extends SceneTree
## Writes first drafts of Chapter 2's nine handcrafted holes (10-18, "the
## living fleet, then the sky-harbour") into res://holes/fleet, and checks
## them. Same switches as tools/make_bonus_deep.gd:
##   godot --headless --fixed-fps 90 --path . -s res://tools/make_chapter2_back9.gd
##   ... -- --only=10,14    only these holes      ... -- --bot   the physics bot plays each
## Running it again overwrites hand edits to these holes.
##
## These are Claude's first drafts (2026-12-21), sized to the decks of
## scenery/courses/sky_fleet.tscn (tools/make_sky_fleet.gd) so the course can
## be walked and played end to end; Casey designs the real ones round the
## scenery. Each takes one idea from the plan doc's terrain list: wind lanes,
## open rails, a mast to play round, oars as moving parts, the reef's enemies.
##
## The arc: 10 Cast Off, the plan's own deck hole: a gust towards an open
## rail, round the mast, a second gust on the narrow run (par 3); 11
## Crosswind, an S with a gust on each leg blowing off its open side (3); 12
## the knarr's Cargo Deck, a wide floor of crates with the deckhand rolling
## barrels down it (3); 13 Fair Wind, Foul Wind, a tail wind to ride and a
## head wind to punch through (3); 14 Two Lanes past the mast, the short one
## windy and open, the long one safe and slow (3); 15 the Oar Bank, three
## oars sweeping the lane (3); 16 the Flagship, up two decks past oarsmen and
## a raven (4); 17 the Long Pier, two crosswinds over open water (4); 18 the
## Eagle's Field, a stand-in green until the Wind-Eagle fight is designed (3).
##
## A ship's mast (FleetCourse._mast) stands on the free centreline cell
## nearest amidships, so a hole says where its mast goes by leaving that cell
## out (10, 12, 14, 16); a hole that fills the centreline gets it past an end.

const DIR := "res://holes/fleet"
const C1 := preload("res://tools/make_chapter1.gd")
const WindLab := preload("res://tools/make_wind_lab.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: PackedStringArray = []
	var flags := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",", false)
		elif a.begins_with("--"):
			flags[a.trim_prefix("--")] = true
	var holes := make_all()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	for n in holes:
		if not only.is_empty() and not str(n) in only:
			continue
		var h: HoleData = holes[n]
		var rep := HoleValidator.check(h, false)
		var strict := HoleValidator.check(h, true)
		var err := h.save_json(path_of(h))
		print("%d %s: par %d, saved %s, valid %s %s, strict notes %s %s" % [n, h.hole_name, h.par, error_string(err), rep.ok, rep.errors, strict.errors, strict.warnings])
	for n in holes:
		if not only.is_empty() and not str(n) in only:
			continue
		var h: HoleData = holes[n]
		if flags.has("bot"):
			var old := HoleBot.speed_up(8)
			var bot := HoleBot.new()
			root.add_child(bot)
			var res: Dictionary = await bot.play(h, h.par + 3)
			bot.queue_free()
			HoleBot.restore(old)
			var line := ""
			for s in res.shots:
				line += " (%.1f,%.1f)@%.1f%s" % [s.rest.x, s.rest.z, s.speed, " FELL" if s.fell else ""]
			print("  bot %d: %s in %d, par %d %s |%s" % [n, "holed" if res.ok else "FAILED", res.strokes, h.par, res.reason, line])
	quit(0)


static func path_of(h: HoleData) -> String:
	return "%s/%s.json" % [DIR, h.id.replace("-", "_")]


static func make_all() -> Dictionary:
	return {10: cast_off(), 11: crosswind(), 12: cargo_deck(), 13: fair_and_foul(), 14: two_lanes(),
			15: oar_bank(), 16: flagship(), 17: long_pier(), 18: eagles_field()}


# --- Helpers (chapter 1's, with the fleet theme) --------------------------------

static func _new(id: String, title: String, par: int) -> HoleEdit:
	var ed: HoleEdit = C1._new(id, title, par)
	ed.hole.theme = "fleet"
	ed.hole.enclosure = "open_sky"
	ed.hole.scenery = ""
	ed.hole.author = "Claude for Casey (first draft)"
	return ed


static func _tile(ed: HoleEdit, t: String, x: int, z: int, y := 0, r := 0) -> void:
	C1._tile(ed, t, x, z, y, r)


static func _room(ed: HoleEdit, x0: int, x1: int, z0: int, z1: int, y := 0) -> void:
	C1._room(ed, x0, x1, z0, z1, y)


static func _obj(ed: HoleEdit, type: String, xz: Vector2, r := 0.0, params := {}) -> int:
	return C1._obj(ed, type, xz, r, params)


## A wind lane (hole metres): its middle, [across, along] size and the way it
## blows (0 north, 90 west, 180 south, 270 east).
static func _wind(ed: HoleEdit, mid: Vector2, size: Vector2, r: int, more := {}, y := 0) -> void:
	WindLab.add_wind(ed.hole, mid, size, r, more)
	ed.hole.objects[-1].y = y


## No rail on side `d` ("n", "e", "s", "w") of these cells: [[x, z], ...].
static func _open(ed: HoleEdit, cells: Array, d: String, y := 0) -> void:
	for c in cells:
		ed.hole.add_open_edge(int(c[0]), y, int(c[1]), d)


static func _cup(ed: HoleEdit, x: int, z: int, y := 0) -> void:
	ed.erase_at(Vector2i(x, z))
	_tile(ed, "room_cup", x, z, y)


static func _finish(ed: HoleEdit) -> HoleData:
	return C1._finish(ed)


# --- 10. Cast Off (par 3): the plan doc's deck hole -----------------------------
## Tee on the afterdeck. A gust blows across the first room towards an open
## east rail; the room runs both sides of the mast; a second gust crosses the
## narrow run forward, and the cup is on the foredeck.
static func cast_off() -> HoleData:
	var ed := _new("c2-10-cast-off", "Cast Off", 3)
	_tile(ed, "tee", 0, 0)
	_room(ed, -1, 1, -1, -5)
	ed.erase_at(Vector2i(0, -3))   # the mast
	for z in [-6, -7, -8]:
		_tile(ed, "straight", 0, z)
	_room(ed, -1, 1, -9, -10)
	_cup(ed, 0, -10)
	_wind(ed, Vector2(0, -3.0), Vector2(2.5, 6.0), 270)
	_open(ed, [[1, -1], [1, -2]], "e")
	_wind(ed, Vector2(0, -14.0), Vector2(3.0, 2.0), 90)
	_open(ed, [[0, -7]], "w")
	_obj(ed, "barrel", Vector2(-2.3, -9.3), 0, {"radius": 0.15})
	_obj(ed, "crate", Vector2(2.4, -17.4))
	return _finish(ed)


# --- 11. Crosswind (par 3): an S, each leg with a gust off its open side --------
static func crosswind() -> HoleData:
	var ed := _new("c2-11-crosswind", "Crosswind", 3)
	_tile(ed, "tee", 0, 0)
	_room(ed, -1, 0, -1, -4)
	_room(ed, -1, 1, -5, -5)
	_room(ed, 0, 1, -6, -10)
	_cup(ed, 1, -10)
	_wind(ed, Vector2(-1.0, -5.0), Vector2(3.0, 4.0), 90)
	_open(ed, [[-1, -2], [-1, -3]], "w")
	_wind(ed, Vector2(1.0, -15.0), Vector2(3.0, 4.0), 270)
	_open(ed, [[1, -7], [1, -8]], "e")
	_obj(ed, "pillar", Vector2(-1.0, -8.2), 0, {"radius": 0.14, "height": 0.5})
	_obj(ed, "pillar", Vector2(1.0, -11.8), 0, {"radius": 0.14, "height": 0.5})
	_obj(ed, "barrel", Vector2(-2.4, -1.6), 0, {"radius": 0.15})
	return _finish(ed)


# --- 12. The Cargo Deck (par 3): the knarr's wide deck --------------------------
## A broad floor round the mast and the open hold, stacked with cargo to bank
## off. The deckhand stands at the bow rail and rolls a barrel down the deck
## every other round. A gust crosses the last stretch, pushing to the rail.
static func cargo_deck() -> HoleData:
	var ed := _new("c2-12-cargo-deck", "The Cargo Deck", 3)
	_tile(ed, "tee", 0, 0)
	_room(ed, -2, 2, -1, -7)
	ed.erase_at(Vector2i(0, -3))   # the mast
	ed.erase_at(Vector2i(0, -4))   # the open hold
	_cup(ed, 2, -7)
	for p in [Vector2(-2.2, -4.2), Vector2(-2.6, -4.6), Vector2(2.3, -6.4), Vector2(-3.0, -10.4), Vector2(-3.4, -10.0)]:
		_obj(ed, "crate", p)
	for p in [Vector2(2.6, -3.0), Vector2(-1.2, -11.6), Vector2(3.4, -9.8)]:
		_obj(ed, "barrel", p, 0, {"radius": 0.15})
	_obj(ed, "troll_bowler", Vector2(-2.0, -14.4), 0)
	_wind(ed, Vector2(3.0, -12.0), Vector2(2.5, 4.0), 270)
	_obj(ed, "mead_horn", Vector2(-4.4, -2.4))
	return _finish(ed)


# --- 13. Fair Wind, Foul Wind (par 3) -------------------------------------------
## A tail wind down the first lane to ride over the hump, a room with open
## sides to stop in, and a head wind in the last lane to punch through to
## the cup's room.
static func fair_and_foul() -> HoleData:
	var ed := _new("c2-13-fair-and-foul", "Fair Wind, Foul Wind", 3)
	_tile(ed, "tee", 0, 0)
	_tile(ed, "straight", 0, -1)
	_tile(ed, "straight", 0, -2)
	_tile(ed, "hump", 0, -3)
	_room(ed, -1, 1, -4, -6)
	for z in [-7, -8]:
		_tile(ed, "straight", 0, z)
	_room(ed, -1, 1, -9, -10)
	_cup(ed, 0, -10)
	_wind(ed, Vector2(0, -3.0), Vector2(2.0, 4.0), 0, {"horn_x": 1.32})
	_wind(ed, Vector2(0, -15.0), Vector2(2.0, 3.0), 180, {"horn_x": 1.32})
	_open(ed, [[-1, -5]], "w")
	_open(ed, [[1, -5]], "e")
	_obj(ed, "barrel", Vector2(-2.4, -11.4), 0, {"radius": 0.15})
	_obj(ed, "crate", Vector2(2.4, -8.6))
	return _finish(ed)


# --- 14. Two Lanes (par 3): either side of the mast -----------------------------
## The west lane is straight and short, with a gust blowing off its open
## rail; the east lane is a chicane and rollers, slow and safe.
static func two_lanes() -> HoleData:
	var ed := _new("c2-14-two-lanes", "Two Lanes", 3)
	_tile(ed, "tee", 0, 0)
	_room(ed, -1, 1, -1, -2)
	for z in [-3, -4, -5, -6]:
		_tile(ed, "straight", -1, z)
	_tile(ed, "straight", 1, -3)
	_tile(ed, "chicane", 1, -4)
	_tile(ed, "rollers", 1, -5)
	_tile(ed, "straight", 1, -6)
	_room(ed, -1, 1, -7, -9)
	_cup(ed, 0, -9)
	_wind(ed, Vector2(-2.0, -9.0), Vector2(5.0, 2.0), 90)
	_open(ed, [[-1, -4], [-1, -5]], "w")
	_obj(ed, "pillar", Vector2(0.0, -15.2), 0, {"radius": 0.14, "height": 0.5})
	_obj(ed, "barrel", Vector2(2.4, -1.6), 0, {"radius": 0.15})
	return _finish(ed)


# --- 15. The Oar Bank (par 3): three oars sweep the lane -------------------------
## A long lane with three oars (sliding walls) pulling across it out of step
## from alternate sides,
## then a room with a gust towards its open side; the cup is tucked upwind.
static func oar_bank() -> HoleData:
	var ed := _new("c2-15-oar-bank", "The Oar Bank", 3)
	_tile(ed, "tee", 0, 0)
	for z in [-1, -2, -3, -4, -5, -6]:
		_tile(ed, "straight", 0, z)
	_room(ed, -1, 1, -7, -9)
	_cup(ed, -1, -9)
	# Each oar sweeps most of the lane from its own side and back (the planner
	# keeps out of everything a moving part sweeps, so the far side stays free).
	for k in 3:
		_obj(ed, "sliding_wall", Vector2(-0.55 if k % 2 == 0 else 0.55, -3.0 - 4.0 * k), 0 if k % 2 == 0 else 180,
				{"travel": 0.6, "period": 3.2, "phase": 0.33 * k, "size": [0.6, 0.15, 0.2]})
	_wind(ed, Vector2(0, -16.0), Vector2(3.0, 6.0), 270)
	_open(ed, [[1, -8]], "e")
	_obj(ed, "barrel", Vector2(2.4, -17.4), 0, {"radius": 0.15})
	return _finish(ed)


# --- 16. The Flagship (par 4): up two decks ---------------------------------------
## The main deck with a gust off its open west side, a ramp to the raised
## deck: round the mast to the west past the ghost oarsmen, or to the east
## through a gust blowing off the open rail; then a second ramp to the
## forecastle, where a raven watches the cup. (Steep ramps: the gentle one
## needs a near full power putt from a standing start, more than the bot has.)
static func flagship() -> HoleData:
	var ed := _new("c2-16-flagship", "The Flagship", 4)
	_tile(ed, "tee", 0, 0)
	_room(ed, -1, 1, -1, -3)
	_tile(ed, "ramp", 0, -4)
	_room(ed, -2, 2, -6, -8, 1)
	ed.erase_at(Vector2i(0, -7))   # the mast
	_tile(ed, "ramp", 0, -9, 1)
	_room(ed, -1, 1, -11, -12, 2)
	_cup(ed, 1, -12, 2)
	_wind(ed, Vector2(0, -4.0), Vector2(2.5, 6.0), 90)
	_open(ed, [[-1, -2]], "w")
	_wind(ed, Vector2(3.0, -14.0), Vector2(2.0, 4.0), 270, {}, 1)
	_open(ed, [[2, -7]], "e", 1)
	_obj(ed, "shield_wall", Vector2(-3.0, -14.0), 0)
	_obj(ed, "caster", Vector2(-1.8, -23.6), 20)
	_obj(ed, "heal_spot", Vector2(-3.6, -12.0))
	_obj(ed, "barrel", Vector2(2.4, -1.6), 0, {"radius": 0.15})
	return _finish(ed)


# --- 17. The Long Pier (par 4): two crosswinds over open water --------------------
## Up the middle pier of the sky-harbour: a wide stretch with a gust blowing
## east off its open side, a narrow neck over a hump, a second wide stretch
## with the gust the other way, and a funnel to the cup.
static func long_pier() -> HoleData:
	var ed := _new("c2-17-long-pier", "The Long Pier", 4)
	_tile(ed, "tee", 0, 0)
	_tile(ed, "straight", 0, -1)
	_room(ed, -1, 1, -2, -4)
	_tile(ed, "straight", 0, -5)
	_tile(ed, "hump", 0, -6)
	_room(ed, -1, 1, -7, -9)
	_tile(ed, "funnel", 0, -10, 0, 180)
	_tile(ed, "straight", 0, -11)
	_tile(ed, "cup", 0, -12)
	_wind(ed, Vector2(0, -6.0), Vector2(3.0, 6.0), 270)
	_open(ed, [[1, -2], [1, -3], [1, -4]], "e")
	_wind(ed, Vector2(0, -16.0), Vector2(3.0, 6.0), 90)
	_open(ed, [[-1, -7], [-1, -8], [-1, -9]], "w")
	_obj(ed, "pillar", Vector2(-1.6, -7.4), 0, {"radius": 0.14, "height": 0.5})
	_obj(ed, "pillar", Vector2(1.6, -14.6), 0, {"radius": 0.14, "height": 0.5})
	return _finish(ed)


# --- 18. The Eagle's Field (par 3): a stand-in ------------------------------------
## The round field under Golfhalla's gate, where Hraesvelgr the Wind-Eagle
## will be fought (boss design comes late, plan doc step 5). Until then: a
## wide green with two gusts crossing it opposite ways and the cup between.
static func eagles_field() -> HoleData:
	var ed := _new("c2-18-eagles-field", "The Eagle's Field", 3)
	_tile(ed, "tee", 0, 0)
	_tile(ed, "straight", 0, -1)
	_room(ed, -3, 3, -2, -8)
	_cup(ed, 0, -5)
	_wind(ed, Vector2(0, -7.0), Vector2(3.0, 14.0), 270)
	_wind(ed, Vector2(0, -13.0), Vector2(3.0, 14.0), 90)
	_open(ed, [[3, -3], [3, -4]], "e")
	_open(ed, [[-3, -6], [-3, -7]], "w")
	for p in [Vector2(-2.0, -8.0), Vector2(2.0, -12.0)]:
		_obj(ed, "pillar", p, 0, {"radius": 0.16, "height": 0.5})
	return _finish(ed)
