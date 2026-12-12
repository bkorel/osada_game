extends SceneTree
# Б3. tools/siege_routes.sh [gate gaps close aim post fronts flank]
# Изолированные ночные сцены. Только расстановка и вмешательства, описанные в опытах,
# остальные решения принимает Sim на обычном тике. Время в отчёте — игровое.
const SEED := 7
const STILL := 3.0
const RADIUS := 0.3
const CASES := ["gate", "gaps", "close", "aim", "post", "fronts", "flank"]

var st: GameState
var sim: Sim
var foes: Array[GameState.Enemy] = []
var friends: Array[GameState.Soldier] = []
var entered := {}
var jam := {}
var exits := {}
var enemy_watch: Watch
var army_watch: Watch
var failed := false


# Считаем уникальных бойцов, включая тех, кто потом вышел из простоя.
# Проверяем весь интервал, чтобы возвращение в исходную точку не выглядело стоянием.
class Pause:
	var origin: Vector2
	var since: float
	var available: bool
	var target: int
	var switches := 0
	var max_shift := 0.0


class Watch:
	var current := {}
	var idle := {}
	var waiting := {}
	var longest := 0.0
	var attacks := 0

	func sample(unit: Variant, now: float, available: bool) -> void:
		var id: int = unit.id
		if unit.attack_t == 0.0:
			attacks += 1
		if unit.attack_t >= 0.0 or unit.cd > 0.0:
			current.erase(id)
			return
		var p := Vector2(unit.pos.x, unit.pos.z)
		var target: int = unit.target if unit is GameState.Soldier else -1
		var pause: Pause = current.get(id)
		if pause == null or pause.available != available or p.distance_to(pause.origin) > RADIUS:
			pause = Pause.new()
			pause.available = available
			pause.origin = p
			pause.since = now
			pause.target = target
			current[id] = pause
			return
		var duration := now - pause.since
		pause.max_shift = maxf(pause.max_shift, p.distance_to(pause.origin))
		if pause.target != target:
			pause.switches += 1
			pause.target = target
		if available:
			longest = maxf(longest, duration)
		if duration + 0.00001 >= STILL:
			if available:
				idle[id] = pause
			else:
				waiting[id] = true

	func report(label: String, n: int) -> void:
		if n == 0:
			return
		print("  %s %d, атак %d, простой %d %s, максимум %.2f с, ожидание %d" % [
			label, n, attacks, idle.size(), idle.keys(), longest, waiting.size()])
		for id in idle:
			var pause: Pause = idle[id]
			print("    №%d с %.2f с у (%.1f, %.1f), смещение до %.2f м, смен цели %d" % [
				id, pause.since, pause.origin.x, pause.origin.y, pause.max_shift, pause.switches])


func _initialize() -> void:
	var cases: Array = Array(OS.get_cmdline_user_args())
	if cases.is_empty():
		cases = CASES
	print("Б3, зерно %d. Простой ≥%.1f с в радиусе %.1f м с доступной целью, без атаки и перезарядки." % [SEED, STILL, RADIUS])
	print("Ожидание — тот же порог без разрешённой цели или в строю. Счёт по уникальным id, группы могут пересекаться. Подробности для последнего простоя.")
	print("Враги идут по полю к камню. Затор у стены — начат боковой выход Sim, успех — первое пересечение внутренней кромки.")
	print("Защитники — только бойцы отряда. Для мечей учитываем строй, дальность поста и свободное место, для лука — пост и видимость.")
	for key in cases:
		_start()
		match key:
			"gate", "gaps", "close":
				_passage(key)
			"aim":
				_switch_aim()
			"post":
				_post()
			"fronts":
				_fronts()
			"flank":
				_flank(false)
				_report()
				_start()
				_flank(true)
			_:
				_check(false, "нет сцены " + key)
		_report()
	print("ROUTES FAIL" if failed else "ROUTES ok")
	quit(1 if failed else 0)


func _start() -> void:
	st = GameState.new(WorldMap.new(SEED))
	sim = Sim.new(st, SEED)
	st.phase = "night"
	st.wave_dirs = [0]
	st.stock = {"wood": 0, "stone": 0, "iron": 0, "crystal": 0}
	foes.clear()
	friends.clear()
	entered.clear()
	jam.clear()
	exits.clear()
	enemy_watch = Watch.new()
	army_watch = Watch.new()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		print("  СБОЙ — " + message)


func _report() -> void:
	enemy_watch.report("Враги", foes.size())
	army_watch.report("Защитники", friends.size())


func _spawn(kind: String, at: Vector3, lane: int = 0) -> GameState.Enemy:
	var e := sim.spawn_enemy(kind, at)
	e.lane = lane
	foes.append(e)
	return e


