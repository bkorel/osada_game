extends VBoxContainer
## Номер приёма в интерфейсе и в команде начинается с единицы. Ноль — цель не выбираем.

signal upgrade_requested(cmd: Array)
signal dash_requested
signal spell_requested

const MASTERY_KEYS := ["health", "damage", "recovery"]
const MASTERY_EFFECTS := [
	"Увеличивает максимальное здоровье героя",
	"Увеличивает урон, который наносит герой",
	"Ускоряет восстановление всех трёх приёмов",
]

var selected := 0
var _knight := false
var auto_mask := 0
var _buttons: Array[Button] = []
var _titles: Array[Label] = []
var _states: Array[Label] = []
var _plus: Array[Button] = []
var _auto_buttons: Array[Button] = []
var _offers: Array[Dictionary] = []
var _rank_until: Array[int] = []
var _rank_frame := _style("684019", "ffda83")
var _spell := Button.new()
var _spell_name: Label
var _spell_state: Label
var _spell_key := ""
var _level := Label.new()
var _xp := ProgressBar.new()
var _points := Label.new()
var _mastery_points := Label.new()
var _mastery_row := HBoxContainer.new()
var _mastery_buttons: Array[Button] = []
var _mastery_offers: Dictionary[String, Dictionary] = {}


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_theme_constant_override("separation", 5)
	var normal := _style("241e18ef", "ad8953")
	var hover := _style("453320f5", "f7cc80")
	var active := _style("62421bf5", "ffda83")
	var dim := _style("171513e8", "6d6151")
	var gold := _style("e3b65e", "ffe29a")
	var auto_on := _style("20443df5", "74d7be")
	var auto_hover := _style("30574ff5", "c1ffed")
	_setup_progress(dim)
	_setup_mastery(hover, active, dim)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	add_child(row)
	for slot in range(1, 4):
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 3)
		row.add_child(pair)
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
		button.pressed.connect(_activate.bind(slot))
		button.draw.connect(_draw_rank.bind(slot - 1))
		pair.add_child(button)
		_buttons.append(button)
		var key := _label(button, Vector2(13, 8), 26, Color("ffda83"))
		key.text = str(slot)
		_titles.append(_label(button, Vector2(39, 5), 18, Color("f5ebd1")))
		_states.append(_label(button, Vector2(39, 32), 16, Color("ffeac2")))

		# Отдельные кнопки: потратить очко можно только начав и закончив щелчок на плюсе.
		var actions := VBoxContainer.new()
		actions.custom_minimum_size.x = 72
		actions.add_theme_constant_override("separation", 2)
		pair.add_child(actions)
		var plus := Button.new()
		# После открытия второй щелчок в той же точке должен снова попасть в «+».
		plus.custom_minimum_size.y = 34
		plus.focus_mode = Control.FOCUS_NONE
		plus.add_theme_font_size_override("font_size", 21)
		plus.add_theme_color_override("font_color", Color("332211"))
		plus.add_theme_color_override("font_hover_color", Color("fff0ba"))
		plus.add_theme_color_override("font_pressed_color", Color("fff0ba"))
		plus.add_theme_color_override("font_disabled_color", Color("bdae98"))
		plus.add_theme_stylebox_override("normal", gold)
		plus.add_theme_stylebox_override("hover", hover)
		plus.add_theme_stylebox_override("pressed", active)
		plus.add_theme_stylebox_override("disabled", dim)
		plus.pressed.connect(_upgrade.bind(slot - 1))
		actions.add_child(plus)
		_plus.append(plus)

		var toggle := Button.new()
		toggle.custom_minimum_size.y = 28
		toggle.focus_mode = Control.FOCUS_NONE
		toggle.toggle_mode = true
		toggle.add_theme_font_size_override("font_size", 13)
		toggle.add_theme_color_override("font_color", Color("d7c6a9"))
		toggle.add_theme_color_override("font_disabled_color", Color("948978"))
		toggle.add_theme_color_override("font_pressed_color", Color("c1ffed"))
		toggle.add_theme_color_override("font_hover_pressed_color", Color("c1ffed"))
		toggle.add_theme_stylebox_override("normal", normal)
		toggle.add_theme_stylebox_override("disabled", dim)
		toggle.add_theme_stylebox_override("hover", hover)
		toggle.add_theme_stylebox_override("pressed", auto_on)
		toggle.add_theme_stylebox_override("hover_pressed", auto_hover)
		toggle.toggled.connect(_toggle_auto.bind(slot - 1))
		toggle.disabled = true
		actions.add_child(toggle)
		_auto_buttons.append(toggle)
		_offers.append({})
		_rank_until.append(0)


