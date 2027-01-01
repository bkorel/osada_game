class_name Minimap
extends Control
## Мини-карта: местность, туман, герои, замеченные враги и направления ночной атаки.
## Остаток волны (ночь, wave_left 1–4) — красная стрелка на каждого живого с camp < 0, даже в тумане.

var st: GameState
var fog: FogView
var my_id := 1
var plan: CastlePlan
## Стороны из доклада дозора (день). Клиент получает их событием scout, не из sim.
var scout_dirs: Array = []

var _land := PackedByteArray()
var _base := PackedByteArray()
var _resources_dirty := true
var _data := PackedByteArray()
var _img: Image
var _tex: ImageTexture
var _wait := 0.0
var _crater_marks: Dictionary[Vector3, bool] = {}

const WATCH_LABELS := ["А", "Б"]
const FIRE := Color("ffce63")
const SIGHT := Color("89f1ff")
const OUTLINE := Color("181617")
var watch_points: Array[Vector3] = []
var watch_index := 0
var road_post: GameState.Struct
var preview_road := false
var _post_at := Vector3.INF
var _road_cells := PackedInt32Array()
var weapon_kind := ""
var weapon_pos := Vector3.ZERO
var highlighted_bag := -1


func setup(p_state: GameState, p_fog: FogView, p_id: int) -> void:
	st = p_state
	fog = p_fog
	my_id = p_id
	var g := Defs.GRID
	_land.resize(g * g * 3)
	_data.resize(g * g * 3)
	_img = Image.create_from_data(g, g, false, Image.FORMAT_RGB8, _data)
	_tex = ImageTexture.create_from_image(_img)
	custom_minimum_size = Vector2(216, 216)
	_paint_base()


func _paint_base() -> void:
	var g := Defs.GRID
	for cell in g * g:
		var p := WorldMap.cell_center(cell)
		var c := Color(0.36, 0.5, 0.26)
		var kind := st.map.cells[cell]
		if WorldMap.road_mask(p.x, p.z) > 0.4:
			c = Color(0.6, 0.5, 0.36)
		if kind == WorldMap.WATER:
			c = Color(0.2, 0.42, 0.55)
		elif kind == WorldMap.FORD:
			c = Color(0.45, 0.6, 0.6)
		elif kind == WorldMap.ROCK:
			c = Color(0.42, 0.4, 0.38)
		if maxf(absf(p.x), absf(p.z)) < 24.0:
			c = Color(0.52, 0.5, 0.46)
		_land[cell * 3] = int(c.r * 255)
		_land[cell * 3 + 1] = int(c.g * 255)
		_land[cell * 3 + 2] = int(c.b * 255)
	_resources_dirty = true


## В клетке могут быть два дерева. При рубке проявится второе, а после
## последнего — прежняя дорога или поляна. Не пересчитываем расстояние до дорог.
func resources_changed() -> void:
	_resources_dirty = true


func _paint_resources() -> void:
	_resources_dirty = false
	_base = _land.duplicate()
	for n in st.nodes:
		if n.left <= 0:
			continue
		var cell := WorldMap.cell_of(n.pos.x, n.pos.z)
		var c := Color(0.2, 0.36, 0.2)
		if n.kind == "rock":
			continue
		if n.kind == "stone":
			c = Color(0.78, 0.78, 0.76)
		elif n.kind == "iron":
			c = Color(0.85, 0.5, 0.3)
		elif n.kind == "crystal":
			c = Color(0.4, 0.95, 1.0)
		elif n.kind == "izba" or n.kind == "shed" or n.kind == "barn" or n.kind == "cottage" or n.kind == "smokehouse" or n.kind == "granary":
			c = Color(0.62, 0.48, 0.32)
		_base[cell * 3] = int(c.r * 255)
		_base[cell * 3 + 1] = int(c.g * 255)
		_base[cell * 3 + 2] = int(c.b * 255)


