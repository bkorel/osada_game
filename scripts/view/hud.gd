class_name Hud
extends CanvasLayer
## Интерфейс: ресурсы, сутки, здоровье героя и камня души, подсказки, мини-карта, состав своих, итог партии.

signal restart_pressed
signal weapon_chosen(kind: String, tower_id: int)
signal choice_closed
signal growth_requested(cmd: Array)
signal spell_requested
signal army_requested(cmd: Array)

var _depot_marks: Control
var _depot_panel: PanelContainer
var _depot_title: Label
var _depot_hint: Label
var depot_focus := Vector3.ZERO
var _choice: PanelContainer
var _tower: GameState.Struct
var _weapons: Dictionary[String, Button] = {}

const INK := Color(0.96, 0.92, 0.82)
const DIM := Color(0.74, 0.7, 0.62)
const _RELOAD_Y := 16.0

const ArmyPanel := preload("res://scripts/view/army_panel.gd")
const HeroPanel := preload("res://scripts/view/hero_panel.gd")
const AbilityBar := preload("res://scripts/view/ability_bar.gd")
const TouchControls := preload("res://scripts/view/touch_controls.gd")
const PrimaryWeaponButton := preload("res://scripts/view/primary_weapon_button.gd")
const BATTLE_HELP := "ЛКМ / P — %s · ПКМ / O — выстрел · V — оружие · Пробел — рывок"
const HELP := "WASD — идти · " + BATTLE_HELP + " · Q — рог · Колесо / − / = — масштаб"

var abilities: AbilityBar
var primary_button: PrimaryWeaponButton
var touch: TouchControls
var ranged_primary := false
var gather_dir := Vector3.ZERO
var shoot_only := false
var _gather_mark: Control
var crossbow_cursor := Vector2.INF
var _crossbow_mark: Control
var _crossbow_label: Label
var _weapon_help: String
var _battle_help: String
var hero_rects: Array[Rect2] = []
var _fog: FogView
var in_close_combat: Callable
var _gear: HeroPanel
var _army: ArmyPanel
var _panels: Array[Control] = []
var st: GameState
var my_id := 1
var minimap: Minimap
var _wave_arrows: WaveArrows
var _goal_flag := Node2D.new()
var _repair_mark := Node2D.new()
var _repair_target: GameState.Struct
var _roster: Roster


class WaveArrows:
	extends Control
	## Красные выпуклые стрелки у границы экрана на остаток волны.
	## Порог — ночь и wave_left от 1 до 4: в счётчике живые вместе с очередью
	## выхода, поэтому первые тела в начале ночи стрелок не получают.
	## Стрелка у каждого живого с camp < 0, который не явно в кадре.
	## Волки (camp >= 0) без стрелки. Слой читает GameState и ничего не меняет.
	var st: GameState
	var t := 0.0

	func _ready() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(dt: float) -> void:
		t += dt
		queue_redraw()

	func _draw() -> void:
		if st == null or not st.is_night() or st.wave_left < 1 or st.wave_left > 4:
			return
		var cam := get_viewport().get_camera_3d()
		if cam == null or size.x < 2.0 or size.y < 2.0:
			return
		var center := size * 0.5
		# Стрелка сидит у кромки. «Явно в кадре» глубже: полоса в 60px принимала
		# центр у самого края за уже видимый, и стрелки не было.
		var edge := 60.0
		var pad := Vector2(maxf(120.0, size.x * 0.08), maxf(110.0, size.y * 0.12))
		var pulse := 1.0 + 0.18 * sin(t * 5.0)
		var view := get_viewport().get_visible_rect().size
		for item in st.enemies.values():
			var foe: GameState.Enemy = item
			if not foe.alive or foe.camp >= 0:
				continue
			var dir := Vector2.ZERO
			if cam.is_position_behind(foe.pos):
				var cp: Vector3 = cam.global_transform.affine_inverse() * foe.pos
				dir = -Vector2(cp.x, -cp.y)
			else:
				var sp := _on_frame(cam.unproject_position(foe.pos), view)
				var deep := sp.x > pad.x and sp.x < size.x - pad.x and sp.y > pad.y and sp.y < size.y - pad.y
				# Вне конуса проекция иногда ложится в центр кадра — это не «уже виден».
				if deep and cam.is_position_in_frustum(foe.pos):
					continue
				if deep:
					var cp: Vector3 = cam.global_transform.affine_inverse() * foe.pos
					dir = -Vector2(cp.x, -cp.y)
				else:
					dir = sp - center
			if dir.length() < 1.0:
				dir = Vector2(0.0, -1.0)
			dir = dir.normalized()
			# точка на границе экрана по лучу из центра
			var kx := ((size.x * 0.5 - edge) / absf(dir.x)) if absf(dir.x) > 0.001 else INF
			var ky := ((size.y * 0.5 - edge) / absf(dir.y)) if absf(dir.y) > 0.001 else INF
			_draw_arrow(center + dir * minf(kx, ky), dir.angle(), pulse)

	## unproject живёт в прямоугольнике вьюпорта. Если он уже контрола,
	## сравнение с size принимает кромку картинки за середину кадра.
	func _on_frame(sp: Vector2, view: Vector2) -> Vector2:
		if view.x > 1.0 and view.y > 1.0 and (absf(view.x - size.x) > 1.0 or absf(view.y - size.y) > 1.0):
			return Vector2(sp.x / view.x * size.x, sp.y / view.y * size.y)
		return sp

	func _draw_arrow(at: Vector2, angle: float, pulse: float) -> void:
		# выпуклая стрелка, кончик в +X: контур темнее, брюшко светлее
		# выпуклая стрелка с вырезом в хвосте: контур темнее, брюшко светлее
		var shape: PackedVector2Array = [
			Vector2(-26, -4), Vector2(-12, -10), Vector2(0, -13), Vector2(8, -10),
			Vector2(30, 0),
			Vector2(8, 10), Vector2(0, 13), Vector2(-12, 10),
			Vector2(-26, 4), Vector2(-17, 0)]
		var fill: PackedVector2Array = [
			Vector2(-20, -3), Vector2(-10, -7), Vector2(-1, -9), Vector2(7, -7),
			Vector2(22, 0),
			Vector2(7, 7), Vector2(-1, 9), Vector2(-10, 7),
			Vector2(-20, 3), Vector2(-13, 0)]
		draw_set_transform(at, angle, Vector2.ONE * pulse)
		draw_colored_polygon(shape, Color(0.45, 0.02, 0.02, 0.92))
		draw_colored_polygon(fill, Color(0.95, 0.16, 0.1, 0.9))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


