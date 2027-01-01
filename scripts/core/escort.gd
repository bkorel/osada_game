class_name Escort
extends RefCounted
## Глава уже решена. По какой дороге вывести людей, герои выбирают отдельно.
## Карта и дневник общие для хоста и клиента, ход и состав засады ведёт только хост.

const TITLES := ["Последняя подвода", "Повозка мастера", "Сани у леса", "С того берега"]
const LORE := [
	["«Дети у Камня? Тогда и мы за ними». У подмастерьев с мельницы последние мешки муки.",
		"Хуторяне успели уйти. Плотники задержались, чтобы вывезти доски с разобранных крыш."],
	["Литейщик узнал клеймо наместника. У его учеников — железные заготовки для новых печатей.",
		"Погонщики бросили у карьера телегу без колеса. У каменотёсов свой груз — плиты для ворот."],
	["«Всех поимённо вспомнили. Теперь бы хлеба к поминкам». Старики взяли в амбаре зерно.",
		"Колокол зазвонил. Кузнецы разобрали леса и сняли железные скобы, на которых его поднимали."],
	["«По огням дорогу найдём. А где причалить?» Лодочники приготовили лес для общей пристани.",
		"Стража осталась у Камня. Семьи стражей переправили через реку два осколка. «Слышите? Они всё ещё поют»."],
]
const ARRIVED := [
	["Подмастерья с мельницы добрались до замка. «Лада, пересчитай мешки! Всю муку довезли».",
		"Плотники довезли доски с хутора. «Вот теперь и крыши наши за стенами!»"],
	["Ученики литейщика привезли железо для новых печатей. «Теперь уж глядите, чьё на них клеймо».",
		"Телега без колеса так и лежит у карьера. А каменотёсы со своими плитами для ворот уже в замке."],
	["Старики довезли зерно для поминального хлеба. «Пока сами помним имена, пусть поле молчит».",
		"«Вот на этих скобах и подняли колокол». Кузнецы со своим грузом добрались до замка."],
	["Лодочники довезли лес. «Наш берег, ваш берег… А пристань у нас будет общая!»",
		"Семьи добрались до стражей. С ними оба осколка. У Камня шёпот стих, а осколки всё ещё поют."],
]
const UNDELIVERED := [
	["Лада и шестеро детей у Камня. Муку с мельницы не довезли.",
		"Хуторяне ушли до набега. Доски с разобранных крыш до замка не дошли."],
	["Печати с амбаров сорвали. Железо для новых печатей не довезли.",
		"Список павших нашли под двойным дном. Плит для ворот из карьера не дождались."],
	["Семьи назвали павших. Зерно для поминального хлеба не довезли.",
		"Колокол слышен и сейчас. Обоз кузнецов со скобами до замка не дошёл."],
	["Фонари по-прежнему отмечают переправу. Лес для пристани не довезли.",
		"Стража держит клятву у Камня. Обоз с двумя поющими осколками не дошёл."],
]
const FROM := ["Южный дозор", "Восточный дозор", "Западный дозор", "Западный мост"]
const TO := ["к южным воротам", "к южной развилке", "к западной стене", "к северо-западному дозору"]
const VIA := ["Через восточный луг", "По южной опушке", "Вдоль леса", "Через западное поле"]
# Старт на дороге, поворот обхода, место передачи груза за внешним рвом.
const SITES := [
	[Vector2i(1, 57), Vector2i(15, 45), Vector2i(1, 35)],
	[Vector2i(45, 43), Vector2i(29, 57), Vector2i(11, 43)],
	[Vector2i(-43, 43), Vector2i(-57, 27), Vector2i(-45, 9)],
	[Vector2i(-31, -55), Vector2i(-21, -41), Vector2i(-35, -25)],
]
const SYNC_INTERVAL := 0.125

var _avoid_revision := -1
var _sync := 0.0
var _fought := false
var _raiders := {}  # id → живой участник засады. Снимаем с учёта только после смертельного удара.


static func _gift(st: GameState, n: int) -> Dictionary:
	return Defs.ESCORT_GOODS[n][-st.chronicle.routes[n] - 1]


## Теряем долю груза вместе с прочностью, но целая единица доезжает
## на любой выжившей повозке. Справочник наград остаётся неизменным.
static func surviving(st: GameState, n: int, fraction: float) -> Dictionary:
	var goods := _gift(st, n).duplicate()
	for key: String in goods:
		goods[key] = maxi(1, floori(int(goods[key]) * clampf(fraction, 0.0, 1.0)))
	return goods


