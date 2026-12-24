class_name SetPiece
extends RefCounted
## A saved set piece (builder phase 3): a group of tiles, small floor, rails
## and objects kept in the set piece library, placed into any hole as a plain
## copy (Casey, 2026-11-30: copies, not linked). `random_ok` marks pieces the
## random generator may use later; the others stay for hand-built holes.
##
## File (JSON, never .tres/.tscn, like holes):
##   {format: "golfdungeon.setpiece", version: 2, name, random_ok,
##    difficulty: [min, max], combat: bool, theme: "dungeon" | "neutral",
##    hole: <a golfdungeon.hole dict holding the piece round the origin cell>}
## The piece's own anchor is cell (0, 0): what was the selection's corner.
## Version 1 files (no tags) load with difficulty 1-5, combat from whether
## they hold enemies, and the theme of the folder they are in.
##
## Folders (Casey, 2026-12-03): pieces live in <library>/dungeon or
## <library>/neutral. A neutral piece uses only tiles and props every theme
## will skin (THEMED_OBJECTS are crypt-only), so it goes into random holes of
## any theme; a dungeon piece only into dungeon holes. Polished holes use
## the same two folders under holes/ (HoleEdit.save_dir).

const FORMAT := "golfdungeon.setpiece"
const VERSION := 2
const FOLDERS := ["dungeon", "neutral"]
## Props that belong to the crypt theme only (a neutral piece should not use
## them; the workshop warns). Everything else is skinned by each theme.
const THEMED_OBJECTS := ["coffin", "skull", "bones", "skeleton", "crypt_niche", "candles", "urn", "torch", "slime", "caster", "patroller", "shield_wall", "troll_bowler", "mead_horn", "brazier",
		"snowman", "nutcracker", "door_slammer", "present_lad", "present", "lantern", "bellows_dwarf"]
## Size classes by the cells a piece covers (for the generator's weights).
const SIZE_SMALL := 2
const SIZE_MEDIUM := 6
## Library folders: the project's (ships with the game, written from the
## editor) and the player's. Tests point `user_dir` elsewhere.
const SHIPPED_DIR := "res://setpieces"
static var user_dir := "user://setpieces"

var name := "Set piece"
var random_ok := false
## Tags (Casey, 2026-12-03): the difficulties the generator may use it at,
## whether it is a combat piece, and its theme folder.
var difficulty := Vector2i(1, 5)
var combat := false
var theme := "dungeon"
var hole: HoleData
## Where it was loaded from or last saved ("" = not saved yet).
var path := ""


## A set piece from a clip (HoleEdit.clip_from), anchored at its corner.
static func from_clip(clip: Dictionary, piece_name: String) -> SetPiece:
	var sp := SetPiece.new()
	sp.name = piece_name
	sp.hole = HoleEdit.clip_hole(clip)
	sp.hole.id = HoleData._new_id()
	sp.hole.hole_name = piece_name
	sp.combat = sp.has_enemies()
	return sp


func has_enemies() -> bool:
	return hole != null and hole.objects.any(func(o): return o.get("type", "") in HoleBuilder.ENEMY_TYPES)


## Crypt-only props in the piece (names), for the neutral folder warning.
func themed_props() -> Array:
	var out := []
	if hole:
		for o in hole.objects:
			if o.get("type", "") in THEMED_OBJECTS and not o.type in out:
				out.append(o.type)
	return out


## Cells it covers (tiles and small floor).
func cell_count() -> int:
	var cells := {}
	if hole:
		for t in hole.tiles:
			for c in HoleEdit.footprint(t.t, t.x, t.z, t.r):
				cells[c] = true
		for q in hole.sculpt:
			cells[Sculpt.cell_of_fine(Vector2i(q.x, q.z))] = true
	return cells.size()


## "small", "medium" or "large", worked out from its cells.
func size_class() -> String:
	var n := cell_count()
	return "small" if n <= SIZE_SMALL else ("medium" if n <= SIZE_MEDIUM else "large")


