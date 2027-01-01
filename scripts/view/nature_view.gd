class_name NatureView
extends Node3D
## Деревья, залежи и украшения. Одинаковые модели рисуются одним вызовом (MultiMesh).

var st: GameState
var fx: Fx
var fog: FogView
var _brush := ForestBrush.new()

var _bank: Array[Array] = []
var _roadside := {}     # кусок земли -> индексы статичного декора в MultiMesh
var _groups := {}       # модель -> {"mm": MultiMesh, "xf": Array}
var _ref := {}          # id ресурсной точки -> [модель, индекс]
var _fallback := {}
var _cut_meshes := {}   # одна копия без корней на породу, стоящие деревья не меняем
var _canopy: Array[MultiMeshInstance3D] = []
var _opening: ShaderMaterial
var _radius := 0.0
var _focus := Vector3.ZERO
var _crowns := {}       # внешние точки кроны для встречи с землёй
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
		var at: Vector3 = d["pos"]
		# Вода, источники света, крупные строения и точки добычи живут отдельно.
		if model in ["signpost", "barrel", "crate", "haystack", "sack_pile", "fence", "fence_jug"] or model.begins_with("bush") or (model in LIFE_MODELS and model not in ["lily_pad", "lotus"]):
			var key := _tile(at.x, at.z)
			if not _roadside.has(key):
				_roadside[key] = []
			_roadside[key].append([model, lists[model].size()])
		if absf(maxf(absf(at.x), absf(at.z)) - Defs.RING) <= Defs.CELL * (Defs.RING_MOAT_DEPTH + 1):
			if model == "fence" or model.begins_with("bush") or model in LIFE_MODELS:
				_bank.append([model, lists[model].size(), at])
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
		_set_crown(mmi, model)
		if model in WorldMap.BROADLEAVES or model in WorldMap.CONIFERS or model.begins_with("tree_thin_"):
			_canopy.append(mmi)
			if model in WorldMap.CONIFERS:
				mmi.set_instance_shader_parameter("needles", true)
		add_child(mmi)
		_groups[model] = {"mm": mm, "xf": stored, "raw": items}
		if LIFE_MODELS.has(model):
			_life_mm.append(mm)
		elif model.begins_with("tree_") and model not in ["tree_stump", "tree_log"]:
			_tree_mm.append(mm)
	for n in st.nodes:
		if n.left <= 0:
			node_changed(n.id, false)
		elif n.kind == "crystal":
			_add_vein(n)
	# У позднего клиента в карте уже лежит итог перекрывающихся воронок.
	if not st.craters.is_empty():
		for key: Vector2i in _roadside:
			_ground_decor(key)
	_sync_planted()
	_brush.build(self, st)


func _tile(x: float, z: float) -> Vector2i:
	return Vector2i((Vector2(x, z) / TerrainView.CHUNK).floor())


func crater(x: float, z: float, radius: float) -> void:
	_brush.crater(st, x, z, radius)
	# Включаем валик и вершины, от которых зависит высота на границе.
	var r := radius + 2.5
	var lo := _tile(x - r, z - r)
	var hi := _tile(x + r, z + r)
	for iz in range(lo.y, hi.y + 1):
		for ix in range(lo.x, hi.x + 1):
			_ground_decor(Vector2i(ix, iz))


func _ground_decor(key: Vector2i) -> void:
	for item: Array in _roadside.get(key, []):
		var model: String = item[0]
		if not _groups.has(model):
			continue
		var group: Dictionary = _groups[model]
		var i: int = item[1]
		var at: Vector3 = group.raw[i].origin
		if st.moat_at(WorldMap.cell_of(at.x, at.z)):
			continue  # Не возвращать выкорчеванный при прокладке рва куст.
		# От исходной опоры, чтобы повторная засыпка не сдвигала модель дважды.
		var xf: Transform3D = group.xf[i]
		xf.origin.y += st.map.height(at.x, at.z) - at.y
		var mm: MultiMesh = group.mm
		mm.set_instance_transform(i, xf)


## Снимаем только декор. Залежи и ягоды по-прежнему можно собирать.
func clear_moat() -> void:
	for i in range(_bank.size() - 1, -1, -1):
		var item := _bank[i]
		var pos: Vector3 = item[2]
		if st.moat_at(WorldMap.cell_of(pos.x, pos.z)):
			if _groups.has(item[0]):
				var mm: MultiMesh = _groups[item[0]].mm
				mm.set_instance_transform(item[1], Transform3D(Basis().scaled(Vector3.ZERO), pos))
			_bank.remove_at(i)


