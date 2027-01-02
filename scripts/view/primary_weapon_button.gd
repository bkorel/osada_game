extends Button
## Кнопка основного оружия. Выбор значка и обработка pressed остаются у HUD.

const KEY := "V"
const SHADOW := Color("180f11")
const BRONZE := Color("915120")
const GOLD := Color("ecad48")
const LIGHT := Color("ffedaa")
const STEEL := Color("8ba6c8")
const SILVER := Color("e6faff")

var _ranged := false
var icon_only := false


func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(72, 72)
	size = Vector2(94, 94)
	add_theme_stylebox_override("normal", _style("241e18ef", "ad8953"))
	add_theme_stylebox_override("hover", _style("453320f5", "f7cc80"))
	var active := _style("62421bf5", "ffda83")
	add_theme_stylebox_override("pressed", active)
	add_theme_stylebox_override("hover_pressed", active)
	add_theme_stylebox_override("disabled", _style("171513e8", "6d6151"))


func _style(bg: String, edge: String) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(bg)
	box.border_color = Color(edge)
	box.set_border_width_all(2)
	box.set_corner_radius_all(7)
	return box


func set_weapon(ranged: bool) -> void:
	if _ranged != ranged:
		_ranged = ranged
		queue_redraw()


func _draw() -> void:
	# Рисунок вписан в квадрат 100×100. Надпись оставляем в пикселях экрана.
	var k := minf(size.x, size.y) / 100.0
	var center := size * 0.5
	var down := get_draw_mode() in [DRAW_PRESSED, DRAW_HOVER_PRESSED]
	draw_set_transform(center, 0, Vector2.ONE * k)
	var glow := Color("ff873206") if _ranged else Color("57aeff06")
	for radius in range(41, 8, -2):
		draw_circle(Vector2.ZERO, radius, glow, true, -1, true)
	if not icon_only:
		draw_arc(Vector2.ZERO, 39, 0, TAU, 64, Color("f5c67055"), 1.2, true)
		for corner in [Vector2(-40, -40), Vector2(40, -40), Vector2(-40, 40)]:
			draw_circle(corner, 2.8, BRONZE, true, -1, true)
			draw_circle(corner - Vector2(0.5, 0.7), 1.8, LIGHT, true, -1, true)

	var offset := Vector2(0, 2) if down else Vector2.ZERO
	if _ranged:
		offset -= Vector2(3, 3)
	draw_set_transform(center + offset * k, PI / 4, Vector2.ONE * k)
	if _ranged:
		_draw_crossbow()
	else:
		_draw_sword()
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if not icon_only:
		_draw_key(k)
	if disabled:
		draw_rect(Rect2(Vector2(2, 2), size - Vector2(4, 4)), Color("17151399"))


