class_name HeroTechniques
extends RefCounted
## Хост ведёт бой. Вид читает остатки в секундах из Hero и событие
## ["fx", "ability", откуда, id героя, [клавиша, куда]]. Перенос отдельно через warp.

const TITLES := {
	"hero_meshy": ["Круговой удар", "Рывок со щитом", "Боевой клич"],
	"hero_red": ["Веер стрел", "Отскок с выстрелом", "Дождь стрел"],
}


static func title(look: String, slot: int) -> String:
	if slot < 1 or slot > 3 or not TITLES.has(look):
		return ""
	return TITLES[look][slot - 1]


static func cooldown(look: String, slot: int) -> float:
	if slot < 1 or slot > 3 or not TITLES.has(look):
		return 0.0
	return Defs.RANGER_CD[slot - 1] if look == "hero_red" else Defs.KNIGHT_CD[slot - 1]


## При покупке мастерства уже начавшееся восстановление идёт по старому сроку.
static func cooldown_for(h: GameState.Hero, slot: int) -> float:
	var base := cooldown(h.look, slot)
	if slot == 1:
		base -= h.relic_bonus("flurry")
	elif slot == 2:
		base -= h.relic_bonus("spring")
	return base / (1.0 + h.mastery_bonus("recovery") / 100.0)


static func power(h: GameState.Hero, slot: int) -> float:
	if slot < 1 or slot > 3 or slot > h.ability_levels.size():
		return 0.0
	var level := h.ability_levels[slot - 1]
	if level < 1 or level >= Defs.ABILITY_POWER.size():
		return 0.0
	return Defs.ABILITY_POWER[level]


static func ready(h: GameState.Hero, slot: int) -> bool:
	return h.alive and h.mount < 0 and h.swing < 0.0 and h.dodge_left <= 0.0 \
		and h.ability_lock <= 0.0 and power(h, slot) > 0.0 and cooldown(h.look, slot) > 0.0 and h.ability_cd[slot - 1] <= 0.0


static func pack(h: GameState.Hero) -> Array:
	return [h.combo, h.combo_left, h.ability_cd.duplicate(), h.ability_lock, h.ability_slot,
		h.aura_left, h.rain_pos, h.rain_left, h.swing, h.spin_left, h.ability_levels.duplicate(),
		h.xp, h.ability_points, h.gear, h.mastery_points, h.mastery.duplicate(), h.relics.duplicate()]


static func unpack(h: GameState.Hero, row: Array) -> void:
	h.combo = row[0]
	h.combo_left = row[1]
	h.ability_cd = row[2].duplicate()
	h.ability_lock = row[3]
	h.ability_slot = row[4]
	h.aura_left = row[5]
	h.rain_pos = row[6]
	h.rain_left = row[7]
	h.swing = row[8]
	h.spin_left = row[9]
	if row.size() > 10:
		h.ability_levels.assign(row[10])
	if row.size() > 13:
		h.xp = row[11]
		h.ability_points = row[12]
		h.gear = row[13]
	if row.size() > 15:
		h.mastery_points = row[14]
		h.mastery.assign(row[15])
	else:
		h.mastery_points = 0
		h.mastery.fill(0)
	if row.size() > 16:
		h.read_relics(row[16])


static func begin_swing(h: GameState.Hero) -> void:
	if h.act == "work":
		_break_combo(h)
		return
	h.combo = h.combo % Defs.COMBO_DAMAGE.size() + 1
	h.combo_left = Defs.COMBO_WINDOW
	if h.relics.has("bell"):
		h.combo_left += Defs.RELIC_COMBO_WINDOW


static func _break_combo(h: GameState.Hero) -> void:
	h.combo = 0
	h.combo_left = 0.0


## Смерть или переход к орудию гасит отложенные удары, но не возвращает потраченные приёмы.
static func cancel(h: GameState.Hero) -> void:
	_break_combo(h)
	h.swing = -1.0
	h.spin_left = 0.0
	h.warp_left = 0.0
	h.ability_slot = 0
	h.ability_lock = 0.0
	h.aura_left = 0.0
	h.rain_left = 0.0
	h.rain_pos = Vector3.ZERO
	h.rain_waves = 0