## Доля видимой мелочи жизни мира — тот же множитель, что у травы в настройках графики.
func set_life_density(f: float) -> void:
	_brush.set_density(f)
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
	if n.kind in ["tree", "tree_thin"]:
		_fell(n, raw, silent)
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


## Масштаб изгиба и его размах в метрах модели. Длинные пряди ивы гнём
## плавнее, а под яблоками оставляем листву на месте и меняем только цвет.
## Вне задания остаётся штатный непрозрачный материал без discard.
## Материал просвета свой у каждого окна игры. Свет и туман не меняются.
func clearing(point: Vector3, dt: float) -> void:
	var active := point.is_finite()
	if not active and _radius == 0.0:
		return
	if _opening == null:
		_opening = Models._leaf_material().duplicate()
		var window := Shader.new()
		window.code = "#define CLEARING\n" + _opening.shader.code
		_opening.shader = window
		_opening.set_shader_parameter("leaves", Models._leaf_material().get_shader_parameter("leaves"))
	if _radius == 0.0:
		for group in _canopy:
			group.material_override = _opening
	if active:
		_focus = point + Vector3.UP * 0.9
	_radius = move_toward(_radius, 5.2 if active else 0.0, dt * 16.0)
	if _radius == 0.0:
		for group in _canopy:
			group.material_override = null
		return
	_opening.set_shader_parameter("clearing", Vector4(_focus.x, _focus.y, _focus.z, _radius))


func _set_crown(body: GeometryInstance3D, model: String) -> void:
	var tuft := Vector2.ONE
	if model == "tree_apple":
		tuft.y = 0.0
	elif model == "tree_willow":
		tuft = Vector2(1.5, 0.9)
	elif model.begins_with("tree_thin_"):
		tuft *= 0.4
	elif model == "tree_birch":
		tuft *= 0.7
	elif model in WorldMap.LARGE_OAKS:
		tuft *= 1.35
	elif model not in WorldMap.BROADLEAVES:
		return
	body.set_instance_shader_parameter("tuft", tuft)
	body.extra_cull_margin = 0.8 * tuft.y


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
	if fog != null:
		_brush.step(st, fog, dt)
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
			for part: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
				_set_crown(part, n.model)
			add_child(body)
			_shoots[n.id] = body
		body.transform = Transform3D(Basis(Vector3.UP, n.yaw).scaled(Vector3.ONE * n.scale), n.pos)


func _drop_shoot(n: GameState.ResNode, silent: bool) -> void:
	var body: Node3D = _shoots.get(n.id) as Node3D
	_shoots.erase(n.id)
	if is_instance_valid(body):
		body.queue_free()
	if n.kind == "tree":
		var raw := Transform3D(Basis(Vector3.UP, n.yaw).scaled(Vector3.ONE * n.scale), n.pos)
		_fell(n, raw, silent)


# Радиус ствола у спила в метрах модели. У tree_stump спил на высоте 0,5 м, радиус 0,38 м.
const TRUNK_RADIUS := {
	"tree_thin_a": 0.09, "tree_thin_b": 0.11, "tree_birch": 0.18,
	"tree_oak_old": 0.76, "tree_oak_grand": 0.90, "tree_willow": 0.62,
	"tree_apple": 0.44, "tree_dead": 0.30, "tree_pine_bent": 0.43, "tree_pine_high": 0.55,
	"tree_fir_a": 0.27, "tree_fir_b": 0.30, "tree_spruce_a": 0.30, "tree_spruce_b": 0.20,
}


