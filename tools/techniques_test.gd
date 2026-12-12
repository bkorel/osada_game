extends RefCounted
## Серия и приёмы обоих героев. Запуск через tools/check.sh 300 hero_techniques.
## В опытах с геометрией двигаем только часы героя и снаряды, чтобы цель не ушла сама.

var _fails: Array[String] = []
var sim: Sim
var st: GameState
var h: GameState.Hero
const START := Vector3(0, 0, 40)
const AIM := START + Vector3.BACK * 12.0


func run() -> bool:
	_locked()
	_ranked()
	_setup()
	_circle()
	_combo()
	_shield()
	_obstacles()
	_water()
	_aura()
	_fan()
	_backstep()
	_rain()
	_forbidden()
	_life()
	_network()
	_normal()
	_crowd()
	if not _fails.is_empty():
		print("УПАЛИ: ", ", ".join(_fails))
	return _fails.is_empty()


func _setup(look: String = "hero_meshy", unlocked: bool = true) -> void:
	st = GameState.new(WorldMap.new(7))
	sim = Sim.new(st, 7)
	h = sim.add_hero(42, look)
	if unlocked:
		h.ability_levels = [1, 1, 1]
	h.pos = START
	h.pos.y = st.ground(START.x, START.z)
	h.mark = h.pos


func _foe(at: Vector3, kind: String = "orc") -> GameState.Enemy:
	var e := sim.spawn_enemy(kind, at)
	e.hp = 500.0
	e.max_hp = e.hp
	return e


func _ally(at: Vector3, kind: String = "swordsman") -> GameState.Soldier:
	var u := GameState.Soldier.new()
	u.id = st.soldiers.size() + 1
	u.kind = kind
	u.pos = at
	u.hp = 50.0
	u.cd = 5.0
	st.soldiers[u.id] = u
	return u


func _advance(steps: int) -> void:
	for i in steps:
		st.time += Defs.TICK
		sim._tick_heroes(Defs.TICK)
		sim._tick_shots(Defs.TICK)


func _events(kind: String) -> int:
	var count := 0
	for ev: Array in sim.events:
		if ev[0] == "fx" and ev[1] == kind:
			count += 1
	return count


func _check(name: String, ok: bool) -> void:
	print(name, " — ", "да" if ok else "НЕТ")
	if not ok:
		_fails.append(name)


func _locked() -> void:
	var ok := true
	for look in ["hero_meshy", "hero_red"]:
		_setup(look, false)
		ok = ok and h.ability_levels == [1, 0, 0] and HeroTechniques.ready(h, 1)
		for slot in [2, 3]:
			ok = ok and not HeroTechniques.ready(h, slot)
			var pos := h.pos
			sim.command(h.id, ["ability", slot, AIM])
			ok = ok and not HeroTechniques.ready(h, slot) and h.pos == pos and h.ability_cd[slot - 1] == 0.0
			_advance(12)
		ok = ok and _events("ability") == 0 and st.shots.is_empty() and h.aura_left == 0.0 and h.rain_left == 0.0
		sim.command(h.id, ["ability", 1, AIM])
		ok = ok and _events("ability") == 1
	_check("В начале у обоих героев закрыты второй и третий приёмы", ok)


