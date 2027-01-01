class_name SfxVoices
extends RefCounted
## Голоса фигур. Имя клипа считается без узлов: его проверяет voice_name.
## Крик идёт обычным пулом Sfx.play, канал выкрика не занимает.

## Крик гоблина слишком громкий рядом с остальным. У рыцаря на замахе усилия нет.
const QUIET := 0.5
## Шаги всех фигур тише крика.
const STEP_GAIN := 0.3
## Свой герой всегда под камерой: его топот тише чужих шагов.
const OWN_STEP_GAIN := 0.15
## Смерть орды ещё тише: пачка гоблинов перекрывала удар.
const HORDE_DIE := 0.28
const HURT_CHANCE := 0.4
const HURT_GAP_MS := 1500
const HIT_CHANCE := 0.35
const HEAR_M := 10.0
const STEP_AT_ONCE := 2
const HERO_STEP_GAP := 0.5
## Выше этого ноги уже не на земле: тот же порог, что у укуса вампира в правилах.
const AIR_M := 0.35

const HERO_PREFIX := {"hero_meshy": "hero_m", "hero_red": "hero_f"}
const SOLDIER_PREFIX := {
	"swordsman": "sword",
	"guardian": "sword",
	"greatsword": "sword",
	"longbow": "arch",
	"commander": "cmd",
	"archer": "arch",
	"musketeer": "musk",
	"mage": "mage",
	"doctor": "doc",
	"worker": "work",
	"griffin": "griff",
}
const ENEMY_PREFIX := {
	"goblin": "gob",
	"orc": "orc",
	"banner_orc": "orc",
	"troll": "troll",
	"ogre": "ogre",
	"cyclops": "cyc",
	"shaman": "sham",
	"wolf": "wolf",
	"spider": "spider",
	"wyvern": "wyv",
	"bat": "bat",
	"dragon": "drag",
	"knight": "eknight",
	"shieldbearer": "eknight",
	"crossbowman": "xbow",
	"fire_archer": "firearch",
	"torchbearer": "torch",
	"sapper": "sap",
	"skeleton": "skel",
	"skel_archer": "skarch",
	"zombie": "zom",
	"ghoul": "ghoul",
	"vampire": "vamp",
	"archlich": "lich",
	"cursed_swordsman": "skel",
	"cursed_archer": "skarch",
	"lich": "lich",
	"necromancer": "necro",
	"dark_mage": "dark",
	"ice_dragon": "ice",
}
## Свой удар и тому подобный выдох. Работяга кряхтит на кирке, волк — в прыжке.
const HIT := {
	"hero_red": "hero_f_hit",
	"goblin": "gob_hit",
	"orc": "orc_hit",
	"banner_orc": "orc_hit",
	"skeleton": "skel_hit",
	"worker": "work_effort",
	"wolf": "wolf_attack",
}
const CRY := {
	"griffin": "griff_cry",
	"wyvern": "wyv_cry",
	"bat": "bat_screech",
	"dragon": "drag_roar",
	"ice_dragon": "ice_roar",
}
const CAST := {
	"shaman": "sham_cast",
	"necromancer": "necro_cast",
	"archlich": "lich_cast",
	"lich": "lich_cast",
	"dark_mage": "dark_cast",
}
const RISE := {
	"skeleton": "skel_rise",
	"skel_archer": "skarch_rise",
	"zombie": "zom_rise",
	"cursed_swordsman": "skel_rise",
	"cursed_archer": "skarch_rise",
	"lich": "lich_rise",
}
## Шаг только у тех, кого каталог назвал. Вражеский рыцарь — латы, не голос героя.
const STEP := {
	"hero_meshy": "step_armor",
	"hero_red": "step_leather",
	"commander": "step_armor",
	"guardian": "step_armor",
	"greatsword": "step_armor",
	"longbow": "step_cloth",
	"knight": "step_armor",
	"shieldbearer": "step_armor",
	"archer": "step_cloth",
	"mage": "step_cloth",
	"worker": "step_cloth",
	"goblin": "step_gob",
	"skeleton": "step_skel",
	"skel_archer": "step_skel",
	"zombie": "step_zom",
	"wolf": "step_wolf",
}
const WING := {
	"bat": "wing_bat",
	"vampire": "wing_bat",
	"griffin": "wing_griff",
	"wyvern": "wing_griff",
	"dragon": "wing_drag",
	"ice_dragon": "wing_drag",
}
## Префиксы, у которых файл ранения или смерти принят. Остальным имя не выдумываем.
const HURT := {
	"hero_m": true, "hero_f": true, "sword": true, "cmd": true, "arch": true,
	"musk": true, "mage": true, "doc": true, "work": true, "griff": true,
	"gob": true, "orc": true, "troll": true, "ogre": true, "cyc": true,
	"sham": true, "wolf": true, "spider": true, "wyv": true, "drag": true,
	"eknight": true, "xbow": true, "torch": true, "zom": true, "ghoul": true,
	"vamp": true, "necro": true,
}
const DIE := {
	"hero_m": true, "hero_f": true, "sword": true, "cmd": true, "arch": true,
	"musk": true, "mage": true, "doc": true, "work": true, "griff": true,
	"gob": true, "orc": true, "troll": true, "ogre": true, "cyc": true,
	"sham": true, "wolf": true, "spider": true, "wyv": true, "bat": true,
	"drag": true, "ice": true, "eknight": true, "xbow": true, "torch": true,
	"firearch": true, "sap": true, "skel": true, "skarch": true, "zom": true,
	"ghoul": true, "vamp": true, "lich": true, "necro": true, "dark": true,
}

