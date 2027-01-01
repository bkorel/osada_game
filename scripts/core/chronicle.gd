class_name Chronicle
extends RefCounted
## На карте нет новых преград. Герои ищут следы у существующих ориентиров.
## У каждого дела общий для двоих след. 0 — не открыто, 1/2 — выбран путь,
## отрицательное значение — завершено. Только хост может выдать награду.

const TITLES := ["Седьмой огонь", "Чужая печать", "Имена под снегом", "Кому звонит камень"]
const OPENING := [
	"У южного дозора в карауле шестеро. Кто зажёг седьмой огонь? На столбе вырезано имя Лады, дочери мельника.",
	"«Выдать Камень». Под приказом наш герб на сургуче. У дороги — колея от телеги литейщика.",
	"В снегу у дороги лежат дощечки с именами павших. По ночам их читает лич. Кого назовёт, тот встаёт под его знамя.",
	"У реки собрались все четыре знамени. Перед общим штурмом Камень зашептал. Каждый слышит голос кого-то из родных.",
]
const LEADS := [
	["Вывести Ладу", "Предупредить хутор"],
	["Найти литейщика", "Подменить приказ"],
	["Вернуть дощечки", "Отдать их звонарю"],
	["Открыть переправу", "Оставить стражу"],
]
const FOLLOW := [
	["«Сперва маленьких. Их шестеро, я последняя». Лада прячется с детьми под настилом. Собери всех у Камня.",
		"На хуторе ещё светятся окна. Зажги огонь на западном дозоре, пока Орда не вышла на дорогу."],
	["«Видишь медную стружку в сургуче? Моя работа». Литейщик отливал печать для кого-то в замке. Сверь клеймо.",
		"На обороте приказа нарисован брод. Оставь ложный след у восточного моста, и обоз с быками свернёт к старому карьеру."],
	["На одной дощечке знакомый почерк. Собери семьи у западного поля. Пусть родные назовут павших раньше лича.",
		"«Отолью имена на языке колокола, — обещает звонарь. — Кого он назовёт, тот уже не услышит лича»."],
	["Старый пароль знают по обе стороны реки. Зажги фонарь у восточного моста. По огню найдут путь и чужие семьи.",
		"«Стихнет шёпот, кончится осада. А нам и тогда стоять у Камня». Такова последняя клятва стражи."],
]
const FINISH := [
	["Собрать детей у Камня", "Зажечь сигнальный огонь"],
	["Сверить клеймо", "Оставить ложный след"],
	["Прочесть имена", "Поднять колокол"],
	["Зажечь фонарь", "Принести клятву"],
]
const RESULT := [
	["Лада и шестеро детей у Камня. В караульной семь постелей.", "На хуторе увидели огонь и ушли до набега."],
	["Мастер узнал клеймо наместника. С амбаров сорвали печати.", "Под двойным дном телеги нашли список павших."],
	["Родные назвали павших. Над полем впервые тихо.", "Колокол заговорил голосами тех, кто не вернулся."],
	["На обоих берегах зажглись фонари. Переправа открыта.", "Стража приняла ключ. На стене стих шёпот."],
]
const LOST := ["Седьмой огонь погас. Лада не вернулась.", "Телегу увели на восток.", "Дощечки скрылись под снегом.", "За рекой так и не дождались знака."]
const UNFINISHED := [
	["Семерых не успели вывести к Камню.", "На западном дозоре не зажгли огонь для хутора."],
	["Сверить клеймо не успели.", "У моста не оставили ложного следа."],
	["Семьи не успели прочесть имена у поля.", "Колокол так и не подняли."],
	["У моста не зажгли фонарь.", "Клятва стражи так и не прозвучала."],
]
const RUMOURS := [
	["Плот на мели", "У моста спорят плотники и рыбаки. До темноты успеют разгрузить только одну связку.", "Снять брёвна", "Спасти садки"],
	["Каменный дождь", "После обвала близкий к реке склон блестит. Артель просит указать, что везти в замок.", "Собрать плитняк", "Искать жилу"],
	["Брошенный обоз", "В канаве увязла подвода. Хозяин отдаст подковы или кузов тому, кто подскажет дорогу в обход.", "Снять подковы", "Разобрать кузов"],
	["Закрома вдовы", "Хозяйка просит перенести припасы с затопленного двора. Второй раз лодка не пройдёт.", "Вывезти муку", "Забрать жернова"],
]
const PLACES := ["старый южный дозор", "восточный дозор", "правое поле на севере", "западный мост", "Камень души", "западный дозор", "двор у кузницы", "восточный мост", "левое поле на севере", "северо-западный дозор"]
const START := [0, 1, 2, 3]
const NEXT := [[4, 5], [6, 7], [8, 4], [7, 4]]
const VISIT := [[3, 7], [9, 8], [1, 5], [8, 2]]


