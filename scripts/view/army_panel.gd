extends ColorRect
## Состав и специализации гарнизона, полевой обед и развитие замка. Состояние меняется только по ответу хоста.

signal requested(cmd: Array)
signal closed

const GOLD := Color("ffda83")
const INK := Color("f5ebd1")
const DIM := Color("d7c6a9")
const WARN := Color("ffb28e")
const GREEN := Color("abddac")

var _normal := _style(Color("493923"), Color("987544"))
var _hover := _style(Color("654c2b"), Color("edbd68"))
var _disabled := _style(Color("251f19"), Color("453a2c"))
var _focus := _style(Color("eab04d18"), Color("ffcf74"))
var _st: GameState
var _my_id: int
var _site: GameState.Struct
var _main := PanelContainer.new()
var _tabs := HBoxContainer.new()
var _roster_tab: Button
var _meal_tab: Button
var _specialty_tab: Button
var _specialties := VBoxContainer.new()
var _specialty_cards := {}
var _specialty_status: Label
var _specialty_hint: Label
var _meals := VBoxContainer.new()
var _dishes := {}
var _stock: Label
var _development := VBoxContainer.new()
var _roster := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _summary: Label
var _rows := {}
var _upgrade: Button
var _title: Label
var _path_hint: Label
var _paths: Array[Button] = []
var _keys: Array[String] = []
var _previews := HBoxContainer.new()
var _notice: Label
var _workshop := GridContainer.new()
var _purchases := {}
var _decoy: Button
var _close: Button
var _dialog := PanelContainer.new()
var _pending := ""
var _specialty_cmd: Array = []
var _pending_day := 0
var _detail: Label
var _back: Button
var _confirm: Button


## Соседняя стройка и подъём не должны превращаться в открытие мастерской.
## Для казармы options_for уже сравнил расстояния и оставил обычное улучшение в use.
static func site_for(opts: Dictionary) -> GameState.Struct:
	if opts.has("revive") or opts.has("weapons"):
		return null
	if opts.has("army"):
		return opts.army
	var paths: Dictionary = opts.get("castle_paths", {})
	if paths.is_empty() or opts.has("use"):
		return null
	var site: GameState.Struct = paths.values()[0].s
	return site if site.kind == "workshop" else null


var touch := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color("100c0985")
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var main := _box(center, _main)
	_tabs.add_theme_constant_override("separation", 12)
	main.add_child(_tabs)
	var group := ButtonGroup.new()
	_roster_tab = _tab(main, group, _roster, "Состав войска")
	_tab(main, group, _development, "Развитие казарм")
	_meal_tab = _tab(main, group, _meals, "Полевой обед")
	_specialty_tab = _tab(main, group, _specialties, "Специализации")
	_specialty_tab.name = "SpecialtiesTab"
	_roster_tab.name = "RosterTab"
	_build_specialties()
	_build_roster()
	_build_meals()
	_title = _label(_development, "", 25, GOLD)
	_path_hint = _label(_development, "Выбор пути общий и действует до конца партии.", 19, INK)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 14)
	_development.add_child(choices)
	for i in 2:
		var button := _button(choices, "", 380, 148)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.pressed.connect(func() -> void: _ask(_keys[i]))
		_paths.append(button)
	_previews.add_theme_constant_override("separation", 14)
	_development.add_child(_previews)
	_notice = _label(_development, "", 19, DIM)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_workshop.columns = 2
	_workshop.add_theme_constant_override("h_separation", 14)
	_workshop.add_theme_constant_override("v_separation", 10)
	_development.add_child(_workshop)
	for key: String in Defs.WORKSHOP_UPGRADES:
		var buy := _button(_workshop, "", 380, 100)
		buy.name = "Workshop_" + key
		buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buy.add_theme_font_size_override("font_size", 18)
		buy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		buy.pressed.connect(_buy_workshop.bind(key))
		_purchases[key] = buy
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 14)
	main.add_child(footer)
	_decoy = _button(footer, "", 520, 42)
	_decoy.add_theme_font_size_override("font_size", 18)
	_decoy.tooltip_text = "Плотники поставят обманку у южных ворот.\nНочью зажгите фонарь [E] перед первым налётом.\nОгонь горит %d с. Успейте, и Феникс опустится под мечи на %d с." % [Defs.DECOY_BURN, Defs.DECOY_HOLD]
	if touch:
		_decoy.tooltip_text = _decoy.tooltip_text.replace(" [E]", "")
	_decoy.pressed.connect(_buy_decoy)
	_close = _button(footer, "Закрыть   ·   Esc", 230, 42)
	_close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_close.pressed.connect(closed.emit)

	var dialog := _box(center, _dialog)
	_label(dialog, "Подтвердить выбор для всего замка?", 26, GOLD)
	_detail = _label(dialog, "", 21, INK)
	_detail.custom_minimum_size.x = 740
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(dialog, "До конца партии изменить этот выбор нельзя.", 20, WARN)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 16)
	dialog.add_child(actions)
	_back = _button(actions, "Назад   ·   Esc", 220, 48)
	_back.name = "CancelChoice"
	_back.pressed.connect(cancel_confirmation)
	_confirm = _button(actions, "Подтвердить", 270, 48)
	_confirm.name = "ConfirmChoice"
	_confirm.pressed.connect(_confirm_choice)
	resized.connect(_fit_panel)
	_dialog.hide()