static var _bound := 0
static var _seen_seq := {}
static var _hurt_at := {}
static var _form := {}
static var _air := {}
static var _step_acc := {}
static var _wing_until := 0


## who — look героя или ключ солдата/врага. what — hurt, die, hit, cry, step, wing, cast, cast_fire, cast_frost, wolf, bat, rise.
static func voice_name(who: String, what: String) -> String:
	if what == "step":
		return String(STEP.get(who, ""))
	if what == "wing":
		return String(WING.get(who, ""))
	if what == "hit":
		return String(HIT.get(who, ""))
	if what == "cry":
		return String(CRY.get(who, ""))
	if what == "cast":
		return String(CAST.get(who, ""))
	if what == "cast_fire":
		return "mage_cast_fire" if who == "mage" else ""
	if what == "cast_frost":
		return "mage_cast_frost" if who == "mage" else ""
	if what == "wolf":
		return "ghoul_wolf" if who == "ghoul" else ""
	if what == "bat":
		return "vamp_bat" if who == "vampire" else ""
	if what == "rise":
		return String(RISE.get(who, ""))
	var prefix := _prefix(who)
	if prefix == "":
		return ""
	if what == "hurt" and HURT.has(prefix):
		return prefix + "_hurt"
	if what == "die" and DIE.has(prefix):
		return prefix + "_die"
	return ""


## Смерть орды, не удар и не ранение. Гоблин сюда же: префикс gob_ иначе оставил бы 0.5.
const HORDE_DIE_CLIP := {
	"gob_die": true, "orc_die": true, "troll_die": true,
	"ogre_die": true, "cyc_die": true, "sham_die": true,
}


## 1 — обычная громкость. own_step — топот своего героя, он ближе всех.
static func cue_gain(clip: String, own_step: bool) -> float:
	if clip.begins_with("step_"):
		return OWN_STEP_GAIN if own_step else STEP_GAIN
	if HORDE_DIE_CLIP.has(clip):
		return HORDE_DIE
	if own_step:
		return QUIET
	if clip.begins_with("gob_"):
		return QUIET
	return 1.0


## Смерть этого вида уже своим файлом. Нет файла — крупный враг остаётся на die_big.
static func has_death(kind: String) -> bool:
	var name := voice_name(kind, "die")
	if name == "":
		return false
	var dir := Sfx.DIR
	return ResourceLoader.exists(dir + name + ".wav") or ResourceLoader.exists(dir + name + ".mp3")


## Секунды одного цикла ходьбы. speed/stride — как walk_speed фигуры, зажим тот же.
static func step_gap(speed: float, stride: float, slow: float, fast: float) -> float:
	if speed < 0.05 or stride < 0.05:
		return 1.0
	return 1.0 / clampf(speed / stride, slow, fast)


static func step_hear_gain(dist: float) -> float:
	return clampf(1.0 - dist / HEAR_M, 0.0, 1.0)


static func on_fx(sfx: Sfx, kind: String, a: Variant, b: Variant, far: float = 1.0) -> void:
	_bind(sfx)
	match kind:
		"hero_hit":
			_hurt(sfx, "h:%d" % int(a), _hero_who(sfx, int(a)), far)
		"hero_down":
			_play_die(sfx, _hero_who(sfx, int(a)), far)
		"soldier_hit":
			_hurt(sfx, "s:%d" % int(a), _soldier_who(sfx, int(a)), far)
		"soldier_down":
			_play_die(sfx, _soldier_who(sfx, int(a)), far)
		"hit":
			_hurt(sfx, "e:%d" % int(a), _enemy_who(sfx, int(a)), far)
		"die":
			_play_die(sfx, String(b), far)