static func tick(sim: Sim, h: GameState.Hero, dt: float) -> void:
	for i in h.ability_cd.size():
		h.ability_cd[i] = maxf(h.ability_cd[i] - dt, 0.0)
	if not h.alive or h.mount >= 0:
		cancel(h)
		return
	h.warp_left = maxf(h.warp_left - dt, 0.0)
	h.ability_lock = maxf(h.ability_lock - dt, 0.0)
	if h.ability_lock <= 0.0:
		h.ability_slot = 0
	h.combo_left = maxf(h.combo_left - dt, 0.0)
	if h.combo_left <= 0.0:
		h.combo = 0
	if h.spin_left > 0.0:
		h.spin_left = maxf(h.spin_left - dt, 0.0)
		if h.spin_left <= 0.0:
			_spin(sim, h)
	if h.aura_left > 0.0:
		_hasten(sim.st, h, minf(dt, h.aura_left))
		h.aura_left = maxf(h.aura_left - dt, 0.0)
	if h.rain_left > 0.0:
		h.rain_left = maxf(h.rain_left - dt, 0.0)
		# При длинном шаге каждый уже наступивший залп проходит ровно один раз.
		while h.rain_waves < Defs.RAIN_WAVES and h.rain_left <= Defs.RAIN_TIME - (h.rain_waves + 1) * Defs.RAIN_INTERVAL:
			h.rain_waves += 1
			_rain(sim, h)


