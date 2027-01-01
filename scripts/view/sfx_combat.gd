class_name SfxCombat
extends RefCounted
## Имена ударов, выстрелов и заклинаний по событиям симуляции.
## Поток грузит и играет Sfx: здесь только выбор, без узлов сцены.

# Номера в fx chop — те же, что у вспышки «+N»: −1 каменоломня, −3 шахта.
const QUARRY := -1
const MINE := -3
## До этой дистанции удар в полную. Дальше линейно к нулю, за HEAR_FAR тишина.
const HEAR_FULL := 8.0
const HEAR_FAR := 28.0

## Удар по телу. Нет ключа — молчим, чужой звук не подставляем.
const BODY := {
	"orc": "axe_flesh",
	"banner_orc": "axe_flesh",
	"goblin": "club_flesh",
	"ogre": "ogre_flesh",
	"skeleton": "bone_flesh",
	"zombie": "zombie_flesh",
	"wolf": "wolf_bite",
	"spider": "spider_bite",
	"ghoul": "ghoul_claw",
	"vampire": "vamp_bite",
	"wyvern": "wyvern_bite",
	"dragon": "dragon_bite",
	"ice_dragon": "dragon_bite",
}

## В combat_sound передаётся действие. Имя клипа выбирается только здесь.
const ACTION_CLIPS := {
	"ally_bow": "bow_loose",
	"watch_bow": "xbow_hero",
	"enemy_bow": "ebow_loose",
	"fire_bow": "firearrow_loose",
	"musket_fire": "musket_shot",
	"sword_swing": "sword_air",
}

## Всё, что cue и fire могут вернуть. Sfx грузит wav, если он есть, иначе mp3.
const CLIPS: Array[String] = [
	"sword_flesh", "sword_armor", "sword_bone", "sword_wood", "sword_stone",
	"axe_flesh", "axe_wood", "axe_stone", "club_flesh",
	"ogre_flesh", "ogre_stone", "bone_flesh", "zombie_flesh",
	"wolf_bite", "spider_bite", "ghoul_claw", "vamp_bite",
	"wyvern_bite", "dragon_bite", "griffin_talon", "knife_flesh",
	"pick_tree", "pick_tree_last", "pick_stone", "pick_iron", "pick_crystal", "pick_quarry",
	"repair_wood", "repair_stone", "shovel_crater",
	"ram_wood", "ram_stone", "pitch_splash", "fireball_flesh", "frost_flesh", "keg_boom",
	"bow_hit_flesh", "ballista_hit", "ballista_shot", "musket_hit", "cat_shot", "xbow_hero",
	"bow_loose", "ebow_loose", "firearrow_loose", "musket_shot", "sword_air",
	"mage_cast_fire", "mage_cast_frost", "dark_cast", "lich_cast", "sham_cast", "necro_cast", "ice_breath", "dragon_fire",
	"skel_rise", "skarch_rise", "zom_rise", "lich_rise",
]


## 1 у ног героя, 0 дальше HEAR_FAR. Середина 18 м — половина.
static func hear_gain(dist: float) -> float:
	if dist <= HEAR_FULL:
		return 1.0
	if dist >= HEAR_FAR:
		return 0.0
	return 1.0 - (dist - HEAR_FULL) / (HEAR_FAR - HEAR_FULL)


## Имя для Sfx.on_fx. Кладётся на sfx: строка вызова в Sfx результат не принимает, играет сам Sfx.
static func on_fx(sfx: Sfx, kind: String, a: Variant, b: Variant) -> String:
	var name := cue(sfx.st, kind, a, b)
	sfx.combat_cue = name
	return name


## Пустая строка — у события нет своего звука, старый (треск, валун, меч) Sfx не трогает.
static func cue(st: GameState, kind: String, a: Variant, b: Variant) -> String:
	match kind:
		"hit":
			return _hit(st, a, b)
		"chop":
			return _chop(st, a, b)
		"repair":
			return _repair(st, a)
		"shovel":
			return "shovel_crater"
		"hero_hit", "soldier_hit":
			return _body(String(b))
		"frost_hit":
			return "frost_flesh"
		"boom":
			return _boom(a)
		"shoot":
			return "xbow_hero"
		"combat_sound":
			return String(ACTION_CLIPS.get(a, ""))
		"combat_cast":
			return _cast(a) if a is String else ""
		"combat_rise":
			return SfxVoices.voice_name(a, "rise") if a is String else ""
		"mend":
			return SfxVoices.voice_name("shaman", "cast") if b == "shaman" else ""
		"struct_hit":
			return _struct(st, a, b)
		_:
			return ""


## Выстрел орудия. Старые ballista.wav и catapult.wav остаются, если файла нет.
static func fire(weapon: String) -> String:
	if weapon == "ballista":
		return "ballista_shot"
	if weapon in ["catapult", "cannon", "yard_cannon", "field_cannon"]:
		return "cat_shot"
	return ""


