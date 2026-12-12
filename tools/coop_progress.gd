extends SceneTree
## tools/coop_progress.sh. У каждой стороны своё дерево RPC и своя копия мира.
## День двигает только сценарий. Так обе покупки можно подать до рассылки результата.

const SEED := 7
const WAIT_MS := 5000

class HeadlessGame extends Game:
	var received := 0
	var casts := {}
	var refused := {}

	# Оставляем штатные Game.net_events и net_snapshot, отключаем только показ.
	func _on_event(ev: Array, following: Array) -> void:
		received += 1
		if ev[0] == "fx" and ev[1] == "ability":
			casts[ev[3]] = ev[4][0]
		elif ev[0] == "say":
			refused[ev[1]] = ev[2]
		elif ev[0] == "warp":
			super._on_event(ev, following)


var host: HeadlessGame
var client: HeadlessGame
var port := 0
var failure := ""
var repeats := 0


func _initialize() -> void:
	multiplayer_poll = false
	_run.call_deferred()


func _run() -> void:
	for look: String in ["hero_meshy", "hero_red"]:
		repeats = 0
		var ok := _match(look)
		_close(client)
		_close(host)
		if not ok or failure != "":
			printerr("COOP FAIL — ", failure)
			quit(1)
			return
		print("Повторных отправок снимка за партию — ", repeats)
	print("COOP ok")
	quit(0)


func _side(label: String) -> HeadlessGame:
	var side := HeadlessGame.new()
	side.name = label
	root.add_child(side)
	set_multiplayer(SceneMultiplayer.new(), side.get_path())
	side.net = NetSession.new()
	side.net.name = "Net"
	side.net.game = side
	side.add_child(side.net)
	side.net.failed.connect(func(reason: String) -> void: failure = reason)
	return side


func _close(side: HeadlessGame) -> void:
	if not is_instance_valid(side):
		return
	side.net.close()
	set_multiplayer(null, side.get_path())
	side.free()


func _check(ok: bool, why: String) -> bool:
	if not ok and failure == "":
		failure = why
	return ok and failure == ""


func _wait(ready: Callable, why: String, repeat: Callable = Callable()) -> bool:
	var next := Time.get_ticks_msec() + ceili(NetSession.SNAP_EVERY * 1000)
	var deadline := Time.get_ticks_msec() + WAIT_MS
	while not ready.call():
		if not _check(Time.get_ticks_msec() < deadline, "таймаут — " + why):
			return false
		if client.multiplayer.multiplayer_peer != null:
			client.multiplayer.poll()
		host.multiplayer.poll()
		if repeat.is_valid() and Time.get_ticks_msec() >= next and not ready.call():
			repeat.call()
			next = Time.get_ticks_msec() + ceili(NetSession.SNAP_EVERY * 1000)
		OS.delay_msec(1)
	return failure == ""


func _join(look: String) -> bool:
	client = _side("Client")
	client.net.welcomed.connect(client.start_client.bind(true))
	var err := client.net.join("127.0.0.1", port)
	if not _check(err == OK, "join — " + error_string(err)):
		return false
	if not _wait(func(): return client.st != null, "welcome"):
		return false
	var id := client.my_id
	if not _check(id > 1 and id == client.multiplayer.get_unique_id() and client.sim == null
			and host.st.heroes.size() == 2 and client.st.heroes.size() == 2
			and client.st.heroes.has(1) and client.st.heroes.has(id) and host.st.heroes.has(id),
			"номер пира или состав героев"):
		return false
	return _check(client.map.seed_value == SEED and client.st.heroes[1].look == look
			and client.st.heroes[id].look == ("hero_red" if look == "hero_meshy" else "hero_meshy"),
			"зерно или роли в welcome")