func _team(count: int, bow: bool = false) -> void:
	for s: GameState.Struct in st.structs:
		if s.kind != "barracks_sword" and not (bow and s.kind == "barracks_bow"):
			continue
		s.built = true
		s.blocks = true
		s.hp = s.max_hp
		if count > 6 and s.kind == "barracks_sword":
			s.tier = 2
		sim._struct_changed(s)
		sim._dirty = true
		for i in (count if s.kind == "barracks_sword" else 1):
			friends.append(sim._spawn_soldier(s, st.recruit_kind(s)))


# Только наземные мечники и лучники из этих сцен. В походе разрешён бой в упор,
# на посту командир ограничен радиусом поста, второй ряд ждёт свободного места.
func _can_fight(u: GameState.Soldier) -> bool:
	var band: Sim.Band = sim._bands.get(u.squad)
	if band == null or not u.alive:
		return false
	if u.kind == "archer":
		return sim._band_out(band) and sim._archer_threat(u) == null \
			and sim._xz(u.pos, sim._archer_spot(u, band)) <= Defs.ARCHER_AT \
			and sim._archer_aim(u, band.post, false) != null
	var chase := band.mode == "out" and band.leader != null and (band.arrived or band.intruder >= 0)
	for e in foes:
		if not e.alive or sim._sword_high(e):
			continue
		if sim._sword_reaches(u, e) and sim._clear_line(u.pos, e.pos) and (u.ring_foe != e.id or u.ring_row == 0):
			return true
		if not chase or sim._xz(band.leader.pos, e.pos) >= Defs.SORTIE_AGGRO:
			continue
		if u == band.leader and band.arrived and band.intruder < 0:
			var reach := float(Defs.SOLDIERS[u.kind]["reach"]) + float(Defs.ENEMIES[e.kind]["r"])
			if sim._xz(band.post, e.pos) > Defs.SORTIE_POST + reach:
				continue
		if sim._clear_line(u.pos, e.pos) and sim._scan_ring(u, e, Defs.SOLDIERS[u.kind], 0, true).x < 1.0e7:
			return true
	return false


func _step() -> void:
	sim.tick(Defs.TICK)
	sim.events.clear()
	for e in foes:
		if not e.alive:
			continue
		# В этих сценах все штурмующие пешие. Поле включает и ломаемые преграды.
		var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
		var route := st.sanctuary.alive() and sim._field[cell] < Sim.INF and not e.retreat
		enemy_watch.sample(e, st.time, route)
		if entered.has(e.id):
			continue
		if st.inside_walls(e.pos):
			entered[e.id] = st.time
			if jam.has(e.id):
				exits[e.id] = st.time - float(jam[e.id])
		elif sim._jam.has(e.id) and sim._ring_at(e.pos) <= 5.0 and not jam.has(e.id):
			jam[e.id] = st.time
	for u in friends:
		if u.alive:
			army_watch.sample(u, st.time, u.cd <= 0.0 and u.attack_t < 0.0 and _can_fight(u))


func _open(x: float) -> GameState.Struct:
	var s := st.struct_at(WorldMap.cell_of(x, Defs.WALL))
	sim._damage_struct(s, s.hp, s.pos)
	_check(not s.alive(), "не открылся проход x=%d" % x)
	return s


func _repairer(s: GameState.Struct) -> GameState.Hero:
	var h := sim.add_hero(1)
	h.pos = s.pos + Vector3(0, 0, -2.5)
	st.stock["stone"] = 100
	st.stock["wood"] = 100
	return h


