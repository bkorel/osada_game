class_name WildQuests
extends RefCounted
## Записи принадлежат облику, а не номеру соединения. Помощь второго героя
## разрешена, но начать дело и участвовать в нём нужно самому.

const TITLES := ["Лес · Волчий след", "Лес · Сердце рощи", "Лес · Два алтаря"]
const LORES := [
	"Изучи три следа по порядку. До заката одолей лютоволка. Ударь его сам и не отходи от логова дальше %d м.",
	"До заката защити росток от гоблинов. Хотя бы одного рани сам. Держись в пределах %d м от ростка.",
	"Камень выпал из гнезда в старом алтаре. Подними его у разбитого жертвенника и донеси до второго. После гибели ищи камень там, где он упал.",
]
const ITEMS := {
	"hero_meshy": [["wolf_fang", "Клык чащи"], ["grove_bark", "Кора хранителя"], ["altar_guard", "Печать утёса"]],
	"hero_red": [["wolf_nock", "Волчья зарубка"], ["grove_clasp", "Смоляная пряжка"], ["altar_dew", "Капля истока"]],
}
const HUNT := 0
const GROVE := 1
const ALTAR := 2


static func _effect(key: String) -> String:
	match key:
		"wolf_fang":
			return "Базовый урон меча +%d" % Defs.WILD_SWORD
		"wolf_nock":
			return "Базовый урон болта +%d" % Defs.WILD_BOLT
		"grove_bark":
			return "Максимальное здоровье +%d" % Defs.WILD_HEALTH
		"grove_clasp":
			return "Уклонение восстанавливается на %s с быстрее" % String.num(Defs.WILD_DODGE, 2).replace(".", ",")
		"altar_guard":
			return "Входящий урон снижен на %d%%" % Defs.WILD_GUARD
		"altar_dew":
			return "Восстановление здоровья в замке +%d в секунду" % Defs.WILD_REGEN
	return ""


static func _at(st: GameState, q: int, step: int) -> Vector3:
	var p := WorldMap.cell_center(st.wild_sites[q][step])
	p.y = st.ground(p.x, p.z)
	return p


static func point(st: GameState, q: int, data: Dictionary) -> Vector3:
	if data.get("done", false) or st.wild_sites[q].is_empty():
		return Vector3.INF
	# Напарник может прийти уже на новую поляну. Текущий бой остаётся
	# там, где его начали, с теми же нападающими и здоровьем побега.
	if data.has("arena"):
		return data.arena
	if q == ALTAR:
		if data.get("carrying", false):
			return _at(st, q, 1)
		if data.has("drop"):
			var p: Vector3 = data.drop
			p.y = st.ground(p.x, p.z)
			return p
	return _at(st, q, data.get("step", 0))


static func _entry(st: GameState, h: GameState.Hero, q: int, data: Dictionary) -> Dictionary:
	var item: Array = ITEMS[h.look][q]
	var done: bool = data.get("done", false)
	var foes: Array = data.get("foes", [])
	var step: int = data.get("step", 0)
	var carrying: bool = data.get("carrying", false)
	var row := {"title": TITLES[q], "tab": "wild%d" % q, "wild": q, "stage": "Личная тропа", "lore": LORES[q] if q == ALTAR else LORES[q] % Defs.WILD_ARENA,
			"effect": "%s  ·  %s" % [item[1], _effect(item[0])], "hint": "", "target": Vector3.INF,
			"actions": [], "done": done, "step": step, "foes": foes, "hp": data.get("hp", Defs.WILD_HEART_HP),
			"carrying": carrying, "dropped": data.has("drop"), "artifact": item[1]}
	if done:
		row.stage = "Завершено · Личный артефакт"
		row.hint = "Артефакт действует до конца партии."
		return row
	if st.wild_sites[q].is_empty():
		row.hint = "Тропа недоступна."
		return row
	var target := point(st, q, data)
	var title := ""
	var detail := ""
	match q:
		HUNT:
			row.stage = "Следы %d из %d" % [step, st.wild_sites[q].size()]
			title = "Изучить след"
			detail = "Найти следующий отпечаток"
			if step == st.wild_sites[q].size() - 1:
				title = "Выманить зверя"
				detail = "Здесь прячется лютоволк"
		GROVE:
			row.stage = "Побег · Здоровье %d из %d" % [ceili(row.hp), Defs.WILD_HEART_HP]
			title = "Защитить рощу"
			detail = "Отразить атаку · Врагов %d" % Defs.WILD_PACK[GROVE].size()
		ALTAR:
			title = "Поднять камень"
			detail = "Доставить к целому алтарю"
			if carrying:
				row.stage = "Камень с тобой · Пройдено %d м" % data.walk
				title = "Вернуть камень"
				detail = "Вложить в гнездо алтаря"
			elif data.has("drop"):
				row.stage = "Камень обронен"
	row.target = target
	if not foes.is_empty():
		if q == HUNT:
			row.stage = "Следы найдены · Охота"
		row.hint = "Осталось врагов %d · Не уходи дальше %d м." % [foes.size(), Defs.WILD_ARENA]
		row.hint += "\nТвой удар засчитан." if data.get("hit", false) else "\nНанеси урон сам, даже если тебе помогают."
		return row
	var reason := ""
	if not h.alive or h.mount >= 0 or not h.pos.is_finite() or st.over != "":
		reason = "Нужен живой герой на ногах."
	elif st.is_night():
		reason = "Дождись дня."
	elif Vector2(h.pos.x - target.x, h.pos.z - target.z).length() > Defs.WILD_REACH:
		reason = "Подойди ближе. Ищи лесной знак."
	elif st.map.crater_blocks(WorldMap.cell_of(target.x, target.z)):
		reason = "Тропу преградила воронка."
	elif carrying and data.walk < Defs.WILD_WALK:
		reason = "Донеси камень пешком."
	elif q != ALTAR and step == st.wild_sites[q].size() - 1 and WildSites.spawns(st, target, q).is_empty():
		reason = "Восстанови проход к поляне."
	row.hint = reason if reason != "" else "Ты на месте."
	if data.has("lost") and not carrying:
		row.hint = data.lost + "\n" + row.hint
	row.actions.append({"title": title, "text": detail, "ok": reason == "", "cmd": ["wild", q, data.get("rev", 0)]})
	return row


