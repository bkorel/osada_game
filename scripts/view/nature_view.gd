class_name NatureView
extends Node3D
## Деревья, залежи и украшения. Одинаковые модели рисуются одним вызовом (MultiMesh).

var st: GameState
var fx: Fx

var _groups := {}       # модель -> {"mm": MultiMesh, "xf": Array}
var _ref := {}          # id ресурсной точки -> [модель, индекс]
var _fallback := {}
var _lights: Array = []
var _veins := {}        # id залежи кристаллов -> запись [свет, яркость, фаза]
var _shoots := {}       # id посаженного дерева -> фигура; меньше взрослого, пока саженец
var _wheels: Array = []     # колёса мельниц: единственный декор с движением, в общий MultiMesh не идёт
var _flies: Array = []      # мухи над кучами мусора: кружат в _process, куча сама в общем MultiMesh
var _life_mm: Array = []    # мелочь жизни мира: густота как у травы (настройки графики)
var _tree_mm: Array = []    # деревья: на низком прореживаются отдельно от травы

# Течение неспешное, колесо еле ворочает.
const WHEEL_SPEED := 0.6
# Декор без преграды: обочины, лесная мелочь, вода. Деревья/домики сюда не входят.
const LIFE_MODELS := {
	"burdock": true, "grass_tall": true, "grass_short": true,
	"pebble": true, "ground_crack": true,
	"mushroom": true, "mushroom_brown": true, "berry_cluster": true,
	"reed": true, "lily_pad": true, "lotus": true,
}

# Чуть слабее алтаря руин (1.6 и 9 м): жила читается ночью, но не спорит с алтарём.
const VEIN_ENERGY := 1.4
const VEIN_REACH := 7.0


func build(p_state: GameState, p_fx: Fx) -> void:
	st = p_state
	fx = p_fx
	var lists := {}
	for n in st.nodes:
		if n.id >= st.map.nodes.size():
			continue
		if not lists.has(n.model):
			lists[n.model] = []
		_ref[n.id] = [n.model, lists[n.model].size()]
		lists[n.model].append(Transform3D(Basis(Vector3.UP, n.yaw).scaled(Vector3.ONE * n.scale), n.pos))
	for d in st.map.decor:
		var model: String = d["model"]
		if model == "mill":
			_spawn_mill(d)
			continue
		if model == "trash_heap":
			_spawn_flies(d["pos"])
		if not lists.has(model):
			lists[model] = []
		lists[model].append(Transform3D(Basis(Vector3.UP, d["yaw"]).scaled(Vector3.ONE * float(d["scale"])), d["pos"]))
		_light_for(model, d["pos"])
	for model in lists:
		var got := Models.mesh_of(model)
		var mesh: Mesh
		var base := Transform3D.IDENTITY
		if got.is_empty():
			mesh = _stand_in(model)
			if mesh == null:
				continue
		else:
			mesh = got[0]
			base = got[1]
		var items: Array = lists[model]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = items.size()
		var stored: Array = []
		for i in items.size():
			var xf: Transform3D = items[i] * base
			mm.set_instance_transform(i, xf)
			stored.append(xf)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		add_child(mmi)
		_groups[model] = {"mm": mm, "xf": stored, "raw": items}
		if LIFE_MODELS.has(model):
			_life_mm.append(mm)
		elif model.begins_with("tree_") and model not in ["tree_stump", "tree_log"]:
			_tree_mm.append(mm)
	for n in st.nodes:
		if n.left <= 0:
			_hide(n, true)
		elif n.kind == "crystal":
			_add_vein(n)
	_sync_planted()


## Доля видимой мелочи жизни мира — тот же множитель, что у травы в настройках графики.
func set_life_density(f: float) -> void:
	for mm in _life_mm:
		var m: MultiMesh = mm
		m.visible_instance_count = int(m.instance_count * f)


## Доля видимых деревьев. На среднем и высоком — все; на низком режет draw call.
## Скрытые всё ещё преграда в правилах: тик не трогаем.
func set_tree_density(f: float) -> void:
	for mm in _tree_mm:
		var m: MultiMesh = mm
		m.visible_instance_count = int(m.instance_count * f)


func _light_for(model: String, pos: Vector3) -> void:
	if model == "campfire":
		_glow(pos + Vector3(0, 0.9, 0), Color(1.0, 0.6, 0.25), 2.2, 11.0)
	elif model == "brazier":
		_glow(pos + Vector3(0, 1.6, 0), Color(1.0, 0.62, 0.28), 2.0, 10.0)
	elif model == "ruin_altar":
		_glow(pos + Vector3(0, 1.4, 0), Color(0.4, 0.9, 1.0), 1.6, 9.0)


