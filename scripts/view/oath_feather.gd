extends MeshInstance3D
## Один двусторонний силуэт с тёплым стержнем. На месте останется перо
## напарника, но после своей клятвы я его больше не вижу.


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var shape := SurfaceTool.new()
	shape.begin(Mesh.PRIMITIVE_TRIANGLES)
	shape.set_material(mat)
	var stem := Vector3(0.54, 0.84, 0)
	var across := Vector3(0.84, -0.54, 0)
	shape.set_color(Color("#fff9bd"))
	shape.add_vertex(-stem * 0.92)
	shape.add_vertex(stem * 0.86 - across * 0.035)
	shape.add_vertex(stem * 0.86 + across * 0.035)
	for signum: float in [-1.0, 1.0]:
		for i in 8:
			var root := stem * (i * 0.15 - 0.62)
			var width := sin((i + 1.0) * PI / 9.0) * 0.31
			shape.set_color(Color("#ff6826") if signum > 0 else Color("#ffae26"))
			shape.add_vertex(root)
			shape.add_vertex(root + stem * 0.21)
			shape.set_color(Color("#fff598"))
			shape.add_vertex(root + stem * 0.49 + across * signum * width)
	mesh = shape.commit()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mark := Label3D.new()
	mark.text = "[J]  Перо Феникса"
	mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.font_size = 42
	mark.pixel_size = 0.011
	mark.outline_size = 10
	mark.modulate = Color("#ffdd94")
	mark.position.y = 1.55
	add_child(mark)