static func cast(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 3 or not cmd[1] is int or not cmd[2] is Vector3:
		return
	var slot: int = cmd[1]
	var point: Vector3 = cmd[2]
	if not ready(h, slot) or not point.is_finite():
		return
	var origin := h.pos
	var offset := Vector3(point.x - origin.x, 0, point.z - origin.z)
	if not is_finite(offset.length_squared()):
		return
	var dir := offset.normalized() if offset.length() > 0.001 else Vector3(-sin(h.yaw), 0, -cos(h.yaw))
	var ranger := h.look == "hero_red"
	var target := origin
	if slot == 2:
		var step := -dir * Defs.BACKSTEP_RANGE if ranger else dir * minf(offset.length(), Defs.SHIELD_RANGE)
		target = _path_end(sim.st, origin, step)
		if target == origin and not ranger:
			return
	elif ranger:
		var reach := Defs.RAIN_RANGE if slot == 3 else Defs.BOLT_RANGE
		target = origin + (offset.limit_length(reach) if slot == 3 else dir * reach)
		target.x = clampf(target.x, -Defs.HALF, Defs.HALF)
		target.z = clampf(target.z, -Defs.HALF, Defs.HALF)
		target.y = sim.st.ground(target.x, target.z)
	_break_combo(h)
	h.ability_cd[slot - 1] = cooldown_for(h, slot)
	h.ability_lock = Defs.ABILITY_LOCK
	h.ability_slot = slot
	h.attack_cd = maxf(h.attack_cd, h.ability_lock)
	h.shoot_cd = maxf(h.shoot_cd, h.ability_lock)
	h.yaw = atan2(-dir.x, -dir.z)
	h.act = "shoot" if ranger else "attack"
	h.act_seq += 1
	sim._fx("ability", origin, h.id, [slot, target])
	# Только при применении. Тики ауры и следующие волны дождя заряд не возвращают.
	if slot == 3 and h.enchant != "":
		var group := sim.st.volley_targets(h)
		sim._emit(sim.st.volley_event(group.ids, h, group.near))
		if sim.st.is_night():
			sim._tally.volley_issue(h.enchant, group.ids.size())
	if slot == 2 and target != origin:
		h.pos = target
		h.mark = target
		h.warp_from = origin
		h.warp_left = Defs.ABILITY_LOCK
		sim.events.append(["warp", h.id, target])
	if ranger:
		match slot:
			1:
				_fan(sim, h, dir)
			2:
				_arrow(sim, h, dir, Defs.BACKSTEP_DAMAGE * power(h, 2), {}, "spring" if target != origin else "")
			3:
				h.rain_pos = target
				h.rain_left = Defs.RAIN_TIME
				h.rain_waves = 0
		sim._fx("shoot", h.pos)
	else:
		match slot:
			1:
				h.spin_left = Defs.SWING_DELAY
				sim._fx("combat_sound", h.pos, "sword_swing")
			2:
				_charge(sim, h, origin, dir)
			3:
				h.aura_left = Defs.AURA_TIME


## Пока клиент ещё не получил warp, старый move с места старта не отменяет перенос.
static func stale_move(h: GameState.Hero, pos: Vector3) -> bool:
	if h.warp_left <= 0.0:
		return false
	if h.pos.distance_to(pos) > Defs.DODGE_SPEED * Defs.TICK_DEBT or h.warp_from.distance_to(pos) < h.pos.distance_to(pos):
		return true
	# move приходит по упорядоченному каналу: после первого нового старых уже не будет.
	h.warp_left = 0.0
	return false


## Дробим прямую мельче следа героя. Скользить вдоль стены и выйти за угол нельзя.
static func _path_end(st: GameState, start: Vector3, delta: Vector3) -> Vector3:
	if delta.is_zero_approx():
		return start
	var count := ceili(delta.length() / (Defs.HERO_RADIUS * 0.5))
	var step := delta / count
	var pos := start
	for i in count:
		if not st.on_wall_walk(pos) and not st.hero_fits(pos.x, pos.z):
			break
		var next := st.hero_try_step(pos, step)
		if not next.is_equal_approx(pos + step) or maxf(absf(next.x), absf(next.z)) > Defs.HALF - Defs.HERO_RADIUS:
			break
		next.y = st.hero_surface_y(next.x, next.z, pos)
		pos = next
	return pos


## Направление и дальность обычного взмаха проверены в Sim вместе с добычей.
static func sword_hit(sim: Sim, h: GameState.Hero, e: GameState.Enemy, damage: float, first_hit: bool = true) -> bool:
	if not _reachable(sim, h.pos, e):
		return false
	# Один маркер перед первым настоящим попаданием. Обычные hit остаются у всех целей.
	var mul := float(Defs.COMBO_DAMAGE[h.combo - 1]) if h.combo > 0 else 1.0
	var amount := damage * mul
	if h.combo == Defs.COMBO_DAMAGE.size():
		amount += h.relic_bonus("anvil")
		if first_hit:
			sim._fx("combo_hit", e.pos, h.id, e.id)
			var before := h.ability_cd[0]
			h.ability_cd[0] = maxf(before - h.relic_bonus("echo"), 0.0)
			if before > h.ability_cd[0]:
				HeroRelics.advance(sim, h, "echo")
	sim._damage_enemy(e, amount, "sword", h.id)
	if h.enchant != "":
		HeroMagic.hit(sim, h.id, h.enchant, e)
	if h.combo == Defs.COMBO_DAMAGE.size():
		_push(sim, e, h.swing_dir, Defs.COMBO_PUSH)
	return true


static func _reachable(sim: Sim, pos: Vector3, e: GameState.Enemy) -> bool:
	if e.lift > Defs.SWORD_LIFT and Defs.ENEMIES[e.kind]["role"] == "drake":
		return sim.st.sword_along_wall(pos, e)
	var feet := e.pos + Vector3.UP * e.lift
	if absf(feet.y - pos.y) > Defs.SWORD_LIFT:
		return false
	# Взмах может начинаться на занятой клетке у края стены. Как и у
	# выстрела с башни, собственная опора не преграждает путь наружу.
	var start := sim.st.struct_at(WorldMap.cell_of(pos.x, pos.z))
	return sim._shot_line(pos + Vector3.UP, feet + Vector3.UP, start.id if start != null else -1) > 1.0


static func _spin(sim: Sim, h: GameState.Hero) -> void:
	var damage := Defs.SPIN_DAMAGE * power(h, 1) * sim._forge()
	var radius := h.spin_radius()
	var push := Defs.SPIN_PUSH + h.relic_bonus("repel")
	var pushed := 0
	var hit := false
	for e: GameState.Enemy in sim.st.enemies.values():
		if not e.alive or sim._xz(e.pos, h.pos) > radius + float(Defs.ENEMIES[e.kind]["r"]):
			continue
		if _reachable(sim, h.pos, e):
			hit = true
			sim._damage_enemy(e, damage, "sword", h.id)
			var start := e.pos
			_push(sim, e, sim._flat(e.pos - h.pos), push)
			if e.pos != start:
				pushed += 1
	HeroRelics.advance(sim, h, "repel", pushed)
	if hit and h.relics.has("heart") and h.hp < h.max_hp:
		var before := h.hp
		h.hp = minf(h.hp + h.relic_bonus("heart"), h.max_hp)
		sim._float_heal(sim._num_key("h", h.id), h.hp - before, h.pos + Vector3.UP * 1.2)
		HeroRelics.advance(sim, h, "heart")


## Проверяем капсулу фактически пройденного отрезка, а не круг вокруг конца рывка.
static func _charge(sim: Sim, h: GameState.Hero, start: Vector3, dir: Vector3) -> void:
	var damage := Defs.SHIELD_DAMAGE * power(h, 2) * sim._forge()
	for e: GameState.Enemy in sim.st.enemies.values():
		if not e.alive or (e.pos - start).dot(dir) < 0.0:
			continue
		if sim._seg_flat(start, h.pos, e.pos) > Defs.SHIELD_RADIUS + float(Defs.ENEMIES[e.kind]["r"]):
			continue
		var nearest := start.lerp(h.pos, sim._seg_t(start, h.pos, e.pos))
		if _reachable(sim, nearest, e):
			sim._damage_enemy(e, damage, "sword", h.id)
			_push(sim, e, dir, Defs.SHIELD_PUSH)


static func _push(sim: Sim, e: GameState.Enemy, dir: Vector3, distance: float) -> void:
	if not e.alive or e.lift > 0.0 or sim._flies(e):
		return
	var count := ceili(distance / (Defs.HERO_RADIUS * 0.5))
	for i in count:
		var next := e.pos + dir * (distance / count)
		if maxf(absf(next.x), absf(next.z)) >= Defs.HALF:
			break
		if not sim._enemy_can_enter(WorldMap.cell_of(next.x, next.z), false):
			break
		next.y = sim.st.ground(next.x, next.z)
		e.pos = next


static func aura_ally(u: GameState.Soldier, pos: Vector3) -> bool:
	return u.alive and not u.hidden and u.crew < 0 and (u.kind in Defs.SWORD_ROLES or u.kind in ["archer", "longbow", "musketeer"]) \
		and u.pos.distance_to(pos) <= Defs.AURA_RADIUS


## Сокращаем только остаток между атаками. Замах бойца и момент попадания остаются прежними.
static func _hasten(st: GameState, h: GameState.Hero, dt: float) -> void:
	var bonus := dt * Defs.AURA_HASTE * power(h, 3)
	for u: GameState.Soldier in st.soldiers.values():
		if u.cd > 0.0 and aura_ally(u, h.pos):
			u.cd = maxf(u.cd - bonus, 0.0)


static func _fan(sim: Sim, h: GameState.Hero, dir: Vector3) -> void:
	# Общий список попаданий, чтобы вплотную один противник не получил все стрелы.
	var damage := h.fan_damage() * power(h, 1)
	var hit := {}
	# Крайние стрелы добавляем с тем же шагом. Старые летят по прежним направлениям.
	var count := h.fan_count()
	var trial := "flurry" if h.relics.has("flurry") else "barb"
	var spread := deg_to_rad(h.fan_angle())
	for i in count:
		var angle := spread * (float(i) / (count - 1) - 0.5)
		_arrow(sim, h, dir.rotated(Vector3.UP, angle), damage, hit, trial)


static func _arrow(sim: Sim, h: GameState.Hero, dir: Vector3, damage: float, hit: Dictionary, trial: String = "") -> void:
	# Начинаем над героем: стену вплотную перед ним тоже проверит штатный ход снаряда.
	var origin := h.pos + Vector3.UP * 1.3
	var shot := sim._shot("arrow", origin)
	shot.owner = h.id
	shot.dir = sim._hero_arrow(h, shot, dir)
	shot.speed = Defs.BOLT_SPEED
	shot.dur = Defs.BOLT_RANGE / (shot.speed * maxf(Vector2(shot.dir.x, shot.dir.z).length(), 0.05))
	shot.dmg = damage * sim._forge()
	shot.hit = hit
	if h.relics.has(trial):
		shot.trial = trial


## Навесной залп проверяет, кто остался в круге в момент падения. Стены и своих не задевает.
static func _rain(sim: Sim, h: GameState.Hero) -> void:
	var damage := Defs.RAIN_DAMAGE * power(h, 3) * sim._forge()
	var radius := h.rain_radius()
	var hits := 0
	sim._fx("rain", h.rain_pos, h.id, h.rain_waves)
	for e: GameState.Enemy in sim.st.enemies.values():
		if e.alive and sim._xz(e.pos, h.rain_pos) <= radius + float(Defs.ENEMIES[e.kind]["r"]):
			sim._damage_enemy(e, damage, "arrow", h.id)
			hits += 1
	if hits >= Defs.RELIC_GROUP_HITS:
		HeroRelics.advance(sim, h, "shower")