func _passage(key: String) -> void:
	var gate := key == "gate"
	var close := key == "close"
	var left := _open(0.0 if gate else (-12.0 if close else -8.0))
	if gate:
		# Воронка оставляет одну из двух клеток створа.
		for i in 5:
			sim._emit(["crater", 1.0, Defs.WALL, 2.7, 0.85])
		_check(not sim._enemy_can_enter(WorldMap.cell_of(1, Defs.WALL), false)
			and sim._enemy_can_enter(WorldMap.cell_of(-1, Defs.WALL), false), "ширина ворот не одна клетка")
	else:
		_open(-8.0 if close else 8.0)
	var h := _repairer(left) if close else null
	sim._rebuild_fields()
	for i in (18 if close else (54 if gate else 36)):
		var x := float(i % 9 - 4) * (1.15 if gate else 2.0)
		if close:
			x = -13.5 + float(i % 6) - 2.5
		_spawn("orc", Vector3(x, 0, 33.0 + 1.3 * floori(i / (6.0 if close else 9.0))))
	var passed := {}
	var approaching := 0
	var started := false
	var changed := -1.0
	var reopened := -1.0
	var closed := false
	var breaks := 0
	var redirected := 0
	var stamp := sim._route_stamp
	var last := 0.0
	var first := -1.0
	for tick in int(round(30.0 / Defs.TICK)):
		if close and st.time >= 1.5:
			if not started:
				started = true
				for e in foes:
					if e.pos.z < e.home.z - 1.0 and e.pos.x < 0:
						approaching += 1
			sim.command(h.id, ["repair"])
		# В первый тик во дворе боец уже мог шагнуть вбок за край бреши.
		var old := {}
		for e in foes:
			if not entered.has(e.id):
				old[e.id] = e.pos
		var before := entered.size()
		_step()
		if close and changed < 0 and sim._route_stamp != stamp and left.alive():
			changed = st.time
		if close:
			if closed and not left.alive():
				reopened = st.time
				breaks += 1
			closed = left.alive()
		if entered.size() > before:
			if before == 0:
				first = st.time
			for e in foes:
				if entered.get(e.id, -1.0) != st.time:
					continue
				var gap := st.struct_at(WorldMap.cell_of(old[e.id].x, Defs.WALL))
				var x := roundi(gap.pos.x)
				_check(not gap.alive() and e.pos.z > Defs.WALL - 2, "вход через целую стену")
				passed[x] = int(passed.get(x, 0)) + 1
				if close and left.alive() and gap != left:
					redirected += 1
			last = st.time
		if entered.size() == foes.size() or st.over != "":
			break
	print("%s %.2f с, во дворе %d/%d, по x %s, первый/последний %.2f/%.2f с, вышли из затора во двор %d/%d" % [
		key, st.time, entered.size(), foes.size(), passed, first, last, exits.size(), jam.size()])
	if close:
		print("  Подошли %d, ремонт с 1.5 с, поле обновилось %.2f с, обошли при целой стене %d, повторных проломов %d, последний %.2f с" % [
			approaching, changed, redirected, breaks, reopened])
		_check(approaching > 0 and changed > 1.5 and redirected > 0, "не обнаружен обход после ремонта")
	if key == "gaps":
		_check(entered.size() == foes.size() and passed.has(-8) and passed.has(8), "не использованы обе бреши")
	var blocked := []
	for e in foes:
		if entered.has(e.id):
			continue
		var cell := WorldMap.cell_of(e.pos.x, e.pos.z)
		var next := sim._best_neighbor(sim._field, cell)
		if next >= 0 and st.map.crater_blocks(next):
			blocked.append(e.id)
		else:
			print("  Снаружи №%d, атак %d, последняя цель — строение №%d" % [e.id, e.act_seq, e.target_struct])
	if gate:
		print("  В створе открыта 1 клетка из 2. Направлены в глубокую воронку %s, исход %s" % [blocked, st.over])
		_check(not jam.is_empty() and exits.size() == jam.size(), "не подтверждён выход всех участников затора")
		_check(blocked.is_empty(), "поле ведёт в закрытую клетку при открытой соседней")
	_check(not passed.is_empty(), "во двор никто не вошёл")


# Две живые цели. После первого попадания герой чинит ворота и перекрывает
# прямой выстрел. Второй герой всё время стоит дальше на открытой местности.
func _switch_aim() -> void:
	var gate := _open(0.0)
	var a := _repairer(gate)
	var b := sim.add_hero(2)
	b.pos = Vector3(15, 0, 33)
	var e := _spawn("crossbowman", Vector3(0, 0, 33))
	var hit := -1.0
	var switched := -1.0
	var lost_again := false
	var second_hp := b.hp
	var wrong := 0
	for tick in int(round(10.0 / Defs.TICK)):
		var first_hp := a.hp
		if hit >= 0.0:
			sim.command(a.id, ["repair"])
		_step()
		if hit < 0 and a.hp < first_hp:
			hit = st.time
		elif a.hp < first_hp:
			lost_again = true
		if gate.alive() and e.attack_t == 0.0:
			if e.target_hero == b.id and switched < 0:
				switched = st.time
			if e.target_hero == a.id:
				wrong += 1
	print("aim попадание по №1 %.2f с, новая атака №2 %.2f с, урон №2 %.0f, атак сквозь ворота %d" % [hit, switched, second_hp - b.hp, wrong])
	_check(hit > 0 and gate.alive() and switched > hit and wrong == 0 and not lost_again and b.hp < second_hp, "смена цели после ремонта")