static func plan(sim: Sim) -> void:
	# Тот же мир воспроизводит встречи, но жеребьёвка не сдвигает случайности боя.
	var saved := sim.rng.state
	var left := [0, 1, 2, 3]
	var data := sim.st.chronicle.duplicate(true)
	data.order = []
	while not left.is_empty():
		data.order.append(left.pop_at(sim.rng.randi_range(0, left.size() - 1)))
	sim.rng.state = saved
	sim._emit(["chronicle", data])


static func _place(st: GameState, id: int) -> Vector3:
	var p: Vector2
	match id:
		0, 1, 5, 9:
			p = WorldMap.OUTPOSTS[{0: 0, 1: 2, 5: 1, 9: 3}[id]]
		2, 8:
			p = Defs.FARM_CENTERS[1 if id == 2 else 0]
		3, 7:
			var x: float = WorldMap.BRIDGE_X[0 if id == 3 else 1]
			p = Vector2(x, st.map.river_z(x) + 8.0)
		4:
			return Defs.SANCTUARY
		_:
			for s: GameState.Struct in st.structs:
				if s.kind == "forge":
					return s.pos
	return Vector3(p.x, st.ground(p.x, p.y), p.y)


static func _gift(reward: Dictionary) -> String:
	var key: String = reward.keys()[0]
	return "%s +%d" % [Defs.RES_NAME[key], reward[key]]


static func chapter(day: int) -> int:
	return clampi(floori(float(day - 1) / Defs.CHAPTER_DAYS), 0, TITLES.size() - 1)


static func memory(st: GameState, n: int) -> String:
	var route: int = st.chronicle.routes[n]
	if route < 0:
		return RESULT[n][-route - 1]
	var final_night := st.is_night() and st.day == (n + 1) * Defs.CHAPTER_DAYS
	if st.day <= Defs.NIGHTS and not final_night and chapter(st.day) <= n and st.over == "":
		return "Дело ещё открыто."
	# На странице летописи под главой всего одна строка. Сохраняем попытку героя.
	return UNFINISHED[n][route - 1] if route > 0 else LOST[n]


static func _echo(st: GameState, n: int, h: GameState.Hero) -> String:
	if n == 0:
		return "«Я учила Ладу читать следы. Этот знак для меня»." if h.look == "hero_red" else "«Я обещал мельнику вернуть дочь до первого снега»."
	var previous: int = st.chronicle.routes[n - 1]
	var delivered := st.rescued[n - 1] > 0
	match n:
		1:
			if previous == -1:
				return ("Муку с мельницы довезли. " if delivered else "Обоза с мельницы не дождались. ") + "Лада читает приказ. «Герб-то наш, а почерк чужой!»"
			if previous == -2:
				return ("Плотники довезли доски с крыш. " if delivered else "Обоз плотников не дошёл. ") + "Гонец с хутора принёс поддельное письмо."
			return "Седьмой огонь погас. Письмо нашли в сумке пропавшего дозора."
		2:
			if previous == -1:
				return ("Ученики довезли железо для печатей. " if delivered else "Обоз учеников не дошёл. ") + "А на первой дощечке — имя самого литейщика."
			if previous == -2:
				return ("Плиты из карьера довезли. " if delivered else "Обоз из карьера не дошёл. ") + "На дощечках те же имена, что в списке под двойным дном."
			return "Телегу увели на восток. Теперь с поля ветер доносит обрывки имён."
		_:
			if previous == -1:
				return ("Зерно для поминального хлеба уже в замке. " if delivered else "Зерна для поминального хлеба не дождались. ") + "За рекой ждут семьи, назвавшие павших."
			if previous == -2:
				return ("Кузнецы привезли скобы. " if delivered else "Обоз кузнецов не дошёл. ") + "С первым ударом колокола смолкли даже волки."
			return "Дощечки скрыл снег. За рекой всё ещё зовут по именам."


