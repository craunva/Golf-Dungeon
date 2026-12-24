class_name EnetTransport
extends NetTransport
## LAN and direct-IP play over ENet (UDP), built into Godot. The host opens a
## port; others join with the host's IP address. On one PC use 127.0.0.1.
## Across PCs the host's firewall must let the game through on that port
## (Windows asks the first time the game hosts).

const DEFAULT_PORT := 24680
## How long the other side may stay silent before it counts as gone (ms). ENet's
## own 5 s dropped a player while a machine stood still loading a chapter
## (2026-12-24: 7.5 s on a busy PC, and a Quest is slower than that).
const PATIENCE_MIN := 20000
const PATIENCE_MAX := 40000


func kind() -> String:
	return "enet"


func host(where: Variant) -> MultiplayerPeer:
	var port := int(where) if where != null else DEFAULT_PORT
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		last_error = "Could not open port %d (%s). Is another copy already hosting?" % [port, error_string(err)]
		return null
	_be_patient(peer)
	return peer


static func _be_patient(peer: ENetMultiplayerPeer) -> void:
	peer.peer_connected.connect(func(id: int):
		var other := peer.get_peer(id)
		if other:
			other.set_timeout(0, PATIENCE_MIN, PATIENCE_MAX))


## `where`: "address" or "address:port".
func join(where: Variant) -> MultiplayerPeer:
	var parts := parse(String(where))
	var address: String = parts[0]
	var port: int = parts[1]
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		last_error = "Could not reach %s:%d (%s)." % [address, port, error_string(err)]
		return null
	_be_patient(peer)
	return peer


## The address and port parsed from a join string (for tests and the lobby).
static func parse(text: String) -> Array:
	var address := text.strip_edges()
	var port := DEFAULT_PORT
	var colon := address.rfind(":")
	if colon > 0 and address.count(":") == 1:
		port = int(address.substr(colon + 1))
		address = address.substr(0, colon)
	return [address if address != "" else "127.0.0.1", port]