func _match(look: String) -> bool:
	host = _side("Host")
	host.chosen_look = look
	host.start("host", SEED, true)
	# Готовые площадки отличают полный снимок от пустой карты того же зерна.
	for kind: String in ["forge", "workshop", "barracks_sword"]:
		var site := _building(kind)
		site.built = true
		site.blocks = true
	var err := host.net.host(0)
	if not _check(err == OK, "host — " + error_string(err)):
		return false
	var peer: ENetMultiplayerPeer = host.multiplayer.multiplayer_peer
	port = peer.host.get_local_port()
	if not _join(look):
		return false
	if not _check(host.st.stock == Defs.START_STOCK and host.st.farms.size() == 2
			and host.st.food_yield() == Defs.GARDEN_FOOD + 2 * Defs.FARM_FOOD
			and client.st.has_building("forge") and _same_world(), "начальный снимок"):
		return false
	print("Хост ", look, ", клиент ", client.st.heroes[client.my_id].look, " — начальный снимок совпал")
	return _heroes() and _gear() and _fields() and _army() and _specialties() and _mastery() and _reconnect(look)


func _mastery() -> bool:
	var a: GameState.Hero = host.st.heroes[1]
	var b: GameState.Hero = host.st.heroes[client.my_id]
	host.sim._hero_xp(a, Defs.HERO_LEVEL_XP[9] - a.xp)
	host.sim._hero_xp(b, Defs.HERO_LEVEL_XP[11] - b.xp)
	if not _sync("опыт мастерства") or a.mastery_points != 1 or b.mastery_points != 3:
		return false
	host._cmd(host.st.mastery_offer(a, "damage").cmd)
	var own: GameState.Hero = client.st.heroes[b.id]
	var cmd: Array = client.st.mastery_offer(own, "health").cmd
	client._cmd(cmd)
	client._cmd(cmd)
	client._cmd(client.st.mastery_offer(own, "recovery").cmd)
	if not _wait(func(): return b.mastery[2] == 1, "покупка мастерства"):
		return false
	if not _sync("мастерство") or not _check(a.mastery == [0, 1, 0] and a.mastery_points == 0
			and b.mastery == [1, 0, 1] and b.mastery_points == 1 and own.max_hp == b.max_hp and b.max_hp > a.max_hp,
			"личные бонусы, остаток очков и повтор запроса"):
		return false
	print("Мастерство — три усиления, повторная команда и запас здоровья совпали")
	return true


func _progress(h: GameState.Hero) -> Array:
	return [h.look, h.slot, h.xp, h.level, h.ability_points, h.ability_levels.duplicate(), h.gear,
		h.mastery_points, h.mastery.duplicate(), h.max_hp]


func _same_world() -> bool:
	var a := host.st
	var b := client.st
	if a.stock != b.stock or a.farms.size() != b.farms.size() or a.day != b.day or a.phase != b.phase or a.meal != b.meal:
		return false
	for i in a.farms.size():
		if a.struct_event(a.farms[i]) != b.struct_event(b.farms[i]) or a.farms[i].pos != b.farms[i].pos:
			return false
	if a.specialties != b.specialties or a.army_roster() != b.army_roster() or a.castle_paths_event() != b.castle_paths_event():
		return false
	for id in a.heroes:
		if not b.heroes.has(id) or _progress(a.heroes[id]) != _progress(b.heroes[id]):
			return false
	for u: GameState.Soldier in a.soldiers.values():
		var other: GameState.Soldier = b.soldiers.get(u.id)
		if other == null or [u.kind, u.kills, u.xp, u.nights, u.veteran(), u.max_hp] != [
				other.kind, other.kills, other.xp, other.nights, other.veteran(), other.max_hp]:
			return false
	return a.heroes.size() == b.heroes.size() and a.soldiers.size() == b.soldiers.size()


# Как в игре, у следующего снимка новый номер. Время заморожено, иначе можно
# пропустить короткий эффект, пока ENet теряет первые ненадёжные пакеты.
func _resend() -> void:
	repeats += 1
	for packet in host.st.pack_dynamic():
		host.net.send_snapshot(packet)


