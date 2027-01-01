extends Node3D
## Три знака на полянах и один переносимый камень, без коллизий.

const CartView := preload("res://scripts/view/cart_view.gd")
const TINT := [Color("#ffc36d"), Color("#93f792"), Color("#7feaff")]
const LEGEND := ["Волчий след", "Сердце рощи", "Камень алтаря"]
const WOOD := Color("#6f462b")
const EDGE := Color("#f1af45")
const SLATE := Color("#464554")
const LIMESTONE := Color("#cbbbb0")

var _signs: Array[MeshInstance3D] = []
var _stone: MeshInstance3D
var _time := 0.0


func _init() -> void:
	for q in LEGEND.size():
		_signs.append(_make_sign(q))
	_stone = _make_sign(-1)


func sync(st: GameState, h: GameState.Hero, fog: FogView, dt: float) -> void:
	visible = h != null and h.alive and st.over == "" and not st.wild_sites.is_empty()
	if not visible:
		return
	_time += dt
	var book: Dictionary = st.wild.get(h.look, {})
	_stone.hide()
	for q in _signs.size():
		var data: Dictionary = book.get(q, {})
		var p := WildQuests.point(st, q, data)
		var sign := _signs[q]
		sign.visible = p.is_finite() and fog.seen(p.x, p.z)
		var carrying: bool = data.get("carrying", false)
		if q == WildQuests.ALTAR:
			_stone.visible = sign.visible or (carrying and fog.seen(h.pos.x, h.pos.z))
			if _stone.visible:
				var height := 2.45 if carrying else 1.68
				if data.has("drop"):
					height = 0.73
					sign.hide()
				_stone.position = (h.pos if carrying else p) + Vector3.UP * (height + 0.1 * sin(_time * 2.4))
				_stone.rotation.y = _time
		if not sign.visible:
			continue
		sign.position = p


func _make_sign(q: int) -> MeshInstance3D:
	var parts := SurfaceTool.new()
	parts.begin(Mesh.PRIMITIVE_TRIANGLES)
	parts.set_material(UnitView._writer_for(Models.material_for(null)))
	match q:
		WildQuests.HUNT:
			_tracks(parts)
		WildQuests.GROVE:
			_sapling(parts)
		WildQuests.ALTAR:
			_altar(parts)
		_:
			_cone(parts, Vector3(0, -0.21, 0), 0.0, 0.34, 0.42, Color("#1993af"))
			_cone(parts, Vector3(0, 0.16, 0), 0.34, 0.0, 0.32, TINT[2])
	parts.index()
	var sign := MeshInstance3D.new()
	sign.mesh = parts.commit()
	# Кроны непрозрачны. Силуэт как у героя за стеной, с той же проверкой тумана.
	UnitView._ensure_overlay()
	sign.material_overlay = UnitView._overlay.next_pass
	sign.set_instance_shader_parameter("xray", Color(TINT[WildQuests.ALTAR if q < 0 else q], 0.66))
	sign.set_instance_shader_parameter("is_hero", true)
	sign.hide()
	add_child(sign)
	return sign


func _cone(parts: SurfaceTool, p: Vector3, foot: float, tip: float, height: float, tint: Color, lean: float = 0.0) -> void:
	var cone := CylinderMesh.new()
	cone.radial_segments = 8
	cone.rings = 1
	cone.bottom_radius = foot
	cone.top_radius = tip
	cone.height = height
	CartView._stamp(parts, cone, Transform3D(Basis(Vector3.BACK, lean), p), tint.srgb_to_linear())


func _tracks(parts: SurfaceTool) -> void:
	# Два отпечатка, обведённые охрой, и резная метка выше папоротника.
	for i in 2:
		var at := Vector3(-0.65 + i * 0.8, 0.11, 0.72 - 0.56 * i)
		_cone(parts, at, 0.36, 0.31, 0.15, TINT[0])
		for j in 4:
			var dir := Vector3.FORWARD.rotated(Vector3.UP, (j - 1.5) * 0.61)
			_cone(parts, at + dir * 0.52, 0.145, 0.11, 0.15, TINT[0])
	var post := Vector3(0.79, 0, -0.93)
	_cone(parts, post + Vector3.UP * 0.82, 0.14, 0.10, 2.1, WOOD)
	_cone(parts, post + Vector3.UP * 1.91, 0.14, 0.0, 0.34, EDGE)
	var board := post + Vector3(0, 1.27, 0.18)
	var axes := Basis(Vector3.RIGHT, -0.74)
	CartView._box(parts, board, Vector3(1.26, 1.17, 0.14), WOOD.srgb_to_linear(), axes)
	for i in [0, 1, 2, 3, 4]:
		var p := Vector3(0, -0.18, 0.10)
		var r := 0.265
		if i < 4:
			p += Vector3.UP.rotated(Vector3.BACK, (i - 1.5) * 0.65) * 0.5
			r = 0.12
		CartView._box(parts, board + axes * p, Vector3(r * 1.55, r * 1.7, 0.08), TINT[0].srgb_to_linear(), axes)


func _sapling(parts: SurfaceTool) -> void:
	_cone(parts, Vector3(0, 0.78, 0), 0.24, 0.12, 1.7, WOOD)
	for i in 10:
		var p := Vector3.BACK.rotated(Vector3.UP, i * TAU / 10.0) * 1.04
		_cone(parts, p + Vector3.UP * 0.11, 0.31, 0.17, 0.47, LIMESTONE)
		_cone(parts, p + Vector3.UP * 0.37, 0.15, 0.12, 0.06, EDGE)
	for i in [-1, 0, 1]:
		var at := Vector3(i * 0.56, 1.54 if i != 0 else 2.13, i * 0.22)
		_cone(parts, at * 0.55, 0.09, 0.05, 1.28, WOOD, i * -0.5)
		_cone(parts, at - Vector3.UP * 0.21, 0.12, 0.54, 0.42, Color("#37844c"))
		_cone(parts, at + Vector3.UP * 0.32, 0.54, 0.0, 0.64, TINT[1], i * -0.19)


func _altar(parts: SurfaceTool) -> void:
	_cone(parts, Vector3(0, 0.05, 0), 1.08, 0.89, 0.36, SLATE)
	_cone(parts, Vector3(0, 0.30, 0), 0.91, 0.88, 0.15, LIMESTONE)
	_cone(parts, Vector3(0, 0.60, 0), 0.61, 0.51, 0.46, SLATE)
	_cone(parts, Vector3(0, 0.80, 0), 0.57, 0.60, 0.10, EDGE)
	_cone(parts, Vector3(0, 0.96, 0), 0.6, 0.81, 0.24, LIMESTONE)
	_cone(parts, Vector3(0, 1.09, 0), 0.59, 0.59, 0.04, SLATE)
	for i in 8:
		var p := Vector3.BACK.rotated(Vector3.UP, i * TAU / 8.0) * 0.69
		_cone(parts, p + Vector3.UP * 1.11, 0.105, 0.06, 0.14, TINT[2])
