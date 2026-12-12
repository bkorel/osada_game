extends PanelContainer
## Личное снаряжение кузницы. Выбор подтверждает хост, пока окно открыто, склад может измениться.

signal chosen(key: String)

var _buttons: Array[Button] = []
var _keys: Array[String] = []
var _notice := Label.new()
var _help := Label.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("201b17fa")
	frame.border_color = Color("ad8953")
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(10)
	frame.set_content_margin_all(22)
	add_theme_stylebox_override("panel", frame)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	add_child(box)
	var title := Label.new()
	title.text = "Кузница  ·  Личное снаряжение"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 25)
	title.add_theme_color_override("font_color", Color("ffda83"))
	box.add_child(title)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.add_theme_font_size_override("font_size", 18)
	box.add_child(_notice)
	for i in 2:
		var button := Button.new()
		button.custom_minimum_size = Vector2(510, 100)
		button.add_theme_font_size_override("font_size", 19)
		button.add_theme_color_override("font_color", Color("f5ebd1"))
		var focus := StyleBoxFlat.new()
		focus.bg_color = Color("eab04d18")
		focus.border_color = Color("edbd68")
		focus.set_border_width_all(2)
		focus.set_corner_radius_all(5)
		button.add_theme_stylebox_override("focus", focus)
		button.pressed.connect(func() -> void: chosen.emit(_keys[i]))
		box.add_child(button)
		_buttons.append(button)
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_help.add_theme_color_override("font_color", Color("d7c6a9"))
	box.add_child(_help)


func refresh(offers: Dictionary) -> void:
	_keys.assign(offers.keys())
	var equipped := offers.values().any(func(offer: Dictionary) -> bool: return offer.selected)
	var notice := "Каждая смена оплачивается с общего склада" if equipped else "Одно усиление на выбор  ·  Оплата с общего склада"
	var first: Button
	for i in _buttons.size():
		var button := _buttons[i]
		var offer: Dictionary = offers[_keys[i]]
		button.disabled = not offer.ok
		var price := ("Сменить  ·  " if equipped else "Купить  ·  ") + Defs.cost_text(offer.cost)
		if offer.selected:
			price = "Действует"
		elif not offer.ok:
			notice = "Общий склад  ·  " + offer.reason
		button.text = "%s\n%s\n%s" % [offer.title, offer.text, price]
		button.add_theme_color_override("font_disabled_color", Color("ffda83") if offer.selected else Color("baad9b"))
		if offer.ok and (first == null or button.has_focus()):
			first = button
	_notice.text = notice
	if first == null:
		_help.text = "Esc  Закрыть"
		return
	_help.text = "Enter  Сменить      Esc  Закрыть" if equipped else "↑ ↓  Выбор      Enter  Купить      Esc  Закрыть"
	if not first.has_focus():
		first.grab_focus()
