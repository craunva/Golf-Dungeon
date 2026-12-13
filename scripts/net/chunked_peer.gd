class_name ChunkedPeer
extends MultiplayerPeerExtension
## Wraps another MultiplayerPeer and splits messages bigger than `chunk_size`
## into pieces, joining them again on arrival. EOS P2P packets hold at most
## 1170 bytes and EOSGMultiplayerPeer refuses bigger ones ("Packet size exceeds
## limits"), but a hole's JSON in start_match is tens of KB, so online matches
## never started (Casey, 2026-12-13). ENet does its own splitting and is not
## wrapped.
##
## Every packet starts with one byte: 0 = whole message follows, 1 = a piece:
## [1][message id u16][index u16][count u16][bytes]. Pieces of one message go
## out with the same channel and mode; reliable ones arrive in order. A lost
## piece of an unreliable message drops that message (later ones replace it).
##
## Before splitting, each message gets one more byte: 0 = as sent, 1 = zstd
## compressed ([1][original size u32][zstd bytes]). Messages over
## COMPRESS_OVER bytes are compressed when that makes them smaller (Casey,
## 2026-12-13: chapters will send many holes at once). Small, frequent
## messages (ball and club samples) go as they are.

const WHOLE := 0
const PIECE := 1
const HEADER := 7
## EOS P2P holds 1170 bytes a packet and EOSGMultiplayerPeer adds its own
## header, so pieces stay well under (1100 got through, 1163 did not).
const EOS_MAX_PACKET := 1170
const RAW := 0
const ZSTD := 1
## Messages bigger than this are compressed.
const COMPRESS_OVER := 1024
## Never unpack to more than this (a bad or hostile packet can't eat memory).
const MAX_MESSAGE := 16 << 20

var inner: MultiplayerPeer
var chunk_size := 1024

var _next_id := 0
## Messages ready to read: [from_peer, channel, mode, bytes].
var _ready: Array = []
## Pieces being collected: key "peer:channel:id" -> {count, got, parts}.
var _partial := {}
var _target := 0
var _channel := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _current: Array = []   # the message last handed out by _get_packet_script


func _init(p_inner: MultiplayerPeer = null) -> void:
	inner = p_inner
	if inner:
		inner.peer_connected.connect(_on_connected)
		inner.peer_disconnected.connect(_on_disconnected)


func _on_connected(id: int) -> void:
	peer_connected.emit(id)


func _on_disconnected(id: int) -> void:
	_forget(id)
	peer_disconnected.emit(id)


## A message as sent: compressed if it is big and that helps.
static func pack(data: PackedByteArray) -> PackedByteArray:
	if data.size() > COMPRESS_OVER:
		var z := data.compress(FileAccess.COMPRESSION_ZSTD)
		if z.size() + 5 < data.size():
			var out := PackedByteArray([ZSTD, 0, 0, 0, 0])
			out.encode_u32(1, data.size())
			out.append_array(z)
			return out
	var raw := PackedByteArray([RAW])
	raw.append_array(data)
	return raw


## The message back from `pack`; null if it is damaged.
static func unpack(env: PackedByteArray) -> Variant:
	if env.is_empty():
		return null
	if env[0] == RAW:
		return env.slice(1)
	if env[0] != ZSTD or env.size() < 5:
		return null
	var n := env.decode_u32(1)
	if n > MAX_MESSAGE:
		return null
	var out := env.slice(5).decompress(n, FileAccess.COMPRESSION_ZSTD)
	return out if out.size() == n else null


## A message's packets: one whole packet, or pieces of at most `size` bytes.
static func split(data: PackedByteArray, msg_id: int, size: int) -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	if data.size() <= size:
		var p := PackedByteArray([WHOLE])
		p.append_array(data)
		out.append(p)
		return out
	var count := ceili(float(data.size()) / size)
	for i in count:
		var p := PackedByteArray()
		p.resize(HEADER)
		p[0] = PIECE
		p.encode_u16(1, msg_id & 0xFFFF)
		p.encode_u16(3, i)
		p.encode_u16(5, count)
		p.append_array(data.slice(i * size, mini((i + 1) * size, data.size())))
		out.append(p)
	return out


