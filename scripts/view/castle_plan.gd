class_name CastlePlan
extends Control
## Личная цель хранится у игрока. Щелчок на плане не тратит общий запас.
const EXTENT := Vector2(1160, 784)
const REPORT_WIDTH := 384.0
const ORIGIN := Vector2(362, 410)
const SCALE := 10.8
const PAPER := Color("f7ebd1")
const MUTED := Color("b2bdbc")
const GOLD := Color("efc478")
const MINT := Color("88dbbc")
const BAD := Color("ff8773")
const STONE := Color("788895")
const LINE := Color("414950")
const SHORT := {
	"barracks_bow": "Лучники", "barracks_sword": "Мечники", "barracks_musket": "Мушкетёры",
	"griffin_nest": "Гнездо", "mage_tower": "Маги", "hut": "Работяги",
}
const SIDES := ["Юг", "Север", "Восток", "Запад"]
const WALLS := ["wall", "gate", "cwall", "cdoor", "rwall", "rgate"]
const TOWERS := ["tower", "gatetower", "turret"]

var target: GameState.Struct
var _st: GameState
var _my_id: int
var _hover: GameState.Struct
var _building := false
var _tiles: Array[GameState.Struct] = []
var _hint: Label
var _refresh := 0.0
var urgent: Array[GameState.Struct] = []
var _dawn_left := 0.0


func setup(st: GameState, my_id: int, hint: Label) -> void:
	_st = st
	_my_id = my_id
	_hint = hint
	hide()
	mouse_filter = MOUSE_FILTER_STOP
	size = EXTENT
	get_viewport().size_changed.connect(_place)
	_place()
	for s in st.structs:
		if s.camp < 0 and (s.kind in WALLS or s.kind in TOWERS or s.kind in SHORT \
				or s.kind in ["workshop", "forge", "infirmary", "storehouse", "sanctuary"]):
			_tiles.append(s)
	_update_hint()


func _place() -> void:
	size.x = EXTENT.x if _st.night_report.is_empty() else EXTENT.x + REPORT_WIDTH
	position = ((get_viewport_rect().size - size) * 0.5).round()


func open_plan() -> void:
	_place()
	show()
	_refresh = 0.0
	inspect(get_local_mouse_position())


func inspect(point: Vector2) -> void:
	_hover = _pick(point)
	queue_redraw()


func pin(point: Vector2) -> void:
	var s := _pick(point)
	if s == null or _price(s).is_empty():
		return
	target = null if target == s else s
	_building = not s.built
	_update_hint()
	queue_redraw()


## Полоса вокруг стен удобнее тонкого прямоугольника конкретной секции.
func command_at(point: Vector2) -> Array:
	var d := point - ORIGIN
	var distance := maxf(absf(d.x), absf(d.y))
	if distance < 245.0 or distance > 340.0:
		return []
	var side := (0 if d.y >= 0.0 else 1) if absf(d.y) >= absf(d.x) else (2 if d.x > 0.0 else 3)
	var next := -1 if side == _st.bow_side else side
	if next >= 0 and not _st.can_order_bows():
		return []
	return ["bow_order", next, _st.day]


func order_label(side: int) -> String:
	return "Лучники  ·  Автооборона" if side < 0 else "Лучники  ·  %s до рассвета" % SIDES[side]


func _pick(point: Vector2) -> GameState.Struct:
	for s in _tiles:
		if _rect(s).has_point(point):
			return s
	return null


## Сводка появляется только при смене ночи на день. Целые постройки и пустые
## места внешнего кольца в неё не попадают даже при нулевой прочности.
func dawn() -> String:
	var report := _st.night_report
	var summary := _damage_summary()
	if report.is_empty():
		return summary
	var r: Dictionary = report.rows
	var heroes: int = report.total - int(r.archer.kills + r.ballista.kills + r.catapult.kills + r.other.kills)
	var parts: Array[String] = ["Повержено %d" % report.total]
	var kills := {"герои": heroes, "лучники": r.archer.kills, "баллиста": r.ballista.kills, "катапульта": r.catapult.kills, "прочие": r.other.kills}
	for kind in kills:
		if kills[kind] > 0:
			parts.append("%s %d" % [kind, kills[kind]])
	return "   ·   ".join(parts) + "\n" + summary