class Roster:
	extends Control
	## Состав своих под миникартой: знак роли и короткая строка, не абзац.
	## Для войска показываем заказ, у работяг остаётся предел хижины.
	## Под квотами отдельных ролей — общая сводка по местам службы лучников и стрелков.
	## Ярус в вид не копируется. Круг подготовки у постройки рисует она сама.
	const GAP_BELOW_MAP := 10.0
	const PANEL_TOP := 244.0
	const PAD_X := 14.0
	const PAD_Y := 9.0
	const ROW := 30.0
	const EXTRA_LINE := 18.0
	const PANEL_W := 292.0
	const COMPACT_W := 348.0
	const COMPACT_ROW := 23.0
	const COLUMNS := 3
	const BATTLE_W := 216.0
	const BATTLE_COLUMNS := 4
	const HOVER_DELAY := 0.2
	const FADED_ALPHA := 0.22
	const ICON := 22.0
	const TEXT_X := PAD_X + ICON + 8.0
	## Справа ромб «готовят»: текст до него не доезжает.
	const TEXT_RIGHT := PAD_X + 18.0
	const INK := Color(0.96, 0.92, 0.82)
	const STEEL := Color(0.82, 0.87, 0.93)
	const STEEL_EDGE := Color(0.26, 0.32, 0.4)
	const GOLD := Color(0.96, 0.78, 0.32)
	const GOLD_EDGE := Color(0.46, 0.28, 0.05)
	const WOOD := Color(0.74, 0.52, 0.28)
	const WOOD_EDGE := Color(0.32, 0.16, 0.06)
	const IRON := Color(0.78, 0.8, 0.84)
	const IRON_EDGE := Color(0.24, 0.26, 0.3)

	var st: GameState
	var _box: StyleBoxFlat
	var _show: Array = []
	var _compact := false
	var _battle := false
	var _hover_time := 0.0
	var _overlap_left := 0.0
	var _order := ""
	var _archers := PackedStringArray()
	var _choices := 0
	var touch := false
	var inset := Vector2.ZERO
	var _t := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_box = StyleBoxFlat.new()
		_box.bg_color = Color(0.09, 0.08, 0.07, 0.78)
		_box.border_color = Color(0.55, 0.44, 0.26, 0.9)
		_box.set_border_width_all(1)
		_box.set_corner_radius_all(8)

	func _process(dt: float) -> void:
		_t += dt
		if st == null:
			visible = false
			return
		_layout(get_viewport_rect().size.y, get_global_mouse_position(), dt)
		queue_redraw()

	func _layout(screen_height: float, mouse: Vector2, dt: float) -> void:
		# Проверяем текущую рамку: после раскрытия можно вести мышь по всему списку.
		# Короткое пересечение прицелом не должно раскрывать панель.
		if visible and st.is_night() and get_global_rect().has_point(mouse):
			_hover_time += dt
		else:
			_hover_time = 0.0
		_choices = st.specialty_points() if st.phase == "day" and st.over == "" else 0
		# Приказ действует до рассвета, даже если последнего лучника уже убили.
		_order = "Приказ · " + CastlePlan.SIDES[st.bow_side] if st.bow_side >= 0 else ""
		_show = _collect()
		var header := (int(_choices > 0) + int(not _order.is_empty())) * COMPACT_ROW
		visible = not _show.is_empty() or header > 0
		var h := PAD_Y * 2.0 + header
		for row: Dictionary in _show:
			h += _row_span(row.lines)
		# У двух ролей свои квоты, а места службы считаются вместе.
		var shared := not _archers.is_empty() and "longbow" in st.specialties
		if shared:
			h += _row_span(_archers)
		# На низком экране под списком должны помещаться приёмы и мастерство.
		_battle = touch or (st.is_night() and st.over == "" and _hover_time < HOVER_DELAY)
		_compact = _battle or PANEL_TOP + h + 220.0 > screen_height
		var width := PANEL_W
		if _compact:
			width = BATTLE_W if _battle else COMPACT_W
			var columns := BATTLE_COLUMNS if _battle else COLUMNS
			h = 10.0 + header + ceilf(float(_show.size()) / columns) * COMPACT_ROW
			if not _battle:
				h += 20.0 * _archers.size()
			elif not _archers.is_empty():
				h += COMPACT_ROW
		elif shared:
			_show.append({"kind": "archer", "lines": _archers, "training": false})
		offset_left = -20.0 - inset.x - width
		offset_right = -20.0 - inset.x
		offset_top = PANEL_TOP + inset.y
		offset_bottom = offset_top + h
		_update_opacity(dt)

	func mark_enemy_overlap() -> void:
		# При тряске камеры или шаге врага у края строки подложка не мигает.
		_overlap_left = 0.18

	func _update_opacity(dt: float) -> void:
		if not visible or not _battle:
			_overlap_left = 0.0
			self_modulate.a = 1.0
			return
		var fade := _overlap_left > 0.0
		var target := FADED_ALPHA if fade else 1.0
		var alpha := move_toward(self_modulate.a, target, dt * (7.0 if fade else 4.0))
		# Быстрый проход прицела не высветляет строку, к раскрытию контраст уже полный.
		self_modulate.a = maxf(alpha, smoothstep(0.0, HOVER_DELAY, _hover_time))
		_overlap_left = maxf(0.0, _overlap_left - dt)

	func _draw() -> void:
		if _box == null or size.x < 2.0:
			return
		_box.draw(get_canvas_item(), Rect2(Vector2.ZERO, size))
		var font: Font = ThemeDB.fallback_font
		var y := 5.0 if _compact else PAD_Y
		if _choices > 0:
			var hint := "Специализации  +%d   ·   E у казармы" % _choices
			draw_string(font, Vector2(0, y + 17), hint, HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, GOLD)
			y += COMPACT_ROW
		if not _order.is_empty():
			_icon_archer(Vector2(17, y + COMPACT_ROW * 0.5))
			draw_string(font, Vector2(33, y + 17), _order, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, GOLD)
			y += COMPACT_ROW
		if _compact:
			_draw_compact(font, y)
			return
		var font_size := 16
		var text_h := font.get_height(font_size)
		var ascent := font.get_ascent(font_size)
		for i in _show.size():
			var row: Dictionary = _show[i]
			var lines := PackedStringArray(row["lines"])
			var span := _row_span(lines)
			var mid := y + span * 0.5
			_draw_role(String(row["kind"]), Vector2(PAD_X + ICON * 0.5, mid))
			var block := text_h * float(lines.size())
			var top := mid - block * 0.5
			for j in lines.size():
				var baseline := top + float(j) * text_h + ascent
				draw_string(font, Vector2(TEXT_X, baseline), lines[j], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, INK)
			if bool(row["training"]):
				var pulse := 1.0 + 0.16 * sin(_t * 5.0)
				_draw_mark(Vector2(size.x - PAD_X - 2.0, mid), pulse)
			y += span

	func _draw_compact(font: Font, y: float) -> void:
		var columns := BATTLE_COLUMNS if _battle else COLUMNS
		var width := size.x / columns
		for i in _show.size():
			var row: Dictionary = _show[i]
			var x := float(i % columns) * width
			var mid := y + COMPACT_ROW * 0.5
			_draw_role(row.kind, Vector2(x + 17, mid))
			var line := str(row.n) if _battle else "%d / %d" % [row.n, row.cap]
			draw_string(font, Vector2(x + 30, mid + 5), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, INK)
			if not _battle and row.training:
				_draw_mark(Vector2(x + width - 10, mid), 1.0 + 0.16 * sin(_t * 5.0))
			if i % columns == columns - 1 or i == _show.size() - 1:
				y += COMPACT_ROW
		if _battle and not _archers.is_empty():
			_icon_archer(Vector2(17, y + COMPACT_ROW * 0.5))
			draw_string(font, Vector2(33, y + 17), _bow_status(), HORIZONTAL_ALIGNMENT_LEFT, size.x - 38, 14, INK)
		elif not _archers.is_empty():
			_icon_archer(Vector2(17, y + 10 * _archers.size()))
			for line in _archers:
				draw_string(font, Vector2(33, y + 15), line, HORIZONTAL_ALIGNMENT_LEFT, size.x - 38, 14, INK)
				y += 20.0

	## Строка есть, если постройка роли стоит или кто-то этой роли жив.
	## Порядок — ключи Defs.SOLDIERS, чтобы новый вид сам попал в список.
	func _collect() -> Array:
		var out: Array = []
		var orders := {}
		for row: Dictionary in st.army_roster():
			orders[row.kind] = row
		var yards := _yards_by_kind()
		var caps: Dictionary = st.roster_caps()
		_archers.clear()
		var rings := {}
		var kinds: Array = Defs.SOLDIERS.keys()
		for key in kinds:
			var kind := String(key)
			var yard: GameState.Struct = yards.get(kind) as GameState.Struct
			var order: Dictionary = orders.get(kind, {})
			if kind in Defs.SPECIALTY_ROLES and order.is_empty():
				continue
			var n := int(order.get("alive", 0))
			if kind == "worker" and yard != null:
				n = st.soldiers_alive(yard.id)
			var stands := yard != null and yard.alive()
			if not stands and n <= 0:
				continue
			var cap := 0
			var training := false
			if yard != null:
				cap = st.train_cap(yard) if order.is_empty() else int(order.quota)
				# Отметка только у роли, чей таймер train уже сдвинулся.
				# Доля ноль — срок не начался; круг на земле при этом не трогаем.
				if not rings.has(yard.id):
					rings[yard.id] = st.train_ring(yard)
				var ring: Dictionary = rings[yard.id]
				training = (not ring.is_empty()) and String(ring.get("kind", "")) == kind and float(ring.get("frac", 0.0)) > 0.0
			var format := "%d из %d" if order.is_empty() else "%d в строю · квота %d"
			var lines := PackedStringArray([format % [n, cap]])
			# После потери казармы в строю могут остаться только стрелки.
			if kind in ["archer", "longbow"] and _archers.is_empty():
				_archers = _archer_lines(caps)
				if "longbow" not in st.specialties:
					lines = _archers
			out.append({"kind": kind, "n": n, "cap": cap, "training": training, "lines": lines})
		return out

	func _row_span(lines: PackedStringArray) -> float:
		if lines.size() <= 1:
			return ROW
		return ROW + EXTRA_LINE * float(lines.size() - 1)

	func _bow_status() -> String:
		return "Готовы %d · Целей %d" % [st.bow_status.x, st.bow_status.y]

	## Разделяем бойцов у стены и тех, кто закреплён за постом.
	func _archer_lines(caps: Dictionary) -> PackedStringArray:
		var lines := PackedStringArray()
		if "longbow" in st.specialties:
			lines.append("Лучники и стрелки")
		lines.append("На земле %d · На стене %d" % [caps.archer_free, caps.archer_wall])
		var posts := "Орудия %d" % caps.archer_gun
		if st.has_building("watchtower"):
			posts += " · Вышки %d" % caps.archer_tower
		lines.append(posts)
		if caps.archer_climbing > 0:
			lines.append("На лестнице %d" % caps.archer_climbing)
		lines.append(_bow_status())
		return lines

	## Живая постройка важнее руин: предел и таймер читаем у той, что стоит.
	func _yards_by_kind() -> Dictionary:
		var by_kind := {}
		for s: GameState.Struct in st.structs:
			var info: Dictionary = Defs.STRUCT.get(s.kind, {})
			if not info.has("train"):
				continue
			var roster: Array = info["train"] + info.get("specialties", [])
			for key in roster:
				var kind := String(key)
				var prev: GameState.Struct = by_kind.get(kind) as GameState.Struct
				if prev == null or (not prev.alive() and s.alive()):
					by_kind[kind] = s
		return by_kind

	func _draw_role(kind: String, at: Vector2) -> void:
		match kind:
			"swordsman":
				_icon_sword(at, STEEL, STEEL_EDGE)
			"commander":
				_icon_commander(at)
			"archer":
				_icon_archer(at)
			"worker":
				_icon_worker(at)
			"doctor":
				_icon_doctor(at)
			"mage":
				_icon_mage(at)
			"musketeer":
				_icon_musket(at)
			"griffin":
				_icon_griffin(at)
			"guardian":
				_icon_guardian(at)
			"greatsword":
				_icon_greatsword(at)
			"longbow":
				_icon_longbow(at)
			_:
				_glyph(at, PackedVector2Array([Vector2(0, -8), Vector2(7, -2), Vector2(7, 5), Vector2(0, 9), Vector2(-7, 5), Vector2(-7, -2)]), INK, STEEL_EDGE)

	## Контур темнее, заливка светлее — как у стрелок волны, только без их красного.
	func _glyph(at: Vector2, shape: PackedVector2Array, fill: Color, edge: Color, spin: float = 0.0) -> void:
		draw_set_transform(at, spin, Vector2(1.14, 1.14))
		draw_colored_polygon(shape, edge)
		draw_set_transform(at, spin, Vector2.ONE)
		draw_colored_polygon(shape, fill)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _icon_sword(at: Vector2, fill: Color, edge: Color) -> void:
		_glyph(at, PackedVector2Array([Vector2(-1.5, 3.6), Vector2(1.5, 3.6), Vector2(1.5, 8.4), Vector2(-1.5, 8.4)]), WOOD, WOOD_EDGE)
		_glyph(at, PackedVector2Array([Vector2(0, -9), Vector2(2.3, -5.2), Vector2(2.3, 2.2), Vector2(-2.3, 2.2), Vector2(-2.3, -5.2)]), fill, edge)
		_glyph(at, PackedVector2Array([Vector2(-6.6, 1.6), Vector2(6.6, 1.6), Vector2(6.6, 3.8), Vector2(-6.6, 3.8)]), fill, edge)

	func _icon_commander(at: Vector2) -> void:
		_icon_sword(at, GOLD, GOLD_EDGE)
		# вымпел: командир ведёт отряд, меч у него тот же
		_glyph(at, PackedVector2Array([Vector2(1.8, -8.6), Vector2(8.6, -5.6), Vector2(1.8, -3.2)]), Color(0.4, 0.68, 1.0), Color(0.1, 0.24, 0.48))

	func _icon_archer(at: Vector2) -> void:
		var o := at + Vector2(1.0, 0.0)
		# четыре выпуклых куска дуги, тетива и стрела с вырезом хвоста
		_glyph(o, PackedVector2Array([Vector2(2.0, -8.0), Vector2(-5.5, -4.5), Vector2(-2.8, -3.4), Vector2(3.0, -6.2)]), WOOD, WOOD_EDGE)
		_glyph(o, PackedVector2Array([Vector2(-5.5, -4.5), Vector2(-8.0, 0.0), Vector2(-4.8, 0.0), Vector2(-2.8, -3.4)]), WOOD, WOOD_EDGE)
		_glyph(o, PackedVector2Array([Vector2(-8.0, 0.0), Vector2(-5.5, 4.5), Vector2(-2.8, 3.4), Vector2(-4.8, 0.0)]), WOOD, WOOD_EDGE)
		_glyph(o, PackedVector2Array([Vector2(-5.5, 4.5), Vector2(2.0, 8.0), Vector2(3.0, 6.2), Vector2(-2.8, 3.4)]), WOOD, WOOD_EDGE)
		_glyph(o, PackedVector2Array([Vector2(3.3, -6.2), Vector2(4.5, -6.2), Vector2(4.5, 6.2), Vector2(3.3, 6.2)]), Color(0.9, 0.88, 0.78), Color(0.4, 0.36, 0.28))
		var arrow := PackedVector2Array([
			Vector2(-3.6, -1.0), Vector2(-1.2, -2.3), Vector2(0.6, -2.8), Vector2(2.0, -1.8),
			Vector2(5.4, 0),
			Vector2(2.0, 1.8), Vector2(0.6, 2.8), Vector2(-1.2, 2.3),
			Vector2(-3.6, 1.0), Vector2(-2.2, 0)])
		_glyph(o + Vector2(3.9, 0), arrow, Color(0.95, 0.9, 0.7), Color(0.42, 0.28, 0.08), -PI / 2.0)

	func _icon_guardian(at: Vector2) -> void:
		_glyph(at, PackedVector2Array([Vector2(-7, -8), Vector2(7, -8), Vector2(7, 4),
			Vector2(0, 9), Vector2(-7, 4)]), Color("6599db"), GOLD_EDGE)
		draw_line(at + Vector2(0, -8), at + Vector2(0, 8), GOLD, 2.0)
		draw_line(at + Vector2(-7, -4), at + Vector2(7, -4), GOLD, 2.0)

	func _icon_greatsword(at: Vector2) -> void:
		_glyph(at, PackedVector2Array([Vector2(0, -13), Vector2(3, -8), Vector2(3, 4),
			Vector2(-3, 4), Vector2(-3, -8)]), STEEL, STEEL_EDGE, PI / 4.0)
		draw_line(at + Vector2(-3, 3), at + Vector2(-9, 9), WOOD, 3.0)
		draw_line(at + Vector2(-8, -2), at + Vector2(2, 8), GOLD, 2.5)

	func _icon_longbow(at: Vector2) -> void:
		draw_line(at + Vector2(-5, -10), at + Vector2(-5, 10), INK, 1.0)
		draw_arc(at + Vector2(-6, 0), 10.0, -1.5, 1.5, 16, GOLD, 2.5, true)
		draw_line(at + Vector2(-9, 0), at + Vector2(8, 0), INK, 2.0)
		_glyph(at + Vector2(7, 0), PackedVector2Array([Vector2(-2, -4),
			Vector2(4, 0), Vector2(-2, 4)]), STEEL, STEEL_EDGE)

	func _icon_worker(at: Vector2) -> void:
		_glyph(at, PackedVector2Array([Vector2(-1.4, -4.2), Vector2(1.4, -4.2), Vector2(1.4, 8.6), Vector2(-1.4, 8.6)]), WOOD, WOOD_EDGE)
		_glyph(at, PackedVector2Array([Vector2(0.2, -8.4), Vector2(8.2, -5.6), Vector2(8.2, -1.0), Vector2(0.2, -3.2)]), IRON, IRON_EDGE)

	func _icon_doctor(at: Vector2) -> void:
		var fill := Color(0.74, 0.95, 0.8)
		var edge := Color(0.12, 0.38, 0.24)
		_glyph(at, PackedVector2Array([Vector2(-2.4, -8.4), Vector2(2.4, -8.4), Vector2(2.4, 8.4), Vector2(-2.4, 8.4)]), fill, edge)
		_glyph(at, PackedVector2Array([Vector2(-8.4, -2.4), Vector2(8.4, -2.4), Vector2(8.4, 2.4), Vector2(-8.4, 2.4)]), fill, edge)

	func _icon_mage(at: Vector2) -> void:
		var fill := Color(0.74, 0.52, 1.0)
		var edge := Color(0.28, 0.12, 0.48)
		_glyph(at, PackedVector2Array([Vector2(0, -8.6), Vector2(3.0, 0), Vector2(0, 8.6), Vector2(-3.0, 0)]), fill, edge)
		_glyph(at, PackedVector2Array([Vector2(-8.6, 0), Vector2(0, -3.0), Vector2(8.6, 0), Vector2(0, 3.0)]), fill, edge)

	func _icon_musket(at: Vector2) -> void:
		_glyph(at, PackedVector2Array([Vector2(-9.0, -3.2), Vector2(-2.4, -3.2), Vector2(-2.4, 3.8), Vector2(-9.0, 3.8)]), WOOD, WOOD_EDGE)
		_glyph(at, PackedVector2Array([Vector2(-2.8, -1.35), Vector2(9.2, -1.35), Vector2(9.2, 1.35), Vector2(-2.8, 1.35)]), IRON, IRON_EDGE)
		_glyph(at, PackedVector2Array([Vector2(-1.6, -4.6), Vector2(1.8, -4.6), Vector2(1.8, -1.2), Vector2(-1.6, -1.2)]), IRON, IRON_EDGE)

	func _icon_griffin(at: Vector2) -> void:
		var wing := Color(0.93, 0.64, 0.28)
		var edge := Color(0.42, 0.22, 0.06)
		_glyph(at, PackedVector2Array([Vector2(-1.2, -0.4), Vector2(-9.2, -7.2), Vector2(-2.4, 2.6)]), wing, edge)
		_glyph(at, PackedVector2Array([Vector2(1.2, -0.4), Vector2(9.2, -7.2), Vector2(2.4, 2.6)]), wing, edge)
		_glyph(at, PackedVector2Array([Vector2(0, -2.4), Vector2(3.2, 1.6), Vector2(0, 7.4), Vector2(-3.2, 1.6)]), Color(0.9, 0.74, 0.4), edge)
		_glyph(at, PackedVector2Array([Vector2(1.6, -1.6), Vector2(6.4, -3.4), Vector2(2.2, 0.6)]), Color(0.96, 0.86, 0.48), edge)

	## Ромб, не кольцо: круг срока остаётся на земле у постройки.
	func _draw_mark(at: Vector2, pulse: float) -> void:
		var shape := PackedVector2Array([Vector2(0, -4.6), Vector2(4.2, 0), Vector2(0, 4.6), Vector2(-4.2, 0)])
		draw_set_transform(at, 0.0, Vector2.ONE * pulse)
		draw_colored_polygon(shape, Color(0.12, 0.28, 0.52, 0.95))
		draw_set_transform(at, 0.0, Vector2.ONE * pulse * 0.58)
		draw_colored_polygon(shape, Color(0.55, 0.82, 1.0, 0.95))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