## Кадр Game после синхрона фигур: удара и полёта в fx нет, они уже в снимке.
static func tick(sfx: Sfx, my_id: int, dt: float) -> void:
	if sfx == null or sfx.st == null or dt <= 0.0:
		return
	_bind(sfx)
	var me: GameState.Hero = sfx.st.heroes.get(my_id)
	if me == null:
		return
	var steps: Array[Dictionary] = []
	var wings: Array[Dictionary] = []
	for id in sfx.st.heroes:
		var h: GameState.Hero = sfx.st.heroes[id]
		var fire := h.alive and h.act == "attack"
		_watch_seq(sfx, "h:%d" % h.id, h.act_seq, fire, h.look, false, _far(h.pos, me.pos))
		if not h.alive or h.mount >= 0 or not h.moving:
			continue
		# У героя walk_speed уже 2: цикл ног полсекунды, pace в Defs нет.
		_push_step(sfx, steps, "h:%d" % h.id, h.look, h.pos, me.pos, HERO_STEP_GAP, h.id == my_id)
	for id in sfx.st.soldiers:
		var u: GameState.Soldier = sfx.st.soldiers[id]
		if not u.alive or u.hidden:
			_watch_seq(sfx, "s:%d" % u.id, u.act_seq, false, u.kind, false, _far(u.pos, me.pos))
			continue
		var up := u.kind == "griffin" and _lift(sfx.st, u.pos) > AIR_M
		var swing := false
		if u.kind == "worker":
			swing = u.working and u.attack_t < 0.0
		elif u.kind == "griffin":
			swing = up
		_watch_seq(sfx, "s:%d" % u.id, u.act_seq, swing, u.kind, u.kind == "griffin", _far(u.pos, me.pos))
		if up:
			_push_wing(wings, u.kind, u.pos, me.pos)
			continue
		if not u.moving:
			continue
		var spec: Dictionary = Defs.SOLDIERS[u.kind]
		# 2.4 и зажим 0.6..2.2 — уже walk_speed солдата, новый темп не вводим.
		var gap := step_gap(float(spec["speed"]), 2.4, 0.6, 2.2)
		_push_step(sfx, steps, "s:%d" % u.id, u.kind, u.pos, me.pos, gap)
	for id in sfx.st.enemies:
		var e: GameState.Enemy = sfx.st.enemies[id]
		if not e.alive:
			_watch_seq(sfx, "e:%d" % e.id, e.act_seq, false, e.kind, false, _far(e.pos, me.pos))
			_form[e.id] = e.form
			_air[e.id] = e.air
			continue
		var flying := _airborne_enemy(e)
		var cry := voice_name(e.kind, "cry") != ""
		var away := _far(e.pos, me.pos)
		_watch_seq(sfx, "e:%d" % e.id, e.act_seq, (cry and flying) or not cry, e.kind, cry and flying, away)
		if e.kind == "ghoul":
			if _form.has(e.id) and e.form and not bool(_form[e.id]):
				_cue(sfx, voice_name("ghoul", "wolf"), false, away)
			_form[e.id] = e.form
		if e.kind == "vampire":
			if _air.has(e.id) and e.air and not bool(_air[e.id]):
				_cue(sfx, voice_name("vampire", "bat"), false, away)
			_air[e.id] = e.air
		if flying:
			_push_wing(wings, e.kind, e.pos, me.pos)
			continue
		if not e.moving:
			continue
		var d: Dictionary = Defs.ENEMIES[e.kind]
		var stride := float(d.get("pace", 1.3 * pow(float(d.get("h", 1.8)), 0.7)))
		# Зажим 0.45..2.3 — тот же, что у walk_speed врага.
		var gap := step_gap(float(d["speed"]), stride, 0.45, 2.3)
		var step_who := "wolf" if e.kind == "ghoul" and e.form else e.kind
		_push_step(sfx, steps, "e:%d" % e.id, step_who, e.pos, me.pos, gap)
	_play_steps(sfx, steps, dt)
	_play_wing(sfx, wings)


static func _bind(sfx: Sfx) -> void:
	var id := sfx.get_instance_id()
	if id == _bound:
		return
	_bound = id
	_seen_seq = {}
	_hurt_at = {}
	_form = {}
	_air = {}
	_step_acc = {}
	_wing_until = 0


static func _prefix(who: String) -> String:
	if HERO_PREFIX.has(who):
		return String(HERO_PREFIX[who])
	if SOLDIER_PREFIX.has(who):
		return String(SOLDIER_PREFIX[who])
	if ENEMY_PREFIX.has(who):
		return String(ENEMY_PREFIX[who])
	return ""


static func _hero_who(sfx: Sfx, id: int) -> String:
	if sfx.st == null:
		return ""
	var h: GameState.Hero = sfx.st.heroes.get(id)
	if h == null:
		return ""
	return h.look


static func _soldier_who(sfx: Sfx, id: int) -> String:
	if sfx.st == null:
		return ""
	var u: GameState.Soldier = sfx.st.soldiers.get(id)
	if u == null:
		return ""
	return u.kind


static func _enemy_who(sfx: Sfx, id: int) -> String:
	if sfx.st == null:
		return ""
	var e: GameState.Enemy = sfx.st.enemies.get(id)
	if e == null:
		return ""
	return e.kind


