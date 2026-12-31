class_name ChronicleBook
extends Control
## Дневник не останавливает время. Выбранный раздел оставляет свою метку на карте.

signal requested(cmd: Array)
signal dismissed

const PAPER := Color("#f3e6cc")
const HONEY := Color("#edbd72")
const ASH := Color("#b2b9b7")
const INK := Color("#15212b")
const EDGE := Color("#826a46")
const JADE := Color("#8edec1")
const PAGE := Vector2(956, 502)
const LEFT := 282.0

var st: GameState
var owner_id: int
var hint: Label
var _map: Minimap
var _mark: Control
var _landmark := Control.new()
var _fog: FogView
var _sheets: Array[Dictionary] = []
var _index := 0
var _hot := -1
var _areas: Array[Rect2] = []
var _buttons: Array[Rect2] = []
var _exit := Rect2(PAGE.x - 113, 14, 99, 45)
var _cooldown := 0.0
var _day := 0
var _target := Vector3.INF
var _alt := Vector3.INF
var _visit_pin := -1


func setup(state: GameState, player: int, line: Label, mini: Minimap) -> void:
	st = state
	owner_id = player
	hint = line
	_map = mini
	_fog = mini.fog
	_landmark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mini.get_parent().add_child(_landmark)
	_landmark.move_to_front()
	_landmark.draw.connect(_draw_landmark)
	_mark = Control.new()
	_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mini.add_child(_mark)
	_mark.draw.connect(_pin)
	hide()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


## След виден только в своём обзоре. Неразведанное место намечено на карте.
func _draw_landmark() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not hint.is_visible_in_tree() or visible or st.is_night() or st.over != "":
		return
	for p: Vector3 in [_target, _alt]:
		if not p.is_finite() or not _fog.seen(p.x, p.z):
			continue
		var at := p + Vector3.UP * 3.3
		if not cam.is_position_in_frustum(at):
			continue
		var point := cam.unproject_position(at)
		var ui := get_viewport().get_visible_rect().size
		if point.x < 340 or point.x > ui.x - 280 or point.y < 150 or point.y > ui.y - 190:
			continue
		var points := PackedVector2Array([point + Vector2.UP * 13, point + Vector2.RIGHT * 10, point + Vector2.DOWN * 13, point + Vector2.LEFT * 10, point + Vector2.UP * 13])
		_landmark.draw_colored_polygon(points.slice(0, 4), INK)
		_landmark.draw_polyline(points, HONEY, 2, true)
		_landmark.draw_circle(point, 3.0, HONEY, true, -1, true)


func refresh(h: GameState.Hero, dt: float) -> void:
	_landmark.queue_redraw()
	if h == null or st.over != "":
		hide()
		hint.hide()
		_mark.hide()
		return
	_cooldown -= dt
	if _cooldown > 0.0 and _day == st.day:
		return
	_cooldown = 0.12
	# Когда исчезает дорожная встреча, открытый доклад или летопись остаются на месте.
	var tab := ""
	if _day != st.day and Chronicle.chapter(_day) != Chronicle.chapter(st.day):
		_index = 0
		_visit_pin = -1
	elif _index < _sheets.size():
		tab = _sheets[_index].get("tab", "")
	_day = st.day
	var tale := st.story_entry(h)
	var extra := st.encounter_entry(h)
	_sheets = [tale]
	for relic: Dictionary in st.relic_entries(h):
		_sheets.append(relic)
	if not extra.is_empty():
		extra.tab = "visit"
		_sheets.append(extra)
	var notes := st.reinforcement_notes()
	_sheets.append({"title": "Дозор" if notes.is_empty() else "Дозор  ·  %d" % notes.size(), "tab": "scout", "target": Vector3.INF, "actions": []})
	_sheets.append({"title": "Летопись", "tab": "log", "target": Vector3.INF, "actions": []})
	if not tab.is_empty():
		_index = 0
		for i in _sheets.size():
			if _sheets[i].get("tab", "") == tab:
				_index = i
				break
	_index = mini(_index, _sheets.size() - 1)
	var page: Dictionary = _sheets[_index]
	_target = page.target
	_alt = page.get("other", Vector3.INF)
	# Путник может идти к одному из двух мест. Выбор указателя не расходует общий груз.
	var follows: bool = tab == "visit" and _visit_pin >= 0 and _visit_pin < page.actions.size()
	if follows:
		_target = page.actions[_visit_pin].target
		_alt = Vector3.INF
	_mark.visible = not st.is_night() and _target.is_finite()
	_mark.queue_redraw()
	var active := false
	for action: Dictionary in page.actions:
		active = active or action.ok
	if follows:
		active = page.actions[_visit_pin].ok
	var text := "Дневник"
	if not st.is_night():
		if _target.is_finite():
			var delta: Vector3 = _target - h.pos
			var direction := ("В" if delta.x > 0 else "З") if absf(delta.x) > absf(delta.z) else ("Ю" if delta.z > 0 else "С")
			text = "%s · %s %d м" % [page.title, direction, ceili(_distance(h.pos, _target))]
		if active:
			text = "%s · здесь" % page.title
		elif not extra.is_empty() and not extra.actions.is_empty() and page != extra:
			text += "  ◆"
	hint.text = "[J]  " + text
	hint.add_theme_color_override("font_color", JADE if active else HONEY)
	if visible:
		queue_redraw()