const DEPOSIT_FLIGHT := 0.46
const DEPOSIT_GLOW := 0.16
const BAG_HINT_TIME := 6.0
var _res_labels := {}
var _res_dots: Dictionary[String, ColorRect] = {}
var _deposit_t: Dictionary[String, float] = {}
var _harvest: Label
var _carry: Label
var _bag_row := HBoxContainer.new()
var _bag_hint: Label
var _load_stage := 0
var _load_t := 0.0
var _last_bag := -1
var _bag_t := 0.0
var journal := ChronicleBook.new()
var plan: CastlePlan
var _clock: Label
var _sub: Label
var _horn: Label
var _escort_time: Label
var _escort_alert: Label
var _scout_alert: PanelContainer
var _scout_line: Label
var _soul_fill: ColorRect
var _soul_text: Label
var _soul_alert: Label
var _soul_scan := 0.0
var _hp_fill: ColorRect
var _hp_text: Label
var _enchant: Label
var _cds := {}
var _prompts: VBoxContainer
var _toast: Label
var _toast_t := 0.0
var _bell := false
var _dawn: PanelContainer
var _dawn_text: Label
var _dawn_hint: Label
var _dawn_t := 0.0
var _banner: Label
var _banner_sub: Label
var _banner_t := 0.0
var _hurt: ColorRect
var _danger: ColorRect
var _pulse := 0.0
var _play: Control
var _help: Label
var _dead: Label
var _tip: PanelContainer
var _tip_box: VBoxContainer
var _tip_at := Vector2.ZERO
var _tip_target: GameState.Struct
var _tip_repair: Label
var _reload: Label
var _reload_pad: Vector2


func _notification(what: int) -> void:
	if what != NOTIFICATION_PAUSED and what != NOTIFICATION_UNPAUSED:
		return
	if _tip == null:
		return
	# Не сдвигаем панель приёмов и не сбрасываем видимость, текст и затухание сообщений.
	var alpha := 0.0 if what == NOTIFICATION_PAUSED else 1.0
	if what == NOTIFICATION_PAUSED:
		_goal_flag.hide()
		_repair_mark.hide()
		_crossbow_mark.hide()
		_crossbow_label.hide()
		_danger.hide()
	_prompts.modulate.a = alpha
	_tip.modulate.a = alpha
	_dawn.modulate.a = alpha
	for label: Label in [_help, _toast, _banner, _banner_sub, _dead, _reload]:
		label.self_modulate.a = alpha


func setup(p_state: GameState, p_fog: FogView, p_id: int, touch_enabled := false) -> void:
	if touch_enabled:
		touch = TouchControls.new()
	st = p_state
	_fog = p_fog
	my_id = p_id
	_play = Control.new()
	var root := _play
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_reload = _label(20, Color("ffe996"))
	_reload.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_reload)
	_reload.hide()
	root.add_child(_reload)
	# Резервируем сразу длинный вариант, чтобы при выстреле камера не дёргалась.
	_reload.text = "Свои!  0.0 с"
	_reload_pad = _reload.get_combined_minimum_size() * Vector2(0.5, 1.0)
	_reload_pad.y += _RELOAD_Y

	# Рисуем поверх крон, но под панелями. При движении меняется только трансформация.
	_gather_mark = Control.new()
	_gather_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gather_mark.draw.connect(_draw_gather_mark)
	_gather_mark.hide()
	root.add_child(_gather_mark)

	_crossbow_mark = Control.new()
	_crossbow_mark.size = Vector2(26, 26)
	_crossbow_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crossbow_mark.draw.connect(_draw_crossbow_mark)
	_crossbow_mark.hide()
	root.add_child(_crossbow_mark)
	_crossbow_label = _label(17, Color("ffe1ae"))
	_crossbow_label.text = "Преграда"
	var backing := StyleBoxFlat.new()
	backing.bg_color = Color("30170cec")
	backing.set_corner_radius_all(5)
	backing.content_margin_left = 9
	backing.content_margin_right = 9
	backing.content_margin_top = 2
	backing.content_margin_bottom = 2
	_crossbow_label.add_theme_stylebox_override("normal", backing)
	_crossbow_label.hide()
	root.add_child(_crossbow_label)
	_crossbow_label.reset_size()

	_hurt = ColorRect.new()
	_hurt.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt.color = Color(0.7, 0.05, 0.02, 0.0)
	_hurt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hurt)

	_danger = ColorRect.new()
	_danger.set_anchors_preset(Control.PRESET_FULL_RECT)
	_danger.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_danger.color = Color("e82d22")
	var rim := ShaderMaterial.new()
	rim.shader = preload("res://shaders/low_health.gdshader")
	_danger.material = rim
	_danger.hide()
	root.add_child(_danger)

	# стрелки направления на остаток волны — под панелями, над миром
	_wave_arrows = WaveArrows.new()
	_wave_arrows.st = st
	root.add_child(_wave_arrows)
	_goal_flag.hide()
	_goal_flag.draw.connect(_draw_goal_flag)
	root.add_child(_goal_flag)
	_repair_mark.hide()
	_repair_mark.draw.connect(_draw_repair_mark)
	root.add_child(_repair_mark)

	# Сводка следует за запасами, даже если цель ремонта заняла вторую строку.
	var left := VBoxContainer.new()
	left.position = Vector2(16, 14)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_theme_constant_override("separation", 10)
	root.add_child(left)
	var res_panel := _panel()
	res_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(res_panel)
	var res_box := VBoxContainer.new()
	res_box.add_theme_constant_override("separation", 4)
	res_panel.add_child(res_box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	res_box.add_child(row)
	for key in Defs.RES:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 6)
		var dot := ColorRect.new()
		dot.color = Defs.RES_COLOR[key]
		dot.custom_minimum_size = Vector2(14, 14)
		_res_dots[key] = dot
		var holder := CenterContainer.new()
		holder.add_child(dot)
		item.add_child(holder)
		var label := _label(20, INK)
		label.tooltip_text = Defs.RES_NAME[key]
		item.add_child(label)
		_res_labels[key] = label
		row.add_child(item)
	_harvest = _label(15, Color(0.99, 0.82, 0.47))
	_harvest.mouse_filter = Control.MOUSE_FILTER_PASS
	res_box.add_child(_harvest)
	_carry = _label(15, DIM)
	res_box.add_child(_carry)
	_bag_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bag_row.hide()
	res_box.add_child(_bag_row)
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(16, 18)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.draw.connect(Minimap.draw_bag_icon.bind(icon, Vector2(8, 12), true))
	_bag_row.add_child(icon)
	_bag_hint = _label(15, Color("ffda8b"))
	_bag_row.add_child(_bag_hint)
	var goal := _label(16, CastlePlan.GOLD)
	res_box.add_child(goal)
	plan = CastlePlan.new()
	add_child(plan)
	plan.setup(st, my_id, goal, _fog)
	_carry.draw.connect(_draw_deposit)
	_dawn = _panel()
	_dawn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_dawn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dawn.hide()
	left.add_child(_dawn)
	var dawn_box := VBoxContainer.new()
	dawn_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dawn.add_child(dawn_box)
	_dawn_hint = _label(18, CastlePlan.GOLD)
	dawn_box.add_child(_dawn_hint)
	_dawn_text = _label(18, INK)
	dawn_box.add_child(_dawn_text)

	# сутки и камень души — сверху по центру
	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.position.y = 10
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	_clock = _label(30, INK)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_clock)
	top.add_child(_clock)
	_sub = _label(17, DIM)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_sub)
	top.add_child(_sub)
	_horn = _label(16, Color("ffdb88"))
	_horn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_horn)
	_horn.hide()
	top.add_child(_horn)
	var soul := _bar(Vector2(300, 14), Color(0.35, 0.85, 1.0))
	_soul_fill = soul[1]
	var soul_wrap := CenterContainer.new()
	soul_wrap.add_child(soul[0])
	top.add_child(soul_wrap)
	_soul_text = _label(13, DIM)
	_soul_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_soul_text)
	top.add_child(_soul_text)
	_soul_alert = _label(20, Color("ffeac8"))
	_soul_alert.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_soul_alert.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# Над воротами буквы попадали прямо на факелы. Подложка исчезает вместе с тревогой.
	var alarm := StyleBoxFlat.new()
	alarm.bg_color = Color("35130fee")
	alarm.border_color = Color("ff9650")
	alarm.border_width_left = 3
	alarm.border_width_right = 3
	alarm.set_corner_radius_all(6)
	alarm.content_margin_left = 14
	alarm.content_margin_right = 14
	alarm.content_margin_top = 4
	alarm.content_margin_bottom = 4
	_soul_alert.add_theme_stylebox_override("normal", alarm)
	_soul_alert.hide()
	top.add_child(_soul_alert)
	_scout_alert = _panel()
	_scout_alert.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scout_alert.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_scout_alert.hide()
	top.add_child(_scout_alert)
	_scout_line = _label(18, Color("ffdb88"))
	_scout_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_scout_alert.add_child(_scout_line)

	# мини-карта — справа сверху
	minimap = Minimap.new()
	minimap.setup(st, p_fog, my_id)
	minimap.plan = plan
	minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	minimap.position = Vector2(-236, 18)
	minimap.size = Vector2(216, 216)
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(minimap)
	var tale := _label(16, CastlePlan.GOLD)
	res_box.add_child(tale)
	_escort_time = _label(15, INK)
	_escort_alert = _label(16, Color("ff9c77"))
	for line: Label in [_escort_time, _escort_alert]:
		line.hide()
		res_box.add_child(line)
	add_child(journal)
	journal.setup(st, my_id, tale, minimap)
	journal.dismissed.connect(close_choice)
	# Сигнал draw самой миникарты приходит до отрисовки местности.
	_depot_marks = Control.new()
	_depot_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap.add_child(_depot_marks)
	_depot_marks.draw.connect(_draw_depots)
	minimap.draw.connect(_depot_marks.queue_redraw)

	# состав своих — тот же правый край, сразу под миникартой
	_roster = Roster.new()
	_roster.st = st
	_roster.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_roster.position = Vector2(-20.0 - Roster.PANEL_W, minimap.position.y + minimap.size.y + Roster.GAP_BELOW_MAP)
	_roster.size = Vector2(Roster.PANEL_W, 0)
	_roster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_roster.visible = false
	root.add_child(_roster)

	# герой — слева снизу
	var hero_panel := _panel()
	hero_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hero_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hero_panel.position = Vector2(16, -16)
	root.add_child(hero_panel)
	var hero_box := VBoxContainer.new()
	hero_box.add_theme_constant_override("separation", 6)
	hero_panel.add_child(hero_box)
	_hp_text = _label(16, INK)
	hero_box.add_child(_hp_text)
	var hp := _bar(Vector2(260, 16), Color(0.82, 0.2, 0.16))
	_hp_fill = hp[1]
	hero_box.add_child(hp[0])
	var cds := HBoxContainer.new()
	cds.add_theme_constant_override("separation", 10)
	hero_box.add_child(cds)
	for item in [["attack", "Меч"], ["shoot", "Арбалет"], ["dodge", "Рывок"]]:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		var name_label := _label(12, DIM)
		name_label.text = item[1]
		box.add_child(name_label)
		var cd := _bar(Vector2(78, 6), Color(0.92, 0.8, 0.4))
		box.add_child(cd[0])
		_cds[item[0]] = cd[1]
		cds.add_child(box)

	_enchant = _label(15, INK)
	_enchant.mouse_filter = Control.MOUSE_FILTER_PASS
	_enchant.hide()
	hero_box.add_child(_enchant)

	# подсказки — снизу по центру
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.position.y = -14
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_theme_constant_override("separation", 6)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom)
	_toast = _label(20, Color(1.0, 0.82, 0.45))
	_toast.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_toast)
	bottom.add_child(_toast)
	_prompts = VBoxContainer.new()
	_prompts.alignment = BoxContainer.ALIGNMENT_CENTER
	_prompts.add_theme_constant_override("separation", 3)
	bottom.add_child(_prompts)
	_depot_panel = _panel()
	_depot_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_depot_panel.hide()
	bottom.add_child(_depot_panel)
	var depot_box := VBoxContainer.new()
	_depot_panel.add_child(depot_box)
	_depot_title = _label(20, INK)
	_depot_hint = _label(17, DIM)
	var keys := _label(15, DIM)
	keys.text = "Коснитесь земли для выбора места · Стик или миникарта для обзора" if touch else "ЛКМ — построить   ·   WASD или миникарта — обзор   ·   Esc / ПКМ — отмена"
	for label: Label in [_depot_title, _depot_hint, keys]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		depot_box.add_child(label)
	abilities = AbilityBar.new()
	bottom.add_child(abilities)
	abilities.upgrade_requested.connect(growth_requested.emit)
	abilities.spell_requested.connect(spell_requested.emit)
	primary_button = PrimaryWeaponButton.new()
	primary_button.pressed.connect(toggle_primary)
	root.add_child(primary_button)
	primary_button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	root.resized.connect(_place_primary)
	_place_primary()
	_refresh_primary()
	_panels = [res_panel, _dawn, top, minimap, _roster, hero_panel, abilities, primary_button, _prompts, _depot_panel]
	_help = _label(14, INK)
	_help.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_help.text = _weapon_help
	# Расширяем только подложку, чтобы не сдвигать приёмы и не менять область наведения.
	var help_bg := StyleBoxFlat.new()
	help_bg.bg_color = Color("1c1916")
	help_bg.set_corner_radius_all(5)
	help_bg.set_expand_margin_all(3)
	help_bg.expand_margin_left = 10
	help_bg.expand_margin_right = 10
	_help.add_theme_stylebox_override("normal", help_bg)
	bottom.add_child(_help)
	_panels.append(_help)

	# объявления — по центру
	var mid := VBoxContainer.new()
	mid.set_anchors_preset(Control.PRESET_CENTER)
	mid.grow_horizontal = Control.GROW_DIRECTION_BOTH
	mid.grow_vertical = Control.GROW_DIRECTION_BOTH
	mid.position.y = -150
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(mid)
	_banner = _label(46, INK)
	_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_banner, 10)
	mid.add_child(_banner)
	_banner_sub = _label(22, Color(1.0, 0.82, 0.5))
	_banner_sub.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_banner_sub)
	mid.add_child(_banner_sub)
	_dead = _label(26, Color(1.0, 0.6, 0.5))
	_dead.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_dead.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_dead)
	mid.add_child(_dead)

	# подсказка под курсором — поверх остального интерфейса, клики не перехватывает
	_tip = _panel()
	_tip.visible = false
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_tip)
	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_child(content)
	_tip_box = VBoxContainer.new()
	_tip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip_box.add_theme_constant_override("separation", 2)
	content.add_child(_tip_box)
	_tip_repair = _label(16, Color("ffdb88"))
	_tip_repair.text = "Цель ремонта" if touch else "[R]  Цель ремонта"
	_tip_repair.hide()
	content.add_child(_tip_repair)
	# При смене текста контейнер может уточнить размер уже после hover_tip.
	_tip.resized.connect(_place_tip)
	bottom.sort_children.connect(_place_tip)

	if touch:
		root.add_child(touch)
		_roster.touch = true
		hero_panel.hide()
		_help.hide()
		_prompts.hide()
		abilities.hide()
		primary_button.hide()
		# Под сообщением оставляем место для ряда приёмов и стройки.
		var layout := func() -> void:
			var area := touch.safe
			var inset := root.size - area.end
			left.position = area.position + Vector2(16, 14)
			minimap.position = Vector2(area.end.x - 236, area.position.y + 18)
			_roster.inset = Vector2(inset.x, area.position.y)
			top.position.y = area.position.y + 10
			bottom.offset_bottom = -inset.y - 292.0 * touch._scale
		touch.resized.connect(layout)
		layout.call()
		for label: Label in [_harvest, _carry, goal, tale, _soul_text, _sub, _horn]:
			label.add_theme_font_size_override("font_size", 20)
	_setup_choice(root)
	_gear = HeroPanel.new()
	_gear.touch = touch != null
	_gear.hide()
	root.add_child(_gear)
	_gear.requested.connect(growth_requested.emit)
	_gear.closed.connect(close_choice)
	_army = ArmyPanel.new()
	_army.touch = touch != null
	_army.hide()
	root.add_child(_army)
	_army.requested.connect(army_requested.emit)
	_army.closed.connect(close_choice)