## Take one arriving packet; returns the whole message (unpacked) once complete, else null.
func take(from: int, channel: int, packet: PackedByteArray) -> Variant:
	var env: Variant = _join(from, channel, packet)
	return unpack(env) if env != null else null


func _join(from: int, channel: int, packet: PackedByteArray) -> Variant:
	if packet.is_empty():
		return null
	if packet[0] == WHOLE:
		return packet.slice(1)
	if packet.size() < HEADER:
		return null
	var id := packet.decode_u16(1)
	var index := packet.decode_u16(3)
	var count := packet.decode_u16(5)
	var key := "%d:%d:%d" % [from, channel, id]
	var e: Dictionary = _partial.get(key, {})
	if e.is_empty() or e.count != count:
		e = {"count": count, "got": 0, "parts": {}}
		_partial[key] = e
		_trim(from)
	if not e.parts.has(index):
		e.parts[index] = packet.slice(HEADER)
		e.got += 1
	if e.got < count:
		return null
	_partial.erase(key)
	var out := PackedByteArray()
	for i in count:
		out.append_array(e.parts[i])
	return out


## Unreliable messages that lost a piece never finish: keep only a few per peer.
func _trim(from: int) -> void:
	var mine: Array = []
	for k in _partial:
		if String(k).begins_with("%d:" % from):
			mine.append(k)
	while mine.size() > 32:
		_partial.erase(mine.pop_front())


func _forget(peer: int) -> void:
	for k in _partial.keys():
		if String(k).begins_with("%d:" % peer):
			_partial.erase(k)


# ---------------------------------------------------------------- MultiplayerPeerExtension

func _poll() -> void:
	if inner == null:
		return
	inner.poll()
	while inner.get_available_packet_count() > 0:
		var from := inner.get_packet_peer()
		var channel := inner.get_packet_channel()
		var mode := inner.get_packet_mode()
		var whole: Variant = take(from, channel, inner.get_packet())
		if whole != null:
			_ready.append([from, channel, mode, whole])


func _get_available_packet_count() -> int:
	return _ready.size()


func _get_packet_script() -> PackedByteArray:
	if _ready.is_empty():
		return PackedByteArray()
	_current = _ready.pop_front()
	return _current[3]


func _put_packet_script(buffer: PackedByteArray) -> Error:
	inner.transfer_mode = _mode
	inner.transfer_channel = _channel
	inner.set_target_peer(_target)
	_next_id = (_next_id + 1) & 0xFFFF
	for p in split(pack(buffer), _next_id, chunk_size):
		var err := inner.put_packet(p)
		if err != OK:
			return err
	return OK


func _get_packet_peer() -> int:
	return _ready[0][0] if not _ready.is_empty() else 0


func _get_packet_channel() -> int:
	return _ready[0][1] if not _ready.is_empty() else 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return _ready[0][2] if not _ready.is_empty() else MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _get_max_packet_size() -> int:
	return 1 << 24


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_transfer_channel() -> int:
	return _channel


func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode


func _set_target_peer(peer: int) -> void:
	_target = peer


func _is_server() -> bool:
	return inner != null and inner.get_unique_id() == 1


func _is_server_relay_supported() -> bool:
	return inner != null and inner.is_server_relay_supported()


func _get_unique_id() -> int:
	return inner.get_unique_id() if inner else 0


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return inner.get_connection_status() if inner else MultiplayerPeer.CONNECTION_DISCONNECTED


func _set_refuse_new_connections(enable: bool) -> void:
	if inner:
		inner.refuse_new_connections = enable


func _is_refusing_new_connections() -> bool:
	return inner != null and inner.refuse_new_connections


func _disconnect_peer(peer: int, force: bool) -> void:
	if inner:
		inner.disconnect_peer(peer, force)


func _close() -> void:
	if inner:
		inner.close()
		# The inner peer's signals point back here: let go so both can be freed.
		if inner.peer_connected.is_connected(_on_connected):
			inner.peer_connected.disconnect(_on_connected)
			inner.peer_disconnected.disconnect(_on_disconnected)
	_ready.clear()
	_partial.clear()
