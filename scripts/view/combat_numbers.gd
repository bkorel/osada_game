class_name CombatNumbers
extends Node2D
## Один слой под HUD. Координаты попаданий мировые, размер шрифта и
## расстояние между надписями задаём уже после проекции на экран.

const WINDOW := 0.13
const RADIUS := 6.0
const SPAN := 9.5
const COLORS := {"foe": Color("ffce56"), "magic": Color("c499ff"), "ours": Color("ff6352"), "heal": Color("72f797")}

class Pop:
	var pos: Vector3
	var amount: int
	var tone: String
	var age := 0.0
	var life := 1.45
	var targets := {}
	var bounds: AABB
	var lead := -1
	var strongest := 0
	var distance := INF
	var offset := Vector2.INF
	var hero := false
	var soldier := -1
	var text := ""
	var count := ""
	var half := Vector2.ZERO

	func fits(point: Vector3) -> bool:
		# Ограничение всего размаха не даёт цепочке мелких ударов
		# постепенно связать два далёких фланга.
		var size := bounds.expand(point).size
		return pos.distance_squared_to(point) <= RADIUS * RADIUS and maxf(size.x, maxf(size.y, size.z)) <= SPAN


var _active: Array[Pop] = []
var _by_id := {}
var _font := FontVariation.new()
var _scale := 1.0
var _taken: Array[Rect2] = []


func _ready() -> void:
	_font.base_font = ThemeDB.fallback_font
	_font.variation_embolden = 0.65


## Sim даёт целую потерю здоровья непосредственно перед hit той же цели.
## Не восстанавливаем id по соседству фигур: они часто стоят друг в друге.
func number(pos: Vector3, amount: int, tone: String, following: Array, aim: Vector3) -> void:
	if amount <= 0:
		return
	var paired: bool = following.size() >= 4 and following[0] == "fx" and following[2] == pos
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
			pop.targets[id] = true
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


func advance(dt: float, cam: Camera3D, heroes: Dictionary, fog: FogView) -> void:
	_by_id.clear()
	if _active.is_empty():
		return
	queue_redraw()
	for i in range(_active.size() - 1, -1, -1):
		var pop := _active[i]
		pop.age += dt
		if pop.age >= pop.life or not fog.seen(pop.pos.x, pop.pos.z):
			_active.remove_at(i)
	_taken.clear()
	_scale = clampf(1280.0 / maxf(get_window().size.x, 1.0), 1.0, 1.20)
	for view: UnitView in heroes.values():
		if not view.visible or cam.is_position_behind(view.global_position):
			continue
		var feet := cam.unproject_position(view.global_position)
		var head := cam.unproject_position(view.global_position + Vector3.UP * 2.45)
		_taken.append(Rect2(head, Vector2.ZERO).expand(feet).grow(maxf(28.0, head.distance_to(feet) * 0.62)))


func _free(box: Rect2, area: Rect2) -> bool:
	if not area.encloses(box):
		return false
	for used in _taken:
		if used.intersects(box):
			return false
	return true


## Проверяем прошлое смещение первым: при движении камеры подписи не
## меняются местами. Удар в ногах героя можно подписать и сбоку от него.
func _place(pop: Pop, point: Vector2, half: Vector2, area: Rect2) -> Vector2:
	var span := half * 2.0
	if pop.offset.is_finite() and _free(Rect2(point + pop.offset - half, span), area):
		return pop.offset
	var base := point.clamp(area.position + half, area.end - half)
	var step := half.x + 6.0 if pop.count != "" else span.x
	for row in 6:
		for col in [0, -1, 1, -2, 2]:
			var center := base + Vector2(float(col) * step, -row * span.y)
			if _free(Rect2(center - half, span), area):
				return center - point
			if row > 0 and row <= 3:
				center.y = base.y + row * span.y
				if _free(Rect2(center - half, span), area):
					return center - point
	return Vector2.INF


func _width(value: String, size: int) -> float:
	return _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var screen := get_viewport_rect()
	var area := screen.grow_individual(-10, -95, -10, -145)
	for pop in _active:
		if cam.is_position_behind(pop.pos):
			continue
		var point := cam.unproject_position(pop.pos)
		if not screen.has_point(point):
			continue
		var group := pop.count != ""
		var size := 34 if group else (30 if pop.hero else 25)
		if pop.soldier >= 0:
			size = 22
		if pop.half == Vector2.ZERO:
			var width := _width(pop.text, size)
			if group:
				width += _width(pop.count, 19) + 52.0
			pop.half = Vector2(width * 0.5 + 6.0, 26.0 if group else size * 0.53 + 3.0)
		var half := pop.half * _scale
		# Учитываем и максимальное расширение пружины.
		half.x *= 1.07
		point.y -= 44.0 + pop.age * 43.0
		pop.offset = _place(pop, point, half, area)
		if not pop.offset.is_finite():
			continue
		var center := point + pop.offset
		_taken.append(Rect2(center - half, half * 2.0))
		var t := minf(pop.age / 0.19, 1.0)
		var zoom := 1.0 - 0.31 * (1.0 - t) * (1.0 - t) * cos(t * TAU)
		draw_set_transform(center.round(), 0.0, Vector2.ONE * (_scale * zoom))
		var alpha := 1.0 - smoothstep(pop.life * 0.58, pop.life, pop.age)
		var color: Color = COLORS.get(pop.tone, COLORS.ours)
		var left := -pop.half.x + 6.0
		if group:
			_badge(pop, color, alpha)
			left += 15.0
		_digit(pop.text, Vector2(left, size * 0.34), size, color, alpha)
	draw_set_transform(Vector2.ZERO)


func _digit(value: String, at: Vector2, size: int, color: Color, alpha: float) -> void:
	var down := Vector2(0, 2.5)
	draw_string_outline(_font, at + down, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color("130d19", alpha * 0.94))
	draw_string_outline(_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color("1b1018", alpha))
	draw_string(_font, at + down, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(color.darkened(0.48), alpha))
	draw_string(_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(color.lightened(0.75), alpha))
	draw_string(_font, at + Vector2.DOWN * 1.4, value, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(color, alpha))


## Скошенная тёмная эмаль, светлая верхняя грань и отдельная подпись.
func _badge(pop: Pop, color: Color, alpha: float) -> void:
	var x := pop.half.x - 6.0
	var rim := PackedVector2Array([Vector2(-x, 0), Vector2(10 - x, -21), Vector2(x - 10, -21), Vector2(x, 0),
		Vector2(x - 10, 21), Vector2(10 - x, 21), Vector2(-x, 0)])
	draw_colored_polygon(rim.slice(0, 6), Color("20121a", alpha * 0.93))
	draw_polyline(rim, Color("0d0a11", alpha * 0.9), 6.0, true)
	draw_polyline(rim, Color(color.darkened(0.18), alpha), 2.0, true)
	draw_line(rim[1], rim[2], Color(color.lightened(0.52), alpha), 2.0, true)
	var split := x - 25.0 - _width(pop.count, 19)
	draw_line(Vector2(split, -12), Vector2(split, 12), Color(color, alpha * 0.55), 1.5, true)
	draw_string(_font, Vector2(split + 9, 7), pop.count, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color(color.lightened(0.74), alpha))
