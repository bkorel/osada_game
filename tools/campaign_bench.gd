extends SceneTree
## Е. Непрерывная партия с первого утра. Запуск и примеры — tools/campaign_bench.sh --help.
## До 5-го дня ни одно решение не зависит от будущей специализации.

const HOME := Vector3(1, 0, 19)
const GATE := Vector3(0, 0, Defs.WALL + 5)
const THINK := 6  # Решения пять раз в секунду, движение и симуляция — каждый тик.
const COMMON := ["barracks_bow", "hut", "storehouse", "barracks_sword", "hut+", "workshop", "mine"]
const LATE := ["forge", "barracks_bow+", "infirmary", "infirmary+", "hut++", "barracks_sword+", "barracks_musket",
	"mage_tower", "barracks_bow++", "griffin_nest", "barracks_musket+", "quarry"]


# Как в Б1, считаем снятые HP волны. Прирост мешка в момент удара
# отделяет добычу героев от ударов рабочих и поднятых на пути мешков.
class Meter extends Sim:
	var hero_damage := 0.0
	var defense_damage := 0.0
	var gathered := 0
	var food_spent := 0
	var wall_damage := 0.0
	var soul_hits := {}

	func _damage_enemy(e: GameState.Enemy, amount: float, how: String, hero_id: int = -1, tone: String = "foe") -> void:
		var before := e.hp
		super._damage_enemy(e, amount, how, hero_id, tone)
		if e.camp >= 0 or how == "siege":
			return
		if st.heroes.has(hero_id):
			hero_damage += before - e.hp
		else:
			defense_damage += before - e.hp

	func _damage_struct(s: GameState.Struct, amount: float, at: Vector3, by: String = "") -> void:
		var before := s.hp
		super._damage_struct(s, amount, at, by)
		if s.kind in ["wall", "gate"]:
			wall_damage += before - s.hp
		elif s == st.sanctuary and before > s.hp:
			var source := by if by != "" else "прочее"
			soul_hits[source] = float(soul_hits.get(source, 0.0)) + before - s.hp

	func _spend(cost: Dictionary) -> bool:
		if not super._spend(cost):
			return false
		food_spent += int(cost.get("food", 0))
		return true

	func _sword_hit(h: GameState.Hero) -> void:
		var before := h.carried()
		super._sword_hit(h)
		if h.carried() > before and st.phase == "day":
			gathered += h.carried() - before


class Bot:
	var h: GameState.Hero
	var task := ""
	var site: GameState.Struct
	var node: GameState.ResNode
	var enemy: GameState.Enemy
	var goal := HOME
	var path := PackedVector2Array()
	var blocked := 0
	var detours: Array[Vector2i] = []
	var skip := {}  # Недоступная цель не должна съедать весь день.
	var resource := ""
	var trips := 0
	var repairs := 0
	var stuck := 0

	func _init(hero: GameState.Hero) -> void:
		h = hero

	func reset() -> void:
		task = ""
		site = null
		node = null
		enemy = null
		path.clear()
		blocked = 0