func _setup_choice(root: Control) -> void:
	_choice = _panel()
	_choice.set_anchors_preset(Control.PRESET_CENTER)
	_choice.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_choice.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := _choice.get_theme_stylebox("panel") as StyleBoxFlat
	style.bg_color = Color("201b17fa")
	style.set_content_margin_all(18)
	_choice.hide()
	root.add_child(_choice)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_choice.add_child(box)
	var title := _label(30 if touch else 23, INK)
	title.text = "Орудие для башни"
	if touch:
		var header := HBoxContainer.new()
		box.add_child(header)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(title)
		var close := Button.new()
		close.name = "CloseChoice"
		close.text = "×  Закрыть"
		preload("res://scripts/view/mobile_ui.gd").button(close, true)
		# Фокус оставляем орудию на миникарте. Иначе _refresh_choice
		# вернёт его до отпускания пальца и прервёт нажатие на «Закрыть».
		close.focus_mode = Control.FOCUS_NONE
		close.pressed.connect(close_choice)
		header.add_child(close)
	else:
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(title)
	for kind: String in Defs.WEAPONS:
		if kind in Defs.CANNONS:
			continue
		var button := Button.new()
		button.custom_minimum_size = Vector2(590, 120) if touch else Vector2(410, 84)
		button.add_theme_font_size_override("font_size", 22 if touch else 17)
		var focus := StyleBoxFlat.new()
		focus.bg_color = Color(0.9, 0.65, 0.2, 0.12)
		focus.border_color = Color("edbd68")
		focus.set_border_width_all(2)
		focus.set_corner_radius_all(5)
		button.add_theme_stylebox_override("focus", focus)
		button.pressed.connect(_choose_weapon.bind(kind))
		button.mouse_entered.connect(button.grab_focus)
		box.add_child(button)
		_weapons[kind] = button
	var help := _label(20 if touch else 15, DIM)
	help.text = "На карте — дальность без учёта преград.\nКрасным отмечена мёртвая зона."
	if not touch:
		help.text += "\n↑ ↓  Выбор      Enter  Установить      Esc  Отмена"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(help)


func _place_primary() -> void:
	var compact := get_viewport().get_visible_rect().size.x < 1200.0
	var side := 76.0 if compact else 96.0
	primary_button.offset_left = -side - 18.0
	primary_button.offset_top = -side - 16.0
	primary_button.offset_right = -18.0
	primary_button.offset_bottom = -16.0


func _refresh_primary() -> void:
	primary_button.set_weapon(ranged_primary)
	var current := "Арбалет" if ranged_primary else "Меч"
	var other := "меч" if ranged_primary else "арбалет"
	_weapon_help = HELP % current.to_lower()
	_battle_help = BATTLE_HELP % current.to_lower()
	primary_button.tooltip_text = "%s  ·  ЛКМ / P\nЩелчок или V — выбрать %s\nПКМ / O — всегда арбалет" % [current, other]
	if ranged_primary:
		primary_button.tooltip_text += "\nУ ресурса без врага на линии выстрела ЛКМ добывает."


func _can_switch_primary(h: GameState.Hero) -> bool:
	return h != null and h.alive and h.mount < 0 and st.over == "" and not choice_open()


func toggle_primary() -> void:
	if not _can_switch_primary(st.heroes.get(my_id)):
		return
	ranged_primary = not ranged_primary
	_refresh_primary()


## Одно решение для подсказки и ввода. Прямой выстрел важнее добычи,
## но противник за туманом не должен выдавать себя сменой действия.
func primary_gather_target(h: GameState.Hero, dir: Vector3) -> Dictionary:
	var got := st.gather_target(h, dir)
	if ranged_primary and not got.is_empty():
		for e: GameState.Enemy in st.enemies.values():
			if not e.alive:
				continue
			var to := Vector3(e.pos.x - h.pos.x, 0.0, e.pos.z - h.pos.z)
			var along := to.dot(dir)
			if along < 0.0 or along > Defs.BOLT_RANGE:
				continue
			var radius := float(Defs.ENEMIES[e.kind]["r"]) + Defs.SHOT_MARGIN
			if (to - dir * along).length_squared() <= radius * radius and _fog.seen(e.pos.x, e.pos.z):
				return {}
	return got


func _draw_gather_mark() -> void:
	for i in 4:
		var start := i * PI * 0.5 + 0.16
		var end := (i + 1) * PI * 0.5 - 0.16
		_gather_mark.draw_arc(Vector2.ZERO, 26, start, end, 12, Color("#342211dd"), 6.0, true)
		_gather_mark.draw_arc(Vector2.ZERO, 26, start, end, 12, Color("#ffdf79"), 3.0, true)


## Один поиск для текста и метки: gather_target уже выбрал дерево через node_in_reach,
## сравнил его с шахтой и кустом, а прицел арбалета учёл видимых врагов.
func _primary_hint(h: GameState.Hero) -> Dictionary:
	var active := _can_switch_primary(h) and not plan.visible and abilities.selected == 0 and gather_dir != Vector3.ZERO
	var got := primary_gather_target(h, gather_dir) if active and not shoot_only else {}
	# Во время замаха gather_dir хранит старое направление инструмента.
	var cannon := h != null and h.alive and h.mount >= 0 and st.structs[h.mount].weapon in Defs.CANNONS and not plan.visible and st.over == ""
	_crossbow_mark.visible = (cannon or (active and ranged_primary and h.swing < 0.0 and got.is_empty())) and _place_crossbow_hint(h)
	_crossbow_label.visible = _crossbow_mark.visible
	if not got.is_empty():
		var pos: Vector3 = got["pos"]
		if not _fog.seen(pos.x, pos.z):
			return {}
	return got


func _draw_crossbow_mark() -> void:
	var center := _crossbow_mark.size * 0.5
	_crossbow_mark.draw_circle(center, 12.0, Color("321611df"), true, -1.0, true)
	_crossbow_mark.draw_circle(center, 10.5, Color("ff8860"), false, 1.8, true)
	for line in [Vector2(4.5, 4.5), Vector2(4.5, -4.5)]:
		_crossbow_mark.draw_line(center - line, center + line, Color("ffe3b5"), 2.6, true)


func _place_crossbow_hint(h: GameState.Hero) -> bool:
	var bounds := get_viewport().get_visible_rect()
	if not bounds.has_point(crossbow_cursor) or over_panel(crossbow_cursor) or not _fog.seen(h.aim.x, h.aim.z):
		return false
	var hit := st.cannon_block(st.structs[h.mount], h.aim) if h.mount >= 0 else st.crossbow_block(h, gather_dir)
	if not hit.is_finite() or not _fog.seen(hit.x, hit.z):
		return false
	var cam := get_viewport().get_camera_3d()
	if cam == null or not cam.is_position_in_frustum(hit):
		return false
	var at := cam.unproject_position(hit)
	if over_panel(at):
		return false
	_crossbow_mark.position = at - _crossbow_mark.size * 0.5
	var sz := _crossbow_label.size
	# Под прицелом, при тесноте сверху или сбоку. Оставляем саму преграду видимой.
	var offsets := [Vector2(-sz.x * 0.5, 22.0), Vector2(-sz.x * 0.5, -sz.y - 18.0),
			Vector2(20, -sz.y * 0.5), Vector2(-sz.x - 20, -sz.y * 0.5)]
	for offset: Vector2 in offsets:
		var pos := (crossbow_cursor + offset).round()
		pos.x = clampf(pos.x, 5.0, bounds.end.x - sz.x - 5.0)
		var rect := Rect2(pos, sz)
		if not bounds.encloses(rect) or rect.intersects(_crossbow_mark.get_rect()) or rect.has_point(crossbow_cursor):
			continue
		var free := true
		for panel in _panels:
			if panel.is_visible_in_tree() and panel.get_global_rect().intersects(rect):
				free = false
				break
		if free:
			_crossbow_label.position = pos
			return true
	return false


## Одни и те же подписи в подсказке и над домиком после удара.
static func dismantle_gain(kind: String, gain: int, gain2: int) -> String:
	var info: Dictionary = Defs.NODES[kind]
	var text := "%s +%d" % [String(Defs.RES_NAME[info.res]).to_lower(), gain]
	if gain2 > 0:
		text += ", %s +%d" % [String(Defs.RES_NAME[info.res2]).to_lower(), gain2]
	return text


static func _gather_text(got: Dictionary) -> String:
	if got.has("room_hint"):
		return got["room_hint"]
	var gain := int(got["gain"])
	if got["what"] == "berry":
		return "Собрать малину (+%d еды)" % gain
	var res := String(got["res"])
	var what := "Рубить дерево" if res == "wood" else "Добывать: %s" % String(Defs.RES_NAME[res]).to_lower()
	var text := "%s (+%d за удар)" % [what, gain]
	var node: GameState.ResNode = got.get("node")
	if node == null:
		return text
	if node.kind == "tree_thin":
		return "Тонкое дерево · осталось ударов %d · +%d при рубке" % [node.left, got["fell_gain"]]
	var info: Dictionary = Defs.NODES[node.kind]
	if info.has("name"):
		text = "Разобрать: %s (%s)" % [String(info.name).to_lower(), dismantle_gain(node.kind, gain, got["gain2"])]
	return text + (" · последний удар" if got["left_after"] == 0 else " · останется ударов %d" % got["left_after"])


