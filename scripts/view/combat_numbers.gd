class_name CombatNumbers
extends Node2D
## Один слой под HUD. Координаты попаданий мировые, размер шрифта и
## расстояние между надписями задаём уже после проекции на экран.

const WINDOW := 0.13
const RADIUS := 6.0
const SPAN := 9.5
const COLORS := {"foe": Color("ffce56"), "magic": Color("c499ff"), "ours": Color("ff6352"), "heal": Color("72f797")}
const GROUP_SIZE := 22
const COUNT_SIZE := 15

class Pop:
	var pos: Vector3
	var amount: int
	var tone: String
	var age := 0.0
	var life := 1.45
	var targets := {}
	var bounds: AABB
	var lead := -1
	var impact := Vector2.INF
	var strongest := 0
	var distance := INF
	var offset := Vector2.INF
	var hero := false
	var soldier := -1
	var boulder_key := ""
	var boulder_name := ""
	var follow_id := -1
	var text := ""
	var count := ""
	var half := Vector2.ZERO

	func fits(point: Vector3) -> bool:
		# Ограничение всего размаха не даёт цепочке мелких ударов
		# постепенно связать два далёких фланга.
		var size := bounds.expand(point).size
		return pos.distance_squared_to(point) <= RADIUS * RADIUS and maxf(size.x, maxf(size.y, size.z)) <= SPAN


var panels: Array[Control] = []
var hero_rects: Array[Rect2] = []
var _active: Array[Pop] = []
var _by_id := {}
var _font := FontVariation.new()
var _scale := 1.0
var _taken: Array[Rect2] = []
var _figures: Array[Rect2] = []


func _ready() -> void:
	_font.base_font = ThemeDB.fallback_font
	_font.variation_embolden = 0.65


## Sim даёт целую потерю здоровья непосредственно перед hit той же цели.
## Не восстанавливаем id по соседству фигур: они часто стоят друг в друге.
func number(pos: Vector3, amount: int, tone: String, following: Array, aim: Vector3, boulder: Array = []) -> void:
	if amount <= 0:
		return
	var paired: bool = following.size() >= 4 and following[0] == "fx" and following[2] == pos
	if not boulder.is_empty():
		_boulder(pos, amount, boulder[0], boulder[1], following if paired else [])
		return
	var enemy: bool = paired and following[1] == "hit" and tone in ["foe", "magic"]
	var id := int(following[3]) if enemy else -1
	var pop: Pop
	if enemy:
		var best := INF
		for other in _active:
			if other.targets.is_empty() or other.age >= WINDOW or other.tone != tone or not other.fits(pos):
				continue
			var d := other.pos.distance_squared_to(pos)
			if other.targets.has(id):
				pop = other
				break
			if d < best:
				pop = other
				best = d
	if pop == null:
		pop = Pop.new()
		pop.pos = pos
		pop.bounds = AABB(pos, Vector3.ZERO)
		pop.tone = tone
		pop.hero = paired and tone != "heal" and following[1] == "hero_hit"
		if paired and tone != "heal" and following[1] == "soldier_hit":
			pop.soldier = int(following[3])
			pop.life = 0.85
			# В окружении один мечник получает целую очередь ударов.
			# Числа раздельны, но новое раньше гасит старое над тем же бойцом.
			for previous in _active:
				if previous.soldier == pop.soldier:
					previous.life = minf(previous.life, previous.age + 0.22)
		_active.append(pop)
	pop.amount += amount
	if enemy:
		_by_id[id] = pop
		if not pop.targets.has(id):
			pop.targets[id] = pos
			pop.pos += (pos - pop.pos) / float(pop.targets.size())
			pop.bounds = pop.bounds.expand(pos)
		# При равном уроне ярче цель у прицела.
		var dist := pos.distance_squared_to(aim)
		if amount > pop.strongest or (amount == pop.strongest and dist < pop.distance):
			pop.strongest = amount
			pop.distance = dist
			pop.lead = id
		if pop.targets.size() > 1:
			pop.count = _caption(pop.targets.size())
			pop.life = 0.82
	pop.text = ("+" if tone == "heal" else "") + str(pop.amount)
	pop.half = Vector2.ZERO


