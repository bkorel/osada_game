extends SceneTree
## Независимые штурмы. tools/special_bench.sh [зерно ...], быстрый замер — tools/special_bench.sh 7.

const Siege = preload("res://tools/siege_bench.gd")
const SPECIAL := {5: "shieldbearer", 6: "banner_orc"}
const ORDINARY := {"shieldbearer": "knight", "banner_orc": "orc"}


class Meter extends Siege.Meter:
	var slots := {}
	var targets := {}
	var reached := {}
	var protected_ids := {}
	var blocked := 0.0
	var saved := 0.0
	var landing: GameState.Shot

	# Очередь уже набрана и отсортирована игрой. В контроле меняется только вид.
	func mark_wave(control: bool) -> void:
		for i in _queue.size():
			var item: Dictionary = _queue[i]
			if item.kind == SPECIAL[st.day]:
				slots[i] = true
				if control:
					item.kind = ORDINARY[item.kind]

	# Sim вызывает это ровно один раз после pop_front, даже если герой во дворе.
	# У десанта и поднятых мертвецов нет места в очереди. Номера существ могут
	# разойтись между боями, поэтому отмечаем цель уже после её рождения.
	func _tail_take(e: GameState.Enemy) -> void:
		super._tail_take(e)
		if slots.has(st.wave_total - _queue.size() - 1):
			targets[e.id] = true

	func _land(s: GameState.Shot) -> void:
		landing = s
		super._land(s)
		landing = null

	# В этом замке нет самострелов дозора. Болт без героя — баллиста.
	# Берём силу до защиты из параметров орудия и реального места падения
	# валуна. К моменту вызова _damage_enemy в amount уже может быть учтена защита.
	func _damage_enemy(e: GameState.Enemy, amount: float, how: String, hero_id: int = -1, tone: String = "foe") -> void:
		var before := e.hp
		var reduction := 0.0
		if e.alive and e.camp < 0 and hero_id < 0 and how in ["bolt", "boulder"]:
			reduction = st.artillery_protection(e)
		super._damage_enemy(e, amount, how, hero_id, tone)
		if targets.has(e.id) and st.heroes.has(hero_id) and e.hp < before:
			reached[e.id] = true
		if reduction <= 0.0:
			return
		var full := float(Defs.WEAPONS["ballista"]["dmg"])
		if how == "boulder":
			var radius := landing.radius + float(Defs.ENEMIES[e.kind]["r"])
			full = landing.dmg * _splash_mul(_xz(e.pos, landing.to), radius)
		var dealt := before - e.hp
		if not is_equal_approx(dealt, minf(before, full * (1.0 - reduction))):
			push_error("Защита не совпала с потерей HP у %s #%d, %s" % [e.kind, e.id, how])
			return
		protected_ids[e.id] = true
		blocked += full * reduction
		saved += maxf(0.0, minf(before, full) - dealt)


# Движение, обзор и команды атаки — как в Б1. Приоритет у ближайшей
# видимой особой цели или её замены. Если их нет, продолжаем обычный бой.
class Hunter extends Siege.Bot:
	var marked: Dictionary

	func _init(st: GameState, targets: Dictionary) -> void:
		super(st)
		marked = targets

	func _plan(st: GameState, h: GameState.Hero) -> void:
		target = null
		var best := INF
		for id in marked:
			var e: GameState.Enemy = st.enemies.get(id)
			if e == null or not e.alive or not grid.is_in_boundsv(_cell(e.pos)):
				continue
			var d := h.pos.distance_squared_to(e.pos)
			if d < best and st.sight_at(e.pos.x, e.pos.z, 1.0):
				target = e
				best = d
		if target == null:
			super._plan(st, h)
			return
		path = grid.get_point_path(_cell(h.pos), _cell(target.pos), true)
		if path.size() > 1:
			path.remove_at(0)


