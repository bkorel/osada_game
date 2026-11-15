class_name FogView
extends Node3D
## Туман войны. Хранит, что разведано и что видно сейчас, и рисует это поверх кадра.

var tex: ImageTexture
var mat: ShaderMaterial

var _known := PackedByteArray()
var _seen := PackedByteArray()
var _target := PackedByteArray()
var _data := PackedByteArray()
var _img: Image
var _wait := 0.0
var reveal_all := false


func setup(noise_tex: Texture2D, camera: Camera3D) -> void:
	var n := Defs.GRID * Defs.GRID
	_known.resize(n)
	_seen.resize(n)
	_target.resize(n)
	_data.resize(n * 2)
	_img = Image.create_from_data(Defs.GRID, Defs.GRID, false, Image.FORMAT_RG8, _data)
	tex = ImageTexture.create_from_image(_img)
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/fog.gdshader")
	mat.set_shader_parameter("fog_tex", tex)
	mat.set_shader_parameter("noise_tex", noise_tex)
	mat.set_shader_parameter("half_size", Defs.HALF)
	mat.render_priority = -100
	var quad := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = Vector2(2, 2)
	quad.mesh = mesh
	quad.material_override = mat
	quad.extra_cull_margin = 16384.0
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.position = Vector3(0, 0, -2)
	camera.add_child(quad)


## Пора пересчитать карту. Источники собирает вызывающий и только тогда.
func due(dt: float) -> bool:
	_wait -= dt
	if _wait > 0.0:
		return false
	_wait = 0.12
	return true


## sources: Vector3(x, z, радиус обзора)
func update(sources: PackedVector3Array) -> void:
	var g := Defs.GRID
	_target.fill(255 if reveal_all else 0)
	for si in sources.size():
		var s := sources[si]
		var r := s.z
		var cx0 := clampi(int(floor((s.x - r + Defs.HALF) / Defs.CELL)), 0, g - 1)
		var cx1 := clampi(int(floor((s.x + r + Defs.HALF) / Defs.CELL)), 0, g - 1)
		var cz0 := clampi(int(floor((s.y - r + Defs.HALF) / Defs.CELL)), 0, g - 1)
		var cz1 := clampi(int(floor((s.y + r + Defs.HALF) / Defs.CELL)), 0, g - 1)
		var r2 := r * r
		for cz in range(cz0, cz1 + 1):
			var dz := (cz + 0.5) * Defs.CELL - Defs.HALF - s.y
			for cx in range(cx0, cx1 + 1):
				var dx := (cx + 0.5) * Defs.CELL - Defs.HALF - s.x
				if dx * dx + dz * dz <= r2:
					_target[cz * g + cx] = 255
	for i in g * g:
		var t := _target[i]
		var v := _seen[i]
		if t > v:
			v = mini(v + 110, 255)
		elif t < v:
			v = maxi(v - 60, 0)
		_seen[i] = v
		if t == 255:
			_known[i] = 255
		_data[i * 2] = _known[i]
		_data[i * 2 + 1] = v
	_img.set_data(g, g, false, Image.FORMAT_RG8, _data)
	tex.update(_img)


func seen(x: float, z: float) -> bool:
	return _target[WorldMap.cell_of(x, z)] > 0


func known(x: float, z: float) -> bool:
	return _known[WorldMap.cell_of(x, z)] > 0


func known_cell(cell: int) -> bool:
	return _known[cell] > 0


func seen_cell(cell: int) -> bool:
	return _target[cell] > 0