func _damage_summary() -> String:
	urgent.clear()
	_dawn_left = 0.0
	var breaches := 0
	var damaged: Array[GameState.Struct] = []
	for s in _tiles:
		if s.kind not in WALLS or not s.built or s.hp >= s.max_hp:
			continue
		if not s.alive():
			breaches += 1
		damaged.append(s)
	if damaged.is_empty():
		return "Стены и ворота целы. Готовься к следующей ночи."
	# Сначала полные проломы, дальше самый низкий процент прочности.
	damaged.sort_custom(func(a: GameState.Struct, b: GameState.Struct) -> bool:
		return a.hp / a.max_hp < b.hp / b.max_hp)
	urgent = damaged.slice(0, 2)
	_dawn_left = 12.0
	var cost := {}
	for s in urgent:
		var price := _price(s)
		for key in price:
			cost[key] = int(cost.get(key, 0)) + int(price[key])
	var holes := "Проломов нет" if breaches == 0 else "Проломов — %d" % breaches
	var which := "отмеченных участков" if urgent.size() > 1 else "отмеченного участка"
	return "%s   ·   Повреждено участков — %d   ·   [Tab] План двора\nПолная починка %s — %s" % [holes, damaged.size(), which, _repair_text(cost)]


func _process(dt: float) -> void:
	if _st.over != "":
		hide()
		_hint.hide()
		return
	if not urgent.is_empty():
		_dawn_left -= dt
		for i in range(urgent.size() - 1, -1, -1):
			var s := urgent[i]
			if _dawn_left <= 0.0 or _st.is_night() or s.hp >= s.max_hp:
				urgent.remove_at(i)
	if not visible and target == null:
		return
	_refresh -= dt
	if _refresh <= 0.0 or goal_finished():
		_refresh = 0.15
		_update_hint()
		if visible:
			if (size.x > EXTENT.x) == _st.night_report.is_empty():
				_place()
				inspect(get_local_mouse_position())
			queue_redraw()


func _price(s: GameState.Struct) -> Dictionary:
	var info: Dictionary = Defs.STRUCT[s.kind]
	if not s.built:
		return info.get("cost", {})
	if info.has("repair") and s.hp < s.max_hp:
		# У героя есть дробный остаток ремонта, на клиент он не передаётся.
		# Показываем верхнюю оценку запаса на полную починку.
		return {String(info.repair): ceili((s.max_hp - s.hp) / Defs.REPAIR_PER_RES)}
	return {}


func _repair_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	if cost.has("wood"):
		parts.append("до %d ед. дерева" % int(cost.wood))
	if cost.has("stone"):
		var n := int(cost.stone)
		var unit := "камня" if n % 10 == 1 and n % 100 != 11 else "камней"
		parts.append("до %d %s" % [n, unit])
	return " и ".join(parts)


func _remaining(cost: Dictionary, repair: bool, show_total := false) -> String:
	var h: GameState.Hero = _st.heroes.get(_my_id)
	var need := {}
	var deliver := false
	for res in cost:
		var lack := int(cost[res]) - int(_st.stock.get(res, 0))
		if lack > 0:
			var bag := int(h.carry.get(res, 0)) if h != null else 0
			if lack > bag:
				need[res] = lack - bag
			deliver = deliver or bag > 0
	if not need.is_empty():
		return "Добрать · " + (_repair_text(need) if repair else Defs.cost_text(need))
	if repair and show_total:
		return _repair_text(cost) + (" · отнеси добычу в замок" if deliver else " · на складе хватает")
	return "Отнеси добычу в замок" if deliver else "На складе хватает"


func goal_finished() -> bool:
	return target != null and (target.built if _building else target.hp >= target.max_hp)


func _update_hint() -> void:
	if goal_finished():
		target = null
	if target == null:
		_hint.text = "[Tab]  План двора"
		return
	var name_text := _title(target)
	if target.kind in WALLS:
		name_text += " · " + _side(target)
	_hint.text = "[Tab]  %s\n%s" % [name_text, _remaining(_price(target), target.built, true)]


func _side(s: GameState.Struct) -> String:
	if absf(s.pos.x) > absf(s.pos.z):
		return "запад" if s.pos.x < 0.0 else "восток"
	return "север" if s.pos.z < 0.0 else "юг"


func _title(s: GameState.Struct) -> String:
	return String(Defs.STRUCT[s.kind].name)