func _sync(stage: String) -> bool:
	# События и снимок идут разными каналами. Не полагаемся на порядок прихода.
	host._tick_sim(NetSession.SNAP_EVERY)
	var arrived := func() -> bool:
		return is_equal_approx(client.st.time, host.st.time) and client.received == host.received
	if not _wait(arrived, stage + " — события и снимок", _resend):
		printerr("События %d из %d, время снимка %.3f из %.3f" % [
				client.received, host.received, client.st.time, host.st.time])
		return false
	return _check(_same_world(), stage + " — состояния разошлись")


func _heroes() -> bool:
	var friend := client.my_id
	var a: GameState.Hero = host.st.heroes[1]
	var b: GameState.Hero = host.st.heroes[friend]
	for h: GameState.Hero in [a, b]:
		if not _check(h.ability_levels == [1, 0, 0] and h.xp == 0 and h.ability_points == 0, "старт героев"):
			return false
	# Добивает друг, хост только помогает. Оставляем одно очко на переподключение.
	for i in 10:
		var foe := host.sim.spawn_enemy("goblin", Defs.HERO_SPAWN)
		host.sim._damage_enemy(foe, 1.0, "sword", a.id)
		host.sim._damage_enemy(foe, foe.hp, "sword", b.id)
	if not _sync("опыт") or not _check(a.xp == 10 * Defs.HERO_XP_ASSIST and b.xp == 10 * Defs.HERO_XP_KILL
			and a.level == 2 and b.level == 3 and a.ability_points == 1 and b.ability_points == 2,
			"личный опыт за помощь и добивание"):
		return false
	host._cmd(["ability_up", 1, 1])
	client._cmd(["ability_up", 3, 0])
	host._cmd(["ability", 1, a.pos + Vector3.BACK])
	client._cmd(["ability", 3, b.pos + Vector3.BACK])
	if not _wait(func(): return b.ability_slot == 3, "открытие и применение третьего приёма"):
		return false
	if not _sync("приёмы"):
		return false
	var remote: GameState.Hero = client.st.heroes[friend]
	if not _check(a.ability_levels == [2, 0, 0] and b.ability_levels == [1, 0, 1]
			and a.ability_points == 0 and b.ability_points == 1
			and client.casts.get(1) == 1 and client.casts.get(friend) == 3
			and client.st.heroes[1].ability_cd[0] > 0.0 and remote.ability_cd[2] > 0.0
			and (remote.aura_left > 0.0 if b.look == "hero_meshy" else remote.rain_left > 0.0),
			"уровни, очки, события или восстановление приёмов"):
		return false
	print("Личный опыт, усиление первого и открытие третьего приёма совпали")
	return true


func _building(kind: String) -> GameState.Struct:
	for s in host.st.structs:
		if s.kind == kind:
			return s
	return null


func _near(site: GameState.Struct) -> bool:
	var p := site.pos + Vector3.RIGHT * 4.0
	host._cmd(["move", p, 0.0, false, p])
	client.st.heroes[client.my_id].pos = p
	var move := client.net.send_move.bind(p, 0.0, false, p)
	move.call()
	var hero: GameState.Hero = host.st.heroes[client.my_id]
	return _wait(func(): return hero.pos.x == p.x and hero.pos.z == p.z, "подойти к " + site.kind, move)


func _paid(before: Dictionary, cost: Dictionary, count: int = 1) -> bool:
	var expected := before.duplicate()
	for key in cost:
		expected[key] -= count * int(cost[key])
	return _check(host.st.stock == expected, "ожидали склад %s, получили %s" % [expected, host.st.stock])


