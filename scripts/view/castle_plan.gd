class_name CastlePlan
extends Control
## Личная цель хранится у игрока. Щелчок на плане не тратит общий запас.
signal touch_command(cmd: Array)

const Mobile := preload("res://scripts/view/mobile_ui.gd")
const RAIL := 360.0
const EXTENT := Vector2(1160, 784)
const REPORT_BUTTON := Rect2(751, 56, 377, 40)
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
const CANNON := Rect2(751, 598, 181, 31)
const FIELD := Rect2(938, 598, 189, 31)
const SUPPLY := Rect2(247, 17, 136, 44)
const PREV_ROUTES := Rect2(986, 105, 40, 38)
const NEXT_ROUTES := Rect2(1088, 105, 40, 38)
const ROUTES_PER_PAGE := 3

var _tap_buttons: Dictionary[String, Button] = {}
var _selection: Label
var target: GameState.Struct
var _site := Vector3.INF
var _pointer := Vector2.ZERO
var _st: GameState
var _fog: FogView
var _supply := false
var _page := 0
var _my_id: int
var _hover: GameState.Struct
var _building := false
var _tiles: Array[GameState.Struct] = []
var _hint: Label
var _refresh := 0.0
var urgent: Array[GameState.Struct] = []
var _dawn_left := 0.0
var _show_report := false
var _walls_at_dawn := ""
var _repair_at_dawn := {}
var _urgent_count_at_dawn := 0


func setup(st: GameState, my_id: int, hint: Label, fog: FogView) -> void:
	_st = st
	_fog = fog
	_my_id = my_id
	_hint = hint
	hide()
	mouse_filter = MOUSE_FILTER_STOP
	size = EXTENT
	if Mobile.enabled:
		_touch_tools()
		if OS.has_feature("android"):
			visibility_changed.connect(func() -> void:
				print("OSADA_PLAN_OPEN" if visible else "OSADA_PLAN_CLOSED"))
	get_viewport().size_changed.connect(_place)
	_place()
	for s in st.structs:
		if s.camp < 0 and (s.kind in WALLS or s.kind in TOWERS or s.kind in SHORT \
				or s.kind in ["workshop", "forge", "infirmary", "storehouse", "sanctuary"]):
			_tiles.append(s)
	_update_hint()


func _place() -> void:
	var wide := Vector2(RAIL + 18, 0) if Mobile.enabled else Vector2.ZERO
	position = ((get_viewport_rect().size - size - wide) * 0.5).round()


## Пальцем сначала рассматриваем участок. Отдельная кнопка отдаёт приказ,
## чтобы соседнее касание при выборе ворот не уводило стрелков со стены.
func _touch_tools() -> void:
	var strip := VBoxContainer.new()
	strip.position = Vector2(size.x + 18, 0)
	strip.size = Vector2(RAIL, size.y)
	strip.add_theme_constant_override("separation", 14)
	add_child(strip)
	_selection = Label.new()
	_selection.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_selection.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_selection.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_selection.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_selection.add_theme_font_size_override("font_size", 30)
	_selection.add_theme_color_override("font_color", PAPER)
	var backing := StyleBoxFlat.new()
	backing.bg_color = Color("151c22ed")
	backing.set_corner_radius_all(12)
	backing.content_margin_left = 14
	backing.content_margin_right = 14
	_selection.add_theme_stylebox_override("normal", backing)
	strip.add_child(_selection)
	for key: String in ["goal", "place", "order", "close"]:
		var b := Button.new()
		Mobile.button(b, key == "close")
		b.add_theme_font_size_override("font_size", 29)
		b.pressed.connect(_press_tool.bind(key))
		strip.add_child(b)
		_tap_buttons[key] = b
	_tap_buttons.close.text = "Вернуться в бой"


func _press_tool(key: String) -> void:
	match key:
		"close":
			hide()
		"goal":
			if _hover == null or _preview(_pointer).is_finite() or _price(_hover).is_empty() or (not _st.cannon_unlocked and _hover in [_st.cannon_site, _st.field_site]):
				target = null
				_site = Vector3.INF
				_update_hint()
			else:
				pin(_pointer)
		"place", "order":
			var cmd := command_at(_pointer)
			if not cmd.is_empty():
				touch_command.emit(cmd)
	queue_redraw()


func _touch_status() -> void:
	var preview := _preview(_pointer)
	var choosing := preview.is_finite()
	var tile := target if choosing else _hover
	var can_pin := tile != null and not _price(tile).is_empty() and (_st.cannon_unlocked or tile not in [_st.cannon_site, _st.field_site])
	_tap_buttons.goal.visible = can_pin or target != null
	_tap_buttons.goal.text = "Снять цель" if not can_pin or tile == target else "Отметить цель"
	_tap_buttons.place.visible = choosing
	_tap_buttons.place.text = "Поставить флажок"
	_tap_buttons.place.disabled = choosing and _st.yards.reason(_st, target, preview) != ""
	# Внутри двора command_at меняет точку постройки. Здесь только проверяем стену.
	var order := [] if choosing else command_at(_pointer)
	_tap_buttons.order.visible = not order.is_empty()
	if not order.is_empty():
		_tap_buttons.order.text = order_label(order[1]).replace(" до рассвета", "").replace("Лучники  ·  Автооборона", "Автооборона")
	if choosing:
		if _tap_buttons.place.disabled:
			_selection.text = _st.yards.reason(_st, target, preview)
		elif preview == _site:
			_selection.text = "Место выбрано. Подойди к флажку и начни стройку."
		else:
			_selection.text = _title(target) + "\nВыбери место во дворе и поставь флажок."
	elif tile != null:
		_selection.text = _title(tile)
	elif _choosing():
		_selection.text = "Коснись свободного места во дворе."
	else:
		_selection.text = "Коснись стены или постройки, чтобы увидеть действия."