func _fit_panel() -> void:
	# Высоту задаёт окно, длинный список бойцов прокручивается внутри вкладки.
	var limit := Vector2(1200, 736) if _tabs.visible else Vector2(1062, 0)
	if touch:
		limit = Vector2(1300, 848) if _tabs.visible else Vector2(1120, 0)
	_main.custom_minimum_size = (size - Vector2(24, 24)).clamp(Vector2.ZERO, limit)


func _box(parent: Control, panel: PanelContainer, margin: int = 24) -> VBoxContainer:
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("201b17fc")
	frame.border_color = Color("ad8953")
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(10)
	frame.set_content_margin_all(margin)
	panel.add_theme_stylebox_override("panel", frame)
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8 if margin < 24 else 11)
	panel.add_child(box)
	return box


func _label(parent: Control, text: String, pixels: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func _style(fill: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(2)
	style.set_corner_radius_all(5)
	style.set_content_margin_all(4)
	return style


func _button(parent: Control, text: String, width: int, height: int) -> Button:
	var button := Button.new()
	button.text = text.trim_suffix("   ·   Esc") if touch else text
	button.custom_minimum_size = Vector2(width, height)
	if touch:
		button.custom_minimum_size.y = maxf(height, 100)
		if width == 40:
			button.custom_minimum_size.x = 106
	button.add_theme_font_size_override("font_size", 20)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_disabled_color", Color("ad9e88"))
	button.add_theme_stylebox_override("normal", _normal)
	button.add_theme_stylebox_override("hover", _hover)
	button.add_theme_stylebox_override("pressed", _hover)
	button.add_theme_stylebox_override("disabled", _disabled)
	button.add_theme_stylebox_override("focus", _focus)
	parent.add_child(button)
	return button


func _tab(main: VBoxContainer, group: ButtonGroup, page: VBoxContainer, text: String) -> Button:
	var tab := _button(_tabs, text, 0, 44)
	tab.add_theme_font_size_override("font_size", 21 if touch else 17)
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.toggle_mode = true
	tab.button_group = group
	tab.add_theme_color_override("font_pressed_color", GOLD)
	tab.pressed.connect(func() -> void:
		_show_page(page)
		_current()
	)
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_theme_constant_override("separation", 11)
	main.add_child(page)
	return tab


func _build_roster() -> void:
	_roster.add_theme_constant_override("separation", 8)
	_summary = _label(_roster, "", 23, GOLD)
	_label(_roster, "Места общие. При снижении квоты живые бойцы сохраняют роль и опыт.", 18, DIM)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.follow_focus = true
	_roster.add_child(_scroll)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(grid)
	var widths := [116, 74, 128, 90, 84, 260]
	for title: String in ["Боец", "В строю", "Квота", "В очереди", "Найм", "Пополнение"]:
		var label := _label(grid, title, 16, GOLD)
		if label.get_index() == 5:
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.custom_minimum_size.x = widths[label.get_index()]
		if label.get_index() in [0, 4, 5]:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	for kind: String in Defs.ARMY_ROLES + Defs.SPECIALTY_ROLES:
		var name_label := _label(grid, Defs.SOLDIERS[kind].name, 18, INK)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var alive := _label(grid, "", 21, INK)
		var controls := HBoxContainer.new()
		controls.alignment = BoxContainer.ALIGNMENT_CENTER
		controls.custom_minimum_size.y = 36
		grid.add_child(controls)
		var minus := _button(controls, "−", 40, 36)
		var quota := _label(controls, "", 21, GOLD)
		quota.custom_minimum_size.x = 40
		var plus := _button(controls, "+", 40, 36)
		minus.name = "Minus_" + kind
		plus.name = "Plus_" + kind
		minus.visible = kind != "commander"
		plus.visible = kind != "commander"
		minus.pressed.connect(_change.bind(kind, -1))
		plus.pressed.connect(_change.bind(kind, 1))
		var queued := _label(grid, "", 20, INK)
		var price := _label(grid, "", 18, DIM)
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var reason := _label(grid, "", 16, DIM)
		reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		reason.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var cells := [name_label, alive, controls, queued, price, reason]
		_rows[kind] = {"cells": cells, "alive": alive, "quota": quota, "minus": minus, "plus": plus,
			"queued": queued, "price": price, "reason": reason}
	_upgrade = _button(_roster, "", 0, 44)
	_upgrade.add_theme_font_size_override("font_size", 17)
	_upgrade.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_upgrade.pressed.connect(_buy_upgrade)


func _build_specialties() -> void:
	_specialties.add_theme_constant_override("separation", 7)
	_specialty_status = _label(_specialties, "", 24, GOLD)
	var days := Defs.SPECIALTY_DAYS
	_label(_specialties, "По одному выбору в %d-й, %d-й и %d-й день. Пропущенные выборы копятся." % days, 18, DIM)
	_label(_specialties, "Каждый выбор бесплатный и добавляет %d общих места до конца партии." % Defs.SPECIALTY_PLACES, 18, INK)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 12)
	_specialties.add_child(choices)
	for kind: String in Defs.SPECIALTY_ROLES:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var card := _box(choices, panel, 14)
		var title := _label(card, "", 22, GOLD)
		var effect := _label(card, "", 17, INK)
		effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		effect.custom_minimum_size = Vector2(220, 86)
		effect.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		effect.size_flags_vertical = Control.SIZE_EXPAND_FILL
		for yard: Dictionary in Defs.STRUCT.values():
			if kind in yard.get("specialties", []):
				_label(card, yard.name, 16, DIM)
				break
		var price := _label(card, "", 17, INK)
		var choose := _button(card, "Выбрать", 0, 42)
		choose.name = "Specialty_" + kind
		choose.pressed.connect(_ask_specialty.bind(kind))
		_specialty_cards[kind] = {"title": title, "effect": effect, "price": price, "choose": choose}
	_specialty_hint = _label(_specialties, "", 18, GREEN)


func _build_meals() -> void:
	_meals.add_theme_constant_override("separation", 7)
	_label(_meals, "Один обед на всё войско   ·   С заката до рассвета", 25, GOLD)
	var info := _label(_meals, "Бонус получат все бойцы, включая пополнение, расчёты и грифонов. На героев и работяг он не действует.", 18, DIM)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stock = _label(_meals, "", 20, INK)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 14)
	_meals.add_child(choices)
	for kind: String in ["hearty", "soup"]:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var card := _box(choices, panel, 16)
		var title := _label(card, "", 23, GOLD)
		var effect := _label(card, "", 20, INK)
		effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		effect.custom_minimum_size = Vector2(340, 82)
		effect.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		effect.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var buy := _button(card, "", 0, 48)
		buy.pressed.connect(_buy_meal.bind(kind))
		var reason := _label(card, "", 18, WARN)
		reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		reason.custom_minimum_size.y = 50
		_dishes[kind] = {"title": title, "effect": effect, "buy": buy, "reason": reason}


