class_name HeroRelics
extends RefCounted
## У каждого героя две записи. Ключ находки включает постоянный эффект,
## а ключ выбранного в кузнице дара хранит его силу до конца партии.

const ITEMS := {
	"hero_meshy": [
		{"key": "oak", "title": "Дубовый зубец", "gifts": ["repel", "heart"],
			"lore": "От щита дозорного осталась одна щепка. На ней до сих пор виден след топора."},
		{"key": "bell", "title": "Язычок переправы", "gifts": ["anvil", "echo"],
			"lore": "Мостовой сторож бил в колокол трижды. На третий звон опускали решётку."},
	],
	"hero_red": [
		{"key": "feather", "title": "Перо Белокрылки", "gifts": ["barb", "flurry"],
			"lore": "Соколиха вернулась на пустой пост и до рассвета кружила над дорогой."},
		{"key": "shuttle", "title": "Челнок Рябинки", "gifts": ["spring", "shower"],
			"lore": "Рябинка плела у моста рыбацкие сети. Свою первую тетиву я сплела у неё."},
	],
}

# Номер приёма, на который действует дар. «Наковальня» усиливает обычную серию мечом.
const _GIFT_SKILLS := {"repel": 1, "heart": 1, "echo": 1, "barb": 1, "flurry": 1, "spring": 2, "shower": 3}


static func _number(value: float) -> String:
	return String.num(value, 2).replace(".", ",")


static func _passive(key: String) -> String:
	match key:
		"oak":
			return "Радиус кругового удара +%s м" % _number(Defs.RELIC_SPIN_RADIUS)
		"bell":
			return "На продолжение серии мечом есть ещё %s с" % _number(Defs.RELIC_COMBO_WINDOW)
		"feather":
			return "Веер выпускает ещё по %d стреле с каждого края" % Defs.RELIC_FAN_PAIRS
		"shuttle":
			return "Базовая перезарядка арбалета короче на %s с" % _number(Defs.RELIC_BOLT_TIME)
	return ""


static func _gift_text(key: String, rank: int) -> String:
	var gift: Dictionary = Defs.RELIC_GIFTS[key]
	return gift.text % _number(gift.steps[rank])


## Приём нужен только для эффекта. Выбрать и усилить дар можно заранее.
static func _skill_hint(h: GameState.Hero, key: String, entry: Dictionary) -> void:
	var slot: int = _GIFT_SKILLS.get(key, 0)
	entry.needs_unlock = slot > 0 and HeroTechniques.power(h, slot) == 0.0
	entry.skill_hint = "Приём не нужен"
	if slot > 0:
		var title := HeroTechniques.title(h.look, slot)
		entry.skill_hint = ("Открой «%s»" if entry.needs_unlock else "«%s» открыт") % title


static func _chosen(h: GameState.Hero, item: Dictionary) -> String:
	for key: String in item.gifts:
		if h.relics.has(key):
			return key
	return ""


static func stage(h: GameState.Hero, slot: int) -> int:
	var item: Dictionary = ITEMS[h.look][slot]
	if not h.relics.has(item.key):
		return 0
	return 1 + int(h.relics.get(_chosen(h, item), 0))


## Усиление до III и испытание можно завершить в любом порядке.
## На IV ступень переходим сразу, без второй команды или повторного выбора.
static func event(h: GameState.Hero, key: String, next: Dictionary) -> Array:
	if next[key] == 2 and next.get("trial_" + key, 0) >= Defs.RELIC_GIFTS[key].goal:
		next[key] = 3
	return ["relic", h.id, h.look, next]


static func advance(sim: Sim, h: GameState.Hero, key: String, amount: int = 1) -> void:
	if amount <= 0 or h.relics.get(key, 0) not in [1, 2]:
		return
	var gift: Dictionary = Defs.RELIC_GIFTS[key]
	var counter := "trial_" + key
	var done: int = h.relics.get(counter, 0)
	if done >= gift.goal:
		return
	var next := h.relics.duplicate()
	next[counter] = mini(done + amount, gift.goal)
	sim._emit(event(h, key, next))
	if next[counter] == gift.goal:
		var result := "IV ступень" if next[key] == 3 else "Испытание пройдено. Усиль дар в дневнике"
		sim._say(h.id, "%s · %s" % [gift.title, result])


## От обычной стрелы и орудия отметка не приходит. У веера общий список целей,
## строения в нём имеют отрицательные ключи. Считаем залп ровно на втором враге.
static func arrow_hit(sim: Sim, h: GameState.Hero, shot: GameState.Shot) -> void:
	if shot.trial == "flurry":
		var hits := 0
		for id: int in shot.hit:
			if id > 0:
				hits += 1
		if hits != Defs.RELIC_GROUP_HITS:
			return
	advance(sim, h, shot.trial)


static func _action(key: String, rank: int, title: String, text: String, reason: String) -> Dictionary:
	return {"title": title, "text": text + " · Бесплатно", "ok": reason == "", "cmd": ["relic", key, rank]}


