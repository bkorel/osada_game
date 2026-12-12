extends Node3D
## Курсор стройки. Подсветка и щелчок запрашивают одно и то же предложение.

const DepotView := preload("res://scripts/view/depot_view.gd")
const GREEN := Color("58f8a0")
const RED := Color("ff6755")

var _next_check := 0
var _cell := -1
var _ghost := StandardMaterial3D.new()
var _edge := StandardMaterial3D.new()


func _ready() -> void:
	visible = false
	_ghost.no_depth_test = true
	_part(DepotView.frame(), _ghost)
	# Контур клетки остаётся виден даже под кроной дерева.
	var outline := ImmediateMesh.new()
	outline.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1)]:
		for inset: float in [0.0, 0.095]:
			outline.surface_add_vertex(Vector3(corner.x, 0.08, corner.y) * (Defs.CELL * 0.5 - inset))
	outline.surface_end()
	_edge.no_depth_test = true
	_edge.cull_mode = BaseMaterial3D.CULL_DISABLED
	_edge.render_priority = 1
	_part(outline, _edge)


func _part(mesh: Mesh, mat: StandardMaterial3D) -> void:
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = mat
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)


func preview(hud: Hud, terrain: TerrainView, cam: Camera3D, mouse: Vector2, confirm: bool = false) -> Dictionary:
	var h: GameState.Hero = hud.st.heroes.get(hud.my_id)
	if h == null or not h.alive or hud.st.over != "":
		visible = false
		return {}
	var hit: Variant = null
	if get_viewport().get_visible_rect().has_point(mouse) and not hud.over_panel(mouse):
		hit = terrain.pick(cam.project_ray_origin(mouse), cam.project_ray_normal(mouse))
	if hit == null:
		visible = false
		hud.depot_status({})
		return {}
	# На свободном месте предложение ищет путь к замку. Повторяем при смене
	# клетки, по таймеру из-за движущихся фигур и всегда при самом щелчке.
	var outside := absf(hit.x) >= Defs.HALF or absf(hit.z) >= Defs.HALF
	var cell := -1 if outside else WorldMap.cell_of(hit.x, hit.z)
	var now := Time.get_ticks_msec()
	if visible and not confirm and not outside and cell == _cell and now < _next_check:
		return {}
	_cell = cell
	_next_check = now + 120
	var offer: Dictionary = hud.st.depot_offer(h, hit)
	position = offer.pos
	if outside:
		position = Vector3(hit.x, hud.st.map.height_any(hit.x, hit.z), hit.z)
	var tint := GREEN if offer.ok else RED
	_ghost.albedo_color = Color(tint, 0.34)
	_edge.albedo_color = Color(tint, 0.95)
	visible = true
	hud.depot_status(offer)
	return offer


static func pan(at: Vector3, dir: Vector3, yaw: float, zoom: float, dt: float, st: GameState) -> Vector3:
	at += dir.rotated(Vector3.UP, yaw) * zoom * dt
	at.x = clampf(at.x, -Defs.HALF, Defs.HALF)
	at.z = clampf(at.z, -Defs.HALF, Defs.HALF)
	at.y = st.ground(at.x, at.z)
	return at
