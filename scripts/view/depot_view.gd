extends Node3D
## Открытый помост в одну клетку. Навес отнесён к заднему краю,
## чтобы сверху было видно, что осталось в трёх закромах.

# Места от переднего края в глубину и вверх, в размерах камня или слитка.
const PILE := [Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(0.5, 1), Vector2(1.5, 1), Vector2(1, 2)]

static var _frame: ArrayMesh
static var _gauge: ArrayMesh
var _shed: MeshInstance3D
var _fill: MeshInstance3D
var _ruins: Node3D
var _logs: Array[Node3D] = []
var _stones: Array[Node3D] = []
var _iron: Array[Node3D] = []
static var _ingot: ArrayMesh


func sync(s: GameState.Struct) -> void:
	if _shed == null:
		_shed = MeshInstance3D.new()
		_shed.mesh = frame()
		add_child(_shed)
		_fill = MeshInstance3D.new()
		_fill.mesh = _gauge
		_fill.position = Vector3(-0.9, 1.74, -0.12)
		_fill.rotation.x = 0.24
		_shed.add_child(_fill)
	_shed.visible = s.built and s.alive()
	if not _shed.visible and _ruins == null:
		_ruins = Models.make("ruins_small")
		_ruins.scale = Vector3.ONE * 0.62
		add_child(_ruins)
	if _ruins != null:
		_ruins.visible = not _shed.visible
	# Золотая полоса на навесе меряет один рейс, в том числе смешанный.
	var amount := s.depot_wood + s.depot_stone + s.depot_iron
	_fill.visible = amount > 0
	if _fill.visible:
		_fill.scale.x = minf(1.0, float(amount) / Defs.DEPOT_CART_CAP)
	var logs := _pieces(s.depot_wood)
	var stones := _pieces(s.depot_stone)
	var iron := _pieces(s.depot_iron)
	while _logs.size() < logs:
		var i := _logs.size()
		var timber := Models.make("tree_log")
		timber.scale = Vector3(0.39, 0.41, 0.41)
		timber.rotation.y = PI if i % 2 else 0.0
		timber.position = Vector3(-0.68 + (i % 2) * 0.255, 0.24 + floorf(i / 2.0) * 0.24, 0.05)
		_shed.add_child(timber)
		_logs.append(timber)
	while _stones.size() < stones:
		var i := _stones.size()
		var slot: Vector2 = PILE[i]
		var stone := Models.make("boulder")
		stone.scale = Vector3(0.56, 0.55, 0.52)
		stone.rotation.y = 1.8 * i
		stone.position = Vector3(0, 0.46 + slot.y * 0.35, 0.57 - slot.x * 0.42)
		_shed.add_child(stone)
		_stones.append(stone)
	while _iron.size() < iron:
		var i := _iron.size()
		var slot: Vector2 = PILE[i]
		var bar := MeshInstance3D.new()
		bar.mesh = _iron_bar()
		bar.position = Vector3(0.55, 0.24 + slot.y * 0.19, 0.58 - slot.x * 0.37)
		_shed.add_child(bar)
		_iron.append(bar)
	for i in _logs.size():
		_logs[i].visible = i < logs
	for i in _stones.size():
		_stones[i].visible = i < stones
	for i in _iron.size():
		_iron[i].visible = i < iron


## Первую единицу видно сразу, шестой предмет появляется только на полную телегу.
static func _pieces(amount: int) -> int:
	return 0 if amount == 0 else clampi(floori(float(amount) * PILE.size() / Defs.DEPOT_CART_CAP), 1, PILE.size())


static func _iron_bar() -> ArrayMesh:
	if _ingot == null:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.metallic = 0.45
		mat.roughness = 0.32
		surface.set_material(mat)
		_board(surface, Vector3(0, 0.07, 0), Vector3(0.45, 0.14, 0.32), Color("7190b1").srgb_to_linear())
		_board(surface, Vector3(0, 0.165, 0), Vector3(0.41, 0.05, 0.28), Color("c6e4ff").srgb_to_linear())
		_ingot = surface.commit()
	return _ingot


## Одна сетка на все склады и предварительный вид.
static func frame() -> ArrayMesh:
	if _frame != null:
		return _frame
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(Models.material_for(null))
	var oak := Color("ae6836").srgb_to_linear()
	var honey := Color("dc9950").srgb_to_linear()
	var dark := Color("643820").srgb_to_linear()
	var blue := Color("2763a1").srgb_to_linear()
	var gold := Color("ffcb58").srgb_to_linear()
	var iron := Color("43485a").srgb_to_linear()
	for i in 9:
		_board(surface, Vector3(0, 0.18, (i - 4) * 0.21), Vector3(1.9, 0.12, 0.201), oak if i % 2 else honey)
	for side: float in [-1.0, 1.0]:
		var x := side * 0.89
		_board(surface, Vector3(x, -0.01, 0), Vector3(0.17, 0.3, 1.83), dark)
		_board(surface, Vector3(x, 0.35, 0), Vector3(0.12, 0.22, 1.88), oak)
		_board(surface, Vector3(x, 0.48, 0), Vector3(0.14, 0.05, 1.9), honey)
		for z: float in [-0.8, 0.78]:
			var h := 1.58 if z < 0 else 0.67
			_board(surface, Vector3(x, h * 0.5, z), Vector3(0.17, h, 0.17), dark)
			_board(surface, Vector3(x, h - 0.09, z), Vector3(0.19, 0.1, 0.19), iron)
		_board(surface, Vector3(x, 1.18, -0.52), Vector3(0.11, 0.83, 0.11), oak, Basis(Vector3.RIGHT, 0.75))
		_board(surface, Vector3(x, 1.55, -0.52), Vector3(0.13, 0.13, 0.91), dark)
		_board(surface, Vector3(side * 0.28, 0.37, 0), Vector3(0.055, 0.26, 1.82), dark)
	for i in 5:
		_board(surface, Vector3(0, 0.37 + i * 0.215, -0.82), Vector3(1.7, 0.2, 0.11), dark if i % 2 else oak)
	# Сине-золотой навес замка, с частым рядом отдельных фестонов.
	for i in 9:
		var x := (i - 4) * 0.22
		var tint := blue if i % 4 != 0 else gold
		_board(surface, Vector3(x, 1.75, -0.47), Vector3(0.218, 0.08, 1.04), tint, Basis(Vector3.RIGHT, 0.24))
		_board(surface, Vector3(x, 1.55, 0.03), Vector3(0.204, 0.18 if i % 2 else 0.25, 0.05), tint)
	_board(surface, Vector3(0, 1.9, -0.94), Vector3(2, 0.1, 0.12), honey)
	_board(surface, Vector3(0, 1.72, -0.12), Vector3(1.88, 0.055, 0.23), dark, Basis(Vector3.RIGHT, 0.24))
	_frame = surface.commit()
	# Начало полосы остаётся у левого края при любом заполнении.
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(Models.material_for(null))
	_board(surface, Vector3(0.9, 0.025, 0), Vector3(1.8, 0.025, 0.16), gold)
	_gauge = surface.commit()
	return _frame


static func _board(surface: SurfaceTool, at: Vector3, size: Vector3, tint: Color, axes := Basis.IDENTITY) -> void:
	var box := BoxMesh.new()
	box.size = size
	var arrays := box.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	surface.set_color(tint)
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		surface.set_normal(axes * normals[i])
		surface.add_vertex(at + axes * points[i])
