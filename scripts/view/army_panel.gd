extends ColorRect
## Гарнизон, полевой обед и развитие замка. Состояние меняется только по ответу хоста.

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
var _meals := VBoxContainer.new()
var _dishes := {}
var _stock: Label
var _development := VBoxContainer.new()
var _roster := VBoxContainer.new()
var _summary: Label
var _rows := {}
var _upgrade: Button
var _title: Label
var _paths: Array[Button] = []
var _keys: Array[String] = []
var _notice: Label
var _close: Button
var _dialog := PanelContainer.new()
var _pending := ""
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
	_build_roster()
	_build_meals()
	_title = _label(_development, "", 25, GOLD)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 14)
	_development.add_child(choices)
	for i in 2:
		var button := _button(choices, "", 500, 128)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.pressed.connect(func() -> void: _ask(_keys[i]))
		_paths.append(button)
	_notice = _label(_development, "", 19, DIM)
	_close = _button(main, "Закрыть   ·   Esc", 230, 42)
	_close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_close.pressed.connect(closed.emit)

	var dialog := _box(center, _dialog)
	_label(dialog, "Подтвердить выбор для всего замка?", 26, GOLD)
	_detail = _label(dialog, "", 21, INK)
	_detail.custom_minimum_size.x = 740
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(dialog, "До конца партии сменить этот путь нельзя.", 20, WARN)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 16)
	dialog.add_child(actions)
	_back = _button(actions, "Назад   ·   Esc", 220, 48)
	_back.pressed.connect(cancel_confirmation)
	_confirm = _button(actions, "Подтвердить", 270, 48)
	_confirm.pressed.connect(_buy_path)
	_dialog.hide()


func _box(parent: Control, panel: PanelContainer) -> VBoxContainer:
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("201b17fc")
	frame.border_color = Color("ad8953")
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(10)
	frame.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", frame)
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 11)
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
	button.text = text
	button.custom_minimum_size = Vector2(width, height)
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
	var tab := _button(_tabs, text, 320, 44)
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.toggle_mode = true
	tab.button_group = group
	tab.add_theme_color_override("font_pressed_color", GOLD)
	tab.pressed.connect(_show_page.bind(page))
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_theme_constant_override("separation", 11)
	main.add_child(page)
	return tab


func _build_roster() -> void:
	_roster.add_theme_constant_override("separation", 8)
	_summary = _label(_roster, "", 26, GOLD)
	_label(_roster, "Места общие для всех открытых ролей. При снижении квоты живые бойцы сохраняют роль до гибели.", 19, DIM)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 5)
	_roster.add_child(grid)
	var widths := [130, 86, 154, 126, 158, 434]
	for title: String in ["Боец", "В строю", "Квота", "В очереди", "Цена за бойца", "Условия пополнения"]:
		var label := _label(grid, title, 18, GOLD)
		label.custom_minimum_size.x = widths[label.get_index()]
		if label.get_index() in [0, 4, 5]:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	for kind: String in Defs.ARMY_ROLES:
		var name_label := _label(grid, Defs.SOLDIERS[kind].name, 20, INK)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var alive := _label(grid, "", 21, INK)
		var controls := HBoxContainer.new()
		controls.alignment = BoxContainer.ALIGNMENT_CENTER
		controls.custom_minimum_size.y = 40
		grid.add_child(controls)
		var minus := _button(controls, "−", 48, 40)
		var quota := _label(controls, "", 21, GOLD)
		quota.custom_minimum_size.x = 48
		var plus := _button(controls, "+", 48, 40)
		minus.visible = kind != "commander"
		plus.visible = kind != "commander"
		minus.pressed.connect(_change.bind(kind, -1))
		plus.pressed.connect(_change.bind(kind, 1))
		var queued := _label(grid, "", 20, INK)
		var price := _label(grid, "", 18, DIM)
		price.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var reason := _label(grid, "", 18, DIM)
		reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_rows[kind] = {"alive": alive, "quota": quota, "minus": minus, "plus": plus,
			"queued": queued, "price": price, "reason": reason}
	_upgrade = _button(_roster, "", 0, 44)
	_upgrade.pressed.connect(_buy_upgrade)


func _build_meals() -> void:
	_label(_meals, "Один обед на всё войско   ·   С заката до рассвета", 25, GOLD)
	_label(_meals, "Бонус получат все бойцы, включая пополнение, расчёты и грифонов. На героев и работяг он не действует.", 18, DIM)
	_stock = _label(_meals, "", 20, INK)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 14)
	_meals.add_child(choices)
	for kind: String in ["hearty", "soup"]:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var card := _box(choices, panel)
		var title := _label(card, "", 23, GOLD)
		var effect := _label(card, "", 20, INK)
		effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		effect.custom_minimum_size = Vector2(460, 82)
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


