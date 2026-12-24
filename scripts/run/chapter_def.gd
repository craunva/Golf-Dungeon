class_name ChapterDef
extends RefCounted
## One campaign chapter (Casey, 2026-11-28 and 2026-12-10): 9 random holes
## (the connected combat run) followed by 9 handcrafted holes made in the hole
## builder, 18 in all. Finishing it cleanses the area and unlocks it for quick
## play (a fresh random half every time; the handcrafted half stays).
##
## Chapters are JSON files in res://chapters (never .tres: loading data must
## not run code), played in file-name order:
##   {"id": "chapter_1", "title": "The Barrow", "theme": "dungeon",
##    "difficulty": [1, 4],        generator difficulty, first to last random hole
##    "progress": [0.0, 0.3],      campaign progress for the generator's enemies
##    "holes": ["res://holes/v_room.json", ...],   the handcrafted holes, in order
##    "generator": "bumpy_barrow" or {...},   optional: how this chapter's
##        random holes are made (HoleGenerator.profile_from: a profile file in
##        res://chapters/profiles, or one written inline), so chapters feel
##        different (Casey, 2026-12-13)
##    "arrangement": [{"offset": [x, y, z], "rot": r}, ...]}   optional: where
##        each handcrafted hole sits in one walkable course (ChapterArrangement,
##        set in the chapter map); without it they are chained like random holes
##    "course": "barrow_valley",   optional: the land the handcrafted holes are
##        played in (Course, res://scenery/courses/<id>.tscn, 2026-12-14); its
##        space is the arrangement's space
##    "course_theme": "fleet",   optional (2026-12-21, chapter 2): the theme
##        of the handcrafted holes and their sky when it is not the random
##        half's. The run then cuts from one place to the other at the first
##        handcrafted hole (ChapterLayout.block_theme) instead of walking
##    "bonus": true}   optional (2026-12-20): a bonus chapter, open from the
##        start, listed after the campaign's chapters, named "Bonus: <title>";
##        it is not on the campaign's road (Continue and the hall's
##        restoration skip it)
##    "scenery": "forest"   optional (2026-12-20): what stands round the
##        random holes instead of chapter 1's barrow chain (see `scenery`)
##    "preview": true   optional (2026-12-21): a campaign chapter still being
##        built that can be played before the one before it is cleared, so
##        Casey can playtest it; take the key out when the chapter is done
## A hole path that is empty or does not load becomes a generated placeholder
## (see RunState.make_polished), so a chapter is playable before all 9 exist.
## Handcrafted holes keep the par saved in their file (Casey sets it by hand).

## Where the chapter files are. Tests point it at copies, so the real ones are never written.
static var DIR := "res://chapters"
const RANDOM_HOLES := 9
const POLISHED_HOLES := 9
## Which chapters are cleared, saved between launches. Tests point it elsewhere.
static var progress_path := "user://progress.cfg"

var id := ""
var title := ""
var theme := "dungeon"
var difficulty := Vector2i(1, 5)
var progress := Vector2(0.0, 1.0)
## Random holes before the handcrafted ones (9; tests use fewer).
var random_holes := RANDOM_HOLES
## Handcrafted hole paths ("" = placeholder), always POLISHED_HOLES long.
var holes: Array[String] = []
var path := ""
## The handcrafted holes laid out by hand (null: chained as made).
var arrangement: ChapterArrangement = null
## The handcrafted holes' course backdrop id (Course), "" = none.
var course := ""
## A bonus chapter (open from the start, after the campaign, not on its road).
var bonus := false
## The handcrafted holes' theme when it differs from `theme`, "" = the same.
var course_theme := ""
## What stands round the random holes: "" = the barrow chain (MoundPlan),
## "forest" = every hole out of doors in a snowy forest (ForestPlan; The
## Longest Night, 2026-12-20), "reef" = every hole on its own floating rock
## with wrecks (ReefPlan; chapter 2, 2026-12-21), "forge" = every hole on a
## block of basalt in a molten lake (ForgeFar; chapter 5), "open" = nothing: holes
## under the theme's sky with walkways between them.
var scenery := ""
## Playable before the chapter before it is cleared (a chapter being built).
var preview := false
## The chapter's number in the campaign when it is not its place in the list
## (JSON key "number"; chapter 5 was built before 3 and 4), 0 = its place.
var campaign_number := 0
## The random holes' generator profile, ready to use (HoleGenerator.profile_from).
var generator: Dictionary = HoleGenerator.profile_from(null)
## A practice run (`practice`): the chapter's own number of its first hole
## minus one (9 for the back nine, 17 for hole 18 alone); 0 otherwise.
var number_offset := 0