## Один залп — одна красная цифра на пострадавшего. Даже у соседних
## секций стены и стоящих вплотную бойцов отдельные указатели.
func _boulder(pos: Vector3, amount: int, key: String, title: String, hit: Array) -> void:
	var pop: Pop
	for other in _active:
		if other.boulder_key == key:
			pop = other
			break
	if pop == null:
		pop = Pop.new()
		pop.tone = "ours"
		pop.life = 1.6
		pop.boulder_key = key
		_active.append(pop)
	elif pop.age > 0.55:
		pop.amount = 0
	pop.age = minf(pop.age, 0.19)
	pop.pos = pos
	pop.amount += amount
	pop.text = str(pop.amount)
	pop.boulder_name = title
	pop.half = Vector2.ZERO
	if not hit.is_empty() and hit[1] in ["hero_hit", "soldier_hit"]:
		pop.hero = hit[1] == "hero_hit"
		pop.follow_id = int(hit[3])


func primary(id: int) -> bool:
	var pop: Pop = _by_id.get(id)
	return pop == null or pop.lead == id


func _caption(n: int) -> String:
	var word := "целей"
	if n % 100 < 11 or n % 100 > 14:
		if n % 10 == 1:
			word = "цель"
		elif n % 10 in [2, 3, 4]:
			word = "цели"
	return "%d %s" % [n, word]


func advance(dt: float, cam: Camera3D, heroes: Dictionary, fog: FogView, soldiers: Dictionary, enemies: Dictionary = {}) -> void:
	_by_id.clear()
	# Подсказке нужны те же границы фигур и в кадрах без попаданий.
	hero_rects.clear()
	for view: UnitView in heroes.values():
		if not view.visible or cam.is_position_behind(view.global_position):
			continue
		var feet := cam.unproject_position(view.global_position)
		var head := cam.unproject_position(view.global_position + Vector3.UP * 2.45)
		hero_rects.append(Rect2(head, Vector2.ZERO).expand(feet).grow(maxf(28.0, head.distance_to(feet) * 0.62)))
	if _active.is_empty():
		return
	queue_redraw()
	for i in range(_active.size() - 1, -1, -1):
		var pop := _active[i]
		pop.age += dt
		if pop.follow_id >= 0:
			var figure: UnitView = heroes.get(pop.follow_id) if pop.hero else soldiers.get(pop.follow_id)
			if is_instance_valid(figure) and not figure.is_dead():
				pop.pos = figure.global_position + Vector3.UP * 1.2
		if pop.age >= pop.life or not fog.seen(pop.pos.x, pop.pos.z):
			_active.remove_at(i)
		elif not pop.count.is_empty():
			pop.impact = _impact_point(pop, cam, fog)
	_taken.assign(hero_rects)
	_figures.clear()
	# При попадании по соседу цифра тоже не должна закрыть здоровье цели.
	# Берём только отрисованные полоски, чтобы не выдавать скрытых врагов.
	if not _active.is_empty():
		for units: Dictionary in [enemies, soldiers, heroes]:
			for unit: UnitView in units.values():
				if not is_instance_valid(unit) or not unit.visible:
					continue
				var bar := unit.health_rect(cam)
				if bar.has_area():
					_taken.append(bar.grow(3.0))
					_figures.append(bar.expand(cam.unproject_position(unit.global_position)))
	_scale = clampf(1280.0 / maxf(get_window().size.x, 1.0), 1.0, 1.20)


## Центр группы бывает на пустой земле. Ведём линию к яркой вспышке,
## а если она уже вне обзора или экрана — к другому видимому попаданию.
func _impact_point(pop: Pop, cam: Camera3D, fog: FogView) -> Vector2:
	var point := Vector2.INF
	for id: int in pop.targets:
		var hit: Vector3 = pop.targets[id]
		if not fog.seen(hit.x, hit.z) or cam.is_position_behind(hit):
			continue
		var at := cam.unproject_position(hit)
		if get_viewport_rect().has_point(at):
			point = at
			if id == pop.lead:
				break
	return point


func _free(box: Rect2, area: Rect2, spare_figures: bool) -> bool:
	if not area.encloses(box):
		return false
	if spare_figures:
		for figure in _figures:
			if figure.intersects(box):
				return false
	for used in _taken:
		if used.intersects(box):
			return false
	return true