static func _risk(n: int, i: int) -> String:
	var tally := {}
	for kind: String in Defs.ESCORT_RAIDERS[n][i]:
		tally[kind] = int(tally.get(kind, 0)) + 1
	var names := PackedStringArray()
	for kind: String in tally:
		names.append("%s ×%d" % [Defs.ENEMIES[kind].name, tally[kind]])
	return ", ".join(names)


static func _near(h: GameState.Hero, p: Vector3) -> bool:
	return h.alive and h.mount < 0 and Vector2(h.pos.x - p.x, h.pos.z - p.z).length() <= Defs.ESCORT_REACH


## На рассвете сведения о попытке исчезают. По одному отсутствию груза о засаде судить нельзя.
static func wrecked(st: GameState, n: int) -> bool:
	var trip := st.escort
	return trip.get("chapter", -1) == n and trip.day == st.day and trip.status == "failed" and trip.hp <= 0.0


static func entry(st: GameState, h: GameState.Hero) -> Dictionary:
	var n := Chronicle.chapter(st.day)
	var choice: int = st.chronicle.routes[n]
	if choice >= 0:
		return {}
	var last := (n + 1) * Defs.CHAPTER_DAYS
	var fraction := st.escort_cargo[n]
	if st.rescued[n] == 0 and st.escort.get("chapter", -1) == n and st.escort.get("status", "") in ["moving", "waiting", "ambush"]:
		fraction = float(st.escort.hp) / float(st.escort.max_hp)
	var goods := surviving(st, n, fraction)
	var cargo := Chronicle._gift(goods)
	var one_shard: bool = n == 3 and choice == -2 and goods.crystal == 1
	var row := {"title": TITLES[n], "stage": "Сопровождение", "lore": LORE[n][-choice - 1],
		"effect": "Доведи обоз %s до темноты · %s" % [TO[n], cargo],
		"target": Vector3.INF, "hint": "", "actions": []}
	var trip := st.escort
	if st.rescued[n] != 0:
		row.stage = "Люди спасены"
		row.lore = ARRIVED[n][-choice - 1]
		if one_shard:
			row.lore = "Семьи добрались до стражей. В повреждённой повозке уцелел один осколок. «Слышите? Он всё ещё поёт»."
		elif fraction < 1.0:
			row.lore = "Люди добрались до двора. Часть груза потеряна при повреждении повозки."
		row.effect = "Во дворе встретили обоз · " + cargo
		row.hint = "Пришли короткой дорогой" if st.rescued[n] == 1 else "Пришли в обход"
		return row
	if trip.get("day", -1) == st.day:
		if trip.status == "failed":
			row.lore = UNDELIVERED[n][-choice - 1]
			if wrecked(st, n):
				row.stage = "Обоз потерян"
				row.effect = "Повозка разбита в засаде."
			else:
				row.stage = "Обоз не дошёл"
				row.effect = "Не успели до заката." if st.is_night() else "Сопровождение прервалось."
			row.hint = "Попробуй снова на рассвете" if st.day < last and st.over == "" else "Срок вышел"
			return row
		if one_shard:
			row.lore = "Семьи стражей берегут последний осколок. «Слышите? Он всё ещё поёт»."
		row.target = trip.pos
		row.other = trip.goal
		row.stage = {"moving": "В пути", "waiting": "Ждём у обоза", "ambush": "Засада"}[trip.status]
		row.hint = "Обоз %d/%d · " % [ceili(trip.hp), int(trip.max_hp)]
		if trip.status == "ambush":
			row.hint += "Перебей нападающих, пока они не разбили повозку!"
		elif trip.status == "waiting":
			row.hint += "Подойди к повозке. Если на дороге преграда, расчисти путь."
		else:
			row.hint += "Иди рядом с повозкой · не дальше %d м" % int(Defs.ESCORT_REACH)
		return row
	if st.day > last or (st.day == last and st.is_night()) or st.over != "":
		row.stage = "Срок вышел"
		row.lore = UNDELIVERED[n][-choice - 1]
		row.effect = "Сегодня обоз так и не вышел."
		return row
	var roads := _roads(st, n)
	row.target = roads.start
	row.other = roads.goal
	row.paths = roads.paths
	row.effect += "\nПовреждения уменьшают груз. Одна попытка в день. Держись в %d м." % int(Defs.ESCORT_REACH)
	row.hint = "%s · до заката дня %d" % [FROM[n], last]
	if st.is_night():
		row.hint = "Дождись утра · " + row.hint
	else:
		row.sunset = maxi(0, ceili(st.phase_left))
	var ready := st.phase == "day" and st.phase_left > 0.0 and _near(h, row.target)
	for i in 2:
		var road: PackedVector3Array = row.paths[i]
		var action := {"title": "Короткая дорога" if i == 0 else "Обход",
			"ok": ready and not road.is_empty(), "cmd": ["escort", st.day, choice, i + 1]}
		var info := "Путь перекрыт"
		if not road.is_empty():
			var eta := st.escort_eta(road)
			action.title += " · %d м" % eta.meters
			action.seconds = eta.seconds
			action.late = eta.late
			info = "Напрямик" if i == 0 else VIA[n]
		action.text = info + "\n" + _risk(n, i)
		row.actions.append(action)
	return row