func _ranked() -> void:
	var ok := true
	for rank in range(2, 4):
		_setup()
		var mul := float(Defs.ABILITY_POWER[rank])
		ok = ok and mul > float(Defs.ABILITY_POWER[rank - 1])
		h.ability_levels = [rank, rank, rank]
		var e := _foe(h.pos + Vector3.BACK)
		sim.command(h.id, ["ability", 1, AIM])
		_advance(12)
		ok = ok and is_equal_approx(500.0 - e.hp, Defs.SPIN_DAMAGE * mul)
		var hp := e.hp
		sim.command(h.id, ["ability", 2, AIM])
		ok = ok and is_equal_approx(hp - e.hp, Defs.SHIELD_DAMAGE * mul)
		_advance(12)
		var ally := _ally(h.pos)
		sim.command(h.id, ["ability", 3, AIM])
		sim._tick_heroes(1.0)
		ok = ok and is_equal_approx(5.0 - ally.cd, Defs.AURA_HASTE * mul)
		var r := sim.add_hero(7)
		r.ability_levels = [rank, rank, rank]
		r.pos = START
		for slot in [1, 2]:
			sim.command(r.id, ["ability", slot, AIM])
			var damage := Defs.FAN_DAMAGE if slot == 1 else Defs.BACKSTEP_DAMAGE
			ok = ok and not st.shots.is_empty()
			for shot: GameState.Shot in st.shots.values():
				ok = ok and is_equal_approx(shot.dmg, damage * mul)
			_advance(30)
		var target := _foe(AIM)
		sim.command(r.id, ["ability", 3, AIM])
		sim._tick_heroes(Defs.RAIN_TIME)
		ok = ok and is_equal_approx(500.0 - target.hp, Defs.RAIN_WAVES * Defs.RAIN_DAMAGE * mul)
	_check("Обе ступени усиливают все шесть приёмов", ok)


func _circle() -> void:
	var back := _foe(h.pos + Vector3.BACK)
	var side := _foe(h.pos + Vector3.RIGHT * 3.0)
	var far := _foe(h.pos + Vector3.LEFT * 6.0)
	var high := _foe(h.pos, "wyvern")
	high.lift = 8.0
	var u := _ally(back.pos)
	var other := sim.add_hero(7)
	other.pos = back.pos
	var old := back.pos
	for i in 12:
		sim.command(h.id, ["ability", 1, h.pos + Vector3.FORWARD])
	var ok := back.hp == 500.0
	_advance(12)
	sim.command(h.id, ["ability", 1, AIM])
	_advance(12)
	ok = ok and back.hp == 500.0 - Defs.SPIN_DAMAGE and side.hp == back.hp and back.pos.z > old.z
	ok = ok and high.hp == 500.0 and far.hp == 500.0 and other.hp == Defs.HERO_HP and u.hp == 50.0
	_check("Круговой удар за спиной, высота, отбрасывание и повтор", ok and _events("ability") == 1 and _events("hit") == 2)


func _combo() -> void:
	_setup()
	h.ability_levels = [3, 3, 3]
	var e := _foe(h.pos + Vector3.BACK * 1.5)
	var behind := _foe(h.pos + Vector3.FORWARD * 1.5)
	var ok := true
	for number in [1, 2, 3, 1]:
		var hp := e.hp
		for i in 4:
			sim.command(h.id, ["atk", Vector3.BACK])
		ok = ok and h.combo == number and e.hp == hp
		_advance(14)
		ok = ok and hp - e.hp == Defs.SWORD_DMG * float(Defs.COMBO_DAMAGE[number - 1])
	_advance(20)
	ok = ok and h.combo == 0 and h.combo_left == 0.0 and behind.hp == 500.0
	sim.command(h.id, ["atk", Vector3.BACK])
	_check("Серия 1–2–3–1, один урон за взмах, сброс паузой", ok and h.combo == 1 and _events("hit") == 4)


func _shield() -> void:
	_setup()
	var near := _foe(h.pos + Vector3.BACK)
	var last := _foe(h.pos + Vector3.BACK * 6.0)
	var side := _foe(h.pos + Vector3(2.5, 0, 3))
	var back := _foe(h.pos + Vector3.FORWARD)
	var start := h.pos
	sim.command(h.id, ["ability", 2, AIM])
	var end := h.pos
	sim.command(h.id, ["move", start, 0.0, false, AIM])
	var ok := is_equal_approx(end.z - start.z, Defs.SHIELD_RANGE) and end == h.pos and end == h.mark
	ok = ok and near.hp == 500.0 - Defs.SHIELD_DAMAGE and near.hp == last.hp and side.hp == back.hp and back.hp == 500.0
	ok = ok and sim.events.has(["warp", h.id, end]) and sim.events.has(["fx", "ability", start, h.id, [2, end]])
	_check("Щит по пройденному пути, перенос и запоздалый move", ok)