var st: GameState
var sim: Meter
var bots: Array[Bot] = []
var sites := {}
var grid := AStarGrid2D.new()
var strategy := ""
var buys := PackedStringArray()
var peak := 0
var wall_peak := 0
var breach := "-"
var fallen := 0
var downs := 0
var abilities := 0
var farm_losses := 0
var quota_done := false
var day := 1


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 6:
		printerr("Запуск через tools/campaign_bench.sh --help")
		quit(1)
		return
	var map_seed := int(args[0])
	var players := int(args[1])
	strategy = args[2]
	var last := int(args[3])
	var join_day := int(args[4])
	var passive := int(args[5])
	print("Е зерно=%d героев=%d вход=%d путь=%s до=%d покой_с=%d" % [map_seed, players, join_day, strategy, last, passive])
	print("Склад=дерево/камень/железо/кристаллы/еда. Вылазки и ремонт в чел·с за день. Бой как Б1, стены — потерянные за ночь HP.")
	st = GameState.new(WorldMap.new(map_seed))
	sim = Meter.new(st, map_seed)
	bots.append(Bot.new(sim.add_hero(1, "hero_meshy")))
	for s in st.structs:
		if s.camp < 0:
			sites[s.kind] = s
	_map_paths()
	var result := ""
	for n in range(1, last + 1):
		day = n
		if n == 5:
			# Снимок только для сравнения, не для восстановления: в нём нет всего состояния Sim.
			print("СТАРТ 5 снимок=%s склад=%s %s" % [var_to_bytes(st.pack_full()).hex_encode().sha256_text().left(16), _stock(), _army()])
		if players == 2 and n == join_day:
			bots.append(Bot.new(sim.add_hero(2, "hero_red")))
		result = _cycle(passive == 0 or n < passive)
		if st.over != "":
			break
	print("ИТОГ ночь=%d исход=%s путь=%s/%s камень=%d склад=%s" % [
		day, result, st.workshop_path if st.workshop_path != "" else "-",
		st.barracks_path if st.barracks_path != "" else "-", st.sanctuary.hp, _stock()])
	quit(0)


func _cycle(active: bool) -> String:
	buys.clear()
	var day_ticks := 0
	var work_ticks := 0
	sim.food_spent = 0
	sim.gathered = 0
	for b in bots:
		b.reset()
		b.trips = 0
		b.repairs = 0
		b.stuck = 0
		b.skip.clear()
		b.detours.clear()
	print("ДЕНЬ %d героев=%d склад=%s" % [day, bots.size(), _stock()])
	while not st.is_night() and st.over == "":
		for b in bots:
			if not b.h.alive:
				b.reset()
				continue
			if day_ticks % THINK == 0:
				_learn(b.h)
				_work(b)
			if b.h.attack_cd > 0.0 and b.h.act == "work":
				work_ticks += 1
			if b.task in ["gather", "deposit", "scout"]:
				b.trips += 1
			elif b.task == "repair":
				b.repairs += 1
			_walk(b)
		sim.tick(Defs.TICK)
		_events(false)
		day_ticks += 1
	var trips := 0
	var repairs := 0
	var stuck := 0
	var carried := 0
	for b in bots:
		trips += b.trips
		repairs += b.repairs
		stuck += b.stuck
		carried += b.h.carried()
		b.reset()
		b.stuck = 0
	print("ЗАКАТ %d день=%.1f вылазки=%.1f рубка=%.1f добыто=%d в_мешках=%d ремонт=%.1f тупики=%d склад=%s поля=%d %s покупки=%s" % [
		day, day_ticks * Defs.TICK, trips * Defs.TICK, work_ticks * Defs.TICK, sim.gathered, carried,
		repairs * Defs.TICK, stuck, _stock(), _farms(), _army(), ",".join(buys) if not buys.is_empty() else "-"])
	peak = 0
	wall_peak = 0
	breach = "-"
	fallen = 0
	downs = 0
	abilities = 0
	farm_losses = 0
	sim.hero_damage = 0
	sim.defense_damage = 0
	sim.wall_damage = 0
	sim.soul_hits.clear()
	var frame := 0
	while st.is_night() and st.over == "":
		if active:
			for b in bots:
				if not b.h.alive:
					b.reset()
					continue
				if frame % THINK == 0:
					_learn(b.h)
					_fight(b)
				_walk(b)
		sim.tick(Defs.TICK)
		_events(true)
		_peaks()
		frame += 1
	var result := "рассвет"
	if st.over == "defeat":
		result = "поражение"
	elif st.over == "victory":
		result = "победа"
	elif st.wave_left > 0:
		result = "отход"
	var heroes := PackedStringArray()
	for b in bots:
		var h := b.h
		heroes.append("%d/%d/%d%d%d/%s/%d%d%d" % [h.level, h.xp, h.ability_levels[0], h.ability_levels[1],
			h.ability_levels[2], h.gear if h.gear != "" else "-", h.mastery[0], h.mastery[1], h.mastery[2]])
	print("НОЧЬ %d %s волна=%d секунд=%.2f пик=%d у_стен=%d пролом=%s павшие=%d падения=%d стены=%.1f урон_героев=%.1f урон_обороны=%.1f приёмы=%d герои(ур/опыт/ранги/вещь/мастерство)=%s поля_потеряны=%d еда_за_сутки_на_найм=%d камень=%d остаток=%d %s" % [
		day, "бой" if active else "покой", st.wave_total, st.night_time, peak, wall_peak, breach, fallen, downs,
		sim.wall_damage, sim.hero_damage, sim.defense_damage, abilities, ",".join(heroes), farm_losses, sim.food_spent, st.sanctuary.hp, st.wave_left, result])
	if not sim.soul_hits.is_empty() or result == "поражение":
		print("УГРОЗЫ %d урон_камню=%s склад=%s %s" % [day, sim.soul_hits, _stock(), _army()])
	return result


