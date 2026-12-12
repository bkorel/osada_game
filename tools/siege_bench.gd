extends SceneTree
## Б1. Независимые ночи, две одинаково подготовленные партии на каждую пару.
## Запуск через tools/siege_bench.sh [--pair] [зерно ...].

const NIGHTS := [5, 6, 7, 10]
const STOCK := {"wood": 80, "stone": 80, "iron": 40, "crystal": 0}
const WALL_BAND := 6.0


# Только наблюдение: реальная потеря HP после брони и отсечения лишнего урона.
# Смерть машины от "siege" после высадки не записываем на счёт защитников.
class Meter extends Sim:
	var heroes_damage := 0.0
	var defense_damage := 0.0

	func _damage_enemy(e: GameState.Enemy, amount: float, how: String, hero_id: int = -1, tone: String = "foe") -> void:
		var before := e.hp
		super._damage_enemy(e, amount, how, hero_id, tone)
		if e.camp >= 0 or how == "siege":
			return
		if st.heroes.has(hero_id):
			heroes_damage += before - e.hp
		else:
			defense_damage += before - e.hp


# Грубый маршрут по начальной карте у замка. Даже если путь устарел,
# сама игра решает, пройдёт ли следующий шаг через текущие препятствия.
class Bot:
	var grid := AStarGrid2D.new()
	var target: GameState.Enemy
	var path := PackedVector2Array()

	func _init(st: GameState) -> void:
		grid.region = Rect2i(-32, -32, 64, 64)
		grid.cell_size = Vector2.ONE * Defs.CELL
		grid.offset = grid.cell_size * 0.5
		grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		grid.update()
		for x in range(grid.region.position.x, grid.region.end.x):
			for z in range(grid.region.position.y, grid.region.end.y):
				var cell := Vector2i(x, z)
				var p := grid.get_point_position(cell)
				if not st.hero_fits(p.x, p.y):
					grid.set_point_solid(cell)

	func _cell(p: Vector3) -> Vector2i:
		return Vector2i(floori(p.x / Defs.CELL), floori(p.z / Defs.CELL))

	func _plan(st: GameState, h: GameState.Hero) -> void:
		target = null
		var best := INF
		# Пока врага не видно, выходим за южные ворота.
		var goal := Vector3(0, 0, Defs.WALL + 5.0)
		for e: GameState.Enemy in st.enemies.values():
			if not e.alive or e.camp >= 0 or not grid.is_in_boundsv(_cell(e.pos)):
				continue
			var d := h.pos.distance_squared_to(e.pos)
			if d < best and st.sight_at(e.pos.x, e.pos.z, 1.0):
				target = e
				best = d
				goal = e.pos
		path = grid.get_point_path(_cell(h.pos), _cell(goal), true)
		if path.size() > 1:
			path.remove_at(0)

	func play(sim: Sim, h: GameState.Hero, frame: int) -> void:
		if not h.alive or h.mount >= 0:
			return
		var st := sim.st
		if frame % 6 == 0:
			_plan(st, h)
		if target != null and (not target.alive or not st.sight_at(target.pos.x, target.pos.z, 1.0)):
			target = null
		var p := Vector2(h.pos.x, h.pos.z)
		while not path.is_empty() and p.distance_to(path[0]) < 0.35:
			path.remove_at(0)
		var aim := target.pos if target != null else h.pos
		var delta := Vector3(aim.x - h.pos.x, 0, aim.z - h.pos.z)
		var step := Vector3.ZERO
		if not path.is_empty() and (target == null or delta.length() > 1.6):
			var speed := Defs.HERO_SPEED * st.moat_mul(h.pos.x, h.pos.z, false)
			if h.slow > 0.0:
				speed *= maxf(h.slow_mul, 0.05)
			step = Vector3(path[0].x - p.x, 0, path[0].y - p.y).limit_length(speed * Defs.TICK)
		var pos := st.hero_try_step(h.pos, step)
		var yaw := atan2(-step.x, -step.z) if not step.is_zero_approx() else h.yaw
		sim.command(h.id, ["move", pos, yaw, not step.is_zero_approx(), aim])
		if target == null:
			return
		var dir := Vector3(aim.x - pos.x, 0, aim.z - pos.z)
		if dir.length() <= Defs.SWORD_RANGE and h.attack_cd <= 0.0:
			sim.command(h.id, ["atk", dir.normalized()])
		if dir.length() <= Defs.BOLT_RANGE and h.shoot_cd <= 0.0:
			sim.command(h.id, ["shoot", dir.normalized()])


