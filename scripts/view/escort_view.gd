extends RefCounted
## Обоз и жители цитадели существуют только на экране. Ведущий идёт прямо
## под Game: так CartView берёт высоту под каждым колесом у этой партии.

const CartView := preload("res://scripts/view/cart_view.gd")
const ChronicleView := preload("res://scripts/view/chronicle_view.gd")
const COATS := [Color("#d99736"), Color("#438b89"), Color("#b36247"), Color("#8376b2")]
const LOADS := [["sack_pile", "barrel"], ["crate", "sack_pile"], ["sack_pile", "crate"], ["barrel", "crate"]]
const GROUP := [Vector2(0, -0.65), Vector2(-1.15, -0.4), Vector2(1.08, -0.3), Vector2(-1.26, 0.58)]

static var _clothes := {}
var _game: Game
var _trip := Vector3i.ZERO
var _people: Array[UnitView] = []
var _cart: CartView
var _mark: Label3D
var _trail := PackedVector3Array()
var _last := Vector3.ZERO
var _yaw := 0.0
var _pace := 1.0
var _home := [0, 0, 0, 0]
var _family: Node3D
var _groups: Dictionary[int, Node3D] = {}
var _chronicle := ChronicleView.new()


func _init(game: Game) -> void:
	_game = game


func sync(dt: float) -> void:
	var escort := _game.st.escort
	if not escort.is_empty() and escort.status in ["moving", "waiting", "ambush"]:
		_march(escort, dt)
	elif not _people.is_empty():
		_disband()
	_courtyard(_game.st.rescued, dt)
	_chronicle.sync(_game, _game.st, _game.fog)


func _disband() -> void:
	for person in _people:
		person.hide()
		person.queue_free()
	_people.clear()
	_trail.clear()


func _depart(e: Dictionary) -> void:
	_disband()
	_trip = Vector3i(e.day, e.chapter, e.route)
	_last = e.pos
	_pace = 1.0
	# В том числе при подключении посреди пути. Потом направление даёт сам шаг.
	var path: PackedVector3Array = e.path
	var next: Vector3 = e.goal
	var cursor := int(e.get("cursor", 1))
	if cursor < path.size():
		next = path[cursor]
	_yaw = atan2(_last.x - next.x, _last.z - next.z)
	# Кто едет и что везёт, определяет выбор в главе. Дорога меняет засаду.
	var branch: int = -_game.st.chronicle.routes[e.chapter]
	for i in _count(branch):
		_people.append(resident(_game, e.chapter, branch, i))
	var driver := _people[0]
	_cart = CartView.new()
	driver.add_child(_cart)
	var load_name: String = LOADS[e.chapter][branch - 1]
	_prop(_cart, load_name, Vector3(-0.12 if load_name == "sack_pile" else 0.0, 0.23, 0.31), 0.0, 0.78)
	_prop(_cart, "crate" if load_name == "barrel" else "barrel", Vector3(0, 0.23, -0.32), 0.14, 0.64)
	_mark = Label3D.new()
	_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mark.font_size = 40
	_mark.pixel_size = 0.01
	_mark.outline_size = 10
	_mark.position.y = driver.height + 1.05
	driver.add_child(_mark)