func _stock() -> String:
	return "%d/%d/%d/%d/%d" % [st.stock.wood, st.stock.stone, st.stock.iron, st.stock.crystal, st.stock.food]


func _army() -> String:
	var workers := 0
	var army := 0
	var veterans := 0
	var bows := 0
	for u: GameState.Soldier in st.soldiers.values():
		if not u.alive:
			continue
		if u.kind == "worker":
			workers += 1
			continue
		army += 1
		if u.veteran():
			veterans += 1
		if u.kind == "archer":
			bows += 1
	return "рабочие=%d войско=%d/%d лучники=%d ветераны=%d" % [workers, army, st.army_capacity(), bows, veterans]


func _farms() -> int:
	var count := 0
	for s in st.farms:
		if s.alive() and s.burn <= 0.0:
			count += 1
	return count


func _peaks() -> void:
	var alive := 0
	var near_wall := 0
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or e.camp >= 0:
			continue
		alive += 1
		if absf(maxf(absf(e.pos.x), absf(e.pos.z)) - Defs.WALL) <= 6.0:
			near_wall += 1
	peak = maxi(peak, alive)
	wall_peak = maxi(wall_peak, near_wall)


func _events(night: bool) -> void:
	for ev: Array in sim.events:
		match ev[0]:
			"struct":
				var s := st.structs[ev[1]]
				if s.camp < 0:
					for cell in s.cells:
						_refresh(cell)
			"node":
				if int(ev[2]) <= 0:
					_refresh_near(st.nodes[ev[1]].pos)
			"sprout", "crater":
				_refresh_near(Vector3(ev[3], 0, ev[4]) if ev[0] == "sprout" else Vector3(ev[1], 0, ev[2]))
			"fx":
				if not night:
					continue
				match ev[1]:
					"soldier_down": fallen += 1
					"hero_down": downs += 1
					"ability": abilities += 1
					"collapse":
						var kind := st.structs[ev[3]].kind
						if breach == "-" and kind in ["wall", "gate"]:
							breach = "%.2f" % st.night_time
						if kind == "farm":
							farm_losses += 1
	sim.events.clear()


# Днём первый герой ведёт стройку, второй помогает с запасами и сам покупает экипировку.
func _work(b: Bot) -> void:
	var h := b.h
	if st.phase_left < 6.0 and b.task != "deposit":
		if b.task == "home":
			return
		b.reset()
		b.task = "home"
		_route(b, HOME)
		return
	if b.task == "deposit":
		if h.carried() == 0:
			b.reset()
		elif b.path.is_empty():
			_route(b, HOME)
			return
		else:
			return
	if b.task in ["gather", "scout"]:
		_gather(b)
		return
	if b.site != null:
		_interact(b)
		return
	if b.task != "" and not b.path.is_empty():
		return
	b.reset()
	if h.carried() > 0:
		_return_load(b)
		return
	if h.id == 1 and _projects(b):
		return
	if h.id == 2 and day >= 5 and h.gear == "" and st.has_building("forge") and Defs.can_pay(st.stock, Defs.HERO_GEAR_COST):
		if _visit(b, "gear", sites.forge):
			return
	if st.phase_left > 19.0:
		var need := _need(b)
		if need != "":
			b.resource = need
			_find_resource(b)
			return
	if h.pos.distance_to(HOME) > 2.0:
		b.task = "home"
		_route(b, HOME)