## Сначала обнажаем прежние клетки (в том числе при выборе второй
## площадки вышки), затем наносим целые строения на текущих местах.
func _paint_buildings() -> void:
	if _resources_dirty:
		_paint_resources()
	_data = _base.duplicate()
	for s in st.structs:
		var c: Color
		if s.blocks and s.alive():
			c = Color(0.86, 0.84, 0.78) if s.kind != "sanctuary" else Color(0.4, 0.9, 1.0)
		elif s.kind == "quarry":
			c = Color(0.68, 0.66, 0.6)
		elif s.kind == "mine":
			c = Color(0.62, 0.38, 0.24)
		else:
			continue
		for cell in s.cells:
			_data[cell * 3] = int(c.r * 255)
			_data[cell * 3 + 1] = int(c.g * 255)
			_data[cell * 3 + 2] = int(c.b * 255)


## На миникарте клетка занимает чуть больше пикселя. Сначала ставим
## знаки в самых глубоких местах, чтобы склон не закрыл центр ямы.
func _paint_craters() -> void:
	_crater_marks.clear()
	var pits: Array[Vector2] = []
	for cell: int in st.map.crater_cost:
		if not fog.known_cell(cell):
			continue
		var blocked := st.map.crater_blocks(cell)
		if not blocked and (not st.hero_can_enter(cell) or st.node_blocks(cell)):
			continue
		var c := Color("4c2c22") if blocked else Color("be7837")
		_data[cell * 3] = c.r8
		_data[cell * 3 + 1] = c.g8
		_data[cell * 3 + 2] = c.b8
		var p := WorldMap.cell_center(cell)
		# Сортируем по убыванию глубины, при равной глубине — по номеру клетки.
		pits.append(Vector2(-st.map.dug_at(p.x, p.z), cell))
	pits.sort()
	for pit in pits:
		var cell := int(pit.y)
		_mark_crater(WorldMap.cell_center(cell), st.map.crater_blocks(cell))


func _mark_crater(p: Vector3, blocked: bool) -> void:
	# 16 м на карте в 216 точек — 9 пикселей, чуть больше диаметра знака.
	for other in _crater_marks:
		if p.distance_squared_to(other) < 16.0 * 16.0:
			return
	_crater_marks[p] = blocked


func _draw_craters() -> void:
	for p in _crater_marks:
		var at := _to_map(p)
		var blocked: bool = _crater_marks[p]
		var ink := Color("ff947c") if blocked else Color("ffcb62")
		if not fog.seen(p.x, p.z):
			ink = ink.darkened(0.38)
		if blocked:
			draw_circle(at, 4.2, OUTLINE, true, -1.0, true)
			draw_line(at - Vector2(2, 2), at + Vector2(2, 2), ink, 1.6, true)
			draw_line(at - Vector2(2, -2), at + Vector2(2, -2), ink, 1.6, true)
		else:
			draw_rect(Rect2(at - Vector2(3.5, 2), Vector2(7, 4)), OUTLINE)
			draw_rect(Rect2(at - Vector2(2.5, 1), Vector2(5, 2)), ink)


func _process(dt: float) -> void:
	_wait -= dt
	if _wait <= 0.0 and fog != null:
		_wait = 0.4
		_paint_buildings()
		var g := Defs.GRID
		_paint_craters()
		fog.shade_minimap(_data)
		_img.set_data(g, g, false, Image.FORMAT_RGB8, _data)
		_tex.update(_img)
	queue_redraw()


func _to_map(p: Vector3) -> Vector2:
	return Vector2((p.x + Defs.HALF) / (Defs.HALF * 2.0), (p.z + Defs.HALF) / (Defs.HALF * 2.0)) * size


func marks_loot(bag: GameState.Bag) -> bool:
	return bag != null and bag.kind == "" and fog != null and fog.known(bag.pos.x, bag.pos.z)


## Один и тот же знак у строки груза и в точке потери на карте.
static func draw_bag_icon(canvas: CanvasItem, center: Vector2, seen: bool) -> void:
	var edge := Color("302014")
	var cloth := Color("ffca64") if seen else Color("b6935b")
	canvas.draw_circle(center, 5.5, edge, true, -1.0, true)
	canvas.draw_rect(Rect2(center + Vector2(-4, -9), Vector2(8, 5)), edge)
	canvas.draw_rect(Rect2(center + Vector2(-3, -8), Vector2(6, 2)), cloth)
	canvas.draw_circle(center, 4.0, cloth, true, -1.0, true)