## Местная сетка охватывает только две дороги. Склад, вышка или воронка
## могут занять ориентир, тогда встречаемся на ближайшей свободной клетке.
static func _roads(st: GameState, n: int) -> Dictionary:
	var grid := AStarGrid2D.new()
	var points: Array[Vector2i] = []
	for site: Vector2i in SITES[n]:
		var c := WorldMap.cell_of(site.x, site.y)
		points.append(Vector2i(c % Defs.GRID, c / Defs.GRID))
	var box := Rect2i(points[0], Vector2i.ONE).expand(points[1]).expand(points[2]).grow(3)
	grid.region = box
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	for z in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			var c := z * Defs.GRID + x
			var p := WorldMap.cell_center(c)
			if maxf(absf(p.x), absf(p.z)) <= Defs.RING or not st.hero_can_enter(c):
				grid.set_point_solid(Vector2i(x, z))
	_avoid_nodes(st, grid)
	for i in points.size():
		var origin := points[i]
		if not grid.is_point_solid(origin):
			continue
		var best := INF
		for z in range(origin.y - 2, origin.y + 3):
			for x in range(origin.x - 2, origin.x + 3):
				var p := Vector2i(x, z)
				var dist := origin.distance_squared_to(p)
				if dist < best and not grid.is_point_solid(p):
					points[i] = p
					best = dist
	var start := points[0]
	var turn := points[1]
	var goal := points[2]
	var direct := _leg(st, grid, start, goal)
	var detour := _leg(st, grid, start, turn)
	var rest := _leg(st, grid, turn, goal)
	if detour.is_empty() or rest.is_empty():
		detour.clear()
	else:
		detour.append_array(rest.slice(1))
	return {"start": _ground(st, start), "goal": _ground(st, goal), "paths": [direct, detour]}


## Между двумя свободными центрами край повозки может задеть ствол.
## Оставляем только клетки, свободные по всей площади, включая углы.
static func _avoid_nodes(st: GameState, grid: AStarGrid2D) -> void:
	var box := grid.region.grow(1)
	for z in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			for node: GameState.ResNode in st._node_bin.get(z * Defs.GRID + x, []):
				if node.left <= 0:
					continue
				var radius := st.node_radius(node) + Defs.HERO_RADIUS
				for dz in range(z - 1, z + 2):
					for dx in range(x - 1, x + 2):
						var cell := Vector2i(dx, dz)
						if grid.is_in_boundsv(cell) and Depots._overlaps(WorldMap.cell_center(dz * Defs.GRID + dx), node.pos, radius):
							grid.set_point_solid(cell)


static func _ground(st: GameState, cell: Vector2i) -> Vector3:
	var p := WorldMap.cell_center(cell.y * Defs.GRID + cell.x)
	p.y = st.ground(p.x, p.z)
	return p


static func _leg(st: GameState, grid: AStarGrid2D, a: Vector2i, b: Vector2i) -> PackedVector3Array:
	var path := PackedVector3Array()
	if grid.is_point_solid(a) or grid.is_point_solid(b):
		return path
	for cell: Vector2i in grid.get_id_path(a, b):
		path.append(_ground(st, cell))
	return path