func _visit(b: Bot, task: String, s: GameState.Struct) -> bool:
	if s == null or b.skip.has(s.id):
		return false
	b.task = task
	b.site = s
	_route(b, s.pos)
	return true


func _projects(b: Bot) -> bool:
	var hut: GameState.Struct = sites.hut
	var bow: GameState.Struct = sites.barracks_bow
	var sword: GameState.Struct = sites.barracks_sword
	var workshop: GameState.Struct = sites.workshop
	if st.sanctuary.hp < st.sanctuary.max_hp and Defs.can_pay(st.stock, Defs.SOUL_HEAL_COST):
		if _visit(b, "heal", st.sanctuary):
			return true
	for s in st.structs:
		if s.camp >= 0 or not s.built or not s.breakable() or s.hp >= s.max_hp * 0.6:
			continue
		var res := String(Defs.STRUCT[s.kind].get("repair", ""))
		if int(st.stock.get(res, 0)) <= 0 or s.kind in ["bridge", "wall", "gate"]:
			continue
		if s.kind == "farm" and (st.phase_left < 35.0 or not Defs.can_pay(st.stock, Defs.FARM_RESTORE)):
			continue
		if _visit(b, "repair", s):
			return true
	if hut.alive() and st.hut_mode_names()[hut.mode] != "все ресурсы" and _visit(b, "mode", hut):
		return true
	if bow.alive():
		for s in st.structs:
			if s.slot and s.weapon != "" and s.post == 0 and _visit(b, "crew", s):
				return true
	if day >= 5:
		if workshop.alive() and st.workshop_path == "" and Defs.can_pay(st.stock, Defs.WORKSHOP_PATH_COST):
			if _visit(b, "specialize", workshop):
				return true
		if sword.alive() and st.barracks_path == "" and Defs.can_pay(st.stock, Defs.BARRACKS_PATH_COST):
			if _visit(b, "specialize", sword):
				return true
		if not quota_done and bow.alive() and sword.alive() and st.barracks_path != "":
			if _visit(b, "quota", bow):
				return true
		if b.h.gear == "" and st.has_building("forge") and Defs.can_pay(st.stock, Defs.HERO_GEAR_COST):
			if _visit(b, "gear", sites.forge):
				return true
		if strategy == "artillery" and st.workshop_path == "artillery" and st.weapon_blocked("ballista") == "":
			for s in st.structs:
				if s.slot and s.weapon == "" and _visit(b, "weapon", s):
					return true
	# Резерв на выбор обеих веток важнее необязательной стройки.
	# Начальный камень бережём на лучников: первая ходка за деревом
	# позволяет запустить обучение ещё до похода к каменоломне.
	var plan: Array = COMMON.duplicate() if bow.built else ["barracks_bow"]
	if day >= 5 and st.workshop_path != "" and st.barracks_path != "":
		plan.append_array(LATE)
	for project: String in plan:
		var kind := project.replace("+", "")
		var s: GameState.Struct = sites.get(kind)
		if s == null or b.skip.has(s.id) or (kind == "mine" and st.phase_left < 50.0):
			continue
		var level := 1 + project.count("+")
		var info: Dictionary = Defs.STRUCT[kind]
		if level == 1 and not s.built and Defs.can_pay(st.stock, info.cost):
			return _visit(b, "build", s)
		if level == s.tier + 1 and s.alive() and Defs.can_pay(st.stock, info["upgrade" if level == 2 else "upgrade2"]):
			return _visit(b, "barracks" if kind.begins_with("barracks_") else "upgrade", s)
	return false