static func from_dict(d: Dictionary, file := "") -> ChapterDef:
	var c := ChapterDef.new()
	c.path = file
	c.id = String(d.get("id", file.get_file().get_basename()))
	c.title = String(d.get("title", c.id))
	c.theme = String(d.get("theme", "dungeon"))
	var dr: Array = d.get("difficulty", [1, 5])
	if dr.size() == 2:
		c.difficulty = Vector2i(clampi(int(dr[0]), HoleGenerator.MIN_DIFFICULTY, HoleGenerator.MAX_DIFFICULTY),
				clampi(int(dr[1]), HoleGenerator.MIN_DIFFICULTY, HoleGenerator.MAX_DIFFICULTY))
	var pr: Array = d.get("progress", [0.0, 1.0])
	if pr.size() == 2:
		c.progress = Vector2(clampf(float(pr[0]), 0.0, 1.0), clampf(float(pr[1]), 0.0, 1.0))
	c.random_holes = clampi(int(d.get("random_holes", RANDOM_HOLES)), 1, RANDOM_HOLES)
	c.generator = HoleGenerator.profile_from(d.get("generator", null))
	var cid := String(d.get("course", ""))
	c.course = cid if Course.exists(cid) else ""
	c.bonus = bool(d.get("bonus", false))
	c.course_theme = String(d.get("course_theme", ""))
	c.scenery = String(d.get("scenery", ""))
	c.preview = bool(d.get("preview", false))
	c.campaign_number = maxi(0, int(d.get("number", 0)))
	for p in d.get("holes", []):
		if c.holes.size() < POLISHED_HOLES:
			c.holes.append(String(p) if p is String else "")
	while c.holes.size() < POLISHED_HOLES:
		c.holes.append("")
	var arr: Variant = d.get("arrangement", null)
	if arr is Array and not (arr as Array).is_empty():
		c.arrangement = ChapterArrangement.from_array(arr)
		if c.arrangement.entries.size() != c.holes.size():
			push_warning("Chapter %s: arrangement has %d holes, the chapter %d; ignored" % [c.id, c.arrangement.entries.size(), c.holes.size()])
			c.arrangement = null
	return c


## The handcrafted holes as loaded for play (null where a slot is empty or
## the file does not load or pass the builder's check).
func load_holes() -> Array:
	var out: Array = []
	for p in holes:
		var h: HoleData = null
		if p != "" and FileAccess.file_exists(p):
			h = HoleData.load_json(p)
			if h and not HoleValidator.check(h, false).ok:
				h = null
		out.append(h)
	return out


## Where the handcrafted holes go, ready for ChapterLayout.set_arranged, or
## [] when there is no arrangement or a hole is missing (then they chain).
func arranged_plan() -> Array:
	if arrangement == null:
		return []
	var hs := load_holes()
	if hs.has(null):
		push_warning("Chapter %s: a handcrafted hole is missing, so its arrangement is not used" % id)
		return []
	return arrangement.plan(hs).holes


## Write `arr` into this chapter's file as its arrangement, leaving every
## other key as it is in the file now (another session may have changed the
## hole list since it was loaded).
func save_arrangement(arr: ChapterArrangement) -> Error:
	var err := _write({"arrangement": arr.to_array()})
	if err == OK:
		arrangement = arr.copy()
	return err


