class_name CampTraining
extends RefCounted
## Подготовку ведёт только хозяин партии. В дневник попадает последнее наблюдение,
## поэтому за пределами обзора даже по изменению ступени нельзя узнать о ремонте.

var _ranks := {}  # номер мастерской → сколько ступеней она даёт сейчас
var _best := {}   # лучшая подготовка этой мастерской, чтобы помнить потери после ремонта
var _trade_day := {}


func level(st: GameState, base: int) -> int:
	var total := 0
	for shop in st.camp_workshops:
		if shop.camp == base and shop.alive():
			total += int(_ranks.get(shop.id, 0))
	return total


func speed(st: GameState, base: int, faction: String) -> float:
	if Defs.BASES[base]["faction"] != faction:
		return 1.0
	return 1.0 + level(st, base) * float(Defs.CAMP_TRAINING[faction]["step"]) / 100.0


func ruin(shop: GameState.Struct) -> void:
	_ranks.erase(shop.id)


## Считаем до утренней отстройки: только переживший ночь дом получает ступень.
## Без барака нет снабжения, без строителя доступна лишь первая ступень.
func dawn(sim: Sim, base: int) -> void:
	var carriers := false
	var builder := false
	for s: GameState.Struct in sim._camp_sites[base]:
		if s.alive():
			carriers = carriers or s.kind == "camp_hauler"
			builder = builder or s.kind == "camp_builder"
	var cap := 0
	if carriers:
		for reserve: Dictionary in Defs.CAMP_RESERVES:
			if not Defs.can_pay(sim.st.base_stock[base], reserve):
				break
			cap += 1
			if not builder:
				break
	for shop in sim.st.camp_workshops:
		if shop.camp != base:
			continue
		if not shop.alive():
			ruin(shop)
			continue
		var rank := int(_ranks.get(shop.id, 0))
		rank += signi(cap - rank)
		_ranks[shop.id] = rank
		_best[shop.id] = maxi(rank, int(_best.get(shop.id, 0)))
	if Defs.BASES[base]["faction"] == "necropolis":
		var repair := level(sim.st, base) * int(Defs.CAMP_TRAINING.necropolis.step)
		if repair > 0:
			_repair(sim, base, repair)


## Чиним только уцелевшие здания. Ни руины, ни оплаченный недострой так не поднять.
func _repair(sim: Sim, base: int, amount: int) -> void:
	for s in sim.st.structs:
		if s.camp != base or not s.alive() or s.hp >= s.max_hp:
			continue
		s.hp = minf(s.max_hp, s.hp + amount)
		sim._struct_changed(s)
		sim._dirty = true


## На трёх сторонах может не быть доступной жилы. Копим ровно на одну
## мастерскую, оставляя на складе дерево для самой стройки.
func trade(sim: Sim, base: int) -> void:
	var bag: Dictionary = sim.st.base_stock[base]
	var cost: Dictionary = Defs.STRUCT.camp_workshop.cost
	var stock := int(bag.get("iron", 0))
	var iron := mini(Defs.CAMP_IRON_DAILY, int(cost.iron) - stock)
	var wood := iron * Defs.CAMP_WOOD_PER_IRON
	if iron <= 0 or _trade_day.get(base, -1) == sim.st.day or int(bag.get("wood", 0)) < int(cost.wood) + wood:
		return
	var builder := false
	for s: GameState.Struct in sim._camp_sites[base]:
		if s.kind == "camp_builder" and s.alive():
			builder = true
		if s.built and not s.alive() and int(bag.wood) - wood < int(Defs.STRUCT[s.kind].cost.wood):
			return
	if not builder:
		return
	var next := bag.duplicate()
	next.wood -= wood
	next.iron = stock + iron
	_trade_day[base] = sim.st.day
	sim._emit(["base_stock", base, next])


## У ворот с дороги видны обе площадки. Дальний доклад вышки и серый туман
## не открывают развитие базы, даже если сегодня ночью она идёт на штурм.
func observe(sim: Sim) -> void:
	var st := sim.st
	for h: GameState.Hero in st.heroes.values():
		if not h.alive:
			continue
		for base in Defs.BASES.size():
			if sim._xz(h.pos, sim._base_gate(base)) > Defs.HERO_SIGHT_DAY:
				continue
			var count := 0
			var live := 0
			var peak := 0
			var seen := true
			for shop in st.camp_workshops:
				if shop.camp != base:
					continue
				if sim._xz(h.pos, shop.pos) > Defs.HERO_SIGHT_DAY:
					seen = false
					break
				count += 1
				if shop.alive():
					live += 1
				peak += int(_best.get(shop.id, 0))
			if seen and count > 0:
				var rank := level(st, base)
				var forecast := st.camp_forecast(base)
				var record := [st.day, rank, count * Defs.CAMP_RESERVES.size(), peak - rank, live, forecast]
				var old: Array = st.camp_intel.get(base, [])
				if forecast != "" and (old.size() < 6 or old[5] != forecast):
					for id: int in st.heroes:
						sim._say(id, "%s · %s" % [Defs.CAMP_SIDES[base], forecast])
				elif old.is_empty():
					sim._say(h.id, "%s · Лагерь разведан. J — дневник" % Defs.CAMP_SIDES[base])
				if old != record:
					sim._emit(["camp_intel", base, record])
