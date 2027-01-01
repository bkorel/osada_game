class_name HeroMagic
extends RefCounted
## Хост принимает только выбор героя. Цену, область и высоту цели определяют правила.


static func buy(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 3 or not cmd[1] is String or not cmd[2] is int or cmd[2] != sim.st.day:
		return
	var key: String = cmd[1]
	var offer := sim.st.magic_offer(h, key)
	if offer.is_empty() or not offer.ok or not sim._pay(h.id, offer.cost):
		return
	if Defs.SPELL_RADIUS.has(key):
		h.spell = key
	else:
		h.enchant = key
	sim._emit(sim.st.magic_event(h))


static func cast(sim: Sim, h: GameState.Hero, cmd: Array) -> void:
	if cmd.size() != 3 or not cmd[1] is Vector3 or not cmd[2] is int or cmd[2] != sim.st.day:
		return
	var pos: Vector3 = cmd[1]
	if not sim.st.can_cast_spell(h) or not sim.st.spell_target_visible(pos):
		return
	pos.y = sim.st.ground(pos.x, pos.z)
	h.spell_spent = true
	sim._emit(sim.st.magic_event(h))
	var radius: float = Defs.SPELL_RADIUS[h.spell]
	if h.spell == "meteor":
		_burst(sim, h.id, pos, radius, Defs.METEOR_DAMAGE, h.spell)
	else:
		_heal(sim, pos, radius)
	sim._fx("magic", pos, h.spell, radius)


## Погибший или вышедший герой теряет только ещё не выпущенные стрелы.
static func cancel_volley(sim: Sim, owner: int) -> void:
	var ids := PackedInt32Array()
	for u: GameState.Soldier in sim.st.soldiers.values():
		if u.volley_owner == owner:
			ids.append(u.id)
	if not ids.is_empty():
		sim._emit(sim.st.volley_event(ids))


## До выпуска можно потерять цель без расхода. После выпуска промах заряд не вернёт.
static func release(sim: Sim, u: GameState.Soldier, shot: GameState.Shot = null) -> void:
	if u.volley == "":
		return
	if shot != null and u.volley_left > 0.0 and u.alive and not u.hidden and u.crew < 0:
		shot.owner = u.volley_owner
		shot.enchant = u.volley
		if sim.st.is_night():
			sim._tally.volley_fire(shot.enchant)
	sim._emit(sim.st.volley_event(PackedInt32Array([u.id])))


## Попадание уже проверено. Даже добивание даёт всплеск у цели.
static func hit(sim: Sim, owner: int, key: String, e: GameState.Enemy, volley := false) -> void:
	var power := Defs.VOLLEY_POWER if volley else 1.0
	match key:
		"fire":
			_burst(sim, owner, e.pos, Defs.ENCHANT_FIRE_RADIUS, Defs.ENCHANT_FIRE_DAMAGE * power, key)
			sim._fx("magic", e.pos, key, Defs.ENCHANT_FIRE_RADIUS)
		"ice":
			var duration := Defs.ENCHANT_ICE_TIME * power
			if e.alive and e.slow < duration:
				e.slow = duration
				# За настоящее замедление — помощь герою. Урон самой стрелы остаётся бойцу.
				if volley and sim.st.heroes.has(owner):
					var hero: GameState.Hero = sim.st.heroes[owner]
					e.hero_helpers[hero.look] = true
					if sim.st.is_night():
						sim._tally.ice_assist(e, hero.look)
			sim._fx("magic", e.pos, key, float(Defs.ENEMIES[e.kind]["r"]))


static func _burst(sim: Sim, owner: int, pos: Vector3, radius: float, damage: float, key: String) -> void:
	Sim.BroodWeb.burst(sim, pos, radius, owner)
	for e: GameState.Enemy in sim.st.enemies.values():
		if e.alive and sim._xz(e.pos, pos) <= radius:
			sim._damage_enemy(e, damage, key, owner, "magic")


static func _heal(sim: Sim, pos: Vector3, radius: float) -> void:
	for h: GameState.Hero in sim.st.heroes.values():
		if not h.alive or h.hp >= h.max_hp or sim._xz(h.pos, pos) > radius:
			continue
		var before := h.hp
		h.hp = minf(h.hp + Defs.SPELL_HEAL, h.max_hp)
		sim._float_heal(sim._num_key("h", h.id), h.hp - before, h.pos + Vector3.UP * 1.2)
	for u: GameState.Soldier in sim.st.soldiers.values():
		if not u.alive or u.hidden or u.kind == "worker" or u.hp >= u.max_hp or sim._xz(u.pos, pos) > radius:
			continue
		var before := u.hp
		u.hp = minf(u.hp + Defs.SPELL_HEAL, u.max_hp)
		sim._float_heal(sim._num_key("u", u.id), u.hp - before, u.pos + Vector3.UP * 1.1)
