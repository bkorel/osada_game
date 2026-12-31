class_name Chronicle
extends RefCounted
## На карте нет новых преград. Герои ищут следы у существующих ориентиров.
## У каждого дела общий для двоих след. 0 — не открыто, 1/2 — выбран путь,
## отрицательное значение — завершено. Только хост может выдать награду.

const TITLES := ["Седьмой огонь", "Чужая печать", "Имена под снегом", "Кому звонит камень"]
const OPENING := [
	"У южного дозора зажгли седьмой огонь. В карауле всего шестеро. На столбе вырезано имя Лады, дочери мельника.",
	"Пришёл приказ выдать Камень. На сургуче наш герб. У дороги остался след от телеги литейщика.",
	"У дороги лежат дощечки. На каждой имя. Лич читает их по ночам, и павшие встают под его знамёна.",
	"У реки замечены все четыре знамени. Все слышат из Камня голоса родных. До общего штурма осталось мало времени.",
]
const LEADS := [
	["Вывести Ладу", "Предупредить хутор"],
	["Найти литейщика", "Подменить приказ"],
	["Вернуть дощечки", "Отдать их звонарю"],
	["Открыть переправу", "Оставить стражу"],
]
const FOLLOW := [
	["Лада прячется под настилом. Она привела за собой шестерых детей. У Камня для них держат место.", "На хуторе ещё горят окна. Передай знак с западного дозора, пока на дороге не появилась Орда."],
	["В оттиске застряла медная стружка. Старый мастер отливал печать для того, кто прячется в замке.", "На обороте нарисован брод. Оставь ложный след у моста. Обоз с тягловыми быками свернёт к старому карьеру."],
	["На одной дощечке знакомый почерк. Собери семьи у западного поля. Пусть каждое имя первым назовёт кто-то живой.", "Звонарь обещал отлить язык колокола с именами павших. Тот, чьё имя прозвучит, больше не услышит лича."],
	["У моста нужен фонарь. Старый пароль известен обеим сторонам. Этой ночью по дороге пойдут и чужие семьи.", "У Камня можно принести последнюю клятву. Тогда голоса стихнут, а стражи останутся здесь, даже когда осада кончится."],
]
const FINISH := [
	["Собрать детей у Камня", "Зажечь сигнальный огонь"],
	["Сверить клеймо", "Оставить ложный след"],
	["Прочесть имена", "Поднять колокол"],
	["Зажечь фонарь", "Принести клятву"],
]
const RESULT := [
	["Лада жива. В караульной теперь семь постелей.", "Хутор опустел до набега. В окнах дозора темно."],
	["Мастер узнал клеймо наместника. Горожане сорвали печати с амбаров.", "Погонщики бросили обоз. Из-под двойного дна достали список павших."],
	["Семьи забрали имена. Ночью над полем впервые тихо.", "Колокол заговорил голосами тех, кто не вернулся."],
	["На обоих берегах зажглись фонари. К утру здесь будет пристань.", "Стража приняла ключи. С крепостной стены больше не слышно шёпота."],
]
const LOST := ["Седьмой огонь погас. Лада не вернулась.", "Телегу увели за восточные ворота.", "Дощечки скрылись под снегом.", "У брода так и не дождались знака."]
const RUMOURS := [
	["Плот на мели", "У моста спорят плотники и рыбаки. До темноты успеют разгрузить только одну связку.", "Снять брёвна", "Спасти садки"],
	["Каменный дождь", "После обвала близкий к реке склон блестит. Артель просит указать, что везти в замок.", "Собрать плитняк", "Искать жилу"],
	["Брошенный обоз", "В канаве увязла подвода. Хозяин отдаст упряжь или кузов тому, кто подскажет дорогу в обход.", "Снять подковы", "Разобрать кузов"],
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
	return LOST[n] if final_night or chapter(st.day) > n or st.over != "" else "Дело ещё открыто."


static func _echo(st: GameState, n: int, h: GameState.Hero) -> String:
	match n:
		0:
			return "«Я учила Ладу читать следы. Этот знак для меня»." if h.look == "hero_red" else "«Я обещал мельнику вернуть дочь до первого снега»."
		1:
			return "Лада узнала чужой почерк на приказе." if st.chronicle.routes[0] == -1 else "С хутора пришёл гонец с поддельным письмом." if st.chronicle.routes[0] == -2 else "В сумке пропавшего дозора нашли письмо."
		2:
			return "На первой дощечке имя литейщика." if st.chronicle.routes[1] == -1 else "Список из обоза совпадает с именами на дощечках." if st.chronicle.routes[1] == -2 else "Ветер доносит с поля обрывки имён."
		_:
			return "На другом берегу ждут семьи, вернувшие имена." if st.chronicle.routes[2] == -1 else "С первым ударом колокола смолкли даже волки." if st.chronicle.routes[2] == -2 else "За рекой всё ещё зовут по именам."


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
		row.lore = labels[-route - 1] if visit else RESULT[n][-route - 1]
		row.effect = "В замок доставлено · " + _gift(rewards[-route - 1])
		if not visit:
			row.effect += "\nПомощь жителей в ночь %d · %s" % [upto, _support(-route - 1)]
		row.hint = "Следующая глава · день %d" % (day + Defs.CHAPTER_DAYS + 1) if n < TITLES.size() - 1 else "Удержи Камень до конца осады"
		return row
	if st.day == upto and st.is_night():
		row.stage = "Упущено"
		row.lore = LOST[n]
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
	if not st.is_night() or st.day % Defs.CHAPTER_DAYS != 0:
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
			return "В караульной Лада отсчитывает детям шесть постелей. «Чур, седьмая моя!»" + (" Подмастерья довезли муку." if delivered else "")
		-2:
			return "«Хутор пуст. Успели до набега!» — выдыхает гонец. В окнах дозора темно." + (" Плотники довезли доски." if delivered else "")
		_:
			return "На столбе у южного дозора её имя читается на ощупь. " + memory(st, 0)


static func _seal(st: GameState) -> String:
	var delivered := st.rescued[1] > 0
	match st.chronicle.routes[1]:
		-1:
			return "«Клеймо наместника!» — ахнул литейщик. Горожане сорвали печати с амбаров." + (" Ученики довезли железо." if delivered else "")
		-2:
			return memory(st, 1) + (" Каменотёсы довезли плиты." if delivered else "")
		_:
			return memory(st, 1)


static func ending(st: GameState) -> Array:
	var path: Array = st.chronicle.routes
	var title := "Одинокая крепость"
	var line := "Камень уцелел. По ту сторону реки некому ответить на звон."
	if path[3] == -1:
		title = "Город двух берегов" if path[2] == -1 else "Первая переправа"
		line = "С обеих сторон реки несут камни для общей пристани." if path[2] == -1 else "Первая лодка привозит домой семью из вражеского лагеря."
	elif path[3] == -2:
		title = "Живая стража" if path[2] == -2 else "Последняя клятва"
		line = "В колоколе звучат все имена. Ночью часовые больше не одни." if path[2] == -2 else "У стен опять ставят дома. За Камнем присмотрит сменный караул."
	return [title, line, _homecoming(st), _seal(st)]