func _fell(n: GameState.ResNode, raw: Transform3D, silent: bool) -> void:
	var r := float(TRUNK_RADIUS.get(n.model, 0.38))
	var cut := clampf(0.5 * sqrt(r / 0.38), 0.23, 0.78)
	if Models.has("tree_stump"):
		var stump := Models.make("tree_stump")
		stump.transform = raw.scaled_local(Vector3(r / 0.38, cut / 0.5, r / 0.38))
		add_child(stump)
	if silent or not Models.has(n.model):
		return
	var tree := MeshInstance3D.new()
	tree.mesh = _cut_mesh(n.model, cut, r)
	# При падении меняется и высота начала меша, и положение комля в мире.
	if tree.mesh.surface_get_material(0) is ShaderMaterial:
		_set_crown(tree, n.model)
		tree.set_instance_shader_parameter("cut_height", cut)
		tree.set_instance_shader_parameter("cut_root", Vector2(raw.origin.x, raw.origin.z))
	tree.transform = raw.translated_local(Vector3.UP * cut)
	add_child(tree)
	var start := tree.position
	var dir := Vector3.RIGHT.rotated(Vector3.UP, n.yaw + n.id * 2.4)
	var axis := Vector3.UP.cross(dir)
	var lip := dir * r * n.scale
	# Сначала ствол держится за край спила. Под конец соскальзывает с пня.
	var butt := start + 2.2 * lip
	butt.y = st.ground(butt.x, butt.z) + r * n.scale
	var hit := _landing(tree.mesh, raw.basis, butt, dir)
	var angle: float = hit.angle
	var height := tree.mesh.get_aabb().size.y * n.scale
	var duration := clampf(0.43 * sqrt(height), 0.7, 1.65)
	var pose := func(t: float) -> void:
		var rot := Basis(axis, angle * t)
		var hinge := start + lip - rot * lip
		tree.transform = Transform3D(rot * raw.basis, hinge.lerp(butt, smoothstep(0.55, 1.0, t)))
	var tw := _fall_tween(tree)
	tw.tween_method(pose, 0.0, 1.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if fx != null:
		var size := clampf(height * 0.25, 0.8, 2.8)
		tw.tween_callback(fx.puff.bind(hit.point, Color(0.5, 0.45, 0.32), 10, size, 1.1))
	tw.tween_method(pose, 1.0, 0.95, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_method(pose, 0.95, 1.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_interval(1.3)
	tw.tween_property(tree, "transparency", 1.0, 0.55)
	tw.tween_callback(tree.queue_free)


func _fall_tween(tree: MeshInstance3D) -> Tween:
	return tree.create_tween()


## Нижние кольца ствола и корни сводим в плоскость спила. Начало меша теперь на срезе.
func _cut_mesh(model: String, cut: float, radius: float) -> Mesh:
	if _cut_meshes.has(model):
		return _cut_meshes[model]
	var source := Models.mesh_of(model)
	var mesh: Mesh = source[0]
	var base: Transform3D = source[1]
	var result := ArrayMesh.new()
	var outline := {}
	var height := (base * mesh.get_aabb()).end.y - cut
	for i in mesh.get_surface_count():
		var data := mesh.surface_get_arrays(i)
		var verts: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		for j in verts.size():
			var v := base * verts[j] - Vector3.UP * cut
			if v.y < 0.0:
				v.y = 0.0
				v = v.limit_length(radius)
			elif v.y >= height * 0.4:
				# Не опрашивать рельеф под тысячами вершин при каждом падении.
				# В каждом ярусе кроны достаточно крайних точек по окружности.
				var sector := roundi(atan2(v.z, v.x) * 16.0 / TAU)
				var key := Vector2i(sector, int(v.y / height * 12.0))
				var prev: Vector3 = outline.get(key, Vector3.ZERO)
				if v.x * v.x + v.z * v.z > prev.x * prev.x + prev.z * prev.z:
					outline[key] = v
			verts[j] = v
		data[Mesh.ARRAY_VERTEX] = verts
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
		result.surface_set_material(i, mesh.surface_get_material(i))
	_crowns[result] = PackedVector3Array(outline.values())
	_cut_meshes[model] = result
	return result


## При повороте каждая вершина кроны описывает дугу вокруг комля. Берём ту,
## что первой встретит склон. Нижние гибкие ветки подминаются под стволом.
func _landing(mesh: Mesh, basis: Basis, butt: Vector3, dir: Vector3) -> Dictionary:
	var angle := PI
	var point := butt
	var side := Vector3.UP.cross(dir)
	for v: Vector3 in _crowns[mesh]:
		var offset := basis * v
		var forward := dir.dot(offset)
		var reach := Vector2(forward, offset.y).length()
		var center := butt + side * side.dot(offset)
		var p := center + dir * reach
		# На уклоне точка касания ближе проекции на плоскую землю.
		var slope := 0.0
		for i in 3:
			slope = asin(clampf((st.ground(p.x, p.z) - butt.y) / reach, -1.0, 1.0))
			p = center + dir * (reach * cos(slope))
		var a := atan2(offset.y, forward) - slope
		if a < angle:
			angle = a
			point = p
			point.y = st.ground(p.x, p.z)
	return {"angle": angle, "point": point}