func _initialize() -> void:
	var seeds: Array[int] = []
	for arg in OS.get_cmdline_user_args():
		if not arg.is_valid_int():
			printerr("Ожидается tools/special_bench.sh [зерно ...], получено " + arg)
			quit(1)
			return
		seeds.append(int(arg))
	if seeds.is_empty():
		seeds.assign([7, 11, 23])
	var parts := maxi(1, int(OS.get_environment("OSADA_BENCH_PARTS")))
	var part := int(OS.get_environment("OSADA_BENCH_PART"))
	if part == 0:
		print("Ночь 5 — щитоносцы / рыцари, 6 — знаменосцы / орки. Казармы II, артиллерия, у ворот баллиста и катапульта, на севере две баллисты.")
		print("В бою герои сначала атакуют видимые особые цели или их замены. Попали — скольким из них герои сняли HP.")
		print("Под защитой — разные враги волны, получившие ослабленный удар расчёта.")
		print("Снято защитой — до отсечения лишнего урона. Сбережено HP — с отсечением на каждом попадании. Доля героев — по снятым HP волны.")
		print("Пик у стен ±%.0f м. Пролом — первая наружная стена или ворота, секунды от заката. Павшие с пополнениями. Отход — предел ночи." % Siege.WALL_BAND)
		print("зерно ночь игроков герои вариант волна особых попали под_защитой снято_защитой сбережено_HP пик_у_стен пролом_с павшие падения потери_стен_HP герои_% секунд исход")
	var group := 0
	var count := 0
	for map_seed in seeds:
		for night: int in [5, 6]:
			for players: int in [1, 2]:
				# Четвёрка идёт в одном процессе. Сверяем каждую очередь до замен.
				var slot := floori(float(group * parts) / (seeds.size() * 4))
				group += 1
				if slot != part:
					continue
				var wave: Array = []
				for active: bool in [false, true]:
					for control: bool in [true, false]:
						var row := _run(map_seed, night, players, active, control, wave)
						if row.is_empty():
							printerr("Ошибка замера, зерно %d, ночь %d, игроков %d" % [map_seed, night, players])
							quit(1)
							return
						print(row)
						count += 1
	print("Замер часть %d готова, боёв %d" % [part, count])
	quit(0)


func _prepare(sim: Meter) -> bool:
	var st := sim.st
	sim.fill_army2()
	st.workshop_path = "artillery"
	var crews := 0
	for s: GameState.Struct in st.structs:
		if s.kind == "workshop":
			s.built = true
			s.blocks = true
			s.hp = s.max_hp
			sim._struct_changed(s)
		if s.kind == "tower" and s.pos.z < 0.0:
			s.weapon = "ballista"
		if not s.slot or s.weapon == "":
			continue
		sim._assign_post(s)
		var man := st.crew_man(s)
		if man != null:
			man.pos = sim._crew_perch(s, false)
			crews += 1
	return crews == 4 and st.soldiers.size() == 24 and st.has_building("workshop")


func _run(map_seed: int, night: int, players: int, active: bool, control: bool, wave: Array) -> String:
	var st := GameState.new(WorldMap.new(map_seed))
	var sim := Meter.new(st, map_seed)
	for i in players:
		sim.add_hero(i + 1)
	if not _prepare(sim):
		printerr("Не удалось собрать гарнизон и четыре расчёта")
		return ""
	st.day = night
	st.phase_left = Defs.TICK
	sim.tick(Defs.TICK)
	if wave.is_empty():
		wave.assign(sim._queue.duplicate(true))
	if sim._queue != wave or wave.size() != st.wave_total or wave.size() > Defs.WAVE_CAP:
		printerr("Разошлись очереди волны или нарушен предел набора")
		return ""
	sim.mark_wave(control)
	if sim.slots.is_empty():
		printerr("В очереди нет " + String(SPECIAL[night]))
		return ""
	var bots: Array[Hunter] = []
	if active:
		for i in players:
			bots.append(Hunter.new(st, sim.targets))
	var frame := 0
	var peak := 0
	var breach := "-"
	var fallen := 0
	var downs := 0
	while st.phase == "night" and st.over == "":
		for i in bots.size():
			st.sight_open()
			bots[i].play(sim, st.heroes[i + 1], frame)
			st.sight_close()
		sim.tick(Defs.TICK)
		frame += 1
		var near := 0
		for e: GameState.Enemy in st.enemies.values():
			if e.alive and e.camp < 0 and absf(maxf(absf(e.pos.x), absf(e.pos.z)) - Defs.WALL) <= Siege.WALL_BAND:
				near += 1
		peak = maxi(peak, near)
		for ev: Array in sim.events:
			if ev[0] != "fx":
				continue
			if ev[1] == "soldier_down":
				fallen += 1
			elif ev[1] == "hero_down":
				downs += 1
			elif ev[1] == "collapse" and breach == "-" and st.structs[ev[3]].kind in ["wall", "gate"]:
				breach = "%.2f" % st.night_time
		sim.events.clear()
	if st.over == "" and sim.targets.size() != sim.slots.size():
		printerr("Не все отмеченные места очереди сопоставлены с вышедшими бойцами")
		return ""
	var lost := 0.0
	for s: GameState.Struct in st.structs:
		if s.kind in ["wall", "gate"]:
			lost += s.max_hp - s.hp
	var damage := sim.heroes_damage + sim.defense_damage
	var share := 100.0 * sim.heroes_damage / damage if damage > 0.0 else 0.0
	var result := "рассвет"
	if st.over == "defeat":
		result = "поражение"
	elif st.wave_left > 0:
		result = "отход"
	return "%d %d %d %s %s %d %d %d %d %.1f %.1f %d %s %d %d %.1f %.1f %.2f %s" % [
		map_seed, night, players, "бой" if active else "покой", "контроль" if control else "особые",
		st.wave_total, 0 if control else sim.slots.size(), sim.reached.size(), sim.protected_ids.size(),
		sim.blocked, sim.saved, peak, breach, fallen, downs, lost, share, st.night_time, result]