func open(st: GameState, my_id: int, opts: Dictionary) -> void:
	_st = st
	_my_id = my_id
	_site = site_for(opts)
	_pending = ""
	_main.show()
	_dialog.hide()
	_tabs.visible = opts.has("army")
	# При смене вкладки кнопки остаются на месте. Мастерская сохраняет свой размер.
	_main.custom_minimum_size = Vector2(1200, 650) if _tabs.visible else Vector2.ZERO
	if _tabs.visible:
		_roster_tab.button_pressed = true
	_show_page(_roster if _tabs.visible else _development)
	_title.text = "Развитие всех казарм" if _tabs.visible else "Развитие мастерской"
	refresh(opts)
	_close.grab_focus()
	if _roster.visible:
		for row: Dictionary in _rows.values():
			if not row.minus.disabled:
				row.minus.grab_focus()
				return
		_roster_tab.grab_focus()
	elif not _paths[0].disabled:
		_paths[0].grab_focus()


func _refresh_roster(opts: Dictionary) -> void:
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
		var reason := String(entry.requirement)
		if reason == "" and entry.short != "":
			reason = "Не хватает " + String(entry.short)
		var tint := WARN
		if reason == "":
			tint = DIM
			reason = "Автоматически по числу отрядов" if entry.kind == "commander" else "—"
			if entry.alive > entry.quota:
				reason = "Пополнение приостановлено"
		row.reason.text = reason
		row.reason.add_theme_color_override("font_color", tint)
	_summary.text = "Войско   ·   В строю %d из %d   ·   Свободно для заказа %d" % [total, _st.army_capacity(), _st.army_available()]
	var use: Dictionary = opts.get("use", {})
	_upgrade.visible = use.get("what") == "barracks" and use.get("s") == _site
	if _upgrade.visible:
		_upgrade.disabled = not Defs.can_pay(_st.stock, use.cost)
		_upgrade.text = use.text
		if _upgrade.disabled:
			_upgrade.text += "   ·   Не хватает " + _st.shortage_text(use.cost)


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


func refresh(opts: Dictionary) -> bool:
	if site_for(opts) != _site:
		return false
	if _tabs.visible:
		var status := ""
		if _st.meal != "":
			status = "   ·   активен" if _st.is_night() else "   ·   оплачен"
		_meal_tab.text = "Полевой обед" + status
		if _roster.visible:
			_refresh_roster(opts)
		elif _meals.visible:
			_refresh_meals()
	var paths: Dictionary = opts.get("castle_paths", {})
	if paths.is_empty() or paths.values()[0].s != _site:
		return false
	_keys.assign(paths.keys())
	var chosen := paths.values().any(func(offer: Dictionary) -> bool: return offer.selected)
	var blocked := ""
	for i in _paths.size():
		var offer: Dictionary = paths[_keys[i]]
		var button := _paths[i]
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
	if blocked != "":
		_notice.text = blocked
	_notice.add_theme_color_override("font_color", WARN if blocked != "" else DIM)
	# Пока игрок читал подтверждение, напарник мог выбрать другой путь или потратить запас.
	if _pending != "" and paths[_pending].blocked != "":
		cancel_confirmation()
	var focus := get_viewport().gui_get_focus_owner()
	if focus == null or (focus is Button and focus.disabled):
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
	if not button.disabled:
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


func _ask(key: String) -> void:
	var opts := _current()
	if opts.is_empty():
		return
	var offer: Dictionary = opts.castle_paths[key]
	if offer.blocked != "":
		return
	_pending = key
	_detail.text = "%s\n\nС общего склада  ·  %s" % [offer.text, Defs.cost_text(offer.cost)]
	_main.hide()
	_dialog.show()
	_back.grab_focus()


func cancel_confirmation() -> bool:
	if _pending == "":
		return false
	var button := _paths[_keys.find(_pending)]
	_pending = ""
	_dialog.hide()
	_main.show()
	if button.disabled:
		_close.grab_focus()
	else:
		button.grab_focus()
	return true


func _buy_path() -> void:
	if _current().is_empty() or _pending == "":
		return
	var key := _pending
	cancel_confirmation()
	requested.emit(["castle_path", key])