func _show_page(page: VBoxContainer) -> void:
	_roster.visible = page == _roster
	_development.visible = page == _development
	_meals.visible = page == _meals
	_specialties.visible = page == _specialties


func open(st: GameState, my_id: int, opts: Dictionary) -> void:
	_st = st
	_my_id = my_id
	_site = site_for(opts)
	_pending = ""
	_specialty_cmd = []
	_scroll.scroll_vertical = 0
	_main.show()
	_dialog.hide()
	_tabs.visible = opts.has("army")
	_fit_panel()
	if _tabs.visible:
		_roster_tab.button_pressed = true
	_show_page(_roster if _tabs.visible else _development)
	_title.text = "Развитие всех казарм" if _tabs.visible else "Развитие мастерской"
	refresh(opts)
	_close.grab_focus()
	if _roster.visible:
		for row: Dictionary in _rows.values():
			if row.minus.is_visible_in_tree() and not row.minus.disabled:
				row.minus.grab_focus()
				return
		_roster_tab.grab_focus()
	elif not _paths[0].disabled:
		_paths[0].grab_focus()
	else:
		for buy: Button in _purchases.values():
			if buy.visible and not buy.disabled:
				buy.grab_focus()
				break


func _refresh_roster(opts: Dictionary) -> void:
	for kind: String in Defs.SPECIALTY_ROLES:
		for cell: Control in _rows[kind].cells:
			cell.visible = kind in _st.specialties
	var total := 0
	for entry: Dictionary in _st.army_roster():
		var row: Dictionary = _rows[entry.kind]
		total += int(entry.alive)
		row.alive.text = str(entry.alive)
		row.quota.text = str(entry.quota)
		row.minus.disabled = not entry.can_remove
		row.plus.disabled = not entry.can_add
		row.queued.text = str(entry.queued)
		row.price.text = Defs.cost_text(entry.cost)
		var reason := String(entry.wait)
		var tint := WARN if entry.requirement != "" or entry.queued > 0 else DIM
		if entry.seconds > 0:
			reason = "Выйдет через %d с" % entry.seconds
			tint = GREEN
		if entry.kind == "commander" and entry.requirement == "":
			reason += "   ·   Автоматически по числу отрядов"
		row.reason.text = reason
		row.reason.add_theme_font_size_override("font_size", 18 if entry.seconds > 0 else 16)
		row.reason.add_theme_color_override("font_color", tint)
	_summary.text = "Войско   ·   В строю %d из %d   ·   Свободно для заказа %d" % [total, _st.army_capacity(), _st.army_available()]
	var use: Dictionary = opts.get("use", {})
	_upgrade.visible = use.get("what") == "barracks" and use.get("s") == _site
	if _upgrade.visible:
		_upgrade.disabled = not Defs.can_pay(_st.stock, use.cost)
		_upgrade.text = use.text
		if _upgrade.disabled:
			_upgrade.text += "   ·   Не хватает " + _st.shortage_text(use.cost)