func accept(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 4 or not cmd[1] is int or not cmd[2] is int or not cmd[3] is int:
		return
	var st := sim.st
	if cmd[1] != st.day or cmd[3] not in [1, 2]:
		return
	var row := st.escort_entry(h)
	for action: Dictionary in row.get("actions", []):
		if not action.ok or action.cmd != cmd:
			continue
		_sync = 0.0
		_avoid_revision = -1
		_fought = false
		sim._emit(["escort", {"day": st.day, "chapter": Chronicle.chapter(st.day), "route": cmd[3],
			"pos": row.target, "cursor": 1, "goal": row.other, "path": row.paths[cmd[3] - 1],
			"hp": Defs.ESCORT_HP, "max_hp": Defs.ESCORT_HP, "status": "moving"}])
		return


## Дорога уходит целиком лишь на старте. Смену состояния сообщаем сразу,
## в движении достаточно редких поправок, стоящий обоз молчит.
func _report(sim: Sim, status: String) -> void:
	var trip := sim.st.escort
	_sync = 0.0
	sim._emit(["escort_step", trip.day, trip.pos, trip.hp, status, trip.cursor])


func dusk(sim: Sim) -> void:
	if sim.st.escort.get("status", "") in ["moving", "waiting", "ambush"]:
		_fail(sim)


func _fail(sim: Sim) -> void:
	for e: GameState.Enemy in _raiders.values():
		if sim.st.enemies.get(e.id) == e:
			sim._forget_enemy(e)
	_raiders.clear()
	_report(sim, "failed")


func _deliver(sim: Sim) -> void:
	var st := sim.st
	var n: int = st.escort.chapter
	if not _fought or st.rescued[n] != 0:
		_fail(sim)
		return
	var stock := st.stock.duplicate()
	var gift := surviving(st, n, float(st.escort.hp) / float(st.escort.max_hp))
	for key in gift:
		stock[key] += gift[key]
	_report(sim, "success")
	sim._emit(["stock", stock])


func _guarded(st: GameState, pos: Vector3) -> bool:
	for h: GameState.Hero in st.heroes.values():
		if _near(h, pos):
			return true
	return false


## Если на оставшемся пути появилась яма, ищем короткую дугу назад
## к этому же пути. Не срезаем дальний поворот обходной дороги.
func _avoid_pit(sim: Sim) -> void:
	var st := sim.st
	if st.map.deep_revision == _avoid_revision:
		return
	_avoid_revision = st.map.deep_revision
	if st.map.deep_cells == 0:
		return
	var trip := st.escort
	var path: PackedVector3Array = trip.path
	var out := path.slice(0, trip.cursor)
	var changed := false
	var i: int = trip.cursor
	while i < path.size():
		var c := WorldMap.cell_of(path[i].x, path[i].z)
		if not st.map.crater_blocks(c):
			out.append(path[i])
			i += 1
			continue
		var before: Vector3 = trip.pos if i == trip.cursor else out[-1]
		var cell := WorldMap.cell_of(before.x, before.z)
		var start := Vector2i(cell % Defs.GRID, cell / Defs.GRID)
		var grid := AStarGrid2D.new()
		var box := Rect2i(start, Vector2i.ONE).grow(Defs.ESCORT_BYPASS)
		grid.region = box
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		grid.update()
		for y in range(box.position.y, box.end.y):
			for x in range(box.position.x, box.end.x):
				var idx := y * Defs.GRID + x
				var point := WorldMap.cell_center(idx)
				if maxf(absf(point.x), absf(point.z)) <= Defs.RING or not st.hero_can_enter(idx) or st.node_blocks(idx):
					grid.set_point_solid(Vector2i(x, y))
		_avoid_nodes(st, grid)
		var bypass := PackedVector3Array()
		for k in range(i + 1, mini(i + Defs.ESCORT_BYPASS + 1, path.size())):
			var dest := WorldMap.cell_of(path[k].x, path[k].z)
			var end := Vector2i(dest % Defs.GRID, dest / Defs.GRID)
			if not box.has_point(end):
				break
			bypass = _leg(st, grid, start, end)
			if bypass.size() >= 2:
				i = k + 1
				break
		if bypass.size() < 2:
			return
		# Целая клетка до поворота нужна даже при начале объезда между узлами.
		var shift := Vector2(before.x - bypass[0].x, before.z - bypass[0].z)
		out.append_array(bypass.slice(1) if shift.is_zero_approx() else bypass)
		changed = true
	if changed:
		sim._emit(["escort_path", trip.day, trip.route, out])


func tick(sim: Sim, dt: float) -> void:
	var st := sim.st
	var trip := st.escort
	if trip.status in ["success", "failed"]:
		return
	if st.phase != "day" or trip.day != st.day or st.over != "" or trip.hp <= 0.0:
		_fail(sim)
		return
	if trip.status == "ambush":
		for e: GameState.Enemy in _raiders.values():
			if not e.alive or st.enemies.get(e.id) != e:
				_fail(sim)
				return
		if not _raiders.is_empty():
			return
		_fought = true
		_report(sim, "moving" if _guarded(st, trip.pos) else "waiting")
		return
	_avoid_pit(sim)
	var path: PackedVector3Array = trip.path
	var left := Defs.ESCORT_SPEED * dt
	var origin: Vector3 = trip.pos
	_sync += dt
	# Даже за длинный тик нельзя перескочить поворот, героя или новую преграду.
	while left > 0.0:
		var at: Vector3 = trip.pos
		var dest := path[trip.cursor]
		# Рельеф под точкой мог измениться после выстрела катапульты.
		dest.y = at.y
		var dist := at.distance_to(dest)
		var step := minf(left, Defs.HERO_RADIUS * 0.5)
		var p := at.move_toward(dest, step)
		p.y = st.ground(p.x, p.z)
		if not _guarded(st, at) or not _guarded(st, p) or not st.hero_fits(p.x, p.z) or st.node_blocks(WorldMap.cell_of(p.x, p.z)):
			if trip.status != "waiting" or trip.pos != origin:
				_report(sim, "waiting")
			return
		trip.pos = p
		left -= minf(step, dist)
		if step < dist:
			continue
		trip.cursor += 1
		if not _fought and trip.cursor > path.size() / 2:
			_ambush(sim)
			return
		if trip.cursor == path.size():
			_deliver(sim)
			return
	if trip.status != "moving" or _sync >= SYNC_INTERVAL:
		_report(sim, "moving")


func _ambush(sim: Sim) -> void:
	var trip := sim.st.escort
	var kinds: Array = Defs.ESCORT_RAIDERS[trip.chapter][trip.route - 1]
	# Удар из засады не сдвигает жеребьёвку следующего штурма.
	var saved := sim.rng.state
	var center: Vector3 = trip.pos
	var used := {}
	for i in kinds.size():
		var pos: Vector3 = trip.path[trip.cursor - 2]
		for j in 8:
			var angle := TAU * (float(i) / kinds.size() + j / 8.0)
			var p := center + Vector3(cos(angle), 0, sin(angle)) * Defs.ESCORT_ATTACK_FROM
			var cell := WorldMap.cell_of(p.x, p.z)
			if not used.has(cell) and sim._enemy_can_enter(cell, false) and sim._clear(p, center, false):
				used[cell] = true
				pos = p
				break
		var base: int = sim._night_bases(Defs.ENEMIES[kinds[i]].faction)[0]
		var e := sim.spawn_enemy(kinds[i], pos, base)
		e.ambusher = true
		_raiders[e.id] = e
	sim.rng.state = saved
	_report(sim, "ambush")


func attack(sim: Sim, e: GameState.Enemy, d: Dictionary, dt: float) -> void:
	var at: Vector3 = sim.st.escort.pos
	if sim._xz(e.pos, at) <= float(d.reach) + Defs.ESCORT_RADIUS and sim._clear(e.pos, at, false):
		sim._face(e, at, dt)
		sim._begin(e, -1, -1)
	else:
		sim._steer(e, d, at, dt, 1.0)


func hit(sim: Sim, e: GameState.Enemy, d: Dictionary) -> void:
	var trip := sim.st.escort
	if sim._xz(e.pos, trip.pos) <= float(d.reach) + Defs.ESCORT_RADIUS and sim._clear(e.pos, trip.pos, false):
		trip.hp = maxf(0.0, trip.hp - float(d.dmg))
		_report(sim, "ambush")


func killed(e: GameState.Enemy) -> void:
	# До ночи тело может остаться на дороге. Некромант не пополнит им волну.
	e.spent = true
	_raiders.erase(e.id)