func _fronts() -> void:
	st.wave_dirs = [0, 2]
	_team(12)
	for i in 16:
		var at := Vector3((i % 5 - 2) * 1.5, 0, 63 + i / 5 * 2)
		if i < 10:
			_spawn("orc", at)
		else:
			_spawn("orc", Vector3(at.z, 0, at.x), 2)
	var assignment: Array[int] = []
	var contacts := [{}, {}]
	var attacks := [0, 0]
	for tick in int(round(40.0 / Defs.TICK)):
		_step()
		if tick == 0:
			for i in 2:
				assignment.append(sim._bands[i].dir)
		for u in friends:
			if u.alive and u.attack_t == 0.0 and st.enemies.has(u.target):
				var foe: GameState.Enemy = st.enemies[u.target]
				contacts[u.squad][foe.lane] = true
				attacks[u.squad] += 1
		if st.over != "" or st.phase != "night":
			break
	print("fronts %.2f с, 10 юг (0) + 6 восток (2), назначение %s, атаковали направления %s/%s, атак %s, прорывов %d" % [
		st.time, assignment, contacts[0].keys(), contacts[1].keys(), attacks, entered.size()])
	_check(assignment == [0, 2] and contacts[0].has(0) and contacts[1].has(2), "отряды не встретили оба фронта")
	_check(army_watch.idle.is_empty(), "простой при доступной цели на двух фронтах")


func _south(count: int, bow: bool) -> void:
	_team(count, bow)
	# Как в response_flank, резерв сохраняет южный пост до контакта.
	sim._queue.append({"t": 9999.0, "kind": "orc", "pos": Defs.SPAWNS[0], "lane": 0})
	for tick in int(round(40.0 / Defs.TICK)):
		_step()
		if sim._bands[0].arrived:
			break
	_check(sim._bands[0].arrived, "отряд не вышел на южный пост")
	for tick in int(round(6.0 / Defs.TICK)):
		_step()


# Стрелок в агро, но даже с края поста меч его не достаёт. Второй стоит на посту.
# Убираем первого через 5 с, чтобы проверить реальную доступность второго.
func _post() -> void:
	_south(1, false)
	var leader := friends[0]
	var band: Sim.Band = sim._bands[0]
	var far := _spawn("crossbowman", band.post + Vector3(0, 0, 9))
	for tick in int(round(2.0 / Defs.TICK)):
		_step()
	var near := _spawn("crossbowman", band.post + Vector3(2.5, 0, 0))
	var start := st.time
	var origin := leader.pos
	var moved := 0.0
	var held := 0.0
	var post := band.post
	var hit := -1.0
	var dist := sim._xz(leader.pos, near.pos)
	var clear := sim._clear_line(leader.pos, near.pos)
	var reach := float(Defs.SOLDIERS[leader.kind]["reach"]) + float(Defs.ENEMIES[near.kind]["r"])
	for tick in int(round(8.0 / Defs.TICK)):
		if tick == int(round(5.0 / Defs.TICK)):
			sim._damage_enemy(far, far.hp, "arrow")
		_step()
		if far.alive:
			moved = maxf(moved, sim._xz(leader.pos, origin))
			if leader.target == far.id:
				held += Defs.TICK
		if near.hp < near.max_hp and hit < 0:
			hit = st.time - start
	print("post предел %.2f + удар %.2f м, от поста до целей %.2f/%.2f м, до второй от командира %.2f м, путь свободен %s" % [
		Defs.SORTIE_POST, reach, sim._xz(post, far.pos), sim._xz(post, near.pos), dist, clear])
	print("  За 5 с держал дальнего %.2f с, смещение до %.2f м, удар по ближнему %.2f с (дальний снят на 5 с)" % [held, moved, hit])
	_check(clear and hit > 0 and hit < 5.0, "командир не сменил недоступную цель при живом дальнем стрелке")


func _flank(bow: bool) -> void:
	_south(3, bow)
	var leader: GameState.Soldier = sim._bands[0].leader
	var post := leader.pos
	var e := _spawn("crossbowman", post + Vector3(-15 if bow else -17, 0, 5.5))
	var start := st.time
	var hit := -1.0
	var reply := -1.0
	var home := -1.0
	var far := 0.0
	var pursuit := false
	for tick in int(round(10.0 / Defs.TICK)):
		_step()
		var inside := true
		for u in friends:
			if u.kind == "archer":
				continue
			if u.hp < u.max_hp and hit < 0:
				hit = st.time - start
			inside = inside and u.alive and st.inside_walls(u.pos)
			pursuit = pursuit or u.target == e.id
		if inside and home < 0:
			home = st.time - start
		if e.hp < e.max_hp and reply < 0:
			reply = st.time - start
		far = maxf(far, sim._xz(leader.pos, post))
		if home > 0 and not bow:
			break
	var result := "ответ %.2f с" % reply if bow else "все за стеной %.2f с" % home
	print("flank %s, попадание %.2f с, %s, командир отошёл до %.1f м, погоня %s" % [
		"с лучником" if bow else "без лучника", hit, result, far, pursuit])
	var reacted := (reply > 0 and far <= Defs.SORTIE_POST) if bow else home > hit
	_check(hit > 0 and not pursuit and reacted, "реакция на обстрел с фланга")