func _gui_input(event: InputEvent) -> void:
	if not Mobile.enabled or not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	var point: Vector2 = event.position
	if REPORT_BUTTON.has_point(point) or SUPPLY.has_point(point) or (_supply and (PREV_ROUTES.has_point(point) or NEXT_ROUTES.has_point(point))):
		pin(point)
	inspect(point)



func open_plan() -> void:
	_show_report = false
	_place()
	show()
	_refresh = 0.0
	inspect(Vector2.ZERO if Mobile.enabled else get_local_mouse_position())


func inspect(point: Vector2) -> void:
	_pointer = point
	_hover = _pick(point)
	queue_redraw()


func pin(point: Vector2) -> void:
	# Game забирает клики ещё до GUI. Переключатель работает в тех же координатах, что и план.
	if REPORT_BUTTON.has_point(point) and _has_report():
		_supply = false
		_show_report = not _show_report
		queue_redraw()
		return
	if SUPPLY.has_point(point) and not _known_depots().is_empty():
		_show_report = false
		_supply = not _supply
		queue_redraw()
		return
	if _supply and (PREV_ROUTES.has_point(point) or NEXT_ROUTES.has_point(point)):
		var pages := ceili(float(_known_depots().size()) / ROUTES_PER_PAGE)
		if pages > 1:
			_page = posmod(_page + (1 if NEXT_ROUTES.has_point(point) else -1), pages)
			queue_redraw()
		return
	var s := _pick(point)
	if s == null or _price(s).is_empty() or (s in [_st.cannon_site, _st.field_site] and not _st.cannon_unlocked):
		return
	_supply = false
	_show_report = false
	target = null if target == s else s
	_site = Vector3.INF
	_building = not s.built
	_update_hint()
	queue_redraw()


func _choosing() -> bool:
	return target != null and not target.built and target.kind in YardSites.KINDS


func goal_position() -> Vector3:
	if target == null:
		return Vector3.INF
	if _choosing():
		if target in [_st.cannon_site, _st.field_site] and not _site.is_finite():
			return Vector3.INF
		var pos := _site if _site.is_finite() else target.pos
		return pos if _st.yards.reason(_st, target, pos, false) == "" else Vector3.INF
	return target.pos


## Личная метка переезжает вместе с кольями. Перекрытые площадки
## можно выбрать в списке справа, даже если их больше нет в мире.
func plot_position(s: GameState.Struct) -> Vector3:
	if s.built or s.kind not in YardSites.KINDS:
		return s.pos
	if s == target:
		return goal_position()
	if _st.yards.reason(_st, s, s.pos, false) != "":
		return Vector3.INF
	if _choosing() and _site.is_finite() and goal_position().is_finite():
		if YardSites.bounds(target, _site).intersects(YardSites.bounds(s, s.pos)):
			return Vector3.INF
	return s.pos


func options_for(h: GameState.Hero) -> Dictionary:
	var opts := _st.options_for(h)
	if not _choosing() or opts.has("revive"):
		return opts
	var pos := goal_position()
	if pos.is_finite():
		var order := _st.yard_offer(h, target.id, pos)
		if not order.is_empty():
			opts.erase("weapons")
			opts.erase("army")
			opts["use"] = order
			return opts
	var old: GameState.Struct = opts.get("use", {}).get("s")
	if old != null and not old.built and plot_position(old) != old.pos:
		opts.erase("use")
	return opts


func _preview(point: Vector2) -> Vector3:
	if not _choosing() or _show_report or _supply:
		return Vector3.INF
	var p := (point - ORIGIN) / SCALE
	if maxf(absf(p.x), absf(p.y)) >= 245.0 / SCALE:
		return Vector3.INF
	return YardSites.snap(target, Vector3(p.x, 0, p.y))


## Полоса вокруг стен удобнее тонкого прямоугольника конкретной секции.
func command_at(point: Vector2) -> Array:
	var pos := _preview(point)
	if pos.is_finite():
		if _st.yards.reason(_st, target, pos) == "":
			_site = pos
			_update_hint()
		inspect(point)
		return []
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


func _button(i: int) -> Rect2:
	return Rect2(751 + 127 * (i % 3), 480 + 39 * (i / 3), 122, 34)


func _pick(point: Vector2) -> GameState.Struct:
	if not _supply and not _show_report:
		if FIELD.has_point(point):
			return _st.field_site
		if CANNON.has_point(point):
			return _st.cannon_site
		for i in _st.yards.houses.size():
			if _button(i).has_point(point):
				return _st.yards.houses[i]
	for s in _tiles + _st.yards.platforms:
		if _rect(s).has_point(point):
			return s
	return null


func _has_report() -> bool:
	return not _st.is_night() and not _st.night_report.is_empty()


## Личные строки у орудий уже входят в урон баллисты и катапульты.
func _total_damage(report: Dictionary) -> int:
	var damage := 0.0
	for row: Dictionary in report.rows.values():
		damage += float(row.damage)
	return roundi(damage)


## Стоимость и проломы фиксируем до дневного ремонта.
func dawn() -> String:
	_record_damage()
	var lines: Array[String] = []
	if _has_report():
		var report := _st.night_report
		lines.append("Убито %d, из них лучниками %d  ·  Урон %d" % [report.total, report.rows.archer.kills, _total_damage(report)])
	lines.append(_walls_at_dawn)
	if not _repair_at_dawn.is_empty():
		var label := "Ремонт двух участков" if _urgent_count_at_dawn > 1 else "Ремонт участка"
		lines.append(label + "  ·  " + _repair_text(_repair_at_dawn))
	return "\n".join(lines)


func _damaged_wall(s: GameState.Struct) -> bool:
	return s.kind in WALLS and s.built and s.hp < s.max_hp


