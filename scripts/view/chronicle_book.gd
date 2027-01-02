class_name ChronicleBook
extends Control
## Дневник не останавливает время. Выбранный раздел оставляет свою метку на карте.

signal requested(cmd: Array)
signal dismissed

const Mobile := preload("res://scripts/view/mobile_ui.gd")
const WildView := preload("res://scripts/view/wild_view.gd")
const PAPER := Color("#f3e6cc")
const HONEY := Color("#edbd72")
const ASH := Color("#b2b9b7")
const INK := Color("#15212b")
const EDGE := Color("#826a46")
const JADE := Color("#8edec1")
const PAGE := Vector2(956, 502)
const LEFT := 282.0
const ACTION_BASE := 32  # разделов дневника может быть больше десяти

# Главы и оба пути в том же порядке, что в Chronicle.RESULT.
const HERO_NOTES := {
	"hero_meshy": [
		["Шестеро да Лада. Семь. А я всё считаю их заново", "Вот и последний ушёл с хутора. Можно выдохнуть"],
		["За тех, кто сорвал печати, отвечаю я", "Читаю список. По привычке жду ответа"],
		["Сверяю имена. Никого бы не забыть", "Этот звон я слушаю стоя. В память о каждом"],
		["На переправе для меня нет чужих семей", "За Камень отвечает стража. За стражу — я"],
	],
	"hero_red": [
		["Я учила Ладу читать следы. А она вела шестерых", "В окнах ни огонька. Всё прислушиваюсь к дороге"],
		["От телеги осталась колея. От мастера — стружка в сургуче", "У моста и я бы поверила ложному следу"],
		["Слушаю ветер над полем. Ни одного имени", "Различаю голоса в звоне, как шаги на дороге"],
		["На воде следов не остаётся. Хорошо, что есть огни", "На стене всё жду, что окликнут родным голосом"],
	],
}

var st: GameState
var owner_id: int
var hint: Label
var _map: Minimap
var _mark: Control
var _landmark := Control.new()
var _fog: FogView
var _last_carrier := 0
var _sheets: Array[Dictionary] = []
var _index := 0
var _hot := -1
var _areas: Array[Rect2] = []
var _buttons: Array[Rect2] = []
var _exit := Rect2(PAGE.x - 140, 5, 135, 60) if Mobile.enabled else Rect2(PAGE.x - 113, 14, 99, 45)
var _cooldown := 0.0
var _day := 0
var _target := Vector3.INF
var _alt := Vector3.INF
var _visit_pin := -1
var _trip_chapter := -1
var _near_trail := ""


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


## В чаще подпись на фиксированном расстоянии от верхушки знака,
## иначе с близкой камеры она уходит под верхнюю полосу здоровья.
func _trail_labels(cam: Camera3D) -> void:
	var h: GameState.Hero = st.heroes.get(owner_id)
	if h == null or not h.alive:
		return
	var book: Dictionary = st.wild.get(h.look, {})
	var ui := get_viewport().get_visible_rect().size
	var font := get_theme_default_font()
	for q in st.wild_sites.size():
		var data: Dictionary = book.get(q, {})
		var p := WildQuests.point(st, q, data)
		if not p.is_finite() or not _fog.seen(p.x, p.z):
			continue
		var at := p + Vector3.UP * (2.78 if q == WildQuests.GROVE else 2.0)
		if not cam.is_position_in_frustum(at):
			continue
		var point := cam.unproject_position(at).round()
		if point.x < 185 or point.x > ui.x - 185 or point.y < 188 or point.y > ui.y - 190:
			continue
		var title: String = "Вернуть камень" if data.get("carrying", false) else WildView.LEGEND[q]
		if data.has("drop"):
			title = "Обронённый камень"
		var fight: bool = not data.get("foes", []).is_empty()
		if fight:
			title = "Побег · %d ОЗ" % ceili(data.hp) if q == WildQuests.GROVE else "Лютоволк"
		else:
			if q == WildQuests.HUNT:
				title += " · %d/%d" % [data.get("step", 0) + 1, st.wild_sites[q].size()]
			title = ("" if Mobile.enabled else "[J] ") + title
		var r := Rect2(point + Vector2(-104, -41), Vector2(208, 31))
		var color: Color = WildView.TINT[q]
		_landmark.draw_rect(r, Color("#101921e3"))
		_landmark.draw_string(font, r.position + Vector2.DOWN * 21, title, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 17, color)
		var edge := r.position + Vector2.DOWN * r.size.y
		_landmark.draw_line(edge, edge + Vector2.RIGHT * r.size.x, color.darkened(0.65), 3.0)
		var ratio := float(data.hp) / Defs.WILD_HEART_HP if fight and q == WildQuests.GROVE else 1.0
		_landmark.draw_line(edge, edge + Vector2.RIGHT * r.size.x * ratio, color, 3.0)


