extends SceneTree
## После импорта: -s tools/lan_beacon_test.gd. Локальная пара UDP без отправки в сеть.

const Beacon := preload("res://scripts/net/lan_beacon.gd")
const LOCAL := "127.0.0.1"
var host := Beacon.new()
var client := Beacon.new()
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("ОШИБКА ", what)
	else:
		print("Проверено · ", what)


func _run() -> void:
	_check(host.start_host() and client.start_client(LOCAL), "У хозяина и клиента разные порты")
	if failures:
		quit(1)
		return
	var address := PackedStringArray([LOCAL])
	var until := Time.get_ticks_msec() + 2500
	while Time.get_ticks_msec() < until and client.poll().is_empty():
		host.poll()
		await process_frame
	_check(client.poll() == address, "Найдена открытая партия по адресу отправителя")
	await create_timer(1.5).timeout
	client.poll()
	host.poll()
	await process_frame
	_check(client.poll() == address, "Повторный ответ не дублирует адрес")
	host.stop()
	await create_timer(Beacon.EXPIRE_MS * 0.001 + 0.1).timeout
	_check(client.poll().is_empty(), "Закрытая партия исчезла из списка")
	client.stop()
	var fake := PacketPeerUDP.new()
	_check(fake.bind(Beacon.PORT, LOCAL) == OK and client.start_client(LOCAL), "Порт освобождён для новой партии")
	client.poll()
	await process_frame
	if fake.get_available_packet_count() > 0:
		var query := fake.get_packet()
		_check(query == ("OSADA FIND " + NetSession.WIRE_VERSION).to_ascii_buffer(), "В запросе только метка поиска и версия игры")
		fake.set_dest_address(LOCAL, fake.get_packet_port())
		fake.put_packet("OSADA OPEN чужая".to_utf8_buffer())
		fake.put_packet(("OSADA OPEN " + NetSession.WIRE_VERSION + " 127.0.0.2").to_ascii_buffer())
		await process_frame
		_check(client.poll().is_empty(), "Другая версия и приписанный адрес отброшены")
		fake.put_packet(("OSADA OPEN " + NetSession.WIRE_VERSION).to_ascii_buffer())
		await process_frame
		_check(client.poll() == address, "Следующий корректный ответ принят")
	else:
		_check(false, "Запрос поиска отправлен сразу")
	fake.close()
	client.stop()
	_check(host.start_host() and host.poll().is_empty() and client.poll().is_empty(), "После остановки список пуст, поиск запускается снова")
	host.stop()
	print("LAN_BEACON ", "ok" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
