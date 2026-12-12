extends RefCounted
## Отдельное место у хижины для каждого мини-склада. Таймер относится к маршруту,
## поэтому обычная очередь хижины не останавливается и не теряет свой прогресс.


static func train(sim: Sim, hut: GameState.Struct, dt: float) -> void:
	var st := sim.st
	if st.phase != "day" or not hut.alive() or st.structs.size() == st.map.structs.size():
		return
	var taken := {}
	for u: GameState.Soldier in st.soldiers.values():
		if u.alive and u.depot_id >= 0:
			taken[u.depot_id] = true
	var cost := st.recruit_cost("worker")
	for i in range(st.map.structs.size(), st.structs.size()):
		var depot := st.structs[i]
		if depot.kind != "depot" or not depot.alive() or taken.has(i) or not Defs.can_pay(st.stock, cost):
			continue
		depot.train += dt
		if depot.train >= float(Defs.STRUCT.hut.every) and sim._spend(cost):
			depot.train = 0.0
			var driver := sim._spawn_soldier(hut, "worker")
			driver.depot_id = i


## Даже в руинах запас сохраняется. После гибели телега не должна попасть
## одновременно в казну и к сменщику.
static func return_cargo(sim: Sim, u: GameState.Soldier) -> void:
	if u.cart_wood + u.cart_stone + u.cart_iron <= 0:
		return
	var depot := sim.st.structs[u.depot_id]
	depot.depot_wood += u.cart_wood
	depot.depot_stone += u.cart_stone
	depot.depot_iron += u.cart_iron
	_empty(u)
	sim._struct_changed(depot)


static func _empty(u: GameState.Soldier) -> void:
	u.cart_wood = 0
	u.cart_stone = 0
	u.cart_iron = 0


static func _load(sim: Sim, u: GameState.Soldier, depot: GameState.Struct) -> void:
	var room := Defs.DEPOT_CART_CAP
	# По одной единице каждого вида за круг, иначе постоянный приток
	# древесины заполнит каждую телегу и железо останется лежать.
	room = mini(room, depot.depot_wood + depot.depot_stone + depot.depot_iron)
	for _round in room:
		if room == 0:
			break
		if u.cart_wood < depot.depot_wood:
			u.cart_wood += 1
			room -= 1
		if room > 0 and u.cart_stone < depot.depot_stone:
			u.cart_stone += 1
			room -= 1
		if room > 0 and u.cart_iron < depot.depot_iron:
			u.cart_iron += 1
			room -= 1
	depot.depot_wood -= u.cart_wood
	depot.depot_stone -= u.cart_stone
	depot.depot_iron -= u.cart_iron
	sim._struct_changed(depot)


static func _deliver(sim: Sim, u: GameState.Soldier, main: GameState.Struct, dt: float) -> void:
	if not sim.st.inside_walls(u.pos) or sim._xz(u.pos, main.pos) > Defs.REACH:
		sim._worker_travel(u, sim._hut_door(main), dt)
		return
	var stock := sim.st.stock.duplicate()
	stock.wood += u.cart_wood
	stock.stone += u.cart_stone
	stock.iron += u.cart_iron
	_empty(u)
	sim._emit(["stock", stock])
	sim._fx("deposit", u.pos)
	u.job = "home"


static func _storehouse(st: GameState) -> GameState.Struct:
	for s in st.structs:
		if s.kind == "storehouse" and s.alive():
			return s
	return null