func _record_damage() -> void:
	urgent.clear()
	_dawn_left = 0.0
	_repair_at_dawn = {}
	_urgent_count_at_dawn = 0
	var breaches := 0
	var damaged: Array[GameState.Struct] = []
	for s in _tiles:
		if not _damaged_wall(s):
			continue
		if not s.alive():
			breaches += 1
		damaged.append(s)
	if damaged.is_empty():
		_walls_at_dawn = "Стены и ворота целы"
		return
	# Сначала полные проломы, дальше самый низкий процент прочности.
	damaged.sort_custom(func(a: GameState.Struct, b: GameState.Struct) -> bool:
		return a.hp / a.max_hp < b.hp / b.max_hp)
	urgent = damaged.slice(0, 2)
	_dawn_left = 12.0
	_urgent_count_at_dawn = urgent.size()
	_repair_at_dawn = _repair_cost(urgent)
	var holes := "Проломов нет" if breaches == 0 else "Проломов %d" % breaches
	_walls_at_dawn = "%s  ·  Повреждено участков %d" % [holes, damaged.size()]


func _repair_cost(sections: Array[GameState.Struct]) -> Dictionary:
	var cost := {}
	for s in sections:
		var price := _price(s)
		for key in price:
			cost[key] = int(cost.get(key, 0)) + int(price[key])
	return cost


func _process(dt: float) -> void:
	if visible and Mobile.enabled:
		_touch_status()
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
	_refresh -= dt
	if _refresh <= 0.0 or goal_finished():
		_refresh = 0.15
		_update_hint()
		if visible:
			if not _has_report():
				_show_report = false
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


func _materials(amount: Vector3i) -> Dictionary:
	return {"wood": amount.x, "stone": amount.y, "iron": amount.z}


## При загрузке телеги запас на месте уже уменьшен. Укрытый возчик и возчик
## без главного склада сохраняют груз, но до разгрузки ещё не доберутся.
func _supplies() -> Dictionary:
	var main := _st.has_building("storehouse")
	var carts := Vector3i.ZERO
	var ready := Vector3i.ZERO
	var ruins := Vector3i.ZERO
	var partial := {}
	var full := Vector3i.ZERO
	var depots := _known_depots()
	for i in depots.size():
		var s := depots[i]
		var amount := Vector3i(s.depot_wood, s.depot_stone, s.depot_iron)
		if s.alive():
			ready += amount
			if s.depot_total() >= Defs.DEPOT_CART_CAP:
				full += amount
			elif amount != Vector3i.ZERO:
				partial[i + 1] = s
		else:
			ruins += amount
	for u: GameState.Soldier in _st.soldiers.values():
		if u.alive and u.kind == "worker" and u.depot_id >= 0:
			if main and not u.hidden:
				carts += _cargo(u)
			else:
				ready += _cargo(u)
				full += _cargo(u)
	return {"main": main, "carts": _materials(carts), "ready": _materials(ready),
		"ruins": _materials(ruins), "partial": partial, "full": _materials(full)}


## Каждый источник покрывает только остаток цены. Для оплаты доступен лишь запас замка.
func _cost_breakdown(cost: Dictionary) -> Dictionary:
	var h: GameState.Hero = _st.heroes.get(_my_id)
	var supplies := _supplies()
	var waiting := {}
	var restore := false
	var stock := {}
	var bag := {}
	var hauling := {}
	var need := {}
	for res in cost:
		var left := int(cost[res])
		var stored := mini(left, int(_st.stock.get(res, 0)))
		if stored > 0:
			stock[res] = stored
			left -= stored
		var carried := mini(left, int(h.carry.get(res, 0))) if h != null else 0
		if carried > 0:
			bag[res] = carried
			left -= carried
		var incoming := mini(left, int(supplies.carts.get(res, 0)))
		if incoming > 0:
			hauling[res] = incoming
			left -= incoming
		var ready := int(supplies.ready.get(res, 0))
		var pending := mini(left, ready + int(supplies.ruins.get(res, 0)))
		if pending > 0:
			waiting[res] = pending
			restore = restore or pending > ready
			left -= pending
		if left > 0:
			need[res] = left
	return {"stock": stock, "bag": bag, "hauling": hauling, "waiting": waiting, "need": need,
		"main": supplies.main, "restore": restore, "trip": _trip_hint(supplies, waiting)}


## В расчёт берём только маршруты с нужным сырьём. Если его хватает на
## складах с полным грузом, ждать пополнения других точек необязательно.
func _trip_hint(supplies: Dictionary, waiting: Dictionary) -> String:
	if waiting.is_empty() or supplies.partial.is_empty():
		return ""
	var full: Dictionary = supplies.full
	var routes := PackedStringArray()
	for number in supplies.partial:
		var s: GameState.Struct = supplies.partial[number]
		if (s.depot_stone > 0 and waiting.get("stone", 0) > full.stone) \
				or (s.depot_wood > 0 and waiting.get("wood", 0) > full.wood) \
				or (s.depot_iron > 0 and waiting.get("iron", 0) > full.iron):
			var left := _st.cart_shortfall(s.depot_total())
			if left == 0:
				return "У склада берут и неполный груз"
			routes.append("%s ещё %d" % [_route_name(s, number), left])
	if routes.size() > 2:
		return "Неполных рейсов %d · см. снабжение" % routes.size()
	if routes.is_empty():
		return ""
	return "До рейса · " + " · ".join(routes) + (" ед. любого груза" if routes.size() == 1 else "")


func _delivery_hint(parts: Dictionary) -> String:
	if not parts.waiting.is_empty():
		if not parts.main:
			return "Восстанови склад в замке"
		if parts.restore:
			return "Восстанови мини-склад"
		if not parts.trip.is_empty():
			return parts.trip
		if not parts.bag.is_empty():
			return "Сдай добычу и проверь снабжение"
		return "Проверь вывоз в разделе «Снабжение»"
	if not parts.bag.is_empty():
		return "Отнеси добычу в замок"
	if not parts.hauling.is_empty():
		return "Дождись разгрузки"
	return "На складе хватает"