func _interact(b: Bot) -> void:
	var s := b.site
	var h := b.h
	if h.pos.distance_to(s.pos) > 8.0 and not b.path.is_empty():
		return
	var opt := st.options_for(h)
	var use: Dictionary = opt.get("use", {})
	var label := ""
	match b.task:
		"build", "barracks", "heal", "mode":
			var action := "hut" if b.task == "mode" else b.task
			if use.get("s") == s and use.what == action:
				var previous := s.tier
				var hp := s.hp
				sim.command(h.id, ["use"])
				if b.task == "mode":
					b.reset()
					return
				if action == "barracks" and s.tier > previous:
					quota_done = false
				if s.tier > previous or (action == "build" and s.built) or s.hp > hp:
					label = "heal" if action == "heal" else s.kind + str(s.tier)
		"upgrade":
			if opt.get("upgrade", {}).get("s") == s:
				var previous := s.tier
				sim.command(h.id, ["upgrade"])
				if s.tier > previous:
					label = s.kind + str(s.tier)
		"repair":
			if s.hp >= s.max_hp or int(st.stock[Defs.STRUCT[s.kind].repair]) <= 0:
				b.reset()
				return
			if opt.get("repair") == s:
				sim.command(h.id, ["repair"])
				return
		"specialize":
			var key := "fortifications" if strategy == "fort" else "artillery"
			if s.kind != "workshop":
				key = "veterans" if strategy == "fort" else "recruits"
			if opt.get("castle_paths", {}).has(key):
				sim.command(h.id, ["castle_path", key])
				if key in [st.workshop_path, st.barracks_path]:
					label = key
		"quota":
			if opt.get("army") == s:
				label = _order(h, s)
				if quota_done:
					b.reset()
					return
		"crew":
			if opt.get("crew", {}).get("s") == s:
				sim.command(h.id, ["crew"])
				if s.post > 0:
					label = "crew" + str(s.id)
		"weapon":
			if opt.get("weapons") == s:
				sim.command(h.id, ["weapon", "ballista", s.id])
				if s.weapon == "ballista":
					label = "ballista" + str(s.id)
		"gear":
			var gear := "shield" if strategy == "fort" else "blade"
			if h.look == "hero_red":
				gear = "power" if strategy == "fort" else "speed"
			if st.hero_gear_offer(h, gear).ok:
				sim.command(h.id, ["hero_gear", gear])
				if h.gear == gear:
					label = gear
	if label != "":
		buys.append(label)
		b.reset()
	elif b.path.is_empty():
		_abandon(b)


# Одно место отдаём выбранной роли. Ручная квота не растёт автоматически
# при покупке следующего яруса, поэтому заново сверяем её с общим списком.
func _order(h: GameState.Hero, yard: GameState.Struct) -> String:
	var sword: GameState.Struct = sites.barracks_sword
	var extra := 1 if strategy == "artillery" else -1
	var want := {"archer": st.train_cap(yard) + extra,
		"swordsman": st.train_cap(sword) - st.squad_count(sword) - extra}
	for delta: int in [-1, 1]:
		for row in st.army_roster():
			if not want.has(row.kind):
				continue
			var diff := int(want[row.kind]) - int(row.quota)
			if signi(diff) == delta and not st.army_quota_event(h, yard.id, row.kind, delta).is_empty():
				sim.command(h.id, ["army_quota", yard.id, row.kind, delta])
				return "заказ" + str(row.kind) + str(int(row.quota) + delta)
	quota_done = true
	return ""


