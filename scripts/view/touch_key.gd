extends Control
## Рисунок и подпись живут внутри исходной зоны касания. Иконки запечены
## при импорте в одну текстуру, на каждом кадре SVG заново не разбирается.

enum Icon {
	NONE = -1, PLAN, BOOK, HORN, BOLT,
	BOOT, SWAP, SPIN, SHIELD,
	RALLY, FAN, RECOIL, RAIN,
	HEAL, METEOR, SIGHT, HAMMER,
	SOLO, DUO, SETTINGS, DAWN, PAUSE
}
const ROUND_KEYS := [Icon.PLAN, Icon.BOOK, Icon.BOLT, Icon.BOOT, Icon.PAUSE, Icon.SETTINGS]
const SHORT := {
	Icon.SPIN: "Удар", Icon.SHIELD: "Щит", Icon.RALLY: "Клич",
	Icon.FAN: "Веер", Icon.RECOIL: "Отскок", Icon.RAIN: "Дождь",
}
const SHEET := preload("res://assets/ui/touch.svg")
const GOLD := Color("ffda8a")
const IVORY := Color("fff3d7")
const ICE := Color("a1f5ff")

var text := ""
var icon := Icon.NONE
var _caption := Label.new()
var _frame := StyleBoxFlat.new()
var _inset := StyleBoxFlat.new()
var _meter := -1.0
var _pressed := false
var _hot := false
var _enabled := true
var _k := 0.0
var _timer := ""
var _full_caption := ""
var _side := false


static func region(symbol: Icon) -> Rect2:
	var cell := SHEET.get_width() / 4.0
	return Rect2((symbol % 4) * cell, floorf(symbol / 4.0) * cell, cell, cell)


static func technique(look: String, slot: int) -> Icon:
	var first := Icon.FAN if look == "hero_red" else Icon.SPIN
	return (first + slot - 1) as Icon


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_caption.mouse_filter = MOUSE_FILTER_IGNORE
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_caption.clip_text = true
	add_child(_caption)
	_inset.draw_center = false


func present(box: Rect2, k: float, title: String, symbol: Icon, caption: String,
		pressed: bool, hot: bool, enabled: bool, font: int, timer: String) -> void:
	position = box.position
	if _timer != timer:
		_timer = timer
		queue_redraw()
	if _k != k or size != box.size or icon != symbol or _pressed != pressed or _hot != hot \
			or _enabled != enabled or text != title or _full_caption != caption \
			or _caption.get_theme_font_size("font_size") != roundi(font * k):
		size = box.size
		_k = k
		text = title
		accessibility_name = title
		icon = symbol
		_pressed = pressed
		_hot = hot
		_enabled = enabled
		_side = icon != Icon.NONE and box.size.x > box.size.y * 2
		_full_caption = caption
		_caption.text = caption
		_caption.add_theme_font_size_override("font_size", roundi(font * k))
		_caption.add_theme_color_override("font_color", ICE if pressed else (GOLD if hot else IVORY))
		_caption.visible = caption != ""
		_caption.position = Vector2(8, 0) * k
		_caption.size = size - Vector2(16, 0) * k
		_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if _side else HORIZONTAL_ALIGNMENT_CENTER
		if _side:
			_caption.position.x += 108 * k
			_caption.size.x -= 118 * k
		elif icon != Icon.NONE:
			_caption.position.y += 69 * k
			_caption.size.y -= 75 * k
			# На узкой кнопке название приёма не должно обрываться посреди слова.
			if icon in SHORT or caption == "Потрачено":
				var face := _caption.get_theme_font("font")
				var px := _caption.get_theme_font_size("font_size")
				if face.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > _caption.size.x - 6 * k:
					_caption.text = SHORT.get(icon, "Пусто")
		_style()
		queue_redraw()
	show()


func health(fraction: float) -> void:
	if _meter != fraction:
		_meter = fraction
		queue_redraw()


func _style() -> void:
	var ring := icon in ROUND_KEYS
	var edge := ICE if _pressed else (GOLD if _hot else Color("c9aa75"))
	var radius := roundi((58 if ring else 19) * _k)
	_frame.set_corner_radius_all(radius)
	_frame.corner_detail = 12
	_frame.set_border_width_all(maxi(2, roundi(3 * _k)))
	_frame.bg_color = Color("165a71fa") if _pressed else (Color("47291bf5") if _hot else Color("102336ed"))
	_frame.border_color = edge
	_frame.shadow_size = roundi(5 * _k)
	_frame.shadow_offset = Vector2(0, 3) * _k
	_frame.shadow_color = Color("070c18bf")
	_inset.set_corner_radius_all(radius - roundi(7 * _k))
	_inset.corner_detail = 12
	_inset.set_border_width_all(maxi(1, roundi(2 * _k)))
	_inset.border_color = Color(edge, 0.4)
	modulate.a = 1.0 if _enabled else 0.86


func _draw() -> void:
	var face := Rect2(Vector2.ZERO, size).grow(-2 * _k)
	if icon in ROUND_KEYS:
		face.position.x += (size.x - size.y) / 2
		face.size.x = face.size.y
	if _pressed:
		face = face.grow(-3 * _k)
	draw_style_box(_frame, face)
	draw_style_box(_inset, face.grow(-7 * _k))
	var center := face.get_center()
	if icon == Icon.PAUSE:
		var k := _k * (0.91 if _pressed else 1.0)
		for offset: float in [-16.0, 16.0]:
			var bar := Rect2(center + Vector2(offset - 9, -26) * k, Vector2(18, 52) * k)
			draw_rect(bar, ICE if _pressed else GOLD)
			draw_rect(Rect2(bar.position, Vector2(bar.size.x, 5 * k)), IVORY)
	elif icon != Icon.NONE:
		var d := 83.0 if _side or not _caption.visible else 68.0
		if _side:
			center.x = 58 * _k
		elif _caption.visible:
			center.y = 42 * _k
		if _pressed:
			d *= 0.91
		var extent := Vector2.ONE * d * _k
		var tint := Color("61748d") if _timer != "" else Color.WHITE
		draw_texture_rect_region(SHEET, Rect2(center - extent / 2, extent), region(icon), tint)
	if _timer != "":
		var font := get_theme_default_font()
		var px := roundi(32 * _k)
		var at := Vector2(0, center.y + px * 0.34)
		draw_string_outline(font, at, _timer, HORIZONTAL_ALIGNMENT_CENTER, size.x, px, 8, Color("091522"))
		draw_string(font, at, _timer, HORIZONTAL_ALIGNMENT_CENTER, size.x, px, IVORY)
	if _meter >= 0:
		var bar := Rect2(Vector2(19, 14) * _k, Vector2(size.x - 38 * _k, 10 * _k))
		draw_rect(bar.grow(2 * _k), Color("080e19"))
		draw_rect(bar, Color("602334"))
		bar.size.x *= _meter
		draw_rect(bar, Color("ee4c42"))
		bar.size.y *= 0.34
		draw_rect(bar, Color("ff9774"))
