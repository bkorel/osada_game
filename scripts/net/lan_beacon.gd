extends RefCounted
## Только поиск свободного места. Игрок сам выбирает адрес, подключается через ENet.
## У клиента временный порт, поэтому второй экземпляр игры может работать на том же ПК.

const PORT := NetSession.PORT + 1
const INTERVAL_MS := 1200
const EXPIRE_MS := 4200
const MAX_PACKETS := 16
const MAX_HOSTS := 16

var _query := ("OSADA FIND " + NetSession.WIRE_VERSION).to_ascii_buffer()
var _reply := ("OSADA OPEN " + NetSession.WIRE_VERSION).to_ascii_buffer()
var _socket: PacketPeerUDP
var _host := false
var _next_query := 0
var _seen: Dictionary[String, int] = {}
var _live := PackedStringArray()


func start_host() -> bool:
	return _open(true)


func start_client(destination := "255.255.255.255") -> bool:
	if not _open(false):
		return false
	_socket.set_broadcast_enabled(true)
	if _socket.set_dest_address(destination, PORT) != OK:
		stop()
		return false
	return true


func _open(host: bool) -> bool:
	stop()
	var udp := PacketPeerUDP.new()
	if udp.bind(PORT if host else 0, "0.0.0.0") != OK:
		return false
	_host = host
	_socket = udp
	return true


func stop() -> void:
	if _socket != null:
		_socket.close()
		_socket = null
	_seen.clear()
	_live = PackedStringArray()
	_next_query = 0


func poll() -> PackedStringArray:
	if _socket == null:
		return _live
	var now := Time.get_ticks_msec()
	if not _host and now >= _next_query:
		_next_query = now + INTERVAL_MS
		_socket.put_packet(_query)
	# Список обновляем только при появлении или исчезновении партии.
	var changed := false
	for ip: String in _live:
		if now - _seen[ip] >= EXPIRE_MS:
			_seen.erase(ip)
			changed = true
	# Разбираем за кадр ограниченное число дейтаграмм. Адрес берём у сокета,
	# в самих сообщениях допустимы только точные строки текущей версии игры.
	for _i in MAX_PACKETS:
		if _socket.get_available_packet_count() <= 0:
			break
		var packet := _socket.get_packet()
		var ip := _socket.get_packet_ip()
		var port := _socket.get_packet_port()
		if _host:
			if packet == _query and port > 0 and _socket.set_dest_address(ip, port) == OK:
				_socket.put_packet(_reply)
		elif port == PORT and packet == _reply and (_seen.has(ip) or _seen.size() < MAX_HOSTS):
			if not _seen.has(ip):
				changed = true
			_seen[ip] = now
	if changed:
		_live = PackedStringArray(_seen.keys())
		_live.sort()
	return _live