# Склад пополняем до цели, а не все оставшиеся секунды. Перед развилкой
# оставляем запас железа и стройматериалов, после неё рассчитываем на хижину.
func _need(b: Bot) -> String:
	var goals := {"wood": 85, "stone": 60, "iron": 40}
	if day >= 5 and st.workshop_path != "" and st.barracks_path != "":
		goals = {"wood": 60, "stone": 42, "iron": 22}
	if day == 1:
		goals.iron = 0
		if not sites.barracks_bow.built and b.h.id == 1:
			goals.stone = 0
	var best := ""
	var score := 0.0
	for key: String in goals:
		var want := int(goals[key])
		if want <= 0 or b.skip.has(key):
			continue
		var lack := 1.0 - float(st.stock[key]) / want
		if key == "iron" and (st.phase_left < 42 or not sites.storehouse.built):
			continue
		if key == "wood":
			lack *= 1.3
		if b.h.id == 2 and bots[0].resource == key and bots[0].task in ["gather", "scout"]:
			lack *= 0.3
		if lack > score:
			score = lack
			best = key
	return best


func _return_load(b: Bot) -> void:
	b.reset()
	b.task = "deposit"
	_route(b, HOME)


func _find_resource(b: Bot) -> void:
	var h := b.h
	var best := INF
	var node: GameState.ResNode
	# Сначала видимые ресурсы. Если нужного нет, идём разведать известные
	# по карте места залежей, а не целимся в конкретную точку под туманом.
	st.sight_open()
	for n in st.nodes:
		if n.left <= 0 or n.kind == "sapling" or Defs.NODES[n.kind].res != b.resource or b.skip.has(-1 - n.id):
			continue
		if b.h.id == 2 and bots[0].node == n:
			continue
		var d := h.pos.distance_to(n.pos) + 0.35 * GATE.distance_to(n.pos)
		# Валуны подбираем по дороге, целую ходку лучше потратить на залежь.
		if n.kind == "rock" and h.pos.distance_to(n.pos) > 10:
			continue
		if d < best and st.sight_at(n.pos.x, n.pos.z, 0.0):
			node = n
			best = d
	st.sight_close()
	if node != null:
		b.node = node
		b.task = "gather"
		_route(b, node.pos)
		return
	var spots: Array = WorldMap.FORESTS if b.resource == "wood" else WorldMap.STONE_SITES
	var goal := Vector3.ZERO
	for spot: Dictionary in spots:
		if spot.get("kind", "wood") != b.resource or b.skip.has(spot.at):
			continue
		var pos := Vector3(spot.at.x, 0, spot.at.y)
		var d := h.pos.distance_to(pos)
		if d < 12:
			b.skip[spot.at] = true
		elif d < best:
			best = d
			goal = pos
	if goal != Vector3.ZERO and h.carried() == 0:
		b.task = "scout"
		_route(b, goal)
	else:
		if h.carried() == 0:
			b.skip[b.resource] = true
		_return_load(b)


func _gather(b: Bot) -> void:
	var h := b.h
	if h.swing >= 0.0:
		return
	if h.carried() >= st.carry_cap() or st.phase_left <= 5.0 + h.pos.distance_to(HOME) / Defs.HERO_SPEED:
		_return_load(b)
		return
	if b.task == "scout":
		if b.path.is_empty() or h.pos.distance_to(b.goal) < 11.0:
			b.skip[Vector2(b.goal.x, b.goal.z)] = true
			_find_resource(b)
		return
	if b.node.left <= 0:
		_find_resource(b)
		return
	if h.pos.distance_to(b.node.pos) < Defs.GATHER_REACH + 0.5:
		var dir := (b.node.pos - h.pos).normalized()
		if not st.gather_target(h, dir).is_empty():
			b.path.clear()
			if h.attack_cd <= 0.0:
				sim.command(h.id, ["atk", dir])
			return
	if b.path.is_empty():
		_abandon(b)


func _learn(h: GameState.Hero) -> void:
	if h.mastery_points > 0:
		# В обеих стратегиях одинаковая прокачка. Так измеряем разницу именно между замками.
		var choices := ["health", "damage", "recovery"]
		var spent := h.mastery[0] + h.mastery[1] + h.mastery[2]
		var boost := st.mastery_offer(h, choices[spent % choices.size()])
		if boost.ok:
			sim.command(h.id, boost.cmd)
	if h.ability_points < Defs.ABILITY_COST:
		return
	for slot: int in [2, 3, 1]:
		var offer := st.ability_offer(h, slot)
		if offer.ok and (offer.level == 0 or slot == 1 or h.ability_levels[0] == 3):
			sim.command(h.id, offer.cmd)
			return


