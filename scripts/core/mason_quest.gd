class_name MasonQuest
extends RefCounted
## Путь общий. Номер шага одновременно защищает от повторной команды напарника.

const STOPS := [0, 1, 2, 0, 3]
const LABELS := ["Каменщик", "Скальный крюк", "Ученик", "Каменщик", "Жила глины"]
const ACTIONS := ["Поговорить с мастером", "Закрепить верёвку", "Вытянуть ученика", "Расспросить о глине", "Набрать глину"]
const STORY := [
	"За рекой на обрыве выжил каменщик. Перейдите реку по мосту или через брод и поднимитесь на уступ сбоку.",
	"«Ученик сорвался, еле держится! На краю вбит крюк. Закрепи на нём мою верёвку».",
	"Верёвка держит. Пройдите вдоль верхней кромки к ученику. Снизу до него не дотянуться.",
	"Ученик выбрался и вернулся к мастеру. У каменщика есть для вас секрет.",
	"«Под камнями рядом с нами — красная жила. Бери верхний пласт. Такой глины на всю долину одна горсть».",
]
const SIDES := ["юг", "север", "восток", "запад"]


static func _cell(p: Vector3) -> Vector2i:
	var c := WorldMap.cell_of(p.x, p.z)
	return Vector2i(c % Defs.GRID, c / Defs.GRID)


## Южная грань уступа непроходима. Находим полосу прямо над ней,
## оставляя свободным весь проход от крюка до ученика.
static func plan(st: GameState) -> PackedVector3Array:
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, Defs.GRID, Defs.GRID)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	for c in st.map.cells.size():
		if not st.hero_can_enter(c) or st.node_blocks(c):
			grid.set_point_solid(Vector2i(c % Defs.GRID, c / Defs.GRID))
	Escort._avoid_nodes(st, grid)
	var start := _cell(Defs.HERO_SPAWN)
	var lips := PackedVector3Array()
	for cliff in st.map.cliffs:
		if cliff.z < WorldMap.river_z(cliff.x) - 10:
			lips.append(Vector3(cliff.x, 0, cliff.z - 3))
	# На карте без свободной скалы используем крутые северные берега.
	for x in [0, 114]:
		lips.append(Vector3(x, 0, WorldMap.river_z(x) - 13))
	for lip in lips:
		for shift in [0, -2, 2, -4, 4]:
			var center := _cell(lip + Vector3.RIGHT * shift)
			var clear := true
			for dx in range(-2, 3):
				if grid.is_point_solid(center + Vector2i(dx, 0)):
					clear = false
					break
			if not clear or grid.get_id_path(start, center).is_empty():
				continue
			var points := PackedVector3Array()
			for dir in [-1, 1]:
				var before := points.size()
				for dz in range(3, 7):
					for dx in range(2, 6):
						var at := center + Vector2i(dx * dir, -dz)
						if not grid.is_point_solid(at) and not grid.get_id_path(center, at).is_empty():
							points.append(Escort._ground(st, at))
							break
					if points.size() > before:
						break
				if points.size() == before:
					break
			if points.size() == 2:
				return PackedVector3Array([points[0], Escort._ground(st, center + Vector2i.LEFT * 2),
					Escort._ground(st, center + Vector2i.RIGHT * 2), points[1]])
	return PackedVector3Array()


## Каждый отрезок верёвки надо пронести по верхней кромке.
## Уже закреплённую часть может подхватить второй герой.
static func rope_tip(st: GameState, part: int) -> Vector3:
	var sites: PackedVector3Array = st.mason.sites
	var p := sites[1].lerp(sites[2], part / 4.0)
	p.y = st.ground(p.x, p.z)
	return p


static func tick(sim: Sim) -> void:
	var st := sim.st
	if st.phase != "day" or st.mason.rope >= 3:
		return
	var next := rope_tip(st, st.mason.rope + 1)
	for h: GameState.Hero in st.heroes.values():
		if not h.alive or h.mount >= 0 or absf(h.pos.z - next.z) > Defs.MASON_LIP:
			continue
		if absf(h.pos.x - next.x) > Defs.MASON_LIP or not st.hero_fits(h.pos.x, h.pos.z):
			continue
		var task := st.mason.duplicate(true)
		task.rope += 1
		sim._emit(["mason", task])
		break