func _refresh_specialties(points: int) -> void:
	var h: GameState.Hero = _st.heroes[_my_id]
	var reason := ""
	for kind: String in Defs.SPECIALTY_ROLES:
		var card: Dictionary = _specialty_cards[kind]
		var offer := _st.specialty_offer(h, _site.id, kind)
		card.offer = offer
		card.title.text = offer.title
		var effect: String = offer.text
		if kind == "longbow":
			effect = "Длинный лук, %d м. %s" % [int(Defs.SOLDIERS[kind]["range"]), effect]
		card.effect.text = effect
		card.price.text = "Найм   ·   %d еды" % int(_st.recruit_cost(kind)["food"])
		card.choose.disabled = not offer.ok
		card.choose.text = "Открыто" if offer.selected else "Выбрать"
		card.choose.add_theme_color_override("font_disabled_color", GREEN if offer.selected else DIM)
		if not offer.selected:
			reason = offer.reason
	var status := "Доступно выборов   ·   %d" % points
	if _st.specialties.size() == Defs.SPECIALTY_ROLES.size():
		status = "Все специализации открыты"
	elif reason != "":
		status = "В запасе   ·   %d     ·     %s" % [points, reason]
	_specialty_status.text = status
	if _st.specialties.is_empty():
		_specialty_hint.text = "Выберите роль для всего гарнизона днём у казармы."
	else:
		_specialty_hint.text = "Задайте квоты на вкладке «Состав войска» кнопками «+» и «−»."


func _refresh_meals() -> void:
	var h: GameState.Hero = _st.heroes[_my_id]
	_stock.text = "Еда на общем складе   ·   %d" % int(_st.stock["food"])
	for kind: String in _dishes:
		var dish: Dictionary = _dishes[kind]
		var offer: Dictionary = _st.meal_offer(h, _site.id, kind)
		var selected := _st.meal == kind
		dish.title.text = offer.title
		dish.effect.text = offer.text
		dish.buy.disabled = not offer.ok
		var action := "Купить" if offer.ok else "Цена"
		dish.buy.text = "%s   ·   %s" % [action, Defs.cost_text(offer.cost)]
		dish.reason.text = offer.reason
		if selected:
			dish.reason.text = "Действует до рассвета" if _st.is_night() else "Оплачено на ближайшую ночь"
		dish.reason.add_theme_color_override("font_color", GREEN if selected else WARN)
		dish.cmd = offer.cmd