func _place_gather_mark(got: Dictionary) -> void:
	if got.is_empty() or got.has("room_hint"):
		_gather_mark.hide()
		return
	var cam := get_viewport().get_camera_3d()
	var at: Vector3 = got["pos"]
	if cam == null or cam.is_position_behind(at):
		_gather_mark.hide()
		return
	var radius := 0.85
	if got.has("node"):
		radius = maxf(0.62, st.node_radius(got["node"]) + 0.18)
	_gather_mark.position = cam.unproject_position(at)
	var edge := cam.unproject_position(at + cam.global_basis.x * radius)
	var pixels := clampf(_gather_mark.position.distance_to(edge), 19.0, 48.0)
	_gather_mark.scale = Vector2(1.0, cam.global_basis.z.y) * (pixels / 26.0)
	_gather_mark.show()


func battle_roster() -> Roster:
	if _roster == null or not _roster._battle or not _roster.is_visible_in_tree():
		return null
	return _roster


## Временные надписи пропускают мышь, но место под ними для цифр занято.
func number_panels() -> Array[Control]:
	var panels: Array[Control] = [_banner, _banner_sub, _toast, _dead, _tip, _reload,
			_crossbow_mark, _crossbow_label, plan, journal, _choice, _gear, _army]
	panels.append_array(_panels)
	return panels


func over_panel(at: Vector2) -> bool:
	if touch and touch.visible and touch.target(at) != "":
		return true
	# При выборе места для мини-склада нужна вся свободная часть карты.
	if choice_open() and not placing_depot():
		return true
	# Миникарта и состав пропускают события мыши, но не служат целью приёма.
	for panel in _panels:
		if panel.is_visible_in_tree() and panel.get_global_rect().has_point(at):
			return true
	return false


func choosing_weapon() -> bool:
	return _tower != null


func choice_open() -> bool:
	return journal.visible or choosing_weapon() or _gear.visible or _army.visible or placing_depot()


func placing_depot() -> bool:
	return _depot_panel.visible


func open_depot(h: GameState.Hero) -> void:
	_begin_choice(_depot_panel)
	depot_focus = h.pos
	var offer: Dictionary = st.depot_offer(h, h.pos)
	_depot_title.text = "Мини-склад у дерева, камня или железа   ·   %s" % Defs.cost_text(offer.cost)
	depot_status({})


func depot_status(offer: Dictionary) -> void:
	if offer.is_empty():
		_depot_hint.text = "Выбери место на разведанной земле"
		_depot_hint.add_theme_color_override("font_color", DIM)
	else:
		_depot_hint.text = "Здесь можно строить" if offer.ok else String(offer.reason)
		_depot_hint.add_theme_color_override("font_color", Color("99ffb2") if offer.ok else Color("ff9987"))


func _draw_depots() -> void:
	for i in range(st.map.structs.size(), st.structs.size()):
		var s := st.structs[i]
		if s.kind != "depot" or not _fog.known(s.pos.x, s.pos.z):
			continue
		var point := minimap._to_map(s.pos)
		_depot_marks.draw_rect(Rect2(point - Vector2(4, 4), Vector2(8, 8)), Color("30261c"))
		_depot_marks.draw_rect(Rect2(point - Vector2(3, 3), Vector2(6, 6)), Color("ffca67") if s.alive() else Color("a99a88"))
	if placing_depot():
		_depot_marks.draw_arc(minimap._to_map(depot_focus), 8, 0, TAU, 28, Color.WHITE, 1.5, true)


func depot_map_point(mouse: Vector2) -> Vector3:
	var rect := minimap.get_global_rect()
	var at := ((mouse - rect.position) / rect.size * 2.0 - Vector2.ONE) * Defs.HALF
	return Vector3(at.x, st.ground(at.x, at.y), at.y)


func offers_storehouse(opts: Dictionary) -> bool:
	return opts.has("storehouse") and not opts.has("revive") and not opts.has("use") and not opts.has("weapons") and not offers_army(opts)


func offers_army(opts: Dictionary) -> bool:
	return ArmyPanel.site_for(opts) != null


func open_army(opts: Dictionary) -> void:
	_begin_choice(_army)
	_army.open(st, my_id, opts)


func cancel_choice() -> void:
	if _army.visible and _army.cancel_confirmation():
		return
	close_choice()


## Прежние действия E у соседних построек и подъём напарника важнее кузницы.
func offers_gear(opts: Dictionary) -> bool:
	return opts.has("hero_gear") and not opts.has("revive") and not opts.has("use") and not opts.has("weapons")


func offers_spells(opts: Dictionary) -> bool:
	if not opts.has("spells") or opts.has("revive") or opts.has("weapons"):
		return false
	# У донжона в радиус Камня попадает и гнездо грифона. Оставляем ему прежнее E.
	return not opts.has("use") or opts.use.what == "heal"


func _begin_choice(panel: Control) -> void:
	abilities.selected = 0
	abilities.hide()
	primary_button.hide()
	_prompts.hide()
	_help.hide()
	_tip.hide()
	panel.show()


func open_forge(opts: Dictionary) -> void:
	_begin_choice(_gear)
	_gear.open(st, my_id, opts, false)


func open_spells(opts: Dictionary) -> void:
	_begin_choice(_gear)
	_gear.open(st, my_id, opts, true)


func open_choice(tower: GameState.Struct) -> void:
	_tower = tower
	_begin_choice(_choice)
	_refresh_choice()


func open_journal() -> void:
	_begin_choice(journal)
	journal.refresh(st.heroes.get(my_id), 1.0)


func close_choice() -> void:
	journal.hide()
	_tower = null
	minimap.weapon_kind = ""
	_depot_panel.hide()
	_choice.hide()
	_gear.hide()
	_army.hide()
	_prompts.visible = touch == null
	_help.visible = touch == null
	choice_closed.emit()


func _refresh_choice() -> void:
	var first := ""
	var selected := ""
	for kind: String in _weapons:
		var button := _weapons[kind]
		var w: Dictionary = Defs.WEAPONS[kind]
		var reason := st.weapon_blocked(kind)
		# Сравнить орудия стрелками можно и до постройки мастерской.
		# Установку по-прежнему проверяет _choose_weapon перед отправкой команды.
		var low := float(w.get("min", 0.0))
		var zone := "Мёртвая зона %d м" % low if low > 0.0 else "Мёртвой зоны нет"
		var reach := String.num(st.weapon_range(kind), 1).trim_suffix(".0").replace(".", ",")
		var title := String(w.name) + ("  ·  " + reason if reason != "" else "")
		var caption := "%s\n%s\nДальность %s м  ·  %s" % [title, Defs.cost_text(w.cost), reach, zone]
		if button.text != caption:
			button.text = caption
			button.add_theme_color_override("font_color", INK if reason == "" else DIM)
		if reason == "" and first == "":
			first = kind
		if button.has_focus():
			selected = kind
	if selected == "":
		selected = first if first != "" else _weapons.keys()[0]
		_weapons[selected].grab_focus()
	minimap.weapon_kind = selected
	minimap.weapon_pos = _tower.pos


func _choose_weapon(kind: String) -> void:
	var h: GameState.Hero = st.heroes.get(my_id)
	if h == null or st.over != "" or _tower == null or st.options_for(h).get("weapons") != _tower:
		close_choice()
		return
	if st.weapon_blocked(kind) != "":
		return
	var id := _tower.id
	close_choice()
	weapon_chosen.emit(kind, id)


func _panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.09, 0.08, 0.07, 0.78)
	box.border_color = Color(0.55, 0.44, 0.26, 0.9)
	box.set_border_width_all(1)
	box.set_corner_radius_all(8)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 9
	box.content_margin_bottom = 9
	panel.add_theme_stylebox_override("panel", box)
	return panel


static func _label(size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _shadow(label: Label, size: int = 6) -> void:
	label.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.03, 0.9))
	label.add_theme_constant_override("outline_size", size)


func _bar(size: Vector2, color: Color) -> Array:
	var back := ColorRect.new()
	back.color = Color(0.05, 0.05, 0.05, 0.85)
	back.custom_minimum_size = size
	var fill := ColorRect.new()
	fill.color = color
	fill.position = Vector2(1, 1)
	fill.size = size - Vector2(2, 2)
	fill.set_meta("full", size.x - 2.0)
	back.add_child(fill)
	return [back, fill]


func _set_bar(fill: ColorRect, frac: float) -> void:
	fill.size.x = float(fill.get_meta("full")) * clampf(frac, 0.0, 1.0)


## Пустой список прячет панель. at — точка экрана рядом с целью.
func hover_tip(lines: PackedStringArray, at: Vector2, target: GameState.Struct = null) -> void:
	if _tip == null:
		return
	_tip_target = target
	if lines.is_empty():
		_tip.visible = false
		return
	_tip_at = at
	_tip.visible = true
	while _tip_box.get_child_count() < lines.size():
		var label := _label(16, DIM)
		_shadow(label)
		_tip_box.add_child(label)
	for i in _tip_box.get_child_count():
		var label: Label = _tip_box.get_child(i)
		var show := i < lines.size()
		label.visible = show
		if not show:
			continue
		label.text = lines[i]
		label.add_theme_font_size_override("font_size", 22 if i == 0 else 16)
		label.add_theme_color_override("font_color", INK if i == 0 else DIM)
	_tip.reset_size()
	_place_tip()


func _place_tip() -> void:
	if not _tip.visible:
		return
	var bounds := get_viewport().get_visible_rect().grow(-12.0)
	var taken: Array[Rect2] = hero_rects.duplicate()
	for panel in number_panels():
		if panel == _tip or not panel.is_visible_in_tree() or panel.modulate.a <= 0.0:
			continue
		if panel is Label and panel.text.is_empty():
			continue
		# Рамка миникарты выступает за границы самого Control.
		if panel.size.x > 0 and panel.size.y > 0:
			taken.append(panel.get_global_rect().grow(12.0 if panel == minimap else 8.0))
	var mouse := get_viewport().get_mouse_position()
	if mouse != _tip_at:
		taken.append(Rect2(mouse, Vector2.ZERO).grow(16.0))
	var pos := _tip_position(bounds, _tip_at, _tip.size, taken)
	if pos == Vector2.INF:
		_tip.hide()
	else:
		_tip.position = pos


static func _tip_position(bounds: Rect2, at: Vector2, sz: Vector2, taken: Array[Rect2]) -> Vector2:
	# Сначала четыре угла у курсора. Если тесно, сдвигаем к ближайшему
	# свободному краю панели или экрана и снова учитываем все препятствия.
	var gap := Vector2(18, 20)
	var cursor := Rect2(at - gap, gap * 2.0)
	var xs: Array[float] = [cursor.end.x, cursor.position.x - sz.x, bounds.position.x, bounds.end.x - sz.x]
	var ys: Array[float] = [cursor.end.y, cursor.position.y - sz.y, bounds.position.y, bounds.end.y - sz.y]
	for panel in taken:
		xs.append(panel.position.x - sz.x)
		xs.append(panel.end.x)
		ys.append(panel.position.y - sz.y)
		ys.append(panel.end.y)
	var best := Vector2.INF
	var distance := INF
	for x in xs:
		if x < bounds.position.x or x + sz.x > bounds.end.x:
			continue
		for y in ys:
			if y < bounds.position.y or y + sz.y > bounds.end.y:
				continue
			var box := Rect2(Vector2(x, y), sz)
			var shift := (box.get_center() - at).abs() - sz * 0.5 - gap
			var cost := shift.length_squared()
			if cost >= distance or box.intersects(cursor):
				continue
			var free := true
			for panel in taken:
				if box.intersects(panel):
					free = false
					break
			if free:
				if cost == 0.0:
					return box.position
				best = box.position
				distance = cost
	return best


## Между верхней строкой, боковыми панелями и сообщением над подсказками.
func catapult_frame() -> Rect2:
	var view := get_viewport().get_visible_rect()
	var right := minf(minimap.global_position.x, _roster.global_position.x)
	var top := _clock.get_parent_control().get_global_rect().end.y
	var area := Rect2()
	area.position = Vector2(view.end.x - right, top)
	area.end = Vector2(right, _toast.global_position.y)
	return area.grow(-12.0).grow_individual(-_reload_pad.x, 0.0, -_reload_pad.x, -_reload_pad.y)


## Чуть ниже центра, чтобы ни курсор, ни ромб летящего валуна не закрывали секунды.
func catapult_hint(at: Vector2, left: float, risk: bool) -> void:
	_reload.visible = left > 0.0 or risk
	if not _reload.visible:
		return
	var clock := "%.1f с" % (ceilf(left * 10.0) / 10.0) if left > 0.0 else ""
	_reload.text = ("Свои!  " + clock).strip_edges() if risk else clock
	_reload.modulate = Color("ff9b89") if risk else Color.WHITE
	_reload.reset_size()
	_reload.position = (at + Vector2(-_reload.size.x * 0.5, _RELOAD_Y)).round()


func toast(text: String) -> void:
	_bell = false
	_toast.text = text
	_toast_t = 2.4


func bell() -> void:
	# Рог может сократить остаток дня и до звонка, и во время предупреждения.
	_bell = true
	_toast_t = 5.0