func _initialize() -> void:
	var pair := false
	var seeds: Array[int] = []
	for arg in OS.get_cmdline_user_args():
		if arg == "--pair":
			pair = true
		elif arg.is_valid_int():
			seeds.append(int(arg))
		else:
			printerr("Ожидается tools/siege_bench.sh [--pair] [зерно ...], получено " + arg)
			quit(1)
			return
	if seeds.is_empty():
		seeds.append(7)
	# Делим по целым парам, смежными отрезками. Порядок строк не зависит от числа процессов.
	var parts := maxi(1, int(OS.get_environment("OSADA_BENCH_PARTS")))
	var part := int(OS.get_environment("OSADA_BENCH_PART"))
	var total := seeds.size() * (1 if pair else NIGHTS.size() * 4)
	if part == 0:
		print("Б1. Независимые ночи. Казармы I = 6+6, II = 12+12 (командиры с мечниками + лучники). Склад %s." % [STOCK])
		print("Штурм без диких тварей. Пики по тикам. У стен — полоса ±%.0f м от квадрата наружной стены. Пролом — первая стена или ворота." % WALL_BAND)
		print("Секунды от заката. Павшие с пополнениями, падения героев, потеря HP наружных стен и ворот. Урон по волне в HP. Отход — предел ночи.")
		print("зерно ночь игроков казармы герои волна секунд пик у_стен пролом павшие падения стены урон_героев урон_обороны исход")
	var index := 0
	var count := 0
	for map_seed in seeds:
		for night: int in NIGHTS:
			for players in [1, 2]:
				for advanced in [true, false]:
					if pair and (night != NIGHTS[0] or players != 1 or not advanced):
						continue
					var slot := floori(float(index * parts) / total)
					index += 1
					if slot != part:
						continue
					for active in [false, true]:
						print(_run(map_seed, night, players, advanced, active))
						count += 1
	print("Б1 часть %d готова, боёв %d" % [part, count])
	quit(0)


func _run(map_seed: int, night: int, players: int, advanced: bool, active: bool) -> String:
	var st := GameState.new(WorldMap.new(map_seed))
	var sim := Meter.new(st, map_seed)
	for i in players:
		sim.add_hero(i + 1)
	if advanced:
		sim.fill_army2()
	else:
		sim.fill_barracks(true)
	st.stock = STOCK.duplicate()
	st.day = night
	st.phase_left = Defs.TICK
	var bots: Array[Bot] = []
	if active:
		for i in players:
			bots.append(Bot.new(st))
	var shell: Array[GameState.Struct] = []
	for s: GameState.Struct in st.structs:
		if s.kind in ["wall", "gate"]:
			shell.append(s)
	var peak := 0
	var wall_peak := 0
	var breach := "-"
	var fallen := 0
	var downs := 0
	var frame := 0
	sim.tick(Defs.TICK)
	while st.phase == "night" and st.over == "":
		for i in bots.size():
			bots[i].play(sim, st.heroes[i + 1], frame)
		sim.tick(Defs.TICK)
		frame += 1
		var alive := 0
		var near_wall := 0
		for e: GameState.Enemy in st.enemies.values():
			if not e.alive or e.camp >= 0:
				continue
			alive += 1
			if absf(maxf(absf(e.pos.x), absf(e.pos.z)) - Defs.WALL) <= WALL_BAND:
				near_wall += 1
		peak = maxi(peak, alive)
		wall_peak = maxi(wall_peak, near_wall)
		for ev: Array in sim.events:
			if ev[0] != "fx":
				continue
			if ev[1] == "soldier_down":
				fallen += 1
			elif ev[1] == "hero_down":
				downs += 1
			elif ev[1] == "collapse" and breach == "-" and st.structs[ev[3]] in shell:
				breach = "%.2f" % st.night_time
		sim.events.clear()
	var lost := 0.0
	for s in shell:
		lost += s.max_hp - s.hp
	var result := "рассвет"
	if st.over == "defeat":
		result = "поражение"
	elif st.wave_left > 0:
		result = "отход"
	return "%d %d %d %s %s %d %.2f %d %d %s %d %d %.1f %.1f %.1f %s" % [
		map_seed, night, players, "II" if advanced else "I", "бой" if active else "покой",
		st.wave_total, st.night_time, peak, wall_peak, breach, fallen, downs, lost,
		sim.heroes_damage, sim.defense_damage, result]