func _march(e: Dictionary, dt: float) -> void:
	var at: Vector3 = e.pos
	if _people.is_empty() or _trip != Vector3i(e.day, e.chapter, e.route) or at.distance_to(_last) > 9.0:
		_depart(e)
	var step := at - _last
	step.y = 0.0
	if step.length_squared() > 0.000001:
		_yaw = atan2(-step.x, -step.z)
	if _trail.is_empty() or _trail[-1].distance_to(_last) > 0.18:
		_trail.append(_last)
		if _trail.size() > 40:
			_trail.remove_at(0)
	_last = at
	var moving: bool = e.status == "moving"
	# Усредняем весь промежуток между снимками, включая кадры без нового шага.
	if moving and dt > 0.0:
		_pace = lerpf(_pace, step.length() / (Defs.ESCORT_SPEED * dt), 1.0 - exp(-3.0 * dt))
	var seen := _game.fog.seen(at.x, at.z)
	var driver := _people[0]
	_follow(driver, at, _yaw, moving, seen, dt)
	if driver.visible:
		_cart.sync(0, 0, 0, dt)
		var axle := _cart.global_position
		var half_track := _cart.global_basis.x * CartView.TRACK_HALF
		_cart.visible = _seen(axle) and _seen(axle - half_track) and _seen(axle + half_track)
		var hp := clampf(float(e.hp) / maxf(1.0, e.max_hp), 0.0, 1.0)
		driver.set_hp(hp, true)
		var title := "Осталось"
		if e.status == "ambush":
			title = "Засада!"
		elif e.status == "waiting":
			title = "Обоз ждёт"
		var left := _game.st.escort_remaining()
		_mark.text = "%s · %d м" % [title, ceili(left)] if moving else title
		var hero: GameState.Hero = _game.st.heroes.get(_game.my_id)
		if hero != null and hero.alive:
			var gap := Vector2(at.x - hero.pos.x, at.z - hero.pos.z).length()
			_mark.text += "\nДо обоза %d м · рядом до %d м" % [ceili(gap), int(Defs.ESCORT_REACH)]
		_mark.modulate = Color("#ff785c") if e.status == "ambush" or hp < 0.35 else Color("#ffe3a2")
	for i in range(1, _people.size()):
		_follower(i, moving, seen, dt)


## Идут по следу телеги парами вразбежку. В узком месте сходятся в цепочку.
func _follower(i: int, moving: bool, seen: bool, dt: float) -> void:
	var back := Vector3.BACK.rotated(Vector3.UP, _yaw)
	var p := _last
	var gap := 2.9 + (i - 1) * 0.61
	for j in range(_trail.size() - 1, -1, -1):
		var segment := _trail[j] - p
		segment.y = 0.0
		var length := segment.length()
		if length < 0.001:
			continue
		back = segment / length
		if gap <= length:
			break
		p += segment
		gap -= length
	p += back * gap
	var side := p + Vector3.UP.cross(back) * (-0.58 if i % 2 else 0.58)
	if _free(side):
		p = side
	_follow(_people[i], p, atan2(back.x, back.z), moving, seen and _free(p), dt)


func _free(p: Vector3) -> bool:
	var cell := WorldMap.cell_of(p.x, p.z)
	return _game.st.hero_can_enter(cell) and not _game.st.node_blocks(cell)


func _seen(p: Vector3) -> bool:
	return _game.fog.seen(p.x, p.z)


func _follow(person: UnitView, p: Vector3, yaw: float, moving: bool, seen: bool, dt: float) -> void:
	p.y = _game.st.ground(p.x, p.z)
	var shown := seen and _seen(p) and _game._unit_in_frame(person, p)
	person.set_offscreen(not shown)
	if shown:
		person.walk_speed = clampf(_pace * 1.75 / person.height, 0.65, 2.1)
		person.follow(p, yaw, moving, dt)
		# Сглаживание снапшотов может оставить ноги в предыдущей клетке.
		person.position.y = _game.st.ground(person.position.x, person.position.z)
		shown = _seen(person.position)
	else:
		person.place(p, yaw)
	person.visible = shown


static func _count(route: int) -> int:
	return 4 if route == 1 else 3


## Тот же человек в дороге, в цитадели и у знамени на рассвете.
static func resident(parent: Node, chapter: int, route: int, i: int, family := false) -> UnitView:
	var model := "hauler"
	if i == 0:
		model = "hero_red" if family else Models.soldier_model("worker")
	var height := 1.72
	if i > 0:
		height = (1.0 if family else 1.48) + 0.10 * (i * 3 % 4)
	var view := UnitView.new()
	parent.add_child(view)
	view.setup(model, Color.WHITE, Color("#76d9ad"), height, Color(1.0, 0.79, 0.35, 0.28), true)
	if model == "hero_red":
		for part: String in ["pick_back", "pick_hand", "shield_back", "sword_hand"]:
			view.model.find_child(part, true, false).hide()
		view.model.scale *= 0.81
	elif model == "hauler":
		view.model.scale *= height / 1.72
		_cloak(view, (chapter + route - 1 + i) % COATS.size())
	if view.player != null:
		view.player.seek(fposmod(0.37 * i + 0.24 * chapter, 1.0), true)
	return view