func _fight(b: Bot) -> void:
	var h := b.h
	var best := INF
	var target: GameState.Enemy
	st.sight_open()
	for e: GameState.Enemy in st.enemies.values():
		if not e.alive or e.camp >= 0:
			continue
		var d := h.pos.distance_to(e.pos)
		if st.inside_walls(e.pos):
			d *= 0.6
		if d < best and st.sight_at(e.pos.x, e.pos.z, 1.0):
			best = d
			target = e
	st.sight_close()
	b.enemy = target
	if target == null:
		if b.goal != GATE or (b.path.is_empty() and h.pos.distance_to(GATE) > 2.0):
			_route(b, GATE)
		return
	var dir := target.pos - h.pos
	dir.y = 0
	var dist := dir.length()
	var ranger := h.look == "hero_red"
	if dist < 1.6 or (ranger and dist < 9 and st.inside_walls(h.pos) == st.inside_walls(target.pos)):
		b.path.clear()
	elif b.path.is_empty() or b.goal.distance_to(target.pos) > 2.0:
		_route(b, target.pos)
	var reach: Array = [Defs.BOLT_RANGE, 4.0, Defs.RAIN_RANGE] if ranger else [Defs.SPIN_RADIUS, Defs.SHIELD_RANGE, Defs.AURA_RADIUS]
	for slot: int in [3, 1, 2]:
		if dist <= float(reach[slot - 1]) and HeroTechniques.ready(h, slot):
			sim.command(h.id, ["ability", slot, target.pos])
			if h.ability_lock > 0.0:
				if slot == 2:
					b.path.clear()
				return
	if dist <= Defs.SWORD_RANGE and h.attack_cd <= 0.0:
		sim.command(h.id, ["atk", dir.normalized()])
	if dist <= Defs.BOLT_RANGE and h.shoot_cd <= 0.0:
		sim.command(h.id, ["shoot", dir.normalized()])


# Сетка нужна только для выбора направления. Сам шаг, включая замедление и
# коллизии, каждый тик считаем по тем же правилам, что локальный игрок.
func _map_paths() -> void:
	grid.region = Rect2i(0, 0, Defs.GRID, Defs.GRID)
	grid.cell_size = Vector2.ONE * Defs.CELL
	grid.offset = grid.cell_size * 0.5 - Vector2.ONE * Defs.HALF
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for cell in Defs.GRID * Defs.GRID:
		_refresh(cell)


func _refresh(cell: int) -> void:
	var p := WorldMap.cell_center(cell)
	var solid := st.node_fit[cell] != 0 or st.node_blocks(cell) or not st.hero_can_enter(cell)
	# Не заводим наземный маршрут на середину лестницы.
	if not solid and st.inside_walls(p) and maxf(absf(p.x), absf(p.z)) > Defs.WALL - 5.0:
		solid = st.on_wall_walk(p)
	grid.set_point_solid(Vector2i(cell % Defs.GRID, cell / Defs.GRID), solid)


func _refresh_near(p: Vector3) -> void:
	var cell := WorldMap.cell_of(p.x, p.z)
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var i := cell + dz * Defs.GRID + dx
			if i >= 0 and i < st.node_fit.size():
				_refresh(i)


func _cell(p: Vector3) -> Vector2i:
	var cell := WorldMap.cell_of(p.x, p.z)
	return Vector2i(cell % Defs.GRID, cell / Defs.GRID)