## След виден только в своём обзоре. Неразведанное место намечено на карте.
func _draw_landmark() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not hint.is_visible_in_tree() or visible or st.is_night() or st.over != "":
		return
	_trail_labels(cam)
	if not st.mason.is_empty() and st.mason.step < 5 and not st.mason.sites.is_empty():
		var step: int = st.mason.step
		var p: Vector3 = st.mason.sites[MasonQuest.STOPS[step]]
		var title: String = ("" if Mobile.enabled else "[J] ") + MasonQuest.LABELS[step]
		if step == 2 and st.mason.rope < 3:
			p = MasonQuest.rope_tip(st, st.mason.rope + 1)
			title = "Пройти по кромке"
		var at := p + Vector3.UP * 2.6
		if _fog.seen(p.x, p.z) and cam.is_position_in_frustum(at):
			var r := Rect2(cam.unproject_position(at) - Vector2(100, 30), Vector2(200, 29))
			_landmark.draw_rect(r, INK)
			_landmark.draw_string(get_theme_default_font(), r.position + Vector2.DOWN * 21, title, HORIZONTAL_ALIGNMENT_CENTER, 200, 17, HONEY)
	if _index < _sheets.size() and _sheets[_index].get("tab") == "mason" and st.mason.step < 5:
		return
	if _index < _sheets.size() and (_sheets[_index].has("wild") or _sheets[_index].get("tab") in ["trophy", "oath"]):
		return
	for p: Vector3 in [_target, _alt]:
		if not p.is_finite() or not _fog.seen(p.x, p.z):
			continue
		# Подпись обоза уже стоит над повозкой.
		if st.escort.get("status", "") in ["moving", "waiting", "ambush"] and p == st.escort.pos:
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


## Утром набор страниц может меняться. Сохраняем выбор уже для нового дня.
func bookmark(h: GameState.Hero) -> Array:
	refresh(h, 0.0)
	return [_day, _index, _visit_pin, _trip_chapter]


func restore_bookmark(mark: Array) -> void:
	if mark.size() == 4 and mark[0] == st.day:
		_day = st.day
		_index = maxi(0, mark[1])
		_visit_pin = mark[2]
		_trip_chapter = mark[3]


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
	var first := _sheets.is_empty()
	var tab := ""
	if _index < _sheets.size() and _sheets[_index].has("wild"):
		tab = _sheets[_index].tab
	elif _day != st.day and Chronicle.chapter(_day) != Chronicle.chapter(st.day):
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
	var road := st.escort_entry(h)
	if not road.is_empty():
		road.tab = "road"
		_sheets.append(road)
		# Сразу после сдачи главы показываем продолжение. Выбор другого раздела сохраняем.
		var chapter := Chronicle.chapter(st.day)
		if _trip_chapter != chapter:
			_trip_chapter = chapter
			if _index == 0 and st.rescued[chapter] == 0:
				tab = "road"
	var notes := st.reinforcement_notes()
	_sheets.append({"title": "Дозор" if notes.is_empty() else "Дозор  ·  %d" % notes.size(), "tab": "scout", "target": Vector3.INF, "actions": []})
	_sheets.append({"title": "Лагеря", "tab": "camps", "target": Vector3.INF, "actions": []})
	_sheets.append({"title": "Летопись", "tab": "log", "target": Vector3.INF, "actions": []})
	var nearby := ""
	for row: Dictionary in st.wild_entries(h):
		_sheets.append(row)
		# После входа в партию не теряем незавершённый путь.
		if first and not row.done and (row.carrying or row.dropped or not row.foes.is_empty() or row.step > 0):
			tab = row.tab
		if not row.actions.is_empty() and row.actions[0].ok:
			nearby = row.tab
	_sheets.append({"title": "Чужое знамя", "tab": "false_flag", "target": FalseFlag.target(st), "actions": []})
	if st.false_flag.carrier == h.id and (first or not visible and _last_carrier != h.id):
		tab = "false_flag"
	_last_carrier = st.false_flag.carrier
	var trophy := st.trophy_entry(h)
	if not trophy.is_empty():
		_sheets.append(trophy)
		if first and st.trophy.get("carrier") == h.id:
			tab = trophy.tab
		if not trophy.actions.is_empty() and trophy.actions[0].ok and st.trophy.carrier == 0:
			nearby = trophy.tab
	var mason := st.mason_entry(h)
	_sheets.append(mason)
	if not mason.actions.is_empty() and mason.actions[0].ok and nearby.is_empty():
		nearby = mason.tab
	var oath := FireOath.entry(st, h)
	if not oath.is_empty():
		_sheets.append(oath)
		if not oath.actions.is_empty() and oath.actions[0].ok:
			nearby = oath.tab
	if not visible and not nearby.is_empty() and nearby != _near_trail:
		tab = nearby
	_near_trail = nearby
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
	var bearing := ""
	if (page.has("wild") or page.get("tab") == "oath") and _target.is_finite() and not _fog.seen(_target.x, _target.z):
		bearing = _bearing(_target - h.pos)
		page.hint += "  Иди на " + bearing + "."
		_target = Vector3.INF
	# Путник может идти к одному из двух мест. Выбор указателя не расходует общий груз.
	var follows: bool = tab == "visit" and _visit_pin >= 0 and _visit_pin < page.actions.size()
	if follows:
		_target = page.actions[_visit_pin].target
		_alt = Vector3.INF
	var en_route: bool = st.escort.get("status", "") in ["moving", "waiting", "ambush"]
	var has_cart := not st.trophy.is_empty() and not st.cannon_unlocked
	_mark.visible = not st.is_night() and (_target.is_finite() or en_route or has_cart)
	_mark.queue_redraw()
	var active := false
	for action: Dictionary in page.actions:
		active = active or action.ok
	if follows:
		active = page.actions[_visit_pin].ok
	var text := "Дневник"
	if not st.is_night():
		if _target.is_finite():
			text = "%s · %s %d м" % [page.title, _direction(_target - h.pos), ceili(_distance(h.pos, _target))]
		if page.has("wild"):
			if page.done:
				text = "Артефакт · " + page.artifact
			elif not page.foes.is_empty():
				text = "Роща · %d ОЗ" % ceili(page.hp) if page.wild == WildQuests.GROVE else "Лютоволк"
				text += " · врагов %d" % page.foes.size()
			elif bearing != "":
				text = "%s · %s" % [page.title, bearing]
		if page == trophy and st.trophy.get("carrier") == h.id:
			text = "Станок · ведите тележку во двор"
		elif active:
			text = "%s · здесь" % page.title
		elif not extra.is_empty() and not extra.actions.is_empty() and page != extra:
			text += "  ◆"
		if en_route:
			var trip := st.escort
			var meters := ceili(_distance(h.pos, trip.pos))
			var label := "Засада!" if trip.status == "ambush" else "Обоз ждёт" if trip.status == "waiting" else "Обоз"
			var where := _direction(trip.pos - h.pos) + " " if meters > Defs.ESCORT_REACH else ""
			text = "%s · %d/%d · %s%d из %d м" % [label, ceili(trip.hp), int(trip.max_hp), where, meters, int(Defs.ESCORT_REACH)]
			active = trip.status == "moving"
		elif page == road and not _target.is_finite():
			text = page.stage
	if page == oath:
		if not oath.actions.is_empty():
			text = "Поднять перо" if active else "Перо Феникса · " + (bearing if bearing != "" else _direction(_target - h.pos))
		elif st.fire_oaths[h.look].stage == "active":
			text = "Клятва огня · %d/%d" % [st.fire_oaths[h.look].count, Defs.OATH_RESCUES]
	hint.text = ("" if Mobile.enabled else "[J]  ") + text
	hint.add_theme_color_override("font_color", JADE if active else HONEY)
	if visible:
		queue_redraw()


