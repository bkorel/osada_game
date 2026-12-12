extends HBoxContainer
## Номер приёма в интерфейсе и в команде начинается с единицы. Ноль — цель не выбираем.

var selected := 0
var _buttons: Array[Button] = []
var _titles: Array[Label] = []
var _states: Array[Label] = []


func _ready() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_theme_constant_override("separation", 8)
	var normal := _style("241e18ef", "ad8953")
	var hover := _style("453320f5", "f7cc80")
	var active := _style("62421bf5", "ffda83")
	var dim := _style("171513e8", "6d6151")
	for slot in range(1, 4):
		var button := Button.new()
		button.custom_minimum_size = Vector2(242, 64)
		button.focus_mode = Control.FOCUS_NONE
		button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		button.toggle_mode = true
		button.add_theme_stylebox_override("normal", normal)
		button.add_theme_stylebox_override("hover", hover)
		button.add_theme_stylebox_override("pressed", active)
		button.add_theme_stylebox_override("hover_pressed", active)
		button.add_theme_stylebox_override("disabled", dim)
		button.pressed.connect(func() -> void: selected = slot)
		add_child(button)
		_buttons.append(button)
		var key := _label(button, Vector2(13, 13), 26, Color("ffda83"))
		key.text = str(slot)
		_titles.append(_label(button, Vector2(43, 5), 18, Color("f5ebd1")))
		_states.append(_label(button, Vector2(43, 32), 16, Color("d7c6a9")))


func _style(bg: String, edge: String) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(bg)
	box.border_color = Color(edge)
	box.set_border_width_all(2)
	box.set_corner_radius_all(7)
	return box


func _label(button: Button, at: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.position = at
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	button.add_child(label)
	return label


func refresh(h: GameState.Hero, blocked: bool) -> void:
	visible = not blocked and h != null and h.alive and h.mount < 0
	if not visible:
		selected = 0
		return
	if selected != 0 and not HeroTechniques.ready(h, selected):
		selected = 0
	for i in _buttons.size():
		var slot := i + 1
		var button := _buttons[i]
		button.disabled = not HeroTechniques.ready(h, slot)
		button.set_pressed_no_signal(selected == slot)
		_titles[i].text = HeroTechniques.title(h.look, slot)
		var status := "Готов"
		if h.ability_levels[i] == 0:
			status = "Закрыт · за очки"
		elif h.ability_cd[i] > 0.0:
			status = "Ещё %d с" % ceili(h.ability_cd[i])
		elif button.disabled:
			status = "Герой занят"
		elif selected == slot:
			status = "Выберите цель"
		_states[i].text = status