## Проверяем прошлое смещение первым: при движении камеры подписи не
## меняются местами. Удар в ногах героя можно подписать и сбоку от него.
func _place(pop: Pop, point: Vector2, half: Vector2, area: Rect2, spare_figures := true) -> Vector2:
	var span := half * 2.0
	if pop.offset.is_finite() and _free(Rect2(point + pop.offset - half, span), area, spare_figures):
		return pop.offset
	var base := point.clamp(area.position + half, area.end - half)
	var step := half.x + 6.0 if pop.count != "" or pop.boulder_name != "" else span.x
	for row in 6:
		for col in [0, -1, 1, -2, 2, -3, 3]:
			var center := base + Vector2(float(col) * step, -row * span.y)
			if _free(Rect2(center - half, span), area, spare_figures):
				return center - point
			# Под верхней панелью подпись своего валуна может поместиться
			# только ниже цели. Первый ряд снизу пришёлся бы прямо на неё.
			if row > 0 and row <= 3 and (pop.boulder_name.is_empty() or row >= 2):
				center.y = base.y + row * span.y
				if _free(Rect2(center - half, span), area, spare_figures):
					return center - point
	# В плотном строю допустим текст на фигуре, но полоска остаётся свободна.
	if spare_figures and not _figures.is_empty():
		return _place(pop, point, half, area, false)
	return Vector2.INF


func _width(value: String, size: int) -> float:
	return _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var screen := get_viewport_rect()
	var area := screen.grow_individual(-10, -95, -10, -145)
	# К моменту отрисовки контейнеры уже учли новые строки и смену фазы.
	# HUD и проекция камеры используют одни и те же координаты окна игры.
	for panel in panels:
		if not panel.is_visible_in_tree() or panel.modulate.a <= 0.0:
			continue
		if panel is Label and panel.text.is_empty():
			continue
		_taken.append(panel.get_global_rect().grow(10.0))
	for pop in _active:
		if cam.is_position_behind(pop.pos):
			continue
		var point := cam.unproject_position(pop.pos)
		if not screen.has_point(point):
			continue
		var group := pop.count != ""
		var named := not pop.boulder_name.is_empty()
		var size := GROUP_SIZE if group else (30 if pop.hero else 25)
		if named or pop.soldier >= 0:
			size = 22
		if pop.half == Vector2.ZERO:
			var width := _width(pop.text, size)
			if group:
				pop.half = Vector2((width + _width(pop.count, COUNT_SIZE)) * 0.5 + 15.0, 16.0)
			elif named:
				pop.half = Vector2(maxf(width, _width(pop.boulder_name, 15)) * 0.5 + 7.0, 24.0)
			else:
				pop.half = Vector2(width * 0.5 + 6.0, size * 0.53 + 3.0)
		var half := pop.half * _scale
		# Учитываем и максимальное расширение пружины.
		half *= 1.07
		var anchor := pop.impact if group and pop.impact.is_finite() else point
		if group:
			# При тесноте у края оставляем открытым и само попадание.
			_taken.append(Rect2(anchor, Vector2.ZERO).grow(17.0))
			point = anchor - Vector2(0, 38.0 + pop.age * 16.0)
			pop.offset = _place(pop, point, half, area)
			_taken.pop_back()
		else:
			point.y -= 46.0 + pop.age * 9.0 if named else 44.0 + pop.age * 43.0
			pop.offset = _place(pop, point, half, area)
		if not pop.offset.is_finite():
			continue
		var center := point + pop.offset
		var t := minf(pop.age / 0.19, 1.0)
		var zoom := 1.0 - 0.31 * (1.0 - t) * (1.0 - t) * cos(t * TAU)
		var alpha := 1.0 - smoothstep(pop.life * 0.58, pop.life, pop.age)
		var color: Color = COLORS.get(pop.tone, COLORS.ours)
		if group and pop.impact.is_finite():
			_pointer(center, anchor, color, alpha)
		_taken.append(Rect2(center - half, half * 2.0))
		if named:
			_boulder_badge(pop, anchor, center, zoom, size, color, alpha)
			continue
		draw_set_transform(center.round(), 0.0, Vector2.ONE * (_scale * zoom))
		if group:
			_badge(pop, color, alpha)
		else:
			_digit(pop.text, Vector2(6.0 - pop.half.x, size * 0.34), size, color, alpha)
	draw_set_transform(Vector2.ZERO)