## В незнакомом лесу даём только направление. Знак появляется в поле зрения.
func _bearing(delta: Vector3) -> String:
	var index := posmod(roundi(atan2(delta.z, delta.x) / (PI / 4.0)), 8)
	return ["восток", "юго-восток", "юг", "юго-запад", "запад", "северо-запад", "север", "северо-восток"][index]


func _direction(delta: Vector3) -> String:
	return ("В" if delta.x > 0 else "З") if absf(delta.x) > absf(delta.z) else ("Ю" if delta.z > 0 else "С")


func _distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _pin() -> void:
	var trip := st.escort
	if trip.get("status", "") in ["moving", "waiting", "ambush"]:
		var points := PackedVector2Array()
		for pos: Vector3 in trip.path:
			points.append(_map._to_map(pos))
		if points.size() > 1:
			_mark.draw_polyline(points, INK, 4.0, true)
			_mark.draw_polyline(points, JADE, 2.0, true)
		var dot := _map._to_map(trip.pos)
		_mark.draw_circle(dot, 5, INK)
		_mark.draw_circle(dot, 3.5, Color("#ff7750") if trip.status == "ambush" else JADE)
	# Общий трофей виден и при выборе главы. Знак не раскрывает охрану в тумане.
	var cart: Vector3 = st.trophy.get("pos", Vector3.INF) if not st.cannon_unlocked else Vector3.INF
	if cart.is_finite():
		var at := _map._to_map(cart)
		_mark.draw_circle(at, 7.0, INK)
		_wheel(_mark, at, 5.3, HONEY)
	for p: Vector3 in [_target, _alt]:
		if not p.is_finite():
			continue
		if p == cart:
			continue
		var at := _map._to_map(p)
		if trip.get("status", "") in ["moving", "waiting", "ambush"] and p == trip.pos:
			continue
		var shape := PackedVector2Array([at + Vector2.UP * 7, at + Vector2.RIGHT * 6, at + Vector2.DOWN * 7, at + Vector2.LEFT * 6, at + Vector2.UP * 7])
		_mark.draw_polyline(shape, Color("#111621"), 5.0, true)
		_mark.draw_polyline(shape, HONEY, 2.2, true)


func _zoom() -> float:
	return minf(1.58, minf((size.x - 100) / PAGE.x, (size.y - 50) / PAGE.y)) if Mobile.enabled else 1.0


func _origin() -> Vector2:
	return ((size - PAGE * _zoom()) * 0.5).round()


func _item(p: Vector2) -> int:
	if _exit.has_point(p):
		return 100
	for i in _areas.size():
		if _areas[i].has_point(p):
			return i
	for i in _buttons.size():
		if _buttons[i].has_point(p):
			return ACTION_BASE + i
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		_hot = _item((event.position - _origin()) / _zoom())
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
	if _hot < ACTION_BASE:
		_index = _hot
	elif _index < _sheets.size():
		var actions: Array = _sheets[_index].actions
		var i := _hot - ACTION_BASE
		if i < actions.size() and actions[i].ok:
			var close: bool = _sheets[_index].has("wild") or _sheets[_index].get("tab") in ["trophy", "mason", "oath"]
			requested.emit(actions[i].cmd)
			if close:
				dismissed.emit()
		elif i < actions.size() and _sheets[_index].get("tab") == "visit" and not st.is_night():
			_visit_pin = -1 if _visit_pin == i else i
	_cooldown = 0.0
	queue_redraw()


