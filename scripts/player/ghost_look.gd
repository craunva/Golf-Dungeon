class_name GhostLook
extends RefCounted
## What a player looks like to the others (Casey, 2026-12-18: bedsheet ghosts,
## four bodies to pick from; 2026-12-26: viking helmets, patterned sheets and
## viking clubs). A look is a plain Dictionary {body, cloth, hat, club} of ids,
## so it can be saved in user://settings.cfg [look] and sent over the network
## as it is. The clubs themselves are PutterModel's (STYLES).
## Unknown ids (an older or newer copy of the game) fall back to the default.

const SETTINGS_SECTION := "look"
const DIR := "res://assets/player/ghost/"

## Body ids in picker order, with their menu names.
const BODIES := ["shroud", "wanderer", "little_one", "drifter"]
const BODY_NAMES := {"shroud": "Shroud", "wanderer": "Wanderer", "little_one": "Little one", "drifter": "Drifter"}
## Sheets by id, in picker order (drawn by tools/blender/ghost_cloths.py).
const CLOTHS := {"plain": "cloth_plain.png", "argyle": "cloth_argyle.png", "sail": "cloth_sail.png", "knit": "cloth_knit.png"}
const CLOTH_NAMES := {"plain": "Plain", "argyle": "Argyle", "sail": "Sail", "knit": "Norse knit"}
## Helmets by id, in picker order ("" = none); each glb's origin sits on the
## body's hat_anchor, and one fits all four bodies (tools/blender/helmets.py).
const HATS := {"none": "", "horned": "hat_horned.glb", "spectacle": "hat_spectacle.glb", "jarl": "hat_jarl.glb"}
const HAT_NAMES := {"none": "None", "horned": "Horned", "spectacle": "Spectacled", "jarl": "Jarl's"}

## The parts of a look, as the menus call them.
const PART_NAMES := {"body": "Ghost", "cloth": "Sheet", "hat": "Helmet", "club": "Club"}

const DEFAULT := {"body": "shroud", "cloth": "plain", "hat": "none", "club": "steel"}

## The local player and their ghost join this group (set_look), so a new pick
## repaints them at once.
const GROUP := "ghost_look_local"

## Tests and shot tools point this at a scratch file. Kept in an Engine meta,
## not the script: this script is reloaded on its first static call (it and
## NetSession refer to each other), which reset a plain static var, so a test
## that set its scratch path first went on to use the player's real settings
## (2026-12-18: test_ghost failing in the full suite, test_hub writing a pick
## into Casey's settings).
const PATH_META := &"ghost_look_settings_path"
const DEFAULT_PATH := "user://settings.cfg"
static var settings_path: String:
	get:
		return String(Engine.get_meta(PATH_META, DEFAULT_PATH))
	set(v):
		Engine.set_meta(PATH_META, v)
static var _current := {}


## A known-good copy of `d` (anything unknown becomes the default).
static func clean(d: Variant) -> Dictionary:
	var out := DEFAULT.duplicate()
	if d is Dictionary:
		var src: Dictionary = d
		if str(src.get("body", "")) in BODIES:
			out.body = str(src.body)
		if CLOTHS.has(str(src.get("cloth", ""))):
			out.cloth = str(src.cloth)
		if HATS.has(str(src.get("hat", ""))):
			out.hat = str(src.hat)
		if PutterModel.STYLES.has(str(src.get("club", ""))):
			out.club = str(src.club)
	return out


## This player's saved look (read once per run).
static func current() -> Dictionary:
	if _current.is_empty():
		var cfg := ConfigFile.new()
		var d := {}
		if cfg.load(settings_path) == OK:
			for k in DEFAULT:
				d[k] = cfg.get_value(SETTINGS_SECTION, k, DEFAULT[k])
		_current = clean(d)
	return _current.duplicate()


## Save a new look for this player, repaint local ghosts and tell the others.
static func set_current(d: Dictionary) -> void:
	_current = clean(d)
	var cfg := ConfigFile.new()
	cfg.load(settings_path)   # keep any other saved settings
	for k in _current:
		cfg.set_value(SETTINGS_SECTION, k, _current[k])
	cfg.save(settings_path)
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		tree.call_group(GROUP, "set_look", _current)
		var session := NetSession.current(tree)
		if session and session.active:
			session.send_look(_current)


## Forget the cached look (tests switch settings files).
static func reload() -> void:
	_current = {}


## The ids to pick from for `part` (a key of DEFAULT), in picker order.
static func choices(part: String) -> Array:
	match part:
		"cloth": return CLOTHS.keys()
		"hat": return HATS.keys()
		"club": return PutterModel.STYLES.keys()
	return BODIES


## The menu name of `id`, or of the current pick.
static func part_name(part: String, id := "") -> String:
	if id == "":
		id = current()[part]
	match part:
		"cloth": return CLOTH_NAMES[id]
		"hat": return HAT_NAMES[id]
		"club": return PutterModel.STYLES[id].name
	return BODY_NAMES[id]


## "Helmet: Horned", for the buttons that cycle a part.
static func part_label(part: String) -> String:
	return "%s: %s" % [PART_NAMES[part], part_name(part)]


## Pick `id` for one part of our look; the rest stays.
static func pick(part: String, id: String) -> void:
	var d := current()
	d[part] = id
	set_current(d)


## The next one round (the options and the VR menu cycle).
static func next(part: String) -> void:
	var all := choices(part)
	pick(part, all[(all.find(current()[part]) + 1) % all.size()])


static func body_path(body: String) -> String:
	return DIR + "ghost_%s.glb" % body


static func cloth_path(cloth: String) -> String:
	return DIR + String(CLOTHS.get(cloth, CLOTHS.plain))


static func hat_path(hat: String) -> String:
	var f := String(HATS.get(hat, ""))
	return DIR + f if f != "" else ""


## Helmets and clubs are painted in their vertex colours (tools/blender/
## smithy.py), which the glb import leaves switched off on the material.
static func show_colours(mesh: Mesh) -> void:
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as BaseMaterial3D
		if mat:
			mat.vertex_color_use_as_albedo = true
			mat.albedo_color = Color.WHITE