func _build_workshop_previews() -> void:
	# До выбора хост предлагает только общие покупки. Колонки идут в порядке кнопок путей.
	for path in _keys:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var column := _box(_previews, panel, 10)
		_label(column, "После выбора можно купить", 18, GOLD)
		for info: Dictionary in Defs.WORKSHOP_UPGRADES.values():
			if info.path != path:
				continue
			var item := VBoxContainer.new()
			item.add_theme_constant_override("separation", 0)
			column.add_child(item)
			var effect := "%s +%d%%" % [info.text, roundi(float(info.bonus) * 100)]
			_label(item, effect, 18, INK).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_label(item, Defs.cost_text(info.cost), 17, DIM)


func _refresh_workshop(offers: Dictionary) -> void:
	for key: String in _purchases:
		var buy: Button = _purchases[key]
		buy.visible = offers.has(key)
		if not buy.visible:
			continue
		var offer: Dictionary = offers[key]
		var price := Defs.cost_text(offer.cost)
		if offer.selected:
			price = "Куплено до конца партии"
		elif offer.blocked != "":
			price += "\n" + String(offer.blocked)
		buy.text = "%s\n%s" % [offer.text, price]
		buy.disabled = offer.blocked != ""
		buy.add_theme_color_override("font_disabled_color", GREEN if offer.selected else DIM)


func refresh(opts: Dictionary) -> bool:
	if site_for(opts) != _site:
		return false
	if _tabs.visible:
		var status := ""
		if _st.meal != "":
			status = "   ·   активен" if _st.is_night() else "   ·   оплачен"
		_meal_tab.text = "Полевой обед" + status
		var points := _st.specialty_points()
		var badge := "  ·  %d" % points if points > 0 and _st.phase == "day" else ""
		_specialty_tab.text = "Специализации" + badge
		if _roster.visible:
			_refresh_roster(opts)
		elif _specialties.visible:
			_refresh_specialties(points)
		elif _meals.visible:
			_refresh_meals()
	var paths: Dictionary = opts.get("castle_paths", {})
	if paths.is_empty() or paths.values()[0].s != _site:
		return false
	_keys.assign(paths.keys())
	var chosen := paths.values().any(func(offer: Dictionary) -> bool: return offer.selected)
	_workshop.visible = not _tabs.visible
	_decoy.visible = _workshop.visible and opts.has("decoy")
	if _decoy.visible:
		_decoy.text = opts.decoy.text
		_decoy.disabled = not opts.decoy.ok
	_previews.visible = _workshop.visible and not chosen
	_path_hint.visible = _previews.visible
	if _previews.visible and _previews.get_child_count() == 0:
		_build_workshop_previews()
	var blocked := ""
	for i in _paths.size():
		var offer: Dictionary = paths[_keys[i]]
		var button := _paths[i]
		button.custom_minimum_size.y = 112 if _previews.visible else 148
		var price := Defs.cost_text(offer.cost)
		if offer.selected:
			price = "Выбрано до конца партии"
		elif chosen:
			price = offer.blocked
		else:
			blocked = offer.blocked
		button.text = "%s\n%s" % [offer.text, price]
		button.disabled = offer.blocked != ""
		button.add_theme_color_override("font_disabled_color", GREEN if offer.selected else Color("af9f8c"))
	_notice.text = "У всех казарм один общий путь, у мастерской свой. Оба решения действуют до конца партии."
	if _workshop.visible:
		_refresh_workshop(opts.get("workshop", {}))
		_notice.text = "Каждое улучшение можно купить один раз для всего замка."
		if not chosen:
			_notice.text = "Общие улучшения можно купить без выбора пути."
		if blocked != "":
			_notice.text = "Для выбора пути " + blocked.to_lower() + ". Общие улучшения покупаются отдельно."
	elif blocked != "":
		_notice.text = blocked
	_notice.add_theme_color_override("font_color", WARN if blocked != "" else DIM)
	# Пока игрок читал подтверждение, напарник мог выбрать другой путь или потратить запас.
	if not _specialty_cmd.is_empty():
		# Даже если выборов осталось несколько, это уже другое решение гарнизона.
		var current: Dictionary = _specialty_cards[_pending].offer
		if not current.ok or current.cmd != _specialty_cmd or _st.day != _pending_day:
			cancel_confirmation()
	elif _pending != "":
		if paths[_pending].blocked != "":
			cancel_confirmation()
		else:
			# Пока читают подтверждение, боец может стать ветераном или погибнуть.
			_path_detail(paths[_pending])
	var focus := get_viewport().gui_get_focus_owner()
	if focus == null or (focus is Button and focus.disabled):
		if _dialog.visible:
			_back.grab_focus()
		else:
			_close.grab_focus()
	return true


