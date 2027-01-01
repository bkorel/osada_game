extends Node3D
## Крюк, трос и красный пласт остаются привязаны к рельефу.

const CLAY := Color("e27442")
const HEMP := Color("ffd485")

var _marks: Array[Node3D] = []
var _revision := -1


func _beam(root: Node3D, a: Vector3, b: Vector3, width: float, tint: Color) -> void:
	var piece := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(width, a.distance_to(b), width)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	box.material = mat
	piece.mesh = box
	root.add_child(piece)
	piece.position = (a + b) * 0.5
	piece.quaternion = Quaternion(Vector3.UP, a.direction_to(b))


func _person(root: Node3D, student: bool) -> void:
	var body := Models.make(Models.soldier_model("worker"))
	root.add_child(body)
	body.rotation.y = PI if not student else 0.35
	if student:
		body.scale = Vector3.ONE * 0.86
	var player := Models.animation_player(body)
	if player != null and player.has_animation("idle"):
		player.play("idle")


func _mark(p: Vector3) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	root.position = p
	_marks.append(root)
	return root


func _build(st: GameState) -> void:
	for mark in _marks:
		mark.hide()
		mark.queue_free()
	_marks.clear()
	var sites: PackedVector3Array = st.mason.sites
	var step: int = st.mason.step
	if sites.is_empty():
		return
	var master := _mark(sites[0])
	_person(master, false)
	for i in 3:
		var at := Vector3(-1.0, 0.14 + i * 0.27, 0.0)
		_beam(master, at + Vector3.LEFT * 0.35, at + Vector3.RIGHT * 0.35, 0.29, Color("b4a393"))
	if step < 3:
		var hook := _mark(sites[1])
		_beam(hook, Vector3.DOWN * 0.25, Vector3.UP * 1.45, 0.18, Color("674128"))
		for i in 3:
			var at := Vector3.UP * (0.85 + i * 0.18)
			_beam(hook, at + Vector3.LEFT * 0.18, at + Vector3.RIGHT * 0.18, 0.27, HEMP)
		var last := sites[1] + Vector3.UP
		if step == 2:
			for part in range(1, st.mason.rope + 1):
				var end := MasonQuest.rope_tip(st, part) + Vector3.UP * 0.45
				_beam(hook, last - hook.position, end - hook.position, 0.09, HEMP)
				last = end
			if st.mason.rope == 3:
				_beam(hook, last - hook.position, sites[2] - hook.position + Vector3.UP * 0.3, 0.09, HEMP)
		var ledge := sites[2] + Vector3.BACK * 2.35
		ledge.y = sites[2].y - 1.6
		var child := _mark(ledge)
		_person(child, true)
		_beam(child, Vector3(0, 1, 0), sites[2] - ledge + Vector3.UP * 0.3, 0.075, HEMP)
	else:
		_person(_mark(sites[0] + Vector3.RIGHT * 1.35), true)
	if step >= 4:
		var seam := _mark(sites[3])
		for i in (6 if step == 4 else 2):
			var at := Vector3(0.13 * sin(i), i * 0.16, -0.13 * i)
			_beam(seam, at + Vector3.LEFT * 1.25, at + Vector3.RIGHT * 1.25, 0.5, CLAY.darkened(0.12 * (i % 3)))


func sync(st: GameState, fog: FogView) -> void:
	var revision: int = st.mason.step * 4 + st.mason.rope
	if revision != _revision:
		_revision = revision
		_build(st)
	for mark in _marks:
		mark.visible = fog.seen(mark.position.x, mark.position.z)


## Меняем только зелёную черепицу на личной копии меша лазарета.
## Сохраняем разброс оттенков плиток и общие материалы Models.
static func coat(house: Node3D) -> void:
	if house.has_meta("clay"):
		return
	house.set_meta("clay", true)
	for part: MeshInstance3D in house.find_children("*", "MeshInstance3D", true, false):
		var mesh := ArrayMesh.new()
		for i in part.mesh.get_surface_count():
			var arrays := part.mesh.surface_get_arrays(i)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			for j in colors.size():
				var c := colors[j]
				if vertices[j].y > 2.0 and vertices[j].y < 4.5 and c.g > c.r and c.g > c.b:
					colors[j] = CLAY.srgb_to_linear().darkened(clampf(0.45 - c.g, 0.0, 0.36))
			arrays[Mesh.ARRAY_COLOR] = colors
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(i, part.mesh.surface_get_material(i))
		part.mesh = mesh