func _draw_loot_bag(bag: GameState.Bag, pulse: float) -> void:
	var at := _to_map(bag.pos)
	# В точке падения ещё может лежать герой. Выносим значок за его кружок.
	var center := at + Vector2(0, -13 if at.y >= 26 else 16)
	center.x = clampf(center.x, 11.0, size.x - 11.0)
	var seen := fog.seen(bag.pos.x, bag.pos.z)
	draw_line(at, center, Color("302014"), 2.0, true)
	if bag.id == highlighted_bag:
		draw_arc(center + Vector2.UP * 1.5, 9.0 * pulse, 0, TAU, 24,
				Color("fff1ac") if seen else Color("c9ac76"), 1.5, true)
	draw_bag_icon(self, center, seen)


## В scout, wave и flank приходят индексы баз. У старых точек SPAWNS
## два северных входа, а у Некрополиса одни ворота на севере.
static func gate_side(lane: int) -> String:
	var gate: Vector3 = Defs.BASES[lane]["gate"]
	if absf(gate.x) > absf(gate.z):
		return "с запада" if gate.x < 0.0 else "с востока"
	return "с севера" if gate.z < 0.0 else "с юга"


func _draw_gates(pulse: float) -> void:
	var night := st.is_night()
	var dirs := st.wave_dirs if night else scout_dirs
	var mid := size * 0.5
	for d in dirs:
		var lane := int(d)
		if lane < 0 or lane >= Defs.BASES.size():
			continue
		var gate := _to_map(Defs.BASES[lane]["gate"])
		if not night:
			_draw_dir_arrow(gate, mid - gate, pulse)
		elif lane == st.flank_dir and st.flank_left > 0.0 and st.over == "":
			# При предупреждении резерв уже добавлен в wave_dirs. Красный
			# кружок заменит предупреждение только после выхода резерва.
			draw_circle(gate, 13.0 * pulse, Color("471a12e0"))
			draw_arc(gate, 13.0 * pulse, 0, TAU, 28, Color("ffac4a"), 1.5, true)
			_draw_dir_arrow(gate, mid - gate, pulse, Color("ffdb88"))
		else:
			draw_circle(gate, 6.0 * pulse, Color(1.0, 0.2, 0.15, 0.85))


## Это чертёж поверх тумана. Круги относятся только к выбранному месту:
## на карте в 216 точек между огнём лучника и обзором чуть больше двух пикселей.
func _draw_ranges() -> void:
	var scale_m := size.x / (2.0 * Defs.HALF)
	var center: Vector2
	var reach: float
	if weapon_kind != "":
		center = _to_map(weapon_pos)
		reach = st.weapon_range(weapon_kind) * scale_m
	elif road_post != null or not watch_points.is_empty():
		center = _to_map(road_post.pos if road_post != null else watch_points[watch_index])
		reach = float(Defs.SOLDIERS.archer.range) * scale_m
		var sight := (Defs.WATCH_BOW_SIGHT if road_post != null else Defs.WATCH_SIGHT) * scale_m
		for i in 12:
			var start := TAU * i / 12.0
			var end := start + TAU / 20.0
			draw_arc(center, sight, start, end, 5, OUTLINE, 3.0, true)
			draw_arc(center, sight, start, end, 5, SIGHT, 1.6, true)
		if road_post != null:
			_draw_watch_road(road_post.pos)
			return
		if preview_road:
			_draw_watch_road(watch_points[watch_index])
	else:
		return
	draw_circle(center, reach, Color(FIRE, 0.13))
	draw_arc(center, reach, 0, TAU, 64, OUTLINE, 3.4, true)
	draw_arc(center, reach, 0, TAU, 64, FIRE, 1.8, true)