func _route(b: Bot, goal: Vector3, via := Vector3.INF) -> void:
	var start := _cell(b.h.pos if via == Vector3.INF else via)
	var end := _cell(goal)
	b.goal = goal
	# Даже между двумя свободными центрами на отрезок может выступать
	# валун. Обходы локальны для героя и не меняют карту второго игрока.
	var excluded: Array[Vector2i] = []
	for cell in b.detours:
		if cell != start and not grid.is_point_solid(cell):
			grid.set_point_solid(cell)
			excluded.append(cell)
	# Целью часто служит сама преграда. Идём к ближайшему свободному
	# центру на её краю. Взаимодействовать можно и раньше, по options_for.
	if grid.is_point_solid(end):
		var best := INF
		var center := end
		for dz in range(-3, 4):
			for dx in range(-3, 4):
				var cell := center + Vector2i(dx, dz)
				if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell):
					continue
				var d := grid.get_point_position(cell).distance_to(Vector2(goal.x, goal.z)) + 0.6 * cell.distance_to(start)
				if d < best:
					best = d
					end = cell
	b.path.clear()
	if not grid.is_point_solid(end):
		b.path = grid.get_point_path(start, end)
		if b.path.size() > 1 and (grid.is_point_solid(start) or st.is_night()):
			b.path.remove_at(0)
	for cell in excluded:
		grid.set_point_solid(cell, false)


func _abandon(b: Bot) -> void:
	if b.stuck == 0:
		print("ТУПИК %d %s герой=%d дело=%s от=%s к=%s груз=%d" % [day, st.phase, b.h.id, b.task if b.task != "" else "бой", b.h.pos, b.goal, b.h.carried()])
	b.stuck += 1
	if b.site != null:
		b.skip[b.site.id] = true
	if b.node != null:
		b.skip[-1 - b.node.id] = true
	if b.task == "scout":
		b.skip[Vector2(b.goal.x, b.goal.z)] = true
	b.reset()


func _walk(b: Bot) -> void:
	var h := b.h
	var p := Vector2(h.pos.x, h.pos.z)
	while not b.path.is_empty() and p.distance_to(b.path[0]) < 0.15:
		b.path.remove_at(0)
	if b.path.is_empty():
		if h.moving:
			sim.command(h.id, ["move", h.pos, h.yaw, false, h.aim])
		return
	var speed := Defs.HERO_SPEED * st.moat_mul(h.pos.x, h.pos.z, false)
	if h.slow > 0.0:
		speed *= maxf(h.slow_mul, 0.05)
	var step := Vector3(b.path[0].x - p.x, 0, b.path[0].y - p.y).limit_length(speed * Defs.TICK)
	var pos := st.hero_try_step(h.pos, step)
	var aim := b.enemy.pos if b.enemy != null else b.goal
	var before := h.pos
	sim.command(h.id, ["move", pos, atan2(-step.x, -step.z), true, aim])
	if h.pos.distance_to(before) < 0.001:
		b.blocked += 1
		if b.blocked >= 3 * THINK:
			_abandon(b)
		elif b.blocked % THINK == 0:
			_detour(b)
	else:
		b.blocked = 0


# Если герой зацепился у края клетки, сначала отходим к доступному
# соседнему центру. Простое повторение того же пути оставило бы груз снаружи.
func _detour(b: Bot) -> void:
	var p := b.h.pos
	var blocked := _cell(Vector3(b.path[0].x, 0, b.path[0].y))
	if not b.detours.has(blocked):
		b.detours.append(blocked)
	if b.detours.size() > 6:
		b.detours.pop_front()
	var start := _cell(p)
	var best := INF
	var way := Vector2.ZERO
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var cell := start + Vector2i(dx, dz)
			if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell) or b.detours.has(cell):
				continue
			var q := grid.get_point_position(cell)
			var to := Vector3(q.x, p.y, q.y)
			var d := to.distance_to(b.goal) + p.distance_to(to)
			if d >= best or p.distance_to(to) < 0.25:
				continue
			var clear := true
			for i in range(1, 9):
				var mid := p.lerp(to, i / 8.0)
				if not st.hero_fits(mid.x, mid.z):
					clear = false
					break
			if clear:
				best = d
				way = q
	if best < INF:
		_route(b, b.goal, Vector3(way.x, 0, way.y))
		b.path.insert(0, way)
	else:
		_route(b, b.goal)