func _draw_key(k: float) -> void:
	var side := roundf(23 * k)
	var badge := Rect2((size - Vector2.ONE * (side + 5 * k)).round(), Vector2.ONE * side)
	draw_rect(badge.grow(1), SHADOW)
	draw_rect(badge, Color("241e18"))
	draw_rect(badge, Color("e3b65e"), false, 1.0)
	var font := get_theme_font("font")
	var pixels := roundi(18 * k)
	var baseline := badge.position + Vector2(0, roundf((side + font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5))
	draw_string(font, baseline, KEY, HORIZONTAL_ALIGNMENT_CENTER, side, pixels, Color("ffda83"))


func _shape(points: PackedVector2Array, fill: Color, edge := SHADOW) -> void:
	draw_colored_polygon(points, fill)
	points.append(points[0])
	draw_polyline(points, edge, 2.2, true)


func _draw_sword() -> void:
	_shape([Vector2(0, -52), Vector2(8, -35), Vector2(10, 21),
			Vector2(-10, 21), Vector2(-8, -35)], STEEL)
	draw_colored_polygon([Vector2(0, -51), Vector2(0, 20),
			Vector2(-9, 20), Vector2(-7, -35)], SILVER)
	draw_colored_polygon([Vector2(0, -46), Vector2(6, -33),
			Vector2(7, 17), Vector2(0, 20)], Color("5082ae"))
	draw_line(Vector2(0, -46), Vector2(0, 15), Color.WHITE, 1.6, true)
	draw_line(Vector2(7, -34), Vector2(9, 16), SILVER, 1.5, true)
	draw_colored_polygon([Vector2(0, -16), Vector2(3, 8),
			Vector2(0, 15), Vector2(-3, 8)], Color("235382"))
	draw_line(Vector2(-6, -29), Vector2(5, -24), Color("ffffffa0"), 3, true)
	draw_line(Vector2(-6, -23), Vector2(5, -18), Color("ffffffa0"), 1.5, true)

	draw_line(Vector2(0, 20), Vector2(0, 43), SHADOW, 13, true)
	draw_line(Vector2(0, 21), Vector2(0, 43), Color("803631"), 9, true)
	for y in [28, 33, 38]:
		draw_line(Vector2(-4, y - 2), Vector2(4, y + 1), Color("f38959"), 2, true)
	_shape([Vector2(-24, 11), Vector2(-8, 16), Vector2(8, 16), Vector2(24, 11),
			Vector2(21, 21), Vector2(8, 23), Vector2(0, 27), Vector2(-8, 23),
			Vector2(-21, 21)], GOLD)
	draw_polyline([Vector2(-21, 14), Vector2(-9, 18), Vector2(9, 18),
			Vector2(21, 14)], LIGHT, 2.5, true)
	draw_polyline([Vector2(-20, 20), Vector2(0, 22), Vector2(20, 20)], BRONZE, 2.5, true)
	draw_circle(Vector2(0, 43), 7.5, SHADOW, true, -1, true)
	draw_circle(Vector2(0, 43), 6, GOLD, true, -1, true)
	draw_circle(Vector2(-1, 42), 4, LIGHT, true, -1, true)
	draw_circle(Vector2(0, 43), 3, Color("2570b3"), true, -1, true)
	_shape([Vector2(0, 10), Vector2(9, 19), Vector2(0, 28), Vector2(-9, 19)], GOLD, BRONZE)
	_shape([Vector2(0, 13), Vector2(6, 19), Vector2(0, 25), Vector2(-6, 19)], Color("1454aa"), LIGHT)
	draw_colored_polygon([Vector2(0, 14), Vector2(4, 19), Vector2(-4, 19)], Color("6cf3ff"))


func _draw_crossbow() -> void:
	var cord: PackedVector2Array = [Vector2(-36, 14), Vector2(0, 24), Vector2(36, 14)]
	draw_polyline(cord, SHADOW, 4, true)
	draw_polyline(cord, LIGHT, 1.8, true)
	for sign_x in [-1, 1]:
		var arm: PackedVector2Array = [Vector2(0, -19), Vector2(15, -17),
				Vector2(27, -10), Vector2(34, 1), Vector2(36, 14)]
		for i in arm.size():
			arm[i].x *= sign_x
		draw_polyline(arm, SHADOW, 12, true)
		draw_polyline(arm, Color("93411d"), 8.5, true)
		draw_polyline(arm, GOLD, 5, true)
		draw_polyline(arm, LIGHT, 1.8, true)
		for i in [1, 4]:
			draw_circle(arm[i], 5, SHADOW, true, -1, true)
			draw_circle(arm[i], 3.8, STEEL, true, -1, true)
			draw_circle(arm[i] - Vector2(0.8, 0.8), 2, SILVER, true, -1, true)

	_shape([Vector2(-9, -24), Vector2(9, -24), Vector2(7, 26),
			Vector2(11, 47), Vector2(-11, 47), Vector2(-7, 26)], Color("87401d"))
	draw_colored_polygon([Vector2(-8, -22), Vector2(0, -22), Vector2(0, 46),
			Vector2(-9, 46), Vector2(-6, 26)], Color("e48337"))
	draw_line(Vector2(-7, -21), Vector2(-5, 25), LIGHT, 1.8, true)
	draw_line(Vector2(0, -21), Vector2(0, 22), SHADOW, 8, true)
	draw_circle(Vector2(0, 36), 4, BRONZE, true, -1, true)
	draw_circle(Vector2(0, 36), 2.5, GOLD, true, -1, true)
	for y in [-21, 25, 46]:
		draw_rect(Rect2(-11, y - 3, 22, 6), BRONZE)
		draw_rect(Rect2(-11, y - 3, 22, 3), LIGHT)
	draw_line(Vector2(0, -39), Vector2(0, 21), SILVER, 3.5, true)
	_shape([Vector2(0, -51), Vector2(10, -29), Vector2(0, -33), Vector2(-10, -29)], STEEL)
	draw_colored_polygon([Vector2(0, -48), Vector2(0, -34), Vector2(-8, -31)], SILVER)
	for sign_x in [-1, 1]:
		draw_colored_polygon([Vector2(0, 0), Vector2(7 * sign_x, 7),
				Vector2(7 * sign_x, 21), Vector2(0, 16)], Color("ef4734"))
		draw_line(Vector2(0, 0), Vector2(7 * sign_x, 7), Color("ffb690"), 2, true)
	draw_line(Vector2(0, 0), Vector2(0, 21), LIGHT, 2, true)