func dawn() -> void:
	_dawn_text.text = plan.dawn()
	_dawn_hint.text = "Рассвет  ·  План двора" if touch else "Рассвет  ·  [Tab] План двора"
	if not st.night_report.is_empty():
		_dawn_hint.text += "  →  Итоги ночи %d" % st.night_report.night
	_dawn_t = 6.0


func scout(title: String, sub: String, dirs: Array) -> void:
	minimap.scout_dirs = dirs
	# В готовом тексте сервера остались названия старых точек входа.
	# Остальной доклад, включая примету, сохраняем как пришёл.
	for d in dirs:
		var lane := int(d)
		if lane >= 0 and lane < Defs.BASES.size():
			sub = sub.replace(Defs.SPAWN_NAME[lane], Minimap.gate_side(lane))
	banner(title, sub, 6.0)


func banner(title: String, sub: String = "", seconds: float = 4.0) -> void:
	_banner.text = title
	_banner_sub.text = sub
	_banner_t = seconds


func hurt() -> void:
	_hurt.color.a = 0.16


## Предупреждаем при заполнении на три четверти и доверху.
## Подбор важнее предупреждения, его отсчёт начинается после возрождения.
func _refresh_bag_hint(h: GameState.Hero, carried: int, capacity: int, dt: float) -> void:
	minimap.highlighted_bag = -1
	if h == null or st.over != "" or choice_open() or plan.visible or h.mount >= 0:
		_bag_row.hide()
		return
	var stage := 0
	if h.alive and carried * 4 >= capacity * 3 and not st.hero_sheltered(h.pos):
		stage = 2 if carried >= capacity else 1
	if stage > _load_stage:
		_load_t = BAG_HINT_TIME
	_load_stage = stage

	# В событии нет владельца. При частичном подборе сохраняется номер,
	# поэтому обновление остатка не должно заново включать подсказку.
	for id in st.bags:
		var bag: GameState.Bag = st.bags[id]
		if bag.id > _last_bag and minimap.marks_loot(bag):
			_last_bag = bag.id
			_bag_t = BAG_HINT_TIME
	if not minimap.marks_loot(st.bags.get(_last_bag)):
		_bag_t = 0.0
	elif h.alive:
		_bag_t = maxf(0.0, _bag_t - dt)
	if _bag_t > 0.0:
		minimap.highlighted_bag = _last_bag
		var lost: GameState.Bag = st.bags[_last_bag]
		var where := "Мешок на карте"
		var action := "заберёт любой герой"
		if h.alive:
			var gap := Vector2(h.pos.x - lost.pos.x, h.pos.z - lost.pos.z)
			where = "До мешка %d м" % ceili(gap.length())
			action = "освободи место" if carried >= capacity else "подойди за грузом"
		# После частичного подбора нужен текущий остаток, даже когда
		# первые несколько единиц забрал напарник.
		_bag_hint.text = "%s  ·  %s\n%s" % [where, action, Defs.cost_text(lost.carry)]
	elif stage > 0 and _load_t > 0.0:
		_load_t = maxf(0.0, _load_t - dt)
		_bag_hint.text = "Весь груз останется на месте гибели"
	else:
		_bag_row.hide()
		return
	_bag_row.show()


## По одному значку на вид добычи. Сдачи на соседних тиках не размножают значки.
func deposit(cargo: Dictionary) -> void:
	var delay := 0.0
	for key in Defs.RES:
		if int(cargo.get(key, 0)) > 0 and not _deposit_t.has(key):
			_deposit_t[key] = -delay
			delay += 0.055


func _draw_deposit() -> void:
	if _deposit_t.is_empty():
		return
	# На клиенте длинная подпись мешка может смениться на «пусто» уже в полёте.
	var last: Label = _res_labels[Defs.RES.back()]
	var start := Vector2(last.get_global_rect().end.x - _carry.global_position.x - 10.0, _carry.size.y * 0.5)
	for key in _deposit_t:
		var age := _deposit_t[key]
		if age < 0.0:
			continue
		var dot := _res_dots[key]
		var target := dot.get_global_rect().get_center() - _carry.global_position
		if age >= DEPOSIT_FLIGHT:
			var fade := (age - DEPOSIT_FLIGHT) / DEPOSIT_GLOW
			_carry.draw_arc(target, 9.0 + 5.0 * fade, 0, TAU, 24, Color(dot.color, 1.0 - fade), 2.0, true)
			continue
		var t := age / DEPOSIT_FLIGHT
		# Середина пути проходит в зазоре между запасами и строкой урожая.
		var lift := Vector2(start.x, target.y - 18.0)
		var approach := Vector2(target.x, start.y - 14.0)
		var at := start.bezier_interpolate(lift, approach, target, t)
		var tail := start.bezier_interpolate(lift, approach, target, maxf(t - 0.07, 0.0))
		_carry.draw_line(tail, at, Color(dot.color, 0.5), 4.0, true)
		var icon := Rect2(at - dot.size * 0.5, dot.size).grow(-2.0)
		_carry.draw_rect(icon.grow(1.5), Color("241c16"))
		_carry.draw_rect(icon, dot.color)
		_carry.draw_rect(icon, dot.color.lightened(0.55), false, 1.0)


func resume_after_victory() -> void:
	_banner_t = 0.0
	_play.process_mode = Node.PROCESS_MODE_INHERIT
	_play.show()
	set_process(true)
	show()


func show_end(result: String, button_text: String = "В меню") -> void:
	if not _play.visible or result not in ["victory", "defeat"]:
		return
	# План и дневник лежат поверх общего корня. Закрываем и выбор места на карте.
	plan.hide()
	if choice_open():
		close_choice()
	abilities.selected = 0
	_play.hide()
	_play.process_mode = Node.PROCESS_MODE_DISABLED
	set_process(false)
	if result == "victory":
		return

	# Мир остаётся виден по краям, вспышки боя не просвечивают сквозь сводку.
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color("090c1580")
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	var panel := _panel()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
	style.bg_color = Color("201b17")
	style.set_content_margin_all(18)
	style.shadow_color = Color("00000066")
	style.shadow_size = 16
	shade.add_child(panel)
	var box := fall_summary(st)
	panel.add_child(box)
	var again := Button.new()
	again.text = button_text
	if touch:
		preload("res://scripts/view/mobile_ui.gd").button(again, true)
		box.custom_minimum_size.x = 720
		box.add_theme_constant_override("separation", 16)
		for label: Label in box.find_children("*", "Label", true, false):
			label.add_theme_font_size_override("font_size", 44 if label == box.get_child(0) else 29)
	else:
		again.add_theme_font_size_override("font_size", 20)
	again.pressed.connect(func() -> void: restart_pressed.emit())
	box.add_child(again)
	again.grab_focus()


static func fall_summary(state: GameState) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.custom_minimum_size = Vector2(450, 0)
	var heading := _label(34, INK)
	heading.text = "Камень души разрушен"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(heading)
	var time := _label(18, DIM)
	time.text = state.phase_caption()
	time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(time)
	var report := state.fall_report
	if report.is_empty():
		return box
	if report.first >= 0.0:
		var seconds := floori(report.first + 0.000001)
		time.text += "   ·   Первый урон на закате" if seconds == 0 else "   ·   Первый урон через %d:%02d" % [seconds / 60, seconds % 60]
	if report.night > 0:
		var title := "Урон по Камню за ночь" if state.is_night() else "Урон по Камню за ночь %d" % report.night
		box.add_child(_fall_table(title, report.damage))
	var last := _label(20, Color("ffb18d"))
	last.text = "Последний удар · " + _fall_source(report.last)
	last.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(last)
	return box


static func _fall_table(title: String, damage: Dictionary) -> GridContainer:
	var table := GridContainer.new()
	table.columns = 2
	table.add_theme_constant_override("v_separation", 3)
	var sources := damage.keys()
	sources.sort_custom(func(a: String, b: String) -> bool:
		return a < b if damage[a] == damage[b] else damage[a] > damage[b])
	var total := 0.0
	for key: String in sources:
		total += float(damage[key])
	_fall_row(table, title, roundi(total * 100), Color("ffdb88"))
	# Округляем накопленную сумму, чтобы строки сошлись с итогом даже при дробном уроне.
	var sum := 0.0
	var shown := 0
	var count := sources.size() if sources.size() <= 5 else 4
	for i in count:
		var source: String = sources[i]
		sum += float(damage[source])
		var current := roundi(sum * 100)
		_fall_row(table, _fall_source(source), current - shown, INK)
		shown = current
	if sources.size() > count:
		_fall_row(table, "Остальные", roundi(total * 100) - shown, DIM)
	return table


static func _fall_row(table: GridContainer, title: String, hundredths: int, color: Color) -> void:
	var label := _label(18, color)
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.add_child(label)
	var value := _label(18, color)
	value.text = String.num(hundredths / 100.0, 2).trim_suffix(".0").replace(".", ",")
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	table.add_child(value)


static func _fall_source(source: String) -> String:
	if source.begins_with("boulder_"):
		var kind := source.trim_prefix("boulder_")
		if Defs.ENEMIES.has(kind):
			return "%s (валун)" % Defs.ENEMIES[kind].name
		return "Вражеский валун"
	match source:
		"boulder": return "Вражеский валун"
		"blast": return "Взрыв"
		"sapper": return "Взрыв сапёра"
		"dragon": return "Огненный дракон"
		"burn": return "Горение"
		"fire_arrow": return "Огненная стрела"
		"arrow": return "Стрела"
	return Defs.ENEMIES[source].name if Defs.ENEMIES.has(source) else "Неизвестный источник"


func _food_tip() -> String:
	var tip := "Еда идёт на пополнение гарнизона. Сгоревшее поле можно восстановить за дерево.\nСобирай малину на опушках и приноси в замок. Каждое утро кусты на новых местах."
	if st.meal == "":
		return tip + "\nВ казарме можно заказать полевой обед для всего войска."
	var bonus := "увеличенный запас здоровья" if st.meal == "hearty" else "восстановление здоровья"
	var status := "Действует до рассвета" if st.is_night() else "Оплачен на ближайшую ночь"
	return "%s\nПолевой обед  ·  %s у бойцов. %s." % [tip, bonus, status]


func _refresh_enchant(h: GameState.Hero) -> void:
	_enchant.visible = h != null and h.enchant != ""
	if not _enchant.visible:
		return
	var fire := h.enchant == "fire"
	var name_text := "Огонь" if fire else "Лёд"
	_enchant.text = name_text + "   ·   До рассвета"
	var count := 0
	var left := 0.0
	for u: GameState.Soldier in st.soldiers.values():
		if u.volley_owner == h.id:
			count += 1
			left = maxf(left, u.volley_left)
	if count > 0:
		_enchant.text = "%s   ·   Стрел осталось %d   ·   %d с" % [name_text, count, ceili(left)]
	_enchant.modulate = Color("ffab6c") if fire else Color("93deff")
	var effect := "Огненный всплеск" if fire else "Замедление врагов"
	_enchant.tooltip_text = effect + " при обычных попаданиях мечом и арбалетом.\nПриём 3 · Зачарованный залп\n" + AbilityBar.volley_tip()


func volley_notice(key: String, count: int, nearby: int) -> void:
	var title := "Огонь" if key == "fire" else "Лёд"
	if count == 0:
		toast("%s  ·  В %d м от вас некому передать чары" % [title, Defs.AURA_RADIUS])
	else:
		toast("%s  ·  Получили чары — %d из %d  ·  По одной стреле за %d с" % [title, count, nearby, Defs.VOLLEY_TIME])


func _draw_goal_flag() -> void:
	var edge := Color("39220e")
	var gold := Color("ffca36")
	var cloth := PackedVector2Array([Vector2(0, -30), Vector2(24, -30), Vector2(17, -21),
		Vector2(24, -13), Vector2(0, -13), Vector2(0, -30)])
	_goal_flag.draw_colored_polygon(cloth, gold)
	_goal_flag.draw_polyline(cloth, edge, 3.0, true)
	_goal_flag.draw_line(Vector2(3, -27), Vector2(19, -27), Color("fff29e"), 2.0, true)
	_goal_flag.draw_line(Vector2.ZERO, Vector2(0, -33), edge, 5.0, true)
	_goal_flag.draw_line(Vector2(0, -2), Vector2(0, -33), gold, 2.0, true)
	_goal_flag.draw_circle(Vector2(0, -33), 4.0, edge, true, -1, true)
	_goal_flag.draw_circle(Vector2(0, -33), 2.2, Color("ffec91"), true, -1, true)