func _rect(s: GameState.Struct) -> Rect2:
	var center := ORIGIN + Vector2(s.pos.x, s.pos.z) * SCALE
	var span := Vector2(120, 56)
	if s.kind in WALLS:
		span = Vector2(41, 18)
		if s.kind in ["cwall", "cdoor"]:
			span.x = 38
		if s.kind == "rwall":
			# Точка взаимодействия сдвинута к воротам. Сами половины доходят до углов.
			if absf(s.pos.x) > absf(s.pos.z):
				span.x = 273
				center.y = ORIGIN.y + signf(s.pos.z) * 161
			else:
				span.x = 298
				center.x = ORIGIN.x + signf(s.pos.x) * 174
		if absf(s.pos.x) > absf(s.pos.z):
			span = Vector2(span.y, span.x)
	elif s.kind in TOWERS:
		span = Vector2(22, 22) if s.kind == "turret" else Vector2(38, 38)
	elif s.kind == "barracks_musket":
		center += Vector2(-35, 17)
	elif s.kind in ["hut", "mage_tower"]:
		center = ORIGIN + Vector2(signf(s.pos.x) * 66, -219)
	elif s.kind in ["infirmary", "storehouse"]:
		center = ORIGIN + Vector2(signf(s.pos.x) * 191, -157)
	elif s.kind == "sanctuary":
		span = Vector2(152, 62)
	return Rect2((center - span * 0.5).round(), span)