func _distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _pin() -> void:
	for p: Vector3 in [_target, _alt]:
		if not p.is_finite():
			continue
		var at := _map._to_map(p)
		var shape := PackedVector2Array([at + Vector2.UP * 7, at + Vector2.RIGHT * 6, at + Vector2.DOWN * 7, at + Vector2.LEFT * 6, at + Vector2.UP * 7])
		_mark.draw_polyline(shape, Color("#111621"), 5.0, true)
		_mark.draw_polyline(shape, HONEY, 2.2, true)


func _origin() -> Vector2:
	return ((size - PAGE) * 0.5).round()


func _item(p: Vector2) -> int:
	if _exit.has_point(p):
		return 100
	for i in _areas.size():
		if _areas[i].has_point(p):
			return i
	for i in _buttons.size():
		if _buttons[i].has_point(p):
			return 10 + i
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		_hot = _item(event.position - _origin())
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hot >= 0 else Control.CURSOR_ARROW
		queue_redraw()
	if not event is InputEventMouseButton or not event.pressed:
		return
	accept_event()
	if event.button_index == MOUSE_BUTTON_RIGHT or _hot == 100:
		dismissed.emit()
		return
	if event.button_index != MOUSE_BUTTON_LEFT or _hot < 0:
		return
	if _hot < 10:
		_index = _hot
	elif _index < _sheets.size():
		var actions: Array = _sheets[_index].actions
		var i := _hot - 10
		if i < actions.size() and actions[i].ok:
			requested.emit(actions[i].cmd)
		elif i < actions.size() and _sheets[_index].get("tab") == "visit" and not st.is_night():
			_visit_pin = -1 if _visit_pin == i else i
	_cooldown = 0.0
	queue_redraw()


func _line(p: Vector2, txt: String, px: int, color: Color, width: float = -1.0) -> void:
	draw_string(get_theme_default_font(), p, txt, HORIZONTAL_ALIGNMENT_LEFT, width, px, color)


func _wrap(p: Vector2, txt: String, px: int, color: Color, width: float, lines: int) -> void:
	var font := get_theme_default_font()
	while px > 13 and font.get_multiline_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, width, px).y > lines * font.get_height(px) + 2.0:
		px -= 1
	draw_multiline_string(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, width, px, lines, color)


func _seal(p: Vector2, ink: Color, i: int) -> void:
	var steps := PackedVector2Array([p + Vector2.UP * 12, p + Vector2.RIGHT * 10, p + Vector2.DOWN * 12, p + Vector2.LEFT * 10, p + Vector2.UP * 12])
	draw_polyline(steps, ink, 1.8, true)
	if i == 0:
		draw_line(p + Vector2.UP * 6, p + Vector2.DOWN * 6, ink, 2.0, true)
		draw_line(p + Vector2.LEFT * 4, p + Vector2.RIGHT * 4, ink, 2.0, true)
	else:
		draw_circle(p, 3.0, ink, true, -1, true)