static func entry(st: GameState, h: GameState.Hero) -> Dictionary:
	var task := st.mason_layout()
	var step: int = task.step
	var row := {"tab": "mason", "title": "Каменщик на том берегу", "stage": "Общее дело",
		"target": Vector3.INF, "actions": [], "hint": "", "lore": "",
		"effect": "Одна порция на двоих. Укрепите одну сторону глубокого рва или крышу лазарета."}
	if step == 6:
		row.stage = "Завершено"
		row.lore = "Ученик снова работает с мастером. Красная глина осталась на укреплении."
		row.effect = "Лазарет больше не загорается." if task.side < 0 else "Ров · %s. На каждую корзину земли врагу нужно вдвое больше времени." % SIDES[task.side]
		row.target = st.structs[task.building].pos
		return row
	var ready := h.alive and h.mount < 0 and st.phase == "day" and st.over == "" and st.hero_fits(h.pos.x, h.pos.z)
	var building := -1
	var title := ""
	var detail := ""
	if step < 5:
		row.lore = STORY[step]
		if task.sites.is_empty():
			row.hint = "Путь к обрыву закрыт."
			return row
		var p: Vector3 = task.sites[STOPS[step]]
		if step == 2 and task.rope < 3:
			row.target = rope_tip(st, task.rope + 1)
			row.stage = "По кромке · %d из 3" % task.rope
			row.hint = "Идите днём по меткам вдоль обрыва. Верёвка размотается за вами."
			return row
		row.target = p
		title = ACTIONS[step]
		detail = LABELS[step]
		row.stage = "Общее дело · " + detail
		ready = ready and Vector2(h.pos.x - p.x, h.pos.z - p.z).length() <= Defs.MASON_REACH
		if step == 2:
			ready = ready and absf(h.pos.x - p.x) <= Defs.MASON_LIP
		if step in [1, 2]:
			ready = ready and absf(h.pos.z - p.z) <= Defs.MASON_LIP
		row.hint = "Подойдите к метке днём." if not ready else "Вы на месте."
	else:
		row.stage = "Глина у героев"
		row.lore = "Подойдите днём к построенному лазарету или к секции внешней стены с рвом III. Выбор общий и окончательный."
		row.effect = "Ров — вдвое дольше засыпать обе секции с этой стороны. Лазарет — крыша не загорится, урон от попаданий останется."
		var best := INF
		for s: GameState.Struct in st.structs:
			if s.kind != "infirmary" and not (s.kind == "rwall" and s.tier == 3):
				continue
			var gap := st.struct_gap(h.pos, s)
			if gap >= best or not s.alive():
				continue
			best = gap
			building = s.id
			row.target = s.pos
			title = "Обмазать крышу" if s.kind == "infirmary" else "Укрепить ров · " + SIDES[st.ring_side(s)]
		if building < 0:
			row.hint = "Постройте или восстановите лазарет либо углубите ров до III ступени."
			return row
		ready = ready and best <= Defs.MASON_REACH
		detail = "Потратить всю глину"
		row.hint = "Отмечено ближайшее подходящее место." if not ready else "Глины на второе укрепление не останется."
	if st.is_night():
		row.hint = "Продолжите днём."
	row.actions.append({"title": title, "text": detail, "ok": ready, "cmd": ["mason", st.day, step, building]})
	return row


static func accept(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 4 or not cmd[1] is int or not cmd[2] is int or not cmd[3] is int:
		return
	var st := sim.st
	var row := st.mason_entry(h)
	if row.actions.is_empty() or not row.actions[0].ok or row.actions[0].cmd != cmd:
		return
	var task := st.mason.duplicate(true)
	task.step += 1
	if task.step == 6:
		var s := st.structs[cmd[3]]
		task.building = s.id
		task.side = -1 if s.kind == "infirmary" else st.ring_side(s)
		if s.kind == "infirmary" and s.burn > 0:
			s.burn = 0
			sim._struct_changed(s)
	sim._emit(["mason", task])