func _remaining(cost: Dictionary, repair: bool, show_total := false) -> PackedStringArray:
	var parts := _cost_breakdown(cost)
	var need: Dictionary = parts.need
	var hauling: Dictionary = parts.hauling
	var lines := PackedStringArray()
	if not need.is_empty():
		lines.append("Добыть · " + (_repair_text(need) if repair else Defs.cost_text(need)))
	else:
		var action := _delivery_hint(parts)
		if repair and show_total and action == parts.trip:
			lines.append(_repair_text(cost))
		elif repair and show_total:
			action = _repair_text(cost) + " · " + action.to_lower()
		lines.append(action)
	if need.is_empty() and not parts.bag.is_empty() and not parts.trip.is_empty() and parts.main and not parts.restore:
		lines.append("Сдай добычу в замке")
	if not hauling.is_empty():
		lines.append("Везут · " + Defs.cost_text(hauling))
	if not parts.waiting.is_empty():
		var label := "К вывозу"
		if not need.is_empty() and (not parts.main or parts.restore):
			label = "Почини склад" if not parts.main else "Почини мини-склад"
		lines.append(label + " · " + Defs.cost_text(parts.waiting))
		if not need.is_empty() and parts.main and not parts.restore and not parts.trip.is_empty():
			lines.append(parts.trip)
	return lines


func goal_finished() -> bool:
	if target in [_st.cannon_site, _st.field_site] and _site.is_finite():
		for gun in _st.yards.platforms:
			if gun.pos == _site:
				return true
	return target != null and (target.built if _building else target.hp >= target.max_hp)


func _update_hint() -> void:
	if goal_finished():
		target = null
	var report_hint := "  ·  Итоги ночи" if _has_report() else ""
	if target == null:
		_hint.text = ("План двора" if Mobile.enabled else "[Tab]  План двора") + report_hint
		return
	var name_text := _title(target)
	if target.kind in WALLS:
		name_text += " · " + _side(target)
	var lines := _remaining(_price(target), target.built, true)
	if _choosing():
		if Mobile.enabled:
			lines.insert(0, "Строй у флажка" if goal_position().is_finite() else "Выбери место на плане")
		else:
			lines.insert(0, "Подойди к флажку и нажми E" if goal_position().is_finite() else "На плане укажи место ПКМ")
	_hint.text = ("" if Mobile.enabled else "[Tab]  ") + "%s%s\n%s" % [name_text, report_hint, "\n".join(lines)]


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
	elif s.kind in YardSites.KINDS:
		var at := plot_position(s)
		if not at.is_finite():
			return Rect2()
		return _plot_rect(s, at)
	elif s.kind == "sanctuary":
		span = Vector2(152, 62)
	return Rect2((center - span * 0.5).round(), span)


func _plot_rect(s: GameState.Struct, at: Vector3) -> Rect2:
	var area := YardSites.bounds(s, at)
	return Rect2(ORIGIN + area.position * SCALE, area.size * SCALE).grow(-1.5)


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
	var preview := _preview(_pointer)
	if preview.is_finite():
		var edge := (Defs.WALL - Defs.CELL * 0.5) * SCALE
		for i in range(-11, 12):
			var at := i * Defs.CELL * SCALE
			draw_line(ORIGIN + Vector2(-edge, at), ORIGIN + Vector2(edge, at), LINE)
			draw_line(ORIGIN + Vector2(at, -edge), ORIGIN + Vector2(at, edge), LINE)
	for s in _tiles + _st.yards.platforms:
		_draw_tile(s)
	if target == _st.field_site and not _show_report and not _supply:
		var z := Defs.WALL - Defs.CELL
		while z >= Defs.WALL - Defs.FIELD_GATE_DEPTH:
			var x := Defs.CELL * 1.5
			while x <= Defs.FIELD_GATE_SIDE:
				for side: int in [-1, 1]:
					var point := Vector3(x * side, 0, z)
					if _st.yards.reason(_st, target, point, false) == "":
						draw_rect(_plot_rect(target, point), Color(MINT, 0.4))
				x += Defs.CELL
			z -= Defs.CELL
	if target in [_st.cannon_site, _st.field_site] and goal_position().is_finite():
		_draw_tile(target)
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
	var guide := "ЛКМ  ·  личная цель       ПКМ  ·  лучники к стене       Отпусти Tab для выхода"
	if Mobile.enabled:
		guide = "Коснись участка, затем выбери действие справа"
	var tone := PAPER
	if preview.is_finite():
		var rect := _plot_rect(target, preview)
		var reason := _st.yards.reason(_st, target, preview)
		tone = MINT if reason == "" else BAD
		draw_rect(rect, Color(tone, 0.24))
		draw_rect(rect, tone, false, 3.0)
		guide = reason if reason != "" else "ПКМ  ·  выбрать место        Затем отпусти Tab и нажми E у флажка"
		if Mobile.enabled and reason == "":
			guide = "Поставь флажок и подойди к нему для стройки"
	_draw_info(target if preview.is_finite() or _hover == null else _hover)
	_text(Vector2(36, 762), 660, guide, 16, tone)


func _draw_tile(s: GameState.Struct) -> void:
	var rect := _rect(s)
	if not rect.has_area():
		return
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
	elif s.kind in YardSites.KINDS:
		_draw_plot(s, rect, tint)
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


