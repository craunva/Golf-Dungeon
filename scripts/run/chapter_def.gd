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
##    "holes": ["res://holes/v_room.json", ...]}   the handcrafted holes, in order
## A hole path that is empty or does not load becomes a generated placeholder
## (see RunState.make_polished), so a chapter is playable before all 9 exist.
## Handcrafted holes keep the par saved in their file (Casey sets it by hand).

const DIR := "res://chapters"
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
	for p in d.get("holes", []):
		if c.holes.size() < POLISHED_HOLES:
			c.holes.append(String(p) if p is String else "")
	while c.holes.size() < POLISHED_HOLES:
		c.holes.append("")
	return c


static func load_file(file: String) -> ChapterDef:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return null
	var d: Variant = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary):
		push_warning("Chapter file %s is not valid JSON" % file)
		return null
	return from_dict(d, file)


## Every chapter in res://chapters, in file-name order.
static func all() -> Array[ChapterDef]:
	var out: Array[ChapterDef] = []
	var names := Array(DirAccess.get_files_at(DIR)) if DirAccess.dir_exists_absolute(DIR) else []
	names.sort()
	for n in names:
		if String(n).ends_with(".json"):
			var c := load_file(DIR + "/" + n)
			if c:
				out.append(c)
	return out


## Short name for menus and the HUD ("Chapter 1: The Barrow").
func label(number: int) -> String:
	return "Chapter %d: %s" % [number, title]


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


## Chapter `i` of `list` can be played once the one before it is cleared.
static func is_unlocked(list: Array[ChapterDef], i: int) -> bool:
	return i <= 0 or is_cleared(list[i - 1].id)