## В две строки подпись помещается над одной секцией даже с камеры орудия.
func _boulder_badge(pop: Pop, anchor: Vector2, center: Vector2, zoom: float, size: int, color: Color, alpha: float) -> void:
	draw_set_transform(Vector2.ZERO)
	draw_line(anchor, center, Color("190f15", alpha * 0.9), 4.0, true)
	draw_line(anchor, center, Color(color, alpha), 1.6, true)
	draw_circle(anchor, 5.0, Color("190f15", alpha), true, -1.0, true)
	draw_circle(anchor, 3.5, Color(color, alpha), true, -1.0, true)
	draw_set_transform(center.round(), 0.0, Vector2.ONE * (_scale * zoom))
	var box := Rect2(-pop.half, pop.half * 2.0)
	draw_rect(box, Color("221018", alpha * 0.95))
	draw_rect(box, Color(color, alpha * 0.8), false, 1.5)
	draw_string(_font, Vector2(-pop.half.x, -6), pop.boulder_name, HORIZONTAL_ALIGNMENT_CENTER, pop.half.x * 2.0, 15, Color("ffe6d8", alpha))
	_digit(pop.text, Vector2(-_width(pop.text, size) * 0.5, 16), size, color, alpha)


func _digit(value: String, at: Vector2, size: int, color: Color, alpha: float) -> void:
	var down := Vector2(0, 2.5)
	draw_string_outline(_font, at + down, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color("130d19", alpha * 0.94))
	draw_string_outline(_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color("1b1018", alpha))
	draw_string(_font, at + down, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(color.darkened(0.48), alpha))
	draw_string(_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(color.lightened(0.75), alpha))
	draw_string(_font, at + Vector2.DOWN * 1.4, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(color, alpha))


## Если между плашкой и попаданием герой или интерфейс, обрываем
## линию перед ними. Точку ставим только на самом попадании.
func _pointer(center: Vector2, anchor: Vector2, color: Color, alpha: float) -> void:
	var tip := anchor
	for used in _taken:
		var box := used.grow(4.0)
		if not box.intersects(Rect2(center, tip - center).abs(), true):
			continue
		var corners := [box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]
		for i in 4:
			var cut: Variant = Geometry2D.segment_intersects_segment(center, tip, corners[i - 1], corners[i])
			if cut != null:
				tip = cut
	draw_set_transform(Vector2.ZERO)
	draw_line(center, tip, Color("100b12", alpha * 0.85), 3.5, true)
	draw_line(center, tip, Color(color, alpha * 0.9), 1.5, true)
	if tip == anchor:
		draw_circle(tip, 3.5, Color("100b12", alpha), true, -1.0, true)
		draw_circle(tip, 2.2, Color(color, alpha), true, -1.0, true)


func _badge(pop: Pop, color: Color, alpha: float) -> void:
	var x := pop.half.x - 3.0
	var rim := PackedVector2Array([Vector2(-x, 0), Vector2(5 - x, -13), Vector2(x - 5, -13), Vector2(x, 0),
		Vector2(x - 5, 13), Vector2(5 - x, 13), Vector2(-x, 0)])
	draw_colored_polygon(rim.slice(0, 6), Color("20121a", alpha * 0.95))
	draw_polyline(rim, Color("0d0a11", alpha * 0.9), 3.5, true)
	draw_polyline(rim, Color(color, alpha * 0.8), 1.25, true)
	var split := x - 12.0 - _width(pop.count, COUNT_SIZE)
	draw_line(Vector2(split, -8), Vector2(split, 8), Color(color, alpha * 0.55), 1.0, true)
	draw_string(_font, Vector2(6 - x, 8), pop.text, HORIZONTAL_ALIGNMENT_LEFT, -1, GROUP_SIZE, Color(color, alpha))
	draw_string(_font, Vector2(split + 6, 5), pop.count, HORIZONTAL_ALIGNMENT_LEFT, -1, COUNT_SIZE, Color(color.lightened(0.74), alpha))
