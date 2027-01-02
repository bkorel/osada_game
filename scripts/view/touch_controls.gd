extends Control
## Палец остаётся у того действия, на котором началось касание.
## В частности, проводка по земле или отпускание стика над кнопкой её не нажмут.

signal action(id: String)
signal field(point: Vector2, released: bool)
signal pan(delta: Vector2)
signal pinch(ratio: float, turn: int)

const TouchKey := preload("res://scripts/view/touch_key.gd")
const Icon := TouchKey.Icon
const Weapon := preload("res://scripts/view/primary_weapon_button.gd")
const HELD := {"attack": KEY_P, "shoot": KEY_O, "dodge": KEY_SPACE, "R": KEY_R, "revive": KEY_E}
const GOLD := Color("efbc6b")
const CYAN := Color("91e6ef")
const NONE := Vector2.INF
const DEAD := 0.15
const TURN := PI / 6.0
const HIT_DELAY := 82

var move_dir := Vector2.ZERO
var aim_dir := Vector2.ZERO
var cursor := NONE
var depot_at := NONE
var growth := false
var network_game := false
var prompts: Array = []
var revive := false
var safe := Rect2()
var rects: Dictionary[String, Rect2] = {}
var _fingers: Dictionary[int, Dictionary] = {}
var _held: Dictionary[Key, bool] = {}
var _tap: Dictionary[Key, bool] = {}
var _look_until := 0
var _turn := 0.0
var _layout := ""
var _scale := 1.0
var _buttons: Dictionary[String, TouchKey] = {}
var _weapon := Weapon.new()
var _cd := 0.0
var _mounted := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_weapon.icon_only = true
	_weapon.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_weapon.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_weapon)
	resized.connect(_resize)
	_resize()


func _resize() -> void:
	reset()
	safe = Rect2(Vector2.ZERO, size)
	if OS.has_feature("android"):
		var pixels := DisplayServer.get_display_safe_area()
		if pixels.has_area():
			var to_screen := get_viewport().get_screen_transform() * get_global_transform_with_canvas()
			var view := to_screen.affine_inverse() * Rect2(pixels)
			if safe.intersects(view):
				safe = safe.intersection(view)
	# На планшете до центральных клавиш дотягиваются большими пальцами.
	var factor := 0.84 if safe.size.x / safe.size.y < 1.76 else 1.0
	_scale = minf(minf(safe.size.x / 1510.0, safe.size.y / 900.0), factor)


func reset() -> void:
	_fingers.clear()
	_held.clear()
	_tap.clear()
	_turn = 0.0
	move_dir = Vector2.ZERO
	aim_dir = Vector2.ZERO
	cursor = NONE
	depot_at = NONE


func held(key: Key) -> bool:
	if key in _held or key in _tap:
		return true
	if key in [KEY_P, KEY_O]:
		# Даём время потянуть стик до первого удара. Короткое нажатие бьёт прямо.
		for f: Dictionary in _fingers.values():
			if HELD.get(f.id) == key and Time.get_ticks_msec() - f.start >= HIT_DELAY:
				return true
	return false


func next_frame() -> void:
	for f: Dictionary in _fingers.values():
		if f.id in ["attack", "shoot"] and held(HELD[f.id]):
			f.sent = true
	_tap.clear()
	if not held(KEY_P) and not held(KEY_O):
		aim_dir = Vector2.ZERO
	if Time.get_ticks_msec() > _look_until:
		cursor = NONE


func target(at: Vector2) -> String:
	for id in rects:
		if rects[id].has_point(at):
			return id
	return ""