func _place_goal_flag() -> void:
	var s := plan.target
	var pos := plan.goal_position()
	var cam := get_viewport().get_camera_3d()
	if s == null or plan.goal_finished() or cam == null or plan.visible or choice_open() \
			or st.over != "" or not pos.is_finite() or not _fog.known(pos.x, pos.z):
		_goal_flag.hide()
		return
	# По мере разрушения стены флажок опускается вместе с кладкой.
	var at := pos + Vector3.UP
	if s.alive():
		if s.kind in ["wall", "cwall", "rwall"]:
			var crest := Defs.WALL2_CREST if s.kind == "wall" and s.tier == 2 else Defs.WALL_TOP + 1.6
			at.y = s.pos.y + lerpf(1.0, crest, s.hp / s.max_hp)
		elif s.kind == "gate":
			at = _repair_point(s, cam)
		else:
			at.y = s.pos.y + s.top
	# Вблизи верх второго яруса может выйти за кадр, пока сама стена ещё видна.
	_goal_flag.visible = cam.is_position_in_frustum(at) or cam.is_position_in_frustum(pos)
	if not _goal_flag.visible:
		return
	var point := cam.unproject_position(at)
	var top := _clock.get_parent_control().get_global_rect()
	var limit := 42.0
	if point.x >= top.position.x - 27 and point.x <= top.end.x + 4:
		limit += top.end.y
	point.y = maxf(point.y, limit)
	# Под лучником на южной стене флажок иначе прячется среди строк действий.
	var bottom := _toast.get_parent_control().get_global_rect()
	if point.x >= bottom.position.x - 28.0 and point.x <= bottom.end.x + 4.0:
		point.y = minf(point.y, _toast.global_position.y - 8.0)
	# R может выбрать соседний участок, который при повороте окажется за целью.
	if _repair_mark.visible:
		var hammer := Rect2(_repair_mark.position - Vector2(15, 29), Vector2(30, 32))
		if hammer.intersects(Rect2(point - Vector2(4, 37), Vector2(31, 38))):
			if hammer.position.y - 5.0 >= limit:
				point.y = hammer.position.y - 5.0
			else:
				point.x = hammer.end.x + 8.0
	_goal_flag.position = point


func _draw_repair_mark() -> void:
	var shield := PackedVector2Array([Vector2(0, 0), Vector2(-12, -8), Vector2(-12, -26),
		Vector2(12, -26), Vector2(12, -8), Vector2(0, 0)])
	_repair_mark.draw_colored_polygon(shield, Color("251e19ee"))
	_repair_mark.draw_polyline(shield, Color("241a13"), 3.5, true)
	_repair_mark.draw_polyline(shield, Color("ffd077"), 1.5, true)
	_repair_mark.draw_line(Vector2(-6, -8), Vector2(3, -18), Color("efad55"), 3.5, true)
	_repair_mark.draw_line(Vector2(-2, -22), Vector2(8, -13), INK, 6.0, true)


func _repair_point(s: GameState.Struct, cam: Camera3D) -> Vector3:
	# У южных ворот сбоку башня закрывает арку, виден только ход между орудиями.
	if s.kind == "gate" and s.model != "cgate":
		var view := (cam.global_position - s.pos).slide(Vector3.UP).normalized()
		var arch := Vector3(0, s.top, signf(view.z) * 2.1)
		var deck := Vector3(-1.6 * view.x, 7.7, 0)
		return s.pos + arch.lerp(deck, smoothstep(0.7, 0.98, absf(view.x)))
	if s.kind == "cdoor" or s.model == "cgate":
		return s.pos + Vector3.UP * 3.5
	# На руинах герой может стоять в самом центре. Знак ставим на дальний край завала.
	if not s.alive():
		return s.pos + cam.global_basis.y * 1.3
	if s.kind in ["wall", "cwall"]:
		var top := Defs.WALL2_TOP if s.tier == 2 else Defs.WALL_TOP
		return s.pos + Vector3.UP * lerpf(0.8, top * 0.7, s.hp / s.max_hp)
	return s.pos + Vector3.UP * maxf(0.35, s.top * 0.55)


func _place_repair_mark() -> void:
	var s := _repair_target
	var cam := get_viewport().get_camera_3d()
	if s == null or cam == null or not _prompts.visible or plan.visible or st.over != "" or not _fog.seen(s.pos.x, s.pos.z):
		_repair_mark.hide()
		return
	var at := _repair_point(s, cam)
	_repair_mark.visible = cam.is_position_in_frustum(at) and _fog.seen(at.x, at.z)
	if _repair_mark.visible:
		_repair_mark.position = cam.unproject_position(at)


func _show_danger(h: GameState.Hero, dt: float) -> void:
	if h == null or not h.alive or st.over != "" or h.hp > h.max_hp * 0.25:
		_danger.hide()
		_pulse = 0.0
		return
	# Слабый ровный пульс, даже если укусы идут один за другим.
	_pulse = fmod(_pulse + dt * TAU / 1.4, TAU)
	var urgency := 1.0 - h.hp / (h.max_hp * 0.25)
	_danger.color.a = (0.35 + 0.18 * urgency) * (0.8 + 0.2 * sin(_pulse))
	_danger.visible = not plan.visible and not choice_open()


func _warning_side(dir: Vector3) -> String:
	if absf(dir.x) > absf(dir.z):
		return "с запада" if dir.x < 0.0 else "с востока"
	if dir.z == 0.0:
		return "в центре"
	return "с севера" if dir.z < 0.0 else "с юга"


## Держим двух лучших пауков на случай, если один уже назван у Камня.
func _soul_warning() -> String:
	if not st.is_night() or st.over != "":
		return ""
	var nearest: GameState.Enemy = null
	var nearest_key := Vector3.INF
	var spider: GameState.Enemy = null
	var spider_key := Vector4.INF
	var spare: GameState.Enemy = null
	var spare_key := Vector4.INF
	for id in st.enemies:
		var e: GameState.Enemy = st.enemies[id]
		if not e.alive:
			continue
		var inside := st.inside_walls(e.pos)
		if not inside and not (e.kind == "spider" and e.lift > 0.0):
			continue
		if not _fog.seen(e.pos.x, e.pos.z):
			continue
		# Для подсказки берём десять метров до фигуры, включая высоту полёта.
		var pos := e.pos + Vector3.UP * e.lift
		var d2 := pos.distance_squared_to(Defs.SANCTUARY)
		# Векторы сравниваются по порядку компонент. При равной дальности решают координаты и вид.
		var key := Vector3(d2, pos.x, pos.z)
		if d2 <= 10.0 * 10.0 and (key < nearest_key or (key == nearest_key and e.kind < nearest.kind)):
			nearest = e
			nearest_key = key
		if e.kind != "spider":
			continue
		# Прорыв во двор важнее подъёма на стену при любой дальности.
		var rank := Vector4(0.0 if inside else 1.0, d2, pos.x, pos.z)
		if rank < spider_key:
			spare = spider
			spare_key = spider_key
			spider = e
			spider_key = rank
		elif rank < spare_key:
			spare = e
			spare_key = rank

	var warning := ""
	if nearest != null:
		var side := _warning_side(nearest.pos - Defs.SANCTUARY)
		warning = Defs.ENEMIES[nearest.kind]["name"] + " у Камня  ·  " + side
	if spider == nearest:
		spider = spare
	if spider != null:
		if nearest != null:
			warning += "\n"
		var stage := "во дворе" if st.inside_walls(spider.pos) else "на стене"
		warning += "Паук " + stage + "  ·  " + _warning_side(spider.pos)
	return warning


func _update_soul_text(soul: GameState.Struct, dt: float) -> void:
	var line := "Камень души %d / %d" % [ceili(soul.hp), ceili(soul.max_hp)]
	if _soul_text.text != line:
		_soul_text.text = line
	# Пока тревога видна, сразу убираем погибших и ушедших в туман.
	_soul_scan -= dt
	if _soul_scan > 0.0:
		return
	var warning := _soul_warning()
	if _soul_alert.text != warning:
		_soul_alert.text = warning
		_soul_alert.visible = not warning.is_empty()
	_soul_scan = 0.15 if warning.is_empty() else 0.0


func _update_escort_time() -> void:
	var status: String = st.escort.get("status", "")
	_escort_time.visible = st.phase == "day" and st.over == "" and status in ["moving", "waiting", "ambush"]
	if not _escort_time.visible:
		_escort_alert.hide()
		return
	var eta := st.escort_eta()
	var line := "Меньше секунды хода" if eta.under_second else "Ещё около %d с хода" % eta.seconds
	if status == "ambush":
		line += " · Сними засаду!"
	elif status == "waiting":
		line += " · Без учёта ожидания"
	_escort_time.text = line

	var alerts := PackedStringArray()
	if st.phase_left <= Defs.BELL_BEFORE or eta.late:
		alerts.append("До заката меньше секунды" if st.phase_left < 1.0 else "До заката %d с" % ceili(st.phase_left))
	if eta.late:
		alerts.append("Обоз не успеет!")
	elif eta.horn_late:
		alerts.append("После рога (Q) обоз не успеет за %d с!" % int(Defs.HORN_BEFORE))
	_escort_alert.text = " · ".join(alerts)
	_escort_alert.visible = not alerts.is_empty()


func _process(dt: float) -> void:
	if st == null:
		return
	if not _deposit_t.is_empty():
		for key in _deposit_t.keys():
			_deposit_t[key] += dt
			if _deposit_t[key] >= DEPOSIT_FLIGHT + DEPOSIT_GLOW:
				_deposit_t.erase(key)
		_carry.queue_redraw()
	_repair_target = null
	for key in Defs.RES:
		_res_labels[key].text = str(int(st.stock.get(key, 0)))
	_harvest.tooltip_text = _food_tip()
	var yield_now := st.food_yield()
	var fields := (yield_now - Defs.GARDEN_FOOD) / Defs.FARM_FOOD
	_harvest.text = "Еда  +%d за %d с   ·   Поля  %d/%d" % [yield_now, int(Defs.FOOD_EVERY), fields, st.farms.size()]
	var h: GameState.Hero = st.heroes.get(my_id)
	journal.refresh(h, dt)
	_show_danger(h, dt)
	minimap.road_post = null
	if minimap.weapon_kind in Defs.CANNONS:
		minimap.weapon_kind = ""
	if not choosing_weapon() and plan.target in [st.cannon_site, st.field_site] and plan.goal_position().is_finite():
		minimap.weapon_kind = plan.target.weapon
		minimap.weapon_pos = plan.goal_position()
	minimap.preview_road = false
	if not minimap.watch_points.is_empty():
		minimap.watch_points = []
	var gather := _primary_hint(h)
	var carried := h.carried() if h != null else 0
	var capacity := st.carry_cap()
	if h != null:
		var parts: Array[String] = []
		for key in Defs.RES:
			if int(h.carry[key]) > 0:
				parts.append("%s %d" % [String(Defs.RES_NAME[key]).to_lower(), int(h.carry[key])])
		_carry.text = "Мешок %d/%d%s" % [carried, capacity, (": " + ", ".join(parts)) if not parts.is_empty() else " — пусто"]
		_hp_text.text = "Здоровье %d / %d" % [ceili(h.hp), ceili(h.max_hp)]
		_set_bar(_hp_fill, h.hp / h.max_hp)
		_set_bar(_cds["attack"], 1.0 - h.attack_cd / Defs.SWORD_CD)
		_set_bar(_cds["shoot"], 1.0 - h.shoot_cd / h.shoot_interval())
		_set_bar(_cds["dodge"], 1.0 - h.dodge_cd / h.dodge_interval())
		_dead.text = ("Герой пал. Возрождение через %d с" % int(ceil(h.respawn))) if not h.alive and st.over == "" else ""
		_update_prompts(h, gather)
	elif choice_open():
		close_choice()
	_refresh_bag_hint(h, carried, capacity, dt)
	_place_gather_mark(gather)
	_refresh_enchant(h)
	if touch:
		if h == null or not h.alive or h.mount >= 0 or choice_open() or st.over != "" \
				or (abilities.selected in [1, 2, 3] and not HeroTechniques.ready(h, abilities.selected)) \
				or (abilities.selected == 4 and not st.can_cast_spell(h)):
			abilities.selected = 0
		touch.refresh(self, h)
	else:
		primary_button.visible = _can_switch_primary(h)
		abilities.refresh(st, h, choice_open() or st.over != "")
	if not touch and not choice_open():
		_prompts.visible = abilities.selected == 0
		if abilities.selected == 4:
			_help.text = "ЛКМ по видимой земле — применить заклинание · Esc / ПКМ — отменить"
		elif abilities.selected != 0:
			_help.text = "ЛКМ по земле — применить приём · Esc / ПКМ — отменить"
			if abilities.selected == 3 and h.enchant != "":
				var title := "Огонь" if h.enchant == "fire" else "Лёд"
				var group := st.volley_targets(h)
				_help.text = "%s  ·  Бойцов для залпа в %d м от вас — %d  ·  Получат чары — %d  ·  По одной стреле за %d с\n%s" % [
					title, Defs.AURA_RADIUS, group.near, group.ids.size(), Defs.VOLLEY_TIME, _help.text]
		elif h != null and h.mount >= 0:
			_help.text = "ЛКМ / P — выстрел из орудия · E — отойти от орудия"
		elif st.is_night() and st.day > 1 and not _help.get_global_rect().has_point(get_viewport().get_mouse_position()):
			_help.text = _battle_help
		else:
			_help.text = _weapon_help
	_place_repair_mark()
	_place_goal_flag()
	if st.is_night():
		_clock.text = st.phase_caption()
		_sub.text = "%s · осталось врагов: %d" % [Defs.FACTION_NAME.get(st.wave_faction, ""), st.wave_left]
		_clock.add_theme_color_override("font_color", Color(0.75, 0.82, 1.0))
	else:
		_clock.text = st.phase_caption() if st.day > Defs.NIGHTS else "День %d" % st.day
		var left := int(ceil(st.phase_left))
		_sub.text = "до заката %d:%02d" % [left / 60, left % 60]
		_clock.add_theme_color_override("font_color", INK if left > Defs.BELL_BEFORE else Color(1.0, 0.7, 0.4))
	_horn.text = st.horn_offer(my_id).text
	if touch:
		_horn.text = _horn.text.replace("Q — ", "Рог · ")
	_horn.visible = _horn.text != ""
	_update_escort_time()
	# Предупреждение видно весь отсчёт, даже если на экране уже есть сообщение о бое.
	_scout_alert.visible = st.is_night() and st.flank_dir >= 0 and st.flank_dir < Defs.BASES.size() and st.flank_left > 0.0 and st.over == ""
	if _scout_alert.visible:
		_scout_line.text = "Обход %s  ·  До выхода резерва %d с" % [Minimap.gate_side(st.flank_dir), ceili(st.flank_left)]
		_scout_line.modulate = Color("ff9c77") if st.flank_left <= 5.0 else Color.WHITE
	var soul := st.sanctuary
	_set_bar(_soul_fill, soul.hp / soul.max_hp)
	_soul_fill.color = Color(1.0, 0.3, 0.25).lerp(Color(0.35, 0.85, 1.0), smoothstep(0.15, 0.7, soul.hp / soul.max_hp))
	_update_soul_text(soul, dt)
	_toast_t -= dt
	if _bell:
		if st.is_night() or st.over != "" or _toast_t <= 0.0:
			_bell = false
			_toast_t = 0.0
		else:
			_toast.text = "Колокол  ·  До ночи %d с  ·  За стенами герой привлечёт до %d пехотинцев" % [ceili(st.phase_left), Defs.WAVE_TAIL]
	_toast.modulate.a = clampf(_toast_t * 2.0, 0.0, 1.0)
	_dawn_t -= dt
	_dawn.visible = _dawn_t > 0.0 and not st.is_night() and st.over == "" and not choice_open() and not plan.visible
	_dawn.modulate.a = clampf(_dawn_t * 1.5, 0.0, 1.0)
	_banner_t -= dt
	var a := clampf(_banner_t * 1.5, 0.0, 1.0)
	_banner.visible = not choice_open()
	_banner_sub.visible = not choice_open()
	_banner.modulate.a = a
	_banner_sub.modulate.a = a
	_hurt.color.a = maxf(_hurt.color.a - dt * 0.9, 0.0)