static func _hurt(sfx: Sfx, key: String, who: String, far: float = 1.0) -> void:
	var name := voice_name(who, "hurt")
	if name == "":
		return
	var now := Time.get_ticks_msec()
	if now - int(_hurt_at.get(key, -100000)) < HURT_GAP_MS:
		return
	if randf() >= HURT_CHANCE:
		return
	if not _cue(sfx, name, false, far):
		return
	_hurt_at[key] = now


static func _play_die(sfx: Sfx, who: String, far: float = 1.0) -> void:
	_cue(sfx, voice_name(who, "die"), false, far)


## Первый увиденный счётчик молчит: иначе фигура кричит, едва появившись.
static func _watch_seq(sfx: Sfx, key: String, seq: int, fire: bool, who: String, cry: bool, far: float = 1.0) -> void:
	if not _seen_seq.has(key):
		_seen_seq[key] = seq
		return
	if int(_seen_seq[key]) == seq:
		return
	_seen_seq[key] = seq
	if not fire:
		return
	if cry:
		_cue(sfx, voice_name(who, "cry"), false, far)
		return
	var name := voice_name(who, "hit")
	if name == "" or randf() >= HIT_CHANCE:
		return
	_cue(sfx, name, false, far)


static func _airborne_enemy(e: GameState.Enemy) -> bool:
	if e.kind == "vampire":
		return e.air
	var d: Dictionary = Defs.ENEMIES[e.kind]
	if String(d.get("move", "")) != "fly":
		return false
	return e.lift > AIR_M


static func _lift(st: GameState, pos: Vector3) -> float:
	return pos.y - st.ground(pos.x, pos.z)


static func _xz(a: Vector3, b: Vector3) -> float:
	var dx := a.x - b.x
	var dz := a.z - b.z
	return sqrt(dx * dx + dz * dz)


static func _push_step(sfx: Sfx, bag: Array[Dictionary], key: String, who: String, pos: Vector3, hear: Vector3, gap: float, own: bool = false) -> void:
	var clip := voice_name(who, "step")
	if clip == "":
		return
	var dist := _xz(pos, hear)
	if dist >= HEAR_M or not sfx.has_cue(clip):
		return
	bag.append({"key": key, "clip": clip, "dist": dist, "gap": gap, "own": own})


static func _push_wing(bag: Array[Dictionary], who: String, pos: Vector3, hear: Vector3) -> void:
	var clip := voice_name(who, "wing")
	if clip == "":
		return
	var dist := _xz(pos, hear)
	if dist >= HEAR_M:
		return
	bag.append({"clip": clip, "dist": dist})


## Двое ближайших. После задержки кадра играем один шаг и сохраняем фазу цикла.
static func _play_steps(sfx: Sfx, bag: Array[Dictionary], dt: float) -> void:
	var live := {}
	for item in _nearest(bag, STEP_AT_ONCE):
		var key := String(item["key"])
		live[key] = true
		var gap := float(item["gap"])
		var acc := 0.0
		if _step_acc.has(key):
			acc = float(_step_acc[key])
		else:
			acc = randf() * gap
		acc += dt
		if acc >= gap:
			acc = fposmod(acc, gap)
			var clip := String(item["clip"])
			_cue(sfx, clip, bool(item["own"]), step_hear_gain(float(item["dist"])))
		_step_acc[key] = acc
	for key in _step_acc.keys():
		if not live.has(key):
			_step_acc.erase(key)


static func _play_wing(sfx: Sfx, bag: Array[Dictionary]) -> void:
	var now := Time.get_ticks_msec()
	if bag.is_empty() or now < _wing_until:
		return
	var picked := _nearest(bag, 1)
	if picked.is_empty():
		return
	var clip := String(picked[0]["clip"])
	var length := sfx.cue_length(clip)
	if length <= 0.05:
		return
	if not _cue(sfx, clip):
		return
	_wing_until = now + int(length * 1000.0)


static func _cue(sfx: Sfx, name: String, own_step: bool = false, far: float = 1.0) -> bool:
	return sfx.play_cue(name, cue_gain(name, own_step) * far)


static func _far(at: Vector3, hear: Vector3) -> float:
	return SfxCombat.hear_gain(_xz(at, hear))


static func _nearest(bag: Array[Dictionary], n: int) -> Array[Dictionary]:
	var left: Array[Dictionary] = []
	for item in bag:
		left.append(item)
	var out: Array[Dictionary] = []
	while out.size() < n and not left.is_empty():
		var best_i := 0
		var best_d := float(left[0]["dist"])
		for i in left.size():
			var d := float(left[i]["dist"])
			if d < best_d:
				best_d = d
				best_i = i
		out.append(left[best_i])
		left.remove_at(best_i)
	return out