## The piece as a clip ready to stamp (paste_clip) with its corner at a cell.
func to_clip() -> Dictionary:
	var ed := HoleEdit.new(hole.duplicate_hole())
	var lim := HoleData.MAX_SIZE.x
	return ed.clip_from(ed.select_box(Vector2i(-lim, -lim), Vector2i(lim, lim)), Vector2i.ZERO)


func is_empty() -> bool:
	return hole == null or (hole.tiles.is_empty() and hole.sculpt.is_empty() and hole.objects.is_empty())


func to_dict() -> Dictionary:
	return {"format": FORMAT, "version": VERSION, "name": name, "random_ok": random_ok,
			"difficulty": [difficulty.x, difficulty.y], "combat": combat, "theme": theme, "hole": hole.to_dict()}


## The library new pieces are saved to: the project's when running from the
## editor (so they ship), else the player's. With a folder, that subfolder.
static func save_dir(folder := "") -> String:
	var base := SHIPPED_DIR if OS.has_feature("editor") and user_dir == "user://setpieces" else user_dir
	return base if folder == "" else base + "/" + folder


## Save (to its file, or a new one in its theme's folder). Changing `theme`
## and saving again moves the file to the other folder.
func save(to := "") -> Error:
	if to == "" and path != "" and _folder_of(path) != "" and _folder_of(path) != theme:
		var old := path
		path = ""
		var err := save()
		if err == OK and old != path:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(old))
		return err
	if to == "":
		to = path
	if to == "":
		DirAccess.make_dir_recursive_absolute(save_dir(theme))
		to = "%s/%s_%s.json" % [save_dir(theme), _slug(name), hole.id.substr(0, 6)]
	var f := FileAccess.open(to, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(to_dict(), "  "))
	path = to
	return OK


static func load_file(p: String) -> SetPiece:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return null
	var d: Variant = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary) or d.get("format", "") != FORMAT or int(d.get("version", 0)) > VERSION:
		push_warning("Not a set piece: %s" % p)
		return null
	if not (d.get("hole") is Dictionary):
		return null
	var h := HoleData.from_dict(d.hole)
	if h == null:
		return null
	var sp := SetPiece.new()
	sp.name = str(d.get("name", "Set piece"))
	sp.random_ok = bool(d.get("random_ok", false))
	sp.hole = h
	sp.path = p
	var dr: Variant = d.get("difficulty", [1, 5])
	if dr is Array and (dr as Array).size() == 2:
		sp.difficulty = Vector2i(clampi(int(dr[0]), 1, 5), clampi(int(dr[1]), 1, 5))
	sp.combat = bool(d.get("combat", sp.has_enemies()))
	var folder := _folder_of(p)
	sp.theme = str(d.get("theme", folder if folder != "" else "dungeon"))
	if folder != "":
		sp.theme = folder   # the folder it is in wins (moved by hand)
	return sp


## "dungeon" / "neutral" when the file sits in one of FOLDERS, else "".
static func _folder_of(p: String) -> String:
	var dir := p.get_base_dir().get_file()
	return dir if dir in FOLDERS else ""


## Every set piece in the library, shipped first, by name.
static func list_all() -> Array[SetPiece]:
	var out: Array[SetPiece] = []
	var seen := {}
	for base in [SHIPPED_DIR, user_dir]:
		for dir in [base] + FOLDERS.map(func(f): return base + "/" + f):
			if seen.has(dir) or not DirAccess.dir_exists_absolute(dir):
				continue
			seen[dir] = true
			var files := Array(DirAccess.get_files_at(dir))
			files.sort()
			for f in files:
				if f.ends_with(".json"):
					var sp := load_file(dir + "/" + f)
					if sp:
						out.append(sp)
	return out


static func _slug(s: String) -> String:
	var out := ""
	for ch in s.to_lower():
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
	return out.substr(0, 24) if out != "" else "piece"