func _activate(slot: int) -> void:
	if _knight and slot == 2:
		selected = 0
		dash_requested.emit()
	else:
		selected = slot


func _toggle_auto(enabled: bool, i: int) -> void:
	if enabled:
		auto_mask |= 1 << i
	else:
		auto_mask &= ~(1 << i)
	_refresh_auto(i)


func _refresh_auto(i: int) -> void:
	var toggle := _auto_buttons[i]
	toggle.disabled = _offers[i].level == 0
	if toggle.disabled:
		auto_mask &= ~(1 << i)
	var enabled := (auto_mask & (1 << i)) != 0
	toggle.set_pressed_no_signal(enabled)
	toggle.text = "Авто вкл" if enabled else "Авто выкл"


func _draw_rank(i: int) -> void:
	var level: int = _offers[i].get("level", 0)
	if level == 0:
		return
	var button := _buttons[i]
	for step in range(1, Defs.ABILITY_POWER.size()):
		var color := Color("ffda83") if step <= level else Color("79684f")
		button.draw_rect(Rect2(9 + (step - 1) * 8, 48, 6, 4), color)
	if _rank_until[i] > 0:
		button.draw_style_box(_rank_frame, Rect2(34, 30, 50, 27))


func _refresh_rank(i: int, level: int, now: int) -> void:
	# На первом показе задаём исходный ранг. Само нажатие «+» ещё не подтверждает покупку.
	var previous: int = _offers[i].get("level", -1)
	if previous != level:
		_rank_until[i] = now + 1500 if previous >= 0 and level > previous else 0
		_buttons[i].queue_redraw()
	elif _rank_until[i] > 0 and now >= _rank_until[i]:
		_rank_until[i] = 0
		_buttons[i].queue_redraw()


func _setup_progress(dim: StyleBoxFlat) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.add_theme_constant_override("separation", 10)
	add_child(row)
	var strip := PanelContainer.new()
	strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var frame := _style("1c1916ef", "806644")
	frame.set_border_width_all(1)
	frame.content_margin_left = 16
	frame.content_margin_right = 16
	frame.content_margin_top = 4
	frame.content_margin_bottom = 4
	strip.add_theme_stylebox_override("panel", frame)
	row.add_child(strip)
	var progress := HBoxContainer.new()
	progress.add_theme_constant_override("separation", 14)
	strip.add_child(progress)
	progress.add_child(_level)
	_xp.custom_minimum_size = Vector2(150, 9)
	_xp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_xp.show_percentage = false
	_xp.add_theme_stylebox_override("background", dim)
	_xp.add_theme_stylebox_override("fill", _style("74d7be", "74d7be"))
	progress.add_child(_xp)
	progress.add_child(_points)
	progress.add_child(_mastery_points)
	_mastery_points.hide()
	for label: Label in [_level, _points, _mastery_points]:
		label.add_theme_font_size_override("font_size", 18)
	_setup_spell(row)


func _setup_spell(row: HBoxContainer) -> void:
	_spell.name = "SpellButton"
	_spell.custom_minimum_size = Vector2(226, 58)
	_spell.focus_mode = Control.FOCUS_NONE
	_spell.toggle_mode = true
	_spell.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_spell.add_theme_stylebox_override("hover", _style("433764", "f1dfff"))
	var active := _style("543980", "ffe29a")
	_spell.add_theme_stylebox_override("pressed", active)
	_spell.add_theme_stylebox_override("hover_pressed", active)
	_spell.add_theme_stylebox_override("disabled", _style("201e2aef", "675d77"))
	_spell.pressed.connect(spell_requested.emit)
	_spell.draw.connect(_draw_spell)
	row.add_child(_spell)
	_label(_spell, Vector2(12, 10), 26, Color("ffda83")).text = "4"
	_spell_name = _label(_spell, Vector2(71, 5), 17, Color("faedff"))
	_spell_state = _label(_spell, Vector2(71, 30), 15, Color("e1d3f0"))
	_spell.hide()


