extends SceneTree
## Б2. Запуск только через tools/siege_load.sh. Отдельные процессы для хоста
## и воспроизведения у клиента, чтобы Sim.tick не попадал в часы кадра.

const SEED := 7
const WARM := 12
const TICKS := 120
const FRAMES := 60
const CASE_MS := 35000
const STEP_US := 750000
const CAM := "0,38,53"


# Вложенные часы только в отдельном коротком повторе. В основной серии
# даже у тысячи врагов не добавляем в Sim ни одного вызова таймера.
class ProfileSim extends Sim:
	var steer_us := 0
	var pace_us := 0

	func _steer(e: GameState.Enemy, d: Dictionary, target: Vector3, dt: float, mul: float) -> void:
		var start := Time.get_ticks_usec()
		super(e, d, target, dt, mul)
		steer_us += Time.get_ticks_usec() - start

	func _wave_pace_mul(e: GameState.Enemy) -> float:
		var start := Time.get_ticks_usec()
		var result := super(e)
		pace_us += Time.get_ticks_usec() - start
		return result


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var host := args[0] == "host"
	print("Локально, без ENet/RPC. Зерно %d, орки плотными рядами с юга, ночь 6, герои во дворе без команд, нет гарнизона и лагерных врагов." % SEED)
	print("мс p50/p95/max, предел шага %d мс, случая %d мс" % [STEP_US / 1000, CASE_MS])
	if host:
		print("CPU %s. Sim.tick %.1f Гц, прогрев %d, замер %d. Снимки %.1f Гц, pack/unpack отдельно, в соло для сравнения." % [OS.get_processor_name(), 1.0 / Defs.TICK, WARM, TICKS, 1.0 / NetSession.SNAP_EVERY])
		print("Байты min..max = сумма var_to_bytes по частям pack_dynamic, без событий и транспорта. Действовали = сдвиг или замах за серию.")
	else:
		GfxSettings.set_level_key("high")
		# Не переключаем треки при ударе по стене. На диск настройку не пишем.
		GfxSettings.music_volume = 0.0
		GfxSettings.apply_viewport(root)
		GfxSettings.apply_render()
		print("Game.start_client, %s %s, окно %s, high, VSync=%d, Dummy audio, музыка 0, reveal, cam=%s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_method(), root.size, DisplayServer.window_get_vsync_mode(), CAM])
		print("Кадр между frame_post_draw, включая приём записанных событий и снимков до 15 Гц. Без Sim. После загрузки моделей ещё 20 кадров прогрева.")
		if DisplayServer.get_name() == "headless" or not Models.has("orc"):
			push_error("Нет окна или модели орка")
			quit(1)
			return
	for arg in args.slice(2):
		var n := int(arg)
		for players in [1, 2]:
			var label := "p=%d n=%d" % [players, n]
			var path := args[1].path_join("%d-%d.bin" % [players, n])
			var ok := false
			if host:
				ok = _host(n, players, label, path)
			else:
				ok = await _view(n, players, label, path)
			if not ok:
				print("LOAD %s STOP %s" % [args[0], label])
				quit(1)
				return
	print("LOAD %s ok" % args[0])
	quit()


func _stats(us: Array[int]) -> String:
	us.sort()
	var n := us.size()
	var median := (us[(n - 1) / 2] + us[n / 2]) * 0.0005
	return "%.3f/%.3f/%.3f" % [median, us[ceili(0.95 * n) - 1] * 0.001, us[-1] * 0.001]


func _setup(sim: Sim, n: int, players: int) -> void:
	var st := sim.st
	st.enemies.clear()
	for i in players:
		var h := sim.add_hero(i + 1)
		var x := -1.0 + 2.0 * i
		h.pos = Vector3(x, st.ground(x, 18.0), 18.0)
	st.apply(["phase", "night", 6, 0.0])
	st.apply(["wave", "horde", [0], n])
	# 40 в ряд, шаг чуть больше диаметра орка. Пропускаем препятствия,
	# чтобы spawn_enemy не свёл весь ряд на одну открытую клетку.
	var placed := 0
	for row in 32:
		for col in 40:
			var at := Vector3((col - 19.5) * 1.12, 0, Defs.WALL + 2.0 + row * 1.12)
			if not sim._enemy_can_enter(WorldMap.cell_of(at.x, at.z), false):
				continue
			sim.spawn_enemy("orc", at)
			placed += 1
			if placed == n:
				return


func _too_slow(deadline: int, us: int) -> bool:
	if us <= STEP_US and Time.get_ticks_msec() < deadline:
		return false
	print("ПРЕДЕЛ, последний шаг %.3f мс, остаток %d мс" % [us * 0.001, deadline - Time.get_ticks_msec()])
	return true


func _host(n: int, players: int, label: String, path: String) -> bool:
	var deadline := Time.get_ticks_msec() + CASE_MS
	var st := GameState.new(WorldMap.new(SEED))
	var sim := Sim.new(st, SEED)
	_setup(sim, n, players)
	var client := GameState.new(WorldMap.new(SEED))
	client.unpack_full(st.pack_full())
	var ticks: Array[int] = []
	var packs: Array[int] = []
	var unpacks: Array[int] = []
	var sizes: Array[int] = []
	var active := {}
	var trace: Array = []
	var full: Dictionary
	var largest := 0
	var events: Array = []
	var every := roundi(NetSession.SNAP_EVERY / Defs.TICK)
	var late := 0
	for i in range(-WARM, TICKS):
		var start := Time.get_ticks_usec()
		sim.tick(Defs.TICK)
		var us := Time.get_ticks_usec() - start
		if _too_slow(deadline, us) or st.wave_left != n or st.enemies.size() != n or st.over != "":
			return false
		if i >= 0:
			ticks.append(us)
			if us > Defs.TICK * 1e6:
				late += 1
			for e: GameState.Enemy in st.enemies.values():
				if not e.alive or e.camp >= 0 or e.retreat:
					return false
				if e.step_x != 0.0 or e.step_z != 0.0 or e.attack_t >= 0.0:
					active[e.id] = true
		events.append_array(sim.events)
		sim.events.clear()
		if (i + 1) % every != 0:
			continue
		start = Time.get_ticks_usec()
		var packets := st.pack_dynamic()
		var pack_us := Time.get_ticks_usec() - start
		for ev in events:
			client.apply(ev)
		start = Time.get_ticks_usec()
		for packet in packets:
			client.unpack_dynamic(packet, players)
		var unpack_us := Time.get_ticks_usec() - start
		if client.enemies.size() != n or client.heroes.size() != players:
			return false
		var bytes := 0
		for packet in packets:
			var size := var_to_bytes(packet).size()
			bytes += size
			if i >= 0:
				largest = maxi(largest, size)
		if i == -1:
			full = st.pack_full().duplicate(true)
			trace.append([[], packets])
		if i >= 0:
			packs.append(pack_us)
			unpacks.append(unpack_us)
			sizes.append(bytes)
			trace.append([events, packets])
		events = []
	print("HOST %s действовали=%d tick=%s сверх_шага=%d/%d" % [label, active.size(), _stats(ticks), late, ticks.size()])
	print("SNAP %s снимков=%d частей=%d байт=%d..%d макс_часть=%d pack=%s unpack=%s" % [label, sizes.size(), trace[0][1].size(), sizes.min(), sizes.max(), largest, _stats(packs), _stats(unpacks)])
	if active.size() != n:
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_var([full, trace])
	file.close()
	return players == 1 or _profile(n, label, deadline)


func _profile(n: int, label: String, deadline: int) -> bool:
	var sim := ProfileSim.new(GameState.new(WorldMap.new(SEED)), SEED)
	_setup(sim, n, 2)
	var total := 0
	for i in range(-WARM, 10):
		if i == 0:
			sim.steer_us = 0
			sim.pace_us = 0
		var start := Time.get_ticks_usec()
		sim.tick(Defs.TICK)
		var us := Time.get_ticks_usec() - start
		sim.events.clear()
		if _too_slow(deadline, us):
			return false
		if i >= 0:
			total += us
	print("PROFILE %s отдельный повтор 10 тиков, доля времени _steer=%.1f%% (включает _wave_pace_mul=%.1f%% от всего тика)" % [label, 100.0 * sim.steer_us / total, 100.0 * sim.pace_us / total])
	return true


# Эта часть кадра — только синхронизация фигур в скрипте, без рендера.
class Client extends Game:
	var sync_us := 0

	func _sync_enemies(dt: float) -> void:
		var start := Time.get_ticks_usec()
		super(dt)
		sync_us = Time.get_ticks_usec() - start

	func receive(batch: Array) -> void:
		net_events(batch[0])
		for packet in batch[1]:
			net_snapshot(packet)

	func in_camera() -> int:
		var count := 0
		for view: UnitView in _enemies.values():
			if view.is_visible_in_tree() and cam.is_position_in_frustum(view.global_position + Vector3.UP):
				count += 1
		return count


func _view(n: int, players: int, label: String, path: String) -> bool:
	var deadline := Time.get_ticks_msec() + CASE_MS
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var record: Array = file.get_var()
	file.close()
	var trace: Array = record[1]
	var game := Client.new()
	game.args = {"cam": CAM, "reveal": true}
	root.add_child(game)
	game.start_client(record[0], players)
	game.receive(trace[0])
	game.ready_view()
	# Игра сама догружает по модели в каждом кадре. Ждём и эту очередь,
	# и несколько кадров с уже готовой толпой и прогретыми шейдерами.
	while not game._warm.is_empty():
		await RenderingServer.frame_post_draw
		if _too_slow(deadline, 0):
			return false
	for i in 20:
		await RenderingServer.frame_post_draw
	var before := game.in_camera()
	var frames: Array[int] = []
	var sync: Array[int] = []
	var part := 0
	var late := 0
	var due := 0
	var interval := roundi(NetSession.SNAP_EVERY * 1e6)
	await RenderingServer.frame_post_draw
	var last := Time.get_ticks_usec()
	for i in FRAMES:
		# При медленном кадре не посылаем догоняющую пачку: как в Game._tick_sim.
		if due <= 0:
			part += 1
			game.receive(trace[part])
			due = interval
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var us := now - last
		if _too_slow(deadline, us):
			return false
		if us > 1e6 / 60.0:
			late += 1
		frames.append(us)
		sync.append(game.sync_us)
		due -= us
		last = now
	var after := game.in_camera()
	var draws := root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	print("VIEW %s в_камере=%d→%d draws=%d кадров=%d снимков=%d frame=%s sync=%s свыше_16.67мс=%d" % [label, before, after, draws, frames.size(), part, _stats(frames), _stats(sync), late])
	var ok := before > 0 and after > 0 and draws > 0 and game._enemies.size() == n and game.sim == null
	game.queue_free()
	await process_frame
	await process_frame
	return ok