static func entry(st: GameState, h: GameState.Hero, visit: bool) -> Dictionary:
	var n := chapter(st.day)
	var day := n * Defs.CHAPTER_DAYS
	var upto := day + Defs.CHAPTER_DAYS
	var data := st.chronicle
	var route: int = data.visits[n] if visit else data.routes[n]
	var step := maxi(0, route - 1)
	var site: int = START[n] if route <= 0 else NEXT[n][step]
	# Следующая ниточка зависит от судьбы людей, а не только от номера дня.
	if route == 0 and not visit and n > 0 and data.routes[n - 1] == -2:
		site = [0, 5, 9, 8][n]
	var row := {"title": TITLES[n], "stage": "Глава %d · %s" % [n + 1, "Поиски" if route == 0 else "Продолжение"], "lore": OPENING[n] if route == 0 else FOLLOW[n][step], "effect": _echo(st, n, h), "target": Vector3.INF, "hint": "", "actions": []}
	var rewards: Array = Defs.TALE_REWARDS[n]
	var labels: Array = LEADS[n] if route == 0 else [FINISH[n][step]]
	if visit:
		var first := day + Defs.ENCOUNTER_START
		upto = first + Defs.ENCOUNTER_SPAN - 1
		if st.day < first or data.order.is_empty():
			return {}
		var v: int = data.order[n]
		if route == 0 and (st.day > upto or (st.day == upto and st.is_night())):
			return {}
		var event: Array = RUMOURS[v]
		row.title = event[0]
		row.stage = "Дорожная встреча"
		row.lore = event[1]
		row.effect = "Выбрать можно один груз на двоих."
		labels = event.slice(2)
		rewards = Defs.ENCOUNTER_REWARDS[v]
	if route < 0:
		row.stage = "Завершено"
		row.lore = labels[-route - 1] if visit else memory(st, n)
		row.effect = ("В замок доставлено · " if visit else "Награда за помощь · ") + _gift(rewards[-route - 1])
		if not visit:
			row.effect += "\nПомощь жителей в ночь %d · %s" % [upto, _support(-route - 1)]
		row.hint = "Следующая глава · день %d" % (day + Defs.CHAPTER_DAYS + 1) if n < TITLES.size() - 1 else "Удержи Камень до конца осады"
		if not visit and st.day > Defs.NIGHTS:
			row.hint = "Осада выиграна · " + str(ending(st)[0])
		return row
	if st.day > upto or (st.day == upto and st.is_night()):
		row.stage = "Упущено"
		row.lore = memory(st, n)
		row.effect = LOST[n] if route > 0 else "В эту ночь жители не смогут помочь."
		return row
	var near := false
	for i in labels.size():
		var choice := i if route == 0 else step
		var place: int = VISIT[data.order[n]][i] if visit else site
		var target := _place(st, place)
		var dist := Vector2(h.pos.x - target.x, h.pos.z - target.z).length()
		var close := dist <= Defs.TALE_REACH
		if i == 0:
			row.target = target
		else:
			row.other = target
			if close:
				row.other = row.target
				row.target = target
		near = near or close
		var info := _gift(rewards[choice])
		if visit:
			info = "%s · %s" % [PLACES[place], info]
		elif route == 0:
			info = "%s → %s" % [PLACES[NEXT[n][choice]], info]
		if not visit:
			info += "\nНочь %d · %s" % [upto, _support(choice)]
		var ok := close and h.alive and h.mount < 0 and st.phase == "day" and st.over == ""
		row.actions.append({"title": labels[i], "target": target, "text": info, "ok": ok, "cmd": ["chronicle", st.day, visit, route, choice]})
	var where: String = "Выбери место встречи" if visit else String(PLACES[site]).left(1).to_upper() + String(PLACES[site]).substr(1)
	if near:
		where = "Выбери действие" if h.mount < 0 and h.alive else "Нужен герой на ногах"
	row.hint = "%s · до заката, день %d" % ["Дождись утра" if st.is_night() else where, upto]
	return row