## У носильщика шапка и плащ сшиты с телом. Красим только их, сохраняя
## общий материал с трафаретом, скелет и исходную сетку носильщиков лагеря.
static func _cloak(view: UnitView, dye: int) -> void:
	var body := view.model.find_child("hauler_mesh", true, false) as MeshInstance3D
	if body == null or not body.mesh is ArrayMesh:
		return
	if not _clothes.has(dye):
		var mesh := body.mesh.duplicate() as ArrayMesh
		var colors: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		if RenderingServer.mesh_surface_get_format_attribute_stride(mesh.surface_get_format(0), colors.size()) != 4:
			return
		var cloth := Color("#6e655c").srgb_to_linear()
		var data := PackedByteArray()
		data.resize(colors.size() * 4)
		for i in colors.size():
			var c := colors[i]
			if absf(c.r - cloth.r) + absf(c.g - cloth.g) + absf(c.b - cloth.b) < 0.02:
				c = COATS[dye].srgb_to_linear()
			data.encode_u32(i * 4, c.to_abgr32())
		mesh.surface_update_attribute_region(0, 0, data)
		_clothes[dye] = mesh
	body.mesh = _clothes[dye]
	view._bind_shell()


static func _prop(parent: Node3D, model: String, at: Vector3, yaw: float, size: float) -> void:
	var prop := Models.make(model)
	prop.position = at
	prop.rotation.y = yaw
	prop.scale *= size
	parent.add_child(prop)


func _courtyard(rescued: Array, dt: float) -> void:
	# Лада с детьми уже добралась до Камня. За мукой идут подмастерья.
	if _game.st.chronicle.routes[0] == -1:
		if _family == null:
			_family = Node3D.new()
			_game.add_child(_family)
			for i in 7:
				var person := resident(_family, 0, 1, i, true)
				var x := (i - 1.5) * 1.14 if i < 4 else (i - 5) * 1.14
				var z := -0.52 if i < 4 else 0.52
				person.place(Vector3(7.0 + x, 0, -3.56 + z), atan2(x * 0.45, z))
				person.set_marks(false)
		_show_group(_family, dt)
	elif _family != null:
		_family.hide()
		_family.queue_free()
		_family = null
	for chapter in rescued.size():
		var route: int = rescued[chapter]
		if route != _home[chapter]:
			if _groups.has(chapter):
				_groups[chapter].hide()
				_groups[chapter].queue_free()
				_groups.erase(chapter)
			_home[chapter] = route
			if route > 0:
				_settle(chapter, -_game.st.chronicle.routes[chapter])
		if route == 0:
			continue
		_show_group(_groups[chapter], dt)


func _show_group(group: Node3D, dt: float) -> void:
	for node: Node3D in group.get_children():
		var p := node.position
		p.y = _game.st.ground(p.x, p.z)
		node.position = p
		node.visible = _seen(p) and _free(p) and _game._point_in_frame(p)
		if node is UnitView:
			node.set_offscreen(not node.visible)
			if node.visible:
				node.follow(p, node.rotation.y, false, dt)


## Четыре кармана между цоколем святилища и стенами. Проход от дверей,
## огород у донжона и обе жаровни у южной стены остаются свободными.
func _settle(chapter: int, route: int) -> void:
	var group := Node3D.new()
	_game.add_child(group)
	_groups[chapter] = group
	var side := -1.0 if chapter % 2 == 0 else 1.0
	var center := Vector3(side * 5.7, 0, 3.0 if chapter < 2 else -1.35)
	for i in _count(route):
		var person := resident(group, chapter, route, i)
		var offset := Vector3(side * GROUP[i].x, 0, GROUP[i].y)
		person.place(center + offset, atan2(offset.x, offset.z))
		person.set_marks(false)
	if chapter < 2:
		_prop(group, "cart", center + Vector3(side * 2.32, 0, 0.07), -side * 0.28, 0.94)
	else:
		_prop(group, "barrel", center + Vector3(side * 2.14, 0, -0.4), 0.4, 0.96)
	_prop(group, LOADS[chapter][route - 1], center + Vector3(side * 2.0, 0, 1.36), 0.28, 0.9)
