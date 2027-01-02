extends ColorRect
## Кузница и Камень души. Цены, доступность и выбранные усиления приходят от хоста.

signal requested(cmd: Array)
signal closed

const GOLD := Color("ffda83")
const INK := Color("f5ebd1")
const DIM := Color("d7c6a9")
const MINT := Color("94e6be")
const SKY := Color("93deff")
const WARN := Color("ffb28e")
const TABS := ["hero_gear", "enchants", "forge_arms"]
const ACCENTS := {"fire": Color("ffab6c"), "ice": SKY, "heal": MINT, "meteor": Color("ffad89"), "soul": SKY}

class Card:
	extends Button

	var key: String
	var offer: Dictionary
	var held: Dictionary
	var title: Label
	var price: Label
	var detail: Label
	var action: Label


var _st: GameState
var _my_id: int
var _section := ""
var _tabs := HBoxContainer.new()
var _title: Label
var _stock: Label
var _hint: Label
var _grid := GridContainer.new()
var _cards: Array[Card] = []
var _help: Label
var _close: Button
var _normal := _style("35291f", "876942")
var _hover := _style("51402b", "edbd68")
var _pressed := _style("634621", "ffda83")
var _disabled := _style("251f19", "514534")
var _selected := _style("1d3831", "70b99c")
var _focus := _style("ffffff08", "ffcf74")


var touch := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	color = Color("100c0999")
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	var frame := _style("201b17fc", "ad8953")
	frame.set_content_margin_all(24)
	frame.shadow_color = Color("00000080")
	frame.shadow_size = 14
	panel.add_theme_stylebox_override("panel", frame)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 1130 if touch else 828
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	_title = _label(header, 28, GOLD)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stock = _label(header, 17, SKY)
	box.add_child(_tabs)
	_tabs.add_theme_constant_override("separation", 10)
	var group := ButtonGroup.new()
	for i in TABS.size():
		var tab := _button(_tabs, ["Снаряжение", "Зачарования", "Войско"][i], 44)
		tab.name = ["GearTab", "EnchantsTab", "ArmsTab"][i]
		tab.toggle_mode = true
		tab.button_group = group
		tab.pressed.connect(_switch.bind(TABS[i]))
	_hint = _label(box, 17, DIM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	box.add_child(_grid)
	for i in 4:
		_cards.append(_make_card())
	var footer := HBoxContainer.new()
	box.add_child(footer)
	_help = _label(footer, 16, DIM)
	_help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_close = _button(footer, "Закрыть" if touch else "Закрыть   ·   Esc", 40)
	_close.size_flags_horizontal = Control.SIZE_SHRINK_END
	_close.custom_minimum_size.x = 200
	_close.pressed.connect(closed.emit)


func _make_card() -> Card:
	var card := Card.new()
	_button(_grid, "", 148, card)
	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 20
	content.offset_right = -20
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 5)
	card.add_child(content)
	card.title = _label(content, 21, GOLD)
	card.detail = _label(content, 17, INK)
	card.detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.price = _label(content, 16, DIM)
	card.action = _label(content, 16, GOLD)
	card.action.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.button_down.connect(func() -> void: card.held = card.offer)
	card.pressed.connect(_choose.bind(card))
	return card


func _style(bg: String, edge: String) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(bg)
	box.border_color = Color(edge)
	box.set_border_width_all(2)
	box.set_corner_radius_all(8)
	return box


func _label(parent: Control, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", maxi(21, font_size) if touch else font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _button(parent: Control, text: String, height: int, button: Button = Button.new()) -> Button:
	button.text = text
	button.custom_minimum_size.y = (180 if height > 100 else 104) if touch else height
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 24 if touch else 18)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_pressed_color", GOLD)
	button.add_theme_stylebox_override("normal", _normal)
	button.add_theme_stylebox_override("hover", _hover)
	button.add_theme_stylebox_override("pressed", _pressed)
	button.add_theme_stylebox_override("hover_pressed", _pressed)
	button.add_theme_stylebox_override("focus", _focus)
	parent.add_child(button)
	return button


func open(st: GameState, my_id: int, opts: Dictionary, spells: bool) -> void:
	_st = st
	_my_id = my_id
	_tabs.visible = not spells
	_title.text = "Камень души" if spells else "Кузница"
	_help.text = "↑ ↓  Выбор      Enter  Подтвердить"
	if not spells:
		_help.text = "← →  Вкладки      " + _help.text
	if touch:
		_help.text = "Коснитесь карточки для выбора"
	_switch("spells" if spells else "hero_gear", opts)


func _switch(section: String, opts: Dictionary = {}) -> void:
	_section = section
	# Два широких предложения или четыре в два ряда. Вкладки остаются на месте.
	_grid.columns = 2 if section == "forge_arms" else 1
	if _tabs.visible:
		var tab: Button = _tabs.get_child(TABS.find(section))
		tab.button_pressed = true
	if opts.is_empty():
		opts = _st.options_for(_st.heroes[_my_id])
	if not refresh(opts):
		closed.emit()
		return
	_focus_card(-1, 1)


func _focus_card(start: int, step: int) -> void:
	for offset in range(1, _cards.size() + 1):
		var card := _cards[posmod(start + offset * step, _cards.size())]
		if card.visible and not card.disabled:
			card.grab_focus()
			return
	_close.grab_focus()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed:
		return
	if _tabs.visible and event.physical_keycode in [KEY_LEFT, KEY_RIGHT]:
		var step := 1 if event.physical_keycode == KEY_RIGHT else -1
		_switch(TABS[posmod(TABS.find(_section) + step, TABS.size())])
		get_viewport().set_input_as_handled()
	elif event.physical_keycode in [KEY_UP, KEY_DOWN]:
		# В сетке оружия проходим обе колонки, стрелки вбок оставляем вкладкам.
		var step := 1 if event.physical_keycode == KEY_DOWN else -1
		var focus := get_viewport().gui_get_focus_owner()
		var start := _cards.find(focus) if focus is Card else (-1 if step > 0 else 0)
		_focus_card(start, step)
		get_viewport().set_input_as_handled()