static func accept(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 5 or not cmd[1] is int or not cmd[2] is bool or not cmd[3] is int or not cmd[4] is int:
		return
	var st := sim.st
	var visit: bool = cmd[2]
	var row := entry(st, h, visit)
	for action: Dictionary in row.get("actions", []):
		if not action.ok or action.cmd != cmd:
			continue
		var data := st.chronicle.duplicate(true)
		var n := chapter(st.day)
		var choice: int = cmd[4]
		var finish: bool = visit or cmd[3] != 0
		if visit:
			data.visits[n] = -choice - 1
		else:
			data.routes[n] = (-1 if finish else 1) * (choice + 1)
		sim._emit(["chronicle", data])
		if finish:
			var gift: Dictionary = Defs.ENCOUNTER_REWARDS[data.order[n]][choice] if visit else Defs.TALE_REWARDS[n][choice]
			var stock := st.stock.duplicate()
			for key in gift:
				stock[key] = int(stock.get(key, 0)) + int(gift[key])
			sim._emit(["stock", stock])
		return


## Жители помогают на решающем штурме этой главы. Укрепление не меняет цену ремонта.
static func guard(st: GameState, kind: String) -> float:
	if not st.is_night() or st.day > Defs.NIGHTS or st.day % Defs.CHAPTER_DAYS != 0:
		return 1.0
	var route: int = st.chronicle.routes[chapter(st.day)]
	if route == -1 and kind == "wall":
		return 1.0 - Defs.TALE_WALL_GUARD * 0.01
	if route == -2 and kind == "gate":
		return 1.0 - Defs.TALE_GATE_GUARD * 0.01
	return 1.0


static func _support(choice: int) -> String:
	return "урон стенам двора −%d%%" % Defs.TALE_WALL_GUARD if choice == 0 else "урон воротам двора −%d%%" % Defs.TALE_GATE_GUARD


## Лада с детьми и хуторяне спаслись ещё до выхода обоза.
## В rescued записана дорога, по которой довезли груз. Кто его вёз, решает глава.
static func _homecoming(st: GameState) -> String:
	var delivered := st.rescued[0] > 0
	match st.chronicle.routes[0]:
		-1:
			return "Лада делит постели. «Вам шесть. Мне седьмая, с красным одеялом!»" + (" Подмастерья довезли муку." if delivered else " Обоз с мельницы не дошёл.")
		-2:
			return "«В окнах хутора темно, — выдохнул гонец. — Успели до набега!»" + (" Плотники довезли доски." if delivered else " Обоз плотников не дошёл.")
		1, 2:
			return memory(st, 0) + " " + LOST[0]
		_:
			return "На столбе дозора пальцы ещё находят имя Лады. " + memory(st, 0)


static func _seal(st: GameState) -> String:
	var delivered := st.rescued[1] > 0
	match st.chronicle.routes[1]:
		-1:
			return "«Клеймо наместника. Сам отливал», — признал литейщик." + (" Ученики довезли железо." if delivered else " Его учеников не дождались.")
		-2:
			return "Ложный след увёл погонщиков к карьеру. Под двойным дном — список павших." + (" Каменотёсы довезли плиты." if delivered else " Плит не дождались.")
		1, 2:
			return memory(st, 1) + " " + LOST[1]
		_:
			return memory(st, 1) + " Чьё клеймо на сургуче, так и не узнали."


static func _names(st: GameState) -> String:
	var delivered := st.rescued[2] > 0
	match st.chronicle.routes[2]:
		-1:
			return "Над полем тихо. Зерно к поминкам довезли." if delivered else "Родные назвали павших, но зерна не дождались."
		-2:
			return "Кузнецы в замке. Колокол поёт за павших." if delivered else "Колокол слышно. Кузнецов всё нет."
		1, 2:
			return UNFINISHED[2][st.chronicle.routes[2] - 1]
		_:
			return memory(st, 2)


static func ending(st: GameState) -> Array:
	var path: Array = st.chronicle.routes
	var delivered := st.rescued[3] > 0
	var wrecked := Escort.wrecked(st, 3)
	var title := "Одинокая крепость"
	var line: String
	if path[3] == -1:
		if path[2] == -1:
			title = "Город двух берегов"
			if delivered:
				line = "Лодочники довезли лес для общей пристани."
			else:
				line = ("Обоз с лесом разбит." if wrecked else "Лес не довезли.") + " Огни переправы горят."
		else:
			title = "Первая переправа"
			line = "Лес для пристани довезли." if delivered else "Лес не довезли."
			if wrecked:
				line = "Обоз с лесом разбит."
			line += " В лодке — семья из лагеря врага."
	elif path[3] == -2:
		title = "Живая стража" if path[2] == -2 else "Последняя клятва"
		if wrecked:
			line = "Обоз разбит. Стража у Камня всё ждёт родных."
		elif delivered:
			# После рассвета самой повозки уже нет, а кристаллы со склада могли потратить.
			var goods := Escort.surviving(st, 3, st.escort_cargo[3])
			line = "К стражам пришли родные. " + ("Один осколок поёт." if goods.crystal == 1 else "Оба осколка поют.")
		else:
			line = "Стража у Камня всё ждёт своих с того берега."
	else:
		line = "Камень уцелел. " + (UNFINISHED[3][path[3] - 1] if path[3] > 0 else LOST[3])
	return [title, _names(st) + " " + line, _homecoming(st), _seal(st)]
