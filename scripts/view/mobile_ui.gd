extends RefCounted
## Одинаковая раскладка для Android и оконного прогона с ключом touch.

static var enabled := OS.has_feature("android") or "touch" in OS.get_cmdline_user_args()


static func compact() -> bool:
	if OS.has_feature("android"):
		var screen := DisplayServer.screen_get_size()
		return minf(screen.x, screen.y) * 160.0 / maxf(DisplayServer.screen_get_dpi(), 1.0) < 600.0
	return DisplayServer.window_get_size().aspect() > 1.8


static func height() -> int:
	return 118 if compact() else 88


static func button(b: Button, primary: bool = false) -> void:
	b.custom_minimum_size.y = height()
	b.add_theme_font_size_override("font_size", 36 if compact() else 30)
	for state: String in ["normal", "pressed", "hover", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#235263") if primary else Color("#233443")
		if state == "pressed":
			style.bg_color = style.bg_color.lightened(0.22)
		elif state == "focus":
			style.draw_center = false
		elif state == "disabled":
			style.bg_color = style.bg_color.darkened(0.25)
		style.border_color = Color("#edc583") if primary else Color("#65828b")
		style.set_border_width_all(3 if primary else 2)
		style.set_corner_radius_all(12)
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