func refresh(opts: Dictionary) -> bool:
	if not opts.has(_section):
		return false
	var h: GameState.Hero = _st.heroes[_my_id]
	var offers: Dictionary = opts[_section]
	if _section in ["spells", "enchants"]:
		_stock.text = "Общий склад   ·   Кристаллы  %d" % int(_st.stock.get("crystal", 0))
	else:
		_stock.text = "Общий склад   ·   Дерево  %d     Камень  %d     Железо  %d" % [
			_st.stock.wood, _st.stock.stone, _st.stock.iron]
	var keys := offers.keys()
	match _section:
		"hero_gear":
			_hint.text = "Личный выбор   ·   Каждая смена оплачивается со склада"
		"enchants":
			_hint.text = "Одно зачарование до рассвета   ·   Обычные удары мечом и выстрелы из арбалета"
		"forge_arms":
			_hint.text = "Улучшения для всего войска   ·   Каждую ветку можно развивать отдельно"
			keys.append("knives")
		"spells":
			_hint.text = "Днём купите один заряд на ночь   ·   Ночью нажмите 4 и щёлкните по видимой земле"
			if touch:
				_hint.text = "Днём купите заряд на ночь. Ночью выберите заклинание и коснитесь видимой земли."
			keys.push_front("soul")
	for i in _cards.size():
		var card := _cards[i]
		card.visible = i < keys.size()
		if not card.visible:
			continue
		var key: String = keys[i]
		var offer := _offer(opts, key)
		var status := "Купить"
		if _section == "hero_gear" and h.gear != "":
			status = "Сменить"
		elif key == "soul":
			status = "Исцелить"
		elif _section == "forge_arms":
			status = "Улучшить"
		if offer.selected:
			status = "Действует"
			if _section == "spells" and key != "soul":
				status = "Заряд израсходован" if h.spell_spent else "1 заряд до рассвета"
			elif key == "soul":
				status = "Камень цел"
			elif _section == "forge_arms" and key != "knives":
				status = "Максимальный уровень"
		elif not offer.ok:
			status = offer.reason
		_show_card(card, key, offer, status)
	return true


func _offer(opts: Dictionary, key: String) -> Dictionary:
	if key == "soul":
		var soul := _st.sanctuary
		var hp := "Камень души   ·   %d / %d" % [ceili(soul.hp), int(soul.max_hp)]
		var use: Dictionary = opts.get("use", {})
		var heal: bool = use.get("what") == "heal"
		return _purchase(hp, "Восстанавливает до %d здоровья камня." % int(Defs.SOUL_HEAL),
			use.cost if heal else {}, ["use"], not heal)
	if key == "knives":
		var knives := _st.forge_knives_offer(_st.heroes[_my_id])
		return _purchase("Ножи работягам", "Работяги дают отпор, когда на них нападают.",
			knives.get("cost", {}), ["forge_knives"], knives.is_empty())
	var offer: Dictionary = opts[_section][key]
	if _section != "forge_arms":
		return offer
	var level: int = offer.level
	var damage := "Урон  +%d%%" % roundi((Defs.FORGE_ARMS_MUL[level] - 1.0) * 100)
	if not offer.max:
		damage += "   →   +%d%%" % roundi((Defs.FORGE_ARMS_MUL[level + 1] - 1.0) * 100)
	return _purchase("%s   ·   Ур. %d" % [Defs.FORGE_ARMS_NAME[key], level], damage,
		offer.cost, ["forge_arms", key], offer.max)


func _purchase(title: String, text: String, cost: Dictionary, cmd: Array, selected: bool) -> Dictionary:
	var ok := not selected and Defs.can_pay(_st.stock, cost)
	return {"title": title, "text": text, "cost": cost, "cmd": cmd, "selected": selected,
		"ok": ok, "reason": "" if ok or selected else "Не хватает " + _st.shortage_text(cost)}


func _show_card(card: Card, key: String, offer: Dictionary, status: String) -> void:
	if card.key == key and card.offer == offer and card.action.text == status:
		return
	card.key = key
	card.offer = offer
	card.title.text = offer.title
	card.title.add_theme_color_override("font_color", ACCENTS.get(key, GOLD))
	card.price.visible = not offer.selected and not offer.cost.is_empty()
	card.price.text = "Цена   ·   " + Defs.cost_text(offer.cost)
	card.detail.text = offer.text
	card.action.text = status
	card.action.add_theme_color_override("font_color", MINT if offer.selected else (GOLD if offer.ok else WARN))
	card.disabled = offer.selected or not offer.ok
	card.add_theme_stylebox_override("disabled", _selected if offer.selected else _disabled)


func _choose(card: Card) -> void:
	if not card.is_visible_in_tree() or card.disabled or _st.over != "":
		return
	var h: GameState.Hero = _st.heroes.get(_my_id)
	if h == null:
		return
	# Пока держали кнопку, мог наступить рассвет или напарник купил ступень оружия.
	var opts := _st.options_for(h)
	var key := card.key
	if not opts.has(_section) or (key not in ["soul", "knives"] and not opts[_section].has(key)):
		return
	var offer := _offer(opts, key)
	var shown := card.offer if card.held.is_empty() else card.held
	card.held = {}
	if offer.ok and not offer.selected and offer.cmd == shown.cmd and offer.cost == shown.cost:
		requested.emit(offer.cmd)