static func _cast(kind: String) -> String:
	match kind:
		"mage_fire":
			return SfxVoices.voice_name("mage", "cast_fire")
		"mage_frost":
			return SfxVoices.voice_name("mage", "cast_frost")
		"dragon":
			return "dragon_fire"
		"ice_dragon":
			return "ice_breath"
		_:
			return SfxVoices.voice_name(kind, "cast")


static func _hit(st: GameState, id: Variant, how_v: Variant) -> String:
	var how := String(how_v)
	# Валун не подменяем: его по-прежнему играет boom 1.6 и 0.8.
	if how == "boulder" or how == "siege":
		return ""
	if how == "sword":
		return _sword(st, id)
	if how == "knife":
		return "knife_flesh"
	if how == "arrow":
		return "bow_hit_flesh"
	if how in ["bolt", "yard_ball"]:
		return "ballista_hit"
	if how == "musket":
		return "musket_hit"
	if how == "pitch":
		return "pitch_splash"
	if how == "claw":
		return "griffin_talon"
	# Огонь толпы — один хлопок на boom 1.1, не на каждое тело.
	return ""


static func _sword(st: GameState, id: Variant) -> String:
	var kind := ""
	if st != null:
		var got: Variant = st.enemies.get(int(id))
		if got is GameState.Enemy:
			kind = (got as GameState.Enemy).kind
	if kind == "knight" or kind == "shieldbearer":
		return "sword_armor"
	if kind == "skeleton" or kind == "skel_archer":
		return "sword_bone"
	return "sword_flesh"


static func _body(kind: String) -> String:
	# Таран по человеку в каталоге нет: только дерево и камень цели.
	if kind == "" or kind == "ram":
		return ""
	return String(BODY.get(kind, ""))


static func _boom(a: Variant) -> String:
	var r := float(a)
	# 1.6 и 0.8 — валун, его играет Sfx. Шар и бочка в том же событии уже разделены радиусом.
	if is_equal_approx(r, 1.1):
		return "fireball_flesh"
	if is_equal_approx(r, 1.3):
		return "keg_boom"
	return ""


static func _chop(st: GameState, a: Variant, b: Variant) -> String:
	# Ноль добычи — валун снёс дерево. Кирка тут ни при чём, валун уже звучит своим boom.
	if int(b) <= 0:
		return ""
	var id := int(a)
	if id == QUARRY:
		return "pick_quarry"
	if id == MINE:
		return "pick_iron"
	if st == null or id < 0 or id >= st.nodes.size():
		return ""
	var n: GameState.ResNode = st.nodes[id]
	return _node_hit(n.kind, n.left)


static func _node_hit(kind: String, left: int) -> String:
	if kind in ["tree", "tree_thin"]:
		# Остаток уже уменьшен событием node, ноль — ствол падает.
		return "pick_tree_last" if left <= 0 else "pick_tree"
	if kind == "stone" or kind == "rock":
		return "pick_stone"
	if kind == "iron":
		return "pick_iron"
	if kind == "crystal":
		return "pick_crystal"
	# Изба и прочие домики — не кирка. Меч по ним отдельным видом не назван.
	return ""


static func _repair(st: GameState, id: Variant) -> String:
	if st == null:
		return ""
	var i := int(id)
	if i < 0 or i >= st.structs.size():
		return ""
	# Ключ repair в Defs: дерево — доски, всё остальное кладётся камнем.
	if _mat(st, id) == "wood":
		return "repair_wood"
	return "repair_stone"


## Поверх треска. b числом — это урон, вид удара в событие не клали.
static func _struct(st: GameState, id: Variant, by_v: Variant) -> String:
	var by := _attacker(by_v)
	if by == "":
		return ""
	if by == "dragon" or by == "ice_dragon":
		return "dragon_bite"
	var mat := _mat(st, id)
	if by == "sword":
		if mat == "wood":
			return "sword_wood"
		if mat == "stone":
			return "sword_stone"
		return ""
	if by == "ram":
		if mat == "wood":
			return "ram_wood"
		if mat == "stone":
			return "ram_stone"
		return ""
	if by in ["orc", "banner_orc", "goblin"]:
		if mat == "wood":
			return "axe_wood"
		if mat == "stone":
			return "axe_stone"
		return ""
	if by == "ogre" and mat == "stone":
		return "ogre_stone"
	return ""


static func _attacker(v: Variant) -> String:
	# В struct_hit по-прежнему может лежать число урона, это не вид врага.
	var t := typeof(v)
	if t == TYPE_FLOAT or t == TYPE_INT or t == TYPE_NIL:
		return ""
	var s := String(v)
	if s == "" or s.is_valid_float():
		return ""
	return s


static func _mat(st: GameState, id: Variant) -> String:
	if st == null:
		return ""
	var i := int(id)
	if i < 0 or i >= st.structs.size():
		return ""
	var s: GameState.Struct = st.structs[i]
	var info: Variant = Defs.STRUCT.get(s.kind)
	if info == null:
		return ""
	return String((info as Dictionary).get("repair", ""))
