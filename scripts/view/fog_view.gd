class_name FogView
extends Node3D
## Туман войны. Хранит, что разведано и что видно сейчас, и рисует это поверх кадра.
## Растр кругов считает FogMask. Здесь только текстура и ответы seen/known.

## Как часто картинка догоняет маску. Не баланс обзора: правила зрения от этого не зависят.
const _MANY_SOURCES := 24
const _WAIT_FEW := 0.12
const _WAIT_MANY := 0.28

var tex: ImageTexture
var mat: ShaderMaterial

var _mask := FogMask.new()
var _img: Image
var _wait := 0.0
var reveal_all := false


func explored() -> PackedByteArray:
	return _mask.known


func setup(noise_tex: Texture2D, camera: Camera3D, explored_cells: PackedByteArray = PackedByteArray()) -> void:
	if explored_cells.size() == _mask.known.size():
		_mask.known = explored_cells
		for cell in explored_cells.size():
			_mask.data[cell * 2] = explored_cells[cell]
	_img = Image.create_from_data(Defs.GRID, Defs.GRID, false, Image.FORMAT_RG8, _mask.data)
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


## Пора пересчитать маску. Следующий срок ставит update — от числа источников.
func due(dt: float) -> bool:
	_wait -= dt
	return _wait <= 0.0


## sources: Vector3(x, z, радиус обзора)
func update(sources: PackedVector3Array) -> void:
	var changed := _mask.update(sources, reveal_all)
	_wait = _WAIT_MANY if sources.size() >= _MANY_SOURCES else _WAIT_FEW
	if not changed:
		return
	_img.set_data(Defs.GRID, Defs.GRID, false, Image.FORMAT_RG8, _mask.data)
	tex.update(_img)


func seen(x: float, z: float) -> bool:
	return _mask.target[WorldMap.cell_of(x, z)] > 0


func known(x: float, z: float) -> bool:
	return _mask.known[WorldMap.cell_of(x, z)] > 0


func known_cell(cell: int) -> bool:
	return _mask.known[cell] > 0


func seen_cell(cell: int) -> bool:
	return _mask.target[cell] > 0


## За обновление миникарты читаем обе маски целиком без вызовов
## known_cell и seen_cell для каждого пикселя. Формат изображения RGB8.
func shade_minimap(rgb: PackedByteArray) -> void:
	var explored := _mask.known
	var lit := _mask.target
	for cell in explored.size():
		var i := cell * 3
		if explored[cell] == 0:
			rgb[i] = 22
			rgb[i + 1] = 25
			rgb[i + 2] = 32
		elif lit[cell] == 0:
			rgb[i] = int(rgb[i] * 0.62)
			rgb[i + 1] = int(rgb[i + 1] * 0.62)
			rgb[i + 2] = int(rgb[i + 2] * 0.62)