func _current() -> Dictionary:
	var h: GameState.Hero = _st.heroes.get(_my_id)
	if visible and h != null and _st.over == "":
		var opts := _st.options_for(h)
		if refresh(opts):
			return opts
	closed.emit()
	return {}


func _change(kind: String, delta: int) -> void:
	if _current().is_empty():
		return
	var row: Dictionary = _rows[kind]
	var button: Button = row.plus if delta > 0 else row.minus
	if button.is_visible_in_tree() and not button.disabled:
		requested.emit(["army_quota", _site.id, kind, delta])


func _buy_upgrade() -> void:
	# Пока кнопка была нажата, напарник мог уже купить эту ступень у лучников.
	var shown := _upgrade.text
	if not _current().is_empty() and _upgrade.visible and not _upgrade.disabled and shown == _upgrade.text:
		requested.emit(["use"])


func _buy_meal(kind: String) -> void:
	# _current обновляет предложение на случай заката или покупки напарника.
	if not _meals.visible or _current().is_empty():
		return
	var dish: Dictionary = _dishes[kind]
	if not dish.buy.disabled:
		requested.emit(dish.cmd)


func _buy_decoy() -> void:
	var offer: Dictionary = _current().get("decoy", {})
	if _decoy.is_visible_in_tree() and offer.get("ok", false):
		requested.emit(offer.cmd)


func _buy_workshop(key: String) -> void:
	if not _workshop.is_visible_in_tree() or _current().is_empty():
		return
	var buy: Button = _purchases[key]
	if buy.visible and not buy.disabled:
		requested.emit(["workshop", key])


func _ask(key: String) -> void:
	if not _development.is_visible_in_tree():
		return
	var opts := _current()
	if opts.is_empty():
		return
	var offer: Dictionary = opts.castle_paths[key]
	if offer.blocked != "":
		return
	_pending = key
	_path_detail(offer)
	_show_confirmation()


func _path_detail(offer: Dictionary) -> void:
	_detail.text = "%s\n\nС общего склада  ·  %s" % [offer.text, Defs.cost_text(offer.cost)]


func _ask_specialty(kind: String) -> void:
	if not _specialties.is_visible_in_tree() or _current().is_empty():
		return
	var card: Dictionary = _specialty_cards[kind]
	var offer: Dictionary = card.offer
	if not offer.ok:
		return
	_pending = kind
	_specialty_cmd = offer.cmd
	_pending_day = _st.day
	_detail.text = "%s   ·   %s\n\nБесплатно   ·   +%d общих места\n%s за бойца" % [
		offer.title, offer.text, Defs.SPECIALTY_PLACES, card.price.text]
	_show_confirmation()


func _show_confirmation() -> void:
	_main.hide()
	_dialog.show()
	_back.grab_focus()


func cancel_confirmation() -> bool:
	if _pending == "":
		return false
	var button: Button
	if _specialty_cmd.is_empty():
		button = _paths[_keys.find(_pending)]
	else:
		button = _specialty_cards[_pending].choose
	_specialty_cmd = []
	_pending = ""
	_dialog.hide()
	_main.show()
	if button.disabled:
		_close.grab_focus()
	else:
		button.grab_focus()
	return true


func _confirm_choice() -> void:
	if _current().is_empty() or _pending == "":
		return
	var cmd := ["castle_path", _pending] if _specialty_cmd.is_empty() else _specialty_cmd
	cancel_confirmation()
	requested.emit(cmd)