func _draw() -> void:
	if _sheets.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("#07121c88"))
	draw_set_transform(_origin())
	draw_rect(Rect2(Vector2(6, 8), PAGE), Color("#00000066"))
	draw_rect(Rect2(Vector2.ZERO, PAGE), INK)
	draw_rect(Rect2(0, 0, LEFT, PAGE.y), Color("#101921"))
	draw_rect(Rect2(Vector2.ZERO, PAGE), EDGE, false, 2)
	draw_line(Vector2(LEFT, 0), Vector2(LEFT, PAGE.y), EDGE)
	_line(Vector2(24, 45), "ДНЕВНИК ОСАДЫ", 22, HONEY)
	_line(Vector2(24, 76), "День %d из %d" % [st.day, Defs.NIGHTS], 17, ASH)
	_line(Vector2(_exit.position.x + 14, 43), "J   /   Esc", 17, PAPER if _hot == 100 else ASH)
	_buttons.clear()
	_areas.clear()
	for i in _sheets.size():
		var r := Rect2(13, 102 + i * 55, LEFT - 26, 51)
		_areas.append(r)
		if i == _index or i == _hot:
			draw_rect(r, Color("#344249") if i == _index else Color("#22303a"))
		if i == _index:
			draw_rect(Rect2(r.position, Vector2(3, r.size.y)), HONEY)
		var tint := HONEY if i == _index else PAPER
		_seal(r.position + Vector2(27, 25), tint, i)
		_line(r.position + Vector2(49, 32), _sheets[i].title, 17, tint, r.size.x - 51)
	_line(Vector2(24, 445), "Время идёт", 16, ASH)
	_line(Vector2(24, 474), "◆   След на карте", 16, HONEY)
	var page: Dictionary = _sheets[_index]
	var x := LEFT + 32
	var w := PAGE.x - x - 30
	if page.get("tab") == "scout":
		_line(Vector2(x, 52), "Дозор   ·   ночь %d" % st.day, 27, PAPER)
		var notes := st.reinforcement_notes()
		var desc := "Отряды уже выступили. Разрушение мастерской повлияет только на будущие волны." if st.is_night() else "Разрушь мастерскую до заката, чтобы убрать её подкрепление. На рассвете враг может её восстановить."
		_wrap(Vector2(x, 98), desc, 18, ASH, w, 2)
		if notes.is_empty():
			_wrap(Vector2(x, 205), "Сведений нет. Днём разведай мастерские у базы врага или поставь дозорного на вышку и дождись вечернего доклада.", 21, HONEY, w, 4)
		for i in notes.size():
			var y := 150 + 82 * i
			draw_line(Vector2(x, y), Vector2(x + w, y), EDGE)
			_wrap(Vector2(x, y + 33), notes[i], 19, JADE if "Диверсия" in notes[i] else PAPER, w, 2)
		return
	if page.get("tab") == "log":
		_line(Vector2(x, 52), "Судьба долины", 27, PAPER)
		for i in Chronicle.chapter(st.day) + 1:
			var y := 105 + i * 98
			_line(Vector2(x, y), "Глава %d   ·   %s" % [i + 1, Chronicle.TITLES[i]], 19, HONEY)
			_wrap(Vector2(x, y + 31), Chronicle.memory(st, i), 18, PAPER, w, 2)
		return
	_line(Vector2(x, 43), String(page.stage).to_upper(), 16, HONEY, w - 110)
	_line(Vector2(x, 92), page.title, 34, PAPER, w)
	draw_line(Vector2(x, 114), Vector2(PAGE.x - 30, 114), EDGE)
	_wrap(Vector2(x, 152), page.lore, 21, PAPER, w, 4)
	_wrap(Vector2(x, 264), page.effect, 18, JADE, w, 3)
	var visit: bool = page.get("tab") == "visit" and not page.actions.is_empty() and not st.is_night()
	var guidance := String(page.hint)
	if visit:
		guidance += "\nЩелчок вдали ставит метку. На месте ты забираешь груз."
	_wrap(Vector2(x, 340), guidance, 17, HONEY, w, 2)
	for i in page.actions.size():
		var action: Dictionary = page.actions[i]
		var span: float = (w + 12) / page.actions.size()
		var r := Rect2(x + span * i, 389, span - 12, 88)
		_buttons.append(r)
		var marked: bool = visit and _visit_pin == i
		var hover: bool = _hot == 10 + i and (action.ok or visit)
		draw_rect(r, Color("#446258") if hover else Color("#29443f") if action.ok else Color("#1b2b36"))
		draw_rect(r, HONEY if marked else JADE if action.ok else Color("#58646a"), false, 1.5)
		var prefix := "◆  " if marked else ""
		_line(r.position + Vector2(14, 30), prefix + String(action.title), 18, HONEY if marked else PAPER, r.size.x - 24)
		_wrap(r.position + Vector2(14, 56), action.text, 15, JADE if action.ok else ASH, r.size.x - 24, 2)
