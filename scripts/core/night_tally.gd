extends RefCounted
## Хост считает потери Камня, эффективный урон по волне и расход чар лучников.
## Личные строки артиллеристов поясняют итоги орудий и не прибавляются к ним.
var _rows := {}
var _gunners := {}
var _hits := {}
var _kills := 0
var _stone_damage := {}
var _stone_first := -1.0
var _volleys := {
	"fire": {"issued": 0, "fired": 0, "hits": 0, "misses": 0},
	"ice": {"issued": 0, "fired": 0, "hits": 0, "misses": 0},
}


## Из дневных зарядов в ночь переходят только оставшиеся у лучников и на их стрелах.
func carry_volleys(st: GameState) -> void:
	for u: GameState.Soldier in st.soldiers.values():
		if u.volley != "":
			volley_issue(u.volley, 1)
	for s: GameState.Shot in st.shots.values():
		if s.kind == "arrow" and s.soldier_id >= 0 and s.enchant != "":
			volley_issue(s.enchant, 1)
			volley_fire(s.enchant)


func volley_issue(key: String, count: int) -> void:
	_volleys[key].issued += count


func volley_fire(key: String) -> void:
	_volleys[key].fired += 1


func volley_land(key: String, hit_target: bool) -> void:
	_volleys[key]["hits" if hit_target else "misses"] += 1


func _row(table: Dictionary, key: String) -> Dictionary:
	if not table.has(key):
		table[key] = {"damage": 0.0, "kills": 0, "assists": 0}
	return table[key]


func ice_assist(e: GameState.Enemy, look: String) -> void:
	if e.camp >= 0 or e.retreat:
		return
	# Лёд без урона не меняет источник уже записанной помощи, в том числе у орудия.
	var helpers: Dictionary = _hits.get_or_add(e.id, {})
	helpers.get_or_add(look, [look, ""])


func hit(e: GameState.Enemy, lost: float, how: String, hero: GameState.Hero, soldier: GameState.Soldier, watch: bool, survives := false) -> void:
	if lost <= 0.0 or e.camp >= 0 or e.retreat or how in ["siege", "collapse"]:
		return
	var source := "other"
	var actor := ""
	if hero != null:
		actor = hero.look
		source = hero.look
	elif soldier != null:
		actor = "soldier_%d" % soldier.id
		if soldier.kind in ["archer", "longbow"]:
			source = "archer"
	if how == "boulder":
		source = "catapult"
	elif how == "yard_ball":
		source = "yard_cannon"
	elif how == "bolt" and not watch:
		source = "ballista"
	var gunner := ""
	if hero != null and source != hero.look:
		gunner = hero.look
		_row(_gunners, gunner).damage += lost
	var row := _row(_rows, source)
	row.damage += lost
	if e.hp > 0.0 or survives:
		if actor != "":
			if not _hits.has(e.id):
				_hits[e.id] = {}
			# Один помощник за цель, даже если успел сменить оружие.
			_hits[e.id][actor] = [source, gunner]
		return
	_kills += 1
	row.kills += 1
	if gunner != "":
		_row(_gunners, gunner).kills += 1
	var helpers: Dictionary = _hits.get(e.id, {})
	for who in helpers:
		if who == actor:
			continue
		var hit_by: Array = helpers[who]
		_row(_rows, hit_by[0]).assists += 1
		if hit_by[1] != "":
			_row(_gunners, hit_by[1]).assists += 1
	_hits.erase(e.id)


func stone_hit(source: String, lost: float, night_time: float) -> void:
	if _stone_damage.is_empty():
		_stone_first = night_time
	_stone_damage[source] = float(_stone_damage.get(source, 0.0)) + lost


## Валун может долететь уже после рассвета. Тогда показываем виновника и отдельно потери минувшей ночи.
func fall(st: GameState, last: String) -> Dictionary:
	return {"night": st.day if st.is_night() else st.day - 1, "damage": _stone_damage.duplicate(),
		"first": _stone_first, "last": last}


func finish(st: GameState) -> Dictionary:
	for h: GameState.Hero in st.heroes.values():
		_row(_rows, h.look)
	for key in ["archer", "ballista", "catapult", "other"]:
		_row(_rows, key)
	# На рассвете гаснут даже чары в полёте. Это часть потерь, а не промахи.
	var volleys := _volleys.duplicate(true)
	for row: Dictionary in volleys.values():
		row.unused = row.issued - row.hits - row.misses
		row.flying = row.fired - row.hits - row.misses
	return {"night": st.day, "total": _kills, "rows": _rows, "gunners": _gunners, "volleys": volleys}