## Write the hole list (and the arrangement that goes with it, if any).
func save_holes(list: Array[String], arr: ChapterArrangement = null) -> Error:
	var keys := {"holes": list}
	if arr:
		keys.arrangement = arr.to_array()
	var err := _write(keys)
	if err == OK:
		holes = list.duplicate()
		if arr:
			arrangement = arr.copy()
	return err


## Put the hole file `file` in slot `slot` (0-8) and save the chapter. If it
## already has another slot here the two swap. Slots whose hole changed are
## put on the middle of their course terrace again (a new hole has another
## shape than the one it replaces); every other hole stays where it is.
func assign_hole(slot: int, file: String) -> Error:
	if slot < 0 or slot >= holes.size() or file == "":
		return ERR_INVALID_PARAMETER
	var list: Array[String] = holes.duplicate()
	var changed: Array = [slot]
	var was := list.find(file)
	if was >= 0 and was != slot:
		list[was] = list[slot]
		changed.append(was)
	list[slot] = file
	var arr: ChapterArrangement = null
	if arrangement and course != "":
		var keep := holes
		holes = list
		arr = ChapterArrangement.fit_to_course(load_holes(), Course.plan_of(Course.path_for(course)), arrangement, random_holes + 1, changed)
		holes = keep
	return save_holes(list, arr)


## A hole file moved (the builder's other theme folder): every chapter that
## lists it follows, so the slot does not go empty.
static func repoint(from: String, to: String) -> void:
	for c in all():
		if c.holes.has(from):
			var list: Array[String] = c.holes.duplicate()
			list[list.find(from)] = to
			c.save_holes(list)


## Change some keys of this chapter's file, leaving the rest as they are.
func _write(keys: Dictionary) -> Error:
	if path == "":
		return ERR_FILE_BAD_PATH
	var d: Variant = {}
	if FileAccess.file_exists(path):
		d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (d is Dictionary):
		return ERR_PARSE_ERROR
	(d as Dictionary).merge(keys, true)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(_pretty(_ints(d), "") + "\n")
	return OK


## The chapter file's own layout: number lists on one line, other lists one
## item per line (an arrangement entry is one line), keys in file order.
static func _pretty(v: Variant, pad: String) -> String:
	if v is Dictionary:
		if (v as Dictionary).is_empty():
			return "{}"
		var parts: Array = []
		for k in v:
			parts.append(pad + "\t" + JSON.stringify(str(k)) + ": " + _pretty(v[k], pad + "\t"))
		return "{\n" + ",\n".join(parts) + "\n" + pad + "}"
	if v is Array:
		var a: Array = v
		if a.all(func(x): return x is int or x is float or x is bool):
			return "[" + ", ".join(a.map(func(x): return JSON.stringify(x))) + "]"
		var parts: Array = []
		for x in a:
			parts.append(pad + "\t" + (JSON.stringify(x).replace(",", ", ").replace("\":", "\": ") if x is Dictionary else _pretty(x, pad + "\t")))
		return "[\n" + ",\n".join(parts) + "\n" + pad + "]"
	return JSON.stringify(v)


## JSON numbers come back as floats; whole ones are written as ints again
## so a save does not turn 1 into 1.0 all through the file.
static func _ints(v: Variant) -> Variant:
	if v is float and is_equal_approx(v, roundf(v)) and absf(v) < 1e9:
		return int(v)
	if v is Array:
		var a: Array = []
		for x in v:
			a.append(_ints(x))
		return a
	if v is Dictionary:
		var o := {}
		for k in v:
			o[k] = _ints(v[k])
		return o
	return v


## A copy that plays only handcrafted holes `from`.. (the chapter map's test
## play): no random half, not a real chapter (clearing it saves nothing).
func subset(from: int) -> ChapterDef:
	var c := ChapterDef.new()
	c.title = title + " (test)"
	c.theme = theme
	c.difficulty = difficulty
	c.progress = progress
	c.generator = generator.duplicate(true)
	c.random_holes = 0
	c.course = course   # played in the chapter's scenery (2026-12-18)
	c.course_theme = course_theme
	c.bonus = bonus
	for k in range(from, holes.size()):
		c.holes.append(holes[k])
	if arrangement:
		c.arrangement = ChapterArrangement.new()
		for k in range(from, arrangement.entries.size()):
			c.arrangement.entries.append(arrangement.entries[k].duplicate())
	return c