func _glow(pos: Vector3, color: Color, energy: float, reach: float) -> void:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	light.shadow_enabled = false
	add_child(light)
	_lights.append([light, energy])


## Холодный свет жилы. Фаза от номера, чтобы соседние залежи не мерцали в такт.
func _add_vein(n: GameState.ResNode) -> void:
	_glow(n.pos + Vector3(0, 1.2, 0), Color(0.4, 0.9, 1.0), VEIN_ENERGY, VEIN_REACH)
	var item: Array = _lights[_lights.size() - 1]
	item.append(float(n.id) * 1.7)
	_veins[n.id] = item


## Гасит жилу при left == 0 и зажигает снова, если остаток вернулся.
func _sync_vein(n: GameState.ResNode) -> void:
	if n.kind != "crystal":
		return
	if not _veins.has(n.id):
		if n.left > 0:
			_add_vein(n)
		return
	var item: Array = _veins[n.id]
	var on := n.left > 0
	item[1] = VEIN_ENERGY if on else 0.0
	(item[0] as OmniLight3D).visible = on


## Огни горят в полную силу ночью и приглушены днём.
## Мерцание жилы считается здесь: отдельный обход каждый кадр не нужен, этот и так есть.
func set_night(n: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for item in _lights:
		var rec: Array = item
		var pulse := 1.0
		if rec.size() > 2:
			pulse = 1.0 + 0.12 * sin(t * 1.6 + float(rec[2]))
		(rec[0] as OmniLight3D).light_energy = float(rec[1]) * lerpf(0.3, 1.25, n) * pulse


## Простая заглушка, пока настоящей модели нет в assets/models.
func _stand_in(model: String) -> Mesh:
	var key := "tree" if model.begins_with("tree_") else ("node" if model.ends_with("_node") else "")
	if key == "" or model in ["tree_stump", "tree_log"]:
		return null
	if _fallback.has(model):
		return _fallback[model]
	var mat := StandardMaterial3D.new()
	var mesh: PrimitiveMesh
	if key == "tree":
		var cone := CylinderMesh.new()
		cone.top_radius = 0.1
		cone.bottom_radius = 2.2
		cone.height = 7.0
		mesh = cone
		mat.albedo_color = Color(0.2, 0.42, 0.22)
	else:
		var ball := SphereMesh.new()
		ball.radius = 1.1
		ball.height = 1.6
		mesh = ball
		mat.albedo_color = {"stone_node": Color(0.7, 0.68, 0.64), "iron_node": Color(0.5, 0.36, 0.28), "crystal_node": Color(0.4, 0.9, 1.0)}.get(model, Color(0.6, 0.6, 0.6))
	mesh.material = mat
	var st2 := SurfaceTool.new()
	st2.create_from(mesh, 0)
	var arr := st2.commit()
	var shifted := ArrayMesh.new()
	var data := arr.surface_get_arrays(0)
	var verts: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var lift := 3.5 if key == "tree" else 0.6
	for i in verts.size():
		verts[i].y += lift
	data[Mesh.ARRAY_VERTEX] = verts
	shifted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	shifted.surface_set_material(0, mat)
	_fallback[model] = shifted
	return shifted


func node_changed(id: int, show_fx: bool) -> void:
	var n := st.nodes[id]
	if n.id >= st.map.nodes.size():
		if n.left <= 0:
			_drop_shoot(n, not show_fx)
		else:
			_sync_planted()
		return
	_sync_vein(n)
	if n.left <= 0:
		_hide(n, not show_fx)
	elif show_fx and _ref.has(id):
		# лёгкое вздрагивание от удара
		var ref: Array = _ref[id]
		var group: Dictionary = _groups.get(ref[0], {})
		if group.is_empty():
			return
		var mm: MultiMesh = group["mm"]
		var home: Transform3D = group["xf"][ref[1]]
		var tilted := home
		tilted.basis = Basis(Vector3(1, 0, 0.4).normalized(), 0.05) * home.basis
		mm.set_instance_transform(ref[1], tilted)
		get_tree().create_timer(0.09).timeout.connect(func() -> void: if n.left > 0: mm.set_instance_transform(ref[1], home))


func _hide(n: GameState.ResNode, silent: bool) -> void:
	var ref: Array = _ref.get(n.id, [])
	if ref.is_empty() or not _groups.has(ref[0]):
		return
	var group: Dictionary = _groups[ref[0]]
	var mm: MultiMesh = group["mm"]
	var raw: Transform3D = group["raw"][ref[1]]
	mm.set_instance_transform(ref[1], Transform3D(Basis().scaled(Vector3.ZERO), raw.origin))
	if n.kind == "tree":
		if Models.has("tree_stump"):
			var stump := Models.make("tree_stump")
			stump.transform = raw
			stump.scale = Vector3.ONE * n.scale
			add_child(stump)
		if not silent and Models.has(n.model):
			var tree := Models.make(n.model)
			tree.transform = raw
			add_child(tree)
			var axis := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
			var tw := create_tween()
			tw.tween_method(func(a: float) -> void: tree.transform.basis = Basis(axis, a) * raw.basis, 0.0, 1.5, 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.tween_callback(func() -> void: fx.puff(raw.origin + Vector3(0, 0.6, 0), Color(0.5, 0.45, 0.32), 10, 2.6, 1.2))
			tw.tween_interval(1.6)
			tw.tween_property(tree, "scale", Vector3.ONE * 0.01, 0.6)
			tw.tween_callback(tree.queue_free)
	elif not silent:
		fx.puff(n.pos + Vector3(0, 0.8, 0), Color(0.62, 0.6, 0.56), 10, 2.0, 1.1)


## Мельница — единственный декор с движущейся частью: дом вместе с колесом
## отдельной фигурой, колесо крутится в _process.
func _spawn_mill(d: Dictionary) -> void:
	if not Models.has("mill"):
		return
	var node := Models.make("mill")
	node.transform = Transform3D(Basis(Vector3.UP, float(d["yaw"])), d["pos"])
	add_child(node)
	var wheel := node.find_child("wheel", true, false) as Node3D
	if wheel != null:
		_wheels.append(wheel)


## Мухи над кучей мусора: несколько тёмных точек, каждая кружит со своей фазой.
## Как у колёс мельницы: отдельные фигуры, кадр двигает _process.
func _spawn_flies(pos: Vector3) -> void:
	var swarm := Node3D.new()
	swarm.position = pos + Vector3(0, 0.75, 0)
	add_child(swarm)
	var mesh := SphereMesh.new()
	mesh.radius = 0.035
	mesh.height = 0.07
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 0.09, 0.08)
	mesh.material = mat
	for i in 5:
		var m := MeshInstance3D.new()
		m.mesh = mesh
		swarm.add_child(m)
	_flies.append(swarm)


## Саженцы появляются по ходу партии, поэтому их нет в общем MultiMesh.
## Событие посадки игра не разбирает: фигура читает состояние сама.
func _process(dt: float) -> void:
	for w in _wheels:
		(w as Node3D).rotation.z -= dt * WHEEL_SPEED
	if not _flies.is_empty():
		var t := Time.get_ticks_msec() * 0.001
		for raw_s in _flies:
			var swarm := raw_s as Node3D
			for i in swarm.get_child_count():
				var a := t * (1.6 + 0.3 * i) + i * 2.1
				(swarm.get_child(i) as Node3D).position = Vector3(cos(a) * (0.3 + 0.1 * i), 0.12 * sin(t * 2.3 + i * 1.7) + 0.08 * i, sin(a) * (0.3 + 0.1 * i))
	if st == null:
		return
	if st.nodes.size() == st.map.nodes.size() and _shoots.is_empty():
		return
	_sync_planted()


func _sync_planted() -> void:
	if st == null:
		return
	var base := st.map.nodes.size()
	for n in st.nodes:
		if n.id < base or n.left <= 0:
			continue
		var body: Node3D = _shoots.get(n.id) as Node3D
		if body == null or not is_instance_valid(body):
			body = Models.make(n.model)
			add_child(body)
			_shoots[n.id] = body
		body.transform = Transform3D(Basis(Vector3.UP, n.yaw).scaled(Vector3.ONE * n.scale), n.pos)


func _drop_shoot(n: GameState.ResNode, silent: bool) -> void:
	var body: Node3D = _shoots.get(n.id) as Node3D
	_shoots.erase(n.id)
	if body == null or not is_instance_valid(body):
		return
	if silent or n.kind != "tree":
		body.queue_free()
		return
	var raw := body.transform
	if Models.has("tree_stump"):
		var stump := Models.make("tree_stump")
		stump.transform = raw
		stump.scale = Vector3.ONE * n.scale
		add_child(stump)
	var axis := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
	if axis.length() < 0.1:
		axis = Vector3.RIGHT
	var tw := create_tween()
	tw.tween_method(func(a: float) -> void: body.transform.basis = Basis(axis, a) * raw.basis, 0.0, 1.5, 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: if fx != null: fx.puff(raw.origin + Vector3(0, 0.6, 0), Color(0.5, 0.45, 0.32), 10, 2.6, 1.2))
	tw.tween_interval(1.6)
	tw.tween_property(body, "scale", Vector3.ONE * 0.01, 0.6)
	tw.tween_callback(body.queue_free)
