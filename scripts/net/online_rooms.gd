class_name OnlineRooms
## Online room names, the lobby bucket they map to and the EOS credentials
## file: everything about online play that does not need the EOS plugin.
## Kept apart from EosTransport (which is only loaded by path, in
## NetTransport.create) because the plugin's scripts name its autoloads,
## and a `-s` script (the tests) is compiled before autoload names exist:
## naming EosTransport from a test or the lobby failed to compile there.
##
## Room names (Casey, 2026-12-13: "more like a room name, anybody using the
## name can join"): 6 letters or digits, any case typed, upper-cased.

const CREDENTIAL_PATHS: Array[String] = ["res://eos_credentials.cfg", "user://eos_credentials.cfg"]
const CREDENTIAL_KEYS: Array[String] = ["product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"]
const CODE_LENGTH := 6
## Random room names use these (no 0/O or 1/I to mix up).
const CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

## The plugin's library is loaded (the editor lists it in .godot/extension_list.cfg).
static func plugin_installed() -> bool:
	return ClassDB.class_exists("EOSGMultiplayerPeer")


## The first credentials file found, as {key: value} ({} if there is none).
static func load_credentials(paths: Array[String] = CREDENTIAL_PATHS) -> Dictionary:
	for p in paths:
		var cfg := ConfigFile.new()
		if cfg.load(p) != OK:
			continue
		var out := {}
		if cfg.has_section("eos"):
			for k in cfg.get_section_keys("eos"):
				out[k] = str(cfg.get_value("eos", k, "")).strip_edges()
		return out
	return {}


static func missing_keys(creds: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for k in CREDENTIAL_KEYS:
		if str(creds.get(k, "")) == "":
			out.append(k)
	return out


## A random room name of CODE_LENGTH characters from CODE_ALPHABET.
static func make_code(rng: RandomNumberGenerator = null) -> String:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var s := ""
	for i in CODE_LENGTH:
		s += CODE_ALPHABET[rng.randi_range(0, CODE_ALPHABET.length() - 1)]
	return s


## A typed room name in upper case, letters and digits only ("ab c12d" -> "ABC12D");
## "" unless it is CODE_LENGTH characters.
static func clean_code(text: String) -> String:
	var s := ""
	for ch in text.to_upper():
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
			s += ch
	return s if s.length() == CODE_LENGTH else ""


## The lobby bucket for a room. The protocol is in it, so mismatched builds never meet.
static func bucket_for(code: String) -> String:
	return "golfdungeon-p%d-%s" % [NetSession.PROTOCOL, code]