## Practice runs (Casey 2026-12-18): the back nine (every handcrafted hole,
## in order, walking between them in the course, hearts carried, the boss on
## the last) or the last hole alone. Clearing one marks nothing.
const PRACTICE := ["back9", "last"]


func practice(kind: String) -> ChapterDef:
	var from := 0 if kind == "back9" else holes.size() - 1
	var c := subset(from)
	c.title = title + (": back nine" if kind == "back9" else ": last hole")
	c.number_offset = random_holes + from
	return c


## Its name in menus, e.g. "Chapter 1 back nine (holes 10-18)".
func practice_label(number: int, kind: String) -> String:
	var first := random_holes + 1
	var last := random_holes + holes.size()
	var who := ("Bonus: " + title) if bonus else "Chapter %d" % (campaign_number if campaign_number > 0 else number)
	if kind == "back9":
		return "%s back nine (holes %d-%d)" % [who, first, last]
	return "%s hole %d alone" % [who, last] + (": the Mound-King" if id == "chapter_1" else "")


## `--back9[=N]` / `--hole18[=N]` (chapter N, default 1): the practice run
## the command line asks for, or null.
static func practice_from_args(args: PackedStringArray) -> ChapterDef:
	for a in args:
		for flag: String in ["--back9", "--hole18"]:
			if a == flag or a.begins_with(flag + "="):
				var list := ChapterDef.all()
				var n := int(a.trim_prefix(flag + "=")) if a.contains("=") else 1
				if n < 1 or n > list.size():
					return null
				return list[n - 1].practice("back9" if flag == "--back9" else "last")
	return null


static func load_file(file: String) -> ChapterDef:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return null
	var d: Variant = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary):
		push_warning("Chapter file %s is not valid JSON" % file)
		return null
	return from_dict(d, file)


## Every chapter in res://chapters, in file-name order, bonus chapters last.
static func all() -> Array[ChapterDef]:
	var out: Array[ChapterDef] = []
	var extra: Array[ChapterDef] = []
	var names := Array(DirAccess.get_files_at(DIR)) if DirAccess.dir_exists_absolute(DIR) else []
	names.sort()
	for n in names:
		if String(n).ends_with(".json"):
			var c := load_file(DIR + "/" + n)
			if c:
				(extra if c.bonus else out).append(c)
	out.append_array(extra)
	return out


## The chapter (and slot 0-8) a handcrafted hole file belongs to, for the
## hole builder's course view: {chapter, slot} or {} when no chapter lists it.
static func owning(hole_path: String) -> Dictionary:
	if hole_path == "":
		return {}
	for c in all():
		var k := c.holes.find(hole_path)
		if k >= 0:
			return {"chapter": c, "slot": k}
	return {}


## Short name for menus and the HUD ("Chapter 1: The Barrow", "Bonus: The Drowned Hall").
func label(number: int) -> String:
	if bonus:
		return "Bonus: %s" % title
	return "Chapter %d: %s" % [campaign_number if campaign_number > 0 else number, title]


func placeholder_count() -> int:
	var n := 0
	for p in holes:
		if p == "" or not FileAccess.file_exists(p):
			n += 1
	return n


# ------------------------------------------------------------ cleared chapters

static func is_cleared(chapter_id: String) -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(progress_path) != OK:
		return false
	return bool(cfg.get_value("chapters", chapter_id, false))


static func mark_cleared(chapter_id: String) -> void:
	if chapter_id == "":
		return
	var cfg := ConfigFile.new()
	cfg.load(progress_path)
	cfg.set_value("chapters", chapter_id, true)
	cfg.save(progress_path)


## Chapter `i` of `list` can be played once the one before it is cleared;
## a bonus chapter, or one marked `preview`, is open from the start.
static func is_unlocked(list: Array[ChapterDef], i: int) -> bool:
	return i <= 0 or list[i].bonus or list[i].preview or is_cleared(list[i - 1].id)