func _draw_spell() -> void:
	var center := Vector2(49, 29)
	var heal := _spell_key == "heal"
	var tint := Color("80f4cb") if heal else Color("ffb26d")
	if _spell.disabled:
		tint = tint.darkened(0.28)
	_spell.draw_circle(center, 16, Color(tint, 0.13))
	_spell.draw_arc(center, 16, 0, TAU, 40, tint, 1.4, true)
	if heal:
		_spell.draw_rect(Rect2(center - Vector2(3, 10), Vector2(6, 20)), tint)
		_spell.draw_rect(Rect2(center - Vector2(10, 3), Vector2(20, 6)), tint)
	else:
		var head := center + Vector2(-4, 4)
		_spell.draw_circle(head, 6, tint, true, -1, true)
		_spell.draw_circle(head, 3, Color("fff0b3"))
		for i in range(-1, 2):
			var start := head + Vector2(3 + 3 * i, -3 + 3 * i)
			_spell.draw_line(start, start + Vector2(1, -1) * (10 - 4 * absi(i)), tint, 2.4, true)


func _refresh_spell(st: GameState, h: GameState.Hero) -> void:
	_spell.visible = h.spell != ""
	if not _spell.visible:
		return
	if h.spell != _spell_key:
		_spell_key = h.spell
		var heal := h.spell == "heal"
		_spell_name.text = "Исцеление" if heal else "Метеорит"
		_spell.add_theme_stylebox_override("normal", _style("183b37", "80e8bf") if heal else _style("492a26", "ffb26d"))
		_spell.queue_redraw()
	_spell.disabled = not st.can_cast_spell(h)
	_spell.set_pressed_no_signal(selected == 4)
	if h.spell_spent:
		_spell_state.text = "Израсходовано"
	elif selected == 4:
		_spell_state.text = "Укажите цель"
	else:
		_spell_state.text = "1 заряд" if st.is_night() else "1 заряд на ночь"


func _setup_mastery(hover: StyleBoxFlat, active: StyleBoxFlat, dim: StyleBoxFlat) -> void:
	_mastery_row.add_theme_constant_override("separation", 10)
	_mastery_row.hide()
	add_child(_mastery_row)
	var normal := _style("23332ef5", "74d7be")
	for i in MASTERY_KEYS.size():
		var button := Button.new()
		button.custom_minimum_size.y = 56
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 17)
		button.add_theme_color_override("font_color", Color("c1ffed"))
		button.add_theme_color_override("font_disabled_color", Color("d7c6a9"))
		button.add_theme_stylebox_override("normal", normal)
		button.add_theme_stylebox_override("hover", hover)
		button.add_theme_stylebox_override("pressed", active)
		button.add_theme_stylebox_override("disabled", dim)
		button.pressed.connect(upgrade_mastery.bind(i))
		_mastery_row.add_child(button)
		_mastery_buttons.append(button)


func upgrade_mastery(i: int) -> void:
	if _mastery_row.visible:
		_request_upgrade(_mastery_offers[MASTERY_KEYS[i]])


func _upgrade(i: int) -> void:
	_request_upgrade(_offers[i])


func _request_upgrade(offer: Dictionary) -> void:
	if is_visible_in_tree() and offer.get("ok", false):
		selected = 0
		upgrade_requested.emit(offer.cmd)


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


func _refresh_mastery(st: GameState, h: GameState.Hero, points: int) -> void:
	# После последней траты игрок по-прежнему видит действующие бонусы.
	_mastery_row.visible = st.day > Defs.NIGHTS or points > 0 or h.mastery.max() > 0
	_mastery_points.visible = _mastery_row.visible
	if not _mastery_row.visible:
		return
	if st.day > Defs.NIGHTS:
		# Рядом с заклинанием вторая строка помещается в высоту кнопки.
		var gap := "\n" if h.spell != "" else "  ·  "
		_mastery_points.text = "Мастерство %d%s+1 в день %d" % [points, gap, st.next_mastery_day()]
	else:
		_mastery_points.text = "Очки мастерства  %d" % points
	_mastery_points.modulate = Color("74d7be") if points > 0 else Color("c9beab")
	for i in MASTERY_KEYS.size():
		var offer := st.mastery_offer(h, MASTERY_KEYS[i])
		_mastery_offers[MASTERY_KEYS[i]] = offer
		var button := _mastery_buttons[i]
		button.disabled = not offer.ok
		var detail := "Вложено очков  %d" % offer.rank
		if offer.limit > 0 and offer.rank >= offer.limit:
			detail = "Ранг %d · Достигнут предел" % offer.rank
		elif offer.ok:
			var action := "Ранг %d · Shift+%d (+%d%%)" if st.day > Defs.NIGHTS else "Вложено %d   ·   Shift+%d  (+%d%%)"
			detail = action % [offer.rank, i + 1, offer.step]
		button.text = "%s  +%d%%\n%s" % [offer.title, offer.bonus, detail]