static func drive(sim: Sim, u: GameState.Soldier, hut: GameState.Struct, dt: float) -> void:
	var st := sim.st
	var evening := st.is_night() or st.phase_left <= Defs.BELL_BEFORE
	if u.hidden:
		if evening and hut.alive():
			return
		sim._worker_expose(u, hut)
	var main := _storehouse(st)
	var depot := st.structs[u.depot_id]
	if u.cart_wood + u.cart_stone + u.cart_iron > 0 and main != null:
		_deliver(sim, u, main, dt)
		return
	# Кто уже едет на погрузку, совершает последний рейс. Пустую телегу
	# из замка после колокола не отправляем. Ночью за стену не выходим.
	var near := sim._xz(u.pos, depot.pos) <= Defs.REACH
	if main != null and depot.alive() and (not evening or near or (u.job == "cart" and not st.is_night())):
		u.job = "cart"
		if not near:
			if u.aim_pos == Vector3.ZERO or not st.hero_fits(u.aim_pos.x, u.aim_pos.z):
				u.aim_pos = sim._struct_stand(depot)
			sim._worker_travel(u, u.aim_pos, dt)
			return
		u.moving = false
		var amount := depot.depot_wood + depot.depot_stone + depot.depot_iron
		if amount >= Defs.DEPOT_CART_CAP or (evening and amount > 0):
			_load(sim, u, depot)
			return
		if not evening:
			return
	if evening and hut.alive():
		sim._worker_flee(u, hut, dt)
	else:
		u.job = "home"
		sim._worker_travel(u, sim._hut_door(hut), dt)


## Сравниваем путь до входа во двор с путём до точек сдачи, включая обход
## воды и стен. Выбор сохраняем до разгрузки или смены преград.
static func _choose_drop(sim: Sim, u: GameState.Soldier) -> void:
	var st := sim.st
	var marks := PackedByteArray()
	marks.resize(Defs.GRID * Defs.GRID)
	var sites := {}
	for i in range(st.map.structs.size(), st.structs.size()):
		var depot := st.structs[i]
		if depot.kind != "depot" or not depot.alive():
			continue
		var cell := WorldMap.cell_of(depot.pos.x, depot.pos.z)
		var radius := ceili(Defs.REACH / Defs.CELL)
		for dz in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				var c := cell + dz * Defs.GRID + dx
				if not sim._friend_open_cell(c):
					continue
				var p := WorldMap.cell_center(c)
				# Движение останавливается за 0,45 м до цели.
				if sim._xz(depot.pos, p) <= Defs.REACH - 0.45 and st.hero_fits(p.x, p.z):
					marks[c] = 1
					sites[c] = i
	u.drop_id = -2
	u.drop_gen = sim._wpath_gen
	if sites.is_empty():
		return
	var edge := Defs.WALL - Defs.CELL
	var yard := PackedInt32Array()
	for i in range(-int(edge), int(edge) + 1, int(Defs.CELL)):
		for sign_i in [-1, 1]:
			yard.append(WorldMap.cell_of(i, sign_i * edge))
			yard.append(WorldMap.cell_of(sign_i * edge, i))
	for c in yard:
		marks[c] = 1
	var reach := sim._worker_reach(sim._friend_goal_cell(u.pos), marks)
	var best := Sim.INF
	for c in yard:
		best = mini(best, reach[c])
	for c: int in sites:
		if reach[c] < best:
			best = reach[c]
			u.drop_id = sites[c]
			u.aim_pos = WorldMap.cell_center(c)


static func drop(sim: Sim, u: GameState.Soldier, dt: float) -> bool:
	var st := sim.st
	if st.structs.size() == st.map.structs.size() or u.carry_res not in ["wood", "stone", "iron"]:
		return false
	if u.drop_id == -1 or u.drop_gen != sim._wpath_gen or (u.drop_id >= 0 and not st.structs[u.drop_id].alive()):
		if sim._friend_dial_at == st.time:
			u.moving = false
			return true
		_choose_drop(sim, u)
	if u.drop_id < 0:
		return false
	var depot := st.structs[u.drop_id]
	if sim._xz(u.pos, depot.pos) > Defs.REACH:
		sim._worker_travel(u, u.aim_pos, dt)
		return true
	match u.carry_res:
		"wood":
			depot.depot_wood += u.carry_n
		"stone":
			depot.depot_stone += u.carry_n
		"iron":
			depot.depot_iron += u.carry_n
	u.carry_n = 0
	u.carry_res = ""
	u.drop_id = -1
	u.job = ""
	u.moving = false
	sim._struct_changed(depot)
	sim._fx("deposit", u.pos)
	return true