func _text(at: Vector2, width: float, caption: String, px: int, tone: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(ThemeDB.fallback_font, at, caption, align, width, px, tone)


func _draw() -> void:
	draw_rect(Rect2(-position, get_viewport_rect().size), Color(0.01, 0.02, 0.03, 0.57))
	draw_rect(Rect2(Vector2.ZERO, size), Color("151c22"))
	draw_rect(Rect2(Vector2.ZERO, size), Color("957e57"), false, 2.0)
	_text(Vector2(35, 51), 370, "План двора", 32, PAPER)
	var hero: GameState.Hero = _st.heroes.get(_my_id)
	var inside := hero != null and hero.alive and maxf(absf(hero.pos.x), absf(hero.pos.z)) < Defs.RING
	var position_hint := "Север вверху"
	if hero != null and hero.alive:
		position_hint += "   ·   Ты отмечен синим" if inside else "   ·   Ты за стенами"
	_text(Vector2(385, 48), 310, position_hint, 16, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_line(Vector2(720, 28), Vector2(720, 753), LINE)
	draw_rect(Rect2(ORIGIN - Vector2.ONE * 269, Vector2.ONE * 538), Color("202e31"))
	draw_rect(Rect2(ORIGIN - Vector2.ONE * 119, Vector2.ONE * 238), Color("283640"))
	for s in _tiles:
		_draw_tile(s)
	if _st.bow_side >= 0:
		const DIRS := [Vector2.DOWN, Vector2.UP, Vector2.RIGHT, Vector2.LEFT]
		var normal: Vector2 = DIRS[_st.bow_side]
		var center := ORIGIN + normal * 289.0
		var half := normal.orthogonal() * 236.0
		draw_line(center - half, center + half, MINT, 4.0)
		for i in [-1, 0, 1]:
			var end: Vector2 = center + half * (0.65 * i) + normal * 8.0
			var leg := normal.orthogonal() * 7.0
			draw_colored_polygon(PackedVector2Array([end, end - normal * 13 + leg, end - normal * 13 - leg]), MINT)
	if inside:
		var here := ORIGIN + Vector2(hero.pos.x, hero.pos.z) * SCALE
		var at_hero := _pick(here)
		if at_hero != null and at_hero.kind not in WALLS and at_hero.kind not in TOWERS:
			here = _rect(at_hero).position + Vector2(5, 4)
		draw_circle(here, 8, Color("142634"))
		draw_circle(here, 5, Color("63c9ff"))
	_text(Vector2(36, 762), 660, "ЛКМ  ·  личная цель       ПКМ  ·  лучники к стене       Отпусти Tab для выхода", 16, PAPER)
	_draw_info(_hover if _hover != null else target)
	if not _st.night_report.is_empty() and size.x > EXTENT.x:
		_draw_report(_st.night_report)


func _draw_tile(s: GameState.Struct) -> void:
	var rect := _rect(s)
	var tint := GOLD if not s.built else MINT
	if s.built and s.hp < s.max_hp:
		tint = BAD if not s.alive() else GOLD
	if s.kind in WALLS or s.kind in TOWERS:
		var color := STONE if s.hp >= s.max_hp else tint
		if not s.built:
			color = Color("364047")
		elif s.kind in ["gate", "cdoor", "rgate"] and s.hp >= s.max_hp:
			color = Color("b1926b")
		draw_rect(rect, color)
		if s.built and not s.alive():
			var p := rect.get_center()
			draw_line(p - Vector2(5, 5), p + Vector2(5, 5), Color.BLACK, 2)
			draw_line(p - Vector2(5, -5), p + Vector2(5, -5), Color.BLACK, 2)
	else:
		draw_rect(rect, Color("1a2229") if s.built else Color("302d28"))
		draw_rect(rect, tint.darkened(0.38), false, 1)
		_text(rect.position + Vector2(0, 23), rect.size.x, SHORT.get(s.kind, _title(s)), 17, PAPER, HORIZONTAL_ALIGNMENT_CENTER)
		if not s.built:
			_draw_price(rect, _price(s))
		else:
			var hp := "%d / %d" % [ceili(s.hp), int(s.max_hp)] if s.max_hp > 0.0 else "Готово"
			_text(rect.position + Vector2(0, 46), rect.size.x, hp, 15, tint, HORIZONTAL_ALIGNMENT_CENTER)
	if s in urgent:
		var marker := rect.get_center()
		draw_circle(marker, 12.0, Color("56271b"))
		draw_arc(marker, 12.0, 0.0, TAU, 24, BAD, 2.0, true)
		_text(marker + Vector2(-11, 6), 22, "!", 18, PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	if s == target or s == _hover:
		draw_rect(rect.grow(1), GOLD if s == target else PAPER, false, 3)
	if s == target:
		draw_circle(rect.end - Vector2(3, rect.size.y - 3), 6, GOLD)


func _draw_price(rect: Rect2, cost: Dictionary) -> void:
	var x := rect.get_center().x - cost.size() * 19.0
	for res in Defs.RES:
		if not cost.has(res):
			continue
		draw_rect(Rect2(x + 1, rect.position.y + 36, 10, 10), Defs.RES_COLOR[res])
		_text(Vector2(x + 15, rect.position.y + 47), 23, str(cost[res]), 15, PAPER)
		x += 38


func _draw_info(s: GameState.Struct) -> void:
	var seconds := ceili(_st.phase_left)
	var time := "День %d   ·   до заката %d:%02d" % [_st.day, floori(seconds / 60.0), seconds % 60]
	if _st.phase == "night":
		time = "Ночь %d   ·   осталось врагов %d" % [_st.day, _st.wave_left]
	_text(Vector2(751, 49), 380, time, 20, GOLD)
	draw_line(Vector2(751, 73), Vector2(1128, 73), LINE)
	if s == null:
		_text(Vector2(751, 132), 380, "Выбери место на плане", 26, PAPER)
		_text(Vector2(751, 175), 380, "Наведи на здание или стену.", 19, MUTED)
		_text(Vector2(751, 203), 380, "ЛКМ закрепит стройку или ремонт.", 19, MUTED)
		_text(Vector2(751, 244), 380, "Под запасами будет видно,", 19, MUTED)
		_text(Vector2(751, 272), 380, "сколько ещё нужно добыть.", 19, MUTED)
	else:
		_draw_details(s)
	_text(Vector2(751, 482), 370, "Склад замка", 21, PAPER)
	var i := 0
	for res in Defs.RES:
		var y := 520 + 28 * i
		draw_rect(Rect2(752, y - 13, 13, 13), Defs.RES_COLOR[res])
		_text(Vector2(779, y), 240, Defs.RES_NAME[res], 18, MUTED)
		_text(Vector2(1021, y), 100, str(_st.stock.get(res, 0)), 18, PAPER, HORIZONTAL_ALIGNMENT_RIGHT)
		i += 1
	draw_line(Vector2(751, 662), Vector2(1128, 662), LINE)
	if urgent.is_empty():
		_text(Vector2(751, 701), 380, "Золотая рамка — твоя цель", 17, GOLD)
	else:
		_text(Vector2(751, 701), 380, "!   Первыми стоит починить эти участки", 17, BAD)
	if _st.can_order_bows() or _st.bow_side >= 0:
		_text(Vector2(751, 731), 380, order_label(_st.bow_side), 18, MINT)
		var prompt := "ПКМ по стене, чтобы отдать приказ" if _st.bow_side < 0 else "Ещё раз по той же стене — автооборона"
		_text(Vector2(751, 756), 380, prompt, 16, MUTED)
	else:
		_text(Vector2(751, 731), 380, "Для приказов нужна казарма лучников", 16, MUTED)


func _draw_details(s: GameState.Struct) -> void:
	var info: Dictionary = Defs.STRUCT[s.kind]
	var detail := String(info.get("hint", ""))
	var cost := _price(s)
	_text(Vector2(751, 127), 385, _title(s), 26, PAPER)
	if s.kind in WALLS:
		detail = "Сторона · " + _side(s)
	elif s.slot:
		detail = Defs.WEAPONS[s.weapon].name if s.weapon != "" else "Место под орудие"
	draw_multiline_string(ThemeDB.fallback_font, Vector2(751, 163), detail.left(1).to_upper() + detail.substr(1), HORIZONTAL_ALIGNMENT_LEFT, 375, 18, 2, MUTED)
	if s.built and s.max_hp > 0.0:
		_text(Vector2(751, 228), 380, "Прочность   %d / %d" % [ceili(s.hp), int(s.max_hp)], 19, PAPER)
	if cost.is_empty():
		if s.kind == "rgate" and not s.built:
			_text(Vector2(751, 228), 380, "Появятся с первой секцией стороны", 17, MUTED)
		return
	var label := "Полная починка · округлено вверх" if s.built else "Постройка"
	_text(Vector2(751, 269), 380, label, 17, MUTED)
	_text(Vector2(751, 299), 380, _repair_text(cost) if s.built else Defs.cost_text(cost), 18, PAPER)
	_text(Vector2(751, 336), 380, _remaining(cost, s.built), 17, MINT)
	if not s.built and s.kind.begins_with("barracks_"):
		var recruit := String(info.train[0])
		_text(Vector2(751, 370), 380, "%s · %s" % [Defs.SOLDIERS[recruit].name, Defs.cost_text(_st.recruit_cost(recruit))], 17, MUTED)
	var action := "Закрепить ремонт" if s.built else "Закрепить стройку"
	if s == target:
		action = "Снять цель"
	_text(Vector2(751, 415), 380, "ЛКМ   ·   " + action, 20, GOLD)


func _draw_report(report: Dictionary) -> void:
	const NAMES := {"hero_meshy": "Рыцарь", "hero_red": "Следопытка", "archer": "Лучники", "ballista": "Баллиста", "catapult": "Катапульта", "other": "Прочие"}
	var x := EXTENT.x + 22
	draw_line(Vector2(EXTENT.x, 28), Vector2(EXTENT.x, 753), LINE)
	_text(Vector2(x, 49), 340, "Итоги ночи %d" % report.night, 22, GOLD)
	draw_line(Vector2(x, 73), Vector2(x + 340, 73), LINE)
	_text(Vector2(x, 130), 340, "Врагов повержено   %d" % report.total, 24, PAPER)
	_text(Vector2(x, 173), 340, "Защитники", 16, MUTED)
	for i in 3:
		_text(Vector2(x + 125 + 72 * i, 173), 69, ["Добил", "Помог", "Урон"][i], 16, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	var y := 212.0
	for key in NAMES:
		if not report.rows.has(key):
			continue
		_report_row(Vector2(x, y), NAMES[key], report.rows[key])
		y += 38
	draw_line(Vector2(x, y - 12), Vector2(x + 340, y - 12), LINE)
	if not report.gunners.is_empty():
		_text(Vector2(x, y + 26), 340, "Из них у орудий", 20, GOLD)
		y += 65
		for key in report.gunners:
			_report_row(Vector2(x, y), NAMES.get(key, "Герой"), report.gunners[key])
			y += 38
		_text(Vector2(x, y + 4), 340, "Уже учтено у баллисты и катапульты.", 16, MUTED)
	_text(Vector2(x, 686), 340, "Помощь — урон по врагу, которого", 16, MUTED)
	_text(Vector2(x, 710), 340, "добил другой защитник.", 16, MUTED)
	_text(Vector2(x, 748), 340, "Сводка доступна до заката", 16, GOLD)


func _report_row(at: Vector2, title: String, row: Dictionary) -> void:
	_text(at, 125, title, 17, PAPER)
	var values := [row.kills, row.assists, roundi(row.damage)]
	for i in 3:
		var tone := MUTED if values[i] == 0 else (MINT if i == 0 else PAPER)
		_text(at + Vector2(125 + i * 72, 0), 69, str(values[i]), 18, tone, HORIZONTAL_ALIGNMENT_RIGHT)