func _gear() -> bool:
	var stock := host.st.stock.duplicate()
	for key: String in ["wood", "stone", "iron"]:
		stock[key] = 300
	host.sim._emit(["stock", stock])
	if not _near(_building("forge")) or not _sync("кузница"):
		return false
	var a: GameState.Hero = host.st.heroes[1]
	var b: GameState.Hero = host.st.heroes[client.my_id]
	for i in 2:
		var before := host.st.stock.duplicate()
		var local: String = Defs.HERO_GEAR[a.look][i]
		var remote: String = Defs.HERO_GEAR[b.look][i]
		host._cmd(["hero_gear", local])
		client._cmd(["hero_gear", remote])
		if not _wait(func(): return b.gear == remote, "экипировка " + remote):
			return false
		if not _check(a.gear == local, "экипировка хоста") or not _sync("экипировка") or not _paid(before, Defs.HERO_GEAR_COST, 2):
			return false
	print("Кузница — оба героя оплатили покупку и смену")
	return true


func _fields() -> bool:
	var start := int(host.st.stock.food)
	host.sim._tick_food(Defs.FOOD_EVERY)
	if not _sync("урожай") or not _check(host.st.stock.food == start + Defs.GARDEN_FOOD + 2 * Defs.FARM_FOOD,
			"урожай двух полей"):
		return false
	for field in host.st.farms:
		host.sim._ignite(field, Defs.FARM_FIRE)
	host.sim._tick_burn(Defs.FARM_FIRE.time)
	var before := host.st.stock.duplicate()
	host.sim._tick_food(Defs.FOOD_EVERY)
	if not _sync("огород") or not _check(client.st.food_yield() == Defs.GARDEN_FOOD
			and client.st.stock.food == before.food + Defs.GARDEN_FOOD, "огород после пожара"):
		return false
	var farm := host.st.farms[0]
	if not _near(farm):
		return false
	before = host.st.stock.duplicate()
	client._cmd(["repair"])
	var hero: GameState.Hero = host.st.heroes[client.my_id]
	if not _wait(func(): return hero.repair_until > host.st.time, "запрос починки поля"):
		return false
	if not _sync("починка") or not _paid(before, Defs.FARM_RESTORE):
		return false
	if not _check(farm.hp == farm.max_hp and not host.st.farms[1].alive()
			and client.st.food_yield() == Defs.GARDEN_FOOD + Defs.FARM_FOOD, "восстановление поля"):
		return false
	print("Урожай, потеря обоих полей, огород и платная починка совпали")
	return true


func _paths(yard: GameState.Struct) -> bool:
	# Пока результат первой команды ещё не ушёл, оба меню разрешают покупку.
	# У мастерской первым обрабатываем хоста, у казармы — клиента.
	if not _near(_building("workshop")):
		return false
	var before := host.st.stock.duplicate()
	client._cmd(["castle_path", "artillery"])
	host._cmd(["castle_path", "fortifications"])
	if not _wait(func(): return host.sim._say_wait.has(client.my_id), "отказ клиенту у мастерской"):
		return false
	if not _sync("мастерская") or not _paid(before, Defs.WORKSHOP_PATH_COST):
		return false
	if not _check(client.st.workshop_path == "fortifications" and client.refused.has(client.my_id),
			"у мастерской должен победить один хост"):
		return false
	if not _near(yard):
		return false
	before = host.st.stock.duplicate()
	client._cmd(["castle_path", "veterans"])
	if not _wait(func(): return host.st.barracks_path == "veterans", "выбор клиента у казармы"):
		return false
	host._cmd(["castle_path", "recruits"])
	if not _sync("казарма") or not _paid(before, Defs.BARRACKS_PATH_COST):
		return false
	return _check(client.st.workshop_path == "fortifications" and client.st.barracks_path == "veterans"
			and host.refused.has(1), "две независимые специализации и отказ хосту")