func refresh(st: GameState, h: GameState.Hero, blocked: bool) -> void:
	visible = not blocked and h != null and h.alive and h.mount < 0
	if not visible:
		selected = 0
		return
	_knight = h.look != "hero_red"
	var p := st.hero_progress(h)
	_refresh_mastery(st, h, p.mastery_points)
	var goal := "макс." if p.max else "/ %d" % p.next
	# При мастерстве и заряде сохраняем ширину ряда приёмов между здоровьем и оружием.
	var compact: bool = h.spell != "" and _mastery_row.visible
	_xp.custom_minimum_size.x = 72 if compact else 150
	var level_format := "Ур. %d  ·  XP %d %s" if compact else "Уровень %d    ·    XP %d %s"
	_level.text = level_format % [p.level, p.xp, goal]
	_xp.value = 100.0 if p.max else 100.0 * (p.xp - p.floor) / (p.next - p.floor)
	_points.text = "Очки приёмов  %d" % p.points
	if st.day > Defs.NIGHTS and p.max:
		# После последнего уровня длинный счётчик XP не указывает на следующий выбор.
		_level.text = "Уровень %d" % p.level
	_points.modulate = Color("ffda83") if p.points > 0 else Color("c9beab")
	# Четвёртая кнопка — отдельный заряд. Наведение снимает Game.
	_refresh_spell(st, h)
	if selected in [1, 2, 3] and not HeroTechniques.ready(h, selected):
		selected = 0
	var now := Time.get_ticks_msec()
	for i in _buttons.size():
		var slot := i + 1
		var offer := st.ability_offer(h, slot)
		_refresh_rank(i, offer.level, now)
		_offers[i] = offer
		_refresh_auto(i)
		_plus[i].disabled = not offer.ok
		_plus[i].text = "✓" if offer.max else "+"
		var button := _buttons[i]
		button.disabled = not HeroTechniques.ready(h, slot)
		button.set_pressed_no_signal(selected == slot)
		_titles[i].text = offer.title
		var status := "Готов"
		if offer.level == 0:
			_states[i].text = "Закрыт  ·  %d очк." % offer.cost
			continue
		if h.ability_cd[i] > 0.0:
			status = "Ещё %d с" % ceili(h.ability_cd[i])
		elif button.disabled:
			status = "Герой занят"
		elif selected == slot:
			status = "Выберите цель"
		_states[i].text = "Ур. %d  ·  %s" % [offer.level, status]


func tip_at(h: GameState.Hero, at: Vector2, st: GameState = null) -> PackedStringArray:
	if not visible or h == null or not get_global_rect().has_point(at):
		return []
	if _spell.visible and _spell.get_global_rect().has_point(at):
		var heal := h.spell == "heal"
		var title := "Круг исцеления" if heal else "Метеоритный удар"
		var effect := "Восстанавливает здоровье героев и бойцов в круге." if heal else "Наносит урон врагам в области удара."
		var use := "Ночью нажмите 4 или кнопку и щёлкните по видимой земле."
		if h.spell_spent:
			use = "Заряд израсходован. Новый можно купить днём у Камня души."
		return PackedStringArray([title, effect, use, "Заряд исчезает на рассвете."])
	if _mastery_row.visible:
		for i in _mastery_buttons.size():
			if _mastery_buttons[i].get_global_rect().has_point(at):
				var mastery := _mastery_offers[MASTERY_KEYS[i]]
				var lines := PackedStringArray([mastery.title, MASTERY_EFFECTS[i],
					"Сейчас  +%d%%   ·   За очко мастерства  +%d%%" % [mastery.bonus, mastery.step]])
				if st != null and st.day > Defs.NIGHTS:
					lines.append("После победы за каждые %d ночей герой получает очко." % Defs.MASTERY_NIGHTS)
					lines.append("Следующее очко в день %d. Выбор можно отложить." % st.next_mastery_day())
					if mastery.limit > 0:
						lines.append("Предел восстановления  +%d%%" % (mastery.limit * mastery.step))
				if not mastery.ok:
					lines.append(mastery.reason)
				return lines
	for i in _buttons.size():
		var toggle := _auto_buttons[i]
		if toggle.get_global_rect().has_point(at) and not _offers[i].is_empty():
			if toggle.disabled:
				return PackedStringArray([_offers[i].title + "  ·  Авто", "Сначала откройте приём кнопкой «+».",
					_auto_condition(h.look, i + 1)])
			return PackedStringArray([_offers[i].title + "  ·  " + toggle.text,
				_auto_condition(h.look, i + 1)])
		if not _buttons[i].get_global_rect().has_point(at) and not _plus[i].get_global_rect().has_point(at):
			continue
		var offer := _offers[i]
		if offer.is_empty():
			return []
		var seconds := _number(HeroTechniques.cooldown_for(h, i + 1))
		var cooldown := "Восстановление %s с" % seconds
		if _mastery_row.visible and _mastery_offers["recovery"].bonus > 0:
			cooldown += "   ·   Скорость +%d%%" % _mastery_offers["recovery"].bonus
		var lines := PackedStringArray([offer.title, _effect(h, i + 1, offer), cooldown])
		if i == 2:
			if h.enchant == "":
				lines.append("Купите чары в кузнице, чтобы усилить стрелы союзников.")
			else:
				var effect := "Огонь  ·  %s урона в радиусе %s м" % [
					_number(Defs.ENCHANT_FIRE_DAMAGE * Defs.VOLLEY_POWER), _number(Defs.ENCHANT_FIRE_RADIUS)]
				if h.enchant == "ice":
					effect = "Лёд  ·  Замедление на %s с" % _number(Defs.ENCHANT_ICE_TIME * Defs.VOLLEY_POWER)
				if st != null and HeroTechniques.ready(h, 3):
					var group := st.volley_targets(h)
					effect += "  ·  Получат чары — %d из %d" % [group.ids.size(), group.near]
				lines.append(effect)
			lines.append(volley_tip())
		lines.append(offer.text if offer.max else "[+]  " + offer.text)
		if not offer.max and not offer.ok:
			lines.append(offer.reason)
		return lines
	return []