## Самострел стреляет только вдоль одной дороги. Запоминаем её клетки,
## а разведанность сверяем всякий раз, в том числе до покупки улучшения.
func _draw_watch_road(pos: Vector3) -> void:
	if _post_at != pos:
		_post_at = pos
		# Для непостроенной вышки её настоящая позиция ещё всегда А.
		# Временная вышка нужна только для проверки тех же клеток на месте Б.
		var post := GameState.Struct.new()
		post.kind = "watchtower"
		post.pos = pos
		_road_cells.clear()
		var span := ceili(Defs.WATCH_BOW_RANGE / Defs.CELL)
		for z in range(-span, span + 1):
			for x in range(-span, span + 1):
				var offset := Vector2(x, z) * Defs.CELL
				if offset.length() > Defs.WATCH_BOW_RANGE:
					continue
				var at := Vector2(_post_at.x, _post_at.z) + offset
				if st.on_watch_road(post, at.x, at.y):
					_road_cells.append(WorldMap.cell_of(at.x, at.y))
	var step := size / float(Defs.GRID)
	for cell in _road_cells:
		if fog.known_cell(cell):
			var at := Vector2(cell % Defs.GRID, floorf(float(cell) / Defs.GRID)) * step
			draw_rect(Rect2(at, step), FIRE)


func _draw_watch_points() -> void:
	# Сами точки могут быть ближе диаметра значка героя. Буквы выносим в разные стороны.
	for i in watch_points.size():
		var at := _to_map(watch_points[i])
		var dir := Vector2.RIGHT
		if watch_points.size() == 2:
			dir = (at - _to_map(watch_points[1 - i])).normalized()
		var badge := at + dir * 30.0
		var selected := i == watch_index
		var ink := FIRE if selected else Color("e3e3df")
		draw_line(at, badge, OUTLINE, 3.6, true)
		draw_line(at, badge, ink, 1.6, true)
		draw_circle(at, 4.0, OUTLINE)
		draw_circle(at, 2.8, ink, selected, -1.0 if selected else 1.4, true)
		draw_circle(badge, 11.0, OUTLINE)
		draw_circle(badge, 9.0, ink, selected, -1.0 if selected else 1.5, true)
		draw_string(ThemeDB.fallback_font, badge + Vector2(-9, 5), WATCH_LABELS[i],
				HORIZONTAL_ALIGNMENT_CENTER, 18, 15, OUTLINE if selected else ink)


func _draw_dead_zone() -> void:
	var low := float(Defs.WEAPONS[weapon_kind].get("min", 0.0))
	if low <= 0.0:
		return
	# У катапульты всего 5,6 пикселя. Под меткой героя граница потерялась бы.
	var center := _to_map(weapon_pos)
	var radius := low * size.x / (2.0 * Defs.HALF)
	draw_circle(center, radius, Color("e3352138"))
	draw_arc(center, radius, 0, TAU, 24, OUTLINE, 3.6, true)
	draw_arc(center, radius, 0, TAU, 24, Color("ff785f"), 2.0, true)


## Красная стрелка на каждого живого участника штурма, пока остаток 1–4.
## Туман не проверяем: иначе метку на карте не найти.
func _draw_wave_tail(pulse: float) -> void:
	if st == null or not st.is_night() or st.wave_left < 1 or st.wave_left > 4:
		return
	var mid: Vector2 = size * 0.5
	for item in st.enemies.values():
		var foe: GameState.Enemy = item
		if not foe.alive or foe.camp >= 0:
			continue
		var at: Vector2 = _to_map(foe.pos)
		# от замка наружу — где стоит тело, а не точка выхода волны
		_draw_dir_arrow(at, at - mid, pulse)