func _army() -> bool:
	var yard := host.st.sword_barracks()
	if not _near(yard):
		return false
	var quota := host.st._army_quota("swordsman")
	client._cmd(["army_quota", yard.id, "swordsman", -1])
	host._cmd(["army_quota", yard.id, "swordsman", -1])
	if not _wait(func(): return host.st._army_quota("swordsman") == quota - 2, "две правки квоты"):
		return false
	if not _sync("квоты") or not _check(client.st.army_available() == 2, "два свободных места"):
		return false
	var before := host.st.stock.duplicate()
	host.sim._tick_barracks(float(Defs.STRUCT[yard.kind].every))
	if not _sync("пополнение") or not _paid(before, host.st.recruit_cost("commander")):
		return false
	if not _check(host.st.soldiers.size() == 1, "ожидали одного командира"):
		return false
	var u: GameState.Soldier = host.st.soldiers.values()[0]
	var foe := host.sim.spawn_enemy("ogre", u.pos)
	host.sim._garrison_hit(foe, foe.hp, "sword", u.id)
	if not _sync("ветеран") or not _check(u.kind == "commander" and u.veteran() and u.kills == 1
			and u.xp == floori(foe.max_hp * Defs.XP_DAMAGE) and u.nights == 0, "опыт и добивание"):
		return false
	var old_limit := u.max_hp
	if not _paths(yard) or not _check(u.max_hp > old_limit, "усиление ветерана"):
		return false
	var pantry := host.st.stock.duplicate()
	pantry.food = 2 * Defs.MEAL_COST.food
	host.sim._emit(["stock", pantry])
	if not _sync("перед обедом"):
		return false
	var kind := "hearty" if host.chosen_look == "hero_meshy" else "soup"
	var remote: GameState.Hero = client.st.heroes[client.my_id]
	var dish := client.st.meal_offer(remote, yard.id, kind)
	if not _check(dish.ok, "обед у казармы"):
		return false
	client._cmd(dish.cmd)
	if not _wait(func(): return host.st.meal == kind, "покупка обеда клиентом"):
		return false
	host._cmd(["meal", yard.id, "soup" if kind == "hearty" else "hearty", host.st.day])
	if not _sync("конкурирующие заказы") or not _paid(pantry, dish.cost):
		return false
	var base_hp := u.max_hp
	host.sim._start_night()
	if not _sync("закат") or not _check(client.st.meal == kind and
			(u.max_hp > base_hp) == (kind == "hearty"), "бонус на закате"):
		return false
	# Проверяем отметку ночи на настоящем переходе фаз, пропуская ожидание волны.
	host.sim._tick_phase(Defs.NIGHT_MAX)
	if not _sync("рассвет") or not _check(client.st.day == 2 and u.nights == 1 and client.st.meal == "" and u.max_hp == base_hp, "пережитая ночь"):
		return false
	print("Обед ", kind, " на одну ночь, квоты, еда за пополнение, две конкурирующие покупки и ветеран совпали")
	return true


func _specialties() -> bool:
	var yard := host.st.sword_barracks()
	if not _near(yard):
		return false
	host.sim._emit(["phase", "day", 11, 90.0])
	if not _sync("два накопленных выбора"):
		return false
	var remote: GameState.Hero = client.st.heroes[client.my_id]
	var places := host.st.army_available()
	var first := client.st.specialty_offer(remote, yard.id, "guardian")
	var stale := host.st.specialty_offer(host.st.heroes[1], yard.id, "greatsword")
	if not _check(first.ok and stale.ok, "обоим игрокам предложен выбор"):
		return false
	client._cmd(first.cmd)
	if not _wait(func(): return host.st.specialties.size() == 1, "выбор щитника гостем"):
		return false
	host._cmd(stale.cmd)
	if not _sync("одновременный выбор") or not _check(client.st.specialties == ["guardian"]
			and client.st.specialty_points() == 1 and client.st.army_available() == places + 2,
			"устаревшая команда не должна занимать второй выбор"):
		return false
	client._cmd(["army_quota", yard.id, "guardian", 1])
	if not _wait(func(): return host.st._army_quota("guardian") == 1, "квота щитников"):
		return false
	if not _sync("общие места") or not _check(client.st.army_available() == places + 1, "занято одно место"):
		return false
	print("Специализации совпали, повторный выбор отклонён, одно новое место занято вручную")
	return true


