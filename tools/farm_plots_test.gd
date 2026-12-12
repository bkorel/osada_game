extends SceneTree
## Д2. Запуск из корня копии через /tmp/osada-farm-plots-check.zsh.
## Считаем места в границах квадрата, включая полосу обхода. Порядок сторон
## тот же, что у GameState.ring_side. Пределы поиска — варианты опыта.

const LIMIT := 120.0
const SIZE := Vector2i(5, 4)
const G := Defs.GRID
const SIDES := ["Ю", "С", "В", "З"]

var _errors: Array[String] = []
var _seed := 0


func _check(ok: bool, what: String) -> void:
	if not ok and _errors.size() < 15:
		_errors.append("зерно %d — %s" % [_seed, what])


func _scenario(map: WorldMap, ring: bool) -> Sim:
	var st := GameState.new(map)
	var sim := Sim.new(st, map.seed_value)
	var h := sim.add_hero(1)
	if ring:
		st.stock["stone"] = 4000
		st.stock["wood"] = 4000
		for s in st.structs:
			if s.kind == "rwall":
				var c := WorldMap.cell_of(s.pos.x, s.pos.z)
				h.pos = WorldMap.cell_center(c + st.ring_out_step(st.ring_side(s)) * 2)
				sim.command(h.id, ["use"])
		h.pos = sim._spawn_point(h.slot)
		var count := 0
		for s in st.structs:
			if s.kind in ["rwall", "rgate"] and s.alive() and s.blocks:
				count += 1
				for c in s.cells:
					_check(st.moat_at(c + st.ring_out_step(st.ring_side(s)) * Defs.RING_MOAT_DEPTH), "нет рва")
		_check(count == 12, "кольцо не достроено")
	else:
		_check(not st.moat.has(1), "ров до строительства")
	sim.fill_hut()
	sim.fill_quarry()
	sim.fill_mine()
	sim.fill_army2()
	sim._rebuild_fields()
	return sim


# Прямые от ворот баз не учитывают реку и повороты. Берём след по полю
# противника, места обоих отрядов и спуск своих к каждому посту.
func _routes(sim: Sim, reserved: Dictionary, returns: Dictionary) -> void:
	var worker: GameState.Soldier
	var starts := PackedInt32Array()
	for u: GameState.Soldier in sim.st.soldiers.values():
		if u.kind == "worker":
			worker = u
		elif u.kind == "commander":
			starts.append(sim._friend_goal_cell(u.pos))
	if starts.size() != 2 or worker == null:
		_check(false, "не собраны отряды или работяги")
		return
	var door := sim._hut_door(sim.st.structs[worker.home])
	var home := sim._friend_goal_cell(door)
	for i in Defs.BASES.size():
		var c := sim._field_near(sim._base_gate(i))
		while c >= 0:
			reserved[c] = true
			if sim._ring_at(WorldMap.cell_center(c)) <= Defs.RING - Defs.WALL + Defs.CELL:
				break
			c = sim._best_neighbor(sim._field, c)
		_check(c >= 0, "не прослежен подход волны %d" % i)
		var meet := sim._meet_point(i)
		var posts: Array[Vector3] = [meet, sim._meet_aside(meet, i)]
		for j in posts.size():
			var p := posts[j]
			var mid := WorldMap.cell_of(p.x, p.z)
			var radius := ceili(Defs.SORTIE_POST / Defs.CELL)
			for dz in range(-radius, radius + 1):
				for dx in range(-radius, radius + 1):
					reserved[mid + dz * G + dx] = true
			_trace_friend(sim, starts[j], p, reserved)
	# Выбор цели делаем в Sim. Для каждого режима даём первое задание
	# каждому работяге, не добывая ресурс и не меняя проходимость.
	var hut := sim.st.structs[worker.home]
	for mode in [0, 1]:
		hut.mode = mode
		for u: GameState.Soldier in sim.st.soldiers.values():
			if u.kind == "worker":
				u.node_id = -1
				u.job = ""
		for u: GameState.Soldier in sim.st.soldiers.values():
			if u.kind != "worker":
				continue
			sim.st.time += Defs.TICK
			sim._worker_claim(u)
			_check(u.job == "go", "не выбрана цель добычи")
			if u.job == "go":
				_trace_friend(sim, sim._friend_goal_cell(u.pos), u.aim_pos, reserved, true)
				_trace_friend(sim, sim._friend_goal_cell(u.aim_pos), door, reserved, true)
	worker.pos = door
	for kind in ["quarry", "mine"]:
		var pit := sim.st.built_pit(kind)
		# Генератор может не найти площадку шахты. Не подменяем зерно.
		_check(pit != null or not sim.map.structs.any(func(s: Dictionary) -> bool: return s["kind"] == kind), "не построен забой " + kind)
		if pit != null:
			var stand := sim._pit_stand(pit, worker)
			_check(stand.y > -100.0, "нет доступа к " + kind)
			_trace_friend(sim, home, stand, reserved, true)
			_trace_friend(sim, sim._friend_goal_cell(stand), door, reserved, true)

	# Дополнительная проба — зарезервировать и возврат от всех доступных
	# целей, даже если на старте их никто не выбрал. Общий хвост идём один раз.
	var back := sim._dial_friend(home, PackedInt32Array())
	var traced := {}
	for res in ["wood", "stone"]:
		var marks := sim._claim_marks(worker, res)
		for c in marks.size():
			if marks[c] == 0 or back[c] >= Sim.INF:
				continue
			var cur := c
			while cur != home and not traced.has(cur):
				traced[cur] = true
				returns[cur] = true
				cur = sim._friend_next(back, cur)
				if cur < 0:
					_check(false, "оборвался путь к хижине")
					break