func _obstacles() -> void:
	_setup()
	h.pos = Vector3(13, 0, 23)
	var e := _foe(Vector3(13, 0, 26.1))
	var wall := st.struct_at(WorldMap.cell_of(13, 25))
	var hp := wall.hp
	sim.command(h.id, ["ability", 2, Vector3(13, 0, 30)])
	var stopped := h.pos
	sim.command(h.id, ["move", Vector3(13, 0, 23), 0.0, false, AIM])
	var ok := h.pos == stopped and h.pos.z > 23.0 and h.pos.z < 24.0 and st.hero_fits(h.pos.x, h.pos.z)
	_advance(12)
	sim.command(h.id, ["ability", 1, h.pos])
	_advance(12)
	sim.command(h.id, ["atk", Vector3.BACK])
	_advance(12)
	ok = ok and e.hp == 500.0 and hp == wall.hp
	var r := sim.add_hero(9, "hero_red")
	r.ability_levels = [1, 1, 0]
	r.pos = Vector3(13, 0, 23)
	sim.command(r.id, ["ability", 2, Vector3(13, 0, 18)])
	ok = ok and r.pos.z < 24.0 and st.hero_fits(r.pos.x, r.pos.z)
	_advance(15)
	sim.command(r.id, ["ability", 1, e.pos])
	_advance(30)
	ok = ok and e.hp == 500.0 and hp == wall.hp
	wall.hp = 0.0
	var path := HeroTechniques._path_end(st, Vector3(13, 0, 23), Vector3.BACK * 5.0)
	_check("Стена держит меч, щит, веер и отскок, руины пропускают", ok and path.z > 26.0)


func _water() -> void:
	_setup()
	# Одну клетку воды легко перепрыгнуть при проверке только точки приземления.
	h.pos = Vector3(1, 0, 39)
	st.map.cells[WorldMap.cell_of(1, 41)] = WorldMap.WATER
	sim.command(h.id, ["ability", 2, h.pos + Vector3.BACK * 6.0])
	var ok := h.pos.z > 39.0 and h.pos.z < 40.0 and st.hero_fits(h.pos.x, h.pos.z)
	var other := sim.add_hero(7)
	other.ability_levels = [1, 1, 0]
	other.pos = Vector3(1, 0, 43)
	sim.command(other.id, ["ability", 2, other.pos + Vector3.BACK])
	_check("Щит и отскок не перепрыгивают воду", ok and other.pos.z > 42.0 and st.hero_fits(other.pos.x, other.pos.z))


func _aura() -> void:
	_setup()
	var ally := _ally(h.pos)
	var far := _ally(h.pos + Vector3.BACK * 12.0, "archer")
	var worker := _ally(h.pos, "worker")
	var dead := _ally(h.pos, "commander")
	dead.alive = false
	sim.command(h.id, ["ability", 3, AIM])
	sim._tick_heroes(1.0)
	var ok := ally.cd == 5.0 - Defs.AURA_HASTE and far.cd == 5.0 and worker.cd == 5.0 and dead.cd == 5.0
	h.pos = far.pos
	sim._tick_heroes(Defs.AURA_TIME)
	sim._tick_heroes(1.0)
	ok = ok and far.cd == 5.0 - (Defs.AURA_TIME - 1.0) * Defs.AURA_HASTE and ally.cd == 5.0 - Defs.AURA_HASTE
	_check("Клич следует за рыцарем, действует только на бойцов и истекает", ok and h.aura_left == 0.0)


func _fan() -> void:
	_setup("hero_red")
	var near := _foe(h.pos + Vector3.BACK)
	var flank := _foe(h.pos + Vector3(4.4, 0, 10))
	var far := _foe(h.pos + Vector3(10, 0, 5))
	var u := _ally(near.pos)
	sim.command(h.id, ["ability", 1, AIM])
	var ok := st.shots.size() == Defs.FAN_COUNT
	for shot: GameState.Shot in st.shots.values():
		ok = ok and shot.owner == h.id and shot.kind == "arrow"
	_advance(30)
	ok = ok and near.hp == 500.0 - Defs.FAN_DAMAGE and flank.hp == near.hp and far.hp == 500.0 and u.hp == 50.0
	_check("Веер попадает по лучам и не умножает урон в упор", ok and st.shots.is_empty())