func _reconnect(look: String) -> bool:
	var old := client.my_id
	var saved := _progress(client.st.heroes[old])
	var cooldown: float = client.st.heroes[old].ability_cd[2]
	client.net.close()
	if not _wait(func(): return not host.st.heroes.has(old), "отключение друга"):
		return false
	_close(client)
	# Пока ENet переподключается, реальное время не должно влиять на остаток.
	var left_at := host.st.time
	for i in 15:
		host._tick_sim(NetSession.SNAP_EVERY)
	var elapsed := host.st.time - left_at
	host.received = 0
	if not _join(look):
		return false
	if not _check(client.my_id != old and not client.st.heroes.has(old) and _same_world()
			and saved == _progress(client.st.heroes[client.my_id]), "полный снимок после переподключения"):
		return false
	var h: GameState.Hero = host.st.heroes[client.my_id]
	var remote: GameState.Hero = client.st.heroes[h.id]
	var expected := cooldown - elapsed
	print("Третий приём — было %.2f с, прошло %.2f с, хост %.2f с, клиент %.2f с" % [
			cooldown, elapsed, h.ability_cd[2], remote.ability_cd[2]])
	if not _check(elapsed > 0.0 and expected > 0.0 and is_equal_approx(h.ability_cd[2], expected)
			and is_equal_approx(remote.ability_cd[2], expected) and not HeroTechniques.ready(remote, 3),
			"остаток перезарядки в полном снимке после возврата"):
		return false
	# Команды идут надёжно по порядку. Покупка подтвердит обработку попытки повторить приём.
	client._cmd(["ability", 3, remote.pos + Vector3.BACK])
	client._cmd(["ability_up", 2, 0])
	if not _wait(func(): return h.ability_levels[1] == 1, "команда нового пира"):
		return false
	if not _sync("после возврата") or not _check(h.ability_points == int(saved[4]) - 1 and h.mastery_points == 1, "трата сохранённого очка"):
		return false
	if not _check(not client.casts.has(h.id) and not HeroTechniques.ready(h, 3)
			and is_equal_approx(remote.ability_cd[2], cooldown - (host.st.time - left_at)),
			"повтор третьего приёма до конца перезарядки"):
		return false
	var origin := h.pos
	var dir := Vector3.RIGHT if look == "hero_meshy" else Vector3.LEFT
	client._cmd(["ability", 2, origin + dir * 3.0])
	if not _wait(func(): return h.ability_slot == 2, "второй приём после возврата"):
		return false
	if not _sync("перенос героя"):
		return false
	var own: GameState.Hero = client.st.heroes[client.my_id]
	if not _check(h.pos.distance_to(origin) > 0.5 and own.pos.is_equal_approx(h.pos)
			and client.casts.get(h.id) == 2 and own.ability_cd[1] > 0.0, "перенос своего героя"):
		return false
	print("Новый пир получил прогресс, потратил очко и применил второй приём")
	# Оба приёма уже открыты и восстанавливаются. Два одинаковых запроса
	# до следующего снимка должны купить ровно одну ступень.
	for slot in [2, 3]:
		var before := own.ability_points
		var offer := client.st.ability_offer(own, slot)
		if not _check(offer.ok and offer.level == 1, "ожидали первый ранг"):
			return false
		client._cmd(offer.cmd)
		client._cmd(offer.cmd)
		if not _wait(func(): return h.ability_levels[slot - 1] == 2, "повышение до второго ранга"):
			return false
		if not _sync("покупка при восстановлении") or not _sync("повторный снимок"):
			return false
		if not _check(own.ability_levels[slot - 1] == 2 and own.ability_points == before - 1,
				"клиент потерял очко или новый ранг"):
			return false
	print("Оба приёма на втором уровне, повтор старой команды не списал очков")
	return true