func _crew_hint(crew: Dictionary) -> String:
	var s: GameState.Struct = crew["s"]
	var target: String = Defs.WEAPONS[s.weapon]["name"] if s.weapon != "" else Defs.STRUCT[s.kind]["name"]
	var action := String(crew["text"])
	if crew["what"] == "need":
		if s.kind == "watchtower":
			action = "Чтобы выставить дозор, нужна казарма лучников или башня магов"
		else:
			action = "Чтобы назначить расчёт, нужна казарма лучников"
	return "%s   ·   %s" % [target, action]


## Номер дороги берём у выбранной площадки. На развилке даже соседняя
## площадка той же вышки может охранять другую ветку.
func _watch_road_name(at: Vector3) -> String:
	const NAMES := ["южная", "западная", "восточная", "северо-западная", "северо-восточная"]
	var index := st.watch_road_index(at.x, at.z)
	return NAMES[index] if index >= 0 and index < NAMES.size() else "ближайшая"


## На подходе сравниваем места до самого края обзора героя. В пределах стройки
## группу задаёт действие E из GameState, а букву — ближайшая точка этой группы.
func _watch_prompt(h: GameState.Hero, lines: Array, offer: Dictionary = {}) -> void:
	if not h.alive or h.mount >= 0 or st.over != "" or abilities.selected != 0:
		return
	var site: GameState.Struct = offer.get("s")
	# В дороге сохраняем доступную стройку по E, но освобождаем карту и поле для обоза.
	if site == null and st.escort.get("status", "") in ["moving", "waiting", "ambush"] and h.pos.distance_to(st.escort.pos) < Defs.HERO_SIGHT_DAY:
		return
	var closest := Defs.HERO_SIGHT_NIGHT if st.is_night() else Defs.HERO_SIGHT_DAY
	if site != null:
		closest = INF
	var hero := Vector2(h.pos.x, h.pos.z)
	for s in st.structs:
		if s.kind != "watchtower" or s.built or (site != null and site != s):
			continue
		var points := st.watch_candidates(s)
		for i in points.size():
			var p := points[i]
			var d := hero.distance_to(Vector2(p.x, p.z))
			if d >= closest or (site == null and not _fog.known(p.x, p.z)):
				continue
			closest = d
			minimap.watch_points = points
			minimap.watch_index = i
	if minimap.watch_points.is_empty():
		return
	# Разметка на карте остаётся, текст не отвлекает от атаки.
	# На месте всегда показываем действие E, даже в разгар боя.
	if site == null and (h.dodge_left > 0.0 or (in_close_combat.is_valid() and in_close_combat.call(h))):
		return
	var selected: String = Minimap.WATCH_LABELS[minimap.watch_index]
	var cost: Dictionary = offer.get("cost", Defs.STRUCT.watchtower.cost)
	var title := "Построить вышку " + selected if site != null else "Дозорная вышка"
	var places := "%s (%s)" % [title, Defs.cost_text(cost)]
	for i in minimap.watch_points.size():
		var p := minimap.watch_points[i]
		places += "   ·   До %s %d м" % [Minimap.WATCH_LABELS[i], roundi(hero.distance_to(Vector2(p.x, p.z)))]
	lines.append(["E" if site != null else "", places, Defs.can_pay(st.stock, cost)])
	lines.append(["", "Место %s   ·   Лучник %d м   ·   Обзор %d м (пунктир)" % [
			selected, Defs.SOLDIERS.archer.range, Defs.WATCH_SIGHT], true])
	if site != null:
		var roads := "Дорога для самострела после улучшения"
		for i in minimap.watch_points.size():
			var at := minimap.watch_points[i]
			if _fog.known(at.x, at.z):
				roads += "   ·   %s — %s" % [Minimap.WATCH_LABELS[i], _watch_road_name(at)]
		lines.append(["", roads, true])
		minimap.preview_road = true


func _update_prompts(h: GameState.Hero, got: Dictionary) -> void:
	var lines: Array = []
	var opts := plan.options_for(h)
	# Наведение не меняет цель R. Из соседних секций отмечаем лишь выбранную правилами.
	var repair_target: GameState.Struct = opts.get("repair")
	_tip_repair.visible = repair_target != null and repair_target == _tip_target
	if choice_open():
		if journal.visible and st.over == "":
			return
		if placing_depot() and st.over == "" and opts.has("storehouse") and opts.storehouse.tier >= 2:
			return
		if _army.visible and st.over == "" and _army.refresh(opts):
			return
		if _gear.visible and st.over == "" and _gear.refresh(opts):
			return
		if choosing_weapon() and st.over == "" and opts.get("weapons") == _tower:
			_refresh_choice()
			return
		close_choice()
	if opts.has("revive"):
		var revive: Dictionary = opts["revive"]
		lines.append(["E", String(revive["text"]), true])
	elif offers_army(opts):
		var action := "Мастерская · выбор пути и улучшения"
		if opts.has("army"):
			var points := st.specialty_points()
			action = "Состав войска, развитие, обед и специализации"
			if st.phase == "day" and points > 0:
				action = "Специализации гарнизона   ·   Доступно выборов — %d" % points
		lines.append(["E", action, true])
	elif offers_spells(opts):
		lines.append(["E", "Камень души   ·   Исцеление и заклинания", true])
	elif opts.has("use"):
		var use: Dictionary = opts["use"]
		var site: GameState.Struct = use.get("s")
		if site != null and site.kind == "watchtower" and not site.built:
			_watch_prompt(h, lines, use)
		else:
			lines.append(["E", use["text"], not use.has("cost") or Defs.can_pay(st.stock, use["cost"])])
	elif offers_storehouse(opts):
		if opts.storehouse.tier >= 2:
			var site: Dictionary = st.depot_offer(h, h.pos)
			lines.append(["E", "Выбрать место для мини-склада (%s)" % Defs.cost_text(site.cost), true])
		else:
			var up: Dictionary = st.storehouse_offer(h)
			lines.append(["E", "Улучшить склад и открыть мини-склады (%s)" % Defs.cost_text(up.cost), up.ok])
			if not up.ok:
				lines.append(["", up.reason, false])
	elif offers_gear(opts):
		lines.append(["E", "Кузница   ·   Снаряжение, зачарования и оружие войска", true])
	var bell := st.bell_action(h)
	var gun := st.breech_target(h) if not bell.has("cmd") else null
	if gun != null and gun.id == st.breech and h.mount < 0:
		lines.append(["", st.gun_label(gun) + " · B у другой пушки для переноса", true])
	elif gun != null and gun.id != st.breech:
		var effect := "картечь веером" if gun.kind == "field_gun" else "пробитие брони"
		lines.append(["B", "Переставить медный затвор · " + effect, true])
	if opts.has("crew"):
		var crew: Dictionary = opts["crew"]
		lines.append([String(crew["key"]), _crew_hint(crew), crew["key"] != ""])
		if st.watch_bow(crew.s):
			minimap.road_post = crew.s
	if opts.has("train") and not opts.has("army"):
		var train: Dictionary = opts["train"]
		var line := String(train["text"])
		var ready := line.find("не хватает") < 0 and line.find("стоит") < 0
		lines.append(["", line, ready])
	if h.mount >= 0:
		var weapon := st.structs[h.mount].weapon
		if weapon in Defs.CANNONS:
			var mounted := st.structs[h.mount]
			lines.append(["", "%s  ·  Урон %d  ·  %.1f–%.1f м" % [st.gun_label(mounted), st.gun_damage(mounted), Defs.WEAPONS[weapon].min, st.gun_range(mounted)], true])
			if st.powder_level > 0:
				lines.append(["", "Порох %d/%d · перезарядка %.1f с (−%d%%)" % [
					st.powder_level, Defs.POWDER_MAX, st.weapon_reload(weapon), roundi(st.powder_level * Defs.POWDER_RELOAD * 100.0)], true])
		elif weapon != "":
			lines.append(["", "%s  ·  Урон %s  ·  Дальность %s м" % [Defs.WEAPONS[weapon].name, str(st.weapon_damage(weapon)), str(st.weapon_range(weapon))], true])
		lines.append(["ЛКМ / P", "Стрелять в метку прицела. Метку ведёт мышь, без мыши — WASD", true])
	if opts.has("weapons"):
		lines.append(["E", "Выбрать орудие для башни", true])
	if h.mount < 0 and h.alive and not got.is_empty():
		lines.append(["ЛКМ / P", _gather_text(got), not got.has("room_hint")])
	if repair_target != null:
		var s := repair_target
		var res: String = Defs.STRUCT[s.kind]["repair"]
		var name := String(Defs.STRUCT[s.kind]["name"])
		var spend := String(Defs.RES_NAME[res]).to_lower()
		# При нуле прочности здания уже нет: «чинить 0%» не говорит, что его можно вернуть.
		var text := "%s   ·   Держи, чтобы восстановить из руин (тратит %s)" % [name, spend]
		if s.hp > 0.0:
			text = "%s %d%%   ·   Держи, чтобы чинить (тратит %s)" % [name, int(100.0 * s.hp / s.max_hp), spend]
		var stocked := int(st.stock[res]) > 0
		lines.append(["R", text, stocked])
		_repair_target = s
		_repair_mark.modulate = Color.WHITE if stocked else Color("c8bcb2")
	if opts.has("upgrade"):
		var offer: Dictionary = opts["upgrade"]
		var what := String(offer.get("what", ""))
		if offer.s.kind != "forge" and (what != "wall" or st.has_building("forge")):
			var cost: Dictionary = offer.get("cost", {})
			lines.append(["F", String(offer.get("text", "")), Defs.can_pay(st.stock, cost)])
			if what == "watch":
				minimap.road_post = offer.s
	if minimap.road_post != null:
		lines.append(["", "Самострел с лучником до %d м   ·   %s дорога   ·   Обзор %d м (пунктир)" % [
				Defs.WATCH_BOW_RANGE, _watch_road_name(minimap.road_post.pos), Defs.WATCH_BOW_SIGHT], true])
	if not bell.is_empty():
		lines.append(["B" if bell.has("cmd") else "", bell.text, true])
	elif st.phase == "day" and lines.is_empty():
		for tag: Dictionary in st.bell_tags.values():
			if not tag.rest and tag.carrier == 0 and tag.day == st.day:
				lines.append(["", "Золотые кольца · [B] взять жетон и отнести к лазарету до заката, пока Лич не поднял павших", true])
				break
	# Когда уже есть действие рядом или только что сработал приём, не
	# перекрываем его подсказкой дальней вышки. Стройка под ногами выше.
	if lines.is_empty() and _toast_t <= 0.0:
		_watch_prompt(h, lines)
	if touch:
		touch.prompts = lines
		touch.revive = opts.has("revive")
		return
	while _prompts.get_child_count() < lines.size():
		var label := _label(19, INK)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_shadow(label)
		_prompts.add_child(label)
	for i in _prompts.get_child_count():
		var label: Label = _prompts.get_child(i)
		label.visible = i < lines.size()
		if i < lines.size():
			var key: String = lines[i][0]
			label.text = ("[%s]  %s" % [key, lines[i][1]]) if key != "" else String(lines[i][1])
			label.add_theme_color_override("font_color", INK if lines[i][2] else Color(0.72, 0.62, 0.56))