func handle(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			_press(event.index, event.position)
		else:
			_release(event.index, event.position, event.canceled)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	# Для примерки «touch» с мышью на компьютере. Эмуляция от пальца сюда не попадёт.
	elif not OS.has_feature("android") and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventMouseMotion:
			_drag(-1, event.position)
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press(-1, event.position)
			else:
				_release(-1, event.position, event.canceled)


func _press(index: int, at: Vector2) -> void:
	if index in _fingers:
		_release(index, at, true)
	var id := target(at)
	if id == "" and growth:
		return
	for f: Dictionary in _fingers.values():
		if id != "" and (id == f.id or (id in ["attack", "shoot"] and f.id in ["attack", "shoot"])):
			return
	cursor = NONE
	var label := _buttons[id].text if id in ["E", "B", "F", "C"] else ""
	_fingers[index] = {"id": id, "label": label, "at": at, "first": at, "moved": false, "pinched": false, "sent": false, "start": Time.get_ticks_msec()}
	if id in ["move", "attack", "shoot"]:
		_stick(id, at)
	elif HELD.has(id):
		_held[HELD[id]] = true
		_tap[HELD[id]] = true
	elif id == "":
		for other in _fingers:
			if other != index and _fingers[other].id == "":
				_fingers[other].pinched = true
				_fingers[index].pinched = true
				return
		field.emit(at, false)


func _stick(id: String, at: Vector2) -> void:
	var area := rects[id]
	var axis := (at - area.get_center()) / (area.size.x * 0.5)
	var dead := 0.32 if id == "attack" else DEAD
	axis = axis.normalized() if axis.length() > dead else Vector2.ZERO
	if id == "move":
		move_dir = axis
	elif axis != Vector2.ZERO:
		aim_dir = axis
		_held[HELD[id]] = true


func _drag(index: int, at: Vector2) -> void:
	if not index in _fingers:
		return
	var f := _fingers[index]
	var prev: Vector2 = f.at
	f.at = at
	if f.id in ["move", "attack", "shoot"]:
		_stick(f.id, at)
	elif f.id == "":
		for other in _fingers:
			if other != index and _fingers[other].id == "":
				var center: Vector2 = _fingers[other].at
				var before := prev - center
				var after := at - center
				if minf(before.length(), after.length()) > 40 * _scale:
					_turn += before.angle_to(after)
					var steps := int(_turn / TURN)
					_turn -= steps * TURN
					pinch.emit(before.length() / after.length(), steps)
				return
		if f.pinched:
			return
		if at.distance_to(f.first) > 14 * _scale:
			f.moved = true
		if _layout == "target" or _layout == "depot" or _mounted:
			field.emit(at, false)
		elif f.moved:
			pan.emit(at - prev)


func _release(index: int, at: Vector2, canceled: bool) -> void:
	if not index in _fingers:
		return
	var f := _fingers[index]
	_fingers.erase(index)
	var id: String = f.id
	if id == "move":
		move_dir = Vector2.ZERO
	elif id in HELD:
		var key: Key = HELD[id]
		if canceled:
			_tap.erase(key)
			if id in ["attack", "shoot"]:
				aim_dir = Vector2.ZERO
		elif id in ["attack", "shoot"] and not f.sent:
			_stick(id, at)
			_tap[key] = true
		_held.erase(key)
	elif id == "":
		_turn = 0.0
		if not canceled and not f.pinched and (not f.moved or _layout in ["target", "depot"] or _mounted) and target(at) == "":
			cursor = at
			_look_until = Time.get_ticks_msec() + 2400
			field.emit(at, true)
	elif not canceled and id == target(at):
		# Пока герой шёл, под пальцем могла появиться уже другая постройка.
		if f.label == "" or _buttons[id].text == f.label:
			action.emit(id)


func _button(id: String, box: Rect2, title: String, hot := false, enabled := true, font := 24,
		icon := Icon.NONE, caption := "", timer := "") -> void:
	if id not in _buttons:
		var key := TouchKey.new()
		add_child(key)
		_buttons[id] = key
	var pressed := false
	for f: Dictionary in _fingers.values():
		if f.id == id:
			pressed = true
	_buttons[id].present(box, _scale, title, icon, title if icon == Icon.NONE else caption,
		pressed, hot, enabled, font, timer)
	rects[id] = box


func refresh(hud: Hud, h: GameState.Hero) -> void:
	var st := hud.st
	var next := "combat"
	if h == null or st.over != "" or hud.plan.visible or (hud.choice_open() and not hud.placing_depot()):
		next = "hidden"
	elif not h.alive:
		next = "dead"
	elif hud.placing_depot():
		next = "depot"
	elif hud.abilities.selected != 0:
		next = "target"
	elif h.mount >= 0:
		next = "gun"
	elif growth:
		next = "growth"
	if _layout != next:
		# Выбор приёма не должен оборвать движение. Окна и посадка за орудие сбрасывают всё.
		if _layout not in ["combat", "target"] or next not in ["combat", "target"]:
			reset()
		else:
			for index in _fingers.keys():
				if _fingers[index].id != "move":
					_release(index, Vector2.ZERO, true)
		_layout = next
		growth = next == "growth"
		_mounted = next == "gun"
		visible = next != "hidden"
		rects.clear()
	if not visible:
		return
	rects.clear()
	var k := _scale
	var left := Vector2(safe.position.x, safe.end.y)
	var right := safe.end
	var middle := safe.get_center().x
	var center := Vector2(middle, left.y)
	var height := 120.0 * k
	var base := center.y - 145.0 * k
	var span := minf(1020.0 * k, safe.size.x - 828.0 * k)
	_weapon.visible = next == "combat"
	var corner := Vector2(hud.minimap.position.x - 134 * k, safe.position.y + 18)
	_button("pause", Rect2(corner, Vector2.ONE * 120 * k),
		"Настройки" if network_game else "Пауза", false, true, 24, Icon.SETTINGS if network_game else Icon.PAUSE)
	if growth:
		_progress(st, h, hud.abilities.auto_mask)
	else:
		if h.alive:
			rects.move = Rect2(left + Vector2(34, -286) * k, Vector2.ONE * 244 * k)
		if next == "depot":
			if not depot_at.is_finite():
				depot_at = size * 0.5
			_button("place", Rect2(center + Vector2(-270, -150) * k, Vector2(275, 120) * k), "Построить", true, depot_at.is_finite(), 24, Icon.HAMMER, "Построить")
			_button("cancel", Rect2(center + Vector2(20, -150) * k, Vector2(250, 120) * k), "Отмена")
		elif next == "target":
			_button("cancel", Rect2(right + Vector2(-330, -196) * k, Vector2(286, 126) * k), "Отмена", true)
			_button("hint", Rect2(middle - span / 2, base, span, height), "Коснитесь земли, чтобы выбрать цель\nОтпустите палец для применения")
		else:
			_button("plan", Rect2(left + Vector2(24, -444) * k, Vector2(126, 120) * k), "План двора", false, true, 24, Icon.PLAN)
			_button("book", Rect2(left + Vector2(161, -444) * k, Vector2(140, 120) * k), "Дневник", false, true, 24, Icon.BOOK)
			var horn: Array = st.horn_offer(h.id).cmd
			if not horn.is_empty():
				var caption := "Закат"
				if horn.back() == "cancel":
					caption = "Отмена"
				elif horn.back() == "confirm":
					caption = "Принять"
				var title := "Рог · Закат" if caption == "Закат" else caption + " · Закат"
				_button("horn", Rect2(left + Vector2(314, -444) * k, Vector2(126, 120) * k),
					title, true, true, 22, Icon.HORN, caption)
			if h.alive:
				var pad := Rect2(right + Vector2(-274, -276) * k, Vector2.ONE * 228 * k)
				rects.attack = pad
				_cd = h.shoot_cd / h.shoot_interval() if hud.ranged_primary else h.attack_cd / Defs.SWORD_CD
				if _mounted:
					var gun := st.structs[h.mount]
					_cd = gun.cd / maxf(0.001, st.weapon_reload(gun.weapon))
				else:
					_weapon.set_weapon(hud.ranged_primary)
					_weapon.size = Vector2.ONE * 139 * k
					_weapon.position = pad.get_center() - _weapon.size * 0.5
					_button("shoot", Rect2(right + Vector2(-240, -444) * k, Vector2(155, 120) * k),
						"Выстрел", false, h.shoot_cd <= 0, 24, Icon.BOLT, "", _seconds(h.shoot_cd))
					_button("dodge", Rect2(right + Vector2(-404, -284) * k, Vector2(126, 120) * k),
						"Рывок", false, h.dodge_cd <= 0, 24, Icon.BOOT, "", _seconds(h.dodge_cd))
					var weapon := "Меч" if hud.ranged_primary else "Арбалет"
					_button("swap", Rect2(right + Vector2(-404, -150) * k, Vector2(126, 120) * k),
						"Взять " + weapon.to_lower(), false, true, 21, Icon.SWAP, weapon)
				_combat(hud, h, span, base)
	for id in _buttons:
		if id not in rects:
			_buttons[id].hide()
	queue_redraw()


func _seconds(left: float) -> String:
	return "%.1f" % (ceilf(left * 10.0) / 10.0) if left > 0 else ""


func _combat(hud: Hud, h: GameState.Hero, span: float, base: float) -> void:
	var st := hud.st
	var k := _scale
	var mid := safe.get_center().x
	var cells := {}
	var extra := ""
	for line: Array in prompts:
		var id: String = line[0]
		if id in ["E", "B", "R", "C", "F"]:
			var label := String(line[1]).replace("   ·   ", " · ")
			if id == "R":
				label = label.replace("Держи, чтобы ", "Держать\n").replace(" (тратит ", " · ").trim_suffix(")")
			if id == "E" and revive:
				id = "revive"
			cells[id] = [label, line[2]]
		elif extra == "" and (id == "" or (id == "ЛКМ / P" and not _mounted)):
			extra = String(line[1]).replace("[B] ", "").replace(" · B у другой пушки", " · У другой пушки")
	if _mounted:
		_button("hint", Rect2(mid - span / 2, base, span, 120 * k), "Коснитесь цели или ведите метку левым стиком\n" + extra)
	else:
		var p := st.hero_progress(h)
		var spells := []
		for i in 3:
			if h.ability_levels[i] > 0:
				spells.append(i + 1)
		if h.spell != "":
			spells.append(4)
		var width := minf(204 * k, (span - 209 * k) / maxi(1, spells.size()))
		var x := mid - (width * spells.size() + 199 * k) * 0.5
		var points: int = p.points + p.mastery_points
		var status := "Развитие" if points == 0 else "Развитие +%d" % points
		var hp := "%d / %d" % [ceili(h.hp), ceili(h.max_hp)]
		_button("growth", Rect2(x, base, 199 * k, 120 * k), "%s\nУр. %d · %s" % [status, p.level, hp], points > 0, true, 22)
		_buttons.growth.health(clampf(h.hp / h.max_hp, 0.0, 1.0))
		x += 209 * k
		for slot: int in spells:
			var title := ""
			var caption := ""
			var timer := ""
			var icon := Icon.NONE
			var ready := false
			if slot == 4:
				icon = Icon.HEAL if h.spell == "heal" else Icon.METEOR
				caption = "Потрачено" if h.spell_spent else ("Ночью" if not st.is_night() else "1 заряд")
				title = ("Исцеление" if h.spell == "heal" else "Метеорит") + " · " + caption
				ready = st.can_cast_spell(h)
			else:
				icon = TouchKey.technique(h.look, slot)
				title = HeroTechniques.title(h.look, slot)
				caption = "Рывок щитом" if icon == Icon.SHIELD else title
				ready = HeroTechniques.ready(h, slot)
				if h.ability_cd[slot - 1] > 0:
					timer = "%d с" % ceili(h.ability_cd[slot - 1])
				elif hud.abilities.auto_mask & (1 << (slot - 1)):
					caption = "Авто"
			_button(str(slot), Rect2(x, base, width - 10 * k, 120 * k), title, false, ready,
				20 if width < 180 * k else 22, icon, caption, timer)
			x += width
	if not cells.is_empty():
		var width := minf(536 * k, span / cells.size())
		var x := mid - width * cells.size() * 0.5
		for id: String in cells:
			var label: String = cells[id][0]
			_button(id, Rect2(x, base - 132 * k, width - 8 * k, 120 * k), label, true, cells[id][1], 20 if cells.size() > 2 or label.length() > 60 else 24)
			x += width
	elif extra != "" and not _mounted:
		_button("hint", Rect2(mid - span / 2, base - 84 * k, span, 72 * k), extra, false, true, 20)


func _progress(st: GameState, h: GameState.Hero, mask: int) -> void:
	var k := _scale
	var p := st.hero_progress(h)
	var pos := safe.get_center() - Vector2(576, 335) * k
	var stats := "Уровень %d  ·  Опыт %d%s\nОчки приёмов %d  ·  Мастерство %d" % [p.level, p.xp, "" if p.max else " / %d" % p.next, p.points, p.mastery_points]
	_button("stats", Rect2(pos, Vector2(898, 120) * k), stats)
	_button("cancel", Rect2(pos + Vector2(912, 0) * k, Vector2(240, 120) * k), "Закрыть", true)
	for i in 3:
		var offer := st.ability_offer(h, i + 1)
		var at := pos + Vector2(0, 135 + 135 * i) * k
		var ability := "%s · Ур. %d\n%s" % [offer.title, offer.level, offer.text]
		_button("up%d" % i, Rect2(at, Vector2(898, 120) * k), ability, offer.ok, offer.ok, 25,
			TouchKey.technique(h.look, i + 1), ability)
		_button("auto%d" % i, Rect2(at + Vector2(912, 0) * k, Vector2(240, 120) * k), "Авто вкл." if mask & (1 << i) else "Авто выкл.", false, offer.level > 0)
		if st.day > Defs.NIGHTS:
			var m := st.mastery_offer(h, ["health", "damage", "recovery"][i])
			_button("master%d" % i, Rect2(pos + Vector2(388 * i, 540) * k, Vector2(376, 120) * k), "%s +%d%%\nУсилить на %d%%" % [m.title, m.bonus, m.step], m.ok, m.ok)


func _draw() -> void:
	if growth:
		draw_rect(Rect2(Vector2.ZERO, size), Color("160e0dcc"))
	for id: String in ["move", "attack"]:
		if not rects.has(id):
			continue
		var center := rects[id].get_center()
		var radius := rects[id].size.x * 0.5
		var axis := move_dir if id == "move" else aim_dir
		var k := _scale
		var lit := CYAN if axis else GOLD
		draw_circle(center, radius, Color("091624ad"), true, -1, true)
		draw_arc(center, radius - 3 * k, 0, TAU, 80, Color("dbbd84b0"), 3 * k, true)
		draw_arc(center, radius - 13 * k, 0, TAU, 80, Color("dbbd8458"), 2 * k, true)
		for i in 4:
			var d := Vector2.UP.rotated(i * PI / 2)
			var edge := center + d * (radius - 26 * k)
			var side := d.orthogonal() * 12 * k
			draw_colored_polygon([edge + side, edge + d * 16 * k, edge - side, edge + d * 4 * k], lit)
		var knob := center + axis * radius * 0.53 if id == "move" else center
		var r := (48 if id == "move" else 70) * k
		draw_circle(knob, r, Color("122a3df5"), true, -1, true)
		draw_circle(knob, r, lit, false, 3 * k, true)
		draw_circle(knob, r - 7 * k, Color(lit, 0.38), false, 2 * k, true)
		if id == "move":
			draw_set_transform(knob, PI / 4, Vector2.ONE * k)
			draw_rect(Rect2(-12, -12, 24, 24), lit, false, 3, true)
			draw_rect(Rect2(-6, -6, 12, 12), lit)
			draw_set_transform(Vector2.ZERO)
		else:
			draw_arc(center, radius - 3 * k, -PI / 2, -PI / 2 + TAU * clampf(1 - _cd, 0, 1), 80, GOLD, 6 * k, true)
			if _mounted:
				var extent := Vector2.ONE * 92 * k
				draw_texture_rect_region(TouchKey.SHEET, Rect2(center - extent / 2, extent), TouchKey.region(Icon.SIGHT))
		if axis != Vector2.ZERO:
			draw_arc(center, radius - 2 * k, axis.angle() - 0.28, axis.angle() + 0.28, 16, CYAN, 9 * k, true)
