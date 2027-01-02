class_name NetSession
extends Node
## Сетевой слой. Партию ведёт один участник (хост или выделенный сервер): у него работает Sim.
## Клиенты шлют ему команды и положение своего героя, а обратно получают события
## (редкие, надёжно) и снимки подвижных сущностей (часто, без гарантии доставки).

const PORT := 24680
const SNAP_EVERY := 1.0 / 15.0
# Метка формата независима от номера релиза. Старый клиент не знает о заряде
# лучника в снимке, голосе за закат и выборе места вышки.
const WIRE_VERSION := Defs.VERSION + "/2"
const VERSION_REASON := "Нужна та же версия, что у хоста"

signal welcomed(full: Dictionary, id: int)
signal failed(reason: String)

var game: Game
# Обрыв приходит раньше пакета с отказом. Текст можно подменить, сигнал — один, в конце кадра.
var _fail_reason := ""
var _fail_queued := false
# Пиры, которых рвём не в том же кадре: иначе отказ не успевает уйти.
var _drop: Array[int] = []
var _drop_frames := 0


func host(port: int = PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, 4)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_disconnected.connect(_peer_left)
	return OK


func join(address: String, port: int = PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.connected_to_server.connect(_report_version)
	return OK


func is_host() -> bool:
	return multiplayer.multiplayer_peer != null and multiplayer.is_server()


func close() -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null


func _ready() -> void:
	set_process(false)


func _report_version() -> void:
	report_version.rpc_id(1, WIRE_VERSION)


func _on_connection_failed() -> void:
	_queue_fail("Не удалось подключиться")


func _on_server_disconnected() -> void:
	_queue_fail("Связь с хостом потеряна")


func _queue_fail(reason: String, override: bool = false) -> void:
	if override or _fail_reason == "":
		_fail_reason = reason
	if _fail_queued:
		return
	_fail_queued = true
	_emit_fail.call_deferred()


func _emit_fail() -> void:
	failed.emit(_fail_reason)


# ---------- сторона хоста ----------

func _admit(id: int) -> void:
	if game == null or game.sim == null:
		return
	game.sim.add_hero(id)
	welcome.rpc_id(id, game.st.pack_full(), id)
	print("Игрок %d подключился" % id)


func _reject(id: int) -> void:
	version_refused.rpc_id(id, VERSION_REASON)
	_drop.append(id)
	# Этот кадр пакет только кладёт в очередь. Следующий опрос его отдаёт, потом рвём связь.
	_drop_frames = 2
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	print("Игрок %d отклонён: другая версия" % id)


func _process(_dt: float) -> void:
	if _drop_frames > 0:
		_drop_frames -= 1
	if _drop_frames > 0 or _drop.is_empty():
		if _drop.is_empty():
			set_process(false)
		return
	var peer := multiplayer.multiplayer_peer
	while not _drop.is_empty():
		var id: int = _drop.pop_back()
		if peer != null:
			peer.disconnect_peer(id)
	set_process(false)


func _peer_left(id: int) -> void:
	_drop.erase(id)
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


@rpc("any_peer", "call_remote", "reliable")
func report_version(version: String) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if Defs.versions_match(version, WIRE_VERSION):
		_admit(id)
		return
	_reject(id)


@rpc("authority", "call_remote", "reliable")
func version_refused(reason: String) -> void:
	_queue_fail(reason, true)
	# Хост ещё оборвёт пира. Закрываем свою сторону после сигнала, чтобы обрыв не затёр причину.
	close.call_deferred()


@rpc("authority", "call_remote", "reliable")
func welcome(full: Dictionary, id: int) -> void:
	welcomed.emit(full, id)


## При первом запуске на телефоне сборка двора может занять несколько секунд.
## В это время поток Godot не успевает подтверждать сетевые пакеты.
func _allow_loading(id: int) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null or id not in multiplayer.get_peers():
		return
	var remote := enet.get_peer(id)
	remote.set_timeout(0, 20000, 30000)
	await get_tree().create_timer(30.0).timeout
	if multiplayer.multiplayer_peer == enet and id in multiplayer.get_peers() and enet.get_peer(id) == remote:
		remote.set_timeout(0, 0, 0)


func ready_to_play() -> void:
	_allow_loading(1)
	lobby_ready.rpc_id(1)


## Друг на экране выбора нажал «В бой». Анимацию выбора по сети не шлём.
@rpc("any_peer", "call_remote", "reliable")
func lobby_ready() -> void:
	if is_host() and game != null:
		_allow_loading(multiplayer.get_remote_sender_id())
		game.begin_match()


## Хост пускает день: клиент тоже входит в партию.
@rpc("authority", "call_remote", "reliable")
func match_begin() -> void:
	if game != null:
		game.begin_match()


@rpc("authority", "call_remote", "reliable")
func events(evs: Array) -> void:
	if game != null:
		game.net_events(evs)


@rpc("authority", "call_remote", "unreliable_ordered")
func snapshot(data: Array) -> void:
	if game != null:
		game.net_snapshot(data)