func _draw_plot(s: GameState.Struct, rect: Rect2, tint: Color) -> void:
	const NAMES := {"gun_platform": "Пушка", "barracks_bow": "Луки", "barracks_sword": "Мечи", "barracks_musket": "Мушк.",
		"mage_tower": "Маги", "hut": "Хижина", "workshop": "Цех", "forge": "Кузня"}
	draw_rect(rect, Color("1a2229") if s.built else Color("302d28"))
	draw_rect(rect, tint.darkened(0.38), false, 1)
	if s.built and s.id == _st.breech:
		draw_rect(rect, Color("ff963b"), false, 2)
	if s.kind == "field_gun":
		_text(rect.position + Vector2(0, 13), rect.size.x, "П", 12, tint, HORIZONTAL_ALIGNMENT_CENTER)
		return
	var from := rect.position
	_text(from + Vector2(0, 16), rect.size.x, NAMES.get(s.kind, _title(s)), 12, PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	if s.built:
		_text(from + Vector2(0, 38), rect.size.x, "%d%%" % ceili(100 * s.hp / s.max_hp), 13, tint, HORIZONTAL_ALIGNMENT_CENTER)
		draw_rect(Rect2(from + Vector2(5, 47), Vector2((rect.size.x - 10) * s.hp / s.max_hp, 3)), tint)
	else:
		var price := _price(s)
		var at := from + Vector2(rect.size.x * 0.5 - 14, 35 - 6 * (price.size() - 1))
		for res in Defs.RES:
			if price.has(res):
				draw_rect(Rect2(at, Vector2(8, 8)), Defs.RES_COLOR[res])
				_text(at + Vector2(11, 9), 20, str(price[res]), 12, PAPER)
				at.y += 13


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
	_text(Vector2(751, 41), 380, time, 20, GOLD)
	if _has_report():
		var hover := REPORT_BUTTON.has_point(get_local_mouse_position())
		var caption := "К постройкам и запасам" if _show_report else "Итоги ночи %d" % _st.night_report.night
		draw_rect(REPORT_BUTTON, Color("514434") if hover else Color("312c25"))
		draw_rect(REPORT_BUTTON, PAPER if hover else GOLD, false, 1.5)
		_text(REPORT_BUTTON.position + Vector2(0, 27), REPORT_BUTTON.size.x, caption, 19, PAPER if hover else GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	else:
		draw_line(Vector2(751, 73), Vector2(1128, 73), LINE)
	var depots := _known_depots()
	if not depots.is_empty():
		_supply_button(SUPPLY, "Снабжение", _supply)
	if _supply and not depots.is_empty():
		_draw_supply(depots)
	elif _show_report and _has_report():
		_draw_report(_st.night_report)
	else:
		_draw_store(s)
	draw_line(Vector2(751, 662), Vector2(1128, 662), LINE)
	if urgent.is_empty():
		_text(Vector2(751, 701), 380, "Золотая рамка — твоя цель", 17, GOLD)
	else:
		_text(Vector2(751, 701), 380, "!   Первыми стоит починить эти участки", 17, BAD)
	if _st.can_order_bows() or _st.bow_side >= 0:
		_text(Vector2(751, 731), 380, order_label(_st.bow_side), 18, MINT)
		var prompt := "ПКМ по стене, чтобы отдать приказ" if _st.bow_side < 0 else "Ещё раз по той же стене — автооборона"
		if Mobile.enabled:
			prompt = "Коснись стены и выбери приказ справа"
		_text(Vector2(751, 756), 380, prompt, 16, MUTED)
	else:
		_text(Vector2(751, 731), 380, "Нужна казарма или свободный лучник", 16, MUTED)


func _draw_store(s: GameState.Struct) -> void:
	if s == null:
		_text(Vector2(751, 132), 380, "Стройка и ремонт", 26, PAPER)
		_text(Vector2(751, 175), 380, "Отметь цель кнопкой справа." if Mobile.enabled else "ЛКМ закрепит цель на плане.", 19, MUTED)
		_text(Vector2(751, 205), 380, "Повторное нажатие снимет её." if Mobile.enabled else "Повторный щелчок снимет её.", 19, MUTED)
		_text(Vector2(751, 259), 380, "До первой постройки", 20, GOLD)
		_text(Vector2(751, 291), 380, "Выбери здание на плане или в списке.", 18, PAPER)
		_text(Vector2(751, 321), 380, "Укажи свободное место во дворе." if Mobile.enabled else "ПКМ укажи свободное место во дворе.", 18, PAPER)
		_text(Vector2(751, 351), 380, "Начни стройку у флажка." if Mobile.enabled else "Отпусти Tab и нажми E у флажка.", 18, PAPER)
		_text(Vector2(751, 401), 380, "Руины восстанавливай на месте." if Mobile.enabled else "Руины восстанавливай на месте по R.", 18, MUTED)
	else:
		_draw_details(s)
	for i in _st.yards.houses.size():
		var house := _st.yards.houses[i]
		var button := _button(i)
		var color := GOLD if house == target else (MINT if house.alive() else (BAD if house.built else PAPER))
		draw_rect(button, Color("514434") if house == target else Color("25323b"))
		draw_rect(button, color if house == _hover or house == target else LINE, false, 1.5)
		_text(button.position + Vector2(0, 23), button.size.x, SHORT.get(house.kind, _title(house)), 16, color, HORIZONTAL_ALIGNMENT_CENTER)
	for gun: GameState.Struct in [_st.cannon_site, _st.field_site]:
		var button := FIELD if gun == _st.field_site else CANNON
		var selected := target == gun
		var border := GOLD if selected or _hover == gun else LINE
		draw_rect(button, Color("514434") if selected else Color("25323b"))
		draw_rect(button, border, false, 1.5)
		var label := "Полевая у ворот" if gun == _st.field_site else "Пушка на помосте"
		if not _st.cannon_unlocked:
			label = "Полевая · станок" if gun == _st.field_site else "Помост · станок"
		_text(button.position + Vector2(0, 21), button.size.x, label, 16, GOLD if _st.cannon_unlocked else MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(751, 647), 68, "Склад", 16, PAPER)
	for i in Defs.RES.size():
		var res: String = Defs.RES[i]
		var x := 821 + i * 62
		draw_rect(Rect2(x, 635, 12, 12), Defs.RES_COLOR[res])
		_text(Vector2(x + 18, 647), 56, str(_st.stock.get(res, 0)), 17, PAPER)


func _draw_details(s: GameState.Struct) -> void:
	var info: Dictionary = Defs.STRUCT[s.kind]
	var detail := String(info.get("hint", ""))
	var cost := _price(s)
	_text(Vector2(751, 127), 385, _title(s), 26, PAPER)
	if s.kind in WALLS:
		detail = "Сторона · " + _side(s)
	elif s.kind in Defs.GUN_SITES:
		var mode := _st.gun_label(s) if s.built else ("У южных ворот · с затвором картечь" if s == _st.field_site else "Затвор пробивает первую броню")
		detail = "%s\nУрон %d · %.1f–%.1f м · %.1f с" % [mode, _st.gun_damage(s), Defs.WEAPONS[s.weapon].min,
			_st.gun_range(s), _st.weapon_reload(s.weapon)]
		if _st.powder_level > 0:
			detail += " · порох %d/%d" % [_st.powder_level, Defs.POWDER_MAX]
	elif s.slot:
		detail = Defs.WEAPONS[s.weapon].name if s.weapon != "" else "Место под орудие"
	draw_multiline_string(ThemeDB.fallback_font, Vector2(751, 163), detail.left(1).to_upper() + detail.substr(1), HORIZONTAL_ALIGNMENT_LEFT, 375, 18, 2, MUTED)
	if s.built and s.max_hp > 0.0:
		_text(Vector2(751, 228), 380, "Прочность   %d / %d" % [ceili(s.hp), int(s.max_hp)], 19, PAPER)
	if cost.is_empty():
		if s.kind == "rgate" and not s.built:
			_text(Vector2(751, 228), 380, "Появятся с первой секцией стороны", 17, MUTED)
		return
	# На починку нужен один материал, на стройку до трёх. Низ таблицы оставляем на месте.
	var y := 268 - 26 * (cost.size() - 1)
	var label := "Полная починка · округлено вверх" if s.built else "Постройка"
	_text(Vector2(751, y), 380, label, 17, MUTED)
	_text(Vector2(751, y + 28), 380, _repair_text(cost) if s.built else Defs.cost_text(cost), 18, PAPER)
	_draw_cost_breakdown(cost, s.built, y + 58)
	if not s.built and s.kind.begins_with("barracks_"):
		var recruit := String(info.train[0])
		_text(Vector2(751, 411), 380, "%s · %s" % [Defs.SOLDIERS[recruit].name, Defs.cost_text(_st.recruit_cost(recruit))], 17, MUTED)
	var action := "Закрепить ремонт" if s.built else "Закрепить стройку"
	if s == target:
		action = "Снять цель"
	if s in [_st.cannon_site, _st.field_site] and not _st.cannon_unlocked:
		_text(Vector2(751, 442), 380, "Сначала доставь трофей в замок", 17, GOLD)
	elif s.kind in YardSites.KINDS and not s.built:
		action = "ЛКМ снять цель  ·  ПКМ выбрать место" if s == target else "ЛКМ выбрать  ·  ПКМ указать место"
		if Mobile.enabled:
			action = "Коснись места во дворе" if s == target else "Отметь цель и укажи место"
		_text(Vector2(751, 442), 380, action, 17, GOLD)
		_text(Vector2(751, 466), 380, "После выбора подойди к флажку" if Mobile.enabled else "После выбора нажми E у флажка", 16, MUTED)
	else:
		_text(Vector2(751, 442), 380, action if Mobile.enabled else "ЛКМ   ·   " + action, 20, GOLD)


func _draw_cost_breakdown(cost: Dictionary, repair: bool, y: int) -> void:
	var parts := _cost_breakdown(cost)
	var columns := [parts.stock, parts.bag, parts.hauling]
	var titles := ["Склад", "Мешок", "Везут"]
	if not parts.waiting.is_empty():
		columns.append(parts.waiting)
		titles.append("Вывоз")
	columns.append(parts.need)
	titles.append("Добыть")
	var compact := columns.size() == 5
	var dx := 58 if compact else 68
	var first := 1128 - dx * columns.size()
	for i in columns.size():
		_text(Vector2(first + dx * i, y), dx, titles[i], 14 if compact else 17, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	draw_line(Vector2(751, y + 8), Vector2(1128, y + 8), LINE)
	y += 30
	for res in Defs.RES:
		if not cost.has(res):
			continue
		_text(Vector2(751, y), first - 751, Defs.RES_NAME[res], 15 if compact else 18, PAPER)
		for i in columns.size():
			var last := i == columns.size() - 1
			var amount := int(columns[i].get(res, 0))
			var text := "до %d" % amount if repair and last and amount > 0 else str(amount)
			var tone := MINT if last else GOLD if i == 3 else PAPER
			_text(Vector2(first + dx * i, y), dx, text, 16 if compact else 18, tone if amount > 0 else MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		y += 26
	if not parts.need.is_empty() and (not compact or (parts.main and not parts.restore and parts.trip.is_empty())):
		_text(Vector2(751, y + 3), 377, "На оплату идёт только запас замка", 17, MUTED)
		return
	var prompt := _delivery_hint(parts)
	if not compact and not parts.bag.is_empty() and not parts.hauling.is_empty():
		prompt = "Сдай добычу и дождись разгрузки"
	var px := 16 if ThemeDB.fallback_font.get_string_size(prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x > 377 else 17
	_text(Vector2(751, y + 3), 377, prompt, px, GOLD if compact else MINT)


func _known_depots() -> Array[GameState.Struct]:
	var result: Array[GameState.Struct] = []
	for i in range(_st.map.structs.size(), _st.structs.size()):
		var s := _st.structs[i]
		if s.kind == "depot" and s.camp < 0 and _fog.known(s.pos.x, s.pos.z):
			result.append(s)
	return result


func _driver(s: GameState.Struct) -> GameState.Soldier:
	for u: GameState.Soldier in _st.soldiers.values():
		if u.alive and u.depot_id == s.id:
			return u
	return null


func _cargo(u: GameState.Soldier) -> Vector3i:
	return Vector3i.ZERO if u == null else Vector3i(u.cart_wood, u.cart_stone, u.cart_iron)


func _to_load(amount: int) -> String:
	var left := Defs.DEPOT_CART_CAP - amount
	if left <= 0:
		return "На рейс хватает"
	if _st.last_cart_trip():
		return "До полной +%d" % left
	return "До рейса ещё %d" % _st.cart_shortfall(amount)


## Задание возчика и таймер его найма остаются у хоста. По остановке
## телеги нельзя судить о проходимости дороги.
func _route_status(s: GameState.Struct, u: GameState.Soldier, amount: int) -> String:
	if not s.alive():
		return "Мини-склад разрушен · запас сохранён"
	if not _st.has_building("storehouse"):
		return "Восстанови склад в замке"
	if u == null:
		if not _st.has_building("hut"):
			return "Нет возчика · нужна хижина работяг"
		if _st.is_night():
			return "Нет возчика · ночью найма нет"
		var lack := _st.shortage_text(_st.recruit_cost("worker"))
		if not lack.is_empty():
			return "На найм нужно ещё · " + lack
		return "Хижина готовит возчика"
	if u.hidden:
		return "Возчик укрылся в хижине"
	if not _fog.seen(u.pos.x, u.pos.z):
		return "Возчик вне обзора"
	if _cargo(u) != Vector3i.ZERO:
		return "Возчик везёт груз в замок" if u.moving else "Телега с грузом стоит"
	var near := Vector2(u.pos.x - s.pos.x, u.pos.z - s.pos.z).length() <= Defs.REACH
	if near and _st.cart_shortfall(amount) == 0:
		return "Возчик у мини-склада"
	if _st.is_night():
		return "Ночью за грузом не выезжают"
	if _st.last_cart_trip():
		return "После колокола новых выездов нет"
	if near:
		return "Возчик ждёт полной загрузки"
	return "Возчик едет за грузом" if u.moving else "Пустая телега стоит"


func depot_tip(s: GameState.Struct) -> PackedStringArray:
	var u := _driver(s)
	var cart := _cargo(u)
	var amount := s.depot_total()
	return PackedStringArray([
		"На месте %d · дерево %d, камень %d, железо %d" % [amount, s.depot_wood, s.depot_stone, s.depot_iron],
		"В телеге %d · дерево %d, камень %d, железо %d" % [cart.x + cart.y + cart.z, cart.x, cart.y, cart.z],
		_load_rule() if _st.last_cart_trip() else "Рейс от %d ед. · %s" % [Defs.DEPOT_CART_CAP, _to_load(amount)],
		_route_status(s, u, amount),
		"План двора · Снабжение" if Mobile.enabled else "[Tab]  План двора · Снабжение",
	])


func _load_rule() -> String:
	if _st.last_cart_trip():
		return "После колокола берут и меньше %d ед." % Defs.DEPOT_CART_CAP
	return "На рейс — %d ед. Груз можно смешивать." % Defs.DEPOT_CART_CAP


func _supply_button(rect: Rect2, title: String, active := false) -> void:
	var hot := rect.has_point(get_local_mouse_position())
	draw_rect(rect, Color("304940") if active else Color("25323b"))
	draw_rect(rect, PAPER if hot else (MINT if active else GOLD), false, 1.5)
	_text(Vector2(rect.position.x, rect.get_center().y + 6), rect.size.x, title, 18, MINT if active else PAPER, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_supply(depots: Array[GameState.Struct]) -> void:
	var pages := ceili(float(depots.size()) / ROUTES_PER_PAGE)
	_page = mini(_page, pages - 1)
	_text(Vector2(751, 131), 230, "Рейсы в замок", 20, PAPER)
	if pages > 1:
		_supply_button(PREV_ROUTES, "‹")
		_supply_button(NEXT_ROUTES, "›")
		var counter := "%d/%d" % [_page + 1, pages]
		_text(Vector2(PREV_ROUTES.end.x, 130), NEXT_ROUTES.position.x - PREV_ROUTES.end.x, counter, 16, PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_text(Vector2(751, 162), 377, _load_rule(), 17, GOLD)
	for i in 4:
		_text(Vector2(844 + 71 * i, 194), 71, ["Дерево", "Камень", "Железо", "Всего"][i], 16, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_supply_row(218, "В замке", Vector3i(_st.stock.wood, _st.stock.stone, _st.stock.iron), PAPER)
	var start := _page * ROUTES_PER_PAGE
	for i in range(start, mini(start + ROUTES_PER_PAGE, depots.size())):
		_draw_route(depots[i], i + 1, 256 + (i - start) * 137)
	_text(Vector2(751, 646), 377, "Груз пополнит запас замка при разгрузке.", 16, MUTED)


func _supply_row(y: int, title: String, amounts: Vector3i, tone: Color) -> void:
	_text(Vector2(751, y), 93, title, 16, MUTED)
	var values := [amounts.x, amounts.y, amounts.z, amounts.x + amounts.y + amounts.z]
	for i in 4:
		_text(Vector2(844 + 71 * i, y), 71, str(values[i]), 17, tone if values[i] > 0 else MUTED, HORIZONTAL_ALIGNMENT_CENTER)


## На плане север вверху. Считаем от замка, независимо от поворота камеры героя.
func _route_name(s: GameState.Struct, number: int) -> String:
	const DIRECTIONS := ["С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З", "СЗ"]
	var sector := roundi(atan2(s.pos.x, -s.pos.z) / (PI / 4.0))
	return "%s №%d" % [DIRECTIONS[posmod(sector, 8)], number]


func _draw_route(s: GameState.Struct, number: int, y: int) -> void:
	var u := _driver(s)
	var amount := s.depot_total()
	var tint := MINT if amount >= Defs.DEPOT_CART_CAP else GOLD
	var where := "%s   %s %d · %s %d м" % [_route_name(s, number), "С" if s.pos.z < 0 else "Ю", absf(s.pos.z),
		"З" if s.pos.x < 0 else "В", absf(s.pos.x)]
	_text(Vector2(751, y), 222, where, 16, PAPER)
	_text(Vector2(978, y), 150, _to_load(amount), 16, tint, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_rect(Rect2(751, y + 9, 377, 4), LINE)
	draw_rect(Rect2(751, y + 9, 377 * minf(1.0, float(amount) / Defs.DEPOT_CART_CAP), 4), tint)
	_supply_row(y + 36, "На месте", Vector3i(s.depot_wood, s.depot_stone, s.depot_iron), PAPER)
	_supply_row(y + 60, "В телеге", _cargo(u), MINT)
	_text(Vector2(751, y + 86), 377, _route_status(s, u, amount), 17, BAD if not s.alive() else PAPER)


func _draw_report(report: Dictionary) -> void:
	const NAMES := {"hero_meshy": "Рыцарь", "hero_red": "Следопытка", "archer": "Лучники", "ballista": "Баллиста", "catapult": "Катапульта", "yard_cannon": "Пушки", "other": "Прочие"}
	var x := REPORT_BUTTON.position.x
	var width := REPORT_BUTTON.size.x
	_text(Vector2(x, 126), width, "Ночь %d  ·  Убито %d  ·  Урон %d" % [report.night, report.total, _total_damage(report)], 20, PAPER)
	_text(Vector2(x, 154), 140, "Защитники", 17, MUTED)
	for i in 3:
		_text(Vector2(x + 143 + 78 * i, 154), 78, ["Добил", "Помог", "Урон"][i], 17, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	var y := 180.0
	for key in NAMES:
		if not report.rows.has(key):
			continue
		_report_row(Vector2(x, y), NAMES[key], report.rows[key])
		y += 24
	draw_line(Vector2(x, y - 15), Vector2(x + width, y - 15), LINE)
	if not report.gunners.is_empty():
		_text(Vector2(x, y + 7), width, "У орудий · уже учтено выше", 18, GOLD)
		y += 33
		for key in report.gunners:
			_report_row(Vector2(x, y), NAMES.get(key, "Герой"), report.gunners[key])
			y += 24
	_text(Vector2(x, y), width, "Помощь — урон или лёд. Добил союзник.", 16, MUTED)
	if report.has("volleys"):
		_draw_volleys(Vector2(x, y + 30), report.volleys)
	_draw_repairs(x, width)


func _draw_repairs(x: float, width: float) -> void:
	# Даже частичная починка закрывает проход. Утренние отметки исчезают по таймеру.
	var breaches: Array[GameState.Struct] = []
	for s in _tiles:
		if _damaged_wall(s) and not s.alive():
			breaches.append(s)
	if _walls_at_dawn != "":
		_text(Vector2(x, 569), width, "Стены и ворота на рассвете", 19, GOLD)
		_text(Vector2(x, 590), width, _walls_at_dawn, 17, PAPER)
	var y := 611
	if not _repair_at_dawn.is_empty() or not breaches.is_empty():
		_repair_row(Vector2(x, y), "Полная починка", MUTED)
		y += 21
	if not _repair_at_dawn.is_empty():
		var label := "Утром · 2 срочных участка" if _urgent_count_at_dawn > 1 else "Утром · 1 срочный участок"
		_repair_row(Vector2(x, y), label, PAPER, _repair_at_dawn)
		y += 21
	if breaches.is_empty():
		_text(Vector2(x, y), width, "Сейчас проломов нет", 17, MINT)
	else:
		var label := "Сейчас · все проломы (%d)" % breaches.size() if breaches.size() > 1 else "Сейчас · 1 пролом"
		_repair_row(Vector2(x, y), label, GOLD, _repair_cost(breaches))


func _repair_row(at: Vector2, title: String, tone: Color, cost: Dictionary = {}) -> void:
	var px := 16 if cost.is_empty() else 17
	var first := REPORT_BUTTON.size.x - 140
	_text(at, first, title, px, tone)
	for i in 2:
		var key: String = ["wood", "stone"][i]
		var caption: String = Defs.RES_NAME[key]
		if not cost.is_empty():
			caption = "до %d" % cost[key] if cost.has(key) else "—"
		_text(at + Vector2(first + 70 * i, 0), 70, caption, px, tone, HORIZONTAL_ALIGNMENT_RIGHT)


func _draw_volleys(at: Vector2, volleys: Dictionary) -> void:
	var width := REPORT_BUTTON.size.x
	_text(at, width, "Зачарованные залпы лучников", 19, GOLD)
	var col := width / 6.0
	for i in 5:
		var title: String = ["Выдано", "Стрел", "В цель", "Мимо", "Сгорело"][i]
		_text(at + Vector2(col * (i + 1), 24), col, title, 15, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	for key in ["fire", "ice"]:
		var row: Dictionary = volleys[key]
		var pos := at + Vector2(0, 46 if key == "fire" else 68)
		_text(pos, col, "Огонь" if key == "fire" else "Лёд", 17, PAPER)
		var values := [row.issued, row.fired, row.hits, row.misses, row.unused]
		for i in values.size():
			var tone := MUTED if values[i] == 0 else PAPER
			_text(pos + Vector2(col * (i + 1), 0), col, str(values[i]), 17, tone, HORIZONTAL_ALIGNMENT_CENTER)
	_text(at + Vector2(0, 90), width, "Выдано с учётом запаса на закате.", 16, MUTED)
	if volleys.fire.flying + volleys.ice.flying > 0:
		_text(at + Vector2(0, 111), width, "Сгорело в полёте · огонь %d, лёд %d" % [volleys.fire.flying, volleys.ice.flying], 16, MUTED)


func _report_row(at: Vector2, title: String, row: Dictionary) -> void:
	_text(at, 140, title, 18, PAPER)
	var values := [row.kills, row.assists, roundi(row.damage)]
	for i in 3:
		var tone := MUTED if values[i] == 0 else (MINT if i == 0 else PAPER)
		_text(at + Vector2(143 + i * 78, 0), 78, str(values[i]), 18, tone, HORIZONTAL_ALIGNMENT_RIGHT)