func _line(p: Vector2, txt: String, px: int, color: Color, width: float = -1.0) -> void:
	draw_string(get_theme_default_font(), p, txt, HORIZONTAL_ALIGNMENT_LEFT, width, px, color)


func _wrap(p: Vector2, txt: String, px: int, color: Color, width: float, lines: int) -> void:
	if Mobile.enabled:
		txt = txt.replace("нажмите E", "коснитесь действия").replace("Нажми E", "Коснись действия")
	var font := get_theme_default_font()
	while px > 13 and font.get_multiline_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, width, px).y > lines * font.get_height(px) + 2.0:
		px -= 1
	draw_multiline_string(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, width, px, lines, color)


## Знак на корешке повторяет большую печать. На ней загорается по камню за ступень.
func _relic(p: Vector2, slot: int, scale_by: float, ink: Color) -> void:
	var h: GameState.Hero = st.heroes.get(owner_id)
	if h == null:
		return
	var item: Dictionary = HeroRelics.ITEMS[h.look][slot]
	var rank := HeroRelics.stage(h, slot)
	draw_set_transform(_origin() + p * _zoom(), 0.0, Vector2.ONE * _zoom() * scale_by)
	var light := ink if rank > 0 else ASH
	var dark := light.darkened(0.44)
	match item.key:
		"oak":
			var shield := PackedVector2Array([Vector2(-9, -10), Vector2(-5, -10), Vector2(-5, -6), Vector2(-2, -6), Vector2(-2, -10), Vector2(2, -10), Vector2(2, -6), Vector2(5, -6), Vector2(5, -10), Vector2(9, -10), Vector2(8, 4), Vector2(0, 11), Vector2(-8, 4), Vector2(-9, -10)])
			draw_colored_polygon(shield.slice(0, -1), dark)
			draw_polyline(shield, light, 1.45, true)
			draw_polyline(PackedVector2Array([Vector2(-5, 0), Vector2(0, 4), Vector2(5, 0)]), light, 1.8, true)
		"bell":
			draw_circle(Vector2(0, -8), 2.7, light, false, 1.4, true)
			var shell := PackedVector2Array([Vector2(-9, 4), Vector2(-6, 0), Vector2(-5, -5), Vector2(0, -7), Vector2(5, -5), Vector2(6, 0), Vector2(9, 4)])
			draw_colored_polygon(shell, dark)
			draw_polyline(shell, light, 1.5, true)
			draw_line(Vector2(-10, 5), Vector2(10, 5), light, 2, true)
			draw_circle(Vector2(0, 8), 2.6, light, true, -1, true)
		"feather":
			var vane := PackedVector2Array([Vector2(-6, 6), Vector2(-6, -1), Vector2(-3, -5), Vector2(9, -11), Vector2(7, -3), Vector2(1, 1), Vector2(5, 0), Vector2(2, 4)])
			draw_colored_polygon(vane, light)
			draw_line(Vector2(-8, 10), Vector2(6, -7), dark, 1.6, true)
			draw_line(Vector2(-9, 11), Vector2(-5, 6), light, 1.6, true)
		"shuttle":
			var loom := PackedVector2Array([Vector2(-10, 8), Vector2(-6, -1), Vector2(3, -8), Vector2(10, -9), Vector2(7, -1), Vector2(-3, 7), Vector2(-10, 8)])
			draw_colored_polygon(loom.slice(0, -1), dark)
			draw_polyline(loom, light, 1.5, true)
			for i in range(-1, 2):
				var off := Vector2(2.4, -2) * i
				draw_line(Vector2(-2, -3) + off, Vector2(2, 2) + off, light, 1.4, true)
			draw_arc(Vector2(4, 7), 4, -0.6, 3.4, 12, light, 1.2, true)
	draw_set_transform(_origin(), 0.0, Vector2.ONE * _zoom())
	if scale_by > 1.0:
		for i in 4:
			var at := p + Vector2((i - 1.5) * 14, 33)
			draw_circle(at, 4.2, JADE if i < rank else EDGE, i < rank, 1.3 if i >= rank else -1.0, true)


