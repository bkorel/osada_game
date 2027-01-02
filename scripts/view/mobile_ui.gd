extends RefCounted
## Одинаковая раскладка для Android и оконного прогона с ключом touch.

const KeyArt := preload("res://scripts/view/touch_key.gd")

static var enabled := OS.has_feature("android") or "touch" in OS.get_cmdline_user_args()


static func compact() -> bool:
	if OS.has_feature("android"):
		var screen := DisplayServer.screen_get_size()
		return minf(screen.x, screen.y) * 160.0 / maxf(DisplayServer.screen_get_dpi(), 1.0) < 600.0
	return DisplayServer.window_get_size().aspect() > 1.8


static func height() -> int:
	return 118 if compact() else 88


static func emblem(b: Button, symbol: KeyArt.Icon) -> Button:
	var art := AtlasTexture.new()
	art.atlas = KeyArt.SHEET
	art.region = KeyArt.region(symbol)
	b.icon = art
	b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_constant_override("icon_max_width", roundi(height() * 0.65))
	b.add_theme_constant_override("h_separation", 18)
	return b


static func button(b: Button, primary: bool = false) -> void:
	b.custom_minimum_size.y = height()
	b.add_theme_font_size_override("font_size", 36 if compact() else 30)
	b.add_theme_color_override("font_color", KeyArt.IVORY)
	b.add_theme_color_override("font_hover_color", KeyArt.IVORY)
	b.add_theme_color_override("font_pressed_color", KeyArt.ICE)
	for state: String in ["normal", "pressed", "hover_pressed", "hover", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("1c4c61") if primary else Color("102336eb")
		style.border_color = KeyArt.GOLD if primary else Color("b4966f")
		style.set_border_width_all(3 if primary else 2)
		if state in ["pressed", "hover_pressed"]:
			style.bg_color = Color("165a71")
			style.border_color = KeyArt.ICE
		elif state == "focus":
			style.draw_center = false
		elif state == "disabled":
			style.bg_color = style.bg_color.darkened(0.25)
		if state != "focus":
			style.shadow_size = 4
			style.shadow_offset.y = 3
			style.shadow_color = Color("060b15a0")
			style.border_width_bottom += 3
		style.set_corner_radius_all(18)
		style.content_margin_left = 22
		style.content_margin_right = 22
		b.add_theme_stylebox_override(state, style)


## Нативный тест нажимает на кнопку после раскладки и системного поворота.
static func log_button(b: Button, key: String) -> void:
	if not OS.has_feature("android"):
		return
	for n in 2:
		await b.get_tree().process_frame
		if not is_instance_valid(b) or not b.is_inside_tree():
			return
	var center := b.get_viewport().get_screen_transform() * b.get_global_transform_with_canvas() * (b.size * 0.5)
	print("OSADA_TAP_", key, " ", roundi(center.x), " ", roundi(center.y))
	if key == "SOLO":
		print("OSADA_MENU_READY ", Defs.VERSION)
