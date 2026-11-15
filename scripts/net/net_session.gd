class_name NetSession
extends Node
## Сетевой слой. Партию ведёт один участник (хост или выделенный сервер): у него работает Sim.
## Клиенты шлют ему команды и положение своего героя, а обратно получают события
## (редкие, надёжно) и снимки подвижных сущностей (часто, без гарантии доставки).

const PORT := 24680
const SNAP_EVERY := 1.0 / 15.0

signal welcomed(full: Dictionary, id: int)
signal failed(reason: String)

var game: Game


func host(port: int = PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, 4)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_peer_joined)
	multiplayer.peer_disconnected.connect(_peer_left)
	return OK


func join(address: String, port: int = PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	multiplayer.connection_failed.connect(func() -> void: failed.emit("Не удалось подключиться"))
	multiplayer.server_disconnected.connect(func() -> void: failed.emit("Связь с хостом потеряна"))
	return OK


func is_host() -> bool:
	return multiplayer.multiplayer_peer != null and multiplayer.is_server()


func close() -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null


# ---------- сторона хоста ----------

func _peer_joined(id: int) -> void:
	if game == null or game.sim == null:
		return
	game.sim.add_hero(id)
	welcome.rpc_id(id, game.st.pack_full(), id)
	print("Игрок %d подключился" % id)


func _peer_left(id: int) -> void:
	if game != null and game.sim != null:
		game.sim.remove_hero(id)
	print("Игрок %d отключился" % id)


func send_events(evs: Array) -> void:
	if multiplayer.get_peers().size() > 0:
		events.rpc(evs)


func send_snapshot(data: Array) -> void:
	if multiplayer.get_peers().size() > 0:
		snapshot.rpc(data)


# ---------- сторона клиента ----------

func send_command(cmd: Array) -> void:
	command.rpc_id(1, cmd)


func send_move(pos: Vector3, yaw: float, moving: bool, aim: Vector3) -> void:
	move.rpc_id(1, pos, yaw, moving, aim)


# ---------- сообщения ----------

@rpc("any_peer", "call_remote", "reliable")
func command(cmd: Array) -> void:
	if is_host() and game != null and game.sim != null and cmd.size() > 0 and cmd[0] is String and cmd[0] != "move":
		game.sim.command(multiplayer.get_remote_sender_id(), cmd)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func move(pos: Vector3, yaw: float, moving: bool, aim: Vector3) -> void:
	if is_host() and game != null and game.sim != null:
		game.sim.command(multiplayer.get_remote_sender_id(), ["move", pos, yaw, moving, aim])


@rpc("authority", "call_remote", "reliable")
func welcome(full: Dictionary, id: int) -> void:
	welcomed.emit(full, id)


@rpc("authority", "call_remote", "reliable")
func events(evs: Array) -> void:
	if game != null:
		game.net_events(evs)


@rpc("authority", "call_remote", "unreliable_ordered")
func snapshot(data: Array) -> void:
	if game != null:
		game.net_snapshot(data)
