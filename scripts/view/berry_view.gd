extends Node3D
## Плодоносящая малина. Куст и метка используют общие ресурсы на всю поляну.

var _bushes: Array[MeshInstance3D] = []
var _mesh: ArrayMesh
var _icon: Texture2D


func sync(berries: PackedVector3Array, fog: FogView) -> void:
	if _mesh == null and not berries.is_empty():
		_mesh = _make_bush()
		_icon = _make_icon()
	while _bushes.size() < berries.size():
		var bush := MeshInstance3D.new()
		bush.mesh = _mesh
		var mark := Sprite3D.new()
		mark.texture = _icon
		mark.pixel_size = 0.59 / _icon.get_width()
		mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		mark.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mark.position.y = 2.81
		bush.add_child(mark)
		add_child(bush)
		_bushes.append(bush)
	for i in _bushes.size():
		var bush := _bushes[i]
		if i >= berries.size():
			bush.visible = false
			continue
		var p := berries[i]
		if bush.position != p:
			bush.position = p
			# После сбора соседнего куста индекс может смениться, поворот должен остаться.
			bush.rotation.y = p.x * 2.4 + p.z * 1.7
		bush.visible = fog.known(p.x, p.z)


func _make_bush() -> ArrayMesh:
	var leaves := SurfaceTool.new()
	var fruit := SurfaceTool.new()
	for part: SurfaceTool in [leaves, fruit]:
		part.begin(Mesh.PRIMITIVE_TRIANGLES)
		part.set_smooth_group(-1)
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		if part == leaves:
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.roughness = 0.9
		else:
			# Сохранить красный и на теневой стороне куста.
			mat.roughness = 0.42
			mat.metallic_specular = 0.22
			mat.emission_enabled = true
			mat.emission = Color("a00525")
			mat.emission_energy_multiplier = 0.20
		part.set_material(mat)

	# Кисти свисают с концов побегов, над тёмным нижним ярусом листьев.
	for i in 9:
		var angle := i * TAU / 9.0
		var out := Vector3(cos(angle), 0, sin(angle))
		var side := out.cross(Vector3.UP)
		var crown := out * (0.53 + 0.12 * sin(i * 3.5))
		crown.y = 0.77 + 0.16 * sin(i * 2.2)
		var root := out * 0.12 - Vector3.UP * 0.06
		leaves.set_color(Color("61442b"))
		var foot := side * 0.04
		var twig := side * 0.016
		for v: Vector3 in [root - foot, root + foot, crown - twig, crown - twig, root + foot, crown + twig]:
			leaves.add_vertex(v)
		for j in 3:
			var base := crown * (0.34 + 0.33 * j)
			_fan(leaves, base, angle + j, 0.58 - 0.06 * j)
		_berry(fruit, crown + out * 0.24 + Vector3.UP * 0.09, 0.1)
		if i % 2 == 0:
			_berry(fruit, crown + out * 0.13 + side * 0.23 + Vector3.UP * 0.16, 0.081)
	for i in 3:
		var angle := i * TAU / 3.0 + 0.6
		var top := Vector3(cos(angle) * 0.18, 1.02 + i * 0.07, sin(angle) * 0.18)
		_fan(leaves, top, angle, 0.43)
		_berry(fruit, top + Vector3.UP * 0.13, 0.105)
	leaves.generate_normals()
	fruit.generate_normals()
	return fruit.commit(leaves.commit())


func _fan(st: SurfaceTool, base: Vector3, angle: float, length: float) -> void:
	for i in 5:
		var a := angle + i * TAU / 5.0
		var axis := Vector3(cos(a), 0, sin(a)) * length
		var width := Vector3.UP.cross(axis) * 0.34
		var mid := base + axis * 0.45
		var ridge := mid + Vector3.UP * 0.15
		var tip := base + axis + Vector3.UP * (0.15 * sin(a * 3.7) - 0.06)
		var green := Color("125338").lerp(Color("91cc36"), base.y * 0.54 + 0.18 * cos(a) + 0.13)
		st.set_color(green)
		for v: Vector3 in [base, mid + width, ridge, ridge, mid + width, tip]:
			st.add_vertex(v)
		st.set_color(green.darkened(0.18))
		for v: Vector3 in [base, ridge, mid - width, ridge, tip, mid - width]:
			st.add_vertex(v)


func _berry(st: SurfaceTool, center: Vector3, r: float) -> void:
	# Два венца костянок сужаются к кончику ягоды.
	for i in 9:
		var a := TAU * i / 5.0 if i < 5 else TAU * (i - 5) / 3.0 + 0.4
		var offset := Vector3(cos(a), 0, sin(a)) * 0.86
		if i >= 5:
			offset = offset * 0.67 + Vector3.DOWN * 0.71
		if i == 8:
			offset = Vector3(0, -1.42, 0)
		var p := center + offset * r
		var red := Color("fb0c26") if i < 5 else Color("c40524")
		for j in 4:
			var left := p + Vector3.RIGHT.rotated(Vector3.UP, j * PI / 2.0) * r
			var right := p + Vector3.RIGHT.rotated(Vector3.UP, (j + 1) * PI / 2.0) * r
			st.set_color(Color("ff9779") if j == 2 and i % 3 == 0 else red)
			for v: Vector3 in [left, p + Vector3.UP * r, right]:
				st.add_vertex(v)
			st.set_color(red.darkened(0.32))
			for v: Vector3 in [right, p - Vector3.UP * r, left]:
				st.add_vertex(v)


func _make_icon() -> Texture2D:
	var img := Image.new()
	img.load_svg_from_string("""
	<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 64 64">
		<path fill="#94142c" stroke="#fff1bc" stroke-width="4" stroke-linejoin="round"
			d="M32 14 Q26 4 9 6 L16 20 Q4 27 13 39 Q12 47 22 51 Q32 68 42 51 Q52 47 51 39 Q60 27 48 20 L55 6 Q38 4 32 14Z"/>
		<path fill="#91d739" d="M32 19 Q24 6 11 8 Q15 21 32 19 Q47 23 53 8 Q39 6 32 19"/>
		<g fill="#ff2445">
			<circle cx="18" cy="30" r="7"/><circle cx="32" cy="28" r="8"/><circle cx="46" cy="30" r="7"/>
			<circle cx="24" cy="42" r="7"/><circle cx="39" cy="42" r="7"/><circle cx="32" cy="52" r="6"/>
		</g>
		<circle cx="29" cy="25" r="3" fill="#fff3cd"/><circle cx="16" cy="28" r="2" fill="#ffc297"/>
	</svg>""")
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