func _wood_seal(p: Vector2, page: Dictionary, k: float, ink: Color) -> void:
	draw_set_transform(_origin() + p * _zoom(), 0.0, Vector2.ONE * _zoom() * k)
	var tint := JADE if page.done else ink
	match page.wild:
		WildQuests.HUNT:
			draw_circle(Vector2(0, 4), 5.5, tint, true, -1, true)
			for side in [-1, 1]:
				draw_circle(Vector2(3 * side, -7), 2.4, tint, true, -1, true)
				draw_circle(Vector2(8 * side, -2), 2.1, tint, true, -1, true)
		WildQuests.GROVE:
			draw_line(Vector2(0, -2), Vector2(0, 10), tint, 2.0, true)
			for side in [-1, 1]:
				var a := Vector2(side, 0)
				var b := Vector2(10 * side, -8)
				var leaf := PackedVector2Array([a, Vector2(2 * side, -7), b, Vector2(8 * side, -1)])
				draw_colored_polygon(leaf, tint)
				draw_line(a, a.lerp(b, 0.6), INK, 1.0, true)
		WildQuests.ALTAR:
			var gem := PackedVector2Array([Vector2(0, -11), Vector2(7, -4), Vector2(0, 5), Vector2(-7, -4)])
			draw_colored_polygon(gem, tint)
			draw_colored_polygon(PackedVector2Array([gem[0], gem[1], gem[2]]), tint.darkened(0.37))
			draw_line(Vector2(-9, 8), Vector2(9, 8), tint, 2.5, true)
	draw_set_transform(_origin(), 0.0, Vector2.ONE * _zoom())


func _wheel(canvas: Control, center: Vector2, radius: float, ink: Color) -> void:
	var width := maxf(1.35, radius * 0.17)
	canvas.draw_arc(center, radius, 0, TAU, 28, ink, width, true)
	for i in 3:
		var spoke := Vector2.UP.rotated(i * PI / 3) * radius
		canvas.draw_line(center - spoke, center + spoke, ink, width * 0.82, true)
	canvas.draw_circle(center, radius * 0.31, ink, true, -1, true)


func _feather(p: Vector2, ink: Color, k: float) -> void:
	var stem := Vector2(0.6, -0.8) * k
	var edge := Vector2(0.8, 0.6) * k
	draw_line(p - stem * 11, p + stem * 11, ink, 1.8 * k, true)
	for i in 4:
		var at := p + stem * (i * 3 - 7)
		for side: int in [-1, 1]:
			draw_line(at, at + stem * 6 + edge * side * (4 - absf(i - 1.5)), ink, 1.7 * k, true)


func _seal(p: Vector2, ink: Color, i: int) -> void:
	if _sheets[i].get("tab") == "oath":
		_feather(p, ink, 1.0)
		return
	if _sheets[i].get("tab") == "trophy":
		_wheel(self, p, 9, ink)
		return
	if _sheets[i].has("wild"):
		_wood_seal(p, _sheets[i], 1.0, ink)
		return
	if i in [1, 2]:
		_relic(p, i - 1, 1.0, ink)
		return
	var steps := PackedVector2Array([p + Vector2.UP * 12, p + Vector2.RIGHT * 10, p + Vector2.DOWN * 12, p + Vector2.LEFT * 10, p + Vector2.UP * 12])
	draw_polyline(steps, ink, 1.8, true)
	if i == 0:
		draw_line(p + Vector2.UP * 6, p + Vector2.DOWN * 6, ink, 2.0, true)
		draw_line(p + Vector2.LEFT * 4, p + Vector2.RIGHT * 4, ink, 2.0, true)
	else:
		draw_circle(p, 3.0, ink, true, -1, true)


## Сплошная заклёпка — ступень в день наблюдения, перечёркнутая — утраченная.
## В сером тумане ничего не пересчитываем по стоящим сейчас постройкам.
func _camp_row(p: Vector2, width: float, base: int, text: String) -> void:
	var report: Array = st.camp_intel[base]
	var faction: String = Defs.BASES[base].faction
	var tint: Color = {"horde": Color("eea175"), "beasts": Color("a9cc8a"),
			"humans": Color("92bce1"), "necropolis": Color("c7a6e3")}[faction]
	draw_line(p, p + Vector2.RIGHT * width, EDGE)
	var at := p + Vector2(20, 34)
	var cloth := PackedVector2Array([at + Vector2(-16, -22), at + Vector2(16, -22),
			at + Vector2(16, 13), at + Vector2(0, 25), at + Vector2(-16, 13)])
	draw_colored_polygon(cloth, tint.darkened(0.66))
	cloth.append(cloth[0])
	draw_polyline(cloth, tint, 1.5, true)
	match faction:
		"horde":
			for side in [-1, 1]:
				var d := Vector2(side * 8, -10)
				draw_line(at - d, at + d, tint, 2.0, true)
				draw_line(at + d, at + d + Vector2(-side * 6, 0), tint, 3.5, true)
		"beasts":
			for j in 3:
				var paw := at + Vector2((j - 1) * 7, abs(j - 1) * 3 - 7)
				draw_circle(paw, 2.6, tint, true, -1.0, true)
			draw_circle(at + Vector2.DOWN * 5, 5.5, tint, true, -1.0, true)
		"humans":
			draw_rect(Rect2(at + Vector2(-7, -5), Vector2(14, 15)), tint)
			for j in 3:
				draw_rect(Rect2(at + Vector2(-8 + 6 * j, -10), Vector2(4, 6)), tint)
			draw_rect(Rect2(at + Vector2(-2, 4), Vector2(4, 6)), INK)
		"necropolis":
			draw_circle(at + Vector2.UP * 2, 9.0, tint, true, -1.0, true)
			draw_rect(Rect2(at + Vector2(-5, 4), Vector2(10, 6)), tint)
			for side in [-1, 1]:
				draw_circle(at + Vector2(side * 4, -2), 2.8, INK, true, -1.0, true)
	_line(p + Vector2(52, 26), Defs.FACTION_NAME[faction], 18, tint)
	var old: bool = report[0] != st.day
	_line(p + Vector2(229, 26), "Старая сводка" if old else "Сегодня", 16, ASH if old else JADE)
	_line(p + Vector2(380, 26), "Мастерских %d" % report[4], 16, ASH)
	for j in int(report[2]):
		var pin := p + Vector2(width - 86 + j * 22, 20)
		draw_circle(pin, 6.5, tint if j < report[1] else EDGE, j < report[1], -1.0 if j < report[1] else 1.6, true)
		if j >= report[1] and j < report[1] + report[3]:
			draw_line(pin + Vector2(-5, 5), pin + Vector2(5, -5), JADE, 2.5, true)
	var forecast := String(report[5]) if report.size() > 5 else ""
	_wrap(p + Vector2(52, 50), text, 17, ASH if old else PAPER, width - 52, 2 if forecast.is_empty() else 1)
	if not forecast.is_empty():
		_wrap(p + Vector2(52, 73), forecast, 16, ASH if old else HONEY, width - 52, 1)