func _draw_dir_arrow(at: Vector2, dir: Vector2, pulse: float, color: Color = Color(1.0, 0.22, 0.14, 0.9)) -> void:
	if dir.length() < 0.01:
		dir = Vector2(0.0, -1.0)
	dir = dir.normalized()
	var shape: PackedVector2Array = [
		Vector2(-7, -3), Vector2(2, -3), Vector2(2, -6), Vector2(9, 0),
		Vector2(2, 6), Vector2(2, 3), Vector2(-7, 3)]
	draw_set_transform(at, dir.angle(), Vector2.ONE * pulse)
	draw_colored_polygon(shape, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw() -> void:
	if _tex == null:
		return
	draw_rect(Rect2(Vector2(-3, -3), size + Vector2(6, 6)), Color(0.07, 0.06, 0.05, 0.9))
	draw_texture_rect(_tex, Rect2(Vector2.ZERO, size), false)
	_draw_craters()
	_draw_ranges()
	var t := Time.get_ticks_msec() * 0.001
	var pulse := 1.0 + 0.12 * sin(t * 5.0)
	_draw_gates(pulse)
	if not st.is_night():
		for tag: Dictionary in st.bell_tags.values():
			if tag.rest or tag.day != st.day:
				continue
			var p: Vector3 = tag.pos if tag.carrier == 0 else st.bell_point()
			if p.is_finite() and fog.known(p.x, p.z):
				draw_arc(_to_map(p), 5.0 * pulse, 0, TAU, 16, Color("ffca52"), 2.0, true)
	for s in st.structs:
		if s.kind == "watchtower" and s.built and fog.known(s.pos.x, s.pos.z):
			if s.alive():
				draw_circle(_to_map(s.pos), 3.0, Color(0.95, 0.85, 0.4))
			else:
				draw_arc(_to_map(s.pos), 3.0, 0, TAU, 12, CastlePlan.BAD, 1.5, true)
		elif s.kind == "quarry":
			var q := Color(0.9, 0.88, 0.8) if s.built else Color(0.72, 0.7, 0.64)
			draw_circle(_to_map(s.pos), 5.2, Color(0.32, 0.3, 0.28))
			draw_circle(_to_map(s.pos), 3.4, q)
		elif s.kind == "mine":
			var ore := Color(0.9, 0.55, 0.32) if s.built else Color(0.62, 0.4, 0.26)
			draw_circle(_to_map(s.pos), 5.2, Color(0.28, 0.16, 0.1))
			draw_circle(_to_map(s.pos), 3.4, ore)
	for e in st.enemies.values():
		var enemy: GameState.Enemy = e
		if not enemy.alive or not fog.known(enemy.pos.x, enemy.pos.z):
			continue
		if fog.seen(enemy.pos.x, enemy.pos.z):
			draw_circle(_to_map(enemy.pos), 2.0, Color(1.0, 0.25, 0.2))
		else:
			draw_circle(_to_map(enemy.pos), 1.6, Color(0.48, 0.32, 0.3))
	for u in st.soldiers.values():
		var soldier: GameState.Soldier = u
		if not soldier.alive or soldier.hidden:
			continue
		if soldier.kind == "worker":
			draw_circle(_to_map(soldier.pos), 1.35, Color(0.82, 0.91, 1.0))
		else:
			draw_circle(_to_map(soldier.pos), 2.2, Color(0.35, 0.6, 1.0))
	for id in st.bags:
		var bag: GameState.Bag = st.bags[id]
		if bag.kind == "crystal":
			draw_circle(_to_map(bag.pos), 1.4, Defs.RES_COLOR["crystal"])
		elif marks_loot(bag):
			_draw_loot_bag(bag, pulse)
	if plan != null:
		for wall in plan.urgent:
			var spot := _to_map(wall.pos)
			draw_circle(spot, 4.0, Color("502119"))
			draw_arc(spot, 4.0, 0, TAU, 16, CastlePlan.BAD, 2.0, true)
	if plan != null and plan.goal_position().is_finite():
		var at := _to_map(plan.goal_position())
		draw_arc(at, 7.0, 0, TAU, 20, Color("342719"), 4.0, true)
		draw_arc(at, 7.0, 0, TAU, 20, CastlePlan.GOLD, 2.0, true)
	_draw_watch_points()
	for h in st.heroes.values():
		var hero: GameState.Hero = h
		var col := Color(0.35, 0.6, 1.0) if hero.slot == 0 else Color(1.0, 0.4, 0.35)
		draw_circle(_to_map(hero.pos), 5.0, Color(0.05, 0.05, 0.05))
		draw_circle(_to_map(hero.pos), 3.6, col if hero.alive else Color(0.5, 0.5, 0.5))
	if weapon_kind != "":
		_draw_dead_zone()
	# поверх точек: в тумане кружка нет, стрелку иначе не найти
	_draw_wave_tail(pulse)