static func volley_tip() -> String:
	return "Лучники и стрелки с длинным луком на земле и на стене.\nДо %d ближайших без чар в %d м от вас, кроме расчётов и дозора.\nУ каждого усилен первый выстрел за %d с. Промах тратит заряд." % [
		Defs.VOLLEY_LIMIT, Defs.AURA_RADIUS, Defs.VOLLEY_TIME]


func _auto_condition(look: String, slot: int) -> String:
	match slot:
		1:
			if look == "hero_red":
				return "Веер сработает, когда в секторе стрельбы хотя бы два врага."
			return "Круговой удар сработает, когда рядом хотя бы два врага."
		2:
			return "Отскок при близкой угрозе." if look == "hero_red" else "На ходу, если враг близко и прямо впереди."
		3:
			if look == "hero_red":
				return "Дождь стрел накроет группу из трёх и более врагов."
			return "Клич сработает, когда рядом сражаются свои бойцы."
	return ""


func _number(value: float) -> String:
	return String.num(value, 2).trim_suffix(".0").replace(".", ",")


func _effect(h: GameState.Hero, slot: int, offer: Dictionary) -> String:
	var look := h.look
	var level: int = offer.level
	var base: float
	var action: String
	var unit := "Базовый урон"
	var suffix := ""
	if look == "hero_red":
		match slot:
			1:
				action = "Веер из %d стрел, одна на цель" % h.fan_count()
				base = h.fan_damage()
			2:
				action = "Отскок на %s м и выстрел" % _number(Defs.BACKSTEP_RANGE)
				base = Defs.BACKSTEP_DAMAGE
			3:
				action = "%d залпов в радиусе %s м" % [Defs.RAIN_WAVES, _number(h.rain_radius())]
				base = Defs.RAIN_DAMAGE
				unit = "Базовый урон за залп"
	else:
		match slot:
			1:
				action = "Отбрасывает врагов в радиусе %s м" % _number(h.spin_radius())
				base = Defs.SPIN_DAMAGE
			2:
				action = "Рывок по ходу движения до %s м, отталкивает врагов" % _number(Defs.SHIELD_RANGE)
				base = Defs.SHIELD_DAMAGE
			3:
				action = "В течение %s с в радиусе %s м от вас чаще атакуют\nмечники, командиры, щитники, двуручники, лучники,\nстрелки и мушкетёры. Клич не действует на расчёты и дозор." % [
					_number(Defs.AURA_TIME), _number(Defs.AURA_RADIUS)]
				base = Defs.AURA_HASTE * 100.0
				unit = "Скорость атак"
				suffix = "%"
	var value := _number(base * Defs.ABILITY_POWER[maxi(1, level)]) + suffix
	if level > 0 and not offer.max:
		value += " → " + _number(base * Defs.ABILITY_POWER[level + 1]) + suffix
	return "%s\n%s  %s" % [action, unit, value]