func _draw() -> void:
	if _sheets.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("#07121c88"))
	draw_set_transform(_origin(), 0.0, Vector2.ONE * _zoom())
	draw_rect(Rect2(Vector2(6, 8), PAGE), Color("#00000066"))
	draw_rect(Rect2(Vector2.ZERO, PAGE), INK)
	draw_rect(Rect2(0, 0, LEFT, PAGE.y), Color("#101921"))
	draw_rect(Rect2(Vector2.ZERO, PAGE), EDGE, false, 2)
	draw_line(Vector2(LEFT, 0), Vector2(LEFT, PAGE.y), EDGE)
	_line(Vector2(24, 45), "ДНЕВНИК ОСАДЫ", 22, HONEY)
	_line(Vector2(24, 76), st.phase_caption(), 17, ASH)
	if Mobile.enabled:
		draw_rect(_exit, Color("314956"))
		_line(_exit.position + Vector2(20, 38), "Закрыть", 21, PAPER)
	else:
		_line(Vector2(_exit.position.x + 14, 43), "J   /   Esc", 17, PAPER if _hot == 100 else ASH)
	_buttons.clear()
	_areas.clear()
	for i in _sheets.size():
		var pitch := minf(55.0, floorf(324.0 / _sheets.size()))
		var r := Rect2(13, 102 + i * pitch, LEFT - 26, pitch - 4)
		_areas.append(r)
		if i == _index or i == _hot:
			draw_rect(r, Color("#344249") if i == _index else Color("#22303a"))
		if i == _index:
			draw_rect(Rect2(r.position, Vector2(3, r.size.y)), HONEY)
		var tint := HONEY if i == _index else PAPER
		_seal(r.position + Vector2(27, r.size.y * 0.5), tint, i)
		var caption: String = "Каменщик" if _sheets[i].get("tab") == "mason" else _sheets[i].title
		_line(r.position + Vector2(49, r.size.y * 0.5 + 6), caption, 17, tint, r.size.x - 51)
	_line(Vector2(24, 445), "Время идёт", 16, ASH)
	_line(Vector2(24, 474), "◆   След на карте", 16, HONEY)
	var page: Dictionary = _sheets[_index]
	var x := LEFT + 32
	var w := PAGE.x - x - 30
	if page.get("tab") == "false_flag":
		_line(Vector2(x, 52), "Чужое знамя", 27, PAPER)
		var status: String = {
			"ready": "Сегодня можно украсть знамя у восточных ворот." if FalseFlag.available(st) else "Дождись дня перед штурмом Осаждающих или всех фракций.",
			"carry": "До заката отнесите знамя на юго-запад к метке и нажмите E.",
			"planted": "Знамя у дороги. До заката разведчик ещё может заметить подмену." if not st.is_night() else "Знамя у дороги. Следи за восточным отрядом.",
			"done": "Вылазка завершена.", "lost": "Знамя потеряно.", "caught": "Разведчик раскрыл подмену."
		}[st.false_flag.stage]
		_wrap(Vector2(x, 101), status, 21, HONEY, w, 3)
		_wrap(Vector2(x, 195), "Днём дождись, когда разведчик отойдёт. Нажми E у красного знамени и ещё раз у ложной стоянки. Избегай красного круга (%d м) с момента кражи до заката." % int(Defs.FLAG_SIGHT), 19, PAPER, w, 5)
		_wrap(Vector2(x, 335), "Попытка одна на двоих. Если носитель падёт или опоздает, знамя потеряно. Ночью до %d рыцарей и арбалетчиков потратят %d с на развёртывание у дороги. Состав и время штурма прежние." % [Defs.FLAG_LIMIT, Defs.FLAG_WAIT], 18, ASH, w, 6)
		return
	if page.get("tab") == "camps":
		_line(Vector2(x, 52), "Подготовка лагерей", 27, PAPER)
		var reports := st.camp_notes()
		_wrap(Vector2(x, 96), "Запасы, носильщики и строители усиливают мастерские. Снос сбрасывает ступени. После налёта лагерь может отложить стройку ради ремонта.", 18, ASH, w, 2)
		if reports.is_empty():
			_wrap(Vector2(x, 205), "Подойди днём к воротам лагеря, чтобы увидеть обе мастерские. Дозорные на вышках видят отряды, но не запасы.", 21, HONEY, w, 4)
		var i := 0
		for base in Defs.BASES.size():
			if st.camp_intel.has(base):
				_camp_row(Vector2(x, 141 + 85 * i), w, base, reports[i])
				i += 1
		return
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
		var h: GameState.Hero = st.heroes.get(owner_id)
		for i in Chronicle.chapter(st.day) + 1:
			var y := 105 + i * 98
			_line(Vector2(x, y), "Глава %d   ·   %s" % [i + 1, Chronicle.TITLES[i]], 19, HONEY)
			if st.rescued[i] > 0:
				_line(Vector2(x + w - 151, y), "Обоз спасён", 17, JADE)
			_wrap(Vector2(x, y + 31), Chronicle.memory(st, i), 18, PAPER, w, 1)
			var route: int = st.chronicle.routes[i]
			if h != null and route < 0:
				var note: String = HERO_NOTES[h.look][i][-route - 1]
				_wrap(Vector2(x, y + 58), "«%s»." % note, 17, JADE, w, 1)
		return
	_line(Vector2(x, 43), String(page.stage).to_upper(), 16, HONEY, w - 110)
	if _index in [1, 2] or page.has("wild") or page.get("tab") in ["trophy", "oath"]:
		var at := Vector2(x + w - 181, 55)
		draw_circle(at, 47, Color("#101921"))
		draw_arc(at, 47, 0.0, TAU, 64, EDGE, 1.5, true)
		if page.get("tab") == "oath":
			_feather(at, HONEY, 2.8)
		elif page.get("tab") == "trophy":
			_wheel(self, at, 27, HONEY)
		elif page.has("wild"):
			_wood_seal(at, page, 2.55, HONEY)
		else:
			_relic(at - Vector2(0, 5), _index - 1, 2.1, HONEY)
	_line(Vector2(x, 92), page.title, 34, PAPER, w)
	draw_line(Vector2(x, 114), Vector2(PAGE.x - 30, 114), EDGE)
	if page.has("upgrade"):
		_gifts(page, x, w)
		return
	var trial := page.has("trial")
	if trial:
		_wrap(Vector2(x, 139), page.lore, 17, PAPER, w, 2)
	else:
		_wrap(Vector2(x, 152), page.lore, 21, PAPER, w, 4)
	var road_choice := page.has("paths")
	if road_choice:
		_roads(page.paths, Rect2(x + w - 182, 232, 180, 97))
		_wrap(Vector2(x, 258), page.effect, 18, JADE, w - 196, 3)
		if page.has("sunset"):
			draw_string(get_theme_default_font(), Vector2(x + w - 182, 347), "До заката %d с" % page.sunset,
				HORIZONTAL_ALIGNMENT_CENTER, 180, 17, HONEY)
	elif trial:
		_relic_effect(Vector2(x, 171), w, page.passive, false)
		_relic_effect(Vector2(x, 225), w, page.effect, page.needs_unlock)
		_trial(page, x, w)
	else:
		_wrap(Vector2(x, 264), page.effect, 18, JADE, w, 3)
	var visit: bool = page.get("tab") == "visit" and not page.actions.is_empty() and not st.is_night()
	var guidance := String(page.hint)
	if visit:
		guidance += "\nЩелчок вдали ставит метку. На месте ты забираешь груз."
	var hint_y := 372 if trial else (347 if road_choice else 340)
	_wrap(Vector2(x, hint_y), guidance, 17, HONEY, w - 196 if page.has("sunset") else w, 2)
	for i in page.actions.size():
		var action: Dictionary = page.actions[i]
		var span: float = (w + 12) / page.actions.size()
		var r := Rect2(x + span * i, 389, span - 12, 88)
		if road_choice:
			r = r.grow_side(SIDE_TOP, 26)
		elif trial:
			r = Rect2(x, 405, w, 87)
		_action_frame(r, action, i, visit)
		if road_choice:
			draw_rect(Rect2(r.position + Vector2(4, 6), Vector2(4, r.size.y - 12)), HONEY if i == 0 else JADE)
			if action.has("seconds"):
				var at := r.position + Vector2(14, 102)
				_line(at, "От %d с без боя" % action.seconds, 16, PAPER if action.ok else ASH)
				if action.late:
					draw_string(get_theme_default_font(), at, "Не успеем!", HORIZONTAL_ALIGNMENT_RIGHT,
						r.size.x - 28, 16, Color("#ffb698"))
		_wrap(r.position + Vector2(14, 56), action.text, 15, JADE if action.ok else ASH, r.size.x - 24, 2)