func _trace_friend(sim: Sim, start: int, p: Vector3, reserved: Dictionary, worker: bool = false) -> void:
	var goal := sim._friend_goal_cell(p)
	var field := sim._dial_friend(goal, PackedInt32Array([start]))
	var c := start
	# Работяга срезает последний отрезок, как только до цели можно идти прямо.
	var shortcut := false
	while c >= 0 and c != goal:
		reserved[c] = true
		if worker and not shortcut:
			var from := WorldMap.cell_center(c)
			if sim._clear_line(from, p):
				shortcut = true
				var steps := ceili(from.distance_to(p) / Defs.HERO_RADIUS)
				for k in range(1, steps + 1):
					var q := from.lerp(p, float(k) / steps)
					reserved[WorldMap.cell_of(q.x, q.z)] = true
		c = sim._friend_next(field, c)
	_check(c == goal, "нет пути к %s" % p)
	reserved[goal] = true


func _center(plot: Rect2i) -> Vector2:
	return (Vector2(plot.position) + Vector2(plot.size) * 0.5) * Defs.CELL - Vector2.ONE * Defs.HALF


func _side(plot: Rect2i) -> int:
	var p := _center(plot)
	if absf(p.y) >= absf(p.x):
		return 0 if p.y > 0 else 1
	return 2 if p.x > 0 else 3


func _near(plot: Rect2i) -> bool:
	var edge := _center(plot).abs() + Vector2(plot.grow(1).size) * Defs.CELL * 0.5
	return maxf(edge.x, edge.y) <= WorldMap.BELT_FROM


# От первого героя ищем проход, считая все выбранные поля уже занятыми.
# Идём по сторонам клеток с проверкой следа героя и на границе между ними.
func _access(st: GameState, fields: Dictionary, walk: Dictionary) -> void:
	var hero: GameState.Hero = st.heroes[1]
	var start := WorldMap.cell_of(hero.pos.x, hero.pos.z)
	var queue := PackedInt32Array([start])
	var seen := PackedByteArray()
	seen.resize(G * G)
	seen[start] = 1
	var head := 0
	var left := walk.size()
	while head < queue.size() and left > 0:
		var c := queue[head]
		head += 1
		var p := WorldMap.cell_center(c)
		for step: int in [1, -1, G, -G]:
			var n := c + step
			if seen[n] or fields.has(n):
				continue
			var q := WorldMap.cell_center(n)
			if not st.hero_fits(q.x, q.z):
				seen[n] = 1
				continue
			if not st.hero_fits((p.x + q.x) * 0.5, (p.z + q.z) * 0.5):
				continue
			seen[n] = 1
			queue.append(n)
			if walk.has(n):
				left -= 1
	_check(left == 0, "герой не дошёл до %d клеток обхода" % left)


func _verify(st: GameState, plots: Array[Rect2i], size: Vector2i, routes: Dictionary) -> void:
	var fields := {}
	var walk := {}
	for plot in plots:
		_check(plot.size == size or plot.size == Vector2i(size.y, size.x), "размер поля")
		var outer := plot.grow(1)
		var center := _center(plot)
		var half := Vector2(outer.size) * Defs.CELL * 0.5
		_check(absf(center.x) + half.x <= LIMIT and absf(center.y) + half.y <= LIMIT, "граница поиска")
		for n in st.nodes:
			var diff := (Vector2(n.pos.x, n.pos.z) - center).abs() - half
			if diff.max(Vector2.ZERO).length() < maxf(Defs.GATHER_REACH, st.node_radius(n)):
				_check(false, "залежь или точка добычи %s у %s" % [n.kind, center])
		for z in range(outer.position.y, outer.end.y):
			for x in range(outer.position.x, outer.end.x):
				var c := z * G + x
				var p := WorldMap.cell_center(c)
				_check(not walk.has(c) and not fields.has(c), "участки пересекаются")
				if plot.has_point(Vector2i(x, z)):
					fields[c] = true
				else:
					walk[c] = true
				_check(not routes.has(c), "путь или пост")
				_check(st.struct_at(c) == null and st.bridge_at[c] == 0, "застройка или мост")
				_check(st.map.cells[c] == WorldMap.OPEN and not st.moat_at(c), "вода, ров или скала")
				_check(maxf(absf(p.x), absf(p.z)) > Defs.RING + Defs.RING_MOAT_DEPTH * Defs.CELL, "внутри кольца или рва")
				_check(not st.map._on_enemy_lane(p.x, p.z) and not WorldMap.on_base_lane(p.x, p.z, WorldMap.BELT_LANE), "полоса волны")
				_check(st.hero_fits(p.x, p.z), "преграда")
				_check(WorldMap.road_mask(p.x, p.z) == 0 and WorldMap.trail_mask(p.x, p.z) == 0, "дорога или тропа")
	_access(st, fields, walk)