func _backstep() -> void:
	_setup("hero_red")
	var e := _foe(AIM)
	e.hp = 1.0
	sim.command(h.id, ["ability", 2, AIM])
	var ok := is_equal_approx(START.z - h.pos.z, Defs.BACKSTEP_RANGE) and st.shots.size() == 1
	_advance(30)
	_check("Отскок назад, стрела вперёд и зачёт следопытке", ok and not e.alive and _events("hero_kill") == 1)


func _rain() -> void:
	_setup("hero_red")
	var center := h.pos + Vector3.BACK * Defs.RAIN_RANGE
	var e := _foe(center)
	var leaving := _foe(center)
	var u := _ally(center)
	sim.command(h.id, ["ability", 3, h.pos + Vector3(0, 900, 200)])
	var ok := e.hp == 500.0 and sim._xz(h.rain_pos, center) < 0.01
	_advance(15)
	leaving.pos = h.pos
	sim._tick_heroes(Defs.RAIN_TIME)
	sim._tick_heroes(Defs.RAIN_TIME)
	ok = ok and e.hp == 500.0 - Defs.RAIN_WAVES * Defs.RAIN_DAMAGE and leaving.hp == 500.0 - Defs.RAIN_DAMAGE
	_check("Дождь по точке, выход из круга, предел дальности и число залпов", ok and u.hp == 50.0 and _events("rain") == Defs.RAIN_WAVES and h.rain_left == 0.0)


func _forbidden() -> void:
	_setup()
	for cmd: Array in [["ability"], ["ability", 2], ["ability", 0, AIM], ["ability", 4, AIM],
			["ability", "1", AIM], ["ability", 1, 0], ["ability", 2, Vector3.INF], ["ability", 1, Vector3(NAN, 0, 0)]]:
		sim.command(h.id, cmd)
	h.mount = 0
	sim.command(h.id, ["ability", 1, AIM])
	h.mount = -1
	sim.command(h.id, ["dodge"])
	sim.command(h.id, ["ability", 2, AIM])
	_advance(10)
	st.over = "defeat"
	sim.command(h.id, ["ability", 1, AIM])
	st.over = ""
	sim.command(h.id, ["ability", 3, AIM])
	sim.command(h.id, ["ability", 1, AIM])
	var ok := _events("ability") == 1 and h.ability_cd[0] == 0 and h.ability_cd[1] == 0
	sim._tick_heroes(HeroTechniques.cooldown(h.look, 3))
	sim.command(h.id, ["ability", 3, AIM])
	_check("Плохая команда, башня, уклонение, конец игры, спам и восстановление", ok and _events("ability") == 2)


func _life() -> void:
	_setup()
	var e := _foe(h.pos + Vector3.BACK)
	sim.command(h.id, ["ability", 3, AIM])
	_advance(12)
	sim.command(h.id, ["ability", 1, AIM])
	sim._damage_hero(h, h.hp)
	sim.command(h.id, ["ability", 2, AIM])
	var ok := h.aura_left == 0.0 and h.spin_left == 0.0 and h.ability_cd[1] == 0
	sim._tick_heroes(h.respawn + Defs.TICK)
	ok = ok and h.alive and h.ability_levels == [1, 1, 1] and h.ability_cd[2] > 0.0 and e.hp == 500.0 and h.ability_slot == 0
	sim.command(h.id, ["atk", Vector3.BACK])
	sim._damage_hero(h, h.hp)
	ok = ok and h.combo == 0 and h.swing < 0.0
	var r := sim.add_hero(7)
	r.ability_levels = [1, 1, 1]
	r.pos = START
	sim.command(r.id, ["ability", 3, e.pos])
	sim._damage_hero(r, r.hp)
	_advance(80)
	ok = ok and _events("rain") == 0 and r.rain_left == 0.0 and r.ability_cd[2] > 0.0
	_check("Гибель гасит эффекты и замах, при подъёме остаётся откат", ok)
	var remaining := r.ability_cd[2]
	sim.remove_hero(r.id)
	var back := sim.add_hero(r.id)
	_check("В той же партии сохраняются приёмы и откат, дождь не возобновляется",
			back.look == r.look and back.ability_levels == [1, 1, 1] and back.ability_cd[2] == remaining
			and back.rain_left == 0.0 and back.ability_slot == 0)
	_setup(r.look, false)
	_check("В новой партии тот же облик начинает с первого приёма без отката",
			h.look == r.look and h.ability_levels == [1, 0, 0] and h.ability_cd == PackedFloat64Array([0.0, 0.0, 0.0])
			and h.xp == 0 and h.gear == "" and h.mastery_points == 0 and h.mastery == [0, 0, 0])