func _action_frame(r: Rect2, action: Dictionary, i: int, visit: bool = false) -> void:
	_buttons.append(r)
	var marked := visit and _visit_pin == i
	var hover: bool = _hot == ACTION_BASE + i and (action.ok or visit)
	draw_rect(r, Color("#446258") if hover else Color("#29443f") if action.ok else Color("#1b2b36"))
	draw_rect(r, HONEY if marked else JADE if action.ok else Color("#58646a"), false, 1.5)
	var prefix := "◆  " if marked else ""
	_line(r.position + Vector2(14, 30), prefix + String(action.title), 18, HONEY if marked else PAPER, r.size.x - 24)


func _trial(page: Dictionary, x: float, w: float) -> void:
	var t: Dictionary = page.trial
	var ready: bool = t.count >= t.goal
	var tint := JADE if ready else HONEY
	_wrap(Vector2(x, 297), "Испытание  ·  " + t.task, 17, PAPER, w - 75, 1)
	draw_string(get_theme_default_font(), Vector2(x + w - 75, 297), "%d / %d" % [t.count, t.goal],
		HORIZONTAL_ALIGNMENT_RIGHT, 75, 17, tint)
	draw_rect(Rect2(x, 305, w, 4), EDGE)
	draw_rect(Rect2(x, 305, w * t.count / t.goal, 4), tint)
	var reward: String = "На IV ступени  ·  " + t.reward
	if ready:
		reward = "Испытание пройдено  ·  " + ("Получена IV ступень" if t.earned else "IV ступень откроется вместе с III")
	_wrap(Vector2(x, 329), reward, 16, JADE, w, 1)
	if page.needs_unlock:
		_wrap(Vector2(x, 350), "%s  ·  «+» за %d очк." % [page.skill_hint, page.unlock_cost], 17, HONEY, w, 1)