func _counts(plots: Array[Rect2i]) -> Vector4i:
	var counts := Vector4i.ZERO
	for plot in plots:
		counts[_side(plot)] += 1
	return counts


func _summary(label: String, rows: Array) -> void:
	var total := Vector4i.ZERO
	var low := G * G
	var high := 0
	var all_sides := 0
	var empty := 0
	for row: Vector4i in rows:
		total += row
		var count := row.x + row.y + row.z + row.w
		low = mini(low, count)
		high = maxi(high, count)
		if count == 0:
			empty += 1
		if row[row.min_axis_index()] > 0:
			all_sides += 1
	print("%s м | %d–%d мест | пусто %d | все стороны %d/%d | Ю С В З %s" % [label, low, high, empty, all_sides, rows.size(), total])


func _examples(number: int, plots: Array[Rect2i], label: String) -> void:
	var shown := {}
	for plot in plots:
		var side := _side(plot)
		if shown.has(side):
			continue
		shown[side] = true
		print("Зерно %d, %s, %s, центр X Z %s, поле %s м" % [number, label, SIDES[side], _center(plot), plot.size * int(Defs.CELL)])


func _snapshot(a: GameState, b: GameState) -> int:
	var map := a.map
	return hash([map.cells, map.structs, map.nodes, map._rng.state, a.pack_full(), b.pack_full()])


func _initialize() -> void:
	var rows := [[], [], [], [], [], [], [], []]
	var no_mine := PackedInt32Array()
	var examples: Array[Rect2i] = []
	var strict_example: Array[Rect2i] = []
	var example_seed := 0
	print("Для каждого размера указаны Ю С В З. Первые задания до 86 и 120 м, затем с резервом всех возвратов до 86 и 120 м.")
	for i in range(1, 25):
		_seed = i
		var map := WorldMap.new(i)
		var before := _scenario(map, false)
		var after := _scenario(map, true)
		if before.st.built_pit("mine") == null:
			no_mine.append(i)
		var routes := {}
		var strict := {}
		_routes(before, routes, strict)
		_routes(after, routes, strict)
		strict.merge(routes)
		var saved := _snapshot(before.st, after.st)
		var a := FarmPlots.new(before.st, LIMIT)
		var b := FarmPlots.new(after.st, LIMIT)
		var line := "Зерно %02d" % i
		for size: Vector2i in [SIZE, Vector2i(4, 3)]:
			var k := 0 if size == SIZE else 4
			for extra in [false, true]:
				var mask: Dictionary = strict if extra else routes
				var plots := a.find(size, mask)
				_check(plots == b.find(size, mask), "места изменились при постройке кольца")
				_check(plots == a.find(size, mask), "повтор поиска изменил результат")
				_verify(before.st, plots, size, mask)
				_verify(after.st, plots, size, mask)
				var offset: int = k + (2 if extra else 0)
				rows[offset].append(_counts(plots.filter(_near)))
				rows[offset + 1].append(_counts(plots))
				if size == SIZE and not plots.is_empty():
					if extra and strict_example.is_empty():
						strict_example = plots
						example_seed = i
					elif not extra and i == 7:
						examples = plots
			line += " | %s м %s %s %s %s" % [size * 2, rows[k][-1], rows[k + 1][-1], rows[k + 2][-1], rows[k + 3][-1]]
		_check(saved == _snapshot(before.st, after.st), "изменилось состояние")
		print(line)
		if _errors.size() >= 15:
			break
	for k in [1, 5]:
		_check(rows[k].any(func(row: Vector4i) -> bool: return row != Vector4i.ZERO), "поиск не дал ни одного примера")
	print("Нет площадки шахты на зёрнах ", no_mine)
	if _errors.is_empty():
		_examples(7, examples, "старт")
		_examples(example_seed, strict_example, "все возвраты")
		for k in [0, 4]:
			var label := "10×8" if k == 0 else "8×6"
			_summary(label + " до 86", rows[k])
			_summary(label + " до 120", rows[k + 1])
			_summary(label + " все возвраты до 86", rows[k + 2])
			_summary(label + " все возвраты до 120", rows[k + 3])
		print("FARM ok")
		quit(0)
	else:
		for e in _errors:
			print(e)
		print("FARM FAIL")
		quit(1)