static func entries(st: GameState, h: GameState.Hero, reason: String) -> Array:
	var rows := []
	for item: Dictionary in ITEMS[h.look]:
		var row := {"title": item.title, "stage": "Поиск", "lore": item.lore, "effect": _passive(item.key),
			"hint": "", "target": Vector3.INF, "actions": []}
		var gift := _chosen(h, item)
		if not h.relics.has(item.key):
			_find(st, h, item, row, reason)
		elif gift == "":
			_forge(st, h, rows.size(), item, row, reason)
		else:
			_strengthen(st, h, rows.size(), gift, row, reason)
		rows.append(row)
	return rows


static func _find(st: GameState, h: GameState.Hero, item: Dictionary, row: Dictionary, reason: String) -> void:
	var first: bool = item.key == "oak" or item.key == "feather"
	var east := h.look == "hero_red"
	var place := "Старый южный дозор за воротами" if first else "Ближний край %s моста" % ("восточного" if east else "западного")
	# Вышку можно построить в другом месте. След у старого дозора остаётся.
	if first:
		var post: Vector2 = WorldMap.OUTPOSTS[0]
		row.target = Vector3(post.x, st.ground(post.x, post.y), post.y)
	else:
		# Ближний берег остаётся доступным и после разрушения моста.
		for s in st.structs:
			if s.kind == "bridge" and (s.pos.x > 0.0) == east:
				var point := s.pos + Vector3.BACK * Defs.RELIC_BRIDGE_OFFSET
				row.target = Vector3(point.x, st.ground(point.x, point.z), point.z)
				break
	if reason == "":
		if st.phase != "day":
			reason = "Дождись дня"
		elif Vector2(h.pos.x - row.target.x, h.pos.z - row.target.z).length() > Defs.REACH:
			reason = "Подойди днём"
	row.hint = place + " · " + (reason if reason != "" else "Можно поднять")
	row.actions.append(_action(item.key, 1, "Подобрать", row.effect, reason))


## До выбора показываем тот же срок, по которому затем разрешим усиление.
static func _upgrade_wait(st: GameState, h: GameState.Hero, slot: int) -> String:
	var nights: int = Defs.RELIC_NIGHTS[slot]
	var level: int = Defs.RELIC_LEVEL[slot]
	if st.day - 1 >= nights or (st.day >= nights and h.level >= level):
		return ""
	return "Усиление с %d-го дня или с %d-го при уровне %d (%d опыта)" % [
		nights + 1, nights, level, Defs.HERO_LEVEL_XP[level - 1]]


static func _forge(st: GameState, h: GameState.Hero, slot: int, item: Dictionary, row: Dictionary, reason: String) -> void:
	row.stage = "I · Находка  ·  Личный выбор без отмены"
	var forge := st.forge_in_reach(h)
	if forge == null:
		for s in st.structs:
			if s.kind == "forge":
				forge = s
				break
		if reason == "":
			if forge == null or not forge.built:
				reason = "Построй кузницу во дворе"
			elif not forge.alive():
				reason = "Восстанови кузницу"
			else:
				reason = "Подойди к кузнице"
	if forge != null:
		row.target = forge.pos
	row.hint = (reason + " · " if reason != "" else "") + "Выбери один дар до конца партии"
	var wait := _upgrade_wait(st, h, slot)
	row.upgrade = wait if wait != "" else "Можно усилить сразу после выбора"
	row.progress = "Уровень %d · Опыт %d" % [h.level, h.xp]
	for key: String in item.gifts:
		var action := _action(key, 1, Defs.RELIC_GIFTS[key].title, _gift_text(key, 1), reason)
		_skill_hint(h, key, action)
		action.upgraded = _gift_text(key, 2)
		row.actions.append(action)


static func _strengthen(st: GameState, h: GameState.Hero, slot: int, gift: String, row: Dictionary, reason: String) -> void:
	var rank: int = h.relics[gift]
	var info: Dictionary = Defs.RELIC_GIFTS[gift]
	row.stage = ["", "II · ", "III · ", "IV · "][rank] + info.title
	row.trial = {"task": info.task, "goal": info.goal, "count": h.relics.get("trial_" + gift, 0),
		"reward": _gift_text(gift, 3), "earned": rank == 3}
	# Находка работает и тогда, когда дар ещё ждёт открытия приёма.
	row.passive = row.effect
	row.effect = _gift_text(gift, rank)
	_skill_hint(h, gift, row)
	if row.needs_unlock:
		row.skill_hint = "Дар пока не действует. " + row.skill_hint
		row.unlock_cost = st.ability_offer(h, _GIFT_SKILLS[gift]).cost
	if rank == 3:
		row.hint = "Дар действует до конца партии"
		return
	if rank == 2:
		row.hint = "Заверши личное испытание, и дар усилится автоматически"
		return
	if reason == "":
		reason = _upgrade_wait(st, h, slot)
		if reason != "":
			reason += ". Сейчас день %d, уровень %d (%d опыта)" % [st.day, h.level, h.xp]
	row.hint = reason if reason != "" else "Можно усилить дар прямо здесь"
	var ready: bool = row.trial.count >= row.trial.goal
	var title := "Усилить сразу до IV ступени" if ready else "Усилить до III ступени"
	row.actions.append(_action(gift, 2, title, _gift_text(gift, 3 if ready else 2), reason))