## Строка сохраняет место при открытии приёма. Замок и галочка дублируют цвет.
func _relic_effect(at: Vector2, w: float, text: String, locked: bool) -> void:
	var ink := HONEY if locked else JADE
	draw_rect(Rect2(at, Vector2(w, 50)), ink * Color(1, 1, 1, 0.08))
	var mark := at + Vector2(17, 25)
	if locked:
		draw_arc(mark + Vector2.UP * 2, 5, PI, TAU, 16, ink, 2, true)
		draw_rect(Rect2(mark - Vector2(7, 2), Vector2(14, 10)), ink)
		draw_circle(mark + Vector2.DOWN * 2, 1.6, INK)
	else:
		draw_line(mark + Vector2(-7, 0), mark + Vector2(-2, 5), ink, 2.5, true)
		draw_line(mark + Vector2(-2, 5), mark + Vector2(7, -5), ink, 2.5, true)
	_line(at + Vector2(34, 31), "Ждёт приёма" if locked else "Действует", 16, ink, 110)
	var font := get_theme_default_font()
	var bounds := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w - 174, 17)
	var baseline := roundf((50 - bounds.y) * 0.5 + font.get_ascent(17))
	_wrap(at + Vector2(160, baseline), text, 17, ink, w - 174, 2)


## У обоих даров один срок. Нынешний и будущий эффекты стоят на одной высоте в обеих колонках.
func _gifts(page: Dictionary, x: float, w: float) -> void:
	_wrap(Vector2(x, 144), page.lore, 20, PAPER, w, 2)
	var progress_w := get_theme_default_font().get_string_size(page.progress, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	_wrap(Vector2(x, 203), page.effect, 16, JADE, w - progress_w - 12, 1)
	_line(Vector2(x + w - progress_w, 203), page.progress, 16, ASH)
	_wrap(Vector2(x, 233), page.hint, 17, HONEY, w, 1)
	_wrap(Vector2(x, 258), page.upgrade, 17, PAPER, w, 1)
	var span := (w + 12) * 0.5
	for i in page.actions.size():
		var action: Dictionary = page.actions[i]
		var r := Rect2(x + span * i, 276, span - 12, 208)
		_action_frame(r, action, i)
		var width := r.size.x - 28
		_line(r.position + Vector2(14, 53), action.skill_hint, 16, HONEY if action.needs_unlock else JADE, width)
		_wrap(r.position + Vector2(14, 76), action.text, 16, PAPER, width, 3)
		draw_line(r.position + Vector2(14, 131), r.position + Vector2(r.size.x - 14, 131), EDGE)
		_line(r.position + Vector2(14, 152), "После усиления", 16, HONEY)
		_wrap(r.position + Vector2(14, 174), action.upgraded, 16, JADE, width, 2)


## Общий масштаб и север сверху. Подсвечиваем дорогу под указателем.
func _roads(paths: Array, box: Rect2) -> void:
	var bounds := Rect2()
	var found := false
	for path: PackedVector3Array in paths:
		for point: Vector3 in path:
			var pos := Vector2(point.x, point.z)
			bounds = bounds.expand(pos) if found else Rect2(pos, Vector2.ZERO)
			found = true
	if not found:
		return
	draw_rect(box, Color("#101921"))
	var fit := (box.size - Vector2.ONE * 20) / bounds.size.max(Vector2.ONE)
	var zoom := minf(fit.x, fit.y)
	for i in paths.size():
		var points := PackedVector2Array()
		for point: Vector3 in paths[i]:
			points.append(box.get_center() + (Vector2(point.x, point.z) - bounds.get_center()) * zoom)
		if points.size() > 1:
			var color := HONEY if i == 0 else JADE
			draw_polyline(points, color, 4.0 if _hot == ACTION_BASE + i else 2.0, true)
			draw_circle(points[0], 4, PAPER, true, -1, true)
			draw_rect(Rect2(points[-1] - Vector2.ONE * 4, Vector2.ONE * 8), PAPER)