static func entries(st: GameState, h: GameState.Hero) -> Array:
	st.wild_layout()
	var book: Dictionary = st.wild.get(h.look, {})
	var out := []
	for q in TITLES.size():
		out.append(_entry(st, h, q, book.get(q, {})))
	return out


## Каждый шаг передаётся целиком. Одинаковую команду из старой страницы
## нельзя использовать для другого следа или повторного вызова засады.
static func _write(sim: Sim, look: String, q: int, data: Dictionary) -> void:
	data.rev = data.get("rev", 0) + 1
	sim._emit(["wild", look, q, data])


static func accept(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 3 or not cmd[1] is int or not cmd[2] is int or cmd[1] < 0 or cmd[1] >= TITLES.size():
		return
	var q: int = cmd[1]
	var st := sim.st
	st.wild_layout()
	var data: Dictionary = st.wild.get(h.look, {}).get(q, {}).duplicate(true)
	var row := _entry(st, h, q, data)
	if row.actions.is_empty() or not row.actions[0].ok or cmd != row.actions[0].cmd:
		return
	data.erase("lost")
	if q == ALTAR:
		if row.carrying:
			# Между двумя тиками могла прийти новая координата.
			if _carried(sim, h, data):
				_complete(sim, h, q, st.wild[h.look][q].duplicate(true))
			return
		data.carrying = true
		data.walk = data.get("walk", 0)
		data.erase("drop")
		sim._wild_steps[h.look] = {"last": h.pos, "distance": float(data.walk)}
	elif row.step + 1 < st.wild_sites[q].size():
		data.step = row.step + 1
	else:
		var spawn := WildSites.spawns(st, row.target, q)
		if spawn.is_empty():
			return
		data.foes = []
		data.arena = row.target
		data.hit = false
		data.hp = Defs.WILD_HEART_HP
		# Охрана леса не участвует в волне и не сдвигает выбор штурма.
		var saved := sim.rng.state
		for i in spawn.size():
			var kind: String = Defs.WILD_PACK[q][i]
			var base: int = sim._night_bases(Defs.ENEMIES[kind].faction)[0]
			var e := sim.spawn_enemy(kind, spawn[i], base)
			e.wild_owner = h.look
			e.home = row.target
			data.foes.append(e.id)
		sim.rng.state = saved
	_write(sim, h.look, q, data)


static func _complete(sim: Sim, h: GameState.Hero, q: int, data: Dictionary) -> void:
	data.done = true
	data.carrying = false
	data.foes = []
	data.erase("arena")
	_write(sim, h.look, q, data)
	var before := h.max_hp
	var gifts := h.relics.duplicate()
	gifts[ITEMS[h.look][q][0]] = 1
	sim._emit(["relic", h.id, h.look, gifts])
	h.hp += h.max_hp - before
	if q == ALTAR:
		sim._wild_steps.erase(h.look)


static func contact(sim: Sim, e: GameState.Enemy) -> void:
	var q := HUNT if e.kind == "wolf" else GROVE
	var data: Dictionary = sim.st.wild[e.wild_owner][q]
	if not data.hit:
		var copy := data.duplicate(true)
		copy.hit = true
		_write(sim, e.wild_owner, q, copy)


static func attack(sim: Sim, e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	if sim._xz(e.pos, e.home) <= float(d.reach) + Defs.WILD_HEART_RADIUS and sim._clear(e.pos, e.home, false):
		sim._face(e, e.home, dt)
		sim._begin(e, -1, -1)
	else:
		sim._steer(e, d, e.home, dt, 1.0)


static func hit(sim: Sim, e: GameState.Enemy, d: Dictionary) -> void:
	if sim._xz(e.pos, e.home) > float(d.reach) + Defs.WILD_HEART_RADIUS or not sim._clear(e.pos, e.home, false):
		return
	var data: Dictionary = sim.st.wild[e.wild_owner][GROVE].duplicate(true)
	data.hp = maxf(0.0, data.hp - float(d.dmg))
	_write(sim, e.wild_owner, GROVE, data)


static func _stop(sim: Sim, look: String, q: int, data: Dictionary, reason: String) -> void:
	for id in data.foes:
		var e: GameState.Enemy = sim.st.enemies.get(id)
		if e != null and e.alive and e.wild_owner == look:
			sim._forget_enemy(e)
	_write(sim, look, q, {"rev": data.rev, "step": data.get("step", 0), "lost": reason})


static func _fight(sim: Sim, h: GameState.Hero, q: int, data: Dictionary) -> void:
	var center := point(sim.st, q, data)
	if sim.st.is_night() or not h.alive or h.mount >= 0 or sim._xz(h.pos, center) > Defs.WILD_ARENA:
		_stop(sim, h.look, q, data, "Бой прерван. Днём можно начать снова.")
		return
	if data.hp <= 0.0:
		_stop(sim, h.look, q, data, "Росток погиб. Защити новый побег.")
		return
	var left := []
	for id in data.foes:
		var e: GameState.Enemy = sim.st.enemies.get(id)
		if e == null or e.wild_owner != h.look:
			_stop(sim, h.look, q, data, "Враги ушли. Можно повторить.")
			return
		if e.alive:
			left.append(id)
	if left.size() == data.foes.size():
		return
	if left.is_empty() and not data.hit:
		_stop(sim, h.look, q, data, "Нужно самому участвовать в бою.")
		return
	var copy := data.duplicate(true)
	copy.foes = left
	if left.is_empty():
		_complete(sim, h, q, copy)
	else:
		_write(sim, h.look, q, copy)


static func _drop(sim: Sim, h: GameState.Hero, data: Dictionary) -> void:
	var copy := data.duplicate(true)
	var leg: Dictionary = sim._wild_steps.get(h.look, {})
	var at: Vector3 = leg.get("last", h.pos)
	copy.carrying = false
	if at.is_finite() and (sim.st.hero_fits(at.x, at.z) or sim.map.crater_blocks(WorldMap.cell_of(at.x, at.z))):
		copy.drop = at
		# Путь к обронённому камню ещё не проверяли. Яма могла появиться
		# под ногами до гибели носильщика или преградить дорогу позже.
		sim.st._wild_checked = -1
	else:
		copy.walk = 0
	sim._wild_steps.erase(h.look)
	_write(sim, h.look, ALTAR, copy)


## Носильщик оставляет камень в последней точке своего пути. Перенос
## героя или вход под новым сетевым номером не переносит камень к замку.
static func _carried(sim: Sim, h: GameState.Hero, data: Dictionary) -> bool:
	var leg: Dictionary = sim._wild_steps.get(h.look, {})
	if leg.is_empty() or not h.alive or h.mount >= 0 or not h.pos.is_finite() \
			or sim._xz(h.pos, leg.last) > Defs.WILD_STEP_LIMIT:
		_drop(sim, h, data)
		return false
	leg.distance += sim._xz(h.pos, leg.last)
	leg.last = h.pos
	if int(leg.distance) != data.walk:
		var copy := data.duplicate(true)
		copy.walk = int(leg.distance)
		_write(sim, h.look, ALTAR, copy)
	return true


static func tick(sim: Sim) -> void:
	for h: GameState.Hero in sim.st.heroes.values():
		var book: Dictionary = sim.st.wild.get(h.look, {})
		for q: int in book:
			var data: Dictionary = book[q]
			if data.get("carrying", false):
				_carried(sim, h, data)
			elif not data.get("foes", []).is_empty():
				_fight(sim, h, q, data)


static func leave(sim: Sim, h: GameState.Hero) -> void:
	var book: Dictionary = sim.st.wild.get(h.look, {})
	for q: int in book:
		var data: Dictionary = book[q]
		if data.get("carrying", false):
			_drop(sim, h, data)
		elif not data.get("foes", []).is_empty():
			_stop(sim, h.look, q, data, "Бой прерван. Можно повторить.")