func _network() -> void:
	_setup()
	var r := sim.add_hero(5)
	h.ability_levels = [2, 0, 1]
	r.ability_levels = [3, 2, 1]
	r.pos = h.pos
	sim.command(h.id, ["ability", 3, AIM])
	sim.command(r.id, ["ability", 3, AIM])
	_advance(3)
	var client := GameState.new(WorldMap.new(7))
	client.unpack_full(bytes_to_var(var_to_bytes(st.pack_full())))
	var mine: GameState.Hero = client.heroes[h.id]
	var remote: GameState.Hero = client.heroes[r.id]
	var ok := is_equal_approx(mine.aura_left, h.aura_left) and is_equal_approx(remote.rain_left, r.rain_left)
	ok = ok and remote.rain_pos == r.rain_pos and mine.ability_slot == 3 and mine.ability_cd == h.ability_cd
	ok = ok and mine.ability_levels == h.ability_levels and remote.ability_levels == r.ability_levels
	h.ability_levels[1] = 1
	r.ability_levels[1] = 3
	ok = ok and mine.ability_levels[1] == 0 and remote.ability_levels[1] == 2
	var cached := mine.ability_cd[2]
	_advance(12)
	sim.command(h.id, ["atk", Vector3.BACK])
	ok = ok and cached == mine.ability_cd[2] and mine.ability_cd[2] != h.ability_cd[2]
	for part: Array in st.pack_dynamic():
		client.unpack_dynamic(bytes_to_var(var_to_bytes(part)), h.id)
	ok = ok and mine.combo == 1 and is_equal_approx(mine.combo_left, h.combo_left) and mine.ability_cd == h.ability_cd
	ok = ok and is_equal_approx(remote.rain_left, r.rain_left) and remote.ability_slot == 0
	ok = ok and mine.ability_levels == h.ability_levels and remote.ability_levels == r.ability_levels
	_check("Полный и динамический снимки обоих героев через сериализацию", ok)


func _normal() -> void:
	_setup()
	sim.command(h.id, ["atk", Vector3.BACK])
	_advance(14)
	var ok := false
	for n: GameState.ResNode in st.nodes:
		if n.kind != "tree" or n.left <= 0:
			continue
		h.pos = n.pos + Vector3.RIGHT * 1.5
		if st.node_in_reach(h, Vector3.LEFT) != n:
			continue
		var left := n.left
		sim.command(h.id, ["atk", Vector3.LEFT])
		sim.command(h.id, ["ability", 1, AIM])
		_advance(14)
		ok = h.act == "work" and h.combo == 0 and n.left == left - 1 and h.ability_cd[0] == 0.0
		break
	h.pos = START
	sim.command(h.id, ["shoot", Vector3.BACK])
	sim.command(h.id, ["dodge"])
	_check("Добыча не заряжает серию, обычный выстрел и рывок доступны", ok and st.shots.size() == 1 and h.dodge_left > 0.0)


func _crowd() -> void:
	_setup()
	for i in 12:
		var e := _foe(h.pos + Vector3.BACK.rotated(Vector3.UP, TAU * i / 12.0) * 2.5)
		e.hp = 1.0
	sim.command(h.id, ["ability", 1, AIM])
	for i in 12:
		sim.tick(Defs.TICK)
	_check("В общем тике 12 врагов и 12 добиваний рыцаря", sim.fell_sword == 12 and _events("hero_kill") == 12)
